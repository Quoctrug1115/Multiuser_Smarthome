use axum::{
    extract::{Path, State},
    response::IntoResponse,
    Json,
};
use chrono::NaiveDate;
use serde::Deserialize;
use serde_json::json;
use std::collections::HashMap;
use std::sync::Arc;
use tiberius::Query;
use uuid::Uuid;

use super::{require, ApiError, ApiResult};
use crate::models::user::Claims;
use crate::services::health_access::Access;
use crate::services::health_rules::{age_on, Kind, Limits};
use crate::{AppState, SqlPool};

/// Ngưỡng do người dùng tự đặt. Dòng có mọi cột trống nghĩa là đã tắt nhắc nhở cho chỉ số đó.
pub type CustomLimits = HashMap<(Uuid, Kind), Limits>;

pub async fn load_custom(pool: &SqlPool, profile_ids: &[Uuid]) -> Result<CustomLimits, ApiError> {
    let ids = json!(profile_ids).to_string();
    let mut conn = pool.get().await?;
    let mut q = Query::new(
        r#"
        SELECT * FROM dbo.health_thresholds
        WHERE profile_id IN (SELECT CAST([value] AS UNIQUEIDENTIFIER) FROM OPENJSON(@P1))
        "#,
    );
    q.bind(ids);
    let rows = q.query(&mut conn).await?.into_first_result().await?;
    Ok(rows
        .iter()
        .filter_map(|r| {
            let kind = Kind::from_key(r.get::<&str, _>("kind")?)?;
            let number = |col: &str| r.get::<f64, _>(col);
            let limits = Limits {
                urgent_low: number("urgent_low"),
                notice_low: number("notice_low"),
                notice_high: number("notice_high"),
                urgent_high: number("urgent_high"),
                notice_high2: number("notice_high2"),
                urgent_high2: number("urgent_high2"),
            };
            Some(((r.get::<Uuid, _>("profile_id")?, kind), limits))
        })
        .collect())
}

/// Ngưỡng đang áp dụng: tự đặt trước, không có thì theo tuổi.
pub fn effective(
    custom: &CustomLimits,
    profile_id: Uuid,
    kind: Kind,
    birth: NaiveDate,
) -> Option<Limits> {
    let today = crate::automation::vietnam_now().date_naive();
    custom
        .get(&(profile_id, kind))
        .copied()
        .or_else(|| Limits::default_for(kind, age_on(birth, today)))
}

pub async fn birth_date(pool: &SqlPool, profile_id: Uuid) -> Result<NaiveDate, ApiError> {
    let mut conn = pool.get().await?;
    let mut q = Query::new("SELECT birth_date FROM dbo.health_profiles WHERE id = @P1");
    q.bind(profile_id);
    let row = q.query(&mut conn).await?.into_row().await?;
    row.and_then(|r| r.get::<NaiveDate, _>("birth_date"))
        .ok_or_else(ApiError::not_found)
}

// GET /api/v1/health/profiles/{id}/thresholds
pub async fn list(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
) -> ApiResult {
    let id = require(&state, &claims, &id, Access::View).await?;
    let birth = birth_date(&state.db_pool, id).await?;
    let custom = load_custom(&state.db_pool, &[id]).await?;
    let list: Vec<_> = Kind::ALL
        .into_iter()
        .map(|kind| {
            json!({
                "kind": kind,
                "is_custom": custom.contains_key(&(id, kind)),
                "limits": effective(&custom, id, kind, birth).filter(|l| !l.is_empty()),
            })
        })
        .collect();
    Ok(Json(list).into_response())
}

#[derive(Deserialize)]
pub struct SaveThreshold {
    kind: Kind,
    /// null là quay về ngưỡng mặc định; {} là tắt nhắc nhở.
    limits: Option<Limits>,
}

// PUT /api/v1/health/profiles/{id}/thresholds
pub async fn save(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
    Json(body): Json<SaveThreshold>,
) -> ApiResult {
    let id = require(&state, &claims, &id, Access::Manage).await?;
    if let Some(limits) = &body.limits {
        limits.validate(body.kind).map_err(ApiError::bad)?;
    }
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new(
        r#"
        SET XACT_ABORT ON;
        BEGIN TRANSACTION;
        DELETE FROM dbo.health_thresholds WHERE profile_id = @P1 AND kind = @P2;
        IF @P9 = 1
            INSERT INTO dbo.health_thresholds
                (profile_id, kind, urgent_low, notice_low, notice_high, urgent_high, notice_high2, urgent_high2)
            VALUES (@P1, @P2, @P3, @P4, @P5, @P6, @P7, @P8);
        COMMIT;
        "#,
    );
    let limits = body.limits.unwrap_or_default();
    q.bind(id);
    q.bind(body.kind.key());
    q.bind(limits.urgent_low);
    q.bind(limits.notice_low);
    q.bind(limits.notice_high);
    q.bind(limits.urgent_high);
    q.bind(limits.notice_high2);
    q.bind(limits.urgent_high2);
    q.bind(body.limits.is_some());
    q.execute(&mut conn).await?;
    drop(conn);
    list(claims, Path(id.to_string()), State(state)).await
}
