//! Ai được xem sổ sức khỏe của ai. Mọi API và thông báo sức khỏe đều phải đi qua file này.
//!
//! - Hồ sơ gắn với tài khoản: chỉ chính người đó có toàn quyền, Chủ nhà cũng không tự động xem được.
//! - Hồ sơ không có tài khoản (ông bà, trẻ nhỏ): Chủ nhà và Admin quản lý.
//! - Người khác chỉ xem hoặc nhập giúp khi được chia sẻ. Khách không bao giờ được.

use tiberius::Query;
use uuid::Uuid;

use crate::SqlPool;

#[derive(Debug, Clone, Copy, PartialEq, Eq, PartialOrd, Ord)]
pub enum Access {
    View = 1,
    Edit = 2,
    Manage = 3,
}

impl Access {
    pub fn from_level(level: i32) -> Option<Access> {
        match level {
            1 => Some(Access::View),
            2 => Some(Access::Edit),
            3 => Some(Access::Manage),
            _ => None,
        }
    }

    pub fn key(self) -> &'static str {
        match self {
            Access::View => "view",
            Access::Edit => "edit",
            Access::Manage => "manage",
        }
    }
}

/// CTE `access(profile_id, user_id, level)`: mọi cặp hồ sơ - người dùng có quyền.
/// Đây là nơi duy nhất định nghĩa quyền; câu truy vấn nào cần quyền thì nối vào nó.
pub const ACCESS_CTE: &str = r#"
    WITH access AS (
        SELECT p.id AS profile_id, u.id AS user_id,
               CASE WHEN p.user_id = u.id THEN 3
                    WHEN p.user_id IS NULL AND role.name IN (N'owner', N'admin') THEN 3
                    WHEN v.can_edit = 1 THEN 2
                    ELSE 1 END AS level
        FROM dbo.health_profiles p
        INNER JOIN dbo.users u ON COALESCE(u.owner_id, u.id) = p.owner_id
        LEFT JOIN dbo.roles r ON u.role_id = r.id
        CROSS APPLY (SELECT LOWER(COALESCE(NULLIF(TRIM(r.name), N''), u.role)) AS name) role
        LEFT JOIN dbo.health_viewers v ON v.profile_id = p.id AND v.user_id = u.id
        WHERE ISNULL(u.is_active, 1) = 1
          AND role.name <> N'guest'
          AND (p.user_id = u.id
               OR (p.user_id IS NULL AND role.name IN (N'owner', N'admin'))
               OR v.user_id IS NOT NULL)
    )
"#;

/// Quyền của một người với một hồ sơ. None là không được biết hồ sơ này tồn tại.
pub async fn access_of(
    pool: &SqlPool,
    user_id: Uuid,
    profile_id: Uuid,
) -> Result<Option<Access>, String> {
    let mut conn = pool.get().await.map_err(|e| e.to_string())?;
    let mut q = Query::new(format!(
        "{ACCESS_CTE} SELECT level FROM access WHERE user_id = @P1 AND profile_id = @P2"
    ));
    q.bind(user_id);
    q.bind(profile_id);
    let row = q
        .query(&mut conn)
        .await
        .map_err(|e| e.to_string())?
        .into_row()
        .await
        .map_err(|e| e.to_string())?;
    Ok(row.and_then(|r| Access::from_level(r.get::<i32, _>("level").unwrap_or(0))))
}

/// Những người được nhận thông báo về hồ sơ này, dùng cho `data.user_ids` của WebSocket.
pub async fn viewers_of(pool: &SqlPool, profile_id: Uuid) -> Vec<Uuid> {
    let Ok(mut conn) = pool.get().await else {
        return Vec::new();
    };
    let mut q = Query::new(format!(
        "{ACCESS_CTE} SELECT user_id FROM access WHERE profile_id = @P1"
    ));
    q.bind(profile_id);
    let users = match q.query(&mut conn).await {
        Ok(stream) => stream
            .into_first_result()
            .await
            .unwrap_or_default()
            .iter()
            .filter_map(|r| r.get::<Uuid, _>("user_id"))
            .collect(),
        Err(e) => {
            eprintln!("❌ [HEALTH] Không đọc được người nhận thông báo: {}", e);
            Vec::new()
        }
    };
    users
}
