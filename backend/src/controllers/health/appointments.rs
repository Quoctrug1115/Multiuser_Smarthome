//! Lịch tái khám của một hồ sơ.

use axum::{
    extract::{Path, State},
    http::StatusCode,
    response::IntoResponse,
    Json,
};
use chrono::{Duration, NaiveDate, NaiveTime};
use serde::Deserialize;
use serde_json::{json, Value};
use std::sync::Arc;
use tiberius::Query;
use uuid::Uuid;

use super::{clean, parse_id, require, ApiError, ApiResult};
use crate::automation::vietnam_now;
use crate::models::user::Claims;
use crate::services::appointment::remind_until;
use crate::services::health_access::Access;
use crate::services::health_alerts::notify_changed;
use crate::{AppState, SqlPool};

/// Lịch đã khám còn hiện thêm từng này ngày, để bấm nhầm thì hoàn tác được.
const KEEP_DONE_DAYS: i64 = 30;
const MAX_DAYS_AHEAD: i64 = 5 * 366;

#[derive(Deserialize)]
pub struct AppointmentBody {
    due_on: NaiveDate,
    /// "HH:MM", để trống khi giấy hẹn chỉ ghi ngày.
    due_time: Option<String>,
    place: Option<String>,
    note: Option<String>,
    #[serde(default)]
    done: bool,
}

pub struct Appointment {
    pub due_on: NaiveDate,
    pub due_time: Option<NaiveTime>,
    pub place: Option<String>,
    pub note: Option<String>,
}

impl AppointmentBody {
    fn into_appointment(self) -> Result<Appointment, ApiError> {
        let due_time = clean(self.due_time, 5, "Giờ hẹn")?
            .map(|t| {
                NaiveTime::parse_from_str(&t, "%H:%M")
                    .map_err(|_| ApiError::bad("Giờ hẹn phải theo dạng 08:30"))
            })
            .transpose()?;
        Ok(Appointment {
            due_on: self.due_on,
            due_time,
            place: clean(self.place, 200, "Nơi khám")?,
            note: clean(self.note, 300, "Ghi chú")?,
        })
    }
}

pub fn check_day(day: NaiveDate) -> Result<(), ApiError> {
    let today = vietnam_now().date_naive();
    if day < today {
        return Err(ApiError::bad("Ngày tái khám đã qua, hãy chọn từ hôm nay trở đi"));
    }
    if day > today + Duration::days(MAX_DAYS_AHEAD) {
        return Err(ApiError::bad("Ngày tái khám quá xa, hãy kiểm tra lại năm"));
    }
    Ok(())
}

/// Người dùng vừa tự nhập lịch cho ngày mai thì không báo lại ngay: coi như đã nhắc.
pub async fn insert(
    pool: &SqlPool,
    profile_id: Uuid,
    user_id: Uuid,
    a: Appointment,
) -> Result<Uuid, ApiError> {
    let id = Uuid::new_v4();
    let mut conn = pool.get().await?;
    let mut q = Query::new(
        r#"
        INSERT INTO dbo.health_appointments (id, profile_id, due_on, due_time, place, note, reminded, created_by)
        VALUES (@P1, @P2, @P3, @P4, @P5, @P6, @P7, @P8)
        "#,
    );
    q.bind(id);
    q.bind(profile_id);
    q.bind(a.due_on);
    q.bind(a.due_time);
    q.bind(a.place);
    q.bind(a.note);
    q.bind(a.due_on <= remind_until(vietnam_now()));
    q.bind(user_id);
    q.execute(&mut conn).await?;
    Ok(id)
}

