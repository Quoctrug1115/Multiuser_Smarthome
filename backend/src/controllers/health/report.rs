//! Báo cáo sức khỏe của một người trong một khoảng thời gian, để in ra mang đi khám.

use axum::{
    extract::{Path, Query as UrlQuery, State},
    response::IntoResponse,
    Json,
};
use chrono::{DateTime, Duration, NaiveDate, Utc};
use serde::Deserialize;
use serde_json::{json, Value};
use std::sync::Arc;
use tiberius::Query;
use uuid::Uuid;

use super::thresholds::{birth_date, effective, load_custom};
use super::{documents, require, ApiError, ApiResult};
use crate::automation::vietnam_now;
use crate::models::user::Claims;
use crate::services::health_access::Access;
use crate::services::health_rules::{age_on, Kind, Level, Limits};
use crate::services::medication::{Schedule, GRACE_MINUTES};
use crate::AppState;

#[derive(Deserialize)]
pub struct Params {
    days: Option<i64>,
}

struct Point {
    at: DateTime<Utc>,
    value: f64,
    value2: Option<f64>,
    source: String,
}

fn stats(values: &[f64]) -> Option<Value> {
    if values.is_empty() {
        return None;
    }
    let sum: f64 = values.iter().sum();
    Some(json!({
        "min": values.iter().copied().fold(f64::INFINITY, f64::min),
        "max": values.iter().copied().fold(f64::NEG_INFINITY, f64::max),
        "avg": (sum / values.len() as f64 * 10.0).round() / 10.0,
    }))
}

fn kind_section(kind: Kind, points: &[Point], limits: Option<Limits>) -> Value {
    let limits = limits.filter(|l| !l.is_empty());
    let level = |p: &Point| limits.map(|l| l.level(p.value, p.value2));
    let count = |wanted: Level| points.iter().filter(|p| level(p) == Some(wanted)).count();
    let first: Vec<f64> = points.iter().map(|p| p.value).collect();
    let second: Vec<f64> = points.iter().filter_map(|p| p.value2).collect();
    json!({
        "kind": kind.key(),
        "limits": limits,
        "stats": stats(&first),
        "stats2": stats(&second),
        "notice": count(Level::Notice),
        "urgent": count(Level::Urgent),
        "readings": points.iter().map(|p| json!({
            "measured_at": p.at.to_rfc3339(),
            "value": p.value,
            "value2": p.value2,
            "source": p.source,
            "level": level(p),
        })).collect::<Vec<_>>(),
    })
}

