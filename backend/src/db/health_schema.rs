//! Bảng của phần theo dõi sức khỏe. Chỉ thêm bảng mới, không đụng dữ liệu cũ.

use crate::SqlPool;

/// Liên kết tới dbo.users không tự xóa theo: xóa tài khoản phải xóa sổ sức khỏe trước
/// (xem user_controller::delete_user), nếu không SQL Server sẽ từ chối.
const TABLES: [(&str, &str); 10] = [
    (
        "health_profiles",
        r#"
        CREATE TABLE dbo.health_profiles (
            id UNIQUEIDENTIFIER PRIMARY KEY,
            owner_id UNIQUEIDENTIFIER NOT NULL REFERENCES dbo.users(id),
            user_id UNIQUEIDENTIFIER NULL REFERENCES dbo.users(id),
            full_name NVARCHAR(100) NOT NULL,
            birth_date DATE NOT NULL,
            sex NVARCHAR(10) NULL,
            height_cm FLOAT NULL,
            conditions NVARCHAR(1000) NULL,
            emergency_name NVARCHAR(100) NULL,
            emergency_phone NVARCHAR(30) NULL,
            created_at DATETIMEOFFSET NOT NULL DEFAULT SYSDATETIMEOFFSET()
        );
        CREATE INDEX idx_health_profiles_owner ON dbo.health_profiles(owner_id);
        CREATE UNIQUE INDEX ux_health_profiles_user ON dbo.health_profiles(user_id) WHERE user_id IS NOT NULL;
        "#,
    ),
    (
        "health_viewers",
        r#"
        CREATE TABLE dbo.health_viewers (
            profile_id UNIQUEIDENTIFIER NOT NULL REFERENCES dbo.health_profiles(id) ON DELETE CASCADE,
            user_id UNIQUEIDENTIFIER NOT NULL REFERENCES dbo.users(id),
            can_edit BIT NOT NULL DEFAULT 0,
            PRIMARY KEY (profile_id, user_id)
        );
        "#,
    ),
    (
        "health_readings",
        r#"
        CREATE TABLE dbo.health_readings (
            id UNIQUEIDENTIFIER PRIMARY KEY,
            profile_id UNIQUEIDENTIFIER NOT NULL REFERENCES dbo.health_profiles(id) ON DELETE CASCADE,
            kind NVARCHAR(30) NOT NULL,
            [value] FLOAT NOT NULL,
            value2 FLOAT NULL,
            note NVARCHAR(300) NULL,
            source NVARCHAR(20) NOT NULL DEFAULT N'manual',
            measured_at DATETIMEOFFSET NOT NULL,
            created_by UNIQUEIDENTIFIER NULL,
            created_at DATETIMEOFFSET NOT NULL DEFAULT SYSDATETIMEOFFSET()
        );
        CREATE INDEX idx_health_readings_profile ON dbo.health_readings(profile_id, kind, measured_at DESC);
        "#,
    ),
    (
        "health_thresholds",
        r#"
        CREATE TABLE dbo.health_thresholds (
            profile_id UNIQUEIDENTIFIER NOT NULL REFERENCES dbo.health_profiles(id) ON DELETE CASCADE,
            kind NVARCHAR(30) NOT NULL,
            urgent_low FLOAT NULL,
            notice_low FLOAT NULL,
            notice_high FLOAT NULL,
            urgent_high FLOAT NULL,
            notice_high2 FLOAT NULL,
            urgent_high2 FLOAT NULL,
            PRIMARY KEY (profile_id, kind)
        );
        "#,
    ),
    (
        "health_alerts",
        r#"
        CREATE TABLE dbo.health_alerts (
            id UNIQUEIDENTIFIER PRIMARY KEY,
            profile_id UNIQUEIDENTIFIER NOT NULL REFERENCES dbo.health_profiles(id) ON DELETE CASCADE,
            kind NVARCHAR(30) NOT NULL,
            severity NVARCHAR(10) NOT NULL,
            message NVARCHAR(500) NOT NULL,
            created_at DATETIMEOFFSET NOT NULL DEFAULT SYSDATETIMEOFFSET(),
            acked_by UNIQUEIDENTIFIER NULL,
            acked_at DATETIMEOFFSET NULL
        );
        CREATE INDEX idx_health_alerts_profile ON dbo.health_alerts(profile_id, created_at DESC);
        "#,
    ),
    // times: "07:00,19:00". days: bit 0 là thứ Hai, bit 6 là Chủ nhật.
    (
        "medications",
        r#"
        CREATE TABLE dbo.medications (
            id UNIQUEIDENTIFIER PRIMARY KEY,
            profile_id UNIQUEIDENTIFIER NOT NULL REFERENCES dbo.health_profiles(id) ON DELETE CASCADE,
            name NVARCHAR(100) NOT NULL,
            dose NVARCHAR(100) NULL,
            note NVARCHAR(300) NULL,
            times NVARCHAR(60) NOT NULL,
            days INT NOT NULL,
            light_device_id UNIQUEIDENTIFIER NULL,
            is_active BIT NOT NULL DEFAULT 1,
            updated_at DATETIMEOFFSET NOT NULL DEFAULT SYSDATETIMEOFFSET()
        );
        CREATE INDEX idx_medications_profile ON dbo.medications(profile_id);
        "#,
    ),
    (
        "medication_logs",
        r#"
        CREATE TABLE dbo.medication_logs (
            medication_id UNIQUEIDENTIFIER NOT NULL REFERENCES dbo.medications(id) ON DELETE CASCADE,
            due_at DATETIMEOFFSET NOT NULL,
            status NVARCHAR(10) NOT NULL DEFAULT N'pending',
            alerted BIT NOT NULL DEFAULT 0,
            marked_by UNIQUEIDENTIFIER NULL,
            marked_at DATETIMEOFFSET NULL,
            PRIMARY KEY (medication_id, due_at)
        );
        "#,
    ),
    (
        "health_documents",
        r#"
        CREATE TABLE dbo.health_documents (
            id UNIQUEIDENTIFIER PRIMARY KEY,
            profile_id UNIQUEIDENTIFIER NOT NULL REFERENCES dbo.health_profiles(id) ON DELETE CASCADE,
            examined_on DATE NOT NULL,
            place NVARCHAR(200) NULL,
            conclusion NVARCHAR(2000) NULL,
            image VARBINARY(MAX) NOT NULL,
            image_type NVARCHAR(20) NOT NULL,
            created_by UNIQUEIDENTIFIER NULL,
            created_at DATETIMEOFFSET NOT NULL DEFAULT SYSDATETIMEOFFSET()
        );
        CREATE INDEX idx_health_documents_profile ON dbo.health_documents(profile_id, examined_on DESC);
        "#,
    ),
    // reminded: đã nhắc trước ngày hẹn. due_time trống khi giấy hẹn chỉ ghi ngày.
    (
        "health_appointments",
        r#"
        CREATE TABLE dbo.health_appointments (
            id UNIQUEIDENTIFIER PRIMARY KEY,
            profile_id UNIQUEIDENTIFIER NOT NULL REFERENCES dbo.health_profiles(id) ON DELETE CASCADE,
            due_on DATE NOT NULL,
            due_time TIME(0) NULL,
            place NVARCHAR(200) NULL,
            note NVARCHAR(300) NULL,
            done BIT NOT NULL DEFAULT 0,
            reminded BIT NOT NULL DEFAULT 0,
            created_by UNIQUEIDENTIFIER NULL,
            created_at DATETIMEOFFSET NOT NULL DEFAULT SYSDATETIMEOFFSET()
        );
        CREATE INDEX idx_health_appointments_profile ON dbo.health_appointments(profile_id, due_on);
        "#,
    ),
    // active_from, active_to: phút tính từ 0 giờ. *_reported: đã báo và chưa trở lại bình thường.
    (
        "health_care",
        r#"
        CREATE TABLE dbo.health_care (
            profile_id UNIQUEIDENTIFIER PRIMARY KEY REFERENCES dbo.health_profiles(id) ON DELETE CASCADE,
            chip_id NVARCHAR(100) NOT NULL,
            motion_enabled BIT NOT NULL,
            motion_hours FLOAT NOT NULL,
            active_from INT NOT NULL,
            active_to INT NOT NULL,
            climate_enabled BIT NOT NULL,
            max_temperature FLOAT NOT NULL,
            max_humidity FLOAT NOT NULL,
            still_reported BIT NOT NULL DEFAULT 0,
            offline_reported BIT NOT NULL DEFAULT 0,
            hot_reported BIT NOT NULL DEFAULT 0,
            humid_reported BIT NOT NULL DEFAULT 0,
            updated_at DATETIMEOFFSET NOT NULL DEFAULT SYSDATETIMEOFFSET()
        );
        "#,
    ),
];

