use axum::{
    extract::{Path, State},
    http::StatusCode,
    response::{IntoResponse, Response},
    Json,
};
use serde::Deserialize;
use serde_json::{json, Value};
use std::sync::Arc;
use tiberius::Query;
use uuid::Uuid;

use crate::controllers::user_controller::{
    create_sub_user, ensure_owner_or_admin, resolve_tenant_id, CreateUserPayload,
};
use crate::models::user::Claims;
use crate::AppState;

const DEFAULT_HOURS: i32 = 24;
const MAX_HOURS: i32 = 24 * 30;

#[derive(Deserialize)]
pub struct CreateGuestPayload {
    #[serde(flatten)]
    pub user: CreateUserPayload,
    pub duration_hours: Option<i32>,
}

fn server_error(e: impl std::fmt::Display) -> Response {
    (
        StatusCode::INTERNAL_SERVER_ERROR,
        Json(json!({ "error": format!("Lỗi SQL Server: {}", e) })),
    )
        .into_response()
}

// GET /api/v1/guests
pub async fn get_guests(claims: Claims, State(state): State<Arc<AppState>>) -> Response {
    if let Err(resp) = ensure_owner_or_admin(&state.db_pool, &claims).await {
        return resp;
    }
    let tenant_id = match resolve_tenant_id(&state.db_pool, claims.sub).await {
        Ok(id) => id,
        Err(resp) => return resp,
    };
    let mut conn = match state.db_pool.get().await {
        Ok(c) => c,
        Err(e) => return server_error(e),
    };

    let mut q = Query::new(
        r#"
        SELECT u.id,
               COALESCE(u.full_name, u.name, u.email) AS guest_name,
               d.name AS device_name,
               FORMAT(g.valid_until AT TIME ZONE 'SE Asia Standard Time', 'HH:mm dd/MM/yyyy') AS expiry_time,
               CASE WHEN g.is_revoked = 1 THEN N'REVOKED'
                    WHEN g.valid_until < SYSDATETIMEOFFSET() THEN N'EXPIRED'
                    ELSE N'ACTIVE' END AS status
        FROM dbo.guest_access g
        INNER JOIN dbo.users u ON g.guest_id = u.id
        INNER JOIN dbo.devices d ON g.device_id = d.id
        WHERE u.owner_id = @P1
        ORDER BY g.valid_until DESC, guest_name, device_name
        "#,
    );
    q.bind(tenant_id);
    let rows = match q.query(&mut conn).await {
        Ok(stream) => stream.into_first_result().await.unwrap_or_default(),
        Err(e) => return server_error(e),
    };
    let list: Vec<Value> = rows
        .iter()
        .map(|row| {
            let text = |col: &str| row.get::<&str, _>(col).unwrap_or("").to_string();
            json!({
                "id": row.get::<Uuid, _>("id").map(|u| u.to_string()),
                "guest_name": text("guest_name"),
                "device_name": text("device_name"),
                "expiry_time": text("expiry_time"),
                "status": text("status"),
            })
        })
        .collect();
    Json(list).into_response()
}

// POST /api/v1/guests
/// Tạo tài khoản Khách và cho điều khiển các thiết bị hiện có của hộ trong `duration_hours` giờ.
/// Hết hạn thì khách vẫn đăng nhập xem được nhưng không bật/tắt được nữa.
pub async fn create_guest(
    claims: Claims,
    State(state): State<Arc<AppState>>,
    Json(mut payload): Json<CreateGuestPayload>,
) -> Response {
    if let Err(resp) = ensure_owner_or_admin(&state.db_pool, &claims).await {
        return resp;
    }
    let tenant_id = match resolve_tenant_id(&state.db_pool, claims.sub).await {
        Ok(id) => id,
        Err(resp) => return resp,
    };
    let hours = payload.duration_hours.unwrap_or(DEFAULT_HOURS);
    if !(1..=MAX_HOURS).contains(&hours) {
        return (
            StatusCode::BAD_REQUEST,
            Json(json!({ "error": format!("Thời hạn phải từ 1 đến {} giờ", MAX_HOURS) })),
        )
            .into_response();
    }

    payload.user.role = Some("Guest".to_string());
    payload.user.role_name = None;
    let (guest_id, mut body) = match create_sub_user(&state.db_pool, tenant_id, payload.user).await {
        Ok(created) => created,
        Err(resp) => return resp,
    };

    let mut conn = match state.db_pool.get().await {
        Ok(c) => c,
        Err(e) => return server_error(e),
    };
    let mut q = Query::new(
        r#"
        INSERT INTO dbo.guest_access (id, guest_id, device_id, valid_from, valid_until, is_revoked)
        SELECT NEWID(), @P1, d.id, SYSDATETIMEOFFSET(), DATEADD(HOUR, @P3, SYSDATETIMEOFFSET()), 0
        FROM dbo.devices d
        LEFT JOIN dbo.rooms r ON d.room_id = r.id
        LEFT JOIN dbo.houses h ON r.house_id = h.id
        WHERE COALESCE(d.owner_id, h.owner_id) = @P2
          AND LOWER(d.device_type) NOT IN (N'sensor', N'dht22')
        "#,
    );
    q.bind(guest_id);
    q.bind(tenant_id);
    q.bind(hours);
    match q.execute(&mut conn).await {
        Ok(result) => {
            body["duration_hours"] = json!(hours);
            body["device_count"] = json!(result.rows_affected().iter().sum::<u64>());
            (StatusCode::CREATED, Json(body)).into_response()
        }
        Err(e) => (
            StatusCode::INTERNAL_SERVER_ERROR,
            Json(json!({
                "error": format!("Đã tạo tài khoản nhưng chưa cấp được quyền điều khiển: {}", e)
            })),
        )
            .into_response(),
    }
}

// POST /api/v1/guests/{id}/revoke - id là id tài khoản khách
pub async fn revoke_guest(
    claims: Claims,
    Path(id): Path<Uuid>,
    State(state): State<Arc<AppState>>,
) -> Response {
    if let Err(resp) = ensure_owner_or_admin(&state.db_pool, &claims).await {
        return resp;
    }
    let tenant_id = match resolve_tenant_id(&state.db_pool, claims.sub).await {
        Ok(id) => id,
        Err(resp) => return resp,
    };
    let mut conn = match state.db_pool.get().await {
        Ok(c) => c,
        Err(e) => return server_error(e),
    };
    let mut q = Query::new(
        r#"
        UPDATE g SET g.is_revoked = 1
        FROM dbo.guest_access g
        INNER JOIN dbo.users u ON g.guest_id = u.id
        WHERE g.guest_id = @P1 AND u.owner_id = @P2 AND g.is_revoked = 0
        "#,
    );
    q.bind(id);
    q.bind(tenant_id);
    match q.execute(&mut conn).await {
        Ok(result) if result.rows_affected().iter().sum::<u64>() > 0 => {
            Json(json!({ "status": "success", "message": "Đã thu hồi quyền điều khiển của khách" }))
                .into_response()
        }
        Ok(_) => (
            StatusCode::NOT_FOUND,
            Json(json!({ "error": "Không tìm thấy quyền nào còn hiệu lực của khách này" })),
        )
            .into_response(),
        Err(e) => server_error(e),
    }
}
