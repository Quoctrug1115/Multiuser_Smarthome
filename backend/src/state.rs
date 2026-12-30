//! Trạng thái dùng chung giữa HTTP, WebSocket, MQTT và các luồng nền.

use bb8::Pool;
use bb8_tiberius::ConnectionManager;
use rumqttc::AsyncClient;
use std::collections::HashMap;
use tokio::sync::{broadcast, Mutex, RwLock};
use uuid::Uuid;

use crate::automation;
use crate::services::care_watch::CareWatch;
use crate::services::login_guard::LoginGuard;

pub type SqlPool = Pool<ConnectionManager>;

pub struct AppState {
    pub db_pool: SqlPool,
    pub tx: broadcast::Sender<String>,
    pub mqtt_client: AsyncClient,
    pub discovered_devices: RwLock<HashMap<String, serde_json::Value>>,
    /// Gói SENSOR_UPDATE gần nhất của từng chủ hộ.
    pub latest_sensor: RwLock<HashMap<Uuid, serde_json::Value>>,
    /// Trạng thái kích hoạt của các luật tự động hóa theo cảm biến.
    pub rule_phases: Mutex<automation::RulePhases>,
    pub care_watch: Mutex<CareWatch>,
    pub login_guard: LoginGuard,
}
