//! Đơn giá, hạn mức tiền điện mỗi tháng và dự báo cuối tháng.
//!
//! Chỉ tính các thiết bị trong app, nên không dùng giá bậc thang: bậc phụ thuộc vào tổng điện cả nhà.

use chrono::{DateTime, Datelike, Days, FixedOffset, NaiveDate, NaiveTime, TimeZone};
use std::sync::Arc;
use tiberius::Query;
use uuid::Uuid;

use crate::automation::{vietnam_now, vietnam_offset};
use crate::services::home_notice::{self, Notice};
use crate::{AppState, SqlPool};

pub const DEFAULT_UNIT_PRICE: f64 = 2500.0;
/// Số ngày đã qua dùng để tính mức dùng trung bình.
const RECENT_DAYS: u64 = 7;
/// Ít ngày hơn thế này thì chưa dự báo.
const MIN_DAYS: usize = 3;
const NEAR_PERCENT: f64 = 80.0;

pub struct Settings {
    pub unit_price: f64,
    pub monthly_limit: Option<f64>,
}

pub struct Usage {
    /// Từ đầu tháng tới hết hôm qua.
    pub before_today: f64,
    pub today: f64,
    /// Các ngày có số liệu trong 7 ngày trước hôm nay.
    pub recent: Vec<f64>,
}

pub struct Report {
    pub settings: Settings,
    pub used_kwh: f64,
    pub used_cost: f64,
    /// None khi chưa đủ dữ liệu.
    pub forecast_cost: Option<f64>,
    pub month: NaiveDate,
}

impl Report {
    pub fn percent(&self) -> Option<f64> {
        self.settings.monthly_limit.map(|limit| self.used_cost / limit * 100.0)
    }

    /// Mức cần báo: 0, 80 hoặc 100.
    pub fn level(&self) -> i32 {
        match self.percent() {
            Some(p) if p >= 100.0 => 100,
            Some(p) if p >= NEAR_PERCENT => 80,
            _ => 0,
        }
    }
}

fn days_in_month(day: NaiveDate) -> u32 {
    let next = if day.month() == 12 {
        NaiveDate::from_ymd_opt(day.year() + 1, 1, 1)
    } else {
        NaiveDate::from_ymd_opt(day.year(), day.month() + 1, 1)
    };
    next.and_then(|d| d.pred_opt()).map_or(30, |d| d.day())
}

/// Đã dùng + mức trung bình cho các ngày còn lại. Ngày không có số liệu nào (máy chủ tắt) không
/// được tính vào trung bình, vì cảm biến luôn bật nên ngày bình thường nào cũng có số liệu.
pub fn forecast_kwh(usage: &Usage, today: NaiveDate) -> Option<f64> {
    if usage.recent.len() < MIN_DAYS {
        return None;
    }
    let average = usage.recent.iter().sum::<f64>() / usage.recent.len() as f64;
    let days_after = f64::from(days_in_month(today) - today.day());
    Some(usage.before_today + usage.today.max(average) + average * days_after)
}

/// 412345.6 -> "412.346 đ"
pub fn format_vnd(amount: f64) -> String {
    let digits = format!("{:.0}", amount.max(0.0));
    let mut out = String::new();
    for (i, c) in digits.chars().enumerate() {
        if i > 0 && (digits.len() - i) % 3 == 0 {
            out.push('.');
        }
        out.push(c);
    }
    out + " đ"
}

pub async fn settings_of(pool: &SqlPool, owner: Uuid) -> Result<Settings, String> {
    let mut conn = pool.get().await.map_err(|e| e.to_string())?;
    let mut q = Query::new("SELECT unit_price, monthly_limit FROM dbo.energy_settings WHERE owner_id = @P1");
    q.bind(owner);
    let stream = q.query(&mut conn).await.map_err(|e| e.to_string())?;
    let row = stream.into_row().await.map_err(|e| e.to_string())?;
    Ok(Settings {
        unit_price: row.as_ref().and_then(|r| r.get("unit_price")).unwrap_or(DEFAULT_UNIT_PRICE),
        monthly_limit: row.as_ref().and_then(|r| r.get("monthly_limit")),
    })
}

