//! Giấy khám sức khỏe: ảnh chụp, ngày khám, kết luận và các chỉ số ghi trên giấy.
//!
//! Điện thoại đọc chữ ngay trên máy rồi người dùng kiểm tra lại; máy chủ chỉ nhận kết quả
//! đã được xác nhận kèm ảnh gốc để đối chiếu về sau.

use axum::{
    extract::{Path, State},
    http::{header, StatusCode},
    response::IntoResponse,
    Json,
};
use base64::{engine::general_purpose::STANDARD, Engine};
use chrono::{DateTime, Duration, FixedOffset, NaiveDate, Utc};
use serde::Deserialize;
use serde_json::{json, Value};
use std::sync::Arc;
use tiberius::Query;
use uuid::Uuid;

use super::appointments::{self, Appointment};
use super::readings::{store, Batch};
use super::{clean, parse_id, require, ApiError, ApiResult};
use crate::automation::vietnam_now;
use crate::models::user::Claims;
use crate::services::health_access::Access;
use crate::services::health_alerts::notify_changed;
use crate::services::health_rules::{validate_reading, Kind};
use crate::{AppState, SqlPool};

const MAX_IMAGE_BYTES: usize = 5 * 1024 * 1024;
/// Ảnh ở dạng base64 dài hơn bản gốc 1/3, cộng thêm phần chữ đi kèm.
pub const MAX_BODY_BYTES: usize = 7 * 1024 * 1024;

/// Nhận ra loại ảnh từ nội dung, không tin vào lời khai của app.
fn image_type(bytes: &[u8]) -> Option<&'static str> {
    if bytes.starts_with(&[0xFF, 0xD8, 0xFF]) {
        Some("image/jpeg")
    } else if bytes.starts_with(b"\x89PNG\r\n\x1a\n") {
        Some("image/png")
    } else {
        None
    }
}

/// Giấy chỉ ghi ngày, nên số đo được tính vào 12 giờ trưa hôm đó (giờ Việt Nam).
/// Khám ngay hôm nay thì không để số đo rơi vào tương lai.
fn measured_time(day: NaiveDate, now: DateTime<Utc>) -> DateTime<Utc> {
    let vietnam = FixedOffset::east_opt(7 * 3600).expect("múi giờ hợp lệ");
    let noon = day.and_hms_opt(12, 0, 0).expect("giờ hợp lệ");
    match noon.and_local_timezone(vietnam).single() {
        Some(t) => t.with_timezone(&Utc).min(now),
        None => now,
    }
}

// GET /api/v1/health/profiles/{id}/documents
pub async fn list(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
) -> ApiResult {
    let id = require(&state, &claims, &id, Access::View).await?;
    Ok(Json(load(&state.db_pool, id, None).await?).into_response())
}

/// Danh sách giấy khám, mới nhất trước, không kèm ảnh.
pub async fn load(
    pool: &SqlPool,
    profile_id: Uuid,
    since: Option<NaiveDate>,
) -> Result<Vec<Value>, ApiError> {
    let mut conn = pool.get().await?;
    let mut q = Query::new(
        r#"
        SELECT d.id, d.examined_on, d.place, d.conclusion,
               (SELECT r.kind, r.[value], r.value2 FROM dbo.health_readings r
                WHERE r.profile_id = d.profile_id AND r.document_id = d.id
                ORDER BY r.kind FOR JSON PATH) AS readings
        FROM dbo.health_documents d
        WHERE d.profile_id = @P1 AND (@P2 IS NULL OR d.examined_on >= @P2)
        ORDER BY d.examined_on DESC, d.created_at DESC
        "#,
    );
    q.bind(profile_id);
    q.bind(since);
    let rows = q.query(&mut conn).await?.into_first_result().await?;
    Ok(rows
        .iter()
        .map(|r| {
            let readings = r.get::<&str, _>("readings").and_then(|t| serde_json::from_str::<Value>(t).ok());
            json!({
                "id": r.get::<Uuid, _>("id"),
                "examined_on": r.get::<NaiveDate, _>("examined_on").map(|d| d.to_string()),
                "place": r.get::<&str, _>("place"),
                "conclusion": r.get::<&str, _>("conclusion"),
                "readings": readings.unwrap_or_else(|| json!([])),
            })
        })
        .collect())
}

