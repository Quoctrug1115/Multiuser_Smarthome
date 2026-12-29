//! Đồng bộ ngược trạng thái thực tế từ ESP32 (`.../state`) vào SQL Server và giao diện.

use rumqttc::Publish;
use std::collections::HashSet;
use uuid::Uuid;

use super::topic::is_allowed_chip;
use crate::services::device_log::{log_device_event, MANUAL_CONTROL};
use crate::AppState;

/// `warned_topics` giữ các topic lạ đã cảnh báo, để mỗi topic chỉ cảnh báo một lần.
pub async fn handle_state(
    state: &AppState,
    publish: &Publish,
    warned_topics: &mut HashSet<String>,
) {
    let base_topic = publish
        .topic
        .trim_end_matches("/state")
        .trim_end_matches('/')
        .to_string();
    let payload_str = String::from_utf8_lossy(&publish.payload).to_string();

    let (is_on, source) =
        if let Ok(json_val) = serde_json::from_str::<serde_json::Value>(&payload_str) {
            let on = json_val
                .get("is_on")
                .and_then(|v| v.as_bool())
                .unwrap_or_else(|| {
                    json_val
                        .get("status")
                        .and_then(|v| v.as_str())
                        .map(|s| s.eq_ignore_ascii_case("ON"))
                        .unwrap_or(false)
                });
            let src = json_val
                .get("source")
                .and_then(|v| v.as_str())
                .unwrap_or("device")
                .to_string();
            (on, src)
        } else {
            let upper = payload_str.trim().to_uppercase();
            (
                upper == "ON" || upper == "1" || upper == "TRUE",
                "device".to_string(),
            )
        };

    let status_str = if is_on { "ON" } else { "OFF" };

    // Cột current_state có CHECK ISJSON(...) = 1 -> luôn lưu chuỗi JSON hợp lệ
    let state_json = if serde_json::from_str::<serde_json::Value>(&payload_str).is_ok() {
        payload_str.clone()
    } else {
        serde_json::json!({ "is_on": is_on, "status": status_str }).to_string()
    };

    let mut conn = match state.db_pool.get().await {
        Ok(c) => c,
        Err(e) => {
            eprintln!("❌ [STATE SYNC] Không lấy được kết nối SQL: {}", e);
            return;
        }
    };

    let mut q = tiberius::Query::new(
        r#"
        UPDATE d
        SET d.is_on = @P1,
            d.status = @P2,
            d.is_online = 1,
            d.current_state = @P3,
            d.last_seen = SYSDATETIMEOFFSET()
        OUTPUT INSERTED.id,
            INSERTED.mqtt_topic,
            COALESCE(INSERTED.owner_id, h.owner_id) AS owner_id
        FROM dbo.devices d
        LEFT JOIN dbo.rooms r ON d.room_id = r.id
        LEFT JOIN dbo.houses h ON r.house_id = h.id
        WHERE LOWER(
            CASE
                WHEN RIGHT(RTRIM(LTRIM(d.mqtt_topic)), 1) = '/'
                THEN LEFT(RTRIM(LTRIM(d.mqtt_topic)), LEN(RTRIM(LTRIM(d.mqtt_topic))) - 1)
                ELSE RTRIM(LTRIM(d.mqtt_topic))
            END
        ) = LOWER(@P4)
        "#,
    );
    q.bind(is_on);
    q.bind(status_str);
    q.bind(state_json);
    q.bind(base_topic.clone());

    // [FIX #1/#3] Log rõ khi SQL lỗi hoặc không khớp thiết bị nào
    let mut matched = 0usize;
    match q.query(&mut conn).await {
        Ok(stream) => match stream.into_first_result().await {
            Ok(rows) => {
                for row in rows {
                    let Some(dev_id) = row.get::<Uuid, _>("id") else {
                        continue;
                    };
                    matched += 1;
                    let db_topic = row
                        .get::<&str, _>("mqtt_topic")
                        .filter(|t| !t.trim().is_empty())
                        .unwrap_or(&base_topic)
                        .to_string();
                    let owner_id = row.get::<Uuid, _>("owner_id").map(|u| u.to_string());
                    println!(
                        "🔄 [STATE SYNC] {} -> {} (source: {})",
                        db_topic, status_str, source
                    );
                    let ws_msg = serde_json::json!({
                        "type": "DEVICE_UPDATE",
                        "data": {
                            "id": dev_id.to_string(),
                            "owner_id": owner_id,
                            "mqtt_topic": db_topic,
                            "is_on": is_on,
                            "status": status_str,
                            "is_online": true,
                            "source": source
                        }
                    });
                    let _ = state.tx.send(ws_msg.to_string());
                    // Bấm nút trên thiết bị cũng là thói quen. Bỏ qua gói retain vì
                    // đó là trạng thái cũ broker gửi lại, không phải lần bấm mới
                    if source == "button" && !publish.retain {
                        log_device_event(
                            &state.db_pool,
                            dev_id,
                            MANUAL_CONTROL,
                            serde_json::json!({ "action": status_str, "source": "button" }),
                            None,
                        )
                        .await;
                    }
                }
            }
            Err(e) => eprintln!("❌ [STATE SYNC] Đọc kết quả SQL lỗi: {}", e),
        },
        Err(e) => eprintln!("❌ [STATE SYNC] UPDATE lỗi: {}", e),
    }
    if matched == 0
        && is_allowed_chip(&publish.topic)
        && warned_topics.len() < 500
        && warned_topics.insert(base_topic.clone())
    {
        eprintln!(
            "⚠️  [STATE SYNC] Nhận state từ '{}' nhưng KHÔNG có thiết bị nào trong dbo.devices có mqtt_topic = '{}'. \
             -> Sửa mqtt_topic của thiết bị cho khớp (hoặc thêm thiết bị bằng Discovery).",
            publish.topic, base_topic
        );
    }
}
