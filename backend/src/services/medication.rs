//! Nhắc uống thuốc: tới giờ thì báo và bật đèn, quá hạn chưa xác nhận thì báo người thân.

use chrono::{DateTime, Duration, NaiveDate, NaiveTime, TimeZone, Utc};
use serde_json::json;
use std::sync::Arc;
use tiberius::{Query, Row};
use uuid::Uuid;

use crate::automation::{turn_on_light, vietnam_offset};
use crate::services::health_access::ACCESS_CTE;
use crate::services::health_alerts::{notify_changed, raise_alert, NewAlert};
use crate::{AppState, SqlPool};

/// Sau giờ uống bao lâu chưa bấm "Đã uống" thì báo người thân.
pub const GRACE_MINUTES: i64 = 30;
/// Máy chủ tắt rồi bật lại thì chỉ xét bù từng này, tránh báo dồn chuyện đã cũ.
const CATCH_UP_HOURS: i64 = 2;
/// Trễ quá mức này thì không bật đèn nữa, để không bật đèn giữa đêm sau khi mất điện.
const LIGHT_WITHIN_MINUTES: i64 = 5;
/// Còn đủ uống dưới từng này ngày thì báo sắp hết.
const LOW_DAYS: i64 = 5;
/// Đủ từng này ngày trở lên thì coi như đã có thêm thuốc, lần sau sắp hết sẽ báo lại.
const REFILLED_DAYS: i64 = 7;

/// Lịch uống trong tuần, theo giờ Việt Nam.
#[derive(Debug, Clone, PartialEq)]
pub struct Schedule {
    /// Phút tính từ 0 giờ, tăng dần.
    pub minutes: Vec<u32>,
    /// Bit 0 là thứ Hai, bit 6 là Chủ nhật.
    pub days: i32,
}

impl Schedule {
    pub fn parse(times: &[String], days: i32) -> Result<Schedule, String> {
        let mut minutes = Vec::new();
        for text in times {
            let time = NaiveTime::parse_from_str(text.trim(), "%H:%M")
                .map_err(|_| format!("Giờ uống \"{}\" phải theo dạng 07:30", text))?;
            minutes.push((time - NaiveTime::MIN).num_minutes() as u32);
        }
        minutes.sort_unstable();
        minutes.dedup();
        if minutes.is_empty() || minutes.len() > 8 {
            return Err("Mỗi thuốc cần từ 1 đến 8 giờ uống".to_string());
        }
        if !(1..=127).contains(&days) {
            return Err("Vui lòng chọn ít nhất một ngày trong tuần".to_string());
        }
        Ok(Schedule { minutes, days })
    }

    pub fn from_db(times: &str, days: i32) -> Option<Schedule> {
        let times: Vec<String> = times.split(',').map(str::to_string).collect();
        Schedule::parse(&times, days).ok()
    }

    pub fn times(&self) -> Vec<String> {
        self.minutes.iter().map(|m| format!("{:02}:{:02}", m / 60, m % 60)).collect()
    }

    /// Các lần uống trong khoảng từ `from` (tính cả) đến trước `to`.
    pub fn between(&self, from: DateTime<Utc>, to: DateTime<Utc>) -> Vec<DateTime<Utc>> {
        use chrono::Datelike;
        let zone = vietnam_offset();
        let last = to.with_timezone(&zone).date_naive();
        let mut slots = Vec::new();
        let mut day = from.with_timezone(&zone).date_naive();
        while day <= last {
            if self.days & (1 << day.weekday().num_days_from_monday()) != 0 {
                for minute in &self.minutes {
                    let local = day.and_time(NaiveTime::MIN) + Duration::minutes(*minute as i64);
                    if let Some(slot) = zone.from_local_datetime(&local).single() {
                        let slot = slot.with_timezone(&Utc);
                        if slot >= from && slot < to {
                            slots.push(slot);
                        }
                    }
                }
            }
            day += Duration::days(1);
        }
        slots
    }
}

/// Số viên còn lại dùng được tới đâu theo lịch uống.
#[derive(Debug, PartialEq)]
pub struct Supply {
    /// Ngày của lần uống cuối cùng còn đủ thuốc. None khi không đủ một lần hoặc đủ hơn một năm.
    pub covered_until: Option<NaiveDate>,
    /// Lần uống đầu tiên không còn đủ thuốc. None khi đủ hơn một năm.
    pub runs_out: Option<DateTime<Utc>>,
}

