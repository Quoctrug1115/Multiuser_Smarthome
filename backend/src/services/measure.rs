//! Đo bằng cảm biến trên ESP32: bấm bắt đầu trong app, chip đo, xem kết quả rồi mới lưu.
//!
//! Phiên đo chỉ nằm trong bộ nhớ. Chip chỉ biết một mã ngẫu nhiên, không biết đang đo cho ai.

use serde::Deserialize;
use std::collections::HashMap;
use std::time::{Duration, Instant};
use uuid::Uuid;

use crate::services::health_rules::{validate_reading, Kind};

/// Chip gửi tiến độ mỗi giây, im lặng quá lâu là đã mất kết nối.
const SILENCE_LIMIT: Duration = Duration::from_secs(8);
/// Chờ đặt tay rồi đo, dài hơn thời gian tối đa của firmware.
const TOTAL_LIMIT: Duration = Duration::from_secs(75);
/// Kết quả chưa lưu thì bỏ sau khoảng này.
const KEEP_RESULT: Duration = Duration::from_secs(10 * 60);

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum Phase {
    Connecting,
    WaitingFinger,
    Measuring,
    Done,
    Failed,
}

impl Phase {
    pub fn key(self) -> &'static str {
        match self {
            Phase::Connecting => "connecting",
            Phase::WaitingFinger => "waiting_finger",
            Phase::Measuring => "measuring",
            Phase::Done => "done",
            Phase::Failed => "failed",
        }
    }

    fn is_over(self) -> bool {
        matches!(self, Phase::Done | Phase::Failed)
    }
}

/// Gói tin chip gửi ở `smarthome/<chip>/measure`.
#[derive(Debug, Deserialize)]
pub struct Report {
    pub id: String,
    status: String,
    #[serde(default)]
    progress: f64,
    heart_rate: Option<f64>,
    spo2: Option<f64>,
    skin_temperature: Option<f64>,
    reason: Option<String>,
    #[serde(default)]
    simulated: bool,
}

#[derive(Debug, Clone)]
pub struct Session {
    pub profile_id: Uuid,
    /// Chỉ người bấm bắt đầu mới xem và lưu được kết quả.
    user_id: Uuid,
    pub chip_id: String,
    started: Instant,
    last_seen: Instant,
    pub phase: Phase,
    pub progress: u8,
    pub values: Vec<(Kind, f64)>,
    pub simulated: bool,
    pub error: Option<&'static str>,
}

impl Session {
    fn fail(&mut self, error: &'static str) {
        self.phase = Phase::Failed;
        self.error = Some(error);
    }

    fn check_time(&mut self, now: Instant) {
        if self.phase.is_over() {
            return;
        }
        if now.duration_since(self.last_seen) > SILENCE_LIMIT {
            self.fail(match self.phase {
                Phase::Connecting => {
                    "Máy đo không trả lời. Hãy kiểm tra ESP32 đã bật và có Wi-Fi chưa."
                }
                _ => "Máy đo mất kết nối giữa chừng. Hãy đo lại.",
            });
        } else if now.duration_since(self.started) > TOTAL_LIMIT {
            self.fail("Đo quá lâu mà chưa có kết quả. Hãy đo lại.");
        }
    }

    pub fn source(&self) -> &'static str {
        if self.simulated {
            "simulated"
        } else {
            "esp32"
        }
    }
}

fn failure_text(reason: Option<&str>) -> &'static str {
    match reason {
        Some("no_finger") => "Chưa thấy ngón tay trên cảm biến. Hãy đặt nhẹ đầu ngón tay rồi đo lại.",
        Some("removed") => "Ngón tay rời cảm biến quá sớm. Hãy giữ yên tới khi đo xong.",
        Some("no_sensor") => "ESP32 không tìm thấy cảm biến đo. Hãy kiểm tra dây nối MAX30102.",
        _ => "Tín hiệu yếu nên không có kết quả tin được. Hãy làm ấm tay, giữ yên rồi đo lại.",
    }
}

