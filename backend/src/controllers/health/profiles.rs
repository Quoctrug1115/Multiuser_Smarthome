use axum::{
    extract::{Path, State},
    http::StatusCode,
    response::IntoResponse,
    Json,
};
use chrono::{DateTime, NaiveDate, Utc};
use serde::Deserialize;
use serde_json::{json, Map, Value};
use std::collections::HashMap;
use std::sync::Arc;
use tiberius::Query;
use uuid::Uuid;

use super::readings::reading_json;
use super::thresholds::{effective, load_custom};
use super::{clean, require, ApiError, ApiResult};
use crate::automation::vietnam_now;
use crate::controllers::user_controller::{
    ensure_not_guest, ensure_owner_or_admin, resolve_tenant_id,
};
use crate::models::user::Claims;
use crate::services::health_access::{viewers_of, Access, ACCESS_CTE};
use crate::services::health_alerts::{notify_changed, notify_users};
use crate::services::health_rules::{age_on, Kind};
use crate::AppState;

// GET /api/v1/health/profiles
/// Các hồ sơ người gọi được xem, kèm số đo mới nhất của từng chỉ số.
pub async fn list(claims: Claims, State(state): State<Arc<AppState>>) -> ApiResult {
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new(format!(
        r#"
        {ACCESS_CTE}
        SELECT p.*, x.level,
               (SELECT COUNT(*) FROM dbo.health_alerts a
                WHERE a.profile_id = p.id AND a.acked_at IS NULL
                  AND a.created_at > DATEADD(DAY, -30, SYSDATETIMEOFFSET())) AS open_alerts,
               (SELECT COUNT(*) FROM dbo.medication_logs l
                INNER JOIN dbo.medications m ON m.id = l.medication_id
                WHERE m.profile_id = p.id AND m.is_active = 1 AND l.status = N'pending'
                  AND l.due_at > DATEADD(HOUR, -3, SYSDATETIMEOFFSET())) AS waiting_doses
        FROM dbo.health_profiles p
        INNER JOIN access x ON x.profile_id = p.id AND x.user_id = @P1
        ORDER BY CASE WHEN p.user_id = @P1 THEN 0 ELSE 1 END, p.full_name
        "#
    ));
    q.bind(claims.sub);
    let profiles = q.query(&mut conn).await?.into_first_result().await?;
    let births: HashMap<Uuid, NaiveDate> = profiles
        .iter()
        .filter_map(|r| Some((r.get::<Uuid, _>("id")?, r.get::<NaiveDate, _>("birth_date")?)))
        .collect();
    let ids: Vec<Uuid> = births.keys().copied().collect();

    let mut q = Query::new(
        r#"
        SELECT * FROM (
            SELECT id, profile_id, kind, [value], value2, note, source, measured_at,
                   ROW_NUMBER() OVER (PARTITION BY profile_id, kind ORDER BY measured_at DESC, created_at DESC) AS rn
            FROM dbo.health_readings
            WHERE profile_id IN (SELECT CAST([value] AS UNIQUEIDENTIFIER) FROM OPENJSON(@P1))
        ) latest WHERE rn = 1
        "#,
    );
    q.bind(json!(ids).to_string());
    let rows = q.query(&mut conn).await?.into_first_result().await?;
    drop(conn);

    let custom = load_custom(&state.db_pool, &ids).await?;
    let mut latest: HashMap<Uuid, Map<String, Value>> = HashMap::new();
    for r in &rows {
        let (Some(id), Some(kind)) = (
            r.get::<Uuid, _>("profile_id"),
            Kind::from_key(r.get::<&str, _>("kind").unwrap_or("")),
        ) else {
            continue;
        };
        let limits = effective(&custom, id, kind, births[&id]);
        latest
            .entry(id)
            .or_default()
            .insert(kind.key().to_string(), reading_json(r, limits));
    }

    let today = vietnam_now().date_naive();
    let list: Vec<Value> = profiles
        .iter()
        .filter_map(|r| {
            let id = r.get::<Uuid, _>("id")?;
            let birth = births.get(&id)?;
            let account = r.get::<Uuid, _>("user_id");
            let text = |col: &str| r.get::<&str, _>(col);
            Some(json!({
                "id": id,
                "full_name": text("full_name"),
                "birth_date": birth.to_string(),
                "age": age_on(*birth, today),
                "sex": text("sex"),
                "height_cm": r.get::<f64, _>("height_cm"),
                "conditions": text("conditions"),
                "emergency_name": text("emergency_name"),
                "emergency_phone": text("emergency_phone"),
                "is_mine": account == Some(claims.sub),
                "has_account": account.is_some(),
                "access": Access::from_level(r.get::<i32, _>("level")?)?.key(),
                "open_alerts": r.get::<i32, _>("open_alerts"),
                "waiting_doses": r.get::<i32, _>("waiting_doses"),
                "latest": latest.remove(&id).unwrap_or_default(),
            }))
        })
        .collect();
    Ok(Json(list).into_response())
}

