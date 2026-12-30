//! Thuốc và các lần uống trong ngày.

use axum::{
    extract::{Path, State},
    http::StatusCode,
    response::IntoResponse,
    Json,
};
use chrono::{DateTime, Duration, NaiveTime, TimeZone, Utc};
use serde::Deserialize;
use serde_json::{json, Value};
use std::collections::HashMap;
use std::sync::Arc;
use tiberius::Query;
use uuid::Uuid;

use super::{clean, parse_id, require, ApiError, ApiResult};
use crate::automation::{is_light_of, vietnam_now, vietnam_offset};
use crate::models::user::Claims;
use crate::services::health_access::Access;
use crate::services::health_alerts::notify_changed;
use crate::services::medication::{Medication, Schedule, GRACE_MINUTES, MEDICATION_COLUMNS};
use crate::{AppState, SqlPool};

async fn load(pool: &SqlPool, column: &str, id: Uuid) -> Result<Vec<Medication>, ApiError> {
    let mut conn = pool.get().await?;
    let mut q = Query::new(format!(
        "SELECT {MEDICATION_COLUMNS} FROM dbo.medications m
         INNER JOIN dbo.health_profiles p ON p.id = m.profile_id
         WHERE m.{column} = @P1 ORDER BY m.is_active DESC, m.name"
    ));
    q.bind(id);
    let rows = q.query(&mut conn).await?.into_first_result().await?;
    Ok(rows.iter().filter_map(Medication::from_row).collect())
}

/// Đọc một thuốc và kiểm tra quyền trên hồ sơ của thuốc đó.
async fn load_one(
    state: &AppState,
    claims: &Claims,
    id: &str,
    needed: Access,
) -> Result<Medication, ApiError> {
    let found = load(&state.db_pool, "id", parse_id(id)?).await?;
    let med = found.into_iter().next().ok_or_else(ApiError::not_found)?;
    require(state, claims, &med.profile_id.to_string(), needed).await?;
    Ok(med)
}

// GET /api/v1/health/profiles/{id}/medications
pub async fn list(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
) -> ApiResult {
    let id = require(&state, &claims, &id, Access::View).await?;
    let now = Utc::now();
    let list: Vec<Value> = load(&state.db_pool, "profile_id", id)
        .await?
        .iter()
        .map(|m| {
            let supply = m.supply(now);
            json!({
                "id": m.id,
                "name": m.name,
                "dose": m.dose,
                "note": m.note,
                "times": m.schedule.times(),
                "days": m.schedule.days,
                "light_device_id": m.light_device_id,
                "is_active": m.is_active,
                "stock": m.stock,
                "per_dose": m.per_dose,
                "covered_until": supply.as_ref().and_then(|s| s.covered_until).map(|d| d.to_string()),
                "is_low": supply.is_some_and(|s| s.is_low(now)),
            })
        })
        .collect();
    Ok(Json(list).into_response())
}

#[derive(Deserialize)]
pub struct MedicationBody {
    name: Option<String>,
    dose: Option<String>,
    note: Option<String>,
    #[serde(default)]
    times: Vec<String>,
    days: i32,
    light_device_id: Option<Uuid>,
    #[serde(default = "yes")]
    is_active: bool,
}

fn yes() -> bool {
    true
}

