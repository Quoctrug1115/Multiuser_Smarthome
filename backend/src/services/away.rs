//! Chế độ vắng nhà: báo khi có chuyển động hoặc mất cảm biến, và bật tắt đèn như có người ở.
//!
//! Chỉ là lớp cảnh báo thêm, không thay cho hệ thống chống trộm. Theo dõi người lớn tuổi
//! (`care_watch`) vẫn chạy bình thường, phòng khi trong nhà còn người mà ai đó bật nhầm.

use chrono::{DateTime, Datelike, Duration, NaiveDate, Timelike, Utc};
use serde_json::json;
use std::collections::{HashMap, HashSet};
use std::sync::Arc;
use tiberius::{Query, Row};
use uuid::Uuid;

use crate::automation::{load_targets, send_power, vietnam_offset};
use crate::services::care_watch::Chip;
use crate::services::device_log::{log_device_event, AWAY};
use crate::services::home_chips::{self, HomeChip};
use crate::services::home_notice::{self, Notice};
use crate::services::sos::members_of;
use crate::{AppState, SqlPool};

/// Thời gian để người bật chế độ kịp ra khỏi nhà.
pub const GRACE_MINUTES: i64 = 5;
/// Cùng một cảm biến chỉ báo lại sau chừng này.
const MOTION_GAP_MINUTES: i64 = 15;
const OFFLINE_AFTER_MINUTES: i64 = 10;
/// Số liệu cũ hơn mức này thì không coi là đang canh.
const FRESH_MINUTES: i64 = 2;
/// Đèn lệch giờ mỗi ngày tối đa chừng này phút.
const MAX_JITTER: i32 = 45;
/// Quá giờ tắt đèn chừng này thì thôi, để không tắt nhầm đèn người nhà bật khuya.
const LIGHTS_OFF_WINDOW: i32 = 120;

pub const DEFAULT_LIGHTS_FROM: i32 = 18 * 60;
pub const DEFAULT_LIGHTS_TO: i32 = 22 * 60 + 30;

/// Những gì đã báo và đã làm. Chỉ giữ trong bộ nhớ.
#[derive(Default)]
pub struct AwayWatch {
    motion: HashMap<(Uuid, String), DateTime<Utc>>,
    offline: HashSet<(Uuid, String)>,
    /// Trạng thái đã đặt cho từng đèn.
    lights: HashMap<(Uuid, Uuid), bool>,
}

impl AwayWatch {
    fn forget(&mut self, owner: Uuid) {
        self.motion.retain(|(o, _), _| *o != owner);
        self.offline.retain(|(o, _)| *o != owner);
        self.lights.retain(|(o, _), _| *o != owner);
    }

    /// Ghi nhận một lần thấy chuyển động. Trả về false khi vừa báo cảm biến này rồi.
    fn take_motion(&mut self, owner: Uuid, chip: &str, now: DateTime<Utc>) -> bool {
        let key = (owner, chip.to_lowercase());
        if self.motion.get(&key).is_some_and(|t| now - *t < Duration::minutes(MOTION_GAP_MINUTES)) {
            return false;
        }
        self.motion.insert(key, now);
        true
    }
}

#[derive(Debug, Clone)]
pub struct AwayMode {
    pub owner_id: Uuid,
    pub is_on: bool,
    pub started_at: Option<DateTime<Utc>>,
    pub started_by: Option<String>,
    pub lights: Vec<Uuid>,
    /// Phút tính từ 0 giờ Việt Nam.
    pub lights_from: i32,
    pub lights_to: i32,
    pub scene_id: Option<Uuid>,
}

impl AwayMode {
    fn off(owner_id: Uuid) -> Self {
        AwayMode {
            owner_id,
            is_on: false,
            started_at: None,
            started_by: None,
            lights: Vec::new(),
            lights_from: DEFAULT_LIGHTS_FROM,
            lights_to: DEFAULT_LIGHTS_TO,
            scene_id: None,
        }
    }

    fn from_row(row: &Row) -> Option<Self> {
        Some(AwayMode {
            owner_id: row.get("owner_id")?,
            is_on: row.get("is_on")?,
            started_at: row.get("started_at"),
            started_by: row.get::<&str, _>("starter").map(str::to_string),
            lights: serde_json::from_str(row.get::<&str, _>("lights").unwrap_or("[]")).unwrap_or_default(),
            lights_from: row.get("lights_from")?,
            lights_to: row.get("lights_to")?,
            scene_id: row.get("scene_id"),
        })
    }

