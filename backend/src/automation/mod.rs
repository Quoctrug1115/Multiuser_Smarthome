//! Bộ máy tự động hóa: đọc luật IF-THEN trong dbo.automations và gửi lệnh MQTT.
//!
//! - Luật theo cảm biến được xét mỗi khi chip của đúng hộ đó gửi telemetry.
//! - Luật theo giờ được xét mỗi phút, theo giờ Việt Nam.

mod condition;

use chrono::{DateTime, FixedOffset, Timelike, Utc};
use rumqttc::QoS;
use serde_json::json;
use std::collections::HashMap;
use std::sync::Arc;
use std::time::{Duration, Instant};
use tiberius::Query;
use uuid::Uuid;

use condition::{conditions_from_row, matches, reason, start_minute, Condition};
pub use condition::{parse_conditions, SensorReading};

use crate::services::device_log::{log_device_event, AUTOMATION};
use crate::AppState;

/// Chờ ESP32 phản hồi trạng thái bao lâu trước khi gửi lại lệnh.
const RESEND_AFTER: Duration = Duration::from_secs(30);

// ============================================================================
// QUYẾT ĐỊNH GỬI LỆNH
// ============================================================================

/// Mỗi luật cảm biến chỉ tác động một lần cho mỗi lần điều kiện chuyển sang đúng.
/// Nhờ vậy khi trời vẫn nóng mà người dùng tự tắt quạt, luật không bật lại ngay.
#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Phase {
    /// Điều kiện chưa đúng, sẵn sàng kích hoạt.
    Armed,
    /// Đã gửi lệnh, đang chờ thiết bị phản hồi.
    Sent(Instant),
    /// Thiết bị đã ở trạng thái mong muốn trong lần này.
    Done,
}

#[derive(Debug, PartialEq)]
pub enum Decision {
    Nothing,
    /// `first` = false nghĩa là gửi lại vì chưa thấy thiết bị phản hồi.
    Send { first: bool },
}

pub fn decide(
    phase: Phase,
    matched: bool,
    is_on: bool,
    is_online: bool,
    want_on: bool,
    now: Instant,
) -> (Phase, Decision) {
    if !matched {
        return (Phase::Armed, Decision::Nothing);
    }
    if phase == Phase::Done || is_on == want_on {
        return (Phase::Done, Decision::Nothing);
    }
    if !is_online {
        return (phase, Decision::Nothing);
    }
    match phase {
        Phase::Sent(at) if now.duration_since(at) < RESEND_AFTER => (phase, Decision::Nothing),
        Phase::Sent(_) => (Phase::Sent(now), Decision::Send { first: false }),
        _ => (Phase::Sent(now), Decision::Send { first: true }),
    }
}

// ============================================================================
// LUẬT VÀ THIẾT BỊ
// ============================================================================

#[derive(Debug, Clone)]
struct Rule {
    id: Uuid,
    owner_id: Uuid,
    name: String,
    conditions: Vec<Condition>,
    want_on: bool,
    device_id: Option<Uuid>,
    action_text: String,
}

#[derive(Debug, Clone)]
pub struct Target {
    pub id: Uuid,
    pub name: String,
    pub device_type: String,
    pub mqtt_topic: String,
    pub is_on: bool,
    pub is_online: bool,
}

/// Luật cũ không lưu device_id: đoán theo chữ "quạt"/"đèn" trong phần hành động.
pub fn pick_target<'a>(
    devices: &'a [Target],
    device_id: Option<Uuid>,
    action_text: &str,
) -> Option<&'a Target> {
    if let Some(id) = device_id {
        return devices.iter().find(|d| d.id == id);
    }
    let action = action_text.to_lowercase();
    let wanted = if action.contains("quạt") || action.contains("fan") {
        "fan"
    } else if action.contains("đèn") || action.contains("light") {
        "light"
    } else {
        return None;
    };
    devices
        .iter()
        .find(|d| d.device_type.eq_ignore_ascii_case(wanted))
}