#[derive(Deserialize)]
struct PaperReading {
    kind: Kind,
    value: f64,
    value2: Option<f64>,
}

#[derive(Deserialize)]
pub struct NewDocument {
    examined_on: NaiveDate,
    place: Option<String>,
    conclusion: Option<String>,
    /// Ảnh JPEG hoặc PNG ở dạng base64.
    image: String,
    readings: Vec<PaperReading>,
    /// Ngày hẹn tái khám ghi trên giấy, nếu có.
    follow_up_on: Option<NaiveDate>,
}

// POST /api/v1/health/profiles/{id}/documents
pub async fn create(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
    Json(body): Json<NewDocument>,
) -> ApiResult {
    let profile_id = require(&state, &claims, &id, Access::Edit).await?;
    if body.examined_on > vietnam_now().date_naive() {
        return Err(ApiError::bad("Ngày khám không được ở tương lai"));
    }
    if body.examined_on < NaiveDate::from_ymd_opt(1900, 1, 1).unwrap_or_default() {
        return Err(ApiError::bad("Ngày khám không hợp lệ"));
    }
    if let Some(day) = body.follow_up_on {
        appointments::check_day(day)?;
    }
    let place = clean(body.place, 200, "Nơi khám")?;
    let conclusion = clean(body.conclusion, 2000, "Kết luận")?;
    let mut readings: Vec<(Kind, f64, Option<f64>)> = Vec::new();
    for r in &body.readings {
        validate_reading(r.kind, r.value, r.value2).map_err(ApiError::bad)?;
        if r.kind == Kind::SkinTemperature || readings.iter().any(|(k, ..)| *k == r.kind) {
            return Err(ApiError::bad("Mỗi chỉ số trên giấy chỉ nhập một lần"));
        }
        readings.push((r.kind, r.value, r.value2));
    }
    let image = STANDARD.decode(body.image.trim()).map_err(|_| ApiError::bad("Ảnh bị hỏng, hãy chụp lại"))?;
    if image.len() > MAX_IMAGE_BYTES {
        return Err(ApiError::bad("Ảnh quá lớn, tối đa 5 MB"));
    }
    let content_type = image_type(&image).ok_or_else(|| ApiError::bad("Chỉ nhận ảnh JPEG hoặc PNG"))?;

    let document_id = Uuid::new_v4();
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new(
        r#"
        INSERT INTO dbo.health_documents (id, profile_id, examined_on, place, conclusion, image, image_type, created_by)
        VALUES (@P1, @P2, @P3, @P4, @P5, @P6, @P7, @P8)
        "#,
    );
    q.bind(document_id);
    q.bind(profile_id);
    q.bind(body.examined_on);
    q.bind(place.clone());
    q.bind(conclusion);
    q.bind(image);
    q.bind(content_type);
    q.bind(claims.sub);
    q.execute(&mut conn).await?;
    drop(conn);

    let now = Utc::now();
    let measured_at = measured_time(body.examined_on, now);
    let batch = Batch {
        profile_id,
        user_id: claims.sub,
        readings: &readings,
        note: None,
        source: "document",
        document_id: Some(document_id),
        measured_at,
        // Giấy cũ nhập bù thì không báo động nữa
        with_alerts: now - measured_at < Duration::hours(24),
    };
    let mut saved = store(&state, batch).await.map(|_| ());
    if let (Ok(()), Some(due_on)) = (&saved, body.follow_up_on) {
        let follow_up = Appointment { due_on, due_time: None, place, note: None };
        saved = appointments::insert(&state.db_pool, profile_id, claims.sub, follow_up).await.map(|_| ());
    }
    if let Err(e) = saved {
        // Không để lại tờ giấy thiếu số đo hoặc thiếu lịch hẹn
        let _ = delete(&state.db_pool, document_id).await;
        return Err(e);
    }
    notify_changed(&state, profile_id).await;
    Ok((StatusCode::CREATED, Json(json!({ "id": document_id }))).into_response())
}

