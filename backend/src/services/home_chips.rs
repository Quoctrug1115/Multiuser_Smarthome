//! Các chip ESP32 của một nhà, kèm tên những phòng mà chip đó phục vụ.

use tiberius::Query;
use uuid::Uuid;

use crate::mqtt::topic::extract_chip_id;
use crate::SqlPool;

#[derive(Debug, Clone, PartialEq)]
pub struct HomeChip {
    pub chip_id: String,
    /// "Phòng khách, Bếp"; trống khi chưa gán phòng.
    pub rooms: String,
    /// Nhà có khai báo cảm biến trên chip này.
    pub has_sensor: bool,
}

pub async fn of_owner(pool: &SqlPool, owner: Uuid) -> Result<Vec<HomeChip>, String> {
    let mut conn = pool.get().await.map_err(|e| e.to_string())?;
    let mut q = Query::new(
        r#"
        SELECT d.mqtt_topic, d.device_type, r.name AS room_name
        FROM dbo.devices d
        LEFT JOIN dbo.rooms r ON d.room_id = r.id
        LEFT JOIN dbo.houses h ON r.house_id = h.id
        WHERE COALESCE(d.owner_id, h.owner_id) = @P1
        ORDER BY d.mqtt_topic
        "#,
    );
    q.bind(owner);
    let stream = q.query(&mut conn).await.map_err(|e| e.to_string())?;
    let rows = stream.into_first_result().await.map_err(|e| e.to_string())?;

    let mut chips: Vec<(String, Vec<String>, bool)> = Vec::new();
    for row in &rows {
        let Some(id) = extract_chip_id(row.get::<&str, _>("mqtt_topic").unwrap_or("").trim()) else {
            continue;
        };
        let index = match chips.iter().position(|(c, ..)| c.eq_ignore_ascii_case(&id)) {
            Some(i) => i,
            None => {
                chips.push((id, Vec::new(), false));
                chips.len() - 1
            }
        };
        let (_, rooms, has_sensor) = &mut chips[index];
        let kind = row.get::<&str, _>("device_type").unwrap_or("").to_lowercase();
        *has_sensor |= matches!(kind.as_str(), "sensor" | "dht22");
        if let Some(room) = row.get::<&str, _>("room_name").map(str::to_string) {
            if !rooms.contains(&room) {
                rooms.push(room);
            }
        }
    }
    Ok(chips
        .into_iter()
        .map(|(chip_id, rooms, has_sensor)| HomeChip { chip_id, rooms: rooms.join(", "), has_sensor })
        .collect())
}
