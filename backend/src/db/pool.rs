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
    let db_pass = std::env::var("MSSQL_PASSWORD").unwrap_or_else(|_| "Quoctrung2005@".to_string());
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
