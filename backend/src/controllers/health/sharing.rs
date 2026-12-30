use axum::{
    extract::{Path, State},
    response::IntoResponse,
    Json,
};
use serde::Deserialize;
use serde_json::{json, Value};
use std::sync::Arc;
use tiberius::Query;
use uuid::Uuid;

use super::{require, ApiError, ApiResult};
use crate::controllers::user_controller::{ensure_not_guest, resolve_tenant_id};
use crate::models::user::Claims;
use crate::services::health_access::{viewers_of, Access};
use crate::services::health_alerts::notify_users;
use crate::AppState;

// GET /api/v1/health/members
/// Tên các thành viên trong nhà (trừ Khách) để chọn người chia sẻ.
pub async fn get_members(claims: Claims, State(state): State<Arc<AppState>>) -> ApiResult {
    if let Err(resp) = ensure_not_guest(&state.db_pool, &claims).await {
        return Ok(resp);
    }
    let tenant_id = match resolve_tenant_id(&state.db_pool, claims.sub).await {
        Ok(id) => id,
        Err(resp) => return Ok(resp),
    };
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new(
        r#"
        SELECT u.id, COALESCE(NULLIF(TRIM(u.full_name), N''), NULLIF(TRIM(u.name), N''), u.email) AS name
        FROM dbo.users u
        LEFT JOIN dbo.roles r ON u.role_id = r.id
        WHERE COALESCE(u.owner_id, u.id) = @P1
          AND ISNULL(u.is_active, 1) = 1
          AND LOWER(COALESCE(NULLIF(TRIM(r.name), N''), u.role)) <> N'guest'
        ORDER BY name
        "#,
    );
    q.bind(tenant_id);
    let rows = q.query(&mut conn).await?.into_first_result().await?;
    let list: Vec<Value> = rows
        .iter()
        .map(|r| {
            json!({
                "id": r.get::<Uuid, _>("id"),
                "name": r.get::<&str, _>("name"),
                "is_me": r.get::<Uuid, _>("id") == Some(claims.sub),
            })
        })
        .collect();
    Ok(Json(list).into_response())
}

// GET /api/v1/health/profiles/{id}/viewers
pub async fn get_viewers(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
) -> ApiResult {
    let id = require(&state, &claims, &id, Access::Manage).await?;
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new("SELECT user_id, can_edit FROM dbo.health_viewers WHERE profile_id = @P1");
    q.bind(id);
    let rows = q.query(&mut conn).await?.into_first_result().await?;
    let list: Vec<Value> = rows
        .iter()
        .map(|r| {
            json!({
                "user_id": r.get::<Uuid, _>("user_id"),
                "can_edit": r.get::<bool, _>("can_edit"),
            })
        })
        .collect();
    Ok(Json(list).into_response())
}

#[derive(Deserialize)]
pub struct Viewer {
    user_id: Uuid,
    #[serde(default)]
    can_edit: bool,
}

// PUT /api/v1/health/profiles/{id}/viewers
/// Thay toàn bộ danh sách người được xem. Chỉ nhận thành viên cùng nhà và không phải Khách.
pub async fn set_viewers(
    claims: Claims,
    Path(id): Path<String>,
    State(state): State<Arc<AppState>>,
    Json(viewers): Json<Vec<Viewer>>,
) -> ApiResult {
    let id = require(&state, &claims, &id, Access::Manage).await?;
    let mut affected = viewers_of(&state.db_pool, id).await;

    let wanted: Vec<Value> = viewers
        .iter()
        .map(|v| json!({ "user_id": v.user_id, "can_edit": v.can_edit }))
        .collect();
    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new(
        r#"
        SET XACT_ABORT ON;
        SET NOCOUNT ON;
        DECLARE @added INT;
        BEGIN TRANSACTION;
        DELETE FROM dbo.health_viewers WHERE profile_id = @P1;
        INSERT INTO dbo.health_viewers (profile_id, user_id, can_edit)
        SELECT p.id, u.id, w.can_edit
        FROM OPENJSON(@P2) WITH (user_id UNIQUEIDENTIFIER, can_edit BIT) w
        INNER JOIN dbo.health_profiles p ON p.id = @P1
        INNER JOIN dbo.users u ON u.id = w.user_id AND COALESCE(u.owner_id, u.id) = p.owner_id
        LEFT JOIN dbo.roles r ON u.role_id = r.id
        WHERE LOWER(COALESCE(NULLIF(TRIM(r.name), N''), u.role)) <> N'guest'
          AND (p.user_id IS NULL OR p.user_id <> u.id);
        SET @added = @@ROWCOUNT;
        IF @added = @P3 COMMIT ELSE ROLLBACK;
        SELECT @added AS added;
        "#,
    );
    q.bind(id);
    q.bind(json!(wanted).to_string());
    q.bind(viewers.len() as i32);
    let added = q
        .query(&mut conn)
        .await?
        .into_row()
        .await?
        .and_then(|r| r.get::<i32, _>("added"));
    drop(conn);
    if added != Some(viewers.len() as i32) {
        return Err(ApiError::bad("Chỉ chia sẻ được với thành viên trong nhà, không gồm Khách"));
    }
    affected.extend(viewers_of(&state.db_pool, id).await);
    notify_users(&state, id, affected);
    get_viewers(claims, Path(id.to_string()), State(state)).await
}
