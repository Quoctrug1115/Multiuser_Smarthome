use axum::{
    extract::ws::{Message, WebSocket, WebSocketUpgrade},
    extract::{Query, State},
    http::StatusCode,
    response::{IntoResponse, Response},
    routing::{delete, get, post, put},
    Router,
};
use bb8::Pool;
use bb8_tiberius::ConnectionManager;
use rumqttc::{AsyncClient, Event, Incoming, MqttOptions, QoS};
use serde::{Deserialize, Serialize};
use std::collections::{HashMap, HashSet};
use std::net::SocketAddr;
use std::sync::{Arc, OnceLock};
use std::time::Duration;
use tiberius::{AuthMethod, Config};
use tokio::sync::{broadcast, Mutex, RwLock};
use tower_http::cors::{Any, CorsLayer};
use uuid::Uuid;

use crate::services::auth_service::decode_jwt;
use crate::services::device_log::{log_device_event, MANUAL_CONTROL};
use crate::services::rbac_service::can_control_device;

pub mod controllers;
pub mod models;
pub mod services;
pub mod ws;
pub mod ai;
pub mod automation;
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
}

#[derive(Serialize, Deserialize, Debug, Clone)]
pub struct WsMessage {
    pub r#type: String,
    pub data: serde_json::Value,
}

/// Trích xuất chip_id từ topic dạng `smarthome/{chip_id}/...` (bỏ qua các prefix hệ thống).
fn extract_chip_id(topic: &str) -> Option<String> {
    let parts: Vec<&str> = topic.split('/').collect();
    if parts.len() >= 3 && parts[0].eq_ignore_ascii_case("smarthome") {
        let chip = parts[1].trim();
        if !chip.is_empty()
            && !chip.eq_ignore_ascii_case("devices")
            && !chip.eq_ignore_ascii_case("sensors")
            && !chip.eq_ignore_ascii_case("discovery")
        {
            return Some(chip.to_string());
        }
    }
    None
}

/// Topic có thuộc chip khai báo trong ALLOWED_CHIP_IDS (.env, cách nhau bằng dấu phẩy) không.
/// Broker công cộng gửi về cả thiết bị của người khác. Không khai báo thì coi như nhận mọi chip.
fn is_allowed_chip(topic: &str) -> bool {
    static ALLOWED: OnceLock<Vec<String>> = OnceLock::new();
    let allowed = ALLOWED.get_or_init(|| {
        std::env::var("ALLOWED_CHIP_IDS")
            .unwrap_or_default()
            .split(',')
            .map(|c| c.trim().to_string())
            .filter(|c| !c.is_empty())
            .collect()
    });
    let chip = topic.split('/').nth(1).unwrap_or("").trim();
    allowed.is_empty() || allowed.iter().any(|c| c.eq_ignore_ascii_case(chip))
}

/// Chip còn gửi telemetry tức là đang online. Khi ESP32 kết nối lại, LWT "OFFLINE" của phiên cũ
/// có thể tới sau "ONLINE" của phiên mới, làm thiết bị kẹt ở trạng thái offline.
async fn mark_chip_online(state: &AppState, chip_id: &str) {
    let mut conn = match state.db_pool.get().await {
        Ok(c) => c,
        Err(e) => {
            eprintln!("❌ [AVAILABILITY] Không lấy được kết nối SQL: {}", e);
            return;
        }
    };
    let mut q = tiberius::Query::new(
        r#"
        UPDATE d
        SET d.is_online = 1,
            d.last_seen = SYSDATETIMEOFFSET()
        OUTPUT INSERTED.id,
            INSERTED.mqtt_topic,
            ISNULL(INSERTED.is_on, CAST(0 AS BIT)) AS is_on,
            COALESCE(INSERTED.owner_id, h.owner_id) AS owner_id
        FROM dbo.devices d
        LEFT JOIN dbo.rooms r ON d.room_id = r.id
        LEFT JOIN dbo.houses h ON r.house_id = h.id
        WHERE LEFT(LOWER(LTRIM(d.mqtt_topic)), LEN(@P1)) = LOWER(@P1)
          AND d.is_online = 0
        "#,
    );
    q.bind(format!("smarthome/{}/", chip_id));
    let rows = match q.query(&mut conn).await {
        Ok(stream) => stream.into_first_result().await,
        Err(e) => Err(e),
    };
    let rows = match rows {
        Ok(rows) => rows,
        Err(e) => {
            eprintln!("❌ [AVAILABILITY] UPDATE lỗi: {}", e);
            return;
        }
    };
    if !rows.is_empty() {
        println!(
            "📡 [AVAILABILITY] {} vẫn gửi telemetry -> ONLINE ({} thiết bị)",
            chip_id,
            rows.len()
        );
    }
    for row in rows {
        let Some(dev_id) = row.get::<Uuid, _>("id") else {
            continue;
        };
        let is_on = row.get::<bool, _>("is_on").unwrap_or(false);
        let ws_msg = serde_json::json!({
            "type": "DEVICE_UPDATE",
            "data": {
                "id": dev_id.to_string(),
                "owner_id": row.get::<Uuid, _>("owner_id").map(|u| u.to_string()),
                "mqtt_topic": row.get::<&str, _>("mqtt_topic").unwrap_or(""),
                "is_on": is_on,
                "status": if is_on { "ON" } else { "OFF" },
                "is_online": true,
                "source": "telemetry"
            }
        });
        let _ = state.tx.send(ws_msg.to_string());
    }
}

