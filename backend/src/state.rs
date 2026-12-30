//! Trạng thái dùng chung giữa HTTP, WebSocket, MQTT và các luồng nền.

use bb8::Pool;
use bb8_tiberius::ConnectionManager;
use rumqttc::AsyncClient;
use std::collections::HashMap;
use std::sync::Arc;
use tokio::sync::{broadcast, Mutex, RwLock};
use uuid::Uuid;

use crate::automation;
use crate::services::away::AwayWatch;
use crate::services::care_watch::CareWatch;
use crate::services::login_guard::LoginGuard;
use crate::services::mailer::Mailer;
use crate::services::measure::MeasureBoard;
use crate::services::push::Push;

pub type SqlPool = Pool<ConnectionManager>;

pub struct AppState {
    pub db_pool: SqlPool,
    pub tx: broadcast::Sender<String>,
    pub mqtt_client: AsyncClient,
    pub discovered_devices: RwLock<HashMap<String, serde_json::Value>>,
    /// Gói SENSOR_UPDATE gần nhất của từng chủ hộ.
    pub latest_sensor: RwLock<HashMap<Uuid, serde_json::Value>>,
    pub rule_memory: Mutex<automation::RuleMemory>,
    pub care_watch: Mutex<CareWatch>,
    pub away_watch: Mutex<AwayWatch>,
    pub measures: Mutex<MeasureBoard>,
    pub login_guard: LoginGuard,
    /// None khi chưa cấu hình Firebase.
    pub push: Option<Arc<Push>>,
    /// None khi chưa cấu hình SMTP.
    pub mailer: Option<Mailer>,
}
