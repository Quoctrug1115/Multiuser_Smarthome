//! Đơn giá và hạn mức tiền điện của nhà.

use axum::{
    extract::State,
    response::{IntoResponse, Response},
    Json,
};
use serde::Deserialize;
use serde_json::json;
use std::sync::Arc;
use uuid::Uuid;

use super::health::{ApiError, ApiResult};
use super::user_controller::{ensure_not_guest, ensure_owner_or_admin, resolve_tenant_id};
use crate::automation::vietnam_now;
use crate::models::user::Claims;
use crate::services::energy_budget::{self, Settings, DEFAULT_UNIT_PRICE};
use crate::AppState;

#[derive(Deserialize)]
pub struct BudgetPayload {
    pub unit_price: f64,
    /// Trống là không đặt hạn mức.
    pub monthly_limit: Option<f64>,
}

async fn respond(state: &AppState, owner: Uuid) -> ApiResult {
    let report = energy_budget::report(&state.db_pool, owner, vietnam_now()).await?;
    let status = match (report.settings.monthly_limit, report.level()) {
        (None, _) => "none",
        (_, 100) => "over",
        (_, 80) => "near",
        _ => "ok",
    };
    Ok(Json(json!({
        "month": report.month.format("%m/%Y").to_string(),
        "unit_price": report.settings.unit_price,
        "default_unit_price": DEFAULT_UNIT_PRICE,
        "monthly_limit": report.settings.monthly_limit,
        "used_kwh": report.used_kwh,
        "used_cost": report.used_cost.round(),
        "forecast_cost": report.forecast_cost.map(f64::round),
        "percent": report.percent(),
        "status": status,
    }))
    .into_response())
}

// GET /api/v1/energy/budget
pub async fn get(claims: Claims, State(state): State<Arc<AppState>>) -> ApiResult {
    let owner = match member_owner(&state, &claims).await {
        Ok(id) => id,
        Err(resp) => return Ok(resp),
    };
    respond(&state, owner).await
}

async fn member_owner(state: &AppState, claims: &Claims) -> Result<Uuid, Response> {
    ensure_not_guest(&state.db_pool, claims).await?;
    resolve_tenant_id(&state.db_pool, claims.sub).await
}

// PUT /api/v1/energy/budget
pub async fn save(
    claims: Claims,
    State(state): State<Arc<AppState>>,
    Json(payload): Json<BudgetPayload>,
) -> ApiResult {
    if let Err(resp) = ensure_owner_or_admin(&state.db_pool, &claims).await {
        return Ok(resp);
    }
    let owner = match resolve_tenant_id(&state.db_pool, claims.sub).await {
        Ok(id) => id,
        Err(resp) => return Ok(resp),
    };
    if !(100.0..=100_000.0).contains(&payload.unit_price) {
        return Err(ApiError::bad("Đơn giá phải từ 100 đến 100.000 đ/kWh"));
    }
    if payload.monthly_limit.is_some_and(|l| !(1_000.0..=1_000_000_000.0).contains(&l)) {
        return Err(ApiError::bad("Hạn mức phải từ 1.000 đến 1.000.000.000 đ, hoặc để trống"));
    }
    let settings = Settings { unit_price: payload.unit_price, monthly_limit: payload.monthly_limit };
    energy_budget::save(&state.db_pool, owner, &settings).await?;
    // Hạn mức mới có thể đã bị vượt sẵn: báo ngay thay vì chờ lượt kiểm tra sau
    if let Err(e) = energy_budget::check(&state, owner).await {
        eprintln!("❌ [ENERGY] {}", e);
    }
    respond(&state, owner).await
}
