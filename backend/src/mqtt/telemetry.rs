//! Dữ liệu cảm biến môi trường (DHT22 / LDR / PIR).

use rumqttc::Publish;
use std::sync::Arc;
use uuid::Uuid;

use super::availability::mark_chip_online;
use super::topic::{extract_chip_id, is_allowed_chip};
use crate::services::away;
use crate::{automation, AppState, SqlPool};

/// Phát số liệu cho đúng hộ, xét luật tự động hóa và lưu mẫu vào dbo.sensor_data.
pub async fn handle_telemetry(state: &Arc<AppState>, publish: &Publish) {
    if let Ok(raw_json) = serde_json::from_slice::<serde_json::Value>(&publish.payload) {
        let number = |name: &str, alias: &str| {
            raw_json
                .get(name)
                .or_else(|| raw_json.get(alias))
                .and_then(|v| v.as_f64())
        };
        let reading = automation::SensorReading {
            temperature: number("temperature", "temp"),
            humidity: number("humidity", "hum"),
            lux: number("lux", "light"),
            motion: raw_json
                .get("motion")
                .or_else(|| raw_json.get("pir"))
                .and_then(|v| v.as_bool().or_else(|| v.as_i64().map(|n| n > 0))),
        };
        let sensor_owners = if let Some(chip_id) = extract_chip_id(&publish.topic) {
            let owners = resolve_chip_owners(&state.db_pool, &chip_id).await;
            // Bỏ số liệu của chip lạ, không để ghi đè số liệu cảm biến của nhà mình
            if owners.is_empty() && !is_allowed_chip(&publish.topic) {
                return;
            }
            mark_chip_online(state, &chip_id).await;
            state.care_watch.lock().await.observe(&chip_id, &reading, chrono::Utc::now());
            owners
        } else {
            Vec::new()
        };
        let sensor_owner_uuids: Vec<Uuid> = sensor_owners
            .iter()
            .filter_map(|s| Uuid::parse_str(s).ok())
            .collect();

        let ws_msg = serde_json::json!({
            "type": "SENSOR_UPDATE",
            "data": {
                "topic": publish.topic,
                "owner_id": sensor_owners.first().cloned(),
                "owner_ids": sensor_owners,
                // Cảm biến hỏng hoặc không có thì gửi null để giao diện hiện "--", không bịa số
                "temperature": reading.temperature,
                "humidity": reading.humidity,
                "lux": reading.lux.map(|v| v as i32),
                "motion": reading.motion
            }
        });
        // Lưu cache chỉ số gần nhất để client mới/F5 nhận được ngay lập tức
        {
            let mut latest = state.latest_sensor.write().await;
            for owner in &sensor_owner_uuids {
                latest.insert(*owner, ws_msg.clone());
            }
        }

        let _ = state.tx.send(ws_msg.to_string());

        if reading.motion == Some(true) {
            let (state, owners) = (state.clone(), sensor_owner_uuids.clone());
            let chip = extract_chip_id(&publish.topic).unwrap_or_default();
            tokio::spawn(async move { away::on_motion(&state, &chip, &owners).await });
        }

        // Xét luật ở luồng riêng để không chặn vòng nhận MQTT
        {
            let state = state.clone();
            let owners = sensor_owner_uuids.clone();
            let chip = extract_chip_id(&publish.topic).unwrap_or_default();
            tokio::spawn(async move {
                automation::on_telemetry(&state, &chip, &owners, reading).await;
            });
        }

        if let Some(temperature) = reading.temperature {
            let pool = state.db_pool.clone();
            let topic = publish.topic.clone();
            tokio::spawn(async move {
                save_temperature_sample(&pool, &topic, &sensor_owner_uuids, temperature).await;
            });
        }
    }
}

/// Lưu mẫu dữ liệu cảm biến thật vào dbo.sensor_data (tối đa 1 mẫu / 30s / thiết bị).
async fn save_temperature_sample(pool: &SqlPool, topic: &str, owners: &[Uuid], temperature: f64) {
    let Ok(mut conn) = pool.get().await else {
        return;
    };

    let chip_prefix = extract_chip_id(topic)
        .map(|c| format!("smarthome/{}/%", c))
        .unwrap_or_else(|| topic.to_string());

    let mut dev_q = tiberius::Query::new(
        r#"
        SELECT d.id, COALESCE(d.owner_id, h.owner_id) AS tenant_id
        FROM dbo.devices d
        LEFT JOIN dbo.rooms r ON d.room_id = r.id
        LEFT JOIN dbo.houses h ON r.house_id = h.id
        WHERE (
            LOWER(LTRIM(d.mqtt_topic)) = LOWER(LTRIM(@P1))
            OR LOWER(LTRIM(d.mqtt_topic)) LIKE LOWER(@P2)
        )
        AND LOWER(COALESCE(d.device_type, N'')) IN (N'sensor', N'dht22')
        "#,
    );
    dev_q.bind(topic);
    dev_q.bind(&chip_prefix);

    let rows = match dev_q.query(&mut conn).await {
        Ok(s) => s.into_first_result().await.unwrap_or_default(),
        Err(_) => return,
    };

    for r in rows {
        let Some(dev_id) = r.get::<Uuid, _>("id") else {
            continue;
        };
        if !owners.is_empty() {
            if let Some(tid) = r.get::<Uuid, _>("tenant_id") {
                if !owners.contains(&tid) {
                    continue;
                }
            }
        }

        let mut ins = tiberius::Query::new(
            r#"
            IF NOT EXISTS (
                SELECT 1 FROM dbo.sensor_data
                WHERE device_id = @P1
                  AND [time] > DATEADD(SECOND, -30, SYSDATETIMEOFFSET())
            )
            INSERT INTO dbo.sensor_data ([time], device_id, sensor_type, [value])
            VALUES (SYSDATETIMEOFFSET(), @P1, N'temperature', @P2)
            "#,
        );
        ins.bind(dev_id);
        ins.bind(temperature);
        let _ = ins.execute(&mut conn).await;
    }
}

/// Tìm tất cả owner_id (tenant) có đăng ký thiết bị thuộc chip_id này.
pub async fn resolve_chip_owners(pool: &SqlPool, chip_id: &str) -> Vec<String> {
    let Ok(mut conn) = pool.get().await else {
        return Vec::new();
    };
    let prefix = format!("smarthome/{}/", chip_id.trim());
    let mut q = tiberius::Query::new(
        r#"
        SELECT DISTINCT COALESCE(d.owner_id, h.owner_id) AS owner_id
        FROM dbo.devices d
        LEFT JOIN dbo.rooms r ON d.room_id = r.id
        LEFT JOIN dbo.houses h ON r.house_id = h.id
        WHERE LEFT(LOWER(LTRIM(d.mqtt_topic)), LEN(@P1)) = LOWER(@P1)
          AND COALESCE(d.owner_id, h.owner_id) IS NOT NULL
        "#,
    );
    q.bind(prefix);
    let Ok(stream) = q.query(&mut conn).await else {
        return Vec::new();
    };
    let Ok(rows) = stream.into_first_result().await else {
        return Vec::new();
    };
    rows.into_iter()
        .filter_map(|r| r.get::<Uuid, _>("owner_id").map(|u| u.to_string()))
        .collect()
}
