//! Bộ máy tự động hóa: đọc luật IF-THEN trong dbo.automations và gửi lệnh MQTT.
//!
//! - Luật theo cảm biến được xét mỗi khi chip của đúng hộ đó gửi telemetry.
//! - Luật theo giờ được xét mỗi phút, theo giờ Việt Nam.

use chrono::{DateTime, FixedOffset, Timelike, Utc};
use rumqttc::QoS;
use serde_json::json;
use std::collections::HashMap;
use std::sync::Arc;
use std::time::{Duration, Instant};
use tiberius::Query;
use uuid::Uuid;

use crate::services::device_log::{log_device_event, AUTOMATION};
use crate::AppState;

/// Chờ ESP32 phản hồi trạng thái bao lâu trước khi gửi lại lệnh.
const RESEND_AFTER: Duration = Duration::from_secs(30);

// ============================================================================
// ĐIỀU KIỆN (IF)
// ============================================================================

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Metric {
    Temperature,
    Humidity,
    Lux,
    Motion,
}

#[derive(Debug, Clone, PartialEq)]
pub enum Condition {
    Sensor {
        metric: Metric,
        operator: &'static str,
        threshold: f64,
    },
    /// Số phút tính từ 0 giờ.
    TimeOfDay(u32),
}

impl Condition {
    /// Giá trị cho các cột condition_type, operator, threshold của dbo.automations.
    pub fn to_columns(&self) -> (&'static str, &'static str, f64) {
        match self {
            Condition::Sensor {
                metric,
                operator,
                threshold,
            } => {
                let name = match metric {
                    Metric::Temperature => "temperature",
                    Metric::Humidity => "humidity",
                    Metric::Lux => "lux",
                    Metric::Motion => "motion",
                };
                (name, operator, *threshold)
            }
            Condition::TimeOfDay(minute) => ("schedule", "==", f64::from(*minute)),
        }
    }
}

/// Tìm giờ dạng "23:00", "6h30", "18h" hoặc "18 giờ". Trả về số phút tính từ 0 giờ.
fn find_time_of_day(lower: &str) -> Result<Option<u32>, String> {
    let chars: Vec<char> = lower.chars().collect();
    let number_at = |start: usize| -> (usize, Option<u32>) {
        let mut end = start;
        while end < chars.len() && chars[end].is_ascii_digit() {
            end += 1;
        }
        let text: String = chars[start..end].iter().collect();
        (end, text.parse().ok())
    };

    let mut i = 0;
    while i < chars.len() {
        if !chars[i].is_ascii_digit() {
            i += 1;
            continue;
        }
        let (end, hour) = number_at(i);
        let mut next = end;
        while next < chars.len() && chars[next] == ' ' {
            next += 1;
        }
        let rest: String = chars[next..].iter().collect();
        let after_sep = if next == end && rest.starts_with(':') {
            Some(next + 1)
        } else if rest.starts_with("giờ") {
            Some(next + 3)
        } else if rest.starts_with('h') && !rest.chars().nth(1).is_some_and(char::is_alphabetic) {
            Some(next + 1)
        } else {
            None
        };
        if let (Some(mut pos), Some(hour)) = (after_sep, hour) {
            while pos < chars.len() && chars[pos] == ' ' {
                pos += 1;
            }
            let minute = number_at(pos).1.unwrap_or(0);
            if hour > 23 || minute > 59 {
                return Err("Giờ không hợp lệ, hãy nhập từ 00:00 đến 23:59".to_string());
            }
            return Ok(Some(hour * 60 + minute));
        }
        i = end;
    }
    Ok(None)
}

fn first_number(text: &str) -> Option<f64> {
    let start = text.find(|c: char| c.is_ascii_digit())?;
    let negative = text[..start].ends_with('-');
    let digits: String = text[start..]
        .chars()
        .take_while(|c| c.is_ascii_digit() || *c == '.' || *c == ',')
        .map(|c| if c == ',' { '.' } else { c })
        .collect();
    let value: f64 = digits.trim_end_matches('.').parse().ok()?;
    Some(if negative { -value } else { value })
}

