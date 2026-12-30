//! Loại chỉ số, giới hạn nhập và ngưỡng nhắc nhở.
//!
//! Ngưỡng chỉ để nhắc người dùng chú ý, không phải chẩn đoán, và sửa được cho từng người.
//! Huyết áp đo ở nhà: 135/85 (International Society of Hypertension) và 180/120 (mức cần xử trí ngay).
//! Các ngưỡng còn lại là giá trị khởi đầu, cần bác sĩ xác nhận cho từng người.

use chrono::{Datelike, NaiveDate};
use serde::{Deserialize, Serialize};

#[derive(Debug, Clone, Copy, PartialEq, Eq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum Kind {
    BloodPressure,
    HeartRate,
    Spo2,
    Temperature,
    Weight,
    Glucose,
    /// Đo bằng cảm biến hồng ngoại, thấp hơn thân nhiệt nên không dùng chung ngưỡng.
    SkinTemperature,
}

impl Kind {
    pub const ALL: [Kind; 7] = [
        Kind::BloodPressure,
        Kind::HeartRate,
        Kind::Spo2,
        Kind::Temperature,
        Kind::Weight,
        Kind::Glucose,
        Kind::SkinTemperature,
    ];

    pub fn key(self) -> &'static str {
        match self {
            Kind::BloodPressure => "blood_pressure",
            Kind::HeartRate => "heart_rate",
            Kind::Spo2 => "spo2",
            Kind::Temperature => "temperature",
            Kind::Weight => "weight",
            Kind::Glucose => "glucose",
            Kind::SkinTemperature => "skin_temperature",
        }
    }

    pub fn from_key(key: &str) -> Option<Kind> {
        Kind::ALL.into_iter().find(|k| k.key() == key)
    }

    fn label(self) -> &'static str {
        match self {
            Kind::BloodPressure => "Huyết áp",
            Kind::HeartRate => "Nhịp tim",
            Kind::Spo2 => "SpO2",
            Kind::Temperature => "Nhiệt độ cơ thể",
            Kind::Weight => "Cân nặng",
            Kind::Glucose => "Đường huyết",
            Kind::SkinTemperature => "Nhiệt độ da",
        }
    }

    fn unit(self) -> &'static str {
        match self {
            Kind::BloodPressure => " mmHg",
            Kind::HeartRate => " nhịp/phút",
            Kind::Spo2 => "%",
            Kind::Temperature | Kind::SkinTemperature => "°C",
            Kind::Weight => " kg",
            Kind::Glucose => " mmol/L",
        }
    }

    /// Khoảng số có thể xảy ra ở người. Ngoài khoảng này gần như chắc chắn là gõ nhầm.
    fn range(self) -> (f64, f64) {
        match self {
            Kind::BloodPressure => (50.0, 260.0),
            Kind::HeartRate => (25.0, 250.0),
            Kind::Spo2 => (50.0, 100.0),
            Kind::Temperature => (30.0, 43.0),
            Kind::Weight => (1.0, 300.0),
            Kind::Glucose => (1.0, 35.0),
            Kind::SkinTemperature => (20.0, 43.0),
        }
    }
}

const DIASTOLIC_RANGE: (f64, f64) = (30.0, 160.0);

pub fn validate_reading(kind: Kind, value: f64, value2: Option<f64>) -> Result<(), String> {
    let (min, max) = kind.range();
    // Viết theo dạng "nằm trong khoảng" để NaN cũng bị từ chối
    if !(min..=max).contains(&value) {
        return Err(format!(
            "{} phải từ {} đến {}{}. Hãy kiểm tra lại số vừa nhập.",
            kind.label(),
            min,
            max,
            kind.unit()
        ));
    }
    match (kind, value2) {
        (Kind::BloodPressure, None) => {
            Err("Huyết áp cần đủ hai số, ví dụ 120 và 80".to_string())
        }
        (Kind::BloodPressure, Some(low)) => {
            let (min, max) = DIASTOLIC_RANGE;
            if !(min..=max).contains(&low) {
                return Err(format!("Số dưới của huyết áp phải từ {} đến {} mmHg", min, max));
            }
            if low >= value {
                return Err("Số trên của huyết áp phải lớn hơn số dưới".to_string());
            }
            Ok(())
        }
        (_, Some(_)) => Err(format!("{} chỉ có một số", kind.label())),
        (_, None) => Ok(()),
    }
}

