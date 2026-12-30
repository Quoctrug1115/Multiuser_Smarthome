//! Chăm sóc bằng cảm biến trong nhà: lâu không thấy chuyển động, phòng quá nóng hoặc quá ẩm.
//!
//! Cảm biến chỉ biết có người, không biết là ai. Mỗi sự việc chỉ báo một lần, và báo lại khi
//! đã trở về bình thường rồi tái diễn.

use chrono::{DateTime, Duration, NaiveTime, Timelike, Utc};
use std::collections::HashMap;
use std::sync::Arc;
use tiberius::{Query, Row};
use uuid::Uuid;

use crate::automation::{vietnam_offset, SensorReading};
use crate::services::health_alerts::{raise_alert, NewAlert};
use crate::{AppState, SqlPool};

/// Im lặng quá lâu thì báo mất kết nối, và không suy đoán gì về người trong phòng nữa.
const OFFLINE_AFTER_MINUTES: i64 = 10;
/// Số liệu cũ hơn mức này thì chưa kết luận gì, chờ chip gửi tiếp.
const FRESH_MINUTES: i64 = 2;
const CLIMATE_MINUTES: i64 = 10;
/// Phải xuống dưới ngưỡng chừng này mới coi là đã hết, để không báo đi báo lại quanh ngưỡng.
const TEMPERATURE_MARGIN: f64 = 1.0;
const HUMIDITY_MARGIN: f64 = 3.0;

/// Số liệu gần nhất của một chip. Chỉ giữ trong bộ nhớ: khởi động lại máy chủ thì đếm lại từ đầu.
#[derive(Debug, Clone)]
pub struct Chip {
    pub last_seen: DateTime<Utc>,
    /// Lúc bắt đầu nhận số liệu liên tục.
    pub online_since: DateTime<Utc>,
    pub last_motion: Option<DateTime<Utc>>,
    /// None là chip không có hoặc hỏng cảm biến đó.
    pub motion: Option<bool>,
    pub temperature: Option<f64>,
    pub humidity: Option<f64>,
}

#[derive(Default)]
pub struct CareWatch {
    /// Theo mã chip viết thường.
    chips: HashMap<String, Chip>,
    climate: HashMap<Uuid, ClimateSince>,
}

/// Lúc nhiệt độ, độ ẩm bắt đầu vượt ngưỡng của một hồ sơ.
#[derive(Debug, Default, Clone, Copy)]
struct ClimateSince {
    hot: Option<DateTime<Utc>>,
    humid: Option<DateTime<Utc>>,
}

impl CareWatch {
    pub fn observe(&mut self, chip_id: &str, reading: &SensorReading, now: DateTime<Utc>) {
        let chip = self.chips.entry(chip_id.to_lowercase()).or_insert(Chip {
            last_seen: now,
            online_since: now,
            last_motion: None,
            motion: None,
            temperature: None,
            humidity: None,
        });
        if now - chip.last_seen >= Duration::minutes(OFFLINE_AFTER_MINUTES) {
            chip.online_since = now;
        }
        chip.last_seen = now;
        chip.motion = reading.motion;
        chip.temperature = reading.temperature;
        chip.humidity = reading.humidity;
        if reading.motion == Some(true) {
            chip.last_motion = Some(now);
        }
    }

    pub fn chip(&self, chip_id: &str) -> Option<&Chip> {
        self.chips.get(&chip_id.to_lowercase())
    }
}

#[derive(Debug, Clone, PartialEq)]
pub struct CareSettings {
    pub chip_id: String,
    pub motion_enabled: bool,
    pub motion_hours: f64,
    /// Khung giờ theo dõi chuyển động, phút tính từ 0 giờ Việt Nam.
    pub active_from: i32,
    pub active_to: i32,
    pub climate_enabled: bool,
    pub max_temperature: f64,
    pub max_humidity: f64,
}

/// Những việc đã báo và chưa trở lại bình thường. Lưu trong SQL để khởi động lại không báo trùng.
#[derive(Debug, Default, Clone, Copy, PartialEq)]
struct Reported {
    still: bool,
    offline: bool,
    hot: bool,
    humid: bool,
}

