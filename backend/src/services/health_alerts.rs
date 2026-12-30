//! Lưu cảnh báo sức khỏe và báo cho đúng những người được xem hồ sơ.

use serde_json::json;
use tiberius::Query;
use uuid::Uuid;

use crate::services::health_access::viewers_of;
use crate::services::push::{self, PushKind};
use crate::AppState;

pub struct NewAlert<'a> {
    pub profile_id: Uuid,
    pub kind: &'a str,
    /// "notice" hoặc "urgent".
    pub severity: &'a str,
    pub message: &'a str,
}

pub async fn raise_alert(state: &AppState, alert: NewAlert<'_>) -> Result<Uuid, String> {
    let id = Uuid::new_v4();
    let mut conn = state.db_pool.get().await.map_err(|e| e.to_string())?;
    let mut q = Query::new(
        r#"
        INSERT INTO dbo.health_alerts (id, profile_id, kind, severity, message)
        VALUES (@P1, @P2, @P3, @P4, @P5);
        SELECT full_name FROM dbo.health_profiles WHERE id = @P2;
        "#,
    );
    q.bind(id);
    q.bind(alert.profile_id);
    q.bind(alert.kind);
    q.bind(alert.severity);
    q.bind(alert.message);
    let row = q
        .query(&mut conn)
        .await
        .map_err(|e| e.to_string())?
        .into_row()
        .await
        .map_err(|e| e.to_string())?;
    let name = row
        .and_then(|r| r.get::<&str, _>("full_name").map(str::to_string))
        .unwrap_or_default();
    drop(conn);

    let viewers = viewers_of(&state.db_pool, alert.profile_id).await;
    push::send(state, &viewers, PushKind::Health);
    let event = json!({
        "type": "HEALTH_ALERT",
        "data": {
            "user_ids": viewers,
            "id": id,
            "profile_id": alert.profile_id,
            "profile_name": name,
            "kind": alert.kind,
            "severity": alert.severity,
            "message": alert.message,
            "created_at": chrono::Utc::now().to_rfc3339(),
        }
    });
    let _ = state.tx.send(event.to_string());
    Ok(id)
}

/// Báo các màn hình đang mở tải lại hồ sơ này. Không kèm số liệu.
pub async fn notify_changed(state: &AppState, profile_id: Uuid) {
    notify_users(state, profile_id, viewers_of(&state.db_pool, profile_id).await);
}

/// Dùng khi có người vừa mất quyền xem, để màn hình của họ cũng ẩn hồ sơ đi.
pub fn notify_users(state: &AppState, profile_id: Uuid, user_ids: Vec<Uuid>) {
    let event = json!({
        "type": "HEALTH_CHANGED",
        "data": { "user_ids": user_ids, "profile_id": profile_id }
    });
    let _ = state.tx.send(event.to_string());
}
