// Mẫu cho include/secrets.h. Cách nhanh nhất: chạy `bash backend/mosquitto/setup.sh`,
// script tự tạo secrets.h với mật khẩu ngẫu nhiên.
#pragma once

#define CHIP_ID "QTRUNG000001"
#define MQTT_PASSWORD "mat-khau-cua-chip"

// Chỉ dùng cho chip thật (pio run -e esp32real). Bản mô phỏng Wokwi không cần.
#define WIFI_SSID "ten-wifi-nha-ban"
#define WIFI_PASSWORD "mat-khau-wifi"
#define MQTT_HOST_LAN "192.168.1.10"  // địa chỉ LAN của máy chạy broker