/// Hiểu câu điều kiện do người dùng nhập, ví dụ "Nhiệt độ > 30" hoặc "Thời gian đạt 23:00".
/// Câu không hiểu được thì báo lỗi, không đoán bừa vì luật sẽ bật/tắt thiết bị thật.
pub fn parse_condition(text: &str) -> Result<Condition, String> {
    let lower = text.trim().to_lowercase();
    let has_compare = lower.contains('<') || lower.contains('>');

    if let Some(minute) = find_time_of_day(&lower)? {
        let about_sensor = ["nhiệt", "ẩm", "ánh sáng", "lux", "chuyển động", "motion"]
            .iter()
            .any(|k| lower.contains(k));
        if has_compare || about_sensor {
            return Err("Mỗi luật chỉ dùng một điều kiện: theo cảm biến hoặc theo giờ".to_string());
        }
        let evening = ["chiều", "tối", "đêm"].iter().any(|k| lower.contains(k));
        if evening && minute < 13 * 60 {
            return Err("Hãy nhập giờ theo dạng 24 giờ, ví dụ 19:00 thay cho 7 giờ tối".to_string());
        }
        return Ok(Condition::TimeOfDay(minute));
    }

    let metric = if lower.contains("ẩm") || lower.contains("hum") {
        Metric::Humidity
    } else if lower.contains("sáng") || lower.contains("lux") || lower.contains("light") {
        Metric::Lux
    } else if lower.contains("động") || lower.contains("motion") || lower.contains("pir") {
        Metric::Motion
    } else if lower.contains("nhiệt") || lower.contains("nóng") || lower.contains("temp") {
        Metric::Temperature
    } else {
        return Err(
            "Không hiểu điều kiện. Ví dụ đúng: \"Nhiệt độ > 30\" hoặc \"Thời gian đạt 23:00\""
                .to_string(),
        );
    };

    let (operator, value_part) = [">=", "<=", "==", ">", "<", "="]
        .iter()
        .find_map(|op| lower.split_once(op).map(|(_, rest)| (*op, rest)))
        .map(|(op, rest)| (if op == "=" { "==" } else { op }, rest))
        .unwrap_or((
            if metric == Metric::Motion { "==" } else { ">" },
            lower.as_str(),
        ));

    let threshold = match first_number(value_part) {
        Some(v) => v,
        None if metric == Metric::Motion => 1.0,
        None => return Err("Điều kiện thiếu ngưỡng, ví dụ \"Nhiệt độ > 30\"".to_string()),
    };

    Ok(Condition::Sensor {
        metric,
        operator,
        threshold,
    })
}

fn compare(value: f64, operator: &str, threshold: f64) -> bool {
    match operator {
        ">" => value > threshold,
        ">=" => value >= threshold,
        "<" => value < threshold,
        "<=" => value <= threshold,
        "==" => (value - threshold).abs() < 0.01,
        _ => false,
    }
}

/// Số liệu trong một gói telemetry. None là gói tin không có chỉ số đó.
#[derive(Debug, Clone, Copy, Default)]
pub struct SensorReading {
    pub temperature: Option<f64>,
    pub humidity: Option<f64>,
    pub lux: Option<f64>,
    pub motion: Option<bool>,
}

impl SensorReading {
    fn get(&self, metric: Metric) -> Option<f64> {
        match metric {
            Metric::Temperature => self.temperature,
            Metric::Humidity => self.humidity,
            Metric::Lux => self.lux,
            Metric::Motion => self.motion.map(|m| if m { 1.0 } else { 0.0 }),
        }
    }
}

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
    condition: Condition,
    want_on: bool,
    device_id: Option<Uuid>,
    action_text: String,
}