#[derive(Deserialize)]
pub struct ProfileBody {
    /// true: hồ sơ của chính người gọi. false: hồ sơ cho người không có tài khoản.
    #[serde(default)]
    for_self: bool,
    full_name: Option<String>,
    birth_date: Option<NaiveDate>,
    sex: Option<String>,
    height_cm: Option<f64>,
    conditions: Option<String>,
    emergency_name: Option<String>,
    emergency_phone: Option<String>,
}

struct ProfileFields {
    full_name: String,
    birth_date: NaiveDate,
    sex: Option<String>,
    height_cm: Option<f64>,
    conditions: Option<String>,
    emergency_name: Option<String>,
    emergency_phone: Option<String>,
}

impl ProfileBody {
    fn validate(self) -> Result<ProfileFields, ApiError> {
        let full_name = clean(self.full_name, 100, "Họ tên")?
            .ok_or_else(|| ApiError::bad("Vui lòng nhập họ tên"))?;
        // Cần ngày sinh để không áp ngưỡng người lớn cho trẻ em
        let birth_date = self
            .birth_date
            .ok_or_else(|| ApiError::bad("Vui lòng nhập ngày sinh"))?;
        let age = age_on(birth_date, vietnam_now().date_naive());
        if !(0..=120).contains(&age) {
            return Err(ApiError::bad("Ngày sinh không hợp lệ"));
        }
        let sex = clean(self.sex, 10, "Giới tính")?;
        if sex.as_deref().is_some_and(|s| !matches!(s, "male" | "female" | "other")) {
            return Err(ApiError::bad("Giới tính không hợp lệ"));
        }
        if self.height_cm.is_some_and(|h| !(30.0..=250.0).contains(&h)) {
            return Err(ApiError::bad("Chiều cao phải từ 30 đến 250 cm"));
        }
        let emergency_phone = clean(self.emergency_phone, 30, "Số điện thoại")?;
        let is_phone_char = |c: char| c.is_ascii_digit() || "+ .-()".contains(c);
        if emergency_phone.as_deref().is_some_and(|p| {
            !p.chars().all(is_phone_char) || p.chars().filter(char::is_ascii_digit).count() < 3
        }) {
            return Err(ApiError::bad("Số điện thoại liên hệ khẩn cấp không hợp lệ"));
        }
        Ok(ProfileFields {
            full_name,
            birth_date,
            sex,
            height_cm: self.height_cm,
            conditions: clean(self.conditions, 1000, "Bệnh nền")?,
            emergency_name: clean(self.emergency_name, 100, "Tên người liên hệ")?,
            emergency_phone,
        })
    }
}

fn bind_fields(q: &mut Query<'_>, f: ProfileFields) {
    q.bind(f.full_name);
    q.bind(f.birth_date);
    q.bind(f.sex);
    q.bind(f.height_cm);
    q.bind(f.conditions);
    q.bind(f.emergency_name);
    q.bind(f.emergency_phone);
}

// POST /api/v1/health/profiles
pub async fn create(
    claims: Claims,
    State(state): State<Arc<AppState>>,
    Json(body): Json<ProfileBody>,
) -> ApiResult {
    let allowed = if body.for_self {
        ensure_not_guest(&state.db_pool, &claims).await
    } else {
        ensure_owner_or_admin(&state.db_pool, &claims).await
    };
    if let Err(resp) = allowed {
        return Ok(resp);
    }
    let tenant_id = match resolve_tenant_id(&state.db_pool, claims.sub).await {
        Ok(id) => id,
        Err(resp) => return Ok(resp),
    };
    let account = body.for_self.then_some(claims.sub);
    let fields = body.validate()?;

    let id = Uuid::new_v4();
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new(
        r#"
        INSERT INTO dbo.health_profiles
            (id, owner_id, user_id, full_name, birth_date, sex, height_cm, conditions, emergency_name, emergency_phone)
        SELECT @P1, @P2, @P3, @P4, @P5, @P6, @P7, @P8, @P9, @P10
        WHERE @P3 IS NULL OR NOT EXISTS (SELECT 1 FROM dbo.health_profiles WHERE user_id = @P3)
        "#,
    );
    q.bind(id);
    q.bind(tenant_id);
    q.bind(account);
    bind_fields(&mut q, fields);
    let inserted: u64 = q.execute(&mut conn).await?.rows_affected().iter().sum();
    drop(conn);
    if inserted == 0 {
        return Err(ApiError(StatusCode::CONFLICT, "Bạn đã có hồ sơ sức khỏe".to_string()));
    }
    notify_changed(&state, id).await;
    Ok((StatusCode::CREATED, Json(json!({ "id": id }))).into_response())
}

