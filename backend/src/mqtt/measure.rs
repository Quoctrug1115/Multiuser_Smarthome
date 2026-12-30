//! Kết quả đo từ ESP32 ở `smarthome/<chip>/measure`, và lệnh gửi tới `.../measure/control`.

use rumqttc::{Publish, QoS};
use serde_json::json;
use std::time::Instant;

use super::topic::extract_chip_id;
use crate::services::measure::Report;
use crate::AppState;

pub async fn handle_report(state: &AppState, publish: &Publish) {
    let Some(chip_id) = extract_chip_id(&publish.topic) else {
        return;
    };
    match serde_json::from_slice::<Report>(&publish.payload) {
        Ok(report) => state.measures.lock().await.report(&chip_id, &report, Instant::now()),
        Err(e) => eprintln!("⚠️ [MEASURE] Gói tin không hợp lệ ở {}: {}", publish.topic, e),
    }
}

/// `action`: start hoặc cancel.
pub async fn send_command(state: &AppState, chip_id: &str, action: &str, id: &str) -> Result<(), String> {
    state
        .mqtt_client
        .publish(
            format!("smarthome/{}/measure/control", chip_id),
            QoS::AtLeastOnce,
            false,
            json!({ "action": action, "id": id }).to_string(),
        )
        .await
        .map_err(|e| e.to_string())
}
