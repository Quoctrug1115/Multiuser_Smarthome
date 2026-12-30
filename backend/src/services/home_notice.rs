//! Thông báo chung của cả nhà (tiền điện, vắng nhà): nằm trong tab Cảnh báo, Khách không thấy.

use serde_json::json;
use tiberius::Query;
use uuid::Uuid;

use crate::automation::vietnam_now;
use crate::services::push::{self, PushKind};
use crate::services::sos::members_of;
use crate::AppState;

/// Mọi loại ở đây đều bắt đầu bằng HOME_, `get_alerts` dựa vào đó để ẩn với Khách.
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Notice {
    Energy,
    Away,
}

impl Notice {
    fn key(self) -> &'static str {
        match self {
            Notice::Energy => "HOME_ENERGY",
            Notice::Away => "HOME_AWAY",
        }
    }
}

pub async fn raise(
    state: &AppState,
    owner: Uuid,
    kind: Notice,
    severity: &str,
    title: &str,
    message: &str,
) -> Result<(), String> {
    let users = members_of(&state.db_pool, owner).await?;
    let id = Uuid::new_v4();
    let mut conn = state.db_pool.get().await.map_err(|e| e.to_string())?;
    let mut q = Query::new(
        r#"
        INSERT INTO dbo.ai_alerts (id, owner_id, title, alert_type, severity, message, created_at)
        VALUES (@P1, @P2, @P3, @P4, @P5, @P6, SYSDATETIMEOFFSET())
        "#,
    );
    q.bind(id);
    q.bind(owner);
    q.bind(title);
    q.bind(kind.key());
    q.bind(severity);
    q.bind(message);
    q.execute(&mut conn).await.map_err(|e| e.to_string())?;
    drop(conn);

    let event = json!({
        "type": "AI_ALERT",
        "data": {
            "user_ids": users,
            "id": id,
            "alert_type": kind.key(),
            "title": title,
            "message": message,
            "severity": severity,
            "created_at": vietnam_now().format("%H:%M:%S %d/%m").to_string(),
        }
    });
    let _ = state.tx.send(event.to_string());
    push::send(state, &users, PushKind::Home);
    Ok(())
}
