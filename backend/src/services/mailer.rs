//! Gửi mã đặt lại mật khẩu qua email (SMTP).
//!
//! Chưa cấu hình thì backend vẫn chạy: mã hiện trong terminal, và trả thẳng về app khi chạy
//! trong mạng nhà.

use lettre::message::{header::ContentType, Mailbox};
use lettre::transport::smtp::authentication::Credentials;
use lettre::{AsyncSmtpTransport, AsyncTransport, Message, Tokio1Executor};
use std::time::Duration;

const TIMEOUT: Duration = Duration::from_secs(15);

pub struct Mailer {
    transport: AsyncSmtpTransport<Tokio1Executor>,
    from: Mailbox,
}

impl Mailer {
    /// Đọc SMTP_HOST, SMTP_PORT, SMTP_USER, SMTP_PASS, SMTP_FROM. None là chưa cấu hình; cấu
    /// hình thiếu hoặc sai thì báo lỗi.
    pub fn from_env() -> Result<Option<Mailer>, String> {
        let var = |name: &str| std::env::var(name).unwrap_or_default().trim().to_string();
        let host = var("SMTP_HOST");
        if host.is_empty() {
            return Ok(None);
        }
        let (user, pass) = (var("SMTP_USER"), var("SMTP_PASS"));
        if user.is_empty() || pass.is_empty() {
            return Err("Đã có SMTP_HOST nhưng thiếu SMTP_USER hoặc SMTP_PASS trong backend/.env".into());
        }
        let port = match var("SMTP_PORT").as_str() {
            "" => 587,
            text => text.parse().map_err(|_| "SMTP_PORT phải là số, ví dụ 587".to_string())?,
        };
        let from = match var("SMTP_FROM") {
            text if text.is_empty() => user.clone(),
            text => text,
        };
        Self::new(&host, port, &user, &pass, &from).map(Some)
    }

    fn new(host: &str, port: u16, user: &str, pass: &str, from: &str) -> Result<Mailer, String> {
        type Transport = AsyncSmtpTransport<Tokio1Executor>;
        let builder = if ["127.0.0.1", "localhost"].contains(&host) {
            // Máy chủ thư thử trên chính máy này, không có TLS
            Transport::builder_dangerous(host)
        } else if port == 465 {
            Transport::relay(host).map_err(|e| format!("SMTP_HOST không hợp lệ: {e}"))?
        } else {
            // Bắt buộc STARTTLS: không bao giờ gửi mật khẩu qua đường không mã hóa
            Transport::starttls_relay(host).map_err(|e| format!("SMTP_HOST không hợp lệ: {e}"))?
        };
        let address = from.parse().map_err(|e| format!("SMTP_FROM không phải địa chỉ email: {e}"))?;
        Ok(Mailer {
            transport: builder
                .port(port)
                .credentials(Credentials::new(user.to_string(), pass.to_string()))
                .timeout(Some(TIMEOUT))
                .build(),
            from: Mailbox::new(Some("Smarthome".to_string()), address),
        })
    }

    pub async fn send_otp(&self, to: &str, code: &str, minutes: u32) -> Result<(), String> {
        let to = to.parse().map_err(|e| format!("địa chỉ nhận không hợp lệ: {e}"))?;
        let message = Message::builder()
            .from(self.from.clone())
            .to(Mailbox::new(None, to))
            .subject("Mã đặt lại mật khẩu Smarthome")
            .header(ContentType::TEXT_PLAIN)
            .body(format!(
                "Mã đặt lại mật khẩu của bạn là: {code}\n\n\
                 Mã có hiệu lực {minutes} phút. Đừng đưa mã này cho bất kỳ ai.\n\
                 Nếu bạn không yêu cầu đặt lại mật khẩu, hãy bỏ qua thư này; mật khẩu vẫn giữ nguyên.\n"
            ))
            .map_err(|e| e.to_string())?;
        self.transport.send(message).await.map(|_| ()).map_err(|e| e.to_string())
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use base64::{engine::general_purpose::STANDARD, Engine};
    use tokio::io::{AsyncBufReadExt, AsyncWriteExt, BufReader};
    use tokio::net::TcpListener;

    /// Máy chủ thư giả nhận một thư rồi trả lại toàn bộ những gì backend gửi.
    async fn fake_server() -> (u16, tokio::task::JoinHandle<String>) {
        let listener = TcpListener::bind("127.0.0.1:0").await.unwrap();
        let port = listener.local_addr().unwrap().port();
        let task = tokio::spawn(async move {
            let (socket, _) = listener.accept().await.unwrap();
            let (read, mut write) = socket.into_split();
            let mut lines = BufReader::new(read).lines();
            let (mut seen, mut in_body) = (String::new(), false);
            write.write_all(b"220 thu\r\n").await.unwrap();
            while let Ok(Some(line)) = lines.next_line().await {
                seen += &line;
                seen += "\n";
                let reply: &[u8] = match line.split(' ').next().unwrap_or("") {
                    "." => {
                        in_body = false;
                        b"250 ok\r\n"
                    }
                    _ if in_body => continue,
                    "EHLO" => b"250-thu\r\n250 AUTH PLAIN\r\n",
                    "AUTH" => b"235 ok\r\n",
                    "DATA" => {
                        in_body = true;
                        b"354 gui di\r\n"
                    }
                    "QUIT" => break,
                    _ => b"250 ok\r\n",
                };
                write.write_all(reply).await.unwrap();
                if reply == b"250 ok\r\n" && line == "." {
                    break;
                }
            }
            seen
        });
        (port, task)
    }

    #[tokio::test]
    async fn gui_ma_toi_dung_nguoi() {
        let (port, server) = fake_server().await;
        let mailer = Mailer::new("127.0.0.1", port, "nha@test.vn", "mk", "nha@test.vn").unwrap();
        mailer.send_otp("lan@test.vn", "123456", 15).await.unwrap();
        let seen = server.await.unwrap();
        assert!(seen.contains("RCPT TO:<lan@test.vn>"), "{seen}");
        let body = seen.split("\n\n").nth(1).unwrap().replace('\n', "");
        let text = STANDARD
            .decode(body.trim_end_matches('.'))
            .map(|raw| String::from_utf8(raw).unwrap())
            .unwrap_or(seen.replace("=\n", ""));
        assert!(text.contains("123456"), "{text}");
    }

    #[tokio::test]
    async fn dia_chi_co_xuong_dong_bi_tu_choi() {
        let mailer = Mailer::new("smtp.test.vn", 587, "a@test.vn", "mk", "a@test.vn").unwrap();
        assert!(mailer.send_otp("x@test.vn\r\nBcc: y@test.vn", "123456", 15).await.is_err());
        assert!(Mailer::new("smtp.test.vn", 587, "a", "mk", "không phải email").is_err());
    }
}