    /// Đã bật và đã qua thời gian ra khỏi nhà.
    fn is_armed(&self, now: DateTime<Utc>) -> bool {
        self.is_on && self.started_at.is_some_and(|t| now - t >= Duration::minutes(GRACE_MINUTES))
    }
}

const SELECT: &str = r#"
    SELECT a.owner_id, a.is_on, a.started_at, a.lights, a.lights_from, a.lights_to,
           (SELECT s.id FROM dbo.scenes s WHERE s.id = a.scene_id AND s.owner_id = a.owner_id) AS scene_id,
           COALESCE(NULLIF(TRIM(u.full_name), N''), NULLIF(TRIM(u.name), N''), u.email) AS starter
    FROM dbo.away_mode a
    LEFT JOIN dbo.users u ON u.id = a.started_by
"#;

pub async fn mode_of(pool: &SqlPool, owner: Uuid) -> Result<AwayMode, String> {
    let mut conn = pool.get().await.map_err(|e| e.to_string())?;
    let mut q = Query::new(format!("{SELECT} WHERE a.owner_id = @P1"));
    q.bind(owner);
    let stream = q.query(&mut conn).await.map_err(|e| e.to_string())?;
    let row = stream.into_row().await.map_err(|e| e.to_string())?;
    Ok(row.as_ref().and_then(AwayMode::from_row).unwrap_or_else(|| AwayMode::off(owner)))
}

/// Trả về false khi chế độ vốn đã ở trạng thái đó, để hai người bấm cùng lúc chỉ tính một lần.
pub async fn switch(state: &AppState, owner: Uuid, user: Uuid, is_on: bool) -> Result<bool, String> {
    let mut conn = state.db_pool.get().await.map_err(|e| e.to_string())?;
    let mut q = Query::new(
        r#"
        SET NOCOUNT ON;
        SET XACT_ABORT ON;
        BEGIN TRANSACTION;
        IF NOT EXISTS (SELECT 1 FROM dbo.away_mode WITH (UPDLOCK, HOLDLOCK) WHERE owner_id = @P1)
            INSERT INTO dbo.away_mode (owner_id, lights_from, lights_to) VALUES (@P1, @P4, @P5);
        UPDATE dbo.away_mode
        SET is_on = @P3,
            started_at = IIF(@P3 = 1, SYSDATETIMEOFFSET(), NULL),
            started_by = IIF(@P3 = 1, @P2, NULL)
        WHERE owner_id = @P1 AND is_on <> @P3;
        SELECT CAST(@@ROWCOUNT AS INT) AS changed;
        COMMIT;
        "#,
    );
    q.bind(owner);
    q.bind(user);
    q.bind(is_on);
    q.bind(DEFAULT_LIGHTS_FROM);
    q.bind(DEFAULT_LIGHTS_TO);
    let stream = q.query(&mut conn).await.map_err(|e| e.to_string())?;
    let row = stream.into_row().await.map_err(|e| e.to_string())?;
    drop(conn);
    let changed = row.and_then(|r| r.get::<i32, _>("changed")).unwrap_or(0) > 0;
    if changed {
        state.away_watch.lock().await.forget(owner);
        notify_changed(state, owner).await?;
    }
    Ok(changed)
}

pub async fn save_settings(state: &AppState, mode: &AwayMode) -> Result<(), String> {
    let mut conn = state.db_pool.get().await.map_err(|e| e.to_string())?;
    let mut q = Query::new(
        r#"
        SET XACT_ABORT ON;
        BEGIN TRANSACTION;
        UPDATE dbo.away_mode WITH (UPDLOCK, HOLDLOCK)
        SET lights = @P2, lights_from = @P3, lights_to = @P4, scene_id = @P5
        WHERE owner_id = @P1;
        IF @@ROWCOUNT = 0
            INSERT INTO dbo.away_mode (owner_id, lights, lights_from, lights_to, scene_id)
            VALUES (@P1, @P2, @P3, @P4, @P5);
        COMMIT;
        "#,
    );
    q.bind(mode.owner_id);
    q.bind(json!(mode.lights).to_string());
    q.bind(mode.lights_from);
    q.bind(mode.lights_to);
    q.bind(mode.scene_id);
    q.execute(&mut conn).await.map_err(|e| e.to_string())?;
    drop(conn);
    notify_changed(state, mode.owner_id).await
}