/// Dưới `*_low` hoặc từ `*_high` trở lên là vượt ngưỡng. `*_high2` là số dưới của huyết áp.
#[derive(Debug, Clone, Copy, Default, PartialEq, Serialize, Deserialize)]
#[serde(default)]
pub struct Limits {
    pub urgent_low: Option<f64>,
    pub notice_low: Option<f64>,
    pub notice_high: Option<f64>,
    pub urgent_high: Option<f64>,
    pub notice_high2: Option<f64>,
    pub urgent_high2: Option<f64>,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize)]
#[serde(rename_all = "snake_case")]
pub enum Level {
    Normal,
    Notice,
    Urgent,
}

impl Level {
    pub fn key(self) -> &'static str {
        match self {
            Level::Normal => "normal",
            Level::Notice => "notice",
            Level::Urgent => "urgent",
        }
    }
}

impl Limits {
    /// Ngưỡng khởi đầu cho người từ 18 tuổi. Trẻ em, cân nặng, đường huyết và nhiệt độ da không có sẵn
    /// vì khác nhau quá nhiều giữa từng người.
    pub fn default_for(kind: Kind, age: i32) -> Option<Limits> {
        if age < 18 {
            return None;
        }
        let none = Limits::default();
        match kind {
            Kind::BloodPressure => Some(Limits {
                notice_high: Some(135.0),
                urgent_high: Some(180.0),
                notice_high2: Some(85.0),
                urgent_high2: Some(120.0),
                ..none
            }),
            Kind::Spo2 => Some(Limits {
                notice_low: Some(95.0),
                urgent_low: Some(92.0),
                ..none
            }),
            Kind::HeartRate => Some(Limits {
                urgent_low: Some(40.0),
                notice_low: Some(50.0),
                notice_high: Some(101.0),
                urgent_high: Some(131.0),
                ..none
            }),
            Kind::Temperature => Some(Limits {
                notice_high: Some(37.8),
                urgent_high: Some(39.0),
                ..none
            }),
            Kind::Weight | Kind::Glucose | Kind::SkinTemperature => None,
        }
    }

    pub fn is_empty(&self) -> bool {
        *self == Limits::default()
    }

    pub fn validate(&self, kind: Kind) -> Result<(), String> {
        let (min, max) = kind.range();
        for v in [self.urgent_low, self.notice_low, self.notice_high, self.urgent_high] {
            if v.is_some_and(|v| !(min..=max).contains(&v)) {
                return Err(format!("Ngưỡng {} phải từ {} đến {}", kind.label(), min, max));
            }
        }
        for v in [self.notice_high2, self.urgent_high2] {
            let (min, max) = DIASTOLIC_RANGE;
            if v.is_some_and(|v| kind != Kind::BloodPressure || !(min..=max).contains(&v)) {
                return Err(format!("Ngưỡng số dưới của huyết áp phải từ {} đến {}", min, max));
            }
        }
        // Từ thấp đến cao: khẩn thấp <= nhắc thấp < nhắc cao <= khẩn cao
        let ordered = |a: Option<f64>, b: Option<f64>| !matches!((a, b), (Some(a), Some(b)) if a > b);
        let apart = |a: Option<f64>, b: Option<f64>| !matches!((a, b), (Some(a), Some(b)) if a >= b);
        let low = self.notice_low.or(self.urgent_low);
        let high = self.notice_high.or(self.urgent_high);
        if ordered(self.urgent_low, self.notice_low)
            && ordered(self.notice_high, self.urgent_high)
            && ordered(self.notice_high2, self.urgent_high2)
            && apart(low, high)
        {
            Ok(())
        } else {
            Err(format!(
                "Ngưỡng {} chưa hợp lý: mức khẩn phải xa bình thường hơn mức nhắc nhở",
                kind.label()
            ))
        }
    }

    pub fn level(&self, value: f64, value2: Option<f64>) -> Level {
        let below = |limit: Option<f64>| limit.is_some_and(|l| value < l);
        let above = |limit: Option<f64>| limit.is_some_and(|l| value >= l);
        let above2 = |limit: Option<f64>| matches!((value2, limit), (Some(v), Some(l)) if v >= l);
        if below(self.urgent_low) || above(self.urgent_high) || above2(self.urgent_high2) {
            Level::Urgent
        } else if below(self.notice_low) || above(self.notice_high) || above2(self.notice_high2) {
            Level::Notice
        } else {
            Level::Normal
        }
    }
}