/// Tìm tất cả owner_id (tenant) có đăng ký thiết bị thuộc chip_id này.
async fn resolve_chip_owners(pool: &SqlPool, chip_id: &str) -> Vec<String> {
    let Ok(mut conn) = pool.get().await else {
        return Vec::new();
    };
    let prefix = format!("smarthome/{}/", chip_id.trim());
    let mut q = tiberius::Query::new(
        r#"
        SELECT DISTINCT COALESCE(d.owner_id, h.owner_id) AS owner_id
        FROM dbo.devices d
        LEFT JOIN dbo.rooms r ON d.room_id = r.id
        LEFT JOIN dbo.houses h ON r.house_id = h.id
        WHERE LEFT(LOWER(LTRIM(d.mqtt_topic)), LEN(@P1)) = LOWER(@P1)
          AND COALESCE(d.owner_id, h.owner_id) IS NOT NULL
        "#,
    );
    q.bind(prefix);
    let Ok(stream) = q.query(&mut conn).await else {
        return Vec::new();
    };
    let Ok(rows) = stream.into_first_result().await else {
        return Vec::new();
    };
    rows.into_iter()
        .filter_map(|r| r.get::<Uuid, _>("owner_id").map(|u| u.to_string()))
        .collect()
}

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

    // 1. Cấu hình & Kết nối Microsoft SQL Server qua Tiberius + bb8
    let db_host = std::env::var("MSSQL_HOST").unwrap_or_else(|_| "127.0.0.1".to_string());
    let db_port: u16 = std::env::var("MSSQL_PORT")
        .unwrap_or_else(|_| "1433".to_string())
        .parse()
        .unwrap_or(1433);
    let db_user = std::env::var("MSSQL_USER").unwrap_or_else(|_| "sa".to_string());
    let db_pass =
        std::env::var("MSSQL_PASSWORD").unwrap_or_else(|_| "Quoctrung2005@".to_string());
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

    // Đảm bảo bảng dbo.energy_logs và các cột multi-tenant / trạng thái thiết bị luôn sẵn sàng
    if let Ok(mut conn) = pool.get().await {
        let init_queries = [
            r#"
            IF OBJECT_ID(N'dbo.energy_logs', N'U') IS NULL
            BEGIN
                CREATE TABLE dbo.energy_logs (
                    id UNIQUEIDENTIFIER PRIMARY KEY DEFAULT NEWID(),
                    device_id UNIQUEIDENTIFIER NULL,
                    owner_id UNIQUEIDENTIFIER NULL,
                    power_watt FLOAT NOT NULL DEFAULT 0,
                    kwh_consumed FLOAT NOT NULL DEFAULT 0,
                    kwh FLOAT NOT NULL DEFAULT 0,
                    [time] DATETIMEOFFSET NOT NULL DEFAULT SYSDATETIMEOFFSET(),
                    recorded_at DATETIMEOFFSET NOT NULL DEFAULT SYSDATETIMEOFFSET()
                );
            END
            "#,
            "IF COL_LENGTH(N'dbo.energy_logs', N'owner_id') IS NULL ALTER TABLE dbo.energy_logs ADD owner_id UNIQUEIDENTIFIER NULL",
            "IF COL_LENGTH(N'dbo.energy_logs', N'power_watt') IS NULL ALTER TABLE dbo.energy_logs ADD power_watt FLOAT NOT NULL DEFAULT 0",
            "IF COL_LENGTH(N'dbo.energy_logs', N'kwh_consumed') IS NULL ALTER TABLE dbo.energy_logs ADD kwh_consumed FLOAT NOT NULL DEFAULT 0",
            "IF COL_LENGTH(N'dbo.energy_logs', N'kwh') IS NULL ALTER TABLE dbo.energy_logs ADD kwh FLOAT NOT NULL DEFAULT 0",
            "IF COL_LENGTH(N'dbo.energy_logs', N'time') IS NULL ALTER TABLE dbo.energy_logs ADD [time] DATETIMEOFFSET NOT NULL DEFAULT SYSDATETIMEOFFSET()",
            "IF COL_LENGTH(N'dbo.energy_logs', N'recorded_at') IS NULL ALTER TABLE dbo.energy_logs ADD recorded_at DATETIMEOFFSET NOT NULL DEFAULT SYSDATETIMEOFFSET()",
            "IF COL_LENGTH(N'dbo.devices', N'is_online') IS NULL ALTER TABLE dbo.devices ADD is_online BIT NOT NULL DEFAULT 1",
            "IF COL_LENGTH(N'dbo.devices', N'current_state') IS NULL ALTER TABLE dbo.devices ADD current_state NVARCHAR(MAX) NULL",
            "IF COL_LENGTH(N'dbo.devices', N'last_seen') IS NULL ALTER TABLE dbo.devices ADD last_seen DATETIMEOFFSET NULL",
            "IF OBJECT_ID(N'dbo.automations', N'U') IS NOT NULL AND COL_LENGTH(N'dbo.automations', N'enabled') IS NULL ALTER TABLE dbo.automations ADD enabled BIT NOT NULL DEFAULT 1",
            "IF OBJECT_ID(N'dbo.automations', N'U') IS NOT NULL AND COL_LENGTH(N'dbo.automations', N'is_active') IS NOT NULL UPDATE dbo.automations SET enabled = ISNULL(is_active, 1)",
        ];

        for q in init_queries {
            let _ = conn.execute(q, &[]).await;
        }
    }

    // 2. Khởi tạo Kênh Broadcast WebSocket
    let (tx, _rx) = broadcast::channel::<String>(100);

    // 3. Khởi tạo MQTT Client kết nối tới Broker
    let mqtt_host =
        std::env::var("MQTT_HOST").unwrap_or_else(|_| "broker.emqx.io".to_string());
    let mqtt_port: u16 = std::env::var("MQTT_PORT")
        .unwrap_or_else(|_| "1883".to_string())
        .parse()
        .unwrap_or(1883);

    let client_id = format!("rust_axum_hub_{}", &Uuid::new_v4().to_string()[..8]);
    let mut mqttoptions = MqttOptions::new(client_id, &mqtt_host, mqtt_port);
    mqttoptions.set_keep_alive(Duration::from_secs(15));
    if let (Ok(user), Ok(pass)) = (std::env::var("MQTT_USER"), std::env::var("MQTT_PASS")) {
        if !user.is_empty() {
            mqttoptions.set_credentials(user, pass);
        }
    }

    // [FIX #2] KHÔNG subscribe trước vòng lặp: rumqttc (clean_session = true) sẽ mất toàn bộ
    // subscription sau mỗi lần reconnect. Việc subscribe thực hiện mỗi khi nhận ConnAck bên dưới.
    let (mqtt_client, mut eventloop) = AsyncClient::new(mqttoptions, 50);
    println!("MQTT Worker sẽ kết nối tới {}:{}", mqtt_host, mqtt_port);

    let state = Arc::new(AppState {
        db_pool: pool,
        tx: tx.clone(),
        mqtt_client,
        discovered_devices: RwLock::new(HashMap::new()),
        latest_sensor: RwLock::new(HashMap::new()),
        rule_phases: Mutex::new(HashMap::new()),
    });

    // 4A. Luồng MQTT Worker: state ACK, availability (LWT), discovery, telemetry
    let state_mqtt = state.clone();
    tokio::spawn(async move {
        // Mỗi topic lạ chỉ cảnh báo một lần, tránh ngập log
        let mut warned_topics: HashSet<String> = HashSet::new();
        loop {
            match eventloop.poll().await {
                // [FIX #2] Mỗi lần (re)connect thành công đều subscribe lại toàn bộ topic
                Ok(Event::Incoming(Incoming::ConnAck(_))) => {
                    println!("✅ [MQTT] Đã kết nối Broker -> subscribe lại các topic...");
                    let subs: [(&str, QoS); 6] = [
                        ("smarthome/+/state", QoS::AtLeastOnce), // smarthome/{chip_id}/state
                        ("smarthome/+/+/state", QoS::AtLeastOnce), // smarthome/{chip_id}/{channel}/state & legacy
                        ("smarthome/+/availability", QoS::AtLeastOnce), // LWT ONLINE/OFFLINE
                        ("smarthome/+/telemetry", QoS::AtMostOnce),
                        ("smarthome/sensors/#", QoS::AtMostOnce),
                        ("smarthome/discovery", QoS::AtMostOnce),
                    ];
                    for (topic, qos) in subs {
                        if let Err(e) = state_mqtt.mqtt_client.try_subscribe(topic, qos) {
                            eprintln!("❌ [MQTT] subscribe '{}' lỗi: {:?}", topic, e);
                        }
                    }
                    // [FIX #7] Yêu cầu mọi ESP32 đang online báo danh lại (discovery không retain)
                    let _ = state_mqtt.mqtt_client.try_publish(
                        "smarthome/discovery/request",
                        QoS::AtMostOnce,
                        false,
                        "1",
                    );
                }

                Ok(Event::Incoming(Incoming::Publish(publish))) => {
                    // Nhánh A: Đồng bộ ngược trạng thái thực tế từ ESP32 (.../state)
                    if publish.topic.ends_with("/state") {
                        let base_topic = publish
                            .topic
                            .trim_end_matches("/state")
                            .trim_end_matches('/')
                            .to_string();
                        let payload_str = String::from_utf8_lossy(&publish.payload).to_string();

                        let (is_on, source) =
                            if let Ok(json_val) = serde_json::from_str::<serde_json::Value>(&payload_str) {
                                let on = json_val
                                    .get("is_on")
                                    .and_then(|v| v.as_bool())
                                    .unwrap_or_else(|| {
                                        json_val
                                            .get("status")
                                            .and_then(|v| v.as_str())
                                            .map(|s| s.eq_ignore_ascii_case("ON"))
                                            .unwrap_or(false)
                                    });
                                let src = json_val
                                    .get("source")
                                    .and_then(|v| v.as_str())
                                    .unwrap_or("device")
                                    .to_string();
                                (on, src)
                            } else {
                                let upper = payload_str.trim().to_uppercase();
                                (
                                    upper == "ON" || upper == "1" || upper == "TRUE",
                                    "device".to_string(),
                                )
                            };

                        let status_str = if is_on { "ON" } else { "OFF" };

                        // Cột current_state có CHECK ISJSON(...) = 1 -> luôn lưu chuỗi JSON hợp lệ
                        let state_json = if serde_json::from_str::<serde_json::Value>(&payload_str).is_ok() {
                            payload_str.clone()
                        } else {
                            serde_json::json!({ "is_on": is_on, "status": status_str }).to_string()
                        };

                        let mut conn = match state_mqtt.db_pool.get().await {
                            Ok(c) => c,
                            Err(e) => {
                                eprintln!("❌ [STATE SYNC] Không lấy được kết nối SQL: {}", e);
                                continue;
                            }
                        };

                        let mut q = tiberius::Query::new(
                            r#"
                            UPDATE d
                            SET d.is_on = @P1,
                                d.status = @P2,
                                d.is_online = 1,
                                d.current_state = @P3,
                                d.last_seen = SYSDATETIMEOFFSET()
                            OUTPUT INSERTED.id,
                                INSERTED.mqtt_topic,
                                COALESCE(INSERTED.owner_id, h.owner_id) AS owner_id
                            FROM dbo.devices d
                            LEFT JOIN dbo.rooms r ON d.room_id = r.id
                            LEFT JOIN dbo.houses h ON r.house_id = h.id
                            WHERE LOWER(
                                CASE
                                    WHEN RIGHT(RTRIM(LTRIM(d.mqtt_topic)), 1) = '/'
                                    THEN LEFT(RTRIM(LTRIM(d.mqtt_topic)), LEN(RTRIM(LTRIM(d.mqtt_topic))) - 1)
                                    ELSE RTRIM(LTRIM(d.mqtt_topic))
                                END
                            ) = LOWER(@P4)
                            "#,
                        );
                        q.bind(is_on);
                        q.bind(status_str);
                        q.bind(state_json);
                        q.bind(base_topic.clone());

                        // [FIX #1/#3] Log rõ khi SQL lỗi hoặc không khớp thiết bị nào
                        let mut matched = 0usize;
                        match q.query(&mut conn).await {
                            Ok(stream) => match stream.into_first_result().await {
                                Ok(rows) => {
                                    for row in rows {
                                        let Some(dev_id) = row.get::<Uuid, _>("id") else {
                                            continue;
                                        };
                                        matched += 1;
                                        let db_topic = row
                                            .get::<&str, _>("mqtt_topic")
                                            .filter(|t| !t.trim().is_empty())
                                            .unwrap_or(&base_topic)
                                            .to_string();
                                        let owner_id = row.get::<Uuid, _>("owner_id").map(|u| u.to_string());
                                        println!(
                                            "🔄 [STATE SYNC] {} -> {} (source: {})",
                                            db_topic, status_str, source
                                        );
                                        let ws_msg = serde_json::json!({
                                            "type": "DEVICE_UPDATE",
                                            "data": {
                                                "id": dev_id.to_string(),
                                                "owner_id": owner_id,
                                                "mqtt_topic": db_topic,
                                                "is_on": is_on,
                                                "status": status_str,
                                                "is_online": true,
                                                "source": source
                                            }
                                        });
                                        let _ = state_mqtt.tx.send(ws_msg.to_string());
                                        // Bấm nút trên thiết bị cũng là thói quen. Bỏ qua gói retain vì
                                        // đó là trạng thái cũ broker gửi lại, không phải lần bấm mới
                                        if source == "button" && !publish.retain {
                                            log_device_event(
                                                &state_mqtt.db_pool,
                                                dev_id,
                                                MANUAL_CONTROL,
                                                serde_json::json!({ "action": status_str, "source": "button" }),
                                                None,
                                            )
                                            .await;
                                        }
                                    }
                                }
                                Err(e) => eprintln!("❌ [STATE SYNC] Đọc kết quả SQL lỗi: {}", e),
                            },
                            Err(e) => eprintln!("❌ [STATE SYNC] UPDATE lỗi: {}", e),
                        }
                        if matched == 0
                            && is_allowed_chip(&publish.topic)
                            && warned_topics.len() < 500
                            && warned_topics.insert(base_topic.clone())
                        {
                            eprintln!(
                                "⚠️  [STATE SYNC] Nhận state từ '{}' nhưng KHÔNG có thiết bị nào trong dbo.devices có mqtt_topic = '{}'. \
                                 -> Sửa mqtt_topic của thiết bị cho khớp (hoặc thêm thiết bị bằng Discovery).",
                                publish.topic, base_topic
                            );
                        }
                        continue;
                    }

                    // Nhánh B: Giám sát trạng thái Online / Offline (MQTT LWT)
                    if publish.topic.ends_with("/availability") {
                        let chip_prefix =
                            format!("{}/", publish.topic.trim_end_matches("/availability"));
                        let avail_str = String::from_utf8_lossy(&publish.payload)
                            .trim()
                            .to_uppercase();
                        let is_online = avail_str == "ONLINE";

                        let mut conn = match state_mqtt.db_pool.get().await {
                            Ok(c) => c,
                            Err(e) => {
                                eprintln!("❌ [AVAILABILITY] Không lấy được kết nối SQL: {}", e);
                                continue;
                            }
                        };

                        let mut q = tiberius::Query::new(
                            r#"
                            UPDATE d
                            SET d.is_online = @P1,
                                d.last_seen = CASE WHEN @P1 = 1 THEN SYSDATETIMEOFFSET() ELSE d.last_seen END
                            OUTPUT INSERTED.id,
                                INSERTED.mqtt_topic,
                                ISNULL(INSERTED.is_on, CAST(0 AS BIT)) AS is_on,
                                COALESCE(INSERTED.owner_id, h.owner_id) AS owner_id
                            FROM dbo.devices d
                            LEFT JOIN dbo.rooms r ON d.room_id = r.id
                            LEFT JOIN dbo.houses h ON r.house_id = h.id
                            WHERE LEFT(LOWER(LTRIM(d.mqtt_topic)), LEN(@P2)) = LOWER(@P2)
                            "#,
                        );
                        q.bind(is_online);
                        q.bind(chip_prefix);

                        match q.query(&mut conn).await {
                            Ok(stream) => match stream.into_first_result().await {
                                Ok(rows) => {
                                    if !rows.is_empty() || is_allowed_chip(&publish.topic) {
                                        println!(
                                            "📡 [AVAILABILITY] {} -> {} ({} thiết bị)",
                                            publish.topic,
                                            if is_online { "ONLINE" } else { "OFFLINE" },
                                            rows.len()
                                        );
                                    }
                                    for row in rows {
                                        let Some(dev_id) = row.get::<Uuid, _>("id") else {
                                            continue;
                                        };
                                        let topic = row
                                            .get::<&str, _>("mqtt_topic")
                                            .unwrap_or("")
                                            .to_string();
                                        let is_on = row.get::<bool, _>("is_on").unwrap_or(false);
                                        let owner_id =
                                            row.get::<Uuid, _>("owner_id").map(|u| u.to_string());
                                        let ws_msg = serde_json::json!({
                                            "type": "DEVICE_UPDATE",
                                            "data": {
                                                "id": dev_id.to_string(),
                                                "owner_id": owner_id,
                                                "mqtt_topic": topic,
                                                "is_on": is_on,
                                                "status": if is_on { "ON" } else { "OFF" },
                                                "is_online": is_online,
                                                "source": "availability"
                                            }
                                        });
                                        let _ = state_mqtt.tx.send(ws_msg.to_string());
                                    }
                                }
                                Err(e) => eprintln!("❌ [AVAILABILITY] Đọc kết quả SQL lỗi: {}", e),
                            },
                            Err(e) => eprintln!("❌ [AVAILABILITY] UPDATE lỗi: {}", e),
                        }
                        continue;
                    }

                    // Nhánh 1: Thiết bị tự báo danh qua MQTT Discovery
                    if publish.topic == "smarthome/discovery" {
                        if let Ok(device_json) =
                            serde_json::from_slice::<serde_json::Value>(&publish.payload)
                        {
                            if let Some(topic) =
                                device_json.get("mqtt_topic").and_then(|v| v.as_str())
                            {
                                let mut discovered = state_mqtt.discovered_devices.write().await;
                                if discovered.len() > 500 {
                                    discovered.clear(); // chặn phình RAM
                                }
                                discovered.insert(topic.to_string(), device_json.clone());
                                println!("[DISCOVERY] Phát hiện thiết bị: {}", topic);
                            }
                        }
                        continue;
                    }

                    // Nhánh 2: Dữ liệu cảm biến môi trường (DHT22 / LDR / PIR)
                    if publish.topic.starts_with("smarthome/sensors")
                        || publish.topic.ends_with("/telemetry")
                    {
                        if let Ok(raw_json) =
                            serde_json::from_slice::<serde_json::Value>(&publish.payload)
                        {
                            let number = |name: &str, alias: &str| {
                                raw_json
                                    .get(name)
                                    .or_else(|| raw_json.get(alias))
                                    .and_then(|v| v.as_f64())
                            };
                            let reading = automation::SensorReading {
                                temperature: number("temperature", "temp"),
                                humidity: number("humidity", "hum"),
                                lux: number("lux", "light"),
                                motion: raw_json
                                    .get("motion")
                                    .or_else(|| raw_json.get("pir"))
                                    .and_then(|v| v.as_bool().or_else(|| v.as_i64().map(|n| n > 0))),
                            };
                            // Giao diện cần đủ bốn chỉ số nên điền giá trị mặc định khi thiếu
                            let temperature = reading.temperature.unwrap_or(0.0);
                            let humidity = reading.humidity.unwrap_or(0.0);
                            let lux = reading.lux.unwrap_or(450.0) as i32;
                            let motion = reading.motion.unwrap_or(false);

                       let sensor_owners = if let Some(chip_id) = extract_chip_id(&publish.topic) {
                                let owners = resolve_chip_owners(&state_mqtt.db_pool, &chip_id).await;
                                // Bỏ số liệu của chip lạ, không để ghi đè số liệu cảm biến của nhà mình
                                if owners.is_empty() && !is_allowed_chip(&publish.topic) {
                                    continue;
                                }
                                mark_chip_online(&state_mqtt, &chip_id).await;
                                owners
                            } else {
                                Vec::new()
                            };
                       let sensor_owner_uuids: Vec<Uuid> = sensor_owners
                            .iter()
                            .filter_map(|s| Uuid::parse_str(s).ok())
                            .collect();

                            let ws_msg = serde_json::json!({
                                "type": "SENSOR_UPDATE",
                                "data": {
                                    "topic": publish.topic,
                                    "owner_id": sensor_owners.first().cloned(),
                                    "owner_ids": sensor_owners,
                                    "temperature": temperature,
                                    "humidity": humidity,
                                    "lux": lux,
                                    "motion": motion
                                }
                            });
                            // Lưu cache chỉ số gần nhất để client mới/F5 nhận được ngay lập tức
                            {
                                let mut latest = state_mqtt.latest_sensor.write().await;
                                for owner in &sensor_owner_uuids {
                                    latest.insert(*owner, ws_msg.clone());
                                }
                            }

                            let _ = state_mqtt.tx.send(ws_msg.to_string());

                            // Xét luật ở luồng riêng để không chặn vòng nhận MQTT
                            {
                                let state = state_mqtt.clone();
                                let owners = sensor_owner_uuids.clone();
                                tokio::spawn(async move {
                                    automation::on_telemetry(&state, &owners, reading).await;
                                });
                            }

                            // Lưu mẫu dữ liệu cảm biến thật vào dbo.sensor_data (tối đa 1 mẫu / 30s / thiết bị)
                            let pool_sensor = state_mqtt.db_pool.clone();
                            let topic_clone = publish.topic.clone();
                            let owners_sensor = sensor_owner_uuids.clone();
                            tokio::spawn(async move {
                                let Ok(mut conn) = pool_sensor.get().await else {
                                    return;
                                };

                                let chip_prefix = extract_chip_id(&topic_clone)
                                    .map(|c| format!("smarthome/{}/%", c))
                                    .unwrap_or_else(|| topic_clone.clone());

                                let mut dev_q = tiberius::Query::new(
                                    r#"
                                    SELECT d.id, COALESCE(d.owner_id, h.owner_id) AS tenant_id
                                    FROM dbo.devices d
                                    LEFT JOIN dbo.rooms r ON d.room_id = r.id
                                    LEFT JOIN dbo.houses h ON r.house_id = h.id
                                    WHERE (
                                        LOWER(LTRIM(d.mqtt_topic)) = LOWER(LTRIM(@P1))
                                        OR LOWER(LTRIM(d.mqtt_topic)) LIKE LOWER(@P2)
                                    )
                                    AND LOWER(COALESCE(d.device_type, N'')) IN (N'sensor', N'dht22')
                                    "#,
                                );
                                dev_q.bind(&topic_clone);
                                dev_q.bind(&chip_prefix);

                                let rows = match dev_q.query(&mut conn).await {
                                    Ok(s) => s.into_first_result().await.unwrap_or_default(),
                                    Err(_) => return,
                                };

                                for r in rows {
                                    let Some(dev_id) = r.get::<Uuid, _>("id") else {
                                        continue;
                                    };
                                    if !owners_sensor.is_empty() {
                                        if let Some(tid) = r.get::<Uuid, _>("tenant_id") {
                                            if !owners_sensor.contains(&tid) {
                                                continue;
                                            }
                                        }
                                    }

                                    let mut ins = tiberius::Query::new(
                                        r#"
                                        IF NOT EXISTS (
                                            SELECT 1 FROM dbo.sensor_data
                                            WHERE device_id = @P1
                                              AND [time] > DATEADD(SECOND, -30, SYSDATETIMEOFFSET())
                                        )
                                        INSERT INTO dbo.sensor_data ([time], device_id, sensor_type, [value])
                                        VALUES (SYSDATETIMEOFFSET(), @P1, N'temperature', @P2)
                                        "#,
                                    );
                                    ins.bind(dev_id);
                                    ins.bind(temperature);
                                    let _ = ins.execute(&mut conn).await;
                                }
                            });
                        }
                    }
                }
                Ok(_) => {}
                Err(e) => {
                    // [FIX #2] Log rõ lý do rớt kết nối trước khi thử lại
                    eprintln!("❌ [MQTT] Mất kết nối Broker: {:?} -> thử lại sau 2s", e);
                    tokio::time::sleep(Duration::from_secs(2)).await;
                }
            }
        }
    });

    // 4B. Luồng đo đếm điện năng tiêu thụ mỗi 15 giây cho các thiết bị đang BẬT & ONLINE theo từng Chủ nhà
    let state_meter = state.clone();
    tokio::spawn(async move {
        let interval_secs: f64 = 15.0;
        loop {
            tokio::time::sleep(Duration::from_secs(interval_secs as u64)).await;

            let Ok(mut conn) = state_meter.db_pool.get().await else {
                continue;
            };

            let active_rows = match conn
                .query(
                    r#"
                    SELECT
                        d.id,
                        COALESCE(d.owner_id, h.owner_id) AS tenant_id,
                        COALESCE(d.device_type, N'switch') AS device_type
                    FROM dbo.devices d
                    LEFT JOIN dbo.rooms r ON d.room_id = r.id
                    LEFT JOIN dbo.houses h ON r.house_id = h.id
                    WHERE ISNULL(d.is_on, 0) = 1
                      AND ISNULL(d.is_online, 1) = 1
                      AND COALESCE(d.owner_id, h.owner_id) IS NOT NULL
                    "#,
                    &[],
                )
                .await
            {
                Ok(stream) => stream.into_first_result().await.unwrap_or_default(),
                Err(_) => continue,
            };

            for row in active_rows {
                let Some(device_id) = row.get::<uuid::Uuid, _>("id") else {
                    continue;
                };
                let Some(tenant_id) = row.get::<uuid::Uuid, _>("tenant_id") else {
                    continue;
                };
                let dtype = row
                    .get::<&str, _>("device_type")
                    .unwrap_or("switch")
                    .to_string();

                let watt: f64 = match dtype.to_lowercase().as_str() {
                    "ac" | "heater" => 1200.0,
                    "fan" => 45.0,
                    "light" => 15.0,
                    "sensor" => 2.0,
                    _ => 25.0,
                };

                // kWh tiêu thụ trong 15 giây = (Watt / 1000) * (15 / 3600)
                let kwh = (watt / 1000.0) * (interval_secs / 3600.0);
                let log_id = uuid::Uuid::new_v4();

                let mut q = tiberius::Query::new(
                    r#"
                    INSERT INTO dbo.energy_logs (id, device_id, owner_id, power_watt, kwh_consumed, kwh, [time], recorded_at)
                    VALUES (@P1, @P2, @P3, @P4, @P5, @P5, SYSDATETIMEOFFSET(), SYSDATETIMEOFFSET())
                    "#,
                );
                q.bind(log_id);
                q.bind(device_id);
                q.bind(tenant_id);
                q.bind(watt);
                q.bind(kwh);
                let _ = q.execute(&mut conn).await;
            }
        }
    });
    // 4C. Khởi chạy AI Background Worker (Phát hiện bất thường & Gợi ý thói quen)
    ai::service::start_ai_worker(state.clone()).await;
    // 4D. Chạy các luật tự động hóa theo giờ
    automation::start_scheduler(state.clone());
    // 5. Cấu hình Router và API Endpoints (Axum 0.8)
    let cors = CorsLayer::new()
        .allow_origin(Any)
        .allow_methods(Any)
        .allow_headers(Any);

    let app = Router::new()
        .route("/ws", get(ws_handler))
        .route("/api/v1/auth/login", post(controllers::auth_controller::login))
        .route("/api/v1/auth/register", post(controllers::auth_controller::register))
        .route("/api/v1/auth/me", get(controllers::auth_controller::me))
        .route("/api/v1/auth/forgot-password",post(controllers::auth_controller::forgot_password),)
        .route("/api/v1/auth/reset-password",post(controllers::auth_controller::reset_password),)
        .route("/api/v1/devices", get(controllers::device_controller::get_devices))
        .route("/api/v1/devices", post(controllers::device_controller::create_device))
        .route("/api/v1/devices/discover", get(controllers::device_controller::discover_devices))
        .route("/api/v1/devices/{id}", put(controllers::device_controller::update_device))
        .route("/api/v1/devices/{id}", delete(controllers::device_controller::delete_device))
        .route("/api/v1/devices/{id}/control", post(controllers::device_controller::control_device))
        .route("/api/v1/automations", get(controllers::automation_controller::get_automations))
        .route("/api/v1/automations", post(controllers::automation_controller::create_automation))
        .route("/api/v1/automations/{id}",axum::routing::put(controllers::automation_controller::toggle_automation).patch(controllers::automation_controller::toggle_automation).delete(controllers::automation_controller::delete_automation),)
        .route("/api/v1/automations/{id}/toggle",axum::routing::post(controllers::automation_controller::toggle_automation).put(controllers::automation_controller::toggle_automation).patch(controllers::automation_controller::toggle_automation),)
        .route("/api/v1/energy/analytics", get(controllers::energy_controller::get_analytics))
        .route("/api/v1/users", get(controllers::user_controller::get_users))
        .route("/api/v1/users", post(controllers::user_controller::create_user))
        .route("/api/v1/users/{id}", put(controllers::user_controller::update_user))
        .route("/api/v1/users/{id}", delete(controllers::user_controller::delete_user))
        .route("/api/v1/ai/alerts", get(controllers::ai_controller::get_alerts))
        .route("/api/v1/ai/simulate-anomaly", post(controllers::ai_controller::simulate_anomaly))
        .route("/api/v1/ai/suggestions", get(controllers::ai_controller::get_suggestions))
        .route("/api/v1/ai/suggestions/analyze", post(controllers::ai_controller::analyze_suggestions))
        .route("/api/v1/ai/suggestions/{id}/apply", post(controllers::ai_controller::apply_suggestion))
        .route("/api/v1/ai/suggestions/{id}/dismiss", post(controllers::ai_controller::dismiss_suggestion))
        .route("/api/v1/guests",get(controllers::guest_controller::get_guests).post(controllers::guest_controller::create_guest),)
        .route("/api/v1/guests/{id}/revoke", post(controllers::guest_controller::revoke_guest))
        .route("/api/v1/houses",get(controllers::house_controller::get_houses).post(controllers::house_controller::create_house),)
        .route("/api/v1/houses/{id}",put(controllers::house_controller::update_house).delete(controllers::house_controller::delete_house),)
        .route("/api/v1/rooms",get(controllers::room_controller::get_rooms).post(controllers::room_controller::create_room),)
        .route("/api/v1/rooms/{id}",
            put(controllers::room_controller::update_room).delete(controllers::room_controller::delete_room),)
        .layer(cors)
        .with_state(state);

    // 6. Lắng nghe trên cổng cấu hình (mặc định 3000)
    let port: u16 = std::env::var("PORT")
        .unwrap_or_else(|_| "3000".to_string())
        .parse()
        .unwrap_or(3000);
    let addr = SocketAddr::from(([0, 0, 0, 0], port));
    println!("Server đang lắng nghe tại http://{}", addr);

    let listener = tokio::net::TcpListener::bind(addr).await?;
    axum::serve(listener, app).await?;

    Ok(())
}

