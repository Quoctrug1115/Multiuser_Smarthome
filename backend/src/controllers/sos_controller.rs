//! SOS và đăng ký nhận thông báo đẩy.

use axum::{
    extract::{Path, State},
    http::StatusCode,
    response::{IntoResponse, Response},
    Json,
};
use chrono::{DateTime, Utc};
use serde::Deserialize;
use serde_json::{json, Value};
use std::collections::HashMap;
use std::sync::Arc;
use tiberius::Query;
use uuid::Uuid;

use super::health::{ApiError, ApiResult};
use super::user_controller::{ensure_not_guest, resolve_tenant_id};
use crate::models::user::Claims;
use crate::services::health_access::ACCESS_CTE;
use crate::services::{push, sos};
use crate::AppState;

async fn member_tenant(state: &AppState, claims: &Claims) -> Result<Uuid, Response> {
    ensure_not_guest(&state.db_pool, claims).await?;
    resolve_tenant_id(&state.db_pool, claims.sub).await
}

// GET /api/v1/sos
/// SOS trong 24 giờ qua, kèm số liên hệ khẩn cấp mà người gọi được phép xem.
pub async fn list(claims: Claims, State(state): State<Arc<AppState>>) -> ApiResult {
    let tenant = match member_tenant(&state, &claims).await {
        Ok(id) => id,
        Err(resp) => return Ok(resp),
    };
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new(
        r#"
        SELECT TOP 20 s.id, s.chip_id, s.created_at, s.handled_at,
               COALESCE(NULLIF(TRIM(u.full_name), N''), NULLIF(TRIM(u.name), N''), u.email) AS handler,
               (SELECT STRING_AGG(x.name, N', ') FROM (
                    SELECT DISTINCT r.name FROM dbo.devices d
                    INNER JOIN dbo.rooms r ON d.room_id = r.id
                    INNER JOIN dbo.houses h ON r.house_id = h.id
                    WHERE COALESCE(d.owner_id, h.owner_id) = s.owner_id
                      AND LEFT(LOWER(LTRIM(d.mqtt_topic)), LEN(s.chip_id) + 11) = LOWER(N'smarthome/' + s.chip_id + N'/')
               ) x) AS rooms
        FROM dbo.sos_events s
        LEFT JOIN dbo.users u ON u.id = s.handled_by
        WHERE s.owner_id = @P1 AND s.created_at > DATEADD(HOUR, -24, SYSDATETIMEOFFSET())
        ORDER BY s.created_at DESC
        "#,
    );
    q.bind(tenant);
    let events = q.query(&mut conn).await?.into_first_result().await?;

    let mut q = Query::new(format!(
        r#"
        {ACCESS_CTE}
        SELECT p.full_name, p.emergency_name, p.emergency_phone, c.chip_id
        FROM dbo.health_profiles p
        INNER JOIN access x ON x.profile_id = p.id AND x.user_id = @P1
        LEFT JOIN dbo.health_care c ON c.profile_id = p.id
        WHERE p.emergency_phone IS NOT NULL
        ORDER BY p.full_name
        "#
    ));
    q.bind(claims.sub);
    let contacts = q.query(&mut conn).await?.into_first_result().await?;

    let time = |t: Option<DateTime<Utc>>| t.map(|t| t.to_rfc3339());
    let list: Vec<Value> = events
        .iter()
        .map(|r| {
            let chip = r.get::<&str, _>("chip_id").unwrap_or("");
            // Hồ sơ đang theo dõi bằng chính cảm biến này thì đưa lên đầu
            let is_here = |c: &&tiberius::Row| c.get::<&str, _>("chip_id").is_some_and(|x| x.eq_ignore_ascii_case(chip));
            let (here, others): (Vec<_>, Vec<_>) = contacts.iter().partition(is_here);
            let contacts: Vec<Value> = here
                .into_iter()
                .chain(others)
                .map(|c| {
                    json!({
                        "profile_name": c.get::<&str, _>("full_name"),
                        "name": c.get::<&str, _>("emergency_name"),
                        "phone": c.get::<&str, _>("emergency_phone"),
                    })
                })
                .collect();
            json!({
                "id": r.get::<Uuid, _>("id"),
                "chip_id": chip,
                "rooms": r.get::<&str, _>("rooms").unwrap_or(""),
                "created_at": time(r.get("created_at")),
                "handled_at": time(r.get("handled_at")),
                "handled_by": r.get::<&str, _>("handler"),
                "contacts": contacts,
            })
        })
        .collect();
    Ok(Json(list).into_response())
}

// POST /api/v1/sos/{id}/handle
/// "Tôi đang xử lý". Người bấm trước được ghi tên; người bấm sau nhận 409.
pub async fn handle(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
) -> ApiResult {
    let tenant = match member_tenant(&state, &claims).await {
        Ok(id) => id,
        Err(resp) => return Ok(resp),
    };
    let id = Uuid::parse_str(id.trim()).map_err(|_| ApiError::bad("Mã SOS không hợp lệ"))?;
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new(
        r#"
        UPDATE dbo.sos_events SET handled_by = @P3, handled_at = SYSDATETIMEOFFSET()
        WHERE id = @P1 AND owner_id = @P2 AND handled_at IS NULL
        "#,
    );
    q.bind(id);
    q.bind(tenant);
    q.bind(claims.sub);
    let updated: u64 = q.execute(&mut conn).await?.rows_affected().iter().sum();
    drop(conn);
    sos::notify(&state, tenant).await?;
    if updated == 0 {
        let error = "SOS này đã có người nhận hoặc không còn";
        return Ok((StatusCode::CONFLICT, Json(json!({ "error": error }))).into_response());
    }
    Ok(StatusCode::NO_CONTENT.into_response())
}

#[derive(Deserialize)]
pub struct DeviceBody {
    token: String,
}

// POST /api/v1/push/devices
/// App gửi mã FCM của điện thoại này sau khi đăng nhập. Đăng xuất thì tự xóa.
pub async fn register_device(
    claims: Claims,
    State(state): State<Arc<AppState>>,
    Json(body): Json<DeviceBody>,
) -> ApiResult {
    let token = body.token.trim();
    if token.is_empty() || token.len() > 400 || !token.is_ascii() {
        return Err(ApiError::bad("Mã thiết bị không hợp lệ"));
    }
    push::remember(&state.db_pool, token, claims.sub, claims.session_id).await?;
    Ok(Json(json!(HashMap::from([("enabled", state.push.is_some())]))).into_response())
}
