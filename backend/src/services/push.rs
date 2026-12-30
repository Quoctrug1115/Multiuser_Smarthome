//! Thông báo đẩy tới điện thoại qua Firebase Cloud Messaging (FCM HTTP v1).
//!
//! Nội dung gửi ra ngoài luôn chung chung: không tên người, số đo, tên thuốc hay tên phòng.
//! Chưa cấu hình Firebase thì mọi thứ khác vẫn chạy, chỉ không có thông báo khi app đã tắt.

use jsonwebtoken::{Algorithm, EncodingKey, Header};
use serde::Deserialize;
use serde_json::json;
use std::time::{Duration, Instant};
use tiberius::Query;
use tokio::sync::Mutex;
use uuid::Uuid;

use crate::{AppState, SqlPool};

const SCOPE: &str = "https://www.googleapis.com/auth/firebase.messaging";

#[derive(Debug, Clone, Copy, PartialEq)]
pub enum PushKind {
    Sos,
    Health,
    /// Chuyện chung của cả nhà: tiền điện, vắng nhà.
    Home,
}

impl PushKind {
    /// Trùng với kênh thông báo và loại màn hình mà app mobile mở ra.
    fn key(self) -> &'static str {
        match self {
            PushKind::Sos => "sos",
            PushKind::Health => "health",
            PushKind::Home => "home",
        }
    }

    fn title(self) -> &'static str {
        match self {
            PushKind::Sos => "Khẩn cấp",
            PushKind::Health | PushKind::Home => "Smarthome",
        }
    }
}

#[derive(Deserialize)]
struct ServiceAccount {
    project_id: String,
    client_email: String,
    private_key: String,
    token_uri: String,
}

pub struct Push {
    account: ServiceAccount,
    key: EncodingKey,
    http: reqwest::Client,
    /// Địa chỉ FCM, chỉ đổi khi kiểm thử.
    endpoint: String,
    access_token: Mutex<Option<(String, Instant)>>,
}

impl Push {
    /// Đọc file khóa ở FCM_SERVICE_ACCOUNT. None là chưa cấu hình; cấu hình sai thì báo lỗi.
    pub fn from_env() -> Result<Option<Push>, String> {
        let Some(path) = std::env::var("FCM_SERVICE_ACCOUNT").ok().filter(|p| !p.trim().is_empty())
        else {
            println!("🔕 [PUSH] Chưa cấu hình FCM_SERVICE_ACCOUNT: không có thông báo khi app đã tắt");
            return Ok(None);
        };
        let text = std::fs::read_to_string(path.trim())
            .map_err(|e| format!("Không đọc được file FCM_SERVICE_ACCOUNT ({path}): {e}"))?;
        // Không in nội dung lỗi của serde vì có thể kèm một đoạn của khóa
        let account: ServiceAccount = serde_json::from_str(&text)
            .map_err(|_| format!("File FCM_SERVICE_ACCOUNT ({path}) không phải khóa service account"))?;
        let key = EncodingKey::from_rsa_pem(account.private_key.as_bytes())
            .map_err(|_| format!("Khóa trong file FCM_SERVICE_ACCOUNT ({path}) không hợp lệ"))?;
        let http = reqwest::Client::builder()
            .timeout(Duration::from_secs(10))
            .build()
            .map_err(|e| e.to_string())?;
        let endpoint = std::env::var("FCM_ENDPOINT")
            .unwrap_or_else(|_| "https://fcm.googleapis.com".to_string());
        println!("🔔 [PUSH] Đã bật thông báo đẩy");
        Ok(Some(Push { account, key, http, endpoint, access_token: Mutex::new(None) }))
    }

    async fn token(&self) -> Result<String, String> {
        let mut cached = self.access_token.lock().await;
        if let Some((token, until)) = cached.as_ref() {
            if Instant::now() < *until {
                return Ok(token.clone());
            }
        }
        let now = chrono::Utc::now().timestamp();
        let claims = json!({
            "iss": self.account.client_email,
            "scope": SCOPE,
            "aud": self.account.token_uri,
            "iat": now,
            "exp": now + 3600,
        });
        let assertion = jsonwebtoken::encode(&Header::new(Algorithm::RS256), &claims, &self.key)
            .map_err(|_| "Không ký được yêu cầu xác thực FCM".to_string())?;
        #[derive(Deserialize)]
        struct Granted {
            access_token: String,
            expires_in: u64,
        }
        let granted: Granted = self
            .http
            .post(&self.account.token_uri)
            .form(&[
                ("grant_type", "urn:ietf:params:oauth:grant-type:jwt-bearer"),
                ("assertion", assertion.as_str()),
            ])
            .send()
            .await
            .and_then(|r| r.error_for_status())
            .map_err(|e| format!("FCM từ chối xác thực: {}", e.without_url()))?
            .json()
            .await
            .map_err(|e| e.without_url().to_string())?;
        let until = Instant::now() + Duration::from_secs(granted.expires_in.saturating_sub(120));
        *cached = Some((granted.access_token.clone(), until));
        Ok(granted.access_token)
    }