#[derive(Debug, Clone)]
pub struct Target {
    pub id: Uuid,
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
                condition: condition_from_row(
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

/// Ưu tiên câu điều kiện vì đó là thứ người dùng nhìn thấy; không hiểu được thì dùng các cột số.
fn condition_from_row(text: &str, kind: &str, operator: &str, threshold: f64) -> Option<Condition> {
    if let Ok(condition) = parse_condition(text) {
        return Some(condition);
    }
    let metric = match kind.trim().to_lowercase().as_str() {
        "temperature" => Metric::Temperature,
        "humidity" => Metric::Humidity,
        "lux" => Metric::Lux,
        "motion" => Metric::Motion,
        _ => return None,
    };
    let operator = [">=", "<=", "==", ">", "<"]
        .into_iter()
        .find(|op| *op == operator.trim())?;
    Some(Condition::Sensor {
        metric,
        operator,
        threshold,
    })
}

async fn load_targets(state: &AppState, owner_id: Uuid) -> Vec<Target> {
    let Ok(mut conn) = state.db_pool.get().await else {
        return Vec::new();
    };
    let mut q = Query::new(
        r#"
        SELECT d.id, d.device_type, d.mqtt_topic, d.is_on,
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

/// Chỉ gửi lệnh tới /control. Trạng thái trong DB và trên giao diện đổi khi ESP32 phản hồi /state.
async fn publish_command(
    state: &AppState,
    name: &str,
    want_on: bool,
    target: &Target,
    reason: &str,
    log: bool,
) {
    let command = if want_on { "ON" } else { "OFF" };
    let topic = format!("{}/control", target.mqtt_topic.trim().trim_end_matches('/'));
    if let Err(e) = state
        .mqtt_client
        .publish(&topic, QoS::AtLeastOnce, false, command.as_bytes())
        .await
    {
        eprintln!("❌ [AUTOMATION] '{}' gửi lệnh lỗi: {}", name, e);
        return;
    }
    println!("⚡ [AUTOMATION] '{}' ({}) -> {} = {}", name, reason, topic, command);
    if log {
        let data = json!({ "action": command, "rule": name, "reason": reason });
        log_device_event(&state.db_pool, target.id, AUTOMATION, data, None).await;
    }
}

/// Trạng thái từng luật cảm biến kèm chủ hộ, giữ trong bộ nhớ.
pub type RulePhases = HashMap<Uuid, (Uuid, Phase)>;

/// Xét các luật cảm biến của những hộ sở hữu chip vừa gửi số liệu.
pub async fn on_telemetry(state: &AppState, owners: &[Uuid], reading: SensorReading) {
    if owners.is_empty() {
        return;
    }
    // Giữ khóa suốt lượt xét để hai gói tin liền nhau không cùng gửi một lệnh
    let mut phases = state.rule_phases.lock().await;
    let rules = load_active_rules(state, Some(owners)).await;
    let mut targets: HashMap<Uuid, Vec<Target>> = HashMap::new();
    let mut seen: RulePhases = HashMap::new();

    for rule in &rules {
        let Condition::Sensor {
            metric,
            operator,
            threshold,
        } = &rule.condition
        else {
            continue;
        };
        let phase = phases.get(&rule.id).map_or(Phase::Armed, |(_, p)| *p);
        let Some(value) = reading.get(*metric) else {
            seen.insert(rule.id, (rule.owner_id, phase));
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
        let (next, decision) = decide(
            phase,
            compare(value, operator, *threshold),
            target.is_on,
            target.is_online,
            rule.want_on,
            Instant::now(),
        );
        seen.insert(rule.id, (rule.owner_id, next));
        if let Decision::Send { first } = decision {
            let reason = format!("{} {} {}", value, operator, threshold);
            send_command(state, rule, target, &reason, first).await;
        }
    }

    // Luật vừa bị tắt hoặc xóa thì quên trạng thái, để khi bật lại sẽ xét từ đầu.
    // Hộ khác không có trong lượt này thì giữ nguyên.
    phases.retain(|_, (owner, _)| !owners.contains(owner));
    phases.extend(seen);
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
        let Condition::TimeOfDay(minute) = rule.condition else {
            continue;
        };
        if !minutes.contains(&minute) {
            continue;
        }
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
        let reason = format!("{:02}:{:02}", minute / 60, minute % 60);
        send_command(state, &rule, target, &reason, true).await;
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn sensor(metric: Metric, operator: &'static str, threshold: f64) -> Condition {
        Condition::Sensor { metric, operator, threshold }
    }

    #[test]
    fn hieu_dieu_kien_cam_bien() {
        let cases = [
            ("Nhiệt độ > 30", sensor(Metric::Temperature, ">", 30.0)),
            ("nhiệt độ >= 30.5°C", sensor(Metric::Temperature, ">=", 30.5)),
            ("Nhiệt độ < -5", sensor(Metric::Temperature, "<", -5.0)),
            ("Độ ẩm <= 40%", sensor(Metric::Humidity, "<=", 40.0)),
            ("Ánh sáng < 300", sensor(Metric::Lux, "<", 300.0)),
            ("Chuyển động == 1", sensor(Metric::Motion, "==", 1.0)),
            ("Có chuyển động", sensor(Metric::Motion, "==", 1.0)),
        ];
        for (text, expected) in cases {
            assert_eq!(parse_condition(text), Ok(expected), "{text}");
        }
    }

    #[test]
    fn hieu_dieu_kien_theo_gio() {
        let cases = [
            ("Thời gian đạt 23:00", 23 * 60),
            ("Thời gian đạt 06:30", 6 * 60 + 30),
            ("Lúc 6h30 sáng", 6 * 60 + 30),
            ("18h", 18 * 60),
            ("19 giờ 15 tối", 19 * 60 + 15),
            ("00:00", 0),
        ];
        for (text, minute) in cases {
            assert_eq!(parse_condition(text), Ok(Condition::TimeOfDay(minute)), "{text}");
        }
    }

    #[test]
    fn tu_choi_dieu_kien_mo_ho() {
        for text in [
            "",
            "Theo thói quen AI",
            "Nhiệt độ cao",
            "Nhiệt độ > 30 lúc 23:00",
            "7 giờ tối",
            "25:00",
            "12:75",
        ] {
            assert!(parse_condition(text).is_err(), "{text}");
        }
    }

    #[test]
    fn luat_theo_gio_khong_bi_so_voi_nhiet_do() {
        // Luật do AI tạo lưu threshold = 1.0, chỉ câu điều kiện mới có giờ
        assert_eq!(
            condition_from_row("Thời gian đạt 23:00", "schedule", "==", 1.0),
            Some(Condition::TimeOfDay(23 * 60))
        );
        assert_eq!(condition_from_row("Theo thói quen AI", "schedule", "==", 1.0), None);
    }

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
    fn thieu_chi_so_thi_khong_doan() {
        let reading = SensorReading { temperature: Some(31.0), ..Default::default() };
        assert_eq!(reading.get(Metric::Temperature), Some(31.0));
        assert_eq!(reading.get(Metric::Lux), None);
    }

    #[test]
    fn chon_dung_thiet_bi() {
        let device = |kind: &str| Target {
            id: Uuid::new_v4(),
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
