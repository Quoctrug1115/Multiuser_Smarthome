//! Danh sách API (Axum 0.8).

use axum::{
    routing::{delete, get, post, put},
    Router,
};
use std::sync::Arc;
use tower_http::cors::{Any, CorsLayer};

use crate::controllers::{
    activity_controller, ai_controller, auth_controller, automation_controller, away_controller, device_controller, energy_budget_controller,
    energy_controller,
    guest_controller, health, house_controller, room_controller, scene_controller, sos_controller, user_controller,
};
use crate::{ws, AppState};

pub fn build_router(state: Arc<AppState>) -> Router {
    let cors = CorsLayer::new()
        .allow_origin(Any)
        .allow_methods(Any)
        .allow_headers(Any);

    Router::new()
        .route("/ws", get(ws::socket::ws_handler))
        .route("/api/v1/auth/login", post(auth_controller::login))
        .route("/api/v1/auth/register", post(auth_controller::register))
        .route("/api/v1/auth/logout", post(auth_controller::logout))
        .route("/api/v1/auth/me", get(auth_controller::me))
        .route(
            "/api/v1/auth/forgot-password",
            post(auth_controller::forgot_password),
        )
        .route(
            "/api/v1/auth/reset-password",
            post(auth_controller::reset_password),
        )
        .route("/api/v1/devices", get(device_controller::get_devices))
        .route("/api/v1/devices", post(device_controller::create_device))
        .route(
            "/api/v1/devices/discover",
            get(device_controller::discover_devices),
        )
        .route(
            "/api/v1/devices/{id}",
            put(device_controller::update_device),
        )
        .route(
            "/api/v1/devices/{id}",
            delete(device_controller::delete_device),
        )
        .route(
            "/api/v1/devices/{id}/control",
            post(device_controller::control_device),
        )
        .route("/api/v1/activity", get(activity_controller::list))
        .route(
            "/api/v1/scenes",
            get(scene_controller::list).post(scene_controller::create),
        )
        .route(
            "/api/v1/scenes/{id}",
            put(scene_controller::update).delete(scene_controller::remove),
        )
        .route("/api/v1/scenes/{id}/run", post(scene_controller::run))
        .route(
            "/api/v1/automations",
            get(automation_controller::get_automations),
        )
        .route(
            "/api/v1/automations",
            post(automation_controller::create_automation),
        )
        .route(
            "/api/v1/automations/{id}",
            put(automation_controller::toggle_automation)
                .patch(automation_controller::toggle_automation)
                .delete(automation_controller::delete_automation),
        )
        .route(
            "/api/v1/automations/{id}/toggle",
            post(automation_controller::toggle_automation)
                .put(automation_controller::toggle_automation)
                .patch(automation_controller::toggle_automation),
        )
        .route("/api/v1/away", get(away_controller::get).put(away_controller::switch))
        .route("/api/v1/away/settings", put(away_controller::save_settings))
        .route(
            "/api/v1/energy/analytics",
            get(energy_controller::get_analytics),
        )
        .route(
            "/api/v1/energy/budget",
            get(energy_budget_controller::get).put(energy_budget_controller::save),
        )
        .route("/api/v1/users", get(user_controller::get_users))
        .route("/api/v1/users", post(user_controller::create_user))
        .route("/api/v1/users/{id}", put(user_controller::update_user))
        .route("/api/v1/users/{id}", delete(user_controller::delete_user))
        .route("/api/v1/ai/alerts", get(ai_controller::get_alerts))
        .route(
            "/api/v1/ai/simulate-anomaly",
            post(ai_controller::simulate_anomaly),
        )
        .route(
            "/api/v1/ai/suggestions",
            get(ai_controller::get_suggestions),
        )
        .route(
            "/api/v1/ai/suggestions/analyze",
            post(ai_controller::analyze_suggestions),
        )
        .route(
            "/api/v1/ai/suggestions/{id}/apply",
            post(ai_controller::apply_suggestion),
        )
        .route(
            "/api/v1/ai/suggestions/{id}/dismiss",
            post(ai_controller::dismiss_suggestion),
        )
        .route(
            "/api/v1/guests",
            get(guest_controller::get_guests).post(guest_controller::create_guest),
        )
        .route(
            "/api/v1/guests/{id}/revoke",
            post(guest_controller::revoke_guest),
        )
        .route(
            "/api/v1/houses",
            get(house_controller::get_houses).post(house_controller::create_house),
        )
        .route(
            "/api/v1/houses/{id}",
            put(house_controller::update_house).delete(house_controller::delete_house),
        )
        .route(
            "/api/v1/rooms",
            get(room_controller::get_rooms).post(room_controller::create_room),
        )
        .route(
            "/api/v1/rooms/{id}",
            put(room_controller::update_room).delete(room_controller::delete_room),
        )
        .route("/api/v1/sos", get(sos_controller::list))
        .route("/api/v1/sos/{id}/handle", post(sos_controller::handle))
        .route("/api/v1/push/devices", post(sos_controller::register_device))
        .nest("/api/v1/health", health::routes())
        .layer(cors)
        .with_state(state)
}