    /// Trả về false khi máy đó đã gỡ app, để xóa khỏi danh sách.
    async fn send_one(&self, access: &str, device: &str, kind: PushKind) -> Result<bool, String> {
        let url = format!("{}/v1/projects/{}/messages:send", self.endpoint, self.account.project_id);
        let res = self
            .http
            .post(url)
            .bearer_auth(access)
            .json(&message(device, kind))
            .send()
            .await
            .map_err(|e| e.without_url().to_string())?;
        match res.status().as_u16() {
            200..=299 => Ok(true),
            404 => Ok(false),
            status => Err(format!("FCM trả về mã {status}")),
        }
    }
}

fn message(device: &str, kind: PushKind) -> serde_json::Value {
    json!({
        "message": {
            // Mã FID của lần cài app, thay cho registration token kiểu cũ
            "fid": device,
            "notification": {
                "title": kind.title(),
                "body": "Có cảnh báo mới, mở app để xem",
            },
            "data": { "kind": kind.key() },
            "android": {
                "priority": "HIGH",
                "ttl": "3600s",
                "notification": { "channel_id": kind.key(), "tag": kind.key() },
            },
        }
    })
}

/// Gửi ở luồng riêng: mạng chậm không được làm chậm cảnh báo trong app.
pub fn send(state: &AppState, users: &[Uuid], kind: PushKind) {
    let Some(push) = state.push.clone() else {
        return;
    };
    let (pool, users) = (state.db_pool.clone(), users.to_vec());
    tokio::spawn(async move {
        if let Err(e) = send_all(&push, &pool, &users, kind).await {
            eprintln!("❌ [PUSH] {}", e);
        }
    });
}

async fn send_all(push: &Push, pool: &SqlPool, users: &[Uuid], kind: PushKind) -> Result<(), String> {
    let devices = devices_of(pool, users).await?;
    if devices.is_empty() {
        return Ok(());
    }
    let access = push.token().await?;
    let sends = devices.iter().map(|device| async {
        // Mất mạng thoáng qua thì thử lại; đây có thể là tín hiệu SOS
        for attempt in 0..3u64 {
            match push.send_one(&access, device, kind).await {
                Ok(true) => return,
                Ok(false) => {
                    let _ = forget(pool, device).await;
                    return;
                }
                Err(e) => eprintln!("❌ [PUSH] Lần {}: {}", attempt + 1, e),
            }
            tokio::time::sleep(Duration::from_secs(2 + attempt * 5)).await;
        }
    });
    futures_util::future::join_all(sends).await;
    Ok(())
}

async fn devices_of(pool: &SqlPool, users: &[Uuid]) -> Result<Vec<String>, String> {
    let mut conn = pool.get().await.map_err(|e| e.to_string())?;
    let mut q = Query::new(
        r#"
        SELECT t.token FROM dbo.push_tokens t
        INNER JOIN dbo.users u ON u.id = t.user_id
        WHERE ISNULL(u.is_active, 1) = 1
          AND t.user_id IN (SELECT CAST([value] AS UNIQUEIDENTIFIER) FROM OPENJSON(@P1))
        "#,
    );
    q.bind(json!(users).to_string());
    let stream = q.query(&mut conn).await.map_err(|e| e.to_string())?;
    let rows = stream.into_first_result().await.map_err(|e| e.to_string())?;
    Ok(rows.iter().filter_map(|r| r.get::<&str, _>("token").map(str::to_string)).collect())
}

/// Ghi nhớ điện thoại này là của ai. Một máy chỉ thuộc người đăng nhập gần nhất.
pub async fn remember(pool: &SqlPool, device: &str, user_id: Uuid, session_id: Uuid) -> Result<(), String> {
    let mut conn = pool.get().await.map_err(|e| e.to_string())?;
    let mut q = Query::new(
        r#"
        SET XACT_ABORT ON;
        BEGIN TRANSACTION;
        DELETE FROM dbo.push_tokens WHERE token = @P1;
        INSERT INTO dbo.push_tokens (token, user_id, session_id) VALUES (@P1, @P2, @P3);
        COMMIT;
        "#,
    );
    q.bind(device);
    q.bind(user_id);
    q.bind(session_id);
    q.execute(&mut conn).await.map_err(|e| e.to_string())?;
    Ok(())
}

async fn forget(pool: &SqlPool, device: &str) -> Result<(), String> {
    let mut conn = pool.get().await.map_err(|e| e.to_string())?;
    let mut q = Query::new("DELETE FROM dbo.push_tokens WHERE token = @P1");
    q.bind(device);
    q.execute(&mut conn).await.map_err(|e| e.to_string())?;
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn noi_dung_gui_ra_ngoai_khong_co_chi_tiet() {
        let sent = message("may-1", PushKind::Sos);
        assert_eq!(sent["message"]["notification"]["body"], "Có cảnh báo mới, mở app để xem");
        assert_eq!(sent["message"]["android"]["notification"]["channel_id"], "sos");
        assert_eq!(sent["message"]["data"], json!({ "kind": "sos" }));
    }
}
