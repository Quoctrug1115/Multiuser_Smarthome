//! Xu hướng 7 ngày qua so với mức thường ngày của chính người đó.

use axum::{
    extract::{Path, State},
    response::IntoResponse,
    Json,
};
use chrono::{DateTime, Duration, Utc};
use serde_json::{json, Value};
use std::sync::Arc;
use tiberius::Query;

use super::{require, ApiResult};
use crate::automation::{vietnam_now, vietnam_offset};
use crate::models::user::Claims;
use crate::services::health_access::Access;
use crate::services::health_rules::Kind;
use crate::services::health_trend::{trend, Sample, WINDOW_DAYS};
use crate::AppState;

// GET /api/v1/health/profiles/{id}/trends
/// Bỏ số giả lập, và bỏ số chép từ giấy khám vì đo ở phòng khám thường khác đo ở nhà.
pub async fn get(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
) -> ApiResult {
    let id = require(&state, &claims, &id, Access::View).await?;
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new(
        r#"
        SELECT TOP 5000 kind, [value], value2, source, measured_at FROM dbo.health_readings
        WHERE profile_id = @P1 AND measured_at >= @P2 AND source IN (N'manual', N'esp32')
        ORDER BY measured_at DESC
        "#,
    );
    q.bind(id);
    q.bind(Utc::now() - Duration::days(WINDOW_DAYS));
    let rows = q.query(&mut conn).await?.into_first_result().await?;
    let today = vietnam_now().date_naive();
    let trends: Vec<Value> = Kind::ALL
        .into_iter()
        .filter_map(|kind| {
            let samples: Vec<Sample> = rows
                .iter()
                .filter(|r| r.get::<&str, _>("kind") == Some(kind.key()))
                .filter_map(|r| {
                    let at: DateTime<Utc> = r.get("measured_at")?;
                    Some(Sample {
                        day: at.with_timezone(&vietnam_offset()).date_naive(),
                        value: r.get("value")?,
                        value2: r.get("value2"),
                        source: r.get::<&str, _>("source")?.to_string(),
                    })
                })
                .collect();
            let trend = trend(kind, &samples, today)?;
            Some(json!({
                "kind": kind.key(),
                "direction": trend.direction,
                "recent": trend.recent,
                "usual": trend.usual,
            }))
        })
        .collect();
    Ok(Json(trends).into_response())
}