// PUT /api/v1/health/profiles/{id}
pub async fn update(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
    Json(body): Json<ProfileBody>,
) -> ApiResult {
    let id = require(&state, &claims, &id, Access::Manage).await?;
    let fields = body.validate()?;
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new(
        r#"
        UPDATE dbo.health_profiles
        SET full_name = @P2, birth_date = @P3, sex = @P4, height_cm = @P5, conditions = @P6,
            emergency_name = @P7, emergency_phone = @P8
        WHERE id = @P1
        "#,
    );
    q.bind(id);
    bind_fields(&mut q, fields);
    q.execute(&mut conn).await?;
    drop(conn);
    notify_changed(&state, id).await;
    Ok(Json(json!({ "id": id })).into_response())
}

// DELETE /api/v1/health/profiles/{id}
/// Xóa hồ sơ cùng toàn bộ số đo, ngưỡng, cảnh báo và danh sách chia sẻ. Không khôi phục được.
pub async fn remove(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
) -> ApiResult {
    let id = require(&state, &claims, &id, Access::Manage).await?;
    // Xóa xong thì không còn biết ai được xem, nên đọc trước
    let affected = viewers_of(&state.db_pool, id).await;
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new("DELETE FROM dbo.health_profiles WHERE id = @P1");
    q.bind(id);
    q.execute(&mut conn).await?;
    notify_users(&state, id, affected);
    Ok(StatusCode::NO_CONTENT.into_response())
}

// GET /api/v1/health/profiles/{id}/export
/// Toàn bộ dữ liệu của một người, để họ tự lưu giữ hoặc đưa cho bác sĩ.
/// Ảnh giấy khám không nằm trong file này, tải riêng ở /documents/{id}/image.
pub async fn export(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
) -> ApiResult {
    let id = require(&state, &claims, &id, Access::Manage).await?;
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new(
        r#"
        SELECT (
            SELECT full_name, birth_date, sex, height_cm, conditions, emergency_name, emergency_phone, created_at,
                (SELECT kind, [value], value2, note, source, measured_at FROM dbo.health_readings
                 WHERE profile_id = p.id ORDER BY measured_at FOR JSON PATH) AS readings,
                (SELECT kind, urgent_low, notice_low, notice_high, urgent_high, notice_high2, urgent_high2
                 FROM dbo.health_thresholds WHERE profile_id = p.id FOR JSON PATH) AS thresholds,
                (SELECT kind, severity, message, created_at, acked_at FROM dbo.health_alerts
                 WHERE profile_id = p.id ORDER BY created_at FOR JSON PATH) AS alerts,
                (SELECT m.name, m.dose, m.note, m.times, m.days, m.is_active, m.stock, m.per_dose,
                        (SELECT l.due_at, l.status, l.marked_at FROM dbo.medication_logs l
                         WHERE l.medication_id = m.id ORDER BY l.due_at FOR JSON PATH) AS doses
                 FROM dbo.medications m WHERE m.profile_id = p.id FOR JSON PATH) AS medications,
                (SELECT examined_on, place, conclusion FROM dbo.health_documents
                 WHERE profile_id = p.id ORDER BY examined_on FOR JSON PATH) AS documents,
                (SELECT due_on, due_time, place, note, done FROM dbo.health_appointments
                 WHERE profile_id = p.id ORDER BY due_on FOR JSON PATH) AS appointments,
                (SELECT chip_id, motion_enabled, motion_hours, active_from, active_to, climate_enabled,
                        max_temperature, max_humidity
                 FROM dbo.health_care WHERE profile_id = p.id FOR JSON PATH) AS care,
                (SELECT u.email, v.can_edit FROM dbo.health_viewers v
                 INNER JOIN dbo.users u ON u.id = v.user_id
                 WHERE v.profile_id = p.id FOR JSON PATH) AS shared_with
            FROM dbo.health_profiles p WHERE p.id = @P1
            FOR JSON PATH, WITHOUT_ARRAY_WRAPPER
        ) AS data
        "#,
    );
    q.bind(id);
    let row = q.query(&mut conn).await?.into_row().await?;
    let mut data: Value = row
        .and_then(|r| r.get::<&str, _>("data").map(serde_json::from_str))
        .ok_or_else(ApiError::not_found)?
        .map_err(|e| ApiError::from(e.to_string()))?;
    data["exported_at"] = json!(DateTime::<Utc>::from(std::time::SystemTime::now()).to_rfc3339());
    Ok(Json(data).into_response())
}
