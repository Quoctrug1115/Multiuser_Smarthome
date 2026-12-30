//! Xu hướng sức khỏe: so trung bình 7 ngày qua với mức thường ngày của chính người đó
//! (4 tuần trước đó). Không so với người khác, không chẩn đoán và không gây cảnh báo.

use chrono::NaiveDate;
use serde::Serialize;
use std::collections::{BTreeMap, HashMap};

use super::health_rules::Kind;

const RECENT_DAYS: i64 = 7;
/// Khoảng cần tải: tuần này và 4 tuần trước đó.
pub const WINDOW_DAYS: i64 = RECENT_DAYS + 28;
/// Ít ngày đo hơn mức này thì chưa đủ để nói là xu hướng.
const MIN_RECENT_DAYS: usize = 3;
const MIN_USUAL_DAYS: usize = 5;

#[derive(Debug, Clone)]
pub struct Sample {
    pub day: NaiveDate,
    pub value: f64,
    pub value2: Option<f64>,
    /// Nguồn đo. Hai cách đo lệch nhau sẵn nên không được trộn khi so sánh.
    pub source: String,
}

#[derive(Debug, Clone, Copy, PartialEq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Direction {
    Higher,
    Lower,
    Steady,
    /// Chưa đủ ngày đo để so sánh.
    NotEnough,
}

#[derive(Debug, Serialize)]
pub struct Average {
    pub value: f64,
    pub value2: Option<f64>,
    /// Số ngày có đo.
    pub days: usize,
}

#[derive(Debug, Serialize)]
pub struct Trend {
    pub direction: Direction,
    pub recent: Option<Average>,
    pub usual: Option<Average>,
}

/// Lệch ít hơn mức này thì coi như không đổi. Đây là giá trị khởi đầu, cần người có chuyên môn
/// y tế xác nhận. None là chỉ số không xét xu hướng.
fn min_change(kind: Kind) -> Option<f64> {
    match kind {
        Kind::BloodPressure | Kind::HeartRate => Some(5.0),
        Kind::Spo2 => Some(1.5),
        Kind::Temperature => Some(0.3),
        Kind::Weight => Some(1.0),
        Kind::Glucose => Some(0.5),
        // Đổi theo nhiệt độ phòng nhiều hơn theo cơ thể
        Kind::SkinTemperature => None,
    }
}

fn mean(values: &[f64]) -> f64 {
    values.iter().sum::<f64>() / values.len() as f64
}

fn round1(value: f64) -> f64 {
    (value * 10.0).round() / 10.0
}

/// Trung bình từng ngày, để ngày đo nhiều lần không lấn át các ngày khác.
fn daily(samples: &[&Sample], pick: impl Fn(&Sample) -> Option<f64>) -> Vec<f64> {
    let mut days: BTreeMap<NaiveDate, Vec<f64>> = BTreeMap::new();
    for sample in samples {
        if let Some(value) = pick(sample) {
            days.entry(sample.day).or_default().push(value);
        }
    }
    days.values().map(|v| mean(v)).collect()
}

fn compare(recent: &[f64], usual: &[f64], min_change: f64) -> Direction {
    let base = mean(usual);
    let spread = (usual.iter().map(|v| (v - base).powi(2)).sum::<f64>() / usual.len() as f64).sqrt();
    let change = mean(recent) - base;
    // Người có số đo vốn dao động nhiều thì phải lệch nhiều hơn mới đáng nói
    if change.abs() < min_change.max(spread) {
        Direction::Steady
    } else if change > 0.0 {
        Direction::Higher
    } else {
        Direction::Lower
    }
}

fn trend_of(samples: &[&Sample], today: NaiveDate, min_change: f64) -> Trend {
    let age = |s: &Sample| (today - s.day).num_days();
    let recent: Vec<&Sample> =
        samples.iter().copied().filter(|s| (0..RECENT_DAYS).contains(&age(s))).collect();
    let usual: Vec<&Sample> =
        samples.iter().copied().filter(|s| (RECENT_DAYS..WINDOW_DAYS).contains(&age(s))).collect();
    let first = [daily(&recent, |s| Some(s.value)), daily(&usual, |s| Some(s.value))];
    let second = [daily(&recent, |s| s.value2), daily(&usual, |s| s.value2)];
    let average = |i: usize| {
        (!first[i].is_empty()).then(|| Average {
            value: round1(mean(&first[i])),
            value2: (!second[i].is_empty()).then(|| round1(mean(&second[i]))),
            days: first[i].len(),
        })
    };
    let enough = first[0].len() >= MIN_RECENT_DAYS && first[1].len() >= MIN_USUAL_DAYS;
    let direction = if !enough {
        Direction::NotEnough
    } else {
        // Huyết áp: xét số trên trước, số trên không đổi thì xét số dưới
        match compare(&first[0], &first[1], min_change) {
            Direction::Steady if !second[0].is_empty() && !second[1].is_empty() => {
                compare(&second[0], &second[1], min_change)
            }
            other => other,
        }
    };
    Trend { direction, recent: average(0), usual: average(1) }
}

