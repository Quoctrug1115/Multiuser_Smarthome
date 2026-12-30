//! Kịch bản một chạm: một nút bật/tắt nhiều thiết bị, ví dụ "Đi ngủ" hay "Ra khỏi nhà".

use axum::{
    extract::{Path, State},
    http::StatusCode,
    response::{IntoResponse, Response},
    Json,
};
use serde::{Deserialize, Serialize};
use serde_json::{json, Value};
use std::sync::Arc;
use tiberius::Query;
use uuid::Uuid;

use super::health::{ApiError, ApiResult};
use crate::automation::{load_targets, send_power, Target};
use crate::controllers::user_controller::{
    ensure_not_guest, ensure_owner_or_admin, resolve_tenant_id,
};
use crate::models::user::Claims;
use crate::services::device_log::{log_device_event, SCENE};
use crate::{AppState, SqlPool};

const MAX_ACTIONS: usize = 50;

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq)]
struct Action {
    device_id: Uuid,
    is_on: bool,
}

#[derive(Deserialize)]
pub struct SceneBody {
    name: String,
    actions: Vec<Action>,
}

pub async fn ensure_scene_schema(pool: &SqlPool) {
    // actions: [{"device_id": "...", "is_on": false}]. Thiết bị đã xóa được bỏ qua khi đọc.
    let ddl = r#"
        IF OBJECT_ID(N'dbo.scenes', N'U') IS NULL
        BEGIN
            CREATE TABLE dbo.scenes (
                id UNIQUEIDENTIFIER PRIMARY KEY,
                owner_id UNIQUEIDENTIFIER NOT NULL REFERENCES dbo.users(id) ON DELETE CASCADE,
                name NVARCHAR(60) NOT NULL,
                actions NVARCHAR(MAX) NOT NULL CHECK (ISJSON(actions) = 1),
                created_at DATETIMEOFFSET NOT NULL DEFAULT SYSDATETIMEOFFSET()
            );
            CREATE INDEX idx_scenes_owner ON dbo.scenes(owner_id);
        END
    "#;
    let result = match pool.get().await {
        Ok(mut conn) => conn.execute(ddl, &[]).await.map(|_| ()).map_err(|e| e.to_string()),
        Err(e) => Err(e.to_string()),
    };
    if let Err(e) = result {
        eprintln!("❌ [SCENE] Không tạo được bảng kịch bản: {}", e);
    }
}

fn not_found() -> Response {
    (StatusCode::NOT_FOUND, Json(json!({ "error": "Không tìm thấy kịch bản này" }))).into_response()
}

/// Chủ hộ của người gọi, sau khi đã chặn người không được phép.
async fn tenant_of(state: &AppState, claims: &Claims, can_edit: bool) -> Result<Uuid, Response> {
    if can_edit {
        ensure_owner_or_admin(&state.db_pool, claims).await?;
    } else {
        ensure_not_guest(&state.db_pool, claims).await?;
    }
    resolve_tenant_id(&state.db_pool, claims.sub).await
}

/// Kiểm tra tên và danh sách thiết bị trước khi lưu.
fn validate(body: &SceneBody, devices: &[Target]) -> Result<(), String> {
    let name = body.name.trim();
    if name.is_empty() || name.chars().count() > 60 {
        return Err("Tên kịch bản cần từ 1 đến 60 ký tự".to_string());
    }
    if body.actions.is_empty() || body.actions.len() > MAX_ACTIONS {
        return Err(format!("Chọn từ 1 đến {MAX_ACTIONS} thiết bị"));
    }
    for (i, action) in body.actions.iter().enumerate() {
        if !devices.iter().any(|d| d.id == action.device_id) {
            return Err("Có thiết bị không thuộc nhà này hoặc không bật/tắt được".to_string());
        }
        if body.actions[..i].iter().any(|a| a.device_id == action.device_id) {
            return Err("Mỗi thiết bị chỉ chọn một lần".to_string());
        }
    }
    Ok(())
}

/// Ghép hành động với thiết bị còn tồn tại.
fn existing<'a>(actions: &'a [Action], devices: &'a [Target]) -> Vec<(&'a Target, bool)> {
    actions
        .iter()
        .filter_map(|a| Some((devices.iter().find(|d| d.id == a.device_id)?, a.is_on)))
        .collect()
}

