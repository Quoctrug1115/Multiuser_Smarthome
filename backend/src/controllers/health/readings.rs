use axum::{
    extract::{Path, Query as UrlQuery, State},
    http::StatusCode,
    response::IntoResponse,
    Json,
};
use chrono::{DateTime, Duration, Utc};
use serde::Deserialize;
use serde_json::{json, Value};
use std::sync::Arc;
use tiberius::{Query, Row};
use uuid::Uuid;

use super::thresholds::{birth_date, effective, load_custom};
use super::{clean, parse_id, require, ApiError, ApiResult};
use crate::models::user::Claims;
use crate::services::health_access::Access;
use crate::services::health_alerts::{notify_changed, raise_alert, NewAlert};
use crate::services::health_rules::{alert_message, validate_reading, Kind, Level, Limits};
use crate::{AppState, SqlPool};

/// Mức nhắc nhở của cùng một chỉ số không báo lại trong khoảng này. Mức khẩn thì luôn báo.
const NOTICE_REPEAT_HOURS: i32 = 6;

pub fn reading_json(row: &Row, limits: Option<Limits>) -> Value {
    let value = row.get::<f64, _>("value").unwrap_or(0.0);
    let value2 = row.get::<f64, _>("value2");
    json!({
        "id": row.get::<Uuid, _>("id"),
        "kind": row.get::<&str, _>("kind"),
        "value": value,
        "value2": value2,
        "note": row.get::<&str, _>("note"),
        "source": row.get::<&str, _>("source"),
        "measured_at": row.get::<DateTime<Utc>, _>("measured_at").map(|t| t.to_rfc3339()),
        // null là chưa đặt ngưỡng, khác với "bình thường"
        "level": limits.filter(|l| !l.is_empty()).map(|l| l.level(value, value2)),
    })
}

#[derive(Deserialize)]
pub struct ListParams {
    kind: Option<Kind>,
    days: Option<i32>,
}

// GET /api/v1/health/profiles/{id}/readings?kind=heart_rate&days=30
pub async fn list(
    claims: Claims,
    Path(id): Path<String>,
    UrlQuery(params): UrlQuery<ListParams>,
    State(state): State<Arc<AppState>>,
) -> ApiResult {
    let id = require(&state, &claims, &id, Access::View).await?;
    let birth = birth_date(&state.db_pool, id).await?;
    let custom = load_custom(&state.db_pool, &[id]).await?;
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new(
        r#"
        SELECT TOP 1000 id, kind, [value], value2, note, source, measured_at
        FROM dbo.health_readings
        WHERE profile_id = @P1
          AND (@P2 IS NULL OR kind = @P2)
          AND measured_at >= DATEADD(DAY, -@P3, SYSDATETIMEOFFSET())
        ORDER BY measured_at DESC
        "#,
    );
    q.bind(id);
    q.bind(params.kind.map(Kind::key));
    q.bind(params.days.unwrap_or(30).clamp(1, 3650));
    let rows = q.query(&mut conn).await?.into_first_result().await?;
    let list: Vec<Value> = rows
        .iter()
        .map(|r| {
            let kind = Kind::from_key(r.get::<&str, _>("kind").unwrap_or(""));
            reading_json(r, kind.and_then(|k| effective(&custom, id, k, birth)))
        })
        .collect();
    Ok(Json(list).into_response())
}

#[derive(Deserialize)]
pub struct NewReading {
    kind: Kind,
    value: f64,
    value2: Option<f64>,
    note: Option<String>,
    measured_at: Option<DateTime<Utc>>,
}

// POST /api/v1/health/profiles/{id}/readings
pub async fn create(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
    Json(body): Json<NewReading>,
) -> ApiResult {
    let id = require(&state, &claims, &id, Access::Edit).await?;
    validate_reading(body.kind, body.value, body.value2).map_err(ApiError::bad)?;
    let note = clean(body.note, 300, "Ghi chú")?;
    let now = Utc::now();
    let measured_at = body.measured_at.unwrap_or(now);
    if measured_at > now + Duration::minutes(5) {
        return Err(ApiError::bad("Thời điểm đo không được ở tương lai"));
    }

    // Số đo cũ nhập bù thì không báo động nữa
    let is_recent = now - measured_at < Duration::hours(24);
    let reading = [(body.kind, body.value, body.value2)];
    let batch = Batch {
        profile_id: id,
        user_id: claims.sub,
        readings: &reading,
        note,
        source: "manual",
        document_id: None,
        measured_at,
        with_alerts: is_recent,
    };
    let saved = store(&state, batch).await?;
    notify_changed(&state, id).await;
    let (reading_id, level) = saved[0];
    Ok((StatusCode::CREATED, Json(json!({ "id": reading_id, "level": level }))).into_response())
}

