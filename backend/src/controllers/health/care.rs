//! Cài đặt theo dõi bằng cảm biến trong nhà.

use axum::{
    extract::{Path, State},
    http::StatusCode,
    response::IntoResponse,
    Json,
};
use chrono::NaiveTime;
use serde::Deserialize;
use serde_json::{json, Value};
use std::sync::Arc;
use tiberius::Query;
use uuid::Uuid;

use super::{require, ApiError, ApiResult};
use crate::models::user::Claims;
use crate::mqtt::topic::extract_chip_id;
use crate::services::care_watch::{CareSettings, CARE_COLUMNS};
use crate::services::health_access::Access;
use crate::services::health_alerts::notify_changed;
use crate::AppState;

const DAY_MINUTES: i32 = 24 * 60;

fn clock(minutes: i32) -> String {
    format!("{:02}:{:02}", minutes / 60, minutes % 60)
}

/// "24:00" là hết ngày.
fn parse_clock(text: &str) -> Result<i32, ApiError> {
    if text.trim() == "24:00" {
        return Ok(DAY_MINUTES);
    }
    NaiveTime::parse_from_str(text.trim(), "%H:%M")
        .map(|t| (t - NaiveTime::MIN).num_minutes() as i32)
        .map_err(|_| ApiError::bad("Khung giờ phải theo dạng 07:30"))
}

/// Các chip cảm biến trong nhà của hồ sơ này, kèm tên phòng.
pub async fn chips_of(state: &AppState, profile_id: Uuid) -> Result<Vec<(String, String)>, ApiError> {
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new(
        r#"
        SELECT d.mqtt_topic, r.name AS room_name
        FROM dbo.devices d
        LEFT JOIN dbo.rooms r ON d.room_id = r.id
        LEFT JOIN dbo.houses h ON r.house_id = h.id
        WHERE COALESCE(d.owner_id, h.owner_id) = (SELECT owner_id FROM dbo.health_profiles WHERE id = @P1)
        ORDER BY d.mqtt_topic
        "#,
    );
    q.bind(profile_id);
    let rows = q.query(&mut conn).await?.into_first_result().await?;
    let mut chips: Vec<(String, Vec<String>)> = Vec::new();
    for row in &rows {
        let Some(chip) = extract_chip_id(row.get::<&str, _>("mqtt_topic").unwrap_or("").trim()) else {
            continue;
        };
        let index = match chips.iter().position(|(c, _)| c.eq_ignore_ascii_case(&chip)) {
            Some(i) => i,
            None => {
                chips.push((chip, Vec::new()));
                chips.len() - 1
            }
        };
        if let Some(room) = row.get::<&str, _>("room_name").map(str::to_string) {
            if !chips[index].1.contains(&room) {
                chips[index].1.push(room);
            }
        }
    }
    Ok(chips.into_iter().map(|(chip, rooms)| (chip, rooms.join(", "))).collect())
}

// GET /api/v1/health/profiles/{id}/care
pub async fn get(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
) -> ApiResult {
    let id = require(&state, &claims, &id, Access::View).await?;
    let chips = chips_of(&state, id).await?;
    let settings = {
        let mut conn = state.db_pool.get().await?;
        let mut q = Query::new(format!(
            "SELECT {CARE_COLUMNS} FROM dbo.health_care c WHERE c.profile_id = @P1"
        ));
        q.bind(id);
        let row = q.query(&mut conn).await?.into_row().await?;
        row.as_ref().and_then(CareSettings::from_row)
    };
    let watch = state.care_watch.lock().await;
    // Chỉ đưa số liệu của chip còn thuộc nhà này
    let latest = settings
        .as_ref()
        .filter(|s| chips.iter().any(|(c, _)| c.eq_ignore_ascii_case(&s.chip_id)))
        .and_then(|s| watch.chip(&s.chip_id));
    Ok(Json(json!({
        "settings": settings.as_ref().map(|s| json!({
            "chip_id": s.chip_id,
            "motion_enabled": s.motion_enabled,
            "motion_hours": s.motion_hours,
            "active_from": clock(s.active_from),
            "active_to": clock(s.active_to),
            "climate_enabled": s.climate_enabled,
            "max_temperature": s.max_temperature,
            "max_humidity": s.max_humidity,
        })),
        "latest": latest.map(|c| json!({
            "last_seen": c.last_seen.to_rfc3339(),
            "last_motion": c.last_motion.map(|t| t.to_rfc3339()),
            "has_motion": c.motion.is_some(),
            "temperature": c.temperature,
            "humidity": c.humidity,
        })),
        "chips": chips.iter().map(|(chip, rooms)| json!({ "chip_id": chip, "rooms": rooms })).collect::<Vec<Value>>(),
    }))
    .into_response())
}

