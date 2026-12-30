use argon2::{
    password_hash::{phc::PasswordHash, PasswordHasher, PasswordVerifier},
    Argon2,
};
use axum::{
    extract::FromRequestParts,
    http::{header, request::Parts, StatusCode},
};
use jsonwebtoken::{decode, encode, DecodingKey, EncodingKey, Header, Validation};
use std::sync::{Arc, OnceLock};
use uuid::Uuid;

use crate::models::user::Claims;
use crate::services::session::active_role;
use crate::AppState;

static JWT_SECRET: OnceLock<Vec<u8>> = OnceLock::new();

/// Đọc khóa ký token từ môi trường, gọi một lần khi khởi động.
/// Không có khóa mặc định: ai biết khóa đều tự tạo được token của người khác.
pub fn init_jwt_secret() -> Result<(), String> {
    let secret = require_secret(std::env::var("JWT_SECRET").ok())?;
    JWT_SECRET.get_or_init(|| secret);
    Ok(())
}

fn require_secret(value: Option<String>) -> Result<Vec<u8>, String> {
    value
        .filter(|s| !s.trim().is_empty())
        .map(String::into_bytes)
        .ok_or_else(|| {
            "Thiếu khóa đăng nhập: hãy thêm dòng JWT_SECRET=... vào backend/.env".to_string()
        })
}

pub fn hash_password(password: &str) -> Result<String, String> {
    Argon2::default()
        .hash_password(password.as_bytes())
        .map(|h| h.to_string())
        .map_err(|e| e.to_string())
}

pub fn verify_password(password: &str, hash: &str) -> bool {
    let parsed_hash = match PasswordHash::new(hash) {
        Ok(h) => h,
        Err(_) => return false,
    };
    Argon2::default()
        .verify_password(password.as_bytes(), &parsed_hash)
        .is_ok()
}

pub fn create_jwt(
    user_id: Uuid,
    session_id: Uuid,
    email: &str,
    role_name: &str,
) -> Result<String, String> {
    let expiration = chrono::Utc::now()
        .checked_add_signed(chrono::Duration::days(7))
        .expect("Valid timestamp")
        .timestamp() as usize;

    let claims = Claims {
        sub: user_id,
        session_id,
        email: email.to_string(),
        role_name: role_name.to_string(),
        exp: expiration,
    };

    let secret = JWT_SECRET.get().ok_or("Chưa nạp JWT_SECRET")?;
    encode(
        &Header::default(),
        &claims,
        &EncodingKey::from_secret(secret),
    )
    .map_err(|e| e.to_string())
}

/// Giải mã JWT. None nếu token sai chữ ký hoặc đã hết hạn.
pub fn decode_jwt(token: &str) -> Option<Claims> {
    decode::<Claims>(
        token,
        &DecodingKey::from_secret(JWT_SECRET.get()?),
        &Validation::default(),
    )
    .ok()
    .map(|data| data.claims)
}

/// Token đúng chữ ký vẫn bị từ chối khi đã đăng xuất, đổi mật khẩu, bị khóa hoặc bị xóa tài khoản.
impl FromRequestParts<Arc<AppState>> for Claims {
    type Rejection = (StatusCode, &'static str);

    async fn from_request_parts(
        parts: &mut Parts,
        state: &Arc<AppState>,
    ) -> Result<Self, Self::Rejection> {
        let auth_header = parts
            .headers
            .get(header::AUTHORIZATION)
            .and_then(|value| value.to_str().ok())
            .ok_or((StatusCode::UNAUTHORIZED, "Missing Authorization Header"))?;

        let token = auth_header
            .strip_prefix("Bearer ")
            .map(str::trim)
            .filter(|t| !t.is_empty())
            .ok_or((StatusCode::UNAUTHORIZED, "Invalid Bearer Token"))?;

        const EXPIRED: (StatusCode, &str) =
            (StatusCode::UNAUTHORIZED, "Token is invalid or expired");
        let mut claims = decode_jwt(token).ok_or(EXPIRED)?;
        match active_role(&state.db_pool, &claims).await {
            Ok(Some(role)) => {
                // Vai trò có thể đã đổi sau khi cấp token
                claims.role_name = role;
                Ok(claims)
            }
            Ok(None) => Err(EXPIRED),
            // Lỗi CSDL không phải hết phiên, để app không đăng xuất người dùng
            Err(e) => {
                eprintln!("❌ [AUTH] Không kiểm tra được phiên: {}", e);
                Err((StatusCode::SERVICE_UNAVAILABLE, "Database is unavailable"))
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn mat_khau_bam_va_kiem_tra() {
        let hash = hash_password("matkhau123").unwrap();
        assert_ne!(hash, "matkhau123");
        assert!(verify_password("matkhau123", &hash));
        assert!(!verify_password("matkhau124", &hash));
        assert!(!verify_password("matkhau123", "chuỗi hỏng"));
    }

    #[test]
    fn khoa_jwt_phai_lay_tu_moi_truong() {
        assert!(require_secret(None).is_err());
        assert!(require_secret(Some("  ".into())).is_err());
        assert_eq!(require_secret(Some("khoa rieng".into())).unwrap(), b"khoa rieng");
    }

    #[test]
    fn token_dung_doc_duoc_token_sua_bi_tu_choi() {
        JWT_SECRET.get_or_init(|| b"khoa-chi-dung-khi-test".to_vec());
        let user = Uuid::new_v4();
        let token = create_jwt(user, Uuid::new_v4(), "a@b.vn", "Owner").unwrap();
        assert_eq!(decode_jwt(&token).unwrap().sub, user);

        let (body, signature) = token.rsplit_once('.').unwrap();
        let fake = format!("{}.{}", body, signature.chars().rev().collect::<String>());
        assert!(decode_jwt(&fake).is_none());
        assert!(decode_jwt("").is_none());
    }
}