/// Các số của cùng một lần đo.
pub struct Batch<'a> {
    pub profile_id: Uuid,
    pub user_id: Uuid,
    pub readings: &'a [(Kind, f64, Option<f64>)],
    pub note: Option<String>,
    pub source: &'a str,
    /// Tờ giấy khám mà các số này được chép từ đó.
    pub document_id: Option<Uuid>,
    pub measured_at: DateTime<Utc>,
    pub with_alerts: bool,
}

/// Lưu một lần đo: được cả hoặc không lưu gì. Vượt ngưỡng thì báo nếu `with_alerts`.
pub async fn store(
    state: &AppState,
    batch: Batch<'_>,
) -> Result<Vec<(Uuid, Option<Level>)>, ApiError> {
    let Batch { profile_id, readings, with_alerts, .. } = batch;
    let ids: Vec<Uuid> = readings.iter().map(|_| Uuid::new_v4()).collect();
    let rows: Vec<Value> = readings
        .iter()
        .zip(&ids)
        .map(|((kind, value, value2), id)| {
            json!({ "id": id, "kind": kind.key(), "value": value, "value2": value2 })
        })
        .collect();
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new(
        r#"
        INSERT INTO dbo.health_readings (id, profile_id, kind, [value], value2, note, source, measured_at, created_by, document_id)
        SELECT id, @P1, kind, [value], value2, @P2, @P3, @P4, @P5, @P7
        FROM OPENJSON(@P6) WITH (id UNIQUEIDENTIFIER, kind NVARCHAR(30), [value] FLOAT, value2 FLOAT)
        "#,
    );
    q.bind(profile_id);
    q.bind(batch.note);
    q.bind(batch.source);
    q.bind(batch.measured_at);
    q.bind(batch.user_id);
    q.bind(Value::from(rows).to_string());
    q.bind(batch.document_id);
    q.execute(&mut conn).await?;
    drop(conn);

    let mut saved = Vec::new();
    for ((kind, value, value2), id) in readings.iter().copied().zip(ids) {
        let level = check_level(state, profile_id, kind, value, value2).await?;
        if with_alerts {
            alert_if_needed(state, profile_id, kind, value, value2, level).await?;
        }
        saved.push((id, level));
    }
    Ok(saved)
}

async fn check_level(
    state: &AppState,
    profile_id: Uuid,
    kind: Kind,
    value: f64,
    value2: Option<f64>,
) -> Result<Option<Level>, ApiError> {
    let birth = birth_date(&state.db_pool, profile_id).await?;
    let custom = load_custom(&state.db_pool, &[profile_id]).await?;
    Ok(effective(&custom, profile_id, kind, birth)
        .filter(|l| !l.is_empty())
        .map(|l| l.level(value, value2)))
}

async fn alert_if_needed(
    state: &AppState,
    profile_id: Uuid,
    kind: Kind,
    value: f64,
    value2: Option<f64>,
    level: Option<Level>,
) -> Result<(), ApiError> {
    let Some(level) = level.filter(|l| *l != Level::Normal) else {
        return Ok(());
    };
    if level == Level::Notice && recently_alerted(&state.db_pool, profile_id, kind).await? {
        return Ok(());
    }
    let message = alert_message(kind, value, value2, level);
    raise_alert(
        state,
        NewAlert { profile_id, kind: kind.key(), severity: level.key(), message: &message },
    )
    .await?;
    Ok(())
}

async fn recently_alerted(pool: &SqlPool, profile_id: Uuid, kind: Kind) -> Result<bool, ApiError> {
    let mut conn = pool.get().await?;
    let mut q = Query::new(
        r#"
        SELECT TOP 1 1 AS found FROM dbo.health_alerts
        WHERE profile_id = @P1 AND kind = @P2
          AND created_at > DATEADD(HOUR, -@P3, SYSDATETIMEOFFSET())
        "#,
    );
    q.bind(profile_id);
    q.bind(kind.key());
    q.bind(NOTICE_REPEAT_HOURS);
    let found = q.query(&mut conn).await?.into_row().await?;
    Ok(found.is_some())
}

// DELETE /api/v1/health/readings/{id}
pub async fn remove(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
) -> ApiResult {
    let reading_id = parse_id(&id)?;
    let profile_id = {
        let mut conn = state.db_pool.get().await?;
        let mut q = Query::new("SELECT profile_id FROM dbo.health_readings WHERE id = @P1");
        q.bind(reading_id);
        let row = q.query(&mut conn).await?.into_row().await?;
        row.and_then(|r| r.get::<Uuid, _>("profile_id"))
            .ok_or_else(ApiError::not_found)?
    };
    require(&state, &claims, &profile_id.to_string(), Access::Edit).await?;
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new("DELETE FROM dbo.health_readings WHERE id = @P1");
    q.bind(reading_id);
    q.execute(&mut conn).await?;
    drop(conn);
    notify_changed(&state, profile_id).await;
    Ok(StatusCode::NO_CONTENT.into_response())
}
