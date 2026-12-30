//! Tín hiệu SOS: lưu lại và báo cho mọi thành viên trong nhà, trừ Khách.

use serde_json::json;
use tiberius::Query;
use uuid::Uuid;

use crate::services::push::{self, PushKind};
use crate::{AppState, SqlPool};

/// Bấm tiếp khi chưa ai nhận thì coi là cùng một việc: báo lại chứ không tạo thêm.
const SAME_CASE_MINUTES: i32 = 10;

/// Chip gửi lặp lại cùng một `press_id`, nên chỉ lần đầu mới báo.
pub async fn receive(state: &AppState, owner: Uuid, chip_id: &str, press_id: &str) -> Result<(), String> {
    // Lấy người nhận trước khi lưu: đã lưu thì chắc chắn báo được, không thì chip gửi lại
    let users = members_of(&state.db_pool, owner).await?;
    let mut conn = state.db_pool.get().await.map_err(|e| e.to_string())?;
    let mut q = Query::new(
        r#"
        SET NOCOUNT ON;
        SET XACT_ABORT ON;
        DECLARE @is_new BIT = 0;
        BEGIN TRANSACTION;
        IF NOT EXISTS (SELECT 1 FROM dbo.sos_events WITH (UPDLOCK, HOLDLOCK)
                       WHERE owner_id = @P1 AND chip_id = @P2 AND press_id = @P3)
        BEGIN
            SET @is_new = 1;
            UPDATE dbo.sos_events SET press_id = @P3
            WHERE owner_id = @P1 AND chip_id = @P2 AND handled_at IS NULL
              AND created_at > DATEADD(MINUTE, -@P4, SYSDATETIMEOFFSET());
            IF @@ROWCOUNT = 0
                INSERT INTO dbo.sos_events (id, owner_id, chip_id, press_id) VALUES (NEWID(), @P1, @P2, @P3);
        END
        COMMIT;
        SELECT @is_new AS is_new;
        "#,
    );
    q.bind(owner);
    q.bind(chip_id);
    q.bind(press_id);
    q.bind(SAME_CASE_MINUTES);
    let stream = q.query(&mut conn).await.map_err(|e| e.to_string())?;
    let row = stream.into_row().await.map_err(|e| e.to_string())?;
    drop(conn);
    if row.and_then(|r| r.get::<bool, _>("is_new")) != Some(true) {
        return Ok(());
    }
    println!("🆘 [SOS] Chip {} báo khẩn", chip_id);
    broadcast(state, &users);
    push::send(state, &users, PushKind::Sos);
    Ok(())
}

/// Báo các màn hình đang mở tải lại danh sách SOS.
pub async fn notify(state: &AppState, owner: Uuid) -> Result<(), String> {
    broadcast(state, &members_of(&state.db_pool, owner).await?);
    Ok(())
}

fn broadcast(state: &AppState, users: &[Uuid]) {
    let event = json!({ "type": "SOS_CHANGED", "data": { "user_ids": users } });
    let _ = state.tx.send(event.to_string());
}

/// Mọi thành viên đang hoạt động trong nhà, trừ Khách.
pub async fn members_of(pool: &SqlPool, owner: Uuid) -> Result<Vec<Uuid>, String> {
    let mut conn = pool.get().await.map_err(|e| e.to_string())?;
    let mut q = Query::new(
        r#"
        SELECT u.id FROM dbo.users u
        LEFT JOIN dbo.roles r ON u.role_id = r.id
        WHERE COALESCE(u.owner_id, u.id) = @P1
          AND ISNULL(u.is_active, 1) = 1
          AND LOWER(COALESCE(NULLIF(TRIM(r.name), N''), u.role)) <> N'guest'
        "#,
    );
    q.bind(owner);
    let stream = q.query(&mut conn).await.map_err(|e| e.to_string())?;
    let rows = stream.into_first_result().await.map_err(|e| e.to_string())?;
    Ok(rows.iter().filter_map(|r| r.get("id")).collect())
}