/// None là không có gì để nói về chỉ số này trong 5 tuần qua.
pub fn trend(kind: Kind, samples: &[Sample], today: NaiveDate) -> Option<Trend> {
    let min_change = min_change(kind)?;
    let mut by_source: HashMap<&str, Vec<&Sample>> = HashMap::new();
    for sample in samples {
        by_source.entry(&sample.source).or_default().push(sample);
    }
    // Chọn cách đo có đủ số liệu, rồi tới cách được dùng nhiều nhất
    by_source.into_values().max_by_key(|list| {
        let result = trend_of(list, today, min_change);
        (result.direction != Direction::NotEnough, list.len(), list[0].source.clone())
    })
    .map(|list| trend_of(&list, today, min_change))
}

#[cfg(test)]
mod tests {
    use super::*;
    use chrono::Duration;

    fn today() -> NaiveDate {
        NaiveDate::from_ymd_opt(2026, 12, 30).unwrap()
    }

    fn sample(days_ago: i64, value: f64, value2: Option<f64>, source: &str) -> Sample {
        Sample { day: today() - Duration::days(days_ago), value, value2, source: source.to_string() }
    }

    fn direction(kind: Kind, samples: &[Sample]) -> Option<Direction> {
        trend(kind, samples, today()).map(|t| t.direction)
    }

    /// 6 ngày trong tháng trước ở mức `usual`, 3 ngày trong tuần này ở mức `recent`.
    fn pressure(usual: (f64, f64), recent: (f64, f64)) -> Vec<Sample> {
        let old = (10..16).map(|d| sample(d, usual.0, Some(usual.1), "manual"));
        old.chain((0..3).map(|d| sample(d, recent.0, Some(recent.1), "manual"))).collect()
    }

    #[test]
    fn so_voi_muc_thuong_ngay() {
        let kind = Kind::BloodPressure;
        assert_eq!(direction(kind, &pressure((125.0, 80.0), (134.0, 82.0))), Some(Direction::Higher));
        assert_eq!(direction(kind, &pressure((125.0, 80.0), (118.0, 80.0))), Some(Direction::Lower));
        assert_eq!(direction(kind, &pressure((125.0, 80.0), (128.0, 82.0))), Some(Direction::Steady));
        // Chỉ số dưới tăng cũng phải nói
        assert_eq!(direction(kind, &pressure((125.0, 80.0), (126.0, 88.0))), Some(Direction::Higher));
        let t = trend(kind, &pressure((125.0, 80.0), (134.0, 82.0)), today()).unwrap();
        assert_eq!(t.recent.map(|a| (a.value, a.value2, a.days)), Some((134.0, Some(82.0), 3)));
        assert_eq!(t.usual.map(|a| (a.value, a.value2, a.days)), Some((125.0, Some(80.0), 6)));
    }

    #[test]
    fn it_so_do_thi_khong_ket_luan() {
        let all = pressure((125.0, 80.0), (150.0, 95.0));
        assert_eq!(direction(Kind::BloodPressure, &all[..8]), Some(Direction::NotEnough));
        assert_eq!(direction(Kind::BloodPressure, &all[2..]), Some(Direction::NotEnough));
        // Đo nhiều lần trong một ngày vẫn chỉ là một ngày
        let mut one_day = all[..6].to_vec();
        one_day.extend((0..5).map(|_| sample(0, 150.0, Some(95.0), "manual")));
        assert_eq!(direction(Kind::BloodPressure, &one_day), Some(Direction::NotEnough));
        assert_eq!(direction(Kind::BloodPressure, &[]), None);
        assert_eq!(direction(Kind::SkinTemperature, &[sample(0, 34.0, None, "esp32")]), None);
    }

    #[test]
    fn nguoi_von_dao_dong_nhieu_thi_can_lech_nhieu_hon() {
        let recent = (0..3).map(|d| sample(d, 78.0, None, "manual"));
        let steady = (10..16).map(|d| sample(d, 70.0, None, "manual"));
        let shaky = (10..16).map(|d| sample(d, if d % 2 == 0 { 55.0 } else { 85.0 }, None, "manual"));
        let both = |old: Vec<Sample>| old.into_iter().chain(recent.clone()).collect::<Vec<_>>();
        assert_eq!(direction(Kind::HeartRate, &both(steady.collect())), Some(Direction::Higher));
        assert_eq!(direction(Kind::HeartRate, &both(shaky.collect())), Some(Direction::Steady));
    }

    #[test]
    fn khong_tron_hai_cach_do() {
        // Máy kẹp tay đo 70, cảm biến ESP32 đo 80: đổi cách đo không phải là nhịp tim tăng
        let mut mixed: Vec<Sample> = (10..16).map(|d| sample(d, 70.0, None, "manual")).collect();
        mixed.extend((0..4).map(|d| sample(d, 80.0, None, "esp32")));
        assert_eq!(direction(Kind::HeartRate, &mixed), Some(Direction::NotEnough));
    }
}
