//! WebSocket `/ws?token=<JWT>`: đẩy sự kiện của đúng hộ gia đình và nhận lệnh bật/tắt.

use axum::{
    extract::{
        ws::{Message, WebSocket, WebSocketUpgrade},
        Query, State,
    },
    http::StatusCode,
    response::{IntoResponse, Response},
};
use rumqttc::QoS;
use std::collections::HashMap;
use std::sync::Arc;
use std::time::Duration;
use tokio::sync::broadcast;
use uuid::Uuid;

use crate::services::auth_service::decode_jwt;
use crate::services::device_log::{log_device_event, MANUAL_CONTROL};
use crate::services::rbac_service::can_control_device;
use crate::services::session::active_role;
use crate::models::user::Claims;
use crate::{AppState, SqlPool};

/// Kết nối đang mở cũng phải ngắt khi phiên bị hủy hoặc tài khoản bị khóa.
const SESSION_CHECK: Duration = Duration::from_secs(60);

/// Người dùng của một kết nối WebSocket.
#[derive(Clone)]
struct WsUser {
    id: Uuid,
    tenant: Uuid,
    claims: Claims,
}

/// Tenant = owner_id của user (Owner thì tenant chính là id của mình).
async fn resolve_ws_tenant(pool: &SqlPool, user_id: Uuid) -> Option<Uuid> {
    let mut conn = pool.get().await.ok()?;
    let mut q = tiberius::Query::new("SELECT TOP 1 owner_id FROM dbo.users WHERE id = @P1");
    q.bind(user_id);
    let row = q.query(&mut conn).await.ok()?.into_row().await.ok()??;
    Some(row.get::<Uuid, _>("owner_id").unwrap_or(user_id))
}

/// Chỉ gửi sự kiện ghi rõ thuộc hộ của người nhận. Sự kiện không ghi chủ hộ thì không gửi cho ai.
/// Sự kiện có `user_ids` là chuyện riêng (sức khỏe): chỉ những người đó nhận, kể cả khi cùng hộ.
fn event_visible_to(msg: &str, tenant: Uuid, user_id: Uuid) -> bool {
    let Ok(v) = serde_json::from_str::<serde_json::Value>(msg) else {
        return false;
    };
    if let Some(users) = v.get("data").and_then(|d| d.get("user_ids")) {
        let user_str = user_id.to_string();
        return users.as_array().is_some_and(|list| {
            list.iter()
                .filter_map(|u| u.as_str())
                .any(|u| u.eq_ignore_ascii_case(&user_str))
        });
    }
    let tenant_str = tenant.to_string();
    if let Some(owners) = v
        .get("data")
        .and_then(|d| d.get("owner_ids"))
        .and_then(|arr| arr.as_array())
    {
        if !owners.is_empty() {
            return owners
                .iter()
                .filter_map(|o| o.as_str())
                .any(|o| o.eq_ignore_ascii_case(&tenant_str));
        }
    }
    match v
        .get("data")
        .and_then(|d| d.get("owner_id"))
        .and_then(|o| o.as_str())
    {
        Some(owner) => owner.eq_ignore_ascii_case(&tenant_str),
        None => false,
    }
}

pub async fn ws_handler(
    ws: WebSocketUpgrade,
    Query(params): Query<HashMap<String, String>>,
    State(state): State<Arc<AppState>>,
) -> Response {
    let token = params.get("token").map_or("", |t| t.trim());
    let Some(claims) = decode_jwt(token) else {
        return (
            StatusCode::UNAUTHORIZED,
            "Thiếu token hoặc token đã hết hạn: kết nối /ws?token=<JWT>",
        )
            .into_response();
    };
    if !matches!(active_role(&state.db_pool, &claims).await, Ok(Some(_))) {
        return (StatusCode::UNAUTHORIZED, "Phiên đăng nhập đã hết hạn").into_response();
    }
    let Some(tenant) = resolve_ws_tenant(&state.db_pool, claims.sub).await else {
        return (StatusCode::UNAUTHORIZED, "Tài khoản không tồn tại").into_response();
    };
    let user = WsUser {
        id: claims.sub,
        tenant,
        claims,
    };

    ws.on_upgrade(move |socket| handle_socket(socket, state, user))
}