// GET /api/v1/scenes
pub async fn list(claims: Claims, State(state): State<Arc<AppState>>) -> ApiResult {
    let tenant = match tenant_of(&state, &claims, false).await {
        Ok(id) => id,
        Err(resp) => return Ok(resp),
    };
    let devices = load_targets(&state, tenant).await;
    let mut conn = state.db_pool.get().await?;
    let mut q =
        Query::new("SELECT id, name, actions FROM dbo.scenes WHERE owner_id = @P1 ORDER BY created_at");
    q.bind(tenant);
    let rows = q.query(&mut conn).await?.into_first_result().await?;
    let scenes: Vec<Value> = rows
        .iter()
        .map(|r| {
            let actions: Vec<Action> =
                serde_json::from_str(r.get::<&str, _>("actions").unwrap_or("[]")).unwrap_or_default();
            json!({
                "id": r.get::<Uuid, _>("id"),
                "name": r.get::<&str, _>("name"),
                "actions": existing(&actions, &devices).iter().map(|(d, is_on)| json!({
                    "device_id": d.id,
                    "device": d.name,
                    "is_on": is_on,
                })).collect::<Vec<_>>(),
            })
        })
        .collect();
    Ok(Json(scenes).into_response())
}

// POST /api/v1/scenes
pub async fn create(
    claims: Claims,
    State(state): State<Arc<AppState>>,
    Json(body): Json<SceneBody>,
) -> ApiResult {
    save(&state, &claims, None, body).await
}

// PUT /api/v1/scenes/{id}
pub async fn update(
    claims: Claims,
    Path(id): Path<Uuid>,
    State(state): State<Arc<AppState>>,
    Json(body): Json<SceneBody>,
) -> ApiResult {
    save(&state, &claims, Some(id), body).await
}

async fn save(state: &AppState, claims: &Claims, id: Option<Uuid>, body: SceneBody) -> ApiResult {
    let tenant = match tenant_of(state, claims, true).await {
        Ok(id) => id,
        Err(resp) => return Ok(resp),
    };
    validate(&body, &load_targets(state, tenant).await).map_err(ApiError::bad)?;
    let scene_id = id.unwrap_or_else(Uuid::new_v4);
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new(match id {
        None => "INSERT INTO dbo.scenes (id, owner_id, name, actions) VALUES (@P1, @P2, @P3, @P4)",
        Some(_) => "UPDATE dbo.scenes SET name = @P3, actions = @P4 WHERE id = @P1 AND owner_id = @P2",
    });
    q.bind(scene_id);
    q.bind(tenant);
    q.bind(body.name.trim().to_string());
    q.bind(json!(body.actions).to_string());
    if q.execute(&mut conn).await?.total() == 0 {
        return Ok(not_found());
    }
    let status = if id.is_none() { StatusCode::CREATED } else { StatusCode::OK };
    Ok((status, Json(json!({ "id": scene_id }))).into_response())
}

// DELETE /api/v1/scenes/{id}
pub async fn remove(
    claims: Claims,
    Path(id): Path<Uuid>,
    State(state): State<Arc<AppState>>,
) -> ApiResult {
    let tenant = match tenant_of(&state, &claims, true).await {
        Ok(id) => id,
        Err(resp) => return Ok(resp),
    };
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new("DELETE FROM dbo.scenes WHERE id = @P1 AND owner_id = @P2");
    q.bind(id);
    q.bind(tenant);
    if q.execute(&mut conn).await?.total() == 0 {
        return Ok(not_found());
    }
    Ok(StatusCode::NO_CONTENT.into_response())
}

// POST /api/v1/scenes/{id}/run
/// Gửi lệnh tới mọi thiết bị đang online. Thiết bị mất kết nối được báo lại, không bỏ qua im lặng.
pub async fn run(
    claims: Claims,
    Path(id): Path<Uuid>,
    State(state): State<Arc<AppState>>,
) -> ApiResult {
    let tenant = match tenant_of(&state, &claims, false).await {
        Ok(id) => id,
        Err(resp) => return Ok(resp),
    };
    match run_scene(&state, tenant, id, claims.sub).await? {
        Some(ran) => Ok(Json(json!({ "sent": ran.sent, "missed": ran.missed })).into_response()),
        None => Ok(not_found()),
    }
}

