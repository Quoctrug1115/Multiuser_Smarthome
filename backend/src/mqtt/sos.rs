//! Nút SOS trên ESP32. Chip gửi lặp lại tới khi nhận được `sos/ack`, nên chỉ xác nhận khi đã
//! lưu được và có nhà nhận: đèn trên chip sáng nghĩa là người nhà thật sự đã được báo.

use rumqttc::{Publish, QoS};
use serde_json::Value;

use super::telemetry::resolve_chip_owners;
use super::topic::extract_chip_id;
use crate::services::sos;
use crate::AppState;

/// Mã của một lần bấm, do chip tự tạo.
fn press_id(payload: &[u8]) -> Option<String> {
    let id = serde_json::from_slice::<Value>(payload).ok()?.get("id")?.as_str()?.to_string();
    ((4..=40).contains(&id.len()) && id.chars().all(|c| c.is_ascii_alphanumeric())).then_some(id)
}

pub async fn handle_sos(state: &AppState, publish: &Publish) {
    let (Some(chip_id), Some(press)) = (extract_chip_id(&publish.topic), press_id(&publish.payload)) else {
        eprintln!("⚠️ [SOS] Gói tin không hợp lệ ở {}", publish.topic);
        return;
    };
    let owners = resolve_chip_owners(&state.db_pool, &chip_id).await;
    if owners.is_empty() {
        eprintln!("⚠️ [SOS] Chip {} chưa thuộc nhà nào, chưa báo được cho ai", chip_id);
        return;
    }
    for owner in owners.iter().filter_map(|o| o.parse().ok()) {
        if let Err(e) = sos::receive(state, owner, &chip_id, &press).await {
            eprintln!("❌ [SOS] Chưa lưu được, chờ chip gửi lại: {}", e);
            return;
        }
    }
    let topic = format!("smarthome/{}/sos/ack", chip_id);
    if let Err(e) = state.mqtt_client.publish(topic, QoS::AtLeastOnce, false, press).await {
        eprintln!("❌ [SOS] Không gửi được xác nhận: {}", e);
    }
}

#[cfg(test)]
mod tests {
    use super::press_id;

    #[test]
    fn doc_ma_lan_bam() {
        assert_eq!(press_id(br#"{"id":"a1b2c3d4"}"#).as_deref(), Some("a1b2c3d4"));
        for bad in [r#"{"id":"a"}"#, r#"{"id":"a b c d"}"#, r#"{"id":7}"#, "SOS", ""] {
            assert_eq!(press_id(bad.as_bytes()), None, "{bad}");
        }
    }
}