// GET /api/v1/health/profiles/{id}/report?days=30
/// Ai xem được hồ sơ thì xem được báo cáo. Số giả lập không bao giờ nằm trong báo cáo.
pub async fn get(
    claims: Claims,
    Path(id): Path<String>,
    UrlQuery(params): UrlQuery<Params>,
    State(state): State<Arc<AppState>>,
) -> ApiResult {
    let id = require(&state, &claims, &id, Access::View).await?;
    let birth = birth_date(&state.db_pool, id).await?;
    let custom = load_custom(&state.db_pool, &[id]).await?;
    let to = Utc::now();
    let from = to - Duration::days(params.days.unwrap_or(30).clamp(1, 366));

    let mut conn = state.db_pool.get().await?;
    let mut q = Query::new(
        "SELECT full_name, birth_date, sex, height_cm, conditions FROM dbo.health_profiles WHERE id = @P1",
    );
    q.bind(id);
    let profile = q.query(&mut conn).await?.into_row().await?.ok_or_else(ApiError::not_found)?;

    let mut q = Query::new(
        r#"
        SELECT TOP 5000 kind, [value], value2, source, measured_at FROM dbo.health_readings
        WHERE profile_id = @P1 AND measured_at >= @P2 AND source <> N'simulated'
        ORDER BY measured_at DESC
        "#,
    );
    q.bind(id);
    q.bind(from);
    let readings = q.query(&mut conn).await?.into_first_result().await?;

    // Lần uống vừa tới giờ thì chưa tính là quên
    let mut q = Query::new(
        r#"
        SELECT m.id, m.name, m.dose, m.note, m.times, m.days, m.is_active,
               COUNT(l.due_at) AS due,
               COUNT(CASE WHEN l.status = N'taken' THEN 1 END) AS taken,
               COUNT(CASE WHEN l.status = N'skipped' THEN 1 END) AS skipped
        FROM dbo.medications m
        LEFT JOIN dbo.medication_logs l
               ON l.medication_id = m.id AND l.due_at >= @P2
              AND (l.status <> N'pending' OR l.due_at < @P3)
        WHERE m.profile_id = @P1
        GROUP BY m.id, m.name, m.dose, m.note, m.times, m.days, m.is_active
        HAVING m.is_active = 1 OR COUNT(l.due_at) > 0
        ORDER BY m.is_active DESC, m.name
        "#,
    );
    q.bind(id);
    q.bind(from);
    q.bind(to - Duration::minutes(GRACE_MINUTES));
    let medications = q.query(&mut conn).await?.into_first_result().await?;
    drop(conn);

    let since = from.with_timezone(&vietnam_now().timezone()).date_naive();
    let documents = documents::load(&state.db_pool, id, Some(since)).await?;

    let kinds: Vec<Value> = Kind::ALL
        .into_iter()
        .filter_map(|kind| {
            let points: Vec<Point> = readings
                .iter()
                .filter(|r| r.get::<&str, _>("kind") == Some(kind.key()))
                .filter_map(|r| {
                    Some(Point {
                        at: r.get("measured_at")?,
                        value: r.get("value")?,
                        value2: r.get("value2"),
                        source: r.get::<&str, _>("source")?.to_string(),
                    })
                })
                .collect();
            (!points.is_empty()).then(|| kind_section(kind, &points, effective(&custom, id, kind, birth)))
        })
        .collect();

    let text = |r: &tiberius::Row, col: &str| r.get::<&str, _>(col).map(str::to_string);
    let medications: Vec<Value> = medications
        .iter()
        .map(|r| {
            let number = |col: &str| r.get::<i32, _>(col).unwrap_or(0);
            let (due, taken, skipped) = (number("due"), number("taken"), number("skipped"));
            let days = number("days");
            json!({
                "id": r.get::<Uuid, _>("id"),
                "name": text(r, "name"),
                "dose": text(r, "dose"),
                "note": text(r, "note"),
                "times": Schedule::from_db(r.get::<&str, _>("times").unwrap_or(""), days).map(|s| s.times()),
                "days": days,
                "is_active": r.get::<bool, _>("is_active"),
                "due": due,
                "taken": taken,
                "skipped": skipped,
                "missed": due - taken - skipped,
            })
        })
        .collect();

    Ok(Json(json!({
        "from": from.to_rfc3339(),
        "to": to.to_rfc3339(),
        "profile": {
            "full_name": text(&profile, "full_name"),
            "birth_date": profile.get::<NaiveDate, _>("birth_date").map(|d| d.to_string()),
            "age": age_on(birth, vietnam_now().date_naive()),
            "sex": text(&profile, "sex"),
            "height_cm": profile.get::<f64, _>("height_cm"),
            "conditions": text(&profile, "conditions"),
        },
        "kinds": kinds,
        "medications": medications,
        "documents": documents,
    }))
    .into_response())
}

#[cfg(test)]
mod tests {
    use super::*;

    fn point(value: f64, value2: Option<f64>) -> Point {
        Point { at: Utc::now(), value, value2, source: "manual".into() }
    }

    #[test]
    fn tom_tat_huyet_ap() {
        let points = [
            point(120.0, Some(80.0)),
            point(140.0, Some(80.0)),
            point(185.0, Some(101.0)),
        ];
        let limits = Limits::default_for(Kind::BloodPressure, 60);
        let s = kind_section(Kind::BloodPressure, &points, limits);
        assert_eq!((s["notice"].as_u64(), s["urgent"].as_u64()), (Some(1), Some(1)));
        assert_eq!(s["stats"], json!({ "min": 120.0, "max": 185.0, "avg": 148.3 }));
        assert_eq!(s["stats2"]["avg"], json!(87.0));
        assert_eq!(s["readings"][0]["level"], json!("normal"));
    }

    #[test]
    fn chua_dat_nguong_thi_khong_noi_la_binh_thuong() {
        let s = kind_section(Kind::Weight, &[point(60.0, None)], None);
        assert!(s["readings"][0]["level"].is_null() && s["limits"].is_null() && s["stats2"].is_null());
        assert_eq!(s["notice"], json!(0));
    }
}