pub fn format_reading(kind: Kind, value: f64, value2: Option<f64>) -> String {
    let number = match value2 {
        Some(low) => format!("{}/{}", value, low),
        None => value.to_string().replace('.', ","),
    };
    format!("{} {}{}", kind.label(), number, kind.unit())
}

pub fn alert_message(kind: Kind, value: f64, value2: Option<f64>, level: Level) -> String {
    let reading = format_reading(kind, value, value2);
    match level {
        Level::Urgent => format!(
            "{reading}, vượt mức khẩn đã đặt. Hãy đo lại sau vài phút và liên hệ bác sĩ. \
             Nếu đau ngực, khó thở, yếu liệt hoặc nói khó, gọi 115 ngay."
        ),
        _ => format!("{reading}, ngoài khoảng đã đặt. Nên nghỉ ngơi rồi đo lại."),
    }
}

pub fn age_on(birth: NaiveDate, today: NaiveDate) -> i32 {
    let had_birthday = (today.month(), today.day()) >= (birth.month(), birth.day());
    today.year() - birth.year() - i32::from(!had_birthday)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn level(kind: Kind, value: f64, value2: Option<f64>) -> Level {
        Limits::default_for(kind, 40).unwrap().level(value, value2)
    }

    #[test]
    fn huyet_ap_xet_ca_hai_so() {
        let bp = |hi, lo| level(Kind::BloodPressure, hi, Some(lo));
        assert_eq!(bp(134.0, 84.0), Level::Normal);
        assert_eq!(bp(135.0, 80.0), Level::Notice);
        assert_eq!(bp(120.0, 85.0), Level::Notice);
        assert_eq!(bp(180.0, 90.0), Level::Urgent);
        assert_eq!(bp(150.0, 120.0), Level::Urgent);
    }

    #[test]
    fn nguong_thap_va_cao() {
        assert_eq!(level(Kind::Spo2, 95.0, None), Level::Normal);
        assert_eq!(level(Kind::Spo2, 94.0, None), Level::Notice);
        assert_eq!(level(Kind::Spo2, 91.0, None), Level::Urgent);
        assert_eq!(level(Kind::HeartRate, 100.0, None), Level::Normal);
        assert_eq!(level(Kind::HeartRate, 101.0, None), Level::Notice);
        assert_eq!(level(Kind::HeartRate, 39.0, None), Level::Urgent);
        assert_eq!(level(Kind::Temperature, 39.0, None), Level::Urgent);
    }

    #[test]
    fn tre_em_khong_dung_nguong_nguoi_lon() {
        for kind in Kind::ALL {
            assert!(Limits::default_for(kind, 17).is_none());
        }
        assert!(Limits::default_for(Kind::Glucose, 40).is_none());
    }

    #[test]
    fn chan_so_go_nham() {
        assert!(validate_reading(Kind::Temperature, 375.0, None).is_err());
        assert!(validate_reading(Kind::HeartRate, f64::NAN, None).is_err());
        assert!(validate_reading(Kind::BloodPressure, 80.0, Some(120.0)).is_err());
        assert!(validate_reading(Kind::BloodPressure, 120.0, None).is_err());
        assert!(validate_reading(Kind::HeartRate, 70.0, Some(1.0)).is_err());
        assert!(validate_reading(Kind::BloodPressure, 120.0, Some(80.0)).is_ok());
    }

    #[test]
    fn nguong_tu_dat_phai_hop_ly() {
        let limits = |low, high, urgent| Limits {
            notice_low: low,
            notice_high: high,
            urgent_high: urgent,
            ..Limits::default()
        };
        assert!(limits(Some(4.0), Some(7.0), Some(15.0)).validate(Kind::Glucose).is_ok());
        assert!(limits(None, Some(15.0), Some(7.0)).validate(Kind::Glucose).is_err());
        assert!(limits(Some(8.0), Some(7.0), None).validate(Kind::Glucose).is_err());
        assert!(limits(None, Some(500.0), None).validate(Kind::Glucose).is_err());
    }

    #[test]
    fn tinh_tuoi_theo_ngay_sinh() {
        let day = |y, m, d| NaiveDate::from_ymd_opt(y, m, d).unwrap();
        assert_eq!(age_on(day(2008, 12, 30), day(2026, 12, 29)), 17);
        assert_eq!(age_on(day(2008, 12, 30), day(2026, 12, 30)), 18);
    }
}