pub async fn ensure_health_schema(pool: &SqlPool) {
    let mut conn = match pool.get().await {
        Ok(c) => c,
        Err(e) => {
            eprintln!("❌ [HEALTH] Không tạo được bảng sức khỏe: {}", e);
            return;
        }
    };
    for (name, ddl) in TABLES {
        let sql = format!("IF OBJECT_ID(N'dbo.{name}', N'U') IS NULL BEGIN {ddl} END");
        if let Err(e) = conn.execute(sql, &[]).await {
            eprintln!("❌ [HEALTH] Không tạo được bảng {}: {}", name, e);
        }
    }
    // Không đặt khóa ngoại: SQL Server không cho hai đường xóa dây chuyền tới cùng một bảng
    // stock trống là không theo dõi số viên. used: số viên thật sự đã trừ, để hoàn tác cộng lại đúng.
    for (table, column, kind) in [
        ("health_readings", "document_id", "UNIQUEIDENTIFIER NULL"),
        ("medications", "stock", "FLOAT NULL"),
        ("medications", "per_dose", "FLOAT NOT NULL DEFAULT 1"),
        ("medications", "low_reported", "BIT NOT NULL DEFAULT 0"),
        ("medication_logs", "used", "FLOAT NULL"),
    ] {
        let sql = format!(
            "IF COL_LENGTH(N'dbo.{table}', N'{column}') IS NULL ALTER TABLE dbo.{table} ADD {column} {kind}"
        );
        if let Err(e) = conn.execute(sql, &[]).await {
            eprintln!("❌ [HEALTH] Không thêm được cột {}.{}: {}", table, column, e);
        }
    }
}
