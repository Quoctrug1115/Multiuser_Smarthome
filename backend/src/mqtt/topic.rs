//! Đọc mã chip từ topic và lọc chip lạ trên broker công cộng.

use std::sync::OnceLock;

/// Trích xuất chip_id từ topic dạng `smarthome/{chip_id}/...` (bỏ qua các prefix hệ thống).
pub fn extract_chip_id(topic: &str) -> Option<String> {
    let parts: Vec<&str> = topic.split('/').collect();
    if parts.len() >= 3 && parts[0].eq_ignore_ascii_case("smarthome") {
        let chip = parts[1].trim();
        if !chip.is_empty()
            && !chip.eq_ignore_ascii_case("devices")
            && !chip.eq_ignore_ascii_case("sensors")
            && !chip.eq_ignore_ascii_case("discovery")
        {
            return Some(chip.to_string());
        }
    }
    None
}

/// Topic có thuộc chip khai báo trong ALLOWED_CHIP_IDS (.env, cách nhau bằng dấu phẩy) không.
/// Broker công cộng gửi về cả thiết bị của người khác. Không khai báo thì coi như nhận mọi chip.
pub fn is_allowed_chip(topic: &str) -> bool {
    static ALLOWED: OnceLock<Vec<String>> = OnceLock::new();
    let allowed = ALLOWED.get_or_init(|| {
        std::env::var("ALLOWED_CHIP_IDS")
            .unwrap_or_default()
            .split(',')
            .map(|c| c.trim().to_string())
            .filter(|c| !c.is_empty())
            .collect()
    });
    let chip = topic.split('/').nth(1).unwrap_or("").trim();
    allowed.is_empty() || allowed.iter().any(|c| c.eq_ignore_ascii_case(chip))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn lay_chip_id_tu_topic() {
        assert_eq!(
            extract_chip_id("smarthome/ABC/telemetry").as_deref(),
            Some("ABC")
        );
        assert_eq!(extract_chip_id("smarthome/sensors/dht22"), None);
        assert_eq!(extract_chip_id("khac/ABC/telemetry"), None);
    }
}
