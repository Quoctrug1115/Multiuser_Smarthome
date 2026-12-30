//! Đo bằng cảm biến trên ESP32. Kết quả chỉ được lưu khi người dùng xác nhận.

use axum::{
    extract::{Path, State},
    http::StatusCode,
    response::IntoResponse,
    Json,
};
use chrono::Utc;
use serde::Deserialize;
use serde_json::{json, Value};
use std::sync::Arc;
use std::time::Instant;

use super::care::chips_of;
use super::readings::{store, Batch};
use super::{require, ApiError, ApiResult};
use crate::models::user::Claims;
use crate::mqtt::measure::send_command;
use crate::services::health_access::Access;
use crate::services::health_alerts::notify_changed;
use crate::AppState;

#[derive(Deserialize)]
pub struct StartBody {
    chip_id: String,
}

// POST /api/v1/health/profiles/{id}/measure
pub async fn start(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
    Json(body): Json<StartBody>,
) -> ApiResult {
    let profile_id = require(&state, &claims, &id, Access::Edit).await?;
    let chips = chips_of(&state, profile_id).await?;
    let (chip_id, _) = chips
        .iter()
        .find(|(chip, _)| chip.eq_ignore_ascii_case(body.chip_id.trim()))
        .ok_or_else(|| ApiError::bad("Máy đo này không thuộc nhà của bạn"))?;
    let started = state.measures.lock().await.start(chip_id, profile_id, claims.sub, Instant::now());
    let Some(session) = started else {
        let error = "Máy đo đang được người khác dùng. Hãy thử lại sau ít phút.";
        return Ok((StatusCode::CONFLICT, Json(json!({ "error": error }))).into_response());
    };
    send_command(&state, chip_id, "start", &session).await?;
    Ok((StatusCode::CREATED, Json(json!({ "id": session }))).into_response())
}

// GET /api/v1/health/measure/{id}
pub async fn get(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
) -> ApiResult {
    let session = state.measures.lock().await.view(&id, claims.sub, Instant::now());
    let s = session.ok_or_else(ApiError::not_found)?;
    Ok(Json(json!({
        "phase": s.phase.key(),
        "progress": s.progress,
        "simulated": s.simulated,
        "error": s.error,
        "values": s.values.iter().map(|(kind, v)| json!({ "kind": kind.key(), "value": v })).collect::<Vec<Value>>(),
    }))
    .into_response())
}

// POST /api/v1/health/measure/{id}/save
pub async fn save(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
) -> ApiResult {
    let session = state.measures.lock().await.take_done(&id, claims.sub);
    let session = session.ok_or_else(ApiError::not_found)?;
    // Quyền nhập giúp có thể đã bị thu hồi trong lúc đo
    let profile_id = require(&state, &claims, &session.profile_id.to_string(), Access::Edit).await?;
    let readings: Vec<_> = session.values.iter().map(|(kind, v)| (*kind, *v, None)).collect();
    // Số giả lập không được báo động cho người nhà
    let with_alerts = !session.simulated;
    let batch = Batch {
        profile_id,
        user_id: claims.sub,
        readings: &readings,
        note: None,
        source: session.source(),
        document_id: None,
        measured_at: Utc::now(),
        with_alerts,
    };
    let saved = store(&state, batch).await;
    if let Err(e) = saved {
        state.measures.lock().await.put_back(&id, session);
        return Err(e);
    }
    notify_changed(&state, profile_id).await;
    Ok(StatusCode::NO_CONTENT.into_response())
}

// DELETE /api/v1/health/measure/{id}
pub async fn cancel(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
) -> ApiResult {
    let chip = state.measures.lock().await.cancel(&id, claims.sub);
    if let Some(chip) = chip {
        send_command(&state, &chip, "cancel", &id).await?;
    }
    Ok(StatusCode::NO_CONTENT.into_response())
}