// ============================================================================
// WEBSOCKET
// ============================================================================

/// Người dùng của một kết nối WebSocket.
#[derive(Clone, Copy)]
struct WsUser {
    id: Uuid,
    tenant: Uuid,
}

/// Tenant = owner_id của user (Owner thì tenant chính là id của mình).
async fn resolve_ws_tenant(pool: &SqlPool, user_id: Uuid) -> Option<Uuid> {
    let mut conn = pool.get().await.ok()?;
    let mut q = tiberius::Query::new("SELECT TOP 1 owner_id FROM dbo.users WHERE id = @P1");
    q.bind(user_id);
    let row = q.query(&mut conn).await.ok()?.into_row().await.ok()??;
    Some(row.get::<Uuid, _>("owner_id").unwrap_or(user_id))
}

/// Chỉ gửi sự kiện ghi rõ thuộc hộ của người nhận. Sự kiện không ghi chủ hộ thì không gửi cho ai.
fn event_visible_to(msg: &str, tenant: Uuid) -> bool {
    let Ok(v) = serde_json::from_str::<serde_json::Value>(msg) else {
        return false;
    };
    let tenant_str = tenant.to_string();
    if let Some(owners) = v
        .get("data")
        .and_then(|d| d.get("owner_ids"))
        .and_then(|arr| arr.as_array())
    {
        if !owners.is_empty() {
            return owners
                .iter()
                .filter_map(|o| o.as_str())
                .any(|o| o.eq_ignore_ascii_case(&tenant_str));
        }
    }
    match v
        .get("data")
        .and_then(|d| d.get("owner_id"))
        .and_then(|o| o.as_str())
    {
        Some(owner) => owner.eq_ignore_ascii_case(&tenant_str),
        None => false,
    }
}