/// Đổi hạn mức thì được báo lại từ đầu; chỉ đổi đơn giá thì không.
pub async fn save(pool: &SqlPool, owner: Uuid, settings: &Settings) -> Result<(), String> {
    let mut conn = pool.get().await.map_err(|e| e.to_string())?;
    let mut q = Query::new(
        r#"
        SET XACT_ABORT ON;
        BEGIN TRANSACTION;
        UPDATE dbo.energy_settings WITH (UPDLOCK, HOLDLOCK)
        SET unit_price = @P2,
            monthly_limit = @P3,
            reported_level = IIF(ISNULL(monthly_limit, -1) = ISNULL(@P3, -1), reported_level, 0)
        WHERE owner_id = @P1;
        IF @@ROWCOUNT = 0
            INSERT INTO dbo.energy_settings (owner_id, unit_price, monthly_limit) VALUES (@P1, @P2, @P3);
        COMMIT;
        "#,
    );
    q.bind(owner);
    q.bind(settings.unit_price);
    q.bind(settings.monthly_limit);
    q.execute(&mut conn).await.map_err(|e| e.to_string())?;
    Ok(())
}

async fn usage_of(pool: &SqlPool, owner: Uuid, today: NaiveDate) -> Result<Usage, String> {
    let month_start = today.with_day(1).unwrap_or(today);
    let recent_start = today - Days::new(RECENT_DAYS);
    let from = vietnam_offset()
        .from_local_datetime(&month_start.min(recent_start).and_time(NaiveTime::MIN))
        .single()
        .ok_or("Không tính được đầu tháng")?;

    let mut conn = pool.get().await.map_err(|e| e.to_string())?;
    let mut q = Query::new(
        r#"
        SELECT x.day, SUM(x.kwh) AS kwh
        FROM (
            SELECT CAST(SWITCHOFFSET(e.[time], '+07:00') AS DATE) AS day,
                   COALESCE(e.kwh_consumed, e.kwh, 0) AS kwh
            FROM dbo.energy_logs e
            WHERE e.owner_id = @P1 AND e.[time] >= @P2
        ) x
        GROUP BY x.day
        "#,
    );
    q.bind(owner);
    q.bind(from);
    let stream = q.query(&mut conn).await.map_err(|e| e.to_string())?;
    let rows = stream.into_first_result().await.map_err(|e| e.to_string())?;

    let mut usage = Usage { before_today: 0.0, today: 0.0, recent: Vec::new() };
    for row in rows {
        let (Some(day), Some(kwh)) = (row.get::<NaiveDate, _>("day"), row.get::<f64, _>("kwh")) else {
            continue;
        };
        if day >= today {
            usage.today += kwh;
            continue;
        }
        if day >= month_start {
            usage.before_today += kwh;
        }
        if day >= recent_start {
            usage.recent.push(kwh);
        }
    }
    Ok(usage)
}

pub async fn report(pool: &SqlPool, owner: Uuid, now: DateTime<FixedOffset>) -> Result<Report, String> {
    let settings = settings_of(pool, owner).await?;
    let today = now.date_naive();
    let usage = usage_of(pool, owner, today).await?;
    let used_kwh = usage.before_today + usage.today;
    Ok(Report {
        used_kwh,
        used_cost: used_kwh * settings.unit_price,
        forecast_cost: forecast_kwh(&usage, today).map(|kwh| kwh * settings.unit_price),
        month: today,
        settings,
    })
}

pub fn start(state: Arc<AppState>) {
    tokio::spawn(async move {
        loop {
            if let Err(e) = check_all(&state).await {
                eprintln!("❌ [ENERGY] {}", e);
            }
            tokio::time::sleep(std::time::Duration::from_secs(300)).await;
        }
    });
}

async fn check_all(state: &AppState) -> Result<(), String> {
    let owners: Vec<Uuid> = {
        let mut conn = state.db_pool.get().await.map_err(|e| e.to_string())?;
        let stream = conn
            .query("SELECT owner_id FROM dbo.energy_settings WHERE monthly_limit IS NOT NULL", &[])
            .await
            .map_err(|e| e.to_string())?;
        let rows = stream.into_first_result().await.map_err(|e| e.to_string())?;
        rows.iter().filter_map(|r| r.get("owner_id")).collect()
    };
    for owner in owners {
        check(state, owner).await?;
    }
    Ok(())
}

