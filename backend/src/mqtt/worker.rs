//! Kết nối broker và chuyển mỗi gói tin tới đúng nơi xử lý.

use rumqttc::{AsyncClient, Event, EventLoop, Incoming, MqttOptions, Publish, QoS};
use std::collections::HashSet;
use std::sync::Arc;
use std::time::Duration;
use uuid::Uuid;

use super::{availability, discovery, measure, sos, state_sync, telemetry};
use crate::AppState;

/// Broker không có giá trị mặc định: trên broker công cộng ai biết topic cũng bật/tắt được thiết bị.
fn require_env(name: &str, value: Option<String>) -> Result<String, String> {
    value.filter(|v| !v.trim().is_empty()).ok_or_else(|| {
        format!("Thiếu {name} trong backend/.env: hãy chạy `bash mosquitto/setup.sh` trong thư mục backend để tạo broker riêng")
    })
}

/// Tạo client theo biến môi trường MQTT_HOST, MQTT_PORT, MQTT_USER, MQTT_PASS.
pub fn connect() -> Result<(AsyncClient, EventLoop), String> {
    let env = |name: &str| require_env(name, std::env::var(name).ok());
    let (mqtt_host, user, pass) = (env("MQTT_HOST")?, env("MQTT_USER")?, env("MQTT_PASS")?);
    let mqtt_port: u16 = std::env::var("MQTT_PORT")
        .unwrap_or_else(|_| "1883".to_string())
        .parse()
        .unwrap_or(1883);

    let client_id = format!("rust_axum_hub_{}", &Uuid::new_v4().to_string()[..8]);
    let mut mqttoptions = MqttOptions::new(client_id, &mqtt_host, mqtt_port);
    mqttoptions.set_keep_alive(Duration::from_secs(15));
    mqttoptions.set_credentials(user, pass);

    // [FIX #2] KHÔNG subscribe trước vòng lặp: rumqttc (clean_session = true) sẽ mất toàn bộ
    // subscription sau mỗi lần reconnect. Việc subscribe thực hiện mỗi khi nhận ConnAck trong `start`.
    let connection = AsyncClient::new(mqttoptions, 50);
    println!("MQTT Worker sẽ kết nối tới {}:{}", mqtt_host, mqtt_port);

    Ok(connection)
}

/// Luồng MQTT Worker: state ACK, availability (LWT), discovery, telemetry.
pub fn start(state: Arc<AppState>, mut eventloop: EventLoop) {
    tokio::spawn(async move {
        // Mỗi topic lạ chỉ cảnh báo một lần, tránh ngập log
        let mut warned_topics: HashSet<String> = HashSet::new();
        loop {
            match eventloop.poll().await {
                Ok(Event::Incoming(Incoming::ConnAck(_))) => subscribe_all(&state.mqtt_client),
                Ok(Event::Incoming(Incoming::Publish(publish))) => {
                    dispatch(&state, &publish, &mut warned_topics).await;
                }
                Ok(_) => {}
                Err(e) => {
                    // [FIX #2] Log rõ lý do rớt kết nối trước khi thử lại
                    eprintln!("❌ [MQTT] Mất kết nối Broker: {:?} -> thử lại sau 2s", e);
                    tokio::time::sleep(Duration::from_secs(2)).await;
                }
            }
        }
    });
}

async fn dispatch(state: &Arc<AppState>, publish: &Publish, warned_topics: &mut HashSet<String>) {
    let topic = publish.topic.as_str();
    if topic.ends_with("/state") {
        state_sync::handle_state(state, publish, warned_topics).await;
    } else if topic.ends_with("/availability") {
        availability::handle_availability(state, publish).await;
    } else if topic.ends_with("/sos") {
        sos::handle_sos(state, publish).await;
    } else if topic.ends_with("/measure") {
        measure::handle_report(state, publish).await;
    } else if topic == "smarthome/discovery" {
        discovery::handle_discovery(state, publish).await;
    } else if topic.starts_with("smarthome/sensors") || topic.ends_with("/telemetry") {
        telemetry::handle_telemetry(state, publish).await;
    }
}

/// [FIX #2] Mỗi lần (re)connect thành công đều subscribe lại toàn bộ topic.
fn subscribe_all(client: &AsyncClient) {
    println!("✅ [MQTT] Đã kết nối Broker -> subscribe lại các topic...");
    let subs: [(&str, QoS); 8] = [
        ("smarthome/+/state", QoS::AtLeastOnce), // smarthome/{chip_id}/state
        ("smarthome/+/+/state", QoS::AtLeastOnce), // smarthome/{chip_id}/{channel}/state & legacy
        ("smarthome/+/availability", QoS::AtLeastOnce), // LWT ONLINE/OFFLINE
        ("smarthome/+/sos", QoS::AtLeastOnce),
        ("smarthome/+/measure", QoS::AtLeastOnce),
        ("smarthome/+/telemetry", QoS::AtMostOnce),
        ("smarthome/sensors/#", QoS::AtMostOnce),
        ("smarthome/discovery", QoS::AtMostOnce),
    ];
    for (topic, qos) in subs {
        if let Err(e) = client.try_subscribe(topic, qos) {
            eprintln!("❌ [MQTT] subscribe '{}' lỗi: {:?}", topic, e);
        }
    }
    // [FIX #7] Yêu cầu mọi ESP32 đang online báo danh lại (discovery không retain)
    let _ = client.try_publish("smarthome/discovery/request", QoS::AtMostOnce, false, "1");
}

#[cfg(test)]
mod tests {
    use super::require_env;

    #[test]
    fn thieu_cau_hinh_broker_thi_bao_loi() {
        assert!(require_env("MQTT_USER", None).unwrap_err().contains("MQTT_USER"));
        assert!(require_env("MQTT_PASS", Some(" ".into())).is_err());
        assert_eq!(require_env("MQTT_HOST", Some("127.0.0.1".into())).unwrap(), "127.0.0.1");
    }
}