#[derive(Debug, PartialEq)]
enum Event {
    /// Kèm lần cuối thấy chuyển động, nếu biết.
    Still(Option<DateTime<Utc>>),
    Offline,
    Hot(f64),
    Humid(f64),
}

/// Bắt đầu tính từ `since` khi vượt ngưỡng; đủ lâu thì trả về true đúng một lần.
fn climate_exceeded(
    value: Option<f64>,
    max: f64,
    margin: f64,
    since: &mut Option<DateTime<Utc>>,
    reported: &mut bool,
    now: DateTime<Utc>,
) -> bool {
    let Some(value) = value else {
        *since = None;
        return false;
    };
    if value < max {
        *since = None;
        *reported &= value > max - margin;
        return false;
    }
    let started = *since.get_or_insert(now);
    if *reported || now - started < Duration::minutes(CLIMATE_MINUTES) {
        return false;
    }
    *reported = true;
    true
}

/// `counting_from`: lúc lưu cài đặt hoặc máy chủ khởi động, lấy cái muộn hơn.
fn evaluate(
    settings: &CareSettings,
    chip: Option<&Chip>,
    climate: &mut ClimateSince,
    reported: &mut Reported,
    counting_from: DateTime<Utc>,
    now: DateTime<Utc>,
) -> Vec<Event> {
    let last_seen = chip.map_or(counting_from, |c| c.last_seen.max(counting_from));
    let silent = now - last_seen;
    if silent >= Duration::minutes(OFFLINE_AFTER_MINUTES) {
        *climate = ClimateSince::default();
        if reported.offline {
            return Vec::new();
        }
        reported.offline = true;
        return vec![Event::Offline];
    }
    let Some(chip) = chip.filter(|c| now - c.last_seen < Duration::minutes(FRESH_MINUTES)) else {
        return Vec::new();
    };
    reported.offline = false;

    let mut events = Vec::new();
    if settings.climate_enabled {
        let (t, h) = (chip.temperature, chip.humidity);
        let max = settings.max_temperature;
        if climate_exceeded(t, max, TEMPERATURE_MARGIN, &mut climate.hot, &mut reported.hot, now) {
            events.extend(t.map(Event::Hot));
        }
        let max = settings.max_humidity;
        if climate_exceeded(h, max, HUMIDITY_MARGIN, &mut climate.humid, &mut reported.humid, now) {
            events.extend(h.map(Event::Humid));
        }
    }

    let local = now.with_timezone(&vietnam_offset());
    let minute = (local.num_seconds_from_midnight() / 60) as i32;
    let watching = settings.motion_enabled
        && chip.motion.is_some()
        && (settings.active_from..settings.active_to).contains(&minute);
    if !watching {
        // Sang khung giờ sau mà vẫn không có ai thì báo lại
        reported.still = false;
        return events;
    }
    let window_start = local
        .date_naive()
        .and_time(NaiveTime::MIN)
        .and_local_timezone(vietnam_offset())
        .single()
        .map_or(now, |d| d.with_timezone(&Utc) + Duration::minutes(settings.active_from as i64));
    let quiet_since = [Some(window_start), Some(chip.online_since), Some(counting_from), chip.last_motion]
        .into_iter()
        .flatten()
        .max()
        .unwrap_or(now);
    let limit = Duration::seconds((settings.motion_hours * 3600.0) as i64);
    if now - quiet_since >= limit {
        if !reported.still {
            reported.still = true;
            events.push(Event::Still(chip.last_motion));
        }
    } else if chip.last_motion == Some(quiet_since) {
        reported.still = false;
    }
    events
}

fn number(value: f64) -> String {
    format!("{value:.1}").trim_end_matches(".0").replace('.', ",")
}

