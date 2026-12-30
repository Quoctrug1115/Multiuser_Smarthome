//! Lịch sử bật/tắt thiết bị của cả nhà, đọc từ dbo.device_logs.

use axum::{
    extract::{Query as UrlQuery, State},
    response::IntoResponse,
    Json,
};
use chrono::{DateTime, SecondsFormat, Utc};
use serde::Deserialize;
use serde_json::{json, Value};
use std::sync::Arc;
use tiberius::Query;
use uuid::Uuid;

use super::health::{ApiError, ApiResult};
use super::user_controller::{ensure_not_guest, resolve_tenant_id};
use crate::models::user::Claims;
use crate::AppState;

const PAGE: i32 = 50;

#[derive(Deserialize)]
pub struct Params {
    device_id: Option<Uuid>,
    /// app, button, automation, scene, away hoặc ai.
    source: Option<String>,
    /// Lấy từ `next` của trang trước.
    cursor: Option<String>,
}

/// "2026-12-30T01:02:03.123Z_<id>". Có id để hai việc cùng một lúc không bị sót.
fn parse_cursor(text: &str) -> Option<(DateTime<Utc>, Uuid)> {
    let (time, id) = text.split_once('_')?;
    let time = DateTime::parse_from_rfc3339(time).ok()?.with_timezone(&Utc);
    Some((time, Uuid::parse_str(id).ok()?))
}

// GET /api/v1/activity
/// Mới nhất trước, mỗi trang 50 việc. Khách không xem được giờ giấc sinh hoạt của gia đình.
pub async fn list(
    claims: Claims,
    UrlQuery(params): UrlQuery<Params>,
    State(state): State<Arc<AppState>>,
) -> ApiResult {
    if let Err(resp) = ensure_not_guest(&state.db_pool, &claims).await {
        return Ok(resp);
    }
    let tenant = match resolve_tenant_id(&state.db_pool, claims.sub).await {
        Ok(id) => id,
        Err(resp) => return Ok(resp),
    };
    let cursor = match params.cursor.as_deref() {
        Some(text) => Some(parse_cursor(text).ok_or_else(|| ApiError::bad("Trang không hợp lệ"))?),
        None => None,
    };

    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new(
        r#"
        SELECT TOP (@P6) x.* FROM (
            SELECT l.id, l.device_id, l.created_at, d.name AS device, r.name AS room,
                   JSON_VALUE(l.data, '$.action') AS action,
                   JSON_VALUE(l.data, '$.rule') AS rule_name,
                   JSON_VALUE(l.data, '$.reason') AS reason,
                   CASE l.event_type
                        WHEN N'AUTOMATION' THEN N'automation'
                        WHEN N'AI_SUGGESTION' THEN N'ai'
                        WHEN N'SCENE' THEN N'scene'
                        WHEN N'AWAY' THEN N'away'
                        ELSE COALESCE(JSON_VALUE(l.data, '$.source'), N'app') END AS source,
                   COALESCE(NULLIF(TRIM(u.full_name), N''), NULLIF(TRIM(u.name), N''), u.email) AS person
            FROM dbo.device_logs l
            INNER JOIN dbo.devices d ON d.id = l.device_id
            LEFT JOIN dbo.rooms r ON r.id = d.room_id
            LEFT JOIN dbo.houses h ON h.id = r.house_id
            LEFT JOIN dbo.users u ON u.id = l.user_id
            WHERE COALESCE(d.owner_id, h.owner_id) = @P1
              AND (@P2 IS NULL OR l.device_id = @P2)
              AND (@P4 IS NULL OR l.created_at < @P4 OR (l.created_at = @P4 AND l.id < @P5))
        ) x
        WHERE @P3 IS NULL OR x.source = @P3
        ORDER BY x.created_at DESC, x.id DESC
        "#,
    );
    q.bind(tenant);
    q.bind(params.device_id);
    q.bind(params.source.filter(|s| !s.is_empty()));
    q.bind(cursor.map(|c| c.0));
    q.bind(cursor.map(|c| c.1));
    // Lấy dư một dòng để biết còn trang sau không
    q.bind(PAGE + 1);
    let mut rows = q.query(&mut conn).await?.into_first_result().await?;
    let has_more = rows.len() > PAGE as usize;
    rows.truncate(PAGE as usize);

    let time = |r: &tiberius::Row| {
        r.get::<DateTime<Utc>, _>("created_at")
            .map(|t| t.to_rfc3339_opts(SecondsFormat::Nanos, true))
    };
    let next = rows
        .last()
        .filter(|_| has_more)
        .and_then(|r| Some(format!("{}_{}", time(r)?, r.get::<Uuid, _>("id")?)));
    let items: Vec<Value> = rows
        .iter()
        .map(|r| {
            let text = |col: &str| r.get::<&str, _>(col);
            json!({
                "id": r.get::<Uuid, _>("id"),
                "device_id": r.get::<Uuid, _>("device_id"),
                "device": text("device"),
                "room": text("room"),
                "is_on": text("action") == Some("ON"),
                "source": text("source"),
                "person": text("person"),
                "rule": text("rule_name"),
                "reason": text("reason"),
                "created_at": time(r),
            })
        })
        .collect();
    Ok(Json(json!({ "items": items, "next": next })).into_response())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn doc_vi_tri_trang() {
        let id = Uuid::new_v4();
        let (time, parsed) = parse_cursor(&format!("2026-12-30T01:02:03.123456700Z_{id}")).unwrap();
        assert_eq!((time.timestamp_subsec_nanos(), parsed), (123_456_700, id));
        for wrong in ["", "abc", "2026-12-30T01:02:03Z", "2026-12-30T01:02:03Z_abc"] {
            assert!(parse_cursor(wrong).is_none(), "{wrong}");
        }
    }
}