async fn load_active_rules(state: &AppState, owners: Option<&[Uuid]>) -> Vec<Rule> {
    let Ok(mut conn) = state.db_pool.get().await else {
        return Vec::new();
    };
    // Luật không có owner_id thì chủ nhà không thấy và không tắt được, nên không chạy
    let result = conn
        .query(
            r#"
            SELECT id, owner_id, name, condition_text, condition_type, operator,
                   threshold, action, action_text, device_id
            FROM dbo.automations
            WHERE is_active = 1 AND owner_id IS NOT NULL
            "#,
            &[],
        )
        .await;
    let rows = match result {
        Ok(stream) => stream.into_first_result().await,
        Err(e) => Err(e),
    };
    let rows = match rows {
        Ok(rows) => rows,
        Err(e) => {
            eprintln!("❌ [AUTOMATION] Lỗi truy vấn dbo.automations: {}", e);
            return Vec::new();
        }
    };

    rows.iter()
        .filter_map(|row| {
            let owner_id = row.get::<Uuid, _>("owner_id")?;
            if owners.is_some_and(|list| !list.contains(&owner_id)) {
                return None;
            }
            let text = |col: &str| row.get::<&str, _>(col).unwrap_or("").to_string();
            let action = text("action").trim().to_uppercase();
            Some(Rule {
                id: row.get::<Uuid, _>("id")?,
                owner_id,
                name: text("name"),
                conditions: conditions_from_row(
                    &text("condition_text"),
                    &text("condition_type"),
                    &text("operator"),
                    row.get::<f64, _>("threshold").unwrap_or(0.0),
                )?,
                want_on: action != "OFF",
                device_id: Uuid::parse_str(text("device_id").trim()).ok(),
                action_text: text("action_text"),
            })
        })
        .collect()
}

/// Các thiết bị bật/tắt được của một hộ.
pub async fn load_targets(state: &AppState, owner_id: Uuid) -> Vec<Target> {
    let Ok(mut conn) = state.db_pool.get().await else {
        return Vec::new();
    };
    let mut q = Query::new(
        r#"
        SELECT d.id, d.name, d.device_type, d.mqtt_topic, d.is_on,
               ISNULL(d.is_online, CAST(1 AS BIT)) AS is_online
        FROM dbo.devices d
        LEFT JOIN dbo.rooms r ON d.room_id = r.id
        LEFT JOIN dbo.houses h ON r.house_id = h.id
        WHERE COALESCE(d.owner_id, h.owner_id) = @P1
          AND LOWER(d.device_type) NOT IN (N'sensor', N'dht22')
        "#,
    );
    q.bind(owner_id);
    let rows = match q.query(&mut conn).await {
        Ok(stream) => stream.into_first_result().await,
        Err(e) => Err(e),
    }
    .unwrap_or_else(|e| {
        eprintln!("❌ [AUTOMATION] Lỗi truy vấn thiết bị: {}", e);
        Vec::new()
    });
    rows.iter()
        .filter_map(|row| {
            Some(Target {
                id: row.get::<Uuid, _>("id")?,
                name: row.get::<&str, _>("name").unwrap_or("").to_string(),
                device_type: row.get::<&str, _>("device_type").unwrap_or("").to_string(),
                mqtt_topic: row.get::<&str, _>("mqtt_topic").unwrap_or("").to_string(),
                is_on: row.get::<bool, _>("is_on").unwrap_or(false),
                is_online: row.get::<bool, _>("is_online").unwrap_or(true),
            })
        })
        .collect()
}

async fn send_command(state: &AppState, rule: &Rule, target: &Target, reason: &str, log: bool) {
    publish_command(state, &rule.name, rule.want_on, target, reason, log).await;
}

/// Đèn này có thuộc hộ này không.
pub async fn is_light_of(state: &AppState, owner_id: Uuid, device_id: Uuid) -> bool {
    load_targets(state, owner_id)
        .await
        .iter()
        .any(|t| t.id == device_id && t.device_type.to_lowercase().contains("light"))
}