/// (loại, mức, lời báo). Không kết luận thay người nhà, chỉ nói cảm biến thấy gì.
fn describe(event: &Event, settings: &CareSettings) -> (&'static str, &'static str, String) {
    match event {
        Event::Still(last) => {
            let seen = last.map_or(String::new(), |t| {
                let t = t.with_timezone(&vietnam_offset());
                format!(" Lần cuối thấy lúc {} ngày {}.", t.format("%H:%M"), t.format("%d/%m"))
            });
            let hours = number(settings.motion_hours);
            let text = format!(
                "Cảm biến không thấy chuyển động trong {hours} giờ.{seen} Hãy gọi điện hỏi thăm."
            );
            ("inactivity", "urgent", text)
        }
        Event::Offline => (
            "sensor_offline",
            "notice",
            format!(
                "Cảm biến mất kết nối hơn {OFFLINE_AFTER_MINUTES} phút, nên đang không theo dõi được. \
                 Hãy kiểm tra nguồn điện và Wi-Fi của cảm biến."
            ),
        ),
        Event::Hot(t) => (
            "room_hot",
            "notice",
            format!("Phòng đang {}°C, nóng quá mức đã hơn {CLIMATE_MINUTES} phút.", number(*t)),
        ),
        Event::Humid(h) => (
            "room_humid",
            "notice",
            format!("Độ ẩm phòng đang {}%, cao quá mức đã hơn {CLIMATE_MINUTES} phút.", number(*h)),
        ),
    }
}

pub const CARE_COLUMNS: &str = "c.profile_id, c.chip_id, c.motion_enabled, c.motion_hours, c.active_from, \
     c.active_to, c.climate_enabled, c.max_temperature, c.max_humidity";

impl CareSettings {
    pub fn from_row(row: &Row) -> Option<CareSettings> {
        Some(CareSettings {
            chip_id: row.get::<&str, _>("chip_id")?.to_string(),
            motion_enabled: row.get("motion_enabled")?,
            motion_hours: row.get("motion_hours")?,
            active_from: row.get("active_from")?,
            active_to: row.get("active_to")?,
            climate_enabled: row.get("climate_enabled")?,
            max_temperature: row.get("max_temperature")?,
            max_humidity: row.get("max_humidity")?,
        })
    }
}

pub fn start(state: Arc<AppState>) {
    let started_at = Utc::now();
    tokio::spawn(async move {
        loop {
            tokio::time::sleep(std::time::Duration::from_secs(15)).await;
            if let Err(e) = run(&state, started_at).await {
                eprintln!("❌ [CARE] {}", e);
            }
        }
    });
}

async fn run(state: &AppState, started_at: DateTime<Utc>) -> Result<(), String> {
    let rows = {
        let mut conn = state.db_pool.get().await.map_err(|e| e.to_string())?;
        // still_ours: chip đã chuyển sang nhà khác thì không được đọc số liệu của nhà đó
        let stream = Query::new(format!(
            r#"
            SELECT {CARE_COLUMNS}, c.updated_at, c.still_reported, c.offline_reported,
                   c.hot_reported, c.humid_reported,
                   CAST(CASE WHEN EXISTS (
                       SELECT 1 FROM dbo.devices d
                       LEFT JOIN dbo.rooms r ON d.room_id = r.id
                       LEFT JOIN dbo.houses h ON r.house_id = h.id
                       WHERE COALESCE(d.owner_id, h.owner_id) = p.owner_id
                         AND LOWER(LTRIM(d.mqtt_topic)) LIKE N'smarthome/' + LOWER(c.chip_id) + N'/%'
                   ) THEN 1 ELSE 0 END AS BIT) AS still_ours
            FROM dbo.health_care c
            INNER JOIN dbo.health_profiles p ON p.id = c.profile_id
            WHERE c.motion_enabled = 1 OR c.climate_enabled = 1
            "#
        ))
        .query(&mut conn)
        .await
        .map_err(|e| e.to_string())?;
        let rows = stream.into_first_result().await;
        rows.map_err(|e| e.to_string())?
    };
    for row in &rows {
        let (Some(profile_id), Some(settings), Some(updated_at)) = (
            row.get::<Uuid, _>("profile_id"),
            CareSettings::from_row(row),
            row.get::<DateTime<Utc>, _>("updated_at"),
        ) else {
            continue;
        };
        let flag = |col: &str| row.get::<bool, _>(col).unwrap_or(false);
        let before = Reported {
            still: flag("still_reported"),
            offline: flag("offline_reported"),
            hot: flag("hot_reported"),
            humid: flag("humid_reported"),
        };
        let mut reported = before;
        let events = {
            let mut watch = state.care_watch.lock().await;
            let chip = watch.chip(&settings.chip_id).filter(|_| flag("still_ours")).cloned();
            let climate = watch.climate.entry(profile_id).or_default();
            let from = updated_at.max(started_at);
            evaluate(&settings, chip.as_ref(), climate, &mut reported, from, Utc::now())
        };
        // Ghi trước khi báo: nếu ghi lỗi thì lần sau thử lại, không báo dồn dập
        if reported != before {
            save_reported(&state.db_pool, profile_id, updated_at, reported).await?;
        }
        for event in &events {
            let (kind, severity, message) = describe(event, &settings);
            raise_alert(state, NewAlert { profile_id, kind, severity, message: &message }).await?;
        }
    }
    Ok(())
}

