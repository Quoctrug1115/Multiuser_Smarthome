//! Phần IF của luật: hiểu câu điều kiện do người dùng nhập và xét với số liệu cảm biến.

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
    /// Đúng vào phút này trong ngày, tính từ 0 giờ. Đây là lúc luật chạy.
    TimeOfDay(u32),
    /// Từ phút `from` đến trước phút `to`; qua nửa đêm thì `from` lớn hơn `to`.
    TimeRange { from: u32, to: u32 },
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
            Condition::TimeRange { from, .. } => ("time_range", ">=", f64::from(*from)),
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

fn check_24_hours(lower: &str, minute: u32) -> Result<(), String> {
    let evening = ["chiều", "tối", "đêm"].iter().any(|k| lower.contains(k));
    if evening && minute < 13 * 60 {
        return Err("Hãy nhập giờ theo dạng 24 giờ, ví dụ 19:00 thay cho 7 giờ tối".to_string());
    }
    Ok(())
}

/// "từ 18:00 đến 23:00", "sau 18:00" hoặc "trước 6:00". None là không nói về khoảng giờ.
fn parse_range(lower: &str) -> Result<Option<Condition>, String> {
    let time = |text: &str| -> Result<u32, String> {
        let minute = find_time_of_day(text)?
            .ok_or("Khoảng giờ cần đủ hai mốc, ví dụ \"từ 18:00 đến 23:00\"")?;
        check_24_hours(text, minute)?;
        Ok(minute)
    };
    let (from, to) = if let Some((_, rest)) = lower.split_once("từ ") {
        let (start, end) = rest.split_once("đến").unwrap_or((rest, ""));
        (time(start)?, time(end)?)
    } else if let Some((_, rest)) = lower.split_once("sau ") {
        (time(rest)?, 24 * 60)
    } else if let Some((_, rest)) = lower.split_once("trước ") {
        (0, time(rest)?)
    } else {
        return Ok(None);
    };
    if from == to {
        return Err("Khoảng giờ phải có giờ bắt đầu khác giờ kết thúc".to_string());
    }
    Ok(Some(Condition::TimeRange { from, to }))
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
            return Err("Hãy nối các điều kiện bằng chữ \"và\", ví dụ \"Nhiệt độ > 30 và từ 18:00 đến 23:00\"".to_string());
        }
        check_24_hours(&lower, minute)?;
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

const MAX_CONDITIONS: usize = 4;

/// Hiểu cả câu IF. Nhiều điều kiện nối bằng chữ "và" thì phải đúng cùng lúc.
pub fn parse_conditions(text: &str) -> Result<Vec<Condition>, String> {
    let lower = text.trim().to_lowercase();
    let words: Vec<&str> = lower.split_whitespace().collect();
    let parts: Vec<String> = words.split(|w| *w == "và").map(|p| p.join(" ")).collect();
    if let [only] = &parts[..] {
        if only.contains("từ ") && matches!(parse_range(only), Ok(Some(_))) {
            return Err("Khung giờ cần đi kèm một điều kiện cảm biến".to_string());
        }
        // Câu một điều kiện giữ nguyên cách hiểu cũ, để luật đã lưu không đổi nghĩa
        return Ok(vec![parse_condition(only)?]);
    }
    if parts.len() > MAX_CONDITIONS {
        return Err(format!("Mỗi luật tối đa {MAX_CONDITIONS} điều kiện"));
    }
    let conditions = parts
        .iter()
        .map(|part| match parse_range(part)? {
            Some(range) => Ok(range),
            None => parse_condition(part),
        })
        .collect::<Result<Vec<_>, String>>()?;
    let count = |wanted: fn(&Condition) -> bool| conditions.iter().filter(|c| wanted(c)).count();
    let moments = count(|c| matches!(c, Condition::TimeOfDay(_)));
    let ranges = count(|c| matches!(c, Condition::TimeRange { .. }));
    let sensors = count(|c| matches!(c, Condition::Sensor { .. }));
    if moments + ranges > 1 {
        return Err("Mỗi luật chỉ dùng một điều kiện về giờ".to_string());
    }
    if sensors == 0 {
        return Err("Hãy thêm một điều kiện cảm biến".to_string());
    }
    Ok(conditions)
}

/// Giờ mà luật chạy; None là luật chạy theo số liệu cảm biến.
pub fn start_minute(conditions: &[Condition]) -> Option<u32> {
    conditions.iter().find_map(|c| match c {
        Condition::TimeOfDay(minute) => Some(*minute),
        _ => None,
    })
}

/// Tất cả điều kiện có đúng không. None là thiếu số liệu nên chưa biết.
/// Đã có một điều kiện sai thì chắc chắn là sai, dù điều kiện khác thiếu số liệu.
pub fn matches(conditions: &[Condition], reading: &SensorReading, minute: u32) -> Option<bool> {
    let mut unknown = false;
    for condition in conditions {
        let ok = match condition {
            Condition::Sensor { metric, operator, threshold } => {
                reading.get(*metric).map(|v| compare(v, operator, *threshold))
            }
            // Bộ hẹn giờ đã chọn đúng phút
            Condition::TimeOfDay(_) => Some(true),
            Condition::TimeRange { from, to } if from < to => Some((*from..*to).contains(&minute)),
            Condition::TimeRange { from, to } => Some(minute >= *from || minute < *to),
        };
        match ok {
            Some(false) => return Some(false),
            Some(true) => {}
            None => unknown = true,
        }
    }
    (!unknown).then_some(true)
}

