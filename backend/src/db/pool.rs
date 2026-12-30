//! Kết nối Microsoft SQL Server qua Tiberius + bb8, thông số lấy từ biến môi trường.

use bb8::Pool;
use bb8_tiberius::ConnectionManager;
use std::time::Duration;
use tiberius::{AuthMethod, Config};

use crate::SqlPool;

pub async fn connect() -> Result<SqlPool, Box<dyn std::error::Error>> {
    let db_host = std::env::var("MSSQL_HOST").unwrap_or_else(|_| "127.0.0.1".to_string());
    let db_port: u16 = std::env::var("MSSQL_PORT")
        .unwrap_or_else(|_| "1433".to_string())
        .parse()
        .unwrap_or(1433);
    let db_user = std::env::var("MSSQL_USER").unwrap_or_else(|_| "sa".to_string());
    let db_pass = require_password(std::env::var("MSSQL_PASSWORD").ok())?;
    let db_name = std::env::var("MSSQL_DATABASE").unwrap_or_else(|_| "smarthome".to_string());

    let mut config = Config::new();
    config.host(&db_host);
    config.port(db_port);
    config.authentication(AuthMethod::sql_server(&db_user, &db_pass));
    config.database(&db_name);
    config.trust_cert();

    let mgr = ConnectionManager::build(config)?;
    let pool = Pool::builder()
        .max_size(20)
        .connection_timeout(Duration::from_secs(5))
        .build(mgr)
        .await?;

    println!(
        "Kết nối SQL Server thành công: {}@{}:{}/{}",
        db_user, db_host, db_port, db_name
    );

    Ok(pool)
}

/// Mật khẩu không có giá trị mặc định: thiếu thì dừng ngay thay vì thử một mật khẩu ghi sẵn.
fn require_password(value: Option<String>) -> Result<String, String> {
    value.filter(|p| !p.trim().is_empty()).ok_or_else(|| {
        "Thiếu mật khẩu SQL Server: hãy thêm dòng MSSQL_PASSWORD=... vào backend/.env".to_string()
    })
}

#[cfg(test)]
mod tests {
    use super::require_password;

    #[test]
    fn password_must_come_from_environment() {
        assert!(require_password(None).is_err());
        assert!(require_password(Some("  ".into())).is_err());
        assert_eq!(require_password(Some("a b#1".into())).unwrap(), "a b#1");
    }
}
