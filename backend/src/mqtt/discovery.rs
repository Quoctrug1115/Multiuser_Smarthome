//! Thiết bị tự báo danh qua `smarthome/discovery`, dùng cho nút "Quét thiết bị".

use rumqttc::Publish;

use crate::AppState;

pub async fn handle_discovery(state: &AppState, publish: &Publish) {
    if let Ok(device_json) = serde_json::from_slice::<serde_json::Value>(&publish.payload) {
        if let Some(topic) = device_json.get("mqtt_topic").and_then(|v| v.as_str()) {
            let mut discovered = state.discovered_devices.write().await;
            if discovered.len() > 500 {
                discovered.clear(); // chặn phình RAM
            }
            discovered.insert(topic.to_string(), device_json.clone());
            println!("[DISCOVERY] Phát hiện thiết bị: {}", topic);
        }
    }
}
