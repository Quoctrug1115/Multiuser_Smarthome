#pragma once

#if !__has_include("secrets.h")
#error "Thiếu include/secrets.h: chạy `bash backend/mosquitto/setup.sh` để tạo"
#endif
// Mã chip, Wi-Fi và mật khẩu nằm trong include/secrets.h (không đưa lên git)
#include "secrets.h"

// Mọi topic của chip này đều bắt đầu như sau, khớp với backend/src/mqtt
#define TOPIC(path) "smarthome/" CHIP_ID "/" path

// Chân GPIO, khớp với diagram.json
#define LED_LIGHT_PIN  2   // LED vàng - Đèn
#define LED_FAN_PIN    4   // LED xanh - Quạt
#define BTN_LIGHT_PIN  12  // Nút nhấn Đèn (INPUT_PULLUP -> GND)
#define BTN_FAN_PIN    14  // Nút nhấn Quạt (INPUT_PULLUP -> GND)
#define DHT_PIN        15  // Cảm biến DHT22
#define LDR_PIN        36  // Chân VP - Cảm biến ánh sáng LDR (AO)
#define PIR_PIN        13  // Cảm biến chuyển động PIR (OUT)
#define SOS_BUTTON_PIN 27  // Nút SOS (INPUT_PULLUP -> GND)
#define SOS_LED_PIN    26  // LED đỏ báo tình trạng SOS
#define I2C_SDA_PIN    21  // MAX30102 và MLX90614 dùng chung, chỉ có ở chip thật
#define I2C_SCL_PIN    22
