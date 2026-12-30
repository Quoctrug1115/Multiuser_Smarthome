//! Phiên đăng nhập trong dbo.user_sessions. Token chỉ dùng được khi phiên của nó còn đây.

use tiberius::Query;
use uuid::Uuid;

use crate::models::user::Claims;
use crate::SqlPool;

type SqlResult<T> = Result<T, String>;

/// Mở phiên mới 7 ngày và dọn các phiên đã hết hạn của người này.
pub async fn create_session(pool: &SqlPool, user_id: Uuid) -> SqlResult<Uuid> {
    let mut conn = pool.get().await.map_err(|e| e.to_string())?;
    let session_id = Uuid::new_v4();
    let mut q = Query::new(
        r#"
        DELETE FROM dbo.user_sessions WHERE user_id = @P2 AND expires_at <= SYSDATETIMEOFFSET();
        INSERT INTO dbo.user_sessions (id, user_id, token_hash, expires_at, created_at)
        VALUES (@P1, @P2, @P3, DATEADD(DAY, 7, SYSDATETIMEOFFSET()), SYSDATETIMEOFFSET());
        "#,
    );
    q.bind(session_id);
    q.bind(user_id);
    q.bind(session_id.to_string());
    q.execute(&mut conn).await.map_err(|e| e.to_string())?;
    Ok(session_id)
}

pub async fn delete_session(pool: &SqlPool, session_id: Uuid) -> SqlResult<()> {
    let mut conn = pool.get().await.map_err(|e| e.to_string())?;
    // Đăng xuất thì điện thoại này cũng thôi nhận thông báo của tài khoản đó
    let mut q = Query::new(
        "DELETE FROM dbo.push_tokens WHERE session_id = @P1; DELETE FROM dbo.user_sessions WHERE id = @P1;",
    );
    q.bind(session_id);
    q.execute(&mut conn).await.map_err(|e| e.to_string())?;
    Ok(())
}

/// Vai trò hiện tại nếu phiên còn hạn và tài khoản đang hoạt động. None là phải đăng nhập lại.
pub async fn active_role(pool: &SqlPool, claims: &Claims) -> SqlResult<Option<String>> {
    let mut conn = pool.get().await.map_err(|e| e.to_string())?;
    let mut q = Query::new(
        r#"
        SELECT TOP 1 COALESCE(NULLIF(TRIM(r.name), N''), NULLIF(TRIM(u.role), N''), N'Member') AS role_name
        FROM dbo.user_sessions s
        INNER JOIN dbo.users u ON u.id = s.user_id
        LEFT JOIN dbo.roles r ON u.role_id = r.id
        WHERE s.id = @P1
          AND s.user_id = @P2
          AND s.expires_at > SYSDATETIMEOFFSET()
          AND ISNULL(u.is_active, 1) = 1
        "#,
    );
    q.bind(claims.session_id);
    q.bind(claims.sub);
    let row = q
        .query(&mut conn)
        .await
        .map_err(|e| e.to_string())?
        .into_row()
        .await
        .map_err(|e| e.to_string())?;
    Ok(row.map(|r| r.get::<&str, _>("role_name").unwrap_or("Member").to_string()))
}