impl Supply {
    pub fn new(schedule: &Schedule, stock: f64, per_dose: f64, now: DateTime<Utc>) -> Supply {
        let slots = schedule.between(now, now + Duration::days(366));
        let doses = (stock / per_dose) as usize;
        let runs_out = slots.get(doses).copied();
        let last = doses.checked_sub(1).and_then(|i| slots.get(i)).filter(|_| runs_out.is_some());
        Supply {
            covered_until: last.map(|t| t.with_timezone(&vietnam_offset()).date_naive()),
            runs_out,
        }
    }

    pub fn is_low(&self, now: DateTime<Utc>) -> bool {
        self.runs_out.is_some_and(|t| t < now + Duration::days(LOW_DAYS))
    }

    fn is_refilled(&self, now: DateTime<Utc>) -> bool {
        self.runs_out.is_none_or(|t| t >= now + Duration::days(REFILLED_DAYS))
    }
}

/// 12.0 -> "12", 7.5 -> "7,5".
pub fn format_pills(count: f64) -> String {
    count.to_string().replace('.', ",")
}

pub struct Medication {
    pub id: Uuid,
    pub profile_id: Uuid,
    pub owner_id: Uuid,
    pub name: String,
    pub dose: Option<String>,
    pub note: Option<String>,
    pub schedule: Schedule,
    pub light_device_id: Option<Uuid>,
    pub is_active: bool,
    pub updated_at: DateTime<Utc>,
    /// Số viên còn lại; trống là không theo dõi.
    pub stock: Option<f64>,
    pub per_dose: f64,
    low_reported: bool,
}

pub const MEDICATION_COLUMNS: &str = "m.id, m.profile_id, p.owner_id, m.name, m.dose, m.note, \
     m.times, m.days, m.light_device_id, m.is_active, m.updated_at, m.stock, m.per_dose, m.low_reported";

impl Medication {
    pub fn from_row(row: &Row) -> Option<Medication> {
        let text = |col: &str| row.get::<&str, _>(col).map(str::to_string);
        Some(Medication {
            id: row.get("id")?,
            profile_id: row.get("profile_id")?,
            owner_id: row.get("owner_id")?,
            name: text("name")?,
            dose: text("dose"),
            note: text("note"),
            schedule: Schedule::from_db(row.get::<&str, _>("times")?, row.get("days")?)?,
            light_device_id: row.get("light_device_id"),
            is_active: row.get("is_active")?,
            updated_at: row.get("updated_at")?,
            stock: row.get("stock"),
            per_dose: row.get("per_dose")?,
            low_reported: row.get("low_reported")?,
        })
    }

    /// None khi không theo dõi số viên hoặc đã ngừng thuốc.
    pub fn supply(&self, now: DateTime<Utc>) -> Option<Supply> {
        let stock = self.stock.filter(|_| self.is_active)?;
        Some(Supply::new(&self.schedule, stock, self.per_dose, now))
    }
}

/// Luồng nền xét lịch uống thuốc.
pub fn start_scheduler(state: Arc<AppState>) {
    tokio::spawn(async move {
        loop {
            if let Err(e) = run(&state, Utc::now()).await {
                eprintln!("❌ [MEDICATION] {}", e);
            }
            tokio::time::sleep(std::time::Duration::from_secs(10)).await;
        }
    });
}

async fn run(state: &AppState, now: DateTime<Utc>) -> Result<(), String> {
    for med in load_active(&state.db_pool).await? {
        report_low(state, &med, now).await?;
        // Lần uống trước khi thêm hoặc đổi lịch thì không tính là đã bỏ lỡ
        let from = (now - Duration::hours(CATCH_UP_HOURS)).max(med.updated_at);
        for due_at in med.schedule.between(from, now) {
            if !add_pending(&state.db_pool, med.id, due_at).await? {
                continue;
            }
            notify_due(state, med.profile_id).await?;
            if let Some(light) = med.light_device_id {
                if now - due_at < Duration::minutes(LIGHT_WITHIN_MINUTES) {
                    turn_on_light(state, med.owner_id, light).await;
                }
            }
        }
    }
    report_missed(state, now).await
}