/// Báo các màn hình đang mở tải lại. Khách không nhận.
async fn notify_changed(state: &AppState, owner: Uuid) -> Result<(), String> {
    let users = members_of(&state.db_pool, owner).await?;
    let event = json!({ "type": "AWAY_CHANGED", "data": { "user_ids": users } });
    let _ = state.tx.send(event.to_string());
    Ok(())
}

// ============================================================================
// CẢM BIẾN
// ============================================================================

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Watching {
    Yes,
    Offline,
    /// Chip vẫn gửi số liệu nhưng không có hoặc hỏng cảm biến chuyển động.
    NoMotionSensor,
}

fn watching(chip: Option<&Chip>, now: DateTime<Utc>) -> Watching {
    match chip.filter(|c| now - c.last_seen < Duration::minutes(FRESH_MINUTES)) {
        None => Watching::Offline,
        Some(c) if c.motion.is_none() => Watching::NoMotionSensor,
        Some(_) => Watching::Yes,
    }
}

/// Các chip dùng để canh nhà: có khai báo cảm biến, hoặc đang gửi số liệu chuyển động.
pub async fn sensors_of(state: &AppState, owner: Uuid) -> Result<Vec<(HomeChip, Watching)>, String> {
    let chips = home_chips::of_owner(&state.db_pool, owner).await?;
    let (watch, now) = (state.care_watch.lock().await, Utc::now());
    Ok(chips
        .into_iter()
        .map(|c| {
            let status = watching(watch.chip(&c.chip_id), now);
            (c, status)
        })
        .filter(|(c, status)| c.has_sensor || *status == Watching::Yes)
        .collect())
}

fn room_label(rooms: &str) -> String {
    if rooms.is_empty() { "chưa gán phòng".to_string() } else { rooms.to_string() }
}

/// Gọi khi cảm biến của một chip thấy chuyển động.
pub async fn on_motion(state: &AppState, chip: &str, owners: &[Uuid]) {
    for owner in owners {
        if let Err(e) = report_motion(state, chip, *owner, Utc::now()).await {
            eprintln!("❌ [AWAY] {}", e);
        }
    }
}

async fn report_motion(state: &AppState, chip: &str, owner: Uuid, now: DateTime<Utc>) -> Result<(), String> {
    if !mode_of(&state.db_pool, owner).await?.is_armed(now) {
        return Ok(());
    }
    if !state.away_watch.lock().await.take_motion(owner, chip, now) {
        return Ok(());
    }
    let result = async {
        let chips = home_chips::of_owner(&state.db_pool, owner).await?;
        let rooms = chips
            .iter()
            .find(|c| c.chip_id.eq_ignore_ascii_case(chip))
            .map(|c| c.rooms.as_str())
            .unwrap_or("");
        let message = format!(
            "Lúc {}, cảm biến ở {} thấy chuyển động khi cả nhà đang vắng. Nếu là người nhà vừa về, hãy bấm \"Tôi đã về\".",
            now.with_timezone(&vietnam_offset()).format("%H:%M"),
            room_label(rooms),
        );
        home_notice::raise(state, owner, Notice::Away, "high", "Có chuyển động khi vắng nhà", &message).await
    }
    .await;
    if result.is_err() {
        // Chưa báo được thì lần thấy chuyển động sau phải báo lại
        state.away_watch.lock().await.motion.remove(&(owner, chip.to_lowercase()));
    }
    result
}

fn is_silent(chip: Option<&Chip>, counting_from: DateTime<Utc>, now: DateTime<Utc>) -> bool {
    let last = chip.map_or(counting_from, |c| c.last_seen.max(counting_from));
    now - last >= Duration::minutes(OFFLINE_AFTER_MINUTES)
}

