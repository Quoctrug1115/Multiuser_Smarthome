use argon2::{
    password_hash::{phc::PasswordHash, PasswordHasher, PasswordVerifier},
    Argon2,
};
use axum::{
    extract::FromRequestParts,
    http::{header, request::Parts, StatusCode},
};
use jsonwebtoken::{decode, encode, DecodingKey, EncodingKey, Header, Validation};
use uuid::Uuid;

use crate::models::user::Claims;

fn jwt_secret() -> Vec<u8> {
    std::env::var("JWT_SECRET")
        .unwrap_or_else(|_| "SMARTHOME_RUST_AXUM_SECRET_KEY".to_string())
        .into_bytes()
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

    let secret = jwt_secret();
    encode(
        &Header::default(),
        &claims,
        &EncodingKey::from_secret(&secret),
    )
    .map_err(|e| e.to_string())
}

/// Giải mã JWT. None nếu token sai chữ ký hoặc đã hết hạn.
pub fn decode_jwt(token: &str) -> Option<Claims> {
    decode::<Claims>(
        token,
        &DecodingKey::from_secret(&jwt_secret()),
        &Validation::default(),
    )
    .ok()
    .map(|data| data.claims)
}

impl<S> FromRequestParts<S> for Claims
where
    S: Send + Sync,
{
    type Rejection = (StatusCode, &'static str);

    async fn from_request_parts(parts: &mut Parts, _state: &S) -> Result<Self, Self::Rejection> {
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

        decode_jwt(token).ok_or((StatusCode::UNAUTHORIZED, "Token is invalid or expired"))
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
    fn token_dung_doc_duoc_token_sua_bi_tu_choi() {
        let user = Uuid::new_v4();
        let token = create_jwt(user, Uuid::new_v4(), "a@b.vn", "Owner").unwrap();
        assert_eq!(decode_jwt(&token).unwrap().sub, user);

        let (body, signature) = token.rsplit_once('.').unwrap();
        let fake = format!("{}.{}", body, signature.chars().rev().collect::<String>());
        assert!(decode_jwt(&fake).is_none());
        assert!(decode_jwt("").is_none());
    }
}