async fn ws_handler(
    ws: WebSocketUpgrade,
    Query(params): Query<HashMap<String, String>>,
    State(state): State<Arc<AppState>>,
) -> Response {
    let token = params.get("token").map_or("", |t| t.trim());
    let Some(claims) = decode_jwt(token) else {
        return (
            StatusCode::UNAUTHORIZED,
            "Thiếu token hoặc token đã hết hạn: kết nối /ws?token=<JWT>",
        )
            .into_response();
    };
    let Some(tenant) = resolve_ws_tenant(&state.db_pool, claims.sub).await else {
        return (StatusCode::UNAUTHORIZED, "Tài khoản không tồn tại").into_response();
    };
    let user = WsUser {
        id: claims.sub,
        tenant,
    };

    ws.on_upgrade(move |socket| handle_socket(socket, state, user))
}

async fn handle_socket(mut socket: WebSocket, state: Arc<AppState>, user: WsUser) {
    let mut rx = state.tx.subscribe();

    let cached_sensor = state.latest_sensor.read().await.get(&user.tenant).cloned();
    if let Some(sensor) = cached_sensor {
        let _ = socket.send(Message::Text(sensor.to_string().into())).await;
    }

    loop {
        tokio::select! {
            // Server -> Client: chỉ gửi sự kiện thuộc đúng hộ gia đình
            res = rx.recv() => {
                match res {
                    Ok(msg) => {
                        if !event_visible_to(&msg, user.tenant) {
                            continue;
                        }
                        if socket.send(Message::Text(msg.into())).await.is_err() {
                            break;
                        }
                    }
                    Err(broadcast::error::RecvError::Lagged(_)) => continue,
                    Err(_) => break,
                }
            }
            // Client -> Server
            incoming = socket.recv() => {
                match incoming {
                    Some(Ok(Message::Text(text))) => {
                        // [FIX #8] Không echo mọi text của client cho tất cả client khác.
                        let Ok(cmd_json) = serde_json::from_str::<serde_json::Value>(&text) else { continue };
                        if cmd_json.get("action").and_then(|v| v.as_str()) != Some("TOGGLE_DEVICE") {
                            continue;
                        }
                        let tenant_id = user.tenant;
                        let Some(dev_id_str) = cmd_json.get("device_id").and_then(|v| v.as_str()) else { continue };
                        let Ok(dev_uuid) = Uuid::parse_str(dev_id_str.trim()) else { continue };
                        let next_on = cmd_json.get("is_on").and_then(|v| v.as_bool()).unwrap_or(false);
                        let cmd_str = if next_on { "ON" } else { "OFF" };

                        if !matches!(can_control_device(&state.db_pool, user.id, dev_uuid).await, Ok(true)) {
                            eprintln!("⛔ [WS TOGGLE] Tài khoản không có quyền điều khiển thiết bị {}", dev_uuid);
                            continue;
                        }

                        let Ok(mut conn) = state.db_pool.get().await else { continue };
                        let mut q = tiberius::Query::new(
                            r#"
                            SELECT TOP 1 d.mqtt_topic
                            FROM dbo.devices d
                            LEFT JOIN dbo.rooms r ON d.room_id = r.id
                            LEFT JOIN dbo.houses h ON r.house_id = h.id
                            WHERE d.id = @P1 AND (d.owner_id = @P2 OR h.owner_id = @P2)
                            "#,
                        );
                        q.bind(dev_uuid);
                        q.bind(tenant_id);

                        let topic = match q.query(&mut conn).await {
                            Ok(stream) => match stream.into_row().await {
                                Ok(Some(row)) => row.get::<&str, _>("mqtt_topic").unwrap_or("").to_string(),
                                _ => {
                                    eprintln!("⛔ [WS TOGGLE] Thiết bị {} không thuộc tenant {}", dev_uuid, tenant_id);
                                    continue;
                                }
                            },
                            Err(e) => {
                                eprintln!("❌ [WS TOGGLE] SQL lỗi: {}", e);
                                continue;
                            }
                        };

                        // [FIX #3/#6] Chỉ gửi lệnh tới /control. KHÔNG ghi DB / broadcast lạc quan:
                        // trạng thái chỉ đổi khi ESP32 phản hồi /state (state ACK) -> UI luôn đúng phần cứng.
                        if !topic.trim().is_empty() {
                            let ctrl_topic = format!("{}/control", topic.trim_end_matches('/'));
                            let _ = state
                                .mqtt_client
                                .publish(&ctrl_topic, QoS::AtLeastOnce, false, cmd_str.as_bytes())
                                .await;
                            println!("📤 [WS TOGGLE] {} -> {}", ctrl_topic, cmd_str);
                            log_device_event(
                                &state.db_pool,
                                dev_uuid,
                                MANUAL_CONTROL,
                                serde_json::json!({ "action": cmd_str, "source": "app" }),
                                Some(user.id),
                            )
                            .await;
                        }
                    }
                    Some(Ok(Message::Close(_))) | Some(Err(_)) | None => break,
                    _ => {}
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn su_kien_chi_den_dung_ho() {
        let (mine, other) = (Uuid::new_v4(), Uuid::new_v4());
        let one = serde_json::json!({ "data": { "owner_id": mine } }).to_string();
        assert!(event_visible_to(&one, mine));
        assert!(!event_visible_to(&one, other));

        let many = serde_json::json!({ "data": { "owner_ids": [mine, other] } }).to_string();
        assert!(event_visible_to(&many, other));
        assert!(!event_visible_to(&many, Uuid::new_v4()));
    }

    #[test]
    fn su_kien_khong_ro_chu_thi_khong_gui() {
        let tenant = Uuid::new_v4();
        for msg in [
            r#"{"type":"SENSOR_UPDATE","data":{"owner_id":null,"owner_ids":[]}}"#,
            r#"{"type":"AI_ALERT","data":{}}"#,
            "không phải json",
        ] {
            assert!(!event_visible_to(msg, tenant), "{msg}");
        }
    }

    #[test]
    fn lay_chip_id_tu_topic() {
        assert_eq!(extract_chip_id("smarthome/ABC/telemetry").as_deref(), Some("ABC"));
        assert_eq!(extract_chip_id("smarthome/sensors/dht22"), None);
        assert_eq!(extract_chip_id("khac/ABC/telemetry"), None);
    }
}