/// Báo một lần khi mất cảm biến, để không ai tưởng nhầm là nhà vẫn đang được canh.
async fn check_sensors(
    state: &AppState,
    mode: &AwayMode,
    server_started: DateTime<Utc>,
    now: DateTime<Utc>,
) -> Result<(), String> {
    let counting_from = mode.started_at.map_or(server_started, |t| t.max(server_started));
    let owner = mode.owner_id;
    let sensors = sensors_of(state, owner).await?;
    let lost: Vec<&HomeChip> = {
        let care = state.care_watch.lock().await;
        let mut memory = state.away_watch.lock().await;
        sensors
            .iter()
            .filter(|(chip, status)| {
                let key = (owner, chip.chip_id.to_lowercase());
                if *status != Watching::Offline {
                    memory.offline.remove(&key);
                    return false;
                }
                is_silent(care.chip(&chip.chip_id), counting_from, now) && memory.offline.insert(key)
            })
            .map(|(chip, _)| chip)
            .collect()
    };
    if lost.is_empty() {
        return Ok(());
    }
    let rooms: Vec<String> = lost.iter().map(|c| room_label(&c.rooms)).collect();
    let message = format!(
        "Cảm biến ở {} mất kết nối hơn {OFFLINE_AFTER_MINUTES} phút, nên chỗ này đang không canh được.",
        rooms.join("; "),
    );
    let result =
        home_notice::raise(state, owner, Notice::Away, "medium", "Đang không canh được nhà", &message).await;
    if result.is_err() {
        let mut memory = state.away_watch.lock().await;
        for chip in &lost {
            memory.offline.remove(&(owner, chip.chip_id.to_lowercase()));
        }
    }
    result
}

// ============================================================================
// ĐÈN NHƯ CÓ NGƯỜI Ở
// ============================================================================

/// Giờ bật và giờ tắt của một đèn trong ngày. Tính từ mã đèn và ngày, nên mỗi ngày một khác mà
/// khởi động lại máy chủ không làm đổi lịch.
pub fn light_plan(device: Uuid, day: NaiveDate, from: i32, to: i32) -> (i32, i32) {
    let hash = device
        .as_bytes()
        .iter()
        .chain(&day.num_days_from_ce().to_le_bytes())
        .fold(0xcbf2_9ce4_8422_2325_u64, |h, b| (h ^ u64::from(*b)).wrapping_mul(0x0100_0000_01b3));
    let range = ((to - from) / 3).clamp(0, MAX_JITTER) as u64 + 1;
    (from + (hash % range) as i32, to - ((hash >> 32) % range) as i32)
}

/// Đèn cần ở trạng thái nào lúc này; None là không đụng tới.
fn wanted(minute: i32, (on, off): (i32, i32)) -> Option<bool> {
    if (on..off).contains(&minute) {
        Some(true)
    } else if (off..off + LIGHTS_OFF_WINDOW).contains(&minute) {
        Some(false)
    } else {
        None
    }
}

async fn run_lights(state: &AppState, mode: &AwayMode, now: DateTime<Utc>) {
    let local = now.with_timezone(&vietnam_offset());
    let minute = (local.hour() * 60 + local.minute()) as i32;
    let owner = mode.owner_id;
    let mut due = Vec::new();
    {
        let mut memory = state.away_watch.lock().await;
        for light in &mode.lights {
            let plan = light_plan(*light, local.date_naive(), mode.lights_from, mode.lights_to);
            match wanted(minute, plan) {
                None => {
                    memory.lights.remove(&(owner, *light));
                }
                // Mỗi lần chỉ đặt một lần: ai đó tự tắt đèn từ xa thì không bật lại
                Some(on) if memory.lights.get(&(owner, *light)) != Some(&on) => due.push((*light, on)),
                Some(_) => {}
            }
        }
    }
    if due.is_empty() {
        return;
    }
    let targets = load_targets(state, owner).await;
    for (light, on) in due {
        // Đèn đang mất kết nối thì lượt sau thử lại
        let Some(target) = targets.iter().find(|t| t.id == light && t.is_online) else {
            continue;
        };
        if target.is_on != on {
            if !send_power(state, target, on).await {
                continue;
            }
            let data = json!({ "action": if on { "ON" } else { "OFF" } });
            log_device_event(&state.db_pool, light, AWAY, data, None).await;
        }
        state.away_watch.lock().await.lights.insert((owner, light), on);
    }
}

pub fn start(state: Arc<AppState>) {
    tokio::spawn(async move {
        let server_started = Utc::now();
        loop {
            if let Err(e) = tick(&state, server_started).await {
                eprintln!("❌ [AWAY] {}", e);
            }
            tokio::time::sleep(std::time::Duration::from_secs(20)).await;
        }
    });
}