/// Báo một lần khi sắp hết thuốc; có thêm thuốc rồi thì lần sau mới báo lại.
async fn report_low(state: &AppState, med: &Medication, now: DateTime<Utc>) -> Result<(), String> {
    let (Some(stock), Some(supply)) = (med.stock, med.supply(now)) else {
        return Ok(());
    };
    let reported = if med.low_reported { !supply.is_refilled(now) } else { supply.is_low(now) };
    if reported == med.low_reported {
        return Ok(());
    }
    let mut conn = state.db_pool.get().await.map_err(|e| e.to_string())?;
    // Vừa có người cập nhật số viên thì bỏ qua, vòng sau tính lại
    let mut q = Query::new(
        "UPDATE dbo.medications SET low_reported = @P2
         WHERE id = @P1 AND low_reported <> @P2 AND stock = @P3 AND is_active = 1",
    );
    q.bind(med.id);
    q.bind(reported);
    q.bind(stock);
    let changed: u64 =
        q.execute(&mut conn).await.map_err(|e| e.to_string())?.rows_affected().iter().sum();
    drop(conn);
    if !reported || changed == 0 {
        return Ok(());
    }
    let until = match supply.covered_until {
        Some(day) => format!("đủ đến {}", day.format("%d/%m")),
        None => "không đủ cho lần uống tới".to_string(),
    };
    let message = format!("Sắp hết thuốc {}: còn {} viên, {until}.", med.name, format_pills(stock));
    let alert = NewAlert {
        profile_id: med.profile_id,
        kind: "medication_stock",
        severity: "notice",
        message: &message,
    };
    raise_alert(state, alert).await?;
    notify_changed(state, med.profile_id).await;
    Ok(())
}

async fn load_active(pool: &SqlPool) -> Result<Vec<Medication>, String> {
    let mut conn = pool.get().await.map_err(|e| e.to_string())?;
    let rows = Query::new(format!(
        "SELECT {MEDICATION_COLUMNS} FROM dbo.medications m
         INNER JOIN dbo.health_profiles p ON p.id = m.profile_id WHERE m.is_active = 1"
    ))
    .query(&mut conn)
    .await
    .map_err(|e| e.to_string())?
    .into_first_result()
    .await
    .map_err(|e| e.to_string())?;
    Ok(rows.iter().filter_map(Medication::from_row).collect())
}

/// Ghi lần uống cần xác nhận. Trả về false nếu đã ghi, hoặc đã uống trước giờ.
async fn add_pending(pool: &SqlPool, id: Uuid, due_at: DateTime<Utc>) -> Result<bool, String> {
    let mut conn = pool.get().await.map_err(|e| e.to_string())?;
    let mut q = Query::new(
        r#"
        INSERT INTO dbo.medication_logs (medication_id, due_at)
        SELECT @P1, @P2 WHERE NOT EXISTS
            (SELECT 1 FROM dbo.medication_logs WHERE medication_id = @P1 AND due_at = @P2)
        "#,
    );
    q.bind(id);
    q.bind(due_at);
    let added: u64 =
        q.execute(&mut conn).await.map_err(|e| e.to_string())?.rows_affected().iter().sum();
    Ok(added > 0)
}

/// Chỉ báo cho người bấm được "Đã uống", và không kèm tên thuốc.
async fn notify_due(state: &AppState, profile_id: Uuid) -> Result<(), String> {
    let mut conn = state.db_pool.get().await.map_err(|e| e.to_string())?;
    let mut q = Query::new(format!(
        "{ACCESS_CTE} SELECT user_id FROM access WHERE profile_id = @P1 AND level >= 2"
    ));
    q.bind(profile_id);
    let rows = q
        .query(&mut conn)
        .await
        .map_err(|e| e.to_string())?
        .into_first_result()
        .await
        .map_err(|e| e.to_string())?;
    let users: Vec<Uuid> = rows.iter().filter_map(|r| r.get("user_id")).collect();
    let event = json!({
        "type": "MEDICATION_DUE",
        "data": { "user_ids": users, "profile_id": profile_id }
    });
    let _ = state.tx.send(event.to_string());
    Ok(())
}

