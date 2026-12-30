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
            // press_id: mã một lần bấm nút do ESP32 tạo, để gói gửi lặp lại không thành hai việc
            r#"
            IF OBJECT_ID(N'dbo.sos_events', N'U') IS NULL
            BEGIN
                CREATE TABLE dbo.sos_events (
                    id UNIQUEIDENTIFIER PRIMARY KEY,
                    owner_id UNIQUEIDENTIFIER NOT NULL REFERENCES dbo.users(id) ON DELETE CASCADE,
                    chip_id NVARCHAR(100) NOT NULL,
                    press_id NVARCHAR(40) NOT NULL,
                    created_at DATETIMEOFFSET NOT NULL DEFAULT SYSDATETIMEOFFSET(),
                    handled_by UNIQUEIDENTIFIER NULL,
                    handled_at DATETIMEOFFSET NULL
                );
                CREATE INDEX idx_sos_events_owner ON dbo.sos_events(owner_id, created_at DESC);
            END
            "#,
            // Không gắn với hạn của phiên: hết phiên vẫn phải nhận được SOS cho tới khi đăng xuất
            r#"
            IF OBJECT_ID(N'dbo.push_tokens', N'U') IS NULL
            BEGIN
                CREATE TABLE dbo.push_tokens (
                    token NVARCHAR(400) PRIMARY KEY,
                    user_id UNIQUEIDENTIFIER NOT NULL REFERENCES dbo.users(id) ON DELETE CASCADE,
                    session_id UNIQUEIDENTIFIER NOT NULL,
                    created_at DATETIMEOFFSET NOT NULL DEFAULT SYSDATETIMEOFFSET()
                );
                CREATE INDEX idx_push_tokens_user ON dbo.push_tokens(user_id);
            END
            "#,
            "IF COL_LENGTH(N'dbo.energy_logs', N'owner_id') IS NULL ALTER TABLE dbo.energy_logs ADD owner_id UNIQUEIDENTIFIER NULL",
            "IF COL_LENGTH(N'dbo.energy_logs', N'power_watt') IS NULL ALTER TABLE dbo.energy_logs ADD power_watt FLOAT NOT NULL DEFAULT 0",
            "IF COL_LENGTH(N'dbo.energy_logs', N'kwh_consumed') IS NULL ALTER TABLE dbo.energy_logs ADD kwh_consumed FLOAT NOT NULL DEFAULT 0",
            "IF COL_LENGTH(N'dbo.energy_logs', N'kwh') IS NULL ALTER TABLE dbo.energy_logs ADD kwh FLOAT NOT NULL DEFAULT 0",
            "IF COL_LENGTH(N'dbo.energy_logs', N'time') IS NULL ALTER TABLE dbo.energy_logs ADD [time] DATETIMEOFFSET NOT NULL DEFAULT SYSDATETIMEOFFSET()",
            "IF COL_LENGTH(N'dbo.energy_logs', N'recorded_at') IS NULL ALTER TABLE dbo.energy_logs ADD recorded_at DATETIMEOFFSET NOT NULL DEFAULT SYSDATETIMEOFFSET()",
            "IF COL_LENGTH(N'dbo.device_logs', N'user_id') IS NULL ALTER TABLE dbo.device_logs ADD user_id UNIQUEIDENTIFIER NULL",
            "IF COL_LENGTH(N'dbo.device_logs', N'owner_id') IS NULL ALTER TABLE dbo.device_logs ADD owner_id UNIQUEIDENTIFIER NULL",
            "IF INDEXPROPERTY(OBJECT_ID(N'dbo.device_logs'), N'IX_device_logs_owner_created', 'IndexID') IS NULL CREATE INDEX IX_device_logs_owner_created ON dbo.device_logs (owner_id, created_at DESC)",
            // Trống là chưa nhập, khi đó tính theo mức thường gặp của loại thiết bị
            "IF COL_LENGTH(N'dbo.devices', N'rated_watt') IS NULL ALTER TABLE dbo.devices ADD rated_watt FLOAT NULL",
            // reported_month, reported_level: mức hạn mức đã báo gần nhất, để mỗi mức chỉ báo một lần
            r#"
            IF OBJECT_ID(N'dbo.energy_settings', N'U') IS NULL
            BEGIN
                CREATE TABLE dbo.energy_settings (
                    owner_id UNIQUEIDENTIFIER PRIMARY KEY REFERENCES dbo.users(id) ON DELETE CASCADE,
                    unit_price FLOAT NOT NULL,
                    monthly_limit FLOAT NULL,
                    reported_month CHAR(7) NULL,
                    reported_level INT NOT NULL DEFAULT 0
                );
            END
            "#,
            // lights: mảng JSON mã đèn; lights_from, lights_to: phút tính từ 0 giờ Việt Nam
            r#"
            IF OBJECT_ID(N'dbo.away_mode', N'U') IS NULL
            BEGIN
                CREATE TABLE dbo.away_mode (
                    owner_id UNIQUEIDENTIFIER PRIMARY KEY REFERENCES dbo.users(id) ON DELETE CASCADE,
                    is_on BIT NOT NULL DEFAULT 0,
                    started_at DATETIMEOFFSET NULL,
                    started_by UNIQUEIDENTIFIER NULL,
                    lights NVARCHAR(MAX) NOT NULL DEFAULT N'[]',
                    lights_from INT NOT NULL,
                    lights_to INT NOT NULL,
                    scene_id UNIQUEIDENTIFIER NULL
                );
            END
            "#,
            "IF COL_LENGTH(N'dbo.devices', N'is_online') IS NULL ALTER TABLE dbo.devices ADD is_online BIT NOT NULL DEFAULT 1",
            "IF COL_LENGTH(N'dbo.devices', N'current_state') IS NULL ALTER TABLE dbo.devices ADD current_state NVARCHAR(MAX) NULL",
            "IF COL_LENGTH(N'dbo.devices', N'last_seen') IS NULL ALTER TABLE dbo.devices ADD last_seen DATETIMEOFFSET NULL",
            "IF OBJECT_ID(N'dbo.automations', N'U') IS NOT NULL AND COL_LENGTH(N'dbo.automations', N'enabled') IS NULL ALTER TABLE dbo.automations ADD enabled BIT NOT NULL DEFAULT 1",
            "IF OBJECT_ID(N'dbo.automations', N'U') IS NOT NULL AND COL_LENGTH(N'dbo.automations', N'is_active') IS NOT NULL UPDATE dbo.automations SET enabled = ISNULL(is_active, 1)",
        ];

        for q in init_queries {
            if let Err(e) = conn.execute(q, &[]).await {
                eprintln!("❌ [SCHEMA] Không bổ sung được cấu trúc bảng: {}", e);
            }
        }
    }
}