/// Báo khi chạm mức mới trong tháng. Mỗi mức chỉ báo một lần mỗi tháng.
pub async fn check(state: &AppState, owner: Uuid) -> Result<(), String> {
    let report = report(&state.db_pool, owner, vietnam_now()).await?;
    let (level, Some(limit), Some(percent)) =
        (report.level(), report.settings.monthly_limit, report.percent())
    else {
        return Ok(());
    };
    if level == 0 {
        return Ok(());
    }
    let mut conn = state.db_pool.get().await.map_err(|e| e.to_string())?;
    let mut q = Query::new(
        r#"
        UPDATE dbo.energy_settings SET reported_month = @P2, reported_level = @P3
        WHERE owner_id = @P1 AND monthly_limit = @P4
          AND (reported_month IS NULL OR reported_month <> @P2 OR reported_level < @P3)
        "#,
    );
    q.bind(owner);
    q.bind(report.month.format("%Y-%m").to_string());
    q.bind(level);
    q.bind(limit);
    let is_new = q.execute(&mut conn).await.map_err(|e| e.to_string())?.total() > 0;
    drop(conn);
    if !is_new {
        return Ok(());
    }

    let title = if level == 100 { "Đã vượt hạn mức tiền điện" } else { "Sắp hết hạn mức tiền điện" };
    let message = format!(
        "Tháng {} đã dùng khoảng {}, bằng {:.0}% hạn mức {}. Chỉ tính thiết bị trong app.",
        report.month.format("%m/%Y"),
        format_vnd(report.used_cost),
        percent.floor(),
        format_vnd(limit),
    );
    let severity = if level == 100 { "high" } else { "medium" };
    home_notice::raise(state, owner, Notice::Energy, severity, title, &message).await
}

#[cfg(test)]
mod tests {
    use super::*;

    fn day(y: i32, m: u32, d: u32) -> NaiveDate {
        NaiveDate::from_ymd_opt(y, m, d).unwrap()
    }

    fn report_of(used_cost: f64, monthly_limit: Option<f64>) -> Report {
        Report {
            settings: Settings { unit_price: 2500.0, monthly_limit },
            used_kwh: used_cost / 2500.0,
            used_cost,
            forecast_cost: None,
            month: day(2026, 12, 30),
        }
    }

    #[test]
    fn du_bao_cong_trung_binh_cho_cac_ngay_con_lai() {
        // Ngày 21/12: còn 10 ngày sau hôm nay
        let usage = Usage { before_today: 40.0, today: 0.5, recent: vec![1.0, 2.0, 3.0] };
        assert_eq!(forecast_kwh(&usage, day(2026, 12, 21)), Some(40.0 + 2.0 + 20.0));
        // Hôm nay đã dùng nhiều hơn trung bình thì lấy số thật
        let usage = Usage { today: 5.0, ..usage };
        assert_eq!(forecast_kwh(&usage, day(2026, 12, 21)), Some(40.0 + 5.0 + 20.0));
        // Ngày cuối tháng không cộng thêm ngày nào
        assert_eq!(forecast_kwh(&usage, day(2026, 12, 31)), Some(45.0));
    }

    #[test]
    fn chua_du_ba_ngay_thi_khong_du_bao() {
        let usage = Usage { before_today: 4.0, today: 1.0, recent: vec![2.0, 2.0] };
        assert_eq!(forecast_kwh(&usage, day(2026, 12, 21)), None);
    }

    #[test]
    fn so_ngay_trong_thang() {
        assert_eq!(days_in_month(day(2026, 12, 5)), 31);
        assert_eq!(days_in_month(day(2027, 2, 5)), 28);
        assert_eq!(days_in_month(day(2028, 2, 5)), 29);
    }

    #[test]
    fn muc_can_bao() {
        assert_eq!(report_of(79_999.0, Some(100_000.0)).level(), 0);
        assert_eq!(report_of(80_000.0, Some(100_000.0)).level(), 80);
        assert_eq!(report_of(100_000.0, Some(100_000.0)).level(), 100);
        assert_eq!(report_of(900_000.0, None).level(), 0);
    }

    #[test]
    fn viet_so_tien() {
        assert_eq!(format_vnd(0.0), "0 đ");
        assert_eq!(format_vnd(950.4), "950 đ");
        assert_eq!(format_vnd(1_234_567.0), "1.234.567 đ");
    }
}