/// Hồ sơ mà tờ giấy thuộc về, sau khi đã kiểm tra quyền của người gọi.
async fn profile_of(
    state: &AppState,
    claims: &Claims,
    document_id: Uuid,
    needed: Access,
) -> Result<Uuid, ApiError> {
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new("SELECT profile_id FROM dbo.health_documents WHERE id = @P1");
    q.bind(document_id);
    let row = q.query(&mut conn).await?.into_row().await?;
    drop(conn);
    let profile_id = row.and_then(|r| r.get::<Uuid, _>("profile_id")).ok_or_else(ApiError::not_found)?;
    require(state, claims, &profile_id.to_string(), needed).await
}

// GET /api/v1/health/documents/{id}/image
pub async fn image(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
) -> ApiResult {
    let id = parse_id(&id)?;
    profile_of(&state, &claims, id, Access::View).await?;
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new("SELECT image, image_type FROM dbo.health_documents WHERE id = @P1");
    q.bind(id);
    let row = q.query(&mut conn).await?.into_row().await?.ok_or_else(ApiError::not_found)?;
    let bytes = row.get::<&[u8], _>("image").ok_or_else(ApiError::not_found)?.to_vec();
    let content_type = row.get::<&str, _>("image_type").unwrap_or("image/jpeg").to_string();
    Ok((
        [
            (header::CONTENT_TYPE, content_type),
            (header::X_CONTENT_TYPE_OPTIONS, "nosniff".to_string()),
            // Ảnh riêng tư: trình duyệt không được giữ lại trên máy dùng chung
            (header::CACHE_CONTROL, "no-store".to_string()),
        ],
        bytes,
    )
        .into_response())
}

// DELETE /api/v1/health/documents/{id}
/// Xóa cả ảnh lẫn các số đo lấy từ tờ giấy này.
pub async fn remove(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
) -> ApiResult {
    let id = parse_id(&id)?;
    let profile_id = profile_of(&state, &claims, id, Access::Edit).await?;
    delete(&state.db_pool, id).await?;
    notify_changed(&state, profile_id).await;
    Ok(StatusCode::NO_CONTENT.into_response())
}

async fn delete(pool: &SqlPool, id: Uuid) -> Result<(), ApiError> {
    let mut conn = pool.get().await?;
    let mut q = Query::new(
        r#"
        SET XACT_ABORT ON;
        BEGIN TRANSACTION;
        DELETE FROM dbo.health_readings WHERE document_id = @P1;
        DELETE FROM dbo.health_documents WHERE id = @P1;
        COMMIT;
        "#,
    );
    q.bind(id);
    q.execute(&mut conn).await?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn nhan_ra_loai_anh_tu_noi_dung() {
        assert_eq!(image_type(&[0xFF, 0xD8, 0xFF, 0xE0]), Some("image/jpeg"));
        assert_eq!(image_type(b"\x89PNG\r\n\x1a\nabc"), Some("image/png"));
        assert_eq!(image_type(b"<svg onload=alert(1)>"), None);
        assert_eq!(image_type(b""), None);
    }

    #[test]
    fn so_do_tinh_vao_buoi_trua_va_khong_o_tuong_lai() {
        let day = NaiveDate::from_ymd_opt(2026, 12, 30).unwrap();
        let at = |s: &str| DateTime::parse_from_rfc3339(s).unwrap().with_timezone(&Utc);
        let noon = at("2026-12-30T12:00:00+07:00");
        assert_eq!(measured_time(day, at("2026-12-31T08:00:00+07:00")), noon);
        // Khám sáng nay, nhập lúc 9 giờ
        let morning = at("2026-12-30T09:00:00+07:00");
        assert_eq!(measured_time(day, morning), morning);
    }
}
