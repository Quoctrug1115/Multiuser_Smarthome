//! Bổ sung bảng và cột còn thiếu khi khởi động.

use crate::SqlPool;

/// Đảm bảo bảng dbo.energy_logs và các cột multi-tenant / trạng thái thiết bị luôn sẵn sàng.
pub async fn ensure_schema(pool: &SqlPool) {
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
}