async fn save(state: &AppState, id: Uuid, profile_id: Uuid, body: MedicationBody) -> Result<(), ApiError> {
    let name = clean(body.name, 100, "Tên thuốc")?
        .ok_or_else(|| ApiError::bad("Vui lòng nhập tên thuốc"))?;
    let dose = clean(body.dose, 100, "Liều dùng")?;
    let note = clean(body.note, 300, "Ghi chú")?;
    let schedule = Schedule::parse(&body.times, body.days).map_err(ApiError::bad)?;
    if let Some(device_id) = body.light_device_id {
        if !is_light_of(state, owner_of(&state.db_pool, profile_id).await?, device_id).await {
            return Err(ApiError::bad("Chỉ chọn được đèn trong nhà để nhắc"));
        }
    }
    let mut conn = state.db_pool.get().await?;
    // updated_at chỉ đổi khi lịch đổi, để sửa ghi chú không làm mất lần uống trong ngày
    let mut q = Query::new(
        r#"
        UPDATE dbo.medications
        SET updated_at = CASE WHEN times <> @P6 OR days <> @P7 OR is_active <> @P9
                              THEN SYSDATETIMEOFFSET() ELSE updated_at END,
            name = @P3, dose = @P4, note = @P5, times = @P6, days = @P7,
            light_device_id = @P8, is_active = @P9
        WHERE id = @P1;
        IF @@ROWCOUNT = 0
            INSERT INTO dbo.medications (id, profile_id, name, dose, note, times, days, light_device_id, is_active)
            VALUES (@P1, @P2, @P3, @P4, @P5, @P6, @P7, @P8, @P9);
        "#,
    );
    q.bind(id);
    q.bind(profile_id);
    q.bind(name);
    q.bind(dose);
    q.bind(note);
    q.bind(schedule.times().join(","));
    q.bind(schedule.days);
    q.bind(body.light_device_id);
    q.bind(body.is_active);
    q.execute(&mut conn).await?;
    drop(conn);
    notify_changed(state, profile_id).await;
    Ok(())
}

async fn owner_of(pool: &SqlPool, profile_id: Uuid) -> Result<Uuid, ApiError> {
    let mut conn = pool.get().await?;
    let mut q = Query::new("SELECT owner_id FROM dbo.health_profiles WHERE id = @P1");
    q.bind(profile_id);
    let row = q.query(&mut conn).await?.into_row().await?;
    row.and_then(|r| r.get("owner_id")).ok_or_else(ApiError::not_found)
}

// POST /api/v1/health/profiles/{id}/medications
pub async fn create(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
    Json(body): Json<MedicationBody>,
) -> ApiResult {
    let profile_id = require(&state, &claims, &id, Access::Edit).await?;
    let id = Uuid::new_v4();
    save(&state, id, profile_id, body).await?;
    Ok((StatusCode::CREATED, Json(json!({ "id": id }))).into_response())
}

// PUT /api/v1/health/medications/{id}
pub async fn update(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
    Json(body): Json<MedicationBody>,
) -> ApiResult {
    let med = load_one(&state, &claims, &id, Access::Edit).await?;
    save(&state, med.id, med.profile_id, body).await?;
    Ok(Json(json!({ "id": med.id })).into_response())
}

// DELETE /api/v1/health/medications/{id}
pub async fn remove(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
) -> ApiResult {
    let med = load_one(&state, &claims, &id, Access::Edit).await?;
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new("DELETE FROM dbo.medications WHERE id = @P1");
    q.bind(med.id);
    q.execute(&mut conn).await?;
    drop(conn);
    notify_changed(&state, med.profile_id).await;
    Ok(StatusCode::NO_CONTENT.into_response())
}

/// Đếm được tới một phần tư viên, để cộng trừ không bị lệch số lẻ.
fn check_pills(count: f64, max: f64) -> Result<f64, ApiError> {
    if (0.0..=max).contains(&count) && (count * 4.0).fract() == 0.0 {
        Ok(count)
    } else {
        Err(ApiError::bad(format!("Số viên phải từ 0 đến {max}, lẻ nhất là một phần tư viên")))
    }
}

#[derive(Deserialize)]
#[serde(rename_all = "lowercase")]
enum StockMode {
    /// Vừa đếm lại: thay số cũ.
    Set,
    /// Mới mua thêm: cộng vào số cũ.
    Add,
}

#[derive(Deserialize)]
pub struct StockBody {
    mode: StockMode,
    /// Để trống cùng với `set` là thôi theo dõi số viên.
    amount: Option<f64>,
    per_dose: f64,
}