async fn save_reported(
    pool: &SqlPool,
    profile_id: Uuid,
    version: DateTime<Utc>,
    reported: Reported,
) -> Result<(), String> {
    let mut conn = pool.get().await.map_err(|e| e.to_string())?;
    let mut q = Query::new(
        r#"
        UPDATE dbo.health_care
        SET still_reported = @P3, offline_reported = @P4, hot_reported = @P5, humid_reported = @P6
        WHERE profile_id = @P1 AND updated_at = @P2
        "#,
    );
    q.bind(profile_id);
    q.bind(version);
    q.bind(reported.still);
    q.bind(reported.offline);
    q.bind(reported.hot);
    q.bind(reported.humid);
    q.execute(&mut conn).await.map_err(|e| e.to_string())?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    /// Giờ Việt Nam ngày 30/12/2026.
    fn at(time: &str) -> DateTime<Utc> {
        DateTime::parse_from_rfc3339(&format!("2026-12-30T{time}:00+07:00")).unwrap().to_utc()
    }

    struct Room {
        watch: CareWatch,
        settings: CareSettings,
        climate: ClimateSince,
        reported: Reported,
        from: DateTime<Utc>,
    }

    impl Room {
        fn new(from: &str) -> Room {
            Room {
                watch: CareWatch::default(),
                settings: CareSettings {
                    chip_id: "ABC".into(),
                    motion_enabled: true,
                    motion_hours: 3.0,
                    active_from: 7 * 60,
                    active_to: 21 * 60,
                    climate_enabled: true,
                    max_temperature: 35.0,
                    max_humidity: 80.0,
                },
                climate: ClimateSince::default(),
                reported: Reported::default(),
                from: at(from),
            }
        }

        /// Chip gửi mỗi phút trong khoảng `[from, to)`; trả về mọi lời báo kèm giờ báo.
        fn play(&mut self, from: &str, to: &str, motion: bool, temperature: Option<f64>) -> Vec<(String, Event)> {
            let reading = SensorReading {
                temperature,
                humidity: Some(60.0),
                lux: None,
                motion: Some(motion),
            };
            self.tick(from, to, Some(reading))
        }

        fn silence(&mut self, from: &str, to: &str) -> Vec<(String, Event)> {
            self.tick(from, to, None)
        }

        fn tick(&mut self, from: &str, to: &str, reading: Option<SensorReading>) -> Vec<(String, Event)> {
            let (mut now, end) = (at(from), at(to));
            let mut seen = Vec::new();
            while now < end {
                if let Some(reading) = &reading {
                    self.watch.observe("abc", reading, now);
                }
                let chip = self.watch.chip("ABC").cloned();
                let events =
                    evaluate(&self.settings, chip.as_ref(), &mut self.climate, &mut self.reported, self.from, now);
                let time = now.with_timezone(&vietnam_offset()).format("%H:%M").to_string();
                seen.extend(events.into_iter().map(|e| (time.clone(), e)));
                now += Duration::minutes(1);
            }
            seen
        }
    }

    #[test]
    fn lau_khong_chuyen_dong_bao_mot_lan_roi_bao_lai_khi_tai_dien() {
        let mut room = Room::new("06:00");
        assert!(room.play("06:00", "08:00", true, None).is_empty());
        let last = Some(at("07:59"));
        assert_eq!(room.play("08:00", "14:00", false, None), [("10:59".into(), Event::Still(last))]);
        assert!(room.play("14:00", "14:01", true, None).is_empty());
        let last = Some(at("14:00"));
        assert_eq!(room.play("14:01", "20:00", false, None), [("17:00".into(), Event::Still(last))]);
    }

    #[test]
    fn chi_dem_trong_khung_gio_theo_doi() {
        // Cả đêm không có ai đi lại là bình thường: chỉ đếm từ 07:00
        let mut room = Room::new("00:00");
        assert_eq!(room.play("00:00", "12:00", false, None), [("10:00".into(), Event::Still(None))]);
        let mut late = Room::new("19:00");
        assert!(late.play("19:00", "23:59", false, None).is_empty());
        let mut off = Room::new("06:00");
        off.settings.motion_enabled = false;
        assert!(off.play("06:00", "20:00", false, None).is_empty());
    }

    #[test]
    fn mat_ket_noi_thi_bao_rieng_khong_bao_vang_nguoi() {
        let mut room = Room::new("06:00");
        room.play("06:00", "08:00", true, None);
        assert_eq!(room.silence("08:00", "15:00"), [("08:09".into(), Event::Offline)]);
        // Có lại kết nối thì đếm từ lúc đó, vì không biết trước đó có ai đi lại không
        assert_eq!(room.play("15:00", "19:00", false, None), [("18:00".into(), Event::Still(Some(at("07:59"))))]);
        assert_eq!(room.silence("19:00", "20:00"), [("19:09".into(), Event::Offline)]);
    }

    #[test]
    fn chip_chua_tung_gui_gi_cung_bao_mat_ket_noi() {
        let mut room = Room::new("08:00");
        assert_eq!(room.silence("08:00", "12:00"), [("08:10".into(), Event::Offline)]);
    }

    #[test]
    fn nong_lien_tuc_moi_bao() {
        let mut room = Room::new("08:00");
        room.settings.motion_enabled = false;
        assert!(room.play("08:00", "08:09", true, Some(36.0)).is_empty());
        assert!(room.play("08:09", "08:10", true, Some(34.9)).is_empty(), "hạ xuống thì đếm lại");
        assert_eq!(room.play("08:10", "09:00", true, Some(35.0)), [("08:20".into(), Event::Hot(35.0))]);
        assert!(room.play("09:00", "09:01", true, Some(34.5)).is_empty());
        assert!(room.play("09:01", "10:00", true, Some(35.5)).is_empty(), "dao động quanh ngưỡng không báo lại");
        room.play("10:00", "10:01", true, Some(33.0));
        assert_eq!(room.play("10:01", "11:00", true, Some(35.5)).len(), 1);
        assert!(room.play("11:00", "12:00", true, None).is_empty(), "cảm biến hỏng thì không báo nóng");
    }

    #[test]
    fn khong_co_cam_bien_chuyen_dong_thi_khong_doan() {
        let mut room = Room::new("06:00");
        let reading = SensorReading { temperature: Some(28.0), humidity: Some(60.0), lux: None, motion: None };
        assert!(room.tick("06:00", "20:00", Some(reading)).is_empty());
    }

    #[test]
    fn loi_bao_ro_rang() {
        let settings = Room::new("06:00").settings;
        let (_, severity, text) = describe(&Event::Still(Some(at("08:05"))), &settings);
        assert_eq!(severity, "urgent");
        assert!(text.contains("3 giờ") && text.contains("08:05 ngày 30/12"), "{text}");
        assert!(describe(&Event::Hot(36.5), &settings).2.contains("36,5°C"));
    }
}