async fn tick(state: &AppState, server_started: DateTime<Utc>) -> Result<(), String> {
    let modes: Vec<AwayMode> = {
        let mut conn = state.db_pool.get().await.map_err(|e| e.to_string())?;
        let q = Query::new(format!("{SELECT} WHERE a.is_on = 1"));
        let stream = q.query(&mut conn).await.map_err(|e| e.to_string())?;
        let rows = stream.into_first_result().await.map_err(|e| e.to_string())?;
        rows.iter().filter_map(AwayMode::from_row).collect()
    };
    let now = Utc::now();
    for mode in modes.iter().filter(|m| m.is_armed(now)) {
        run_lights(state, mode, now).await;
        if let Err(e) = check_sensors(state, mode, server_started, now).await {
            eprintln!("❌ [AWAY] {}", e);
        }
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn at(minute: i64) -> DateTime<Utc> {
        DateTime::from_timestamp(1_800_000_000 + minute * 60, 0).unwrap()
    }

    fn chip(last_seen: i64, motion: Option<bool>) -> Chip {
        Chip {
            last_seen: at(last_seen),
            online_since: at(0),
            last_motion: None,
            motion,
            temperature: None,
            humidity: None,
        }
    }

    #[test]
    fn cho_nam_phut_de_ra_khoi_nha() {
        let mut mode = AwayMode::off(Uuid::new_v4());
        assert!(!mode.is_armed(at(60)));
        (mode.is_on, mode.started_at) = (true, Some(at(0)));
        assert!(!mode.is_armed(at(4)));
        assert!(mode.is_armed(at(5)));
        mode.is_on = false;
        assert!(!mode.is_armed(at(60)));
    }

    #[test]
    fn moi_cam_bien_bao_lai_sau_muoi_lam_phut() {
        let (mut watch, home, other) = (AwayWatch::default(), Uuid::new_v4(), Uuid::new_v4());
        assert!(watch.take_motion(home, "ESP1", at(0)));
        assert!(!watch.take_motion(home, "esp1", at(14)));
        assert!(watch.take_motion(home, "ESP2", at(14)), "cảm biến khác vẫn báo");
        assert!(watch.take_motion(other, "ESP1", at(14)), "nhà khác vẫn báo");
        assert!(watch.take_motion(home, "ESP1", at(15)));
        watch.forget(home);
        assert!(watch.take_motion(home, "ESP1", at(16)), "bật lại chế độ thì tính từ đầu");
        assert!(!watch.take_motion(other, "ESP1", at(16)));
    }

    #[test]
    fn trang_thai_cam_bien() {
        assert_eq!(watching(None, at(0)), Watching::Offline);
        assert_eq!(watching(Some(&chip(0, Some(false))), at(1)), Watching::Yes);
        assert_eq!(watching(Some(&chip(0, None)), at(1)), Watching::NoMotionSensor);
        assert_eq!(watching(Some(&chip(0, Some(true))), at(2)), Watching::Offline);
        assert!(!is_silent(Some(&chip(0, None)), at(0), at(9)));
        assert!(is_silent(Some(&chip(0, None)), at(0), at(10)));
        assert!(!is_silent(None, at(5), at(10)), "máy chủ vừa khởi động thì chờ thêm");
    }

    #[test]
    fn lich_den_nam_trong_khung_va_doi_theo_ngay() {
        let light = Uuid::new_v4();
        let first = NaiveDate::from_ymd_opt(2026, 12, 30).unwrap();
        let plans: Vec<(i32, i32)> =
            first.iter_days().take(30).map(|d| light_plan(light, d, 1080, 1350)).collect();
        assert!(plans.iter().all(|(on, off)| (1080..=1125).contains(on) && (1305..=1350).contains(off)));
        assert!(plans.iter().collect::<HashSet<_>>().len() > 20, "{plans:?}");
        assert_eq!(plans[0], light_plan(light, first, 1080, 1350), "tính lại vẫn như cũ");
        // Khung ngắn nhất vẫn bật trước khi tắt
        assert!(first.iter_days().take(60).all(|d| {
            let (on, off) = light_plan(light, d, 600, 630);
            on < off
        }));
    }

    #[test]
    fn den_chi_bi_dung_toi_quanh_khung_gio() {
        let plan = (1100, 1300);
        assert_eq!(wanted(1099, plan), None);
        assert_eq!(wanted(1100, plan), Some(true));
        assert_eq!(wanted(1299, plan), Some(true));
        assert_eq!(wanted(1300, plan), Some(false));
        assert_eq!(wanted(1420, plan), None);
    }
}