// POST /api/v1/health/medications/{id}/stock
pub async fn set_stock(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
    Json(body): Json<StockBody>,
) -> ApiResult {
    let med = load_one(&state, &claims, &id, Access::Edit).await?;
    let per_dose = check_pills(body.per_dose, 20.0)?;
    if per_dose == 0.0 {
        return Err(ApiError::bad("Số viên mỗi lần uống phải lớn hơn 0"));
    }
    let amount = body.amount.map(|n| check_pills(n, 9999.0)).transpose()?;
    let adding = matches!(body.mode, StockMode::Add);
    if adding && amount.is_none() {
        return Err(ApiError::bad("Vui lòng nhập số viên mới mua"));
    }
    let mut conn = state.db_pool.get().await?;
    // Đã đếm lại thì số đó là đúng: hoàn tác lần uống trước đó không cộng thêm nữa.
    // Khóa medication_logs trước, cùng thứ tự với `mark`, để hai bên không chờ nhau.
    let mut q = Query::new(
        r#"
        SET XACT_ABORT ON;
        BEGIN TRANSACTION;
        IF @P4 = 0 UPDATE dbo.medication_logs SET used = NULL WHERE medication_id = @P1;
        UPDATE dbo.medications
        SET stock = CASE WHEN @P4 = 1 THEN COALESCE(stock, 0) + @P2 ELSE @P2 END,
            per_dose = @P3, low_reported = 0
        WHERE id = @P1;
        COMMIT;
        "#,
    );
    q.bind(med.id);
    q.bind(amount);
    q.bind(per_dose);
    q.bind(adding);
    q.execute(&mut conn).await?;
    drop(conn);
    notify_changed(&state, med.profile_id).await;
    Ok(StatusCode::NO_CONTENT.into_response())
}

// GET /api/v1/health/profiles/{id}/doses — các lần uống hôm nay, theo giờ Việt Nam
pub async fn today(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
) -> ApiResult {
    let id = require(&state, &claims, &id, Access::View).await?;
    let now = Utc::now();
    let midnight = vietnam_now().date_naive().and_time(NaiveTime::MIN);
    let start = vietnam_offset()
        .from_local_datetime(&midnight)
        .single()
        .map_or(now, |t| t.with_timezone(&Utc));
    let end = start + Duration::days(1);

    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new(
        r#"
        SELECT l.medication_id, l.due_at, l.status, l.marked_at,
               COALESCE(NULLIF(TRIM(u.full_name), N''), NULLIF(TRIM(u.name), N''), u.email) AS marked_name
        FROM dbo.medication_logs l
        INNER JOIN dbo.medications m ON m.id = l.medication_id
        LEFT JOIN dbo.users u ON u.id = l.marked_by
        WHERE m.profile_id = @P1 AND l.due_at >= @P2 AND l.due_at < @P3
        "#,
    );
    q.bind(id);
    q.bind(start);
    q.bind(end);
    let rows = q.query(&mut conn).await?.into_first_result().await?;
    drop(conn);
    let mut logs: HashMap<(Uuid, DateTime<Utc>), (String, Option<DateTime<Utc>>, Option<String>)> =
        rows.iter()
            .filter_map(|r| {
                Some((
                    (r.get("medication_id")?, r.get("due_at")?),
                    (
                        r.get::<&str, _>("status")?.to_string(),
                        r.get("marked_at"),
                        r.get::<&str, _>("marked_name").map(str::to_string),
                    ),
                ))
            })
            .collect();

    let mut doses: Vec<(DateTime<Utc>, Value)> = Vec::new();
    for med in load(&state.db_pool, "profile_id", id).await? {
        let mut slots: Vec<DateTime<Utc>> =
            logs.keys().filter(|(m, _)| *m == med.id).map(|(_, due)| *due).collect();
        if med.is_active {
            for due in med.schedule.between(start.max(med.updated_at), end) {
                if !slots.contains(&due) {
                    slots.push(due);
                }
            }
        }
        for due in slots {
            let (status, marked_at, marked_by) =
                logs.remove(&(med.id, due)).unwrap_or(("pending".to_string(), None, None));
            let status = match status.as_str() {
                "pending" if due > now => "upcoming",
                "pending" if now - due < Duration::minutes(GRACE_MINUTES) => "due",
                "pending" => "late",
                "taken" => "taken",
                _ => "skipped",
            };
            // Thuốc đã ngừng thì chỉ giữ lại những lần đã xác nhận
            if !med.is_active && !matches!(status, "taken" | "skipped") {
                continue;
            }
            doses.push((
                due,
                json!({
                    "medication_id": med.id,
                    "name": med.name,
                    "dose": med.dose,
                    "note": med.note,
                    "due_at": due.to_rfc3339(),
                    "status": status,
                    "marked_at": marked_at.map(|t| t.to_rfc3339()),
                    "marked_by": marked_by,
                }),
            ));
        }
    }
    doses.sort_by_key(|(due, _)| *due);
    let list: Vec<Value> = doses.into_iter().map(|(_, d)| d).collect();
    Ok(Json(list).into_response())
}

