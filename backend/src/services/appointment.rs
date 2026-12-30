//! Nhắc lịch tái khám: 8 giờ sáng ngày hôm trước báo cho những người xem được hồ sơ.

use chrono::{DateTime, Duration, FixedOffset, NaiveDate, NaiveTime, Timelike};
use std::sync::Arc;
use tiberius::Query;
use uuid::Uuid;

use crate::automation::vietnam_now;
use crate::services::health_alerts::{notify_changed, raise_alert, NewAlert};
use crate::AppState;

const REMIND_HOUR: u32 = 8;

/// Đến lúc này thì các lịch hẹn tới hết ngày nào phải được nhắc: trước 8 giờ sáng là các lịch
/// của hôm nay, từ 8 giờ là thêm lịch của ngày mai.
pub fn remind_until(now: DateTime<FixedOffset>) -> NaiveDate {
    let today = now.date_naive();
    if now.hour() >= REMIND_HOUR {
        today + Duration::days(1)
    } else {
        today
    }
}

fn message(due_on: NaiveDate, due_time: Option<NaiveTime>, place: Option<&str>, today: NaiveDate) -> String {
    let day = if due_on == today { "Hôm nay" } else { "Ngày mai" };
    let time = due_time.map(|t| format!(", {}", t.format("%H:%M"))).unwrap_or_default();
    let place = place.map(|p| format!(", tại {p}")).unwrap_or_default();
    format!("{day} có lịch tái khám ({}{time}){place}.", due_on.format("%d/%m/%Y"))
}

/// Luồng nền nhắc lịch tái khám.
pub fn start_scheduler(state: Arc<AppState>) {
    tokio::spawn(async move {
        loop {
            if let Err(e) = run(&state, vietnam_now()).await {
                eprintln!("❌ [APPOINTMENT] {}", e);
            }
            tokio::time::sleep(std::time::Duration::from_secs(20)).await;
        }
    });
}

async fn run(state: &AppState, now: DateTime<FixedOffset>) -> Result<(), String> {
    let today = now.date_naive();
    let mut conn = state.db_pool.get().await.map_err(|e| e.to_string())?;
    // Đánh dấu và đọc trong một câu lệnh để không bao giờ báo hai lần. Máy chủ tắt đúng lúc cần
    // nhắc thì vẫn báo bù, trừ khi đã qua giờ hẹn.
    let mut q = Query::new(
        r#"
        UPDATE dbo.health_appointments SET reminded = 1
        OUTPUT inserted.profile_id, inserted.due_on, inserted.due_time, inserted.place
        WHERE done = 0 AND reminded = 0 AND due_on >= @P1 AND due_on <= @P2
          AND (due_on > @P1 OR due_time IS NULL OR due_time > @P3)
        "#,
    );
    q.bind(today);
    q.bind(remind_until(now));
    q.bind(now.time());
    let rows = q
        .query(&mut conn)
        .await
        .map_err(|e| e.to_string())?
        .into_first_result()
        .await
        .map_err(|e| e.to_string())?;
    drop(conn);
    for row in &rows {
        let (Some(profile_id), Some(due_on)) =
            (row.get::<Uuid, _>("profile_id"), row.get::<NaiveDate, _>("due_on"))
        else {
            continue;
        };
        let message = message(due_on, row.get("due_time"), row.get("place"), today);
        let alert =
            NewAlert { profile_id, kind: "appointment", severity: "notice", message: &message };
        raise_alert(state, alert).await?;
        notify_changed(state, profile_id).await;
    }
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn day(text: &str) -> NaiveDate {
        text.parse().unwrap()
    }

    #[test]
    fn nhac_tu_8_gio_sang_hom_truoc() {
        let until = |t: &str| remind_until(DateTime::parse_from_rfc3339(t).unwrap());
        assert_eq!(until("2026-12-30T07:59:59+07:00"), day("2026-12-30"));
        assert_eq!(until("2026-12-30T08:00:00+07:00"), day("2026-12-31"));
        assert_eq!(until("2026-12-31T23:00:00+07:00"), day("2027-01-01"));
    }

    #[test]
    fn loi_nhac_ghi_ro_ngay_gio_noi_kham() {
        let due = day("2027-01-10");
        assert_eq!(
            message(due, NaiveTime::from_hms_opt(8, 5, 0), Some("Bệnh viện Quận 1"), day("2027-01-09")),
            "Ngày mai có lịch tái khám (10/01/2027, 08:05), tại Bệnh viện Quận 1."
        );
        assert_eq!(message(due, None, None, due), "Hôm nay có lịch tái khám (10/01/2027).");
    }
}