#[derive(Deserialize)]
pub struct CareBody {
    chip_id: String,
    motion_enabled: bool,
    motion_hours: f64,
    active_from: String,
    active_to: String,
    climate_enabled: bool,
    max_temperature: f64,
    max_humidity: f64,
}

impl CareBody {
    fn validate(self) -> Result<CareSettings, ApiError> {
        let (from, to) = (parse_clock(&self.active_from)?, parse_clock(&self.active_to)?);
        if from >= to {
            return Err(ApiError::bad("Giờ bắt đầu phải trước giờ kết thúc trong cùng một ngày"));
        }
        if !(1.0..=24.0).contains(&self.motion_hours) {
            return Err(ApiError::bad("Số giờ không thấy chuyển động phải từ 1 đến 24"));
        }
        if self.motion_enabled && self.motion_hours * 60.0 >= (to - from) as f64 {
            return Err(ApiError::bad("Khung giờ theo dõi phải dài hơn số giờ không thấy chuyển động"));
        }
        if !(25.0..=50.0).contains(&self.max_temperature) {
            return Err(ApiError::bad("Nhiệt độ phòng phải từ 25 đến 50°C"));
        }
        if !(50.0..=100.0).contains(&self.max_humidity) {
            return Err(ApiError::bad("Độ ẩm phải từ 50 đến 100%"));
        }
        Ok(CareSettings {
            chip_id: self.chip_id,
            motion_enabled: self.motion_enabled,
            motion_hours: self.motion_hours,
            active_from: from,
            active_to: to,
            climate_enabled: self.climate_enabled,
            max_temperature: self.max_temperature,
            max_humidity: self.max_humidity,
        })
    }
}

// PUT /api/v1/health/profiles/{id}/care
/// Chỉ người quản lý hồ sơ bật được, nên không ai theo dõi được người có tài khoản mà họ không biết.
pub async fn save(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
    Json(body): Json<CareBody>,
) -> ApiResult {
    let id = require(&state, &claims, &id, Access::Manage).await?;
    let mut s = body.validate()?;
    s.chip_id = chips_of(&state, id)
        .await?
        .into_iter()
        .find(|(chip, _)| chip.eq_ignore_ascii_case(s.chip_id.trim()))
        .map(|(chip, _)| chip)
        .ok_or_else(|| ApiError::bad("Chỉ chọn được cảm biến trong nhà của bạn"))?;
    let mut conn = state.db_pool.get().await?;
    // Đổi cài đặt thì đếm lại từ đầu, nên thay cả dòng để xóa các dấu đã báo
    let mut q = Query::new(
        r#"
        SET XACT_ABORT ON;
        BEGIN TRANSACTION;
        DELETE FROM dbo.health_care WHERE profile_id = @P1;
        INSERT INTO dbo.health_care (profile_id, chip_id, motion_enabled, motion_hours, active_from,
                                     active_to, climate_enabled, max_temperature, max_humidity)
        VALUES (@P1, @P2, @P3, @P4, @P5, @P6, @P7, @P8, @P9);
        COMMIT;
        "#,
    );
    q.bind(id);
    q.bind(s.chip_id);
    q.bind(s.motion_enabled);
    q.bind(s.motion_hours);
    q.bind(s.active_from);
    q.bind(s.active_to);
    q.bind(s.climate_enabled);
    q.bind(s.max_temperature);
    q.bind(s.max_humidity);
    q.execute(&mut conn).await?;
    drop(conn);
    notify_changed(&state, id).await;
    Ok(StatusCode::NO_CONTENT.into_response())
}
