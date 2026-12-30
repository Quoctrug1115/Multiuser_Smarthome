//! Chặn dò mật khẩu: sai quá số lần cho phép thì tạm khóa theo email và địa chỉ mạng.

use axum::http::HeaderMap;
use std::collections::HashMap;
use std::net::IpAddr;
use std::sync::Mutex;
use std::time::{Duration, Instant};

const MAX_FAILURES: usize = 5;
const WINDOW: Duration = Duration::from_secs(15 * 60);

/// Thời điểm các lần nhập sai gần đây, giữ trong bộ nhớ.
#[derive(Default)]
pub struct LoginGuard(Mutex<HashMap<(String, IpAddr), Vec<Instant>>>);

impl LoginGuard {
    /// Còn phải chờ bao lâu mới được thử lại. None là được phép đăng nhập.
    pub fn wait_time(&self, email: &str, ip: IpAddr, now: Instant) -> Option<Duration> {
        let mut failures = self.0.lock().unwrap_or_else(|e| e.into_inner());
        failures.retain(|_, times| {
            times.retain(|t| now.duration_since(*t) < WINDOW);
            !times.is_empty()
        });
        let times = failures.get(&(email.to_lowercase(), ip))?;
        if times.len() < MAX_FAILURES {
            return None;
        }
        let oldest = times[times.len() - MAX_FAILURES];
        Some(WINDOW.saturating_sub(now.duration_since(oldest)))
    }

    pub fn record_failure(&self, email: &str, ip: IpAddr, now: Instant) {
        let mut failures = self.0.lock().unwrap_or_else(|e| e.into_inner());
        failures.entry((email.to_lowercase(), ip)).or_default().push(now);
    }

    pub fn clear(&self, email: &str, ip: IpAddr) {
        let mut failures = self.0.lock().unwrap_or_else(|e| e.into_inner());
        failures.remove(&(email.to_lowercase(), ip));
    }
}

/// Địa chỉ thật của người gọi. Chỉ tin X-Forwarded-For khi yêu cầu đến từ proxy chạy trên
/// chính máy này (ngrok), và lấy địa chỉ cuối vì các địa chỉ trước do người gọi tự ghi được.
pub fn client_ip(peer: IpAddr, headers: &HeaderMap) -> IpAddr {
    if !peer.is_loopback() {
        return peer;
    }
    headers
        .get_all("x-forwarded-for")
        .iter()
        .next_back()
        .and_then(|v| v.to_str().ok())
        .and_then(|v| v.rsplit(',').next())
        .and_then(|v| v.trim().parse().ok())
        .unwrap_or(peer)
}

#[cfg(test)]
mod tests {
    use super::*;

    const HOME: IpAddr = IpAddr::V4(std::net::Ipv4Addr::new(192, 168, 1, 9));
    const LOCAL: IpAddr = IpAddr::V4(std::net::Ipv4Addr::LOCALHOST);

    #[test]
    fn sai_nam_lan_thi_tam_khoa_dung_nguoi() {
        let guard = LoginGuard::default();
        let start = Instant::now();
        for _ in 0..MAX_FAILURES {
            assert!(guard.wait_time("a@b.vn", HOME, start).is_none());
            guard.record_failure("A@b.vn", HOME, start);
        }
        assert!(guard.wait_time("a@b.vn", HOME, start).is_some());
        assert!(guard.wait_time("khac@b.vn", HOME, start).is_none());
        assert!(guard.wait_time("a@b.vn", LOCAL, start).is_none());
        assert!(guard.wait_time("a@b.vn", HOME, start + WINDOW).is_none());
    }

    #[test]
    fn dang_nhap_dung_thi_xoa_dem() {
        let guard = LoginGuard::default();
        let now = Instant::now();
        for _ in 0..MAX_FAILURES {
            guard.record_failure("a@b.vn", HOME, now);
        }
        guard.clear("a@b.vn", HOME);
        assert!(guard.wait_time("a@b.vn", HOME, now).is_none());
    }

    #[test]
    fn khong_tin_dia_chi_nguoi_goi_tu_ghi() {
        let mut headers = HeaderMap::new();
        headers.insert("x-forwarded-for", "1.1.1.1, 9.9.9.9".parse().unwrap());
        assert_eq!(client_ip(HOME, &headers), HOME);
        assert_eq!(client_ip(LOCAL, &headers), "9.9.9.9".parse::<IpAddr>().unwrap());
        assert_eq!(client_ip(LOCAL, &HeaderMap::new()), LOCAL);
    }
}