/// Bật đèn để nhắc việc. Đèn đang bật sẵn hoặc mất kết nối thì bỏ qua.
pub async fn turn_on_light(state: &AppState, owner_id: Uuid, device_id: Uuid) {
    let targets = load_targets(state, owner_id).await;
    if let Some(light) = targets.iter().find(|t| t.id == device_id && t.is_online && !t.is_on) {
        // Nhật ký thiết bị cả nhà đều xem được, nên không ghi là nhắc uống thuốc
        publish_command(state, "Nhắc việc bằng đèn", true, light, "tới giờ", true).await;
    }
}

/// Gửi lệnh rồi ghi vào lịch sử nếu `log`.
async fn publish_command(
    state: &AppState,
    name: &str,
    want_on: bool,
    target: &Target,
    reason: &str,
    log: bool,
) {
    if !send_power(state, target, want_on).await {
        return;
    }
    let command = if want_on { "ON" } else { "OFF" };
    println!("⚡ [AUTOMATION] '{}' ({}) -> {} = {}", name, reason, target.mqtt_topic, command);
    if log {
        let data = json!({ "action": command, "rule": name, "reason": reason });
        log_device_event(&state.db_pool, target.id, AUTOMATION, data, None).await;
    }
}

/// Chỉ gửi lệnh tới /control. Trạng thái trong DB và trên giao diện đổi khi ESP32 phản hồi /state.
pub async fn send_power(state: &AppState, target: &Target, want_on: bool) -> bool {
    let command = if want_on { "ON" } else { "OFF" };
    let topic = format!("{}/control", target.mqtt_topic.trim().trim_end_matches('/'));
    let sent = state.mqtt_client.publish(&topic, QoS::AtLeastOnce, false, command.as_bytes()).await;
    if let Err(e) = &sent {
        eprintln!("❌ [AUTOMATION] Gửi lệnh tới {} lỗi: {}", topic, e);
    }
    sent.is_ok()
}

/// Số liệu cũ hơn mức này thì luật theo giờ không dùng nữa.
const FRESH_READING: Duration = Duration::from_secs(120);

/// Những gì bộ máy cần nhớ giữa các lần xét, chỉ giữ trong bộ nhớ.
#[derive(Default)]
pub struct RuleMemory {
    /// Theo từng luật và từng chip: hai phòng nóng lạnh khác nhau không làm luật chạy đi chạy lại.
    phases: HashMap<(Uuid, String), (Uuid, Phase)>,
    /// Số liệu mới nhất của từng chip, theo chủ hộ. Luật theo giờ cần tới.
    readings: HashMap<Uuid, HashMap<String, (Instant, SensorReading)>>,
}

/// Xét các luật cảm biến của những hộ sở hữu chip vừa gửi số liệu.
pub async fn on_telemetry(state: &AppState, chip: &str, owners: &[Uuid], reading: SensorReading) {
    if owners.is_empty() {
        return;
    }
    // Giữ khóa suốt lượt xét để hai gói tin liền nhau không cùng gửi một lệnh
    let mut memory = state.rule_memory.lock().await;
    let at = Instant::now();
    for owner in owners {
        memory.readings.entry(*owner).or_default().insert(chip.to_string(), (at, reading));
    }
    let rules = load_active_rules(state, Some(owners)).await;
    let mut targets: HashMap<Uuid, Vec<Target>> = HashMap::new();
    let mut seen = HashMap::new();
    let now = vietnam_now();
    let minute = now.hour() * 60 + now.minute();

    for rule in &rules {
        if start_minute(&rule.conditions).is_some() {
            continue;
        }
        let key = (rule.id, chip.to_string());
        let phase = memory.phases.get(&key).map_or(Phase::Armed, |(_, p)| *p);
        let Some(matched) = matches(&rule.conditions, &reading, minute) else {
            seen.insert(key, (rule.owner_id, phase));
            continue;
        };
        if !targets.contains_key(&rule.owner_id) {
            targets.insert(rule.owner_id, load_targets(state, rule.owner_id).await);
        }
        let Some(target) =
            pick_target(&targets[&rule.owner_id], rule.device_id, &rule.action_text)
        else {
            continue;
        };
        let (next, decision) =
            decide(phase, matched, target.is_on, target.is_online, rule.want_on, at);
        seen.insert(key, (rule.owner_id, next));
        if let Decision::Send { first } = decision {
            let reason = reason(&rule.conditions, &reading, minute);
            send_command(state, rule, target, &reason, first).await;
        }
    }

    // Luật vừa bị tắt hoặc xóa thì quên trạng thái, để khi bật lại sẽ xét từ đầu.
    // Hộ khác không có trong lượt này thì giữ nguyên.
    let active: Vec<Uuid> = rules.iter().map(|r| r.id).collect();
    memory.phases.retain(|(rule, seen_chip), (owner, _)| {
        !owners.contains(owner) || (seen_chip != chip && active.contains(rule))
    });
    memory.phases.extend(seen);
}