// GET /api/v1/health/profiles/{id}/appointments
/// Lịch chưa khám và lịch vừa khám gần đây, theo ngày hẹn.
pub async fn list(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
) -> ApiResult {
    let id = require(&state, &claims, &id, Access::View).await?;
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new(
        r#"
        SELECT id, due_on, due_time, place, note, done FROM dbo.health_appointments
        WHERE profile_id = @P1 AND (done = 0 OR due_on >= @P2)
        ORDER BY due_on, due_time, created_at
        "#,
    );
    q.bind(id);
    q.bind(vietnam_now().date_naive() - Duration::days(KEEP_DONE_DAYS));
    let rows = q.query(&mut conn).await?.into_first_result().await?;
    let list: Vec<Value> = rows
        .iter()
        .map(|r| {
            json!({
                "id": r.get::<Uuid, _>("id"),
                "due_on": r.get::<NaiveDate, _>("due_on").map(|d| d.to_string()),
                "due_time": r.get::<NaiveTime, _>("due_time").map(|t| t.format("%H:%M").to_string()),
                "place": r.get::<&str, _>("place"),
                "note": r.get::<&str, _>("note"),
                "done": r.get::<bool, _>("done"),
            })
        })
        .collect();
    Ok(Json(list).into_response())
}

// POST /api/v1/health/profiles/{id}/appointments
pub async fn create(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
    Json(body): Json<AppointmentBody>,
) -> ApiResult {
    let profile_id = require(&state, &claims, &id, Access::Edit).await?;
    let appointment = body.into_appointment()?;
    check_day(appointment.due_on)?;
    let id = insert(&state.db_pool, profile_id, claims.sub, appointment).await?;
    notify_changed(&state, profile_id).await;
    Ok((StatusCode::CREATED, Json(json!({ "id": id }))).into_response())
}

/// Hồ sơ và ngày hẹn hiện tại, sau khi đã kiểm tra quyền sửa của người gọi.
async fn editable(
    state: &AppState,
    claims: &Claims,
    id: Uuid,
) -> Result<(Uuid, NaiveDate), ApiError> {
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new("SELECT profile_id, due_on FROM dbo.health_appointments WHERE id = @P1");
    q.bind(id);
    let row = q.query(&mut conn).await?.into_row().await?.ok_or_else(ApiError::not_found)?;
    drop(conn);
    let profile_id: Uuid = row.get("profile_id").ok_or_else(ApiError::not_found)?;
    let due_on: NaiveDate = row.get("due_on").ok_or_else(ApiError::not_found)?;
    require(state, claims, &profile_id.to_string(), Access::Edit).await?;
    Ok((profile_id, due_on))
}

// PUT /api/v1/health/appointments/{id}
pub async fn update(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
    Json(body): Json<AppointmentBody>,
) -> ApiResult {
    let id = parse_id(&id)?;
    let (profile_id, old_day) = editable(&state, &claims, id).await?;
    let done = body.done;
    let a = body.into_appointment()?;
    // Lịch đã qua vẫn sửa ghi chú và xác nhận được, chỉ không dời sang một ngày đã qua khác
    if a.due_on != old_day {
        check_day(a.due_on)?;
    }
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new(
        r#"
        UPDATE dbo.health_appointments
        SET reminded = CASE WHEN due_on = @P2 THEN reminded ELSE @P7 END,
            due_on = @P2, due_time = @P3, place = @P4, note = @P5, done = @P6
        WHERE id = @P1
        "#,
    );
    q.bind(id);
    q.bind(a.due_on);
    q.bind(a.due_time);
    q.bind(a.place);
    q.bind(a.note);
    q.bind(done);
    q.bind(a.due_on <= remind_until(vietnam_now()));
    q.execute(&mut conn).await?;
    drop(conn);
    notify_changed(&state, profile_id).await;
    Ok(StatusCode::NO_CONTENT.into_response())
}

// DELETE /api/v1/health/appointments/{id}
pub async fn remove(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
) -> ApiResult {
    let id = parse_id(&id)?;
    let (profile_id, _) = editable(&state, &claims, id).await?;
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new("DELETE FROM dbo.health_appointments WHERE id = @P1");
    q.bind(id);
    q.execute(&mut conn).await?;
    drop(conn);
    notify_changed(&state, profile_id).await;
    Ok(StatusCode::NO_CONTENT.into_response())
}