#[derive(Default)]
pub struct MeasureBoard {
    sessions: HashMap<String, Session>,
}

impl MeasureBoard {
    /// None là máy đo đang được người khác dùng.
    pub fn start(&mut self, chip_id: &str, profile_id: Uuid, user_id: Uuid, now: Instant) -> Option<String> {
        for s in self.sessions.values_mut() {
            s.check_time(now);
        }
        self.sessions.retain(|_, s| now.duration_since(s.started) < KEEP_RESULT);
        // Cùng một người bấm đo lại thì bỏ lần đang dở
        self.sessions.retain(|_, s| s.user_id != user_id || s.phase.is_over());
        let same_chip = |s: &Session| s.chip_id.eq_ignore_ascii_case(chip_id);
        if self.sessions.values().any(|s| same_chip(s) && !s.phase.is_over()) {
            return None;
        }
        let id = Uuid::new_v4().simple().to_string();
        self.sessions.insert(
            id.clone(),
            Session {
                profile_id,
                user_id,
                chip_id: chip_id.to_string(),
                started: now,
                last_seen: now,
                phase: Phase::Connecting,
                progress: 0,
                values: Vec::new(),
                simulated: false,
                error: None,
            },
        );
        Some(id)
    }

    /// Chỉ nhận từ đúng chip của phiên đó, và chỉ khi phiên chưa kết thúc.
    pub fn report(&mut self, chip_id: &str, report: &Report, now: Instant) {
        let Some(s) = self.sessions.get_mut(&report.id) else {
            return;
        };
        s.check_time(now);
        if s.phase.is_over() || !s.chip_id.eq_ignore_ascii_case(chip_id) {
            return;
        }
        s.last_seen = now;
        s.simulated = report.simulated;
        match report.status.as_str() {
            "waiting_finger" => s.phase = Phase::WaitingFinger,
            "measuring" => {
                s.phase = Phase::Measuring;
                s.progress = report.progress.clamp(0.0, 100.0) as u8;
            }
            "failed" => s.fail(failure_text(report.reason.as_deref())),
            "done" => {
                s.values = [
                    (Kind::HeartRate, report.heart_rate),
                    (Kind::Spo2, report.spo2),
                    (Kind::SkinTemperature, report.skin_temperature),
                ]
                .into_iter()
                .filter_map(|(kind, v)| Some((kind, (v? * 10.0).round() / 10.0)))
                .filter(|(kind, v)| validate_reading(*kind, *v, None).is_ok())
                .collect();
                // Chỉ có nhiệt độ da thì coi như chưa đo được
                if s.values.iter().all(|(kind, _)| *kind == Kind::SkinTemperature) {
                    s.fail(failure_text(None));
                } else {
                    s.phase = Phase::Done;
                    s.progress = 100;
                }
            }
            _ => {}
        }
    }

    pub fn view(&mut self, id: &str, user_id: Uuid, now: Instant) -> Option<Session> {
        let s = self.sessions.get_mut(id).filter(|s| s.user_id == user_id)?;
        s.check_time(now);
        Some(s.clone())
    }

    /// Lấy ra để lưu. Lấy rồi thì không lấy lại được, nên bấm hai lần chỉ lưu một lần.
    pub fn take_done(&mut self, id: &str, user_id: Uuid) -> Option<Session> {
        let s = self.sessions.get(id)?;
        (s.user_id == user_id && s.phase == Phase::Done).then(|| self.sessions.remove(id))?
    }

    /// Lưu lỗi thì trả lại để người dùng bấm lưu lần nữa.
    pub fn put_back(&mut self, id: &str, session: Session) {
        self.sessions.insert(id.to_string(), session);
    }