pub fn vietnam_offset() -> FixedOffset {
    FixedOffset::east_opt(7 * 3600).expect("múi giờ hợp lệ")
}

pub fn vietnam_now() -> DateTime<FixedOffset> {
    Utc::now().with_timezone(&vietnam_offset())
}

/// Các phút (tính từ 0 giờ, giờ Việt Nam) cần xét, từ sau lần xét trước đến hiện tại.
/// Bù tối đa 5 phút nếu máy bị treo, để khỏi chạy dồn luật của cả ngày.
pub fn due_minutes(last: Option<i64>, now: DateTime<Utc>) -> (i64, Vec<u32>) {
    let current = now.timestamp().div_euclid(60);
    let from = last.map_or(current, |l| (l + 1).max(current - 4));
    let vietnam = vietnam_offset();
    let minutes = (from..=current)
        .filter_map(|m| DateTime::from_timestamp(m * 60, 0))
        .map(|t| t.with_timezone(&vietnam))
        .map(|t| t.hour() * 60 + t.minute())
        .collect();
    (current, minutes)
}

/// Luồng nền chạy các luật theo giờ.
pub fn start_scheduler(state: Arc<AppState>) {
    tokio::spawn(async move {
        let mut last: Option<i64> = None;
        loop {
            let (current, minutes) = due_minutes(last, Utc::now());
            last = Some(current);
            if !minutes.is_empty() {
                run_schedule(&state, &minutes).await;
            }
            tokio::time::sleep(Duration::from_secs(5)).await;
        }
    });
}

async fn run_schedule(state: &AppState, minutes: &[u32]) {
    for rule in load_active_rules(state, None).await {
        let Some(minute) = start_minute(&rule.conditions).filter(|m| minutes.contains(m)) else {
            continue;
        };
        let Some(reading) = matching_reading(state, &rule, minute).await else {
            println!("⏭️  [AUTOMATION] '{}' tới giờ nhưng điều kiện cảm biến không đúng", rule.name);
            continue;
        };
        let targets = load_targets(state, rule.owner_id).await;
        let Some(target) = pick_target(&targets, rule.device_id, &rule.action_text) else {
            eprintln!("⚠️  [AUTOMATION] '{}' không tìm thấy thiết bị đích", rule.name);
            continue;
        };
        if !target.is_online {
            eprintln!("⚠️  [AUTOMATION] '{}' tới giờ nhưng thiết bị đang offline", rule.name);
            continue;
        }
        if target.is_on == rule.want_on {
            continue;
        }
        let reason = reason(&rule.conditions, &reading, minute);
        send_command(state, &rule, target, &reason, true).await;
    }
}