#[derive(Serialize)]
pub struct SceneRun {
    pub name: String,
    pub sent: usize,
    /// Tên các thiết bị không liên lạc được.
    pub missed: Vec<String>,
}

pub async fn scene_exists(state: &AppState, tenant: Uuid, id: Uuid) -> Result<bool, String> {
    let mut conn = state.db_pool.get().await.map_err(|e| e.to_string())?;
    let mut q = Query::new("SELECT 1 AS found FROM dbo.scenes WHERE id = @P1 AND owner_id = @P2");
    q.bind(id);
    q.bind(tenant);
    let stream = q.query(&mut conn).await.map_err(|e| e.to_string())?;
    Ok(stream.into_row().await.map_err(|e| e.to_string())?.is_some())
}

/// Chạy kịch bản của nhà `tenant`. None khi không có kịch bản này.
pub async fn run_scene(
    state: &AppState,
    tenant: Uuid,
    id: Uuid,
    user: Uuid,
) -> Result<Option<SceneRun>, String> {
    let scene = {
        let mut conn = state.db_pool.get().await.map_err(|e| e.to_string())?;
        let mut q = Query::new("SELECT name, actions FROM dbo.scenes WHERE id = @P1 AND owner_id = @P2");
        q.bind(id);
        q.bind(tenant);
        let stream = q.query(&mut conn).await.map_err(|e| e.to_string())?;
        stream.into_row().await.map_err(|e| e.to_string())?
    };
    let Some(scene) = scene else {
        return Ok(None);
    };
    let name = scene.get::<&str, _>("name").unwrap_or("").to_string();
    let actions: Vec<Action> =
        serde_json::from_str(scene.get::<&str, _>("actions").unwrap_or("[]")).unwrap_or_default();

    let devices = load_targets(state, tenant).await;
    let mut result = SceneRun { name, sent: 0, missed: Vec::new() };
    for (device, is_on) in existing(&actions, &devices) {
        if !device.is_online || !send_power(state, device, is_on).await {
            result.missed.push(device.name.clone());
            continue;
        }
        result.sent += 1;
        // Thiết bị vốn đã đúng trạng thái thì vẫn gửi cho chắc, nhưng không ghi là có thay đổi
        if device.is_on != is_on {
            let data = json!({ "action": if is_on { "ON" } else { "OFF" }, "rule": result.name });
            log_device_event(&state.db_pool, device.id, SCENE, data, Some(user)).await;
        }
    }
    println!(
        "🎬 [SCENE] '{}': gửi {} thiết bị, {} không liên lạc được",
        result.name, result.sent, result.missed.len()
    );
    Ok(Some(result))
}

#[cfg(test)]
mod tests {
    use super::*;

    fn device(name: &str) -> Target {
        Target {
            id: Uuid::new_v4(),
            name: name.to_string(),
            device_type: "light".to_string(),
            mqtt_topic: String::new(),
            is_on: false,
            is_online: true,
        }
    }

    #[test]
    fn kiem_tra_truoc_khi_luu() {
        let devices = [device("Đèn"), device("Quạt")];
        let off = |d: &Target| Action { device_id: d.id, is_on: false };
        let body = |name: &str, actions: Vec<Action>| SceneBody { name: name.to_string(), actions };
        let all = || vec![off(&devices[0]), off(&devices[1])];
        assert!(validate(&body("Đi ngủ", all()), &devices).is_ok());
        assert!(validate(&body("  ", all()), &devices).is_err());
        assert!(validate(&body(&"a".repeat(61), all()), &devices).is_err());
        assert!(validate(&body("Trống", vec![]), &devices).is_err());
        assert!(validate(&body("Trùng", vec![off(&devices[0]), off(&devices[0])]), &devices).is_err());
        assert!(validate(&body("Nhà khác", vec![off(&device("Đèn"))]), &devices).is_err());
    }

    #[test]
    fn thiet_bi_da_xoa_thi_bo_qua() {
        let devices = [device("Đèn")];
        let actions = [
            Action { device_id: Uuid::new_v4(), is_on: true },
            Action { device_id: devices[0].id, is_on: true },
        ];
        let kept = existing(&actions, &devices);
        assert_eq!(kept.len(), 1);
        assert_eq!((kept[0].0.name.as_str(), kept[0].1), ("Đèn", true));
    }
}
