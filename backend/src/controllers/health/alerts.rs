use axum::{
    extract::{Path, State},
    http::StatusCode,
    response::IntoResponse,
    Json,
};
use chrono::{DateTime, Utc};
use serde_json::{json, Value};
use std::sync::Arc;
use tiberius::Query;
use uuid::Uuid;

use super::{parse_id, require, ApiError, ApiResult};
use crate::models::user::Claims;
use crate::services::health_access::{Access, ACCESS_CTE};
use crate::services::health_alerts::notify_changed;
use crate::AppState;

// GET /api/v1/health/alerts
/// Cảnh báo 30 ngày gần đây của mọi hồ sơ mà người gọi được xem.
pub async fn list(claims: Claims, State(state): State<Arc<AppState>>) -> ApiResult {
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new(format!(
        r#"
        {ACCESS_CTE}
        SELECT TOP 50 a.id, a.profile_id, p.full_name, a.kind, a.severity, a.message, a.created_at,
               a.acked_at, COALESCE(NULLIF(TRIM(u.full_name), N''), NULLIF(TRIM(u.name), N''), u.email) AS acked_name
        FROM dbo.health_alerts a
        INNER JOIN access x ON x.profile_id = a.profile_id AND x.user_id = @P1
        INNER JOIN dbo.health_profiles p ON p.id = a.profile_id
        LEFT JOIN dbo.users u ON u.id = a.acked_by
        WHERE a.created_at > DATEADD(DAY, -30, SYSDATETIMEOFFSET())
        ORDER BY a.created_at DESC
        "#
    ));
    q.bind(claims.sub);
    let rows = q.query(&mut conn).await?.into_first_result().await?;
    let time = |t: Option<DateTime<Utc>>| t.map(|t| t.to_rfc3339());
    let list: Vec<Value> = rows
        .iter()
        .map(|r| {
            json!({
                "id": r.get::<Uuid, _>("id"),
                "profile_id": r.get::<Uuid, _>("profile_id"),
                "profile_name": r.get::<&str, _>("full_name"),
                "kind": r.get::<&str, _>("kind"),
                "severity": r.get::<&str, _>("severity"),
                "message": r.get::<&str, _>("message"),
                "created_at": time(r.get("created_at")),
                "acked_at": time(r.get("acked_at")),
                "acked_by": r.get::<&str, _>("acked_name"),
            })
        })
        .collect();
    Ok(Json(list).into_response())
}

// POST /api/v1/health/alerts/{id}/ack
pub async fn acknowledge(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
) -> ApiResult {
    let alert_id = parse_id(&id)?;
    let profile_id = {
        let mut conn = state.db_pool.get().await?;
        let mut q = Query::new("SELECT profile_id FROM dbo.health_alerts WHERE id = @P1");
        q.bind(alert_id);
        let row = q.query(&mut conn).await?.into_row().await?;
        row.and_then(|r| r.get::<Uuid, _>("profile_id"))
            .ok_or_else(ApiError::not_found)?
    };
    require(&state, &claims, &profile_id.to_string(), Access::View).await?;
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new(
        r#"
        UPDATE dbo.health_alerts SET acked_by = @P2, acked_at = SYSDATETIMEOFFSET()
        WHERE id = @P1 AND acked_at IS NULL
        "#,
    );
    q.bind(alert_id);
    q.bind(claims.sub);
    q.execute(&mut conn).await?;
    drop(conn);
    notify_changed(&state, profile_id).await;
    Ok(StatusCode::NO_CONTENT.into_response())
}