    /// Bỏ phiên đo; trả về chip cần báo dừng nếu đang đo dở.
    pub fn cancel(&mut self, id: &str, user_id: Uuid) -> Option<String> {
        self.sessions.get(id).filter(|s| s.user_id == user_id)?;
        let s = self.sessions.remove(id)?;
        (!s.phase.is_over()).then_some(s.chip_id)
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use serde_json::{json, Value};

    fn report(id: &str, status: &str, more: Value) -> Report {
        let mut body = json!({ "id": id, "status": status });
        body.as_object_mut().unwrap().extend(more.as_object().unwrap().clone());
        serde_json::from_value(body).unwrap()
    }

    fn begin() -> (MeasureBoard, String, Uuid, Instant) {
        let (mut board, user, now) = (MeasureBoard::default(), Uuid::new_v4(), Instant::now());
        let id = board.start("chip1", Uuid::new_v4(), user, now).unwrap();
        (board, id, user, now)
    }

    #[test]
    fn do_xong_chi_lay_ket_qua_mot_lan() {
        let (mut board, id, user, now) = begin();
        board.report("CHIP1", &report(&id, "measuring", json!({ "progress": 40 })), now);
        assert_eq!(board.view(&id, user, now).unwrap().progress, 40);
        assert!(board.take_done(&id, user).is_none());
        let done = json!({ "heart_rate": 71.96, "spo2": 98, "skin_temperature": 34.2, "simulated": true });
        board.report("chip1", &report(&id, "done", done), now);
        assert!(board.view(&id, Uuid::new_v4(), now).is_none(), "người khác không xem được");
        assert!(board.take_done(&id, Uuid::new_v4()).is_none());
        let s = board.take_done(&id, user).unwrap();
        assert_eq!(s.values, [(Kind::HeartRate, 72.0), (Kind::Spo2, 98.0), (Kind::SkinTemperature, 34.2)]);
        assert_eq!(s.source(), "simulated");
        assert!(board.take_done(&id, user).is_none());
    }

    #[test]
    fn bo_so_vo_ly_va_chip_khac() {
        let (mut board, id, user, now) = begin();
        board.report("chip2", &report(&id, "done", json!({ "heart_rate": 70 })), now);
        assert_eq!(board.view(&id, user, now).unwrap().phase, Phase::Connecting);
        let done = json!({ "heart_rate": 900, "spo2": 0, "skin_temperature": 34 });
        board.report("chip1", &report(&id, "done", done), now);
        assert_eq!(board.view(&id, user, now).unwrap().phase, Phase::Failed);
        // Đã kết thúc thì gói tới muộn không đổi được nữa
        board.report("chip1", &report(&id, "done", json!({ "heart_rate": 70 })), now);
        assert_eq!(board.view(&id, user, now).unwrap().phase, Phase::Failed);
    }

    #[test]
    fn may_do_im_lang_thi_bao_loi() {
        let (mut board, id, user, now) = begin();
        let later = now + SILENCE_LIMIT + Duration::from_secs(1);
        let s = board.view(&id, user, later).unwrap();
        assert!(s.error.unwrap().contains("không trả lời"));

        let (mut board, id, user, now) = begin();
        for s in 0..90 {
            board.report("chip1", &report(&id, "waiting_finger", json!({})), now + Duration::from_secs(s));
        }
        let s = board.view(&id, user, now + Duration::from_secs(90)).unwrap();
        assert_eq!(s.phase, Phase::Failed, "không chờ mãi dù chip vẫn gửi");
    }

    #[test]
    fn mot_may_do_moi_luc_mot_nguoi() {
        let (mut board, id, user, now) = begin();
        let other = Uuid::new_v4();
        assert!(board.start("Chip1", Uuid::new_v4(), other, now).is_none());
        assert!(board.start("chip2", Uuid::new_v4(), other, now).is_some());
        assert!(board.start("chip1", Uuid::new_v4(), user, now).is_some(), "tự đo lại");
        assert!(board.view(&id, user, now).is_none());

        let (mut board, id, user, now) = begin();
        assert!(board.cancel(&id, other).is_none());
        assert_eq!(board.cancel(&id, user).as_deref(), Some("chip1"));
        assert!(board.start("chip1", Uuid::new_v4(), other, now).is_some());
    }
}
