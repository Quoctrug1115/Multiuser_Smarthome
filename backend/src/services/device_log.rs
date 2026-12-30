use serde_json::Value;
use tiberius::Query;
use uuid::Uuid;

use crate::SqlPool;

/// Người dùng tự bật/tắt (trên app, web hoặc nút bấm vật lý). AI học thói quen từ loại này.
pub const MANUAL_CONTROL: &str = "MANUAL_CONTROL";
/// Kịch bản tự động hóa bật/tắt. Không tính là thói quen của người dùng.
pub const AUTOMATION: &str = "AUTOMATION";
/// Người dùng bấm áp dụng gợi ý của AI. Không tính là thói quen để AI khỏi tự học chính nó.
pub const AI_SUGGESTION: &str = "AI_SUGGESTION";

/// Người dùng bấm kịch bản một chạm. Không tính là thói quen với từng thiết bị.
pub const SCENE: &str = "SCENE";
/// Đèn bật/tắt như có người ở khi vắng nhà. Không phải thói quen.
pub const AWAY: &str = "AWAY";

/// Ghi một lần bật/tắt vào dbo.device_logs. `data` cần có `action` là "ON" hoặc "OFF".
/// Lỗi ghi nhật ký chỉ in ra log, không làm hỏng lệnh điều khiển.
pub async fn log_device_event(
    pool: &SqlPool,
    device_id: Uuid,
    event_type: &str,
    data: Value,
    user_id: Option<Uuid>,
) {
    let mut conn = match pool.get().await {
        Ok(c) => c,
        Err(e) => {
            eprintln!("❌ [DEVICE LOG] Không lấy được kết nối SQL: {}", e);
            return;
        }
    };
    let mut q = Query::new(
        r#"
        INSERT INTO dbo.device_logs (id, device_id, event_type, data, user_id, owner_id, created_at)
        SELECT NEWID(), d.id, @P2, @P3, @P4, COALESCE(d.owner_id, h.owner_id), SYSDATETIMEOFFSET()
        FROM dbo.devices d
        LEFT JOIN dbo.rooms r ON d.room_id = r.id
        LEFT JOIN dbo.houses h ON r.house_id = h.id
        WHERE d.id = @P1
        "#,
    );
    q.bind(device_id);
    q.bind(event_type);
    q.bind(data.to_string());
    q.bind(user_id);
    if let Err(e) = q.execute(&mut conn).await {
        eprintln!("❌ [DEVICE LOG] Ghi nhật ký lỗi: {}", e);
    }
}