#[derive(Deserialize)]
pub struct MarkBody {
    due_at: DateTime<Utc>,
    /// "taken", "skipped", hoặc "pending" để hoàn tác.
    status: String,
}

// POST /api/v1/health/medications/{id}/doses
pub async fn mark(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
    Json(body): Json<MarkBody>,
) -> ApiResult {
    let med = load_one(&state, &claims, &id, Access::Edit).await?;
    if !matches!(body.status.as_str(), "taken" | "skipped" | "pending") {
        return Err(ApiError::bad("Trạng thái không hợp lệ"));
    }
    let now = Utc::now();
    // Cho xác nhận sớm trong ngày và bù của hôm qua, không cho ghi tùy ý
    let allowed = med.schedule.between(now - Duration::hours(24), now + Duration::hours(24));
    if !allowed.contains(&body.due_at) {
        return Err(ApiError::bad("Không có lần uống nào vào giờ này"));
    }
    let mut conn = state.db_pool.get().await?;
    // Đã có người xác nhận thì giữ nguyên người đầu tiên, để hai người không cho uống hai lần
    let mut q = Query::new(
        r#"
        SET XACT_ABORT ON;
        SET NOCOUNT ON;
        BEGIN TRANSACTION;
        DECLARE @current NVARCHAR(10), @used FLOAT, @stock FLOAT, @per_dose FLOAT;
        SELECT @current = status, @used = used FROM dbo.medication_logs WITH (UPDLOCK, HOLDLOCK)
        WHERE medication_id = @P1 AND due_at = @P2;
        -- Trừ khi vừa xác nhận đã uống, hoàn tác thì cộng lại đúng số đã trừ
        SELECT @stock = stock, @per_dose = per_dose FROM dbo.medications WITH (UPDLOCK) WHERE id = @P1;
        IF @P3 = N'pending'
            UPDATE dbo.medications SET stock = stock + @used WHERE id = @P1 AND @used IS NOT NULL;
        SET @used = CASE WHEN @P3 = N'taken' AND COALESCE(@current, N'pending') = N'pending'
                         THEN CASE WHEN @stock < @per_dose THEN @stock ELSE @per_dose END END;
        IF @stock IS NULL SET @used = NULL;
        IF @used IS NOT NULL UPDATE dbo.medications SET stock = stock - @used WHERE id = @P1;
        IF @P3 = N'pending' AND @P2 > SYSDATETIMEOFFSET()
            DELETE FROM dbo.medication_logs WHERE medication_id = @P1 AND due_at = @P2;
        ELSE IF @current IS NULL
            INSERT INTO dbo.medication_logs (medication_id, due_at, status, marked_by, marked_at, used)
            VALUES (@P1, @P2, @P3, @P4, SYSDATETIMEOFFSET(), @used);
        ELSE IF @P3 = N'pending' OR @current = N'pending'
            UPDATE dbo.medication_logs
            SET status = @P3, used = @used,
                marked_by = CASE WHEN @P3 = N'pending' THEN NULL ELSE @P4 END,
                marked_at = CASE WHEN @P3 = N'pending' THEN NULL ELSE SYSDATETIMEOFFSET() END
            WHERE medication_id = @P1 AND due_at = @P2;
        COMMIT;
        SELECT CAST(CASE WHEN @P3 <> N'pending' AND @current IN (N'taken', N'skipped')
                         THEN 1 ELSE 0 END AS BIT) AS already;
        "#,
    );
    q.bind(med.id);
    q.bind(body.due_at);
    q.bind(body.status);
    q.bind(claims.sub);
    let row = q.query(&mut conn).await?.into_row().await?;
    drop(conn);
    if row.and_then(|r| r.get::<bool, _>("already")) == Some(true) {
        return Err(ApiError(
            StatusCode::CONFLICT,
            "Lần uống này đã có người xác nhận trước đó".to_string(),
        ));
    }
    notify_changed(&state, med.profile_id).await;
    Ok(StatusCode::NO_CONTENT.into_response())
}
