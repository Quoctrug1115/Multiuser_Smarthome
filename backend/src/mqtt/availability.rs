//! Trạng thái Online / Offline của thiết bị.

use rumqttc::Publish;
use uuid::Uuid;

use super::topic::is_allowed_chip;
use crate::AppState;

/// Xử lý `.../availability`: ESP32 báo ONLINE, broker báo OFFLINE thay khi thiết bị mất kết nối (LWT).
pub async fn handle_availability(state: &AppState, publish: &Publish) {
    let chip_prefix = format!("{}/", publish.topic.trim_end_matches("/availability"));
    let avail_str = String::from_utf8_lossy(&publish.payload)
        .trim()
        .to_uppercase();
    let is_online = avail_str == "ONLINE";

    let mut conn = match state.db_pool.get().await {
        Ok(c) => c,
        Err(e) => {
            eprintln!("❌ [AVAILABILITY] Không lấy được kết nối SQL: {}", e);
            return;
        }
    };

    let mut q = tiberius::Query::new(
        r#"
        UPDATE d
        SET d.is_online = @P1,
            d.last_seen = CASE WHEN @P1 = 1 THEN SYSDATETIMEOFFSET() ELSE d.last_seen END
        OUTPUT INSERTED.id,
            INSERTED.mqtt_topic,
            ISNULL(INSERTED.is_on, CAST(0 AS BIT)) AS is_on,
            COALESCE(INSERTED.owner_id, h.owner_id) AS owner_id
        FROM dbo.devices d
        LEFT JOIN dbo.rooms r ON d.room_id = r.id
        LEFT JOIN dbo.houses h ON r.house_id = h.id
        WHERE LEFT(LOWER(LTRIM(d.mqtt_topic)), LEN(@P2)) = LOWER(@P2)
        "#,
    );
    q.bind(is_online);
    q.bind(chip_prefix);

    match q.query(&mut conn).await {
        Ok(stream) => match stream.into_first_result().await {
            Ok(rows) => {
                if !rows.is_empty() || is_allowed_chip(&publish.topic) {
                    println!(
                        "📡 [AVAILABILITY] {} -> {} ({} thiết bị)",
                        publish.topic,
                        if is_online { "ONLINE" } else { "OFFLINE" },
                        rows.len()
                    );
                }
                for row in rows {
                    let Some(dev_id) = row.get::<Uuid, _>("id") else {
                        continue;
                    };
                    let topic = row.get::<&str, _>("mqtt_topic").unwrap_or("").to_string();
                    let is_on = row.get::<bool, _>("is_on").unwrap_or(false);
                    let owner_id = row.get::<Uuid, _>("owner_id").map(|u| u.to_string());
                    let ws_msg = serde_json::json!({
                        "type": "DEVICE_UPDATE",
                        "data": {
                            "id": dev_id.to_string(),
                            "owner_id": owner_id,
                            "mqtt_topic": topic,
                            "is_on": is_on,
                            "status": if is_on { "ON" } else { "OFF" },
                            "is_online": is_online,
                            "source": "availability"
                        }
                    });
                    let _ = state.tx.send(ws_msg.to_string());
                }
            }
            Err(e) => eprintln!("❌ [AVAILABILITY] Đọc kết quả SQL lỗi: {}", e),
        },
        Err(e) => eprintln!("❌ [AVAILABILITY] UPDATE lỗi: {}", e),
    };
}

/// Chip còn gửi telemetry tức là đang online. Khi ESP32 kết nối lại, LWT "OFFLINE" của phiên cũ
/// có thể tới sau "ONLINE" của phiên mới, làm thiết bị kẹt ở trạng thái offline.
pub async fn mark_chip_online(state: &AppState, chip_id: &str) {
    let mut conn = match state.db_pool.get().await {
        Ok(c) => c,
        Err(e) => {
            eprintln!("❌ [AVAILABILITY] Không lấy được kết nối SQL: {}", e);
            return;
        }
    };
    let mut q = tiberius::Query::new(
        r#"
        UPDATE d
        SET d.is_online = 1,
            d.last_seen = SYSDATETIMEOFFSET()
        OUTPUT INSERTED.id,
            INSERTED.mqtt_topic,
            ISNULL(INSERTED.is_on, CAST(0 AS BIT)) AS is_on,
            COALESCE(INSERTED.owner_id, h.owner_id) AS owner_id
        FROM dbo.devices d
        LEFT JOIN dbo.rooms r ON d.room_id = r.id
        LEFT JOIN dbo.houses h ON r.house_id = h.id
        WHERE LEFT(LOWER(LTRIM(d.mqtt_topic)), LEN(@P1)) = LOWER(@P1)
          AND d.is_online = 0
        "#,
    );
    q.bind(format!("smarthome/{}/", chip_id));
    let rows = match q.query(&mut conn).await {
        Ok(stream) => stream.into_first_result().await,
        Err(e) => Err(e),
    };
    let rows = match rows {
        Ok(rows) => rows,
        Err(e) => {
            eprintln!("❌ [AVAILABILITY] UPDATE lỗi: {}", e);
            return;
        }
    };
    if !rows.is_empty() {
        println!(
            "📡 [AVAILABILITY] {} vẫn gửi telemetry -> ONLINE ({} thiết bị)",
            chip_id,
            rows.len()
        );
    }
    for row in rows {
        let Some(dev_id) = row.get::<Uuid, _>("id") else {
            continue;
        };
        let is_on = row.get::<bool, _>("is_on").unwrap_or(false);
        let ws_msg = serde_json::json!({
            "type": "DEVICE_UPDATE",
            "data": {
                "id": dev_id.to_string(),
                "owner_id": row.get::<Uuid, _>("owner_id").map(|u| u.to_string()),
                "mqtt_topic": row.get::<&str, _>("mqtt_topic").unwrap_or(""),
                "is_on": is_on,
                "status": if is_on { "ON" } else { "OFF" },
                "is_online": true,
                "source": "telemetry"
            }
        });
        let _ = state.tx.send(ws_msg.to_string());
    }
}