async fn handle_socket(mut socket: WebSocket, state: Arc<AppState>, user: WsUser) {
    let mut rx = state.tx.subscribe();

    let cached_sensor = state.latest_sensor.read().await.get(&user.tenant).cloned();
    if let Some(sensor) = cached_sensor {
        let _ = socket.send(Message::Text(sensor.to_string().into())).await;
    }

    let mut session_check = tokio::time::interval(SESSION_CHECK);
    session_check.tick().await; // lần đầu trả về ngay, phiên vừa được kiểm tra khi kết nối

    loop {
        tokio::select! {
            _ = session_check.tick() => {
                // Lỗi CSDL tạm thời thì giữ kết nối, lần sau kiểm tra lại
                if matches!(active_role(&state.db_pool, &user.claims).await, Ok(None)) {
                    break;
                }
            }
            // Server -> Client: chỉ gửi sự kiện thuộc đúng hộ gia đình
            res = rx.recv() => {
                match res {
                    Ok(msg) => {
                        if !event_visible_to(&msg, user.tenant, user.id) {
                            continue;
                        }
                        if socket.send(Message::Text(msg.into())).await.is_err() {
                            break;
                        }
                    }
                    Err(broadcast::error::RecvError::Lagged(_)) => continue,
                    Err(_) => break,
                }
            }
            // Client -> Server
            incoming = socket.recv() => {
                match incoming {
                    Some(Ok(Message::Text(text))) => {
                        // [FIX #8] Không echo mọi text của client cho tất cả client khác.
                        let Ok(cmd_json) = serde_json::from_str::<serde_json::Value>(&text) else { continue };
                        if cmd_json.get("action").and_then(|v| v.as_str()) != Some("TOGGLE_DEVICE") {
                            continue;
                        }
                        let tenant_id = user.tenant;
                        let Some(dev_id_str) = cmd_json.get("device_id").and_then(|v| v.as_str()) else { continue };
                        let Ok(dev_uuid) = Uuid::parse_str(dev_id_str.trim()) else { continue };
                        let next_on = cmd_json.get("is_on").and_then(|v| v.as_bool()).unwrap_or(false);
                        let cmd_str = if next_on { "ON" } else { "OFF" };

                        if !matches!(can_control_device(&state.db_pool, user.id, dev_uuid).await, Ok(true)) {
                            eprintln!("⛔ [WS TOGGLE] Tài khoản không có quyền điều khiển thiết bị {}", dev_uuid);
                            continue;
                        }

                        let Ok(mut conn) = state.db_pool.get().await else { continue };
                        let mut q = tiberius::Query::new(
                            r#"
                            SELECT TOP 1 d.mqtt_topic
                            FROM dbo.devices d
                            LEFT JOIN dbo.rooms r ON d.room_id = r.id
                            LEFT JOIN dbo.houses h ON r.house_id = h.id
                            WHERE d.id = @P1 AND (d.owner_id = @P2 OR h.owner_id = @P2)
                            "#,
                        );
                        q.bind(dev_uuid);
                        q.bind(tenant_id);

                        let topic = match q.query(&mut conn).await {
                            Ok(stream) => match stream.into_row().await {
                                Ok(Some(row)) => row.get::<&str, _>("mqtt_topic").unwrap_or("").to_string(),
                                _ => {
                                    eprintln!("⛔ [WS TOGGLE] Thiết bị {} không thuộc tenant {}", dev_uuid, tenant_id);
                                    continue;
                                }
                            },
                            Err(e) => {
                                eprintln!("❌ [WS TOGGLE] SQL lỗi: {}", e);
                                continue;
                            }
                        };

                        // [FIX #3/#6] Chỉ gửi lệnh tới /control. KHÔNG ghi DB / broadcast lạc quan:
                        // trạng thái chỉ đổi khi ESP32 phản hồi /state (state ACK) -> UI luôn đúng phần cứng.
                        if !topic.trim().is_empty() {
                            let ctrl_topic = format!("{}/control", topic.trim_end_matches('/'));
                            let _ = state
                                .mqtt_client
                                .publish(&ctrl_topic, QoS::AtLeastOnce, false, cmd_str.as_bytes())
                                .await;
                            println!("📤 [WS TOGGLE] {} -> {}", ctrl_topic, cmd_str);
                            log_device_event(
                                &state.db_pool,
                                dev_uuid,
                                MANUAL_CONTROL,
                                serde_json::json!({ "action": cmd_str, "source": "app" }),
                                Some(user.id),
                            )
                            .await;
                        }
                    }
                    Some(Ok(Message::Close(_))) | Some(Err(_)) | None => break,
                    _ => {}
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const ANY: Uuid = Uuid::nil();

    #[test]
    fn su_kien_chi_den_dung_ho() {
        let (mine, other) = (Uuid::new_v4(), Uuid::new_v4());
        let one = serde_json::json!({ "data": { "owner_id": mine } }).to_string();
        assert!(event_visible_to(&one, mine, ANY));
        assert!(!event_visible_to(&one, other, ANY));

        let many = serde_json::json!({ "data": { "owner_ids": [mine, other] } }).to_string();
        assert!(event_visible_to(&many, other, ANY));
        assert!(!event_visible_to(&many, Uuid::new_v4(), ANY));
    }

    #[test]
    fn su_kien_khong_ro_chu_thi_khong_gui() {
        let tenant = Uuid::new_v4();
        for msg in [
            r#"{"type":"SENSOR_UPDATE","data":{"owner_id":null,"owner_ids":[]}}"#,
            r#"{"type":"AI_ALERT","data":{}}"#,
            "không phải json",
        ] {
            assert!(!event_visible_to(msg, tenant, ANY), "{msg}");
        }
    }

    #[test]
    fn su_kien_rieng_chi_den_nguoi_duoc_xem() {
        let (tenant, viewer) = (Uuid::new_v4(), Uuid::new_v4());
        let msg = serde_json::json!({ "data": { "owner_id": tenant, "user_ids": [viewer] } }).to_string();
        assert!(event_visible_to(&msg, tenant, viewer));
        assert!(!event_visible_to(&msg, tenant, tenant));

        let nobody = serde_json::json!({ "data": { "owner_id": tenant, "user_ids": [] } }).to_string();
        assert!(!event_visible_to(&nobody, tenant, viewer));
    }
}
