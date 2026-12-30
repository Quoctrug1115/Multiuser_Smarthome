use std::collections::HashMap;
use std::net::SocketAddr;
use std::sync::Arc;
use tokio::sync::{broadcast, Mutex, RwLock};

pub mod ai;
pub mod automation;
pub mod controllers;
pub mod db;
pub mod models;
pub mod mqtt;
pub mod routes;
pub mod services;
pub mod state;
pub mod ws;

pub use state::{AppState, SqlPool};

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    // Một dòng sai cú pháp làm các dòng sau trong .env không được nạp, nên phải báo rõ
    if let Err(e) = dotenvy::dotenv() {
        if !e.not_found() {
            eprintln!("❌ [CONFIG] Không đọc được .env, đang dùng giá trị mặc định: {}", e);
        }
    }
    tracing_subscriber::fmt::init();
    println!("Đang khởi động Backend SmartHome Axum Engine (SQL Server)...");

    services::auth_service::init_jwt_secret()?;
    let push = services::push::Push::from_env()?.map(Arc::new);
    let mailer = services::mailer::Mailer::from_env()?;
    let db_pool = db::pool::connect().await?;
    db::schema::ensure_schema(&db_pool).await;
    db::health_schema::ensure_health_schema(&db_pool).await;
    controllers::ai_controller::ensure_ai_alerts_schema(&db_pool).await;
    controllers::scene_controller::ensure_scene_schema(&db_pool).await;

    let (tx, _rx) = broadcast::channel::<String>(100);
    let (mqtt_client, eventloop) = mqtt::worker::connect()?;

    let state = Arc::new(AppState {
        db_pool,
        tx,
        mqtt_client,
        discovered_devices: RwLock::new(HashMap::new()),
        latest_sensor: RwLock::new(HashMap::new()),
        rule_memory: Mutex::default(),
        care_watch: Default::default(),
        away_watch: Default::default(),
        measures: Default::default(),
        login_guard: Default::default(),
        push,
        mailer,
    });

    // Các luồng chạy nền
    mqtt::worker::start(state.clone(), eventloop);
    services::energy_meter::start(state.clone());
    services::energy_budget::start(state.clone());
    ai::service::start_ai_worker(state.clone()).await;
    automation::start_scheduler(state.clone());
    services::medication::start_scheduler(state.clone());
    services::appointment::start_scheduler(state.clone());
    services::care_watch::start(state.clone());
    services::away::start(state.clone());
    services::backup::start();

    // Lắng nghe trên cổng cấu hình (mặc định 3000)
    let port: u16 = std::env::var("PORT")
        .unwrap_or_else(|_| "3000".to_string())
        .parse()
        .unwrap_or(3000);
    let addr = SocketAddr::from(([0, 0, 0, 0], port));
    println!("Server đang lắng nghe tại http://{}", addr);

    let listener = tokio::net::TcpListener::bind(addr).await?;
    axum::serve(
        listener,
        routes::build_router(state).into_make_service_with_connect_info::<SocketAddr>(),
    )
    .await?;

    Ok(())
}