async fn report_missed(state: &AppState, now: DateTime<Utc>) -> Result<(), String> {
    let mut conn = state.db_pool.get().await.map_err(|e| e.to_string())?;
    // Đánh dấu và đọc trong một câu lệnh để không bao giờ báo hai lần
    let mut q = Query::new(
        r#"
        UPDATE l SET alerted = 1
        OUTPUT m.profile_id, m.name, inserted.due_at
        FROM dbo.medication_logs l
        INNER JOIN dbo.medications m ON m.id = l.medication_id
        WHERE l.status = N'pending' AND l.alerted = 0 AND m.is_active = 1
          AND l.due_at <= @P1 AND l.due_at > @P2
        "#,
    );
    q.bind(now - Duration::minutes(GRACE_MINUTES));
    q.bind(now - Duration::hours(CATCH_UP_HOURS) - Duration::minutes(GRACE_MINUTES));
    let rows = q
        .query(&mut conn)
        .await
        .map_err(|e| e.to_string())?
        .into_first_result()
        .await
        .map_err(|e| e.to_string())?;
    drop(conn);
    for row in &rows {
        let (Some(profile_id), Some(name), Some(due_at)) = (
            row.get::<Uuid, _>("profile_id"),
            row.get::<&str, _>("name"),
            row.get::<DateTime<Utc>, _>("due_at"),
        ) else {
            continue;
        };
        let time = due_at.with_timezone(&vietnam_offset()).format("%H:%M");
        let message = format!(
            "Chưa xác nhận đã uống {name} lúc {time}. Hãy hỏi lại trước, đừng tự uống bù gấp đôi."
        );
        let alert =
            NewAlert { profile_id, kind: "medication", severity: "notice", message: &message };
        raise_alert(state, alert).await?;
        notify_changed(state, profile_id).await;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn at(text: &str) -> DateTime<Utc> {
        DateTime::parse_from_rfc3339(text).unwrap().with_timezone(&Utc)
    }

    fn schedule(times: &[&str], days: i32) -> Result<Schedule, String> {
        Schedule::parse(&times.iter().map(|t| t.to_string()).collect::<Vec<_>>(), days)
    }

    #[test]
    fn doc_lich_uong() {
        let s = schedule(&["19:00", " 7:05", "19:00"], 127).unwrap();
        assert_eq!(s.times(), ["07:05", "19:00"]);
        assert_eq!(Schedule::from_db("07:05,19:00", 127), Some(s));
        for bad in [vec![], vec!["25:00"], vec!["7 giờ"], vec![""]] {
            assert!(schedule(&bad, 127).is_err(), "{bad:?}");
        }
        assert!(schedule(&["07:00"], 0).is_err());
        assert!(schedule(&["07:00"], 128).is_err());
    }

    #[test]
    fn tinh_theo_gio_viet_nam_va_ngay_trong_tuan() {
        // 30/12/2026 là thứ Tư. 00:30 thứ Tư ở Việt Nam vẫn là thứ Ba theo giờ UTC.
        let wednesday = schedule(&["00:30", "23:30"], 1 << 2).unwrap();
        assert_eq!(
            wednesday.between(at("2026-12-28T00:00:00+07:00"), at("2027-01-01T00:00:00+07:00")),
            [at("2026-12-30T00:30:00+07:00"), at("2026-12-30T23:30:00+07:00")]
        );
    }

    #[test]
    fn so_thuoc_con_du_den_ngay_nao() {
        let now = at("2026-12-30T08:00:00+07:00");
        let day = |text: &str| Some(text.parse::<NaiveDate>().unwrap());
        let twice = schedule(&["07:00", "19:00"], 127).unwrap();
        let supply = |stock, per_dose| Supply::new(&twice, stock, per_dose, now);
        // 12 viên, mỗi lần 1 viên: 19:00 ngày 30 là lần đầu, lần thứ 12 là 07:00 ngày 05/01
        let s = supply(12.0, 1.0);
        assert_eq!(s.covered_until, day("2027-01-05"));
        assert_eq!(s.runs_out, Some(at("2027-01-05T19:00:00+07:00")));
        assert!(!s.is_low(now) && !s.is_refilled(now));
        assert_eq!(supply(6.0, 0.5), s);
        // Lẻ nửa viên không đủ thêm một lần
        assert_eq!(supply(12.5, 1.0), s);
        assert!(supply(9.0, 1.0).is_low(now));
        assert!(!supply(10.0, 1.0).is_low(now));
        assert!(supply(14.0, 1.0).is_refilled(now));
        let empty = supply(0.5, 1.0);
        assert_eq!((empty.covered_until, empty.is_low(now)), (None, true));
        let plenty = supply(1000.0, 1.0);
        assert_eq!((plenty.covered_until, plenty.is_low(now), plenty.is_refilled(now)), (None, false, true));
    }

    #[test]
    fn thuoc_uong_moi_tuan_chi_bao_khi_gan_het() {
        // Uống thứ Hai: còn 1 viên cho 04/01, lần thiếu đầu tiên là 11/01
        let weekly = schedule(&["07:00"], 1).unwrap();
        let low = |now: &str| Supply::new(&weekly, 1.0, 1.0, at(now)).is_low(at(now));
        assert!(!low("2026-12-30T08:00:00+07:00"));
        assert!(Supply::new(&weekly, 0.0, 1.0, at("2026-12-31T08:00:00+07:00"))
            .is_low(at("2026-12-31T08:00:00+07:00")));
        assert_eq!(format_pills(12.0), "12");
        assert_eq!(format_pills(7.5), "7,5");
    }

    #[test]
    fn khoang_thoi_gian_tinh_dau_khong_tinh_cuoi() {
        let s = schedule(&["07:00"], 127).unwrap();
        let seven = at("2026-12-30T07:00:00+07:00");
        assert_eq!(s.between(seven, seven + Duration::seconds(1)), [seven]);
        assert!(s.between(seven - Duration::hours(1), seven).is_empty());
        assert!(s.between(seven + Duration::seconds(1), seven).is_empty());
    }
}