/// Số liệu của chip làm mọi điều kiện đúng. Luật chỉ có giờ thì không cần cảm biến.
/// Không có số liệu mới thì trả về None: thà không chạy còn hơn đoán.
async fn matching_reading(state: &AppState, rule: &Rule, minute: u32) -> Option<SensorReading> {
    let empty = SensorReading::default();
    if matches(&rule.conditions, &empty, minute) == Some(true) {
        return Some(empty);
    }
    let memory = state.rule_memory.lock().await;
    memory
        .readings
        .get(&rule.owner_id)?
        .values()
        .filter(|(at, _)| at.elapsed() < FRESH_READING)
        .map(|(_, reading)| *reading)
        .find(|reading| matches(&rule.conditions, reading, minute) == Some(true))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn chi_kich_hoat_mot_lan_moi_khi_dieu_kien_dung() {
        let t0 = Instant::now();
        // Trời nóng, quạt tắt: gửi lệnh
        let (p, d) = decide(Phase::Armed, true, false, true, true, t0);
        assert_eq!(d, Decision::Send { first: true });
        // Chưa phản hồi: chờ, không gửi dồn dập
        let (p, d) = decide(p, true, false, true, true, t0 + Duration::from_secs(5));
        assert_eq!(d, Decision::Nothing);
        // Quạt đã bật
        let (p, d) = decide(p, true, true, true, true, t0 + Duration::from_secs(8));
        assert_eq!((p, &d), (Phase::Done, &Decision::Nothing));
        // Người dùng tự tắt khi trời vẫn nóng: tôn trọng
        let (p, d) = decide(p, true, false, true, true, t0 + Duration::from_secs(60));
        assert_eq!((p, &d), (Phase::Done, &Decision::Nothing));
        // Trời mát rồi nóng lại: kích hoạt lại
        let (p, _) = decide(p, false, false, true, true, t0 + Duration::from_secs(90));
        let (_, d) = decide(p, true, false, true, true, t0 + Duration::from_secs(95));
        assert_eq!(d, Decision::Send { first: true });
    }

    #[test]
    fn gui_lai_khi_thiet_bi_khong_phan_hoi_va_cho_khi_offline() {
        let t0 = Instant::now();
        let (_, d) = decide(Phase::Sent(t0), true, false, true, true, t0 + RESEND_AFTER);
        assert_eq!(d, Decision::Send { first: false });
        // Offline thì không gửi, có mạng lại mới gửi
        let (p, d) = decide(Phase::Armed, true, false, false, true, t0);
        assert_eq!((p, &d), (Phase::Armed, &Decision::Nothing));
        let (_, d) = decide(p, true, false, true, true, t0);
        assert_eq!(d, Decision::Send { first: true });
    }

    #[test]
    fn chon_dung_thiet_bi() {
        let device = |kind: &str| Target {
            id: Uuid::new_v4(),
            name: String::new(),
            device_type: kind.to_string(),
            mqtt_topic: String::new(),
            is_on: false,
            is_online: true,
        };
        let devices = [device("light"), device("fan")];
        assert_eq!(pick_target(&devices, Some(devices[0].id), "Bật quạt").unwrap().id, devices[0].id);
        assert_eq!(pick_target(&devices, None, "bật quạt").unwrap().id, devices[1].id);
        assert!(pick_target(&devices, None, "Bật máy bơm").is_none());
        // Thiết bị đã bị xóa: không điều khiển nhầm cái khác
        assert!(pick_target(&devices, Some(Uuid::new_v4()), "bật quạt").is_none());
    }

    #[test]
    fn lich_theo_gio_viet_nam_khong_sot_khong_lap() {
        let at = |s: &str| s.parse::<DateTime<Utc>>().unwrap();
        // 16:00 UTC là 23:00 ở Việt Nam
        let (last, minutes) = due_minutes(None, at("2026-12-30T16:00:03Z"));
        assert_eq!(minutes, vec![23 * 60]);
        let (last, minutes) = due_minutes(Some(last), at("2026-12-30T16:00:58Z"));
        assert!(minutes.is_empty());
        let (last, minutes) = due_minutes(Some(last), at("2026-12-30T16:02:10Z"));
        assert_eq!(minutes, vec![23 * 60 + 1, 23 * 60 + 2]);
        // Máy ngủ nhiều giờ: chỉ bù 5 phút gần nhất
        let (_, minutes) = due_minutes(Some(last), at("2026-12-30T22:00:00Z"));
        assert_eq!(minutes.len(), 5);
        // Qua nửa đêm
        let (_, minutes) = due_minutes(None, at("2026-12-30T17:00:00Z"));
        assert_eq!(minutes, vec![0]);
    }
}