/// Lý do ghi vào lịch sử, ví dụ "33.5 > 30" hoặc "nhiệt độ 33.5 > 30, có chuyển động, lúc 19:05".
pub fn reason(conditions: &[Condition], reading: &SensorReading, minute: u32) -> String {
    let clock = format!("{:02}:{:02}", minute / 60, minute % 60);
    let is_single = conditions.len() == 1;
    let parts: Vec<String> = conditions
        .iter()
        .map(|condition| match condition {
            Condition::Sensor { metric, operator, threshold } => {
                let value = reading.get(*metric).unwrap_or_default();
                let label = match metric {
                    _ if is_single => "",
                    Metric::Temperature => "nhiệt độ ",
                    Metric::Humidity => "độ ẩm ",
                    Metric::Lux => "ánh sáng ",
                    Metric::Motion if value > 0.5 => return "có chuyển động".to_string(),
                    Metric::Motion => return "không có chuyển động".to_string(),
                };
                format!("{label}{value} {operator} {threshold}")
            }
            Condition::TimeOfDay(_) if is_single => clock.clone(),
            _ => format!("lúc {clock}"),
        })
        .collect();
    parts.join(", ")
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

/// Ưu tiên câu điều kiện vì đó là thứ người dùng nhìn thấy; không hiểu được thì dùng các cột số.
pub fn conditions_from_row(
    text: &str,
    kind: &str,
    operator: &str,
    threshold: f64,
) -> Option<Vec<Condition>> {
    // Câu lưu từ trước mà cách đọc mới không nhận thì vẫn hiểu như cũ
    if let Ok(conditions) =
        parse_conditions(text).or_else(|_| parse_condition(text).map(|c| vec![c]))
    {
        return Some(conditions);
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
    Some(vec![Condition::Sensor { metric, operator, threshold }])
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
            conditions_from_row("Thời gian đạt 23:00", "schedule", "==", 1.0),
            Some(vec![Condition::TimeOfDay(23 * 60)])
        );
        assert_eq!(conditions_from_row("Theo thói quen AI", "schedule", "==", 1.0), None);
    }

    #[test]
    fn thieu_chi_so_thi_khong_doan() {
        let reading = SensorReading { temperature: Some(31.0), ..Default::default() };
        assert_eq!(reading.get(Metric::Temperature), Some(31.0));
        assert_eq!(reading.get(Metric::Lux), None);
    }

    #[test]
    fn nhieu_dieu_kien_noi_bang_chu_va() {
        assert_eq!(
            parse_conditions("Có chuyển động và Ánh sáng < 100 VÀ từ 18:00 đến 23:30"),
            Ok(vec![
                sensor(Metric::Motion, "==", 1.0),
                sensor(Metric::Lux, "<", 100.0),
                Condition::TimeRange { from: 18 * 60, to: 23 * 60 + 30 },
            ])
        );
        let range = |text: &str| parse_conditions(&format!("Nhiệt độ > 30 và {text}")).map(|c| c[1].clone());
        assert_eq!(range("sau 18:00"), Ok(Condition::TimeRange { from: 18 * 60, to: 24 * 60 }));
        assert_eq!(range("trước 6h"), Ok(Condition::TimeRange { from: 0, to: 6 * 60 }));
        assert_eq!(range("Thời gian đạt 22:00"), Ok(Condition::TimeOfDay(22 * 60)));
        // Luật cũ một điều kiện vẫn hiểu như trước
        assert_eq!(parse_conditions("Sau 18:00"), Ok(vec![Condition::TimeOfDay(18 * 60)]));
        for text in [
            "Nhiệt độ > 30 và",
            "Nhiệt độ > 30 và trời đẹp",
            "Nhiệt độ > 30 và từ 18:00",
            "Nhiệt độ > 30 và từ 18:00 đến 18:00",
            "Nhiệt độ > 30 và từ 7 giờ tối đến 23:00",
            "sau 18:00 và trước 23:00",
            "từ 18:00 đến 23:00",
            "Có chuyển động và lúc 18:00 và lúc 19:00",
            "Nhiệt độ > 1 và Nhiệt độ > 2 và Nhiệt độ > 3 và Nhiệt độ > 4 và Nhiệt độ > 5",
        ] {
            assert!(parse_conditions(text).is_err(), "{text}");
        }
    }

    #[test]
    fn moi_dieu_kien_phai_dung_cung_luc() {
        let c = parse_conditions("Có chuyển động và Nhiệt độ > 30 và từ 22:00 đến 6:00").unwrap();
        let reading = SensorReading { temperature: Some(33.5), motion: Some(true), ..Default::default() };
        let at = |hour: u32| matches(&c, &reading, hour * 60);
        assert_eq!((at(23), at(3), at(6), at(12)), (Some(true), Some(true), Some(false), Some(false)));
        let still = SensorReading { motion: Some(false), ..reading };
        assert_eq!(matches(&c, &still, 23 * 60), Some(false));
        // Thiếu nhiệt độ: chưa biết, trừ khi điều kiện khác đã sai
        let no_heat = SensorReading { temperature: None, ..reading };
        assert_eq!(matches(&c, &no_heat, 23 * 60), None);
        assert_eq!(matches(&c, &no_heat, 12 * 60), Some(false));
        assert_eq!(reason(&c, &reading, 23 * 60 + 5), "có chuyển động, nhiệt độ 33.5 > 30, lúc 23:05");
        assert_eq!(reason(&c[1..2], &reading, 0), "33.5 > 30");
        // Luật lưu từ trước không đổi nghĩa
        assert_eq!(conditions_from_row("Nhiệt độ > 30 và trời đẹp", "temperature", ">", 30.0), Some(vec![sensor(Metric::Temperature, ">", 30.0)]));
        assert_eq!(conditions_from_row("Từ 18:00 đến 23:00", "schedule", "==", 1080.0), Some(vec![Condition::TimeOfDay(1080)]));
    }
}
