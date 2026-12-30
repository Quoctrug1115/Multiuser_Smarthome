//! Bật/tắt và cài đặt chế độ vắng nhà. Khách không dùng được và không biết nhà đang vắng.

use axum::{
    extract::State,
    response::{IntoResponse, Response},
    Json,
};
use serde::Deserialize;
use serde_json::{json, Value};
use std::sync::Arc;
use uuid::Uuid;

use super::health::{clock, parse_clock, ApiError, ApiResult};
use super::scene_controller::{run_scene, scene_exists, SceneRun};
use super::user_controller::{ensure_not_guest, ensure_owner_or_admin, resolve_tenant_id};
use crate::automation::load_targets;
use crate::models::user::Claims;
use crate::services::away::{self, Watching, GRACE_MINUTES};
use crate::AppState;

const MAX_LIGHTS: usize = 20;
/// Khung giờ ngắn hơn thì đèn gần như không có chỗ để lệch giờ.
const MIN_LIGHTS_MINUTES: i32 = 30;

async fn member_of(state: &AppState, claims: &Claims) -> Result<Uuid, Response> {
    ensure_not_guest(&state.db_pool, claims).await?;
    resolve_tenant_id(&state.db_pool, claims.sub).await
}

async fn respond(state: &AppState, owner: Uuid, scene: Option<SceneRun>) -> ApiResult {
    let mode = away::mode_of(&state.db_pool, owner).await?;
    let sensors = away::sensors_of(state, owner).await?;
    Ok(Json(json!({
        "is_on": mode.is_on,
        "started_at": mode.started_at.map(|t| t.to_rfc3339()),
        "started_by": mode.started_by,
        "grace_minutes": GRACE_MINUTES,
        "sensors": sensors.iter().map(|(chip, status)| json!({
            "rooms": chip.rooms,
            "status": match status {
                Watching::Yes => "ok",
                Watching::Offline => "offline",
                Watching::NoMotionSensor => "no_motion",
            },
        })).collect::<Vec<Value>>(),
        "settings": {
            "lights": mode.lights,
            "lights_from": clock(mode.lights_from),
            "lights_to": clock(mode.lights_to),
            "scene_id": mode.scene_id,
        },
        "scene_run": scene,
    }))
    .into_response())
}

// GET /api/v1/away
pub async fn get(claims: Claims, State(state): State<Arc<AppState>>) -> ApiResult {
    match member_of(&state, &claims).await {
        Ok(owner) => respond(&state, owner, None).await,
        Err(resp) => Ok(resp),
    }
}

#[derive(Deserialize)]
pub struct SwitchBody {
    is_on: bool,
}

// PUT /api/v1/away
pub async fn switch(
    claims: Claims,
    State(state): State<Arc<AppState>>,
    Json(body): Json<SwitchBody>,
) -> ApiResult {
    let owner = match member_of(&state, &claims).await {
        Ok(id) => id,
        Err(resp) => return Ok(resp),
    };
    let changed = away::switch(&state, owner, claims.sub, body.is_on).await?;
    // Tắt chế độ thì giữ nguyên đèn, để người vừa về không bị tối
    let mut scene = None;
    if changed && body.is_on {
        if let Some(id) = away::mode_of(&state.db_pool, owner).await?.scene_id {
            scene = run_scene(&state, owner, id, claims.sub).await?;
        }
    }
    respond(&state, owner, scene).await
}

#[derive(Deserialize)]
pub struct SettingsBody {
    lights: Vec<Uuid>,
    lights_from: String,
    lights_to: String,
    scene_id: Option<Uuid>,
}

// PUT /api/v1/away/settings
pub async fn save_settings(
    claims: Claims,
    State(state): State<Arc<AppState>>,
    Json(body): Json<SettingsBody>,
) -> ApiResult {
    if let Err(resp) = ensure_owner_or_admin(&state.db_pool, &claims).await {
        return Ok(resp);
    }
    let owner = match resolve_tenant_id(&state.db_pool, claims.sub).await {
        Ok(id) => id,
        Err(resp) => return Ok(resp),
    };
    let (from, to) = (parse_clock(&body.lights_from)?, parse_clock(&body.lights_to)?);
    if to - from < MIN_LIGHTS_MINUTES {
        return Err(ApiError::bad(format!(
            "Giờ tắt đèn phải sau giờ bật ít nhất {MIN_LIGHTS_MINUTES} phút, trong cùng một ngày"
        )));
    }
    let mut lights = body.lights;
    lights.sort();
    lights.dedup();
    if lights.len() > MAX_LIGHTS {
        return Err(ApiError::bad(format!("Chọn tối đa {MAX_LIGHTS} đèn")));
    }
    let targets = load_targets(&state, owner).await;
    let is_light = |id: &Uuid| {
        targets.iter().any(|t| t.id == *id && t.device_type.to_lowercase().contains("light"))
    };
    if !lights.iter().all(is_light) {
        return Err(ApiError::bad("Chỉ chọn được đèn trong nhà của bạn"));
    }
    if let Some(id) = body.scene_id {
        if !scene_exists(&state, owner, id).await? {
            return Err(ApiError::bad("Không tìm thấy kịch bản này"));
        }
    }
    let mut mode = away::mode_of(&state.db_pool, owner).await?;
    (mode.lights, mode.lights_from, mode.lights_to) = (lights, from, to);
    mode.scene_id = body.scene_id;
    away::save_settings(&state, &mode).await?;
    respond(&state, owner, None).await
}
