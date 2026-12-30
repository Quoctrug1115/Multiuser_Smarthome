//! API theo dõi sức khỏe: /api/v1/health/...

pub mod alerts;
pub mod appointments;
pub mod care;
pub mod documents;
pub mod measure;
pub mod medications;
pub mod profiles;
pub mod readings;
pub mod report;
pub mod sharing;
pub mod thresholds;
pub mod trends;

pub use care::{clock, parse_clock};

use axum::{
    extract::DefaultBodyLimit,
    http::StatusCode,
    response::{IntoResponse, Response},
    routing::{delete, get, post, put},
    Json, Router,
};
use serde_json::json;
use std::sync::Arc;
use uuid::Uuid;

use crate::models::user::Claims;
use crate::services::health_access::{access_of, Access};
use crate::AppState;

pub fn routes() -> Router<Arc<AppState>> {
    Router::new()
        .route("/members", get(sharing::get_members))
        .route("/profiles", get(profiles::list).post(profiles::create))
        .route("/profiles/{id}", put(profiles::update).delete(profiles::remove))
        .route("/profiles/{id}/export", get(profiles::export))
        .route("/profiles/{id}/report", get(report::get))
        .route("/profiles/{id}/trends", get(trends::get))
        .route("/profiles/{id}/viewers", get(sharing::get_viewers).put(sharing::set_viewers))
        .route("/profiles/{id}/thresholds", get(thresholds::list).put(thresholds::save))
        .route("/profiles/{id}/readings", get(readings::list).post(readings::create))
        .route("/readings/{id}", delete(readings::remove))
        .route("/profiles/{id}/medications", get(medications::list).post(medications::create))
        .route("/profiles/{id}/doses", get(medications::today))
        .route("/medications/{id}", put(medications::update).delete(medications::remove))
        .route("/medications/{id}/doses", post(medications::mark))
        .route("/medications/{id}/stock", post(medications::set_stock))
        .route(
            "/profiles/{id}/documents",
            get(documents::list)
                .post(documents::create)
                .layer(DefaultBodyLimit::max(documents::MAX_BODY_BYTES)),
        )
        .route("/documents/{id}", delete(documents::remove))
        .route("/documents/{id}/image", get(documents::image))
        .route("/profiles/{id}/appointments", get(appointments::list).post(appointments::create))
        .route("/appointments/{id}", put(appointments::update).delete(appointments::remove))
        .route("/profiles/{id}/care", get(care::get).put(care::save))
        .route("/profiles/{id}/measure", post(measure::start))
        .route("/measure/{id}", get(measure::get).delete(measure::cancel))
        .route("/measure/{id}/save", post(measure::save))
        .route("/alerts", get(alerts::list))
        .route("/alerts/{id}/ack", post(alerts::acknowledge))
}

/// Lỗi trả về cho app, luôn ở dạng `{ "error": "..." }`.
pub struct ApiError(StatusCode, String);

pub type ApiResult = Result<Response, ApiError>;

impl ApiError {
    pub fn bad(message: impl Into<String>) -> Self {
        ApiError(StatusCode::BAD_REQUEST, message.into())
    }

    fn not_found() -> Self {
        ApiError(StatusCode::NOT_FOUND, "Không tìm thấy hồ sơ sức khỏe".to_string())
    }
}

impl IntoResponse for ApiError {
    fn into_response(self) -> Response {
        (self.0, Json(json!({ "error": self.1 }))).into_response()
    }
}

impl From<String> for ApiError {
    fn from(e: String) -> Self {
        // Chi tiết lỗi chỉ in ở máy chủ, tránh lộ dữ liệu sức khỏe trong thông báo lỗi
        eprintln!("❌ [HEALTH] {}", e);
        ApiError(StatusCode::INTERNAL_SERVER_ERROR, "Lỗi máy chủ, vui lòng thử lại".to_string())
    }
}

impl From<tiberius::error::Error> for ApiError {
    fn from(e: tiberius::error::Error) -> Self {
        e.to_string().into()
    }
}

impl<E: std::error::Error + 'static> From<bb8::RunError<E>> for ApiError {
    fn from(e: bb8::RunError<E>) -> Self {
        e.to_string().into()
    }
}

fn parse_id(id: &str) -> Result<Uuid, ApiError> {
    Uuid::parse_str(id.trim()).map_err(|_| ApiError::not_found())
}

/// Đọc id hồ sơ và kiểm tra quyền. Không có quyền xem thì trả 404 như hồ sơ không tồn tại.
async fn require(
    state: &AppState,
    claims: &Claims,
    profile_id: &str,
    needed: Access,
) -> Result<Uuid, ApiError> {
    let id = parse_id(profile_id)?;
    match access_of(&state.db_pool, claims.sub, id).await? {
        Some(access) if access >= needed => Ok(id),
        Some(_) => Err(ApiError(
            StatusCode::FORBIDDEN,
            "Bạn chưa được cho phép thực hiện thao tác này với hồ sơ này".to_string(),
        )),
        None => Err(ApiError::not_found()),
    }
}

/// Cắt khoảng trắng; chuỗi rỗng coi như không nhập. Quá dài thì báo lỗi thay vì cắt bớt.
fn clean(text: Option<String>, max: usize, label: &str) -> Result<Option<String>, ApiError> {
    let text = text.map(|t| t.trim().to_string()).filter(|t| !t.is_empty());
    if text.as_ref().is_some_and(|t| t.chars().count() > max) {
        return Err(ApiError::bad(format!("{label} tối đa {max} ký tự")));
    }
    Ok(text)
}
