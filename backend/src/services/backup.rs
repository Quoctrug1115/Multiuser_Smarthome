//! Sao lưu database mỗi ngày bằng `backup/backup.sh`. Chỉ chạy khi `.env` đã có BACKUP_KEY,
//! khóa này do script tạo ở lần chạy tay đầu tiên.

use std::path::{Path, PathBuf};
use std::process::Stdio;
use std::time::{Duration, SystemTime};
use tokio::process::Command;

const EVERY: Duration = Duration::from_secs(24 * 3600);
const CHECK_EVERY: Duration = Duration::from_secs(3600);
const SCRIPT: &str = concat!(env!("CARGO_MANIFEST_DIR"), "/backup/backup.sh");

fn env(name: &str) -> Option<String> {
    std::env::var(name).ok().filter(|v| !v.trim().is_empty())
}

/// Bản sao lưu mới nhất của database này được tạo lúc nào.
fn newest(dir: &Path, db: &str) -> Option<SystemTime> {
    let prefix = format!("{db}-");
    std::fs::read_dir(dir)
        .ok()?
        .flatten()
        .filter(|f| {
            let name = f.file_name();
            let name = name.to_string_lossy();
            // "smarthome-2026..." chứ không phải "smarthome-khac-2026..."
            name.strip_prefix(&prefix)
                .is_some_and(|rest| rest.starts_with(|c: char| c.is_ascii_digit()))
                && name.ends_with(".bak.gz.enc")
        })
        .filter_map(|f| f.metadata().ok()?.modified().ok())
        .max()
}

fn is_due(newest: Option<SystemTime>, now: SystemTime) -> bool {
    // Đồng hồ bị chỉnh lùi thì coi như bản sao lưu vẫn còn mới
    newest.is_none_or(|t| now.duration_since(t).is_ok_and(|age| age >= EVERY))
}

async fn run() -> Result<String, String> {
    let output = Command::new("bash")
        .arg(SCRIPT)
        .stdin(Stdio::null())
        .output()
        .await
        .map_err(|e| e.to_string())?;
    let text = |bytes: &[u8]| String::from_utf8_lossy(bytes).trim().to_string();
    if output.status.success() {
        Ok(text(&output.stdout))
    } else {
        Err(text(&output.stderr))
    }
}

pub fn start() {
    if env("BACKUP_KEY").is_none() {
        println!("⚠️  [BACKUP] Chưa bật sao lưu tự động. Chạy một lần: bash backup/backup.sh");
        return;
    }
    let dir = env("BACKUP_DIR").map(PathBuf::from).unwrap_or_else(|| {
        PathBuf::from(env("HOME").unwrap_or_default()).join("smarthome-backups")
    });
    let db = env("MSSQL_DATABASE").unwrap_or_else(|| "smarthome".to_string());
    tokio::spawn(async move {
        let mut tick = tokio::time::interval(CHECK_EVERY);
        loop {
            tick.tick().await;
            if !is_due(newest(&dir, &db), SystemTime::now()) {
                continue;
            }
            match run().await {
                Ok(message) => println!("[BACKUP] {message}"),
                Err(e) => eprintln!("❌ [BACKUP] Sao lưu không thành công, sẽ thử lại sau 1 giờ: {e}"),
            }
        }
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn chi_tinh_ban_sao_luu_cua_dung_database() {
        let dir = std::env::temp_dir().join(format!("backup-test-{}", uuid::Uuid::new_v4()));
        std::fs::create_dir(&dir).unwrap();
        for name in ["smarthome-khac-20260101-000000.bak.gz.enc", "smarthome-20260101.part", "ghi-chu.txt"] {
            std::fs::write(dir.join(name), "").unwrap();
        }
        assert!(newest(&dir, "smarthome").is_none());
        std::fs::write(dir.join("smarthome-20260101-000000.bak.gz.enc"), "").unwrap();
        assert!(newest(&dir, "smarthome").is_some());
        std::fs::remove_dir_all(&dir).unwrap();
        assert!(newest(&dir, "smarthome").is_none(), "chưa có thư mục");
    }

    #[test]
    fn moi_ngay_mot_lan() {
        let now = SystemTime::now();
        assert!(is_due(None, now));
        assert!(!is_due(Some(now - Duration::from_secs(23 * 3600)), now));
        assert!(is_due(Some(now - EVERY), now));
        assert!(!is_due(Some(now + EVERY), now));
    }
}
