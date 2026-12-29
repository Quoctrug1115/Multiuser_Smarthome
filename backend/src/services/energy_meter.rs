//! Đo đếm điện năng tiêu thụ mỗi 15 giây cho các thiết bị đang BẬT & ONLINE theo từng Chủ nhà.

use std::sync::Arc;
use std::time::Duration;

use crate::AppState;

pub fn start(state: Arc<AppState>) {
    tokio::spawn(async move {
        let interval_secs: f64 = 15.0;
        loop {
            tokio::time::sleep(Duration::from_secs(interval_secs as u64)).await;

            let Ok(mut conn) = state.db_pool.get().await else {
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
}
