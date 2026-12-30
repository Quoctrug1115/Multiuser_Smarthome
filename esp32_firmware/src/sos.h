#pragma once
#include <Arduino.h>

// Nút SOS: giữ 1,5 giây để báo khẩn cho người nhà.
//
// Đèn SOS nhấp nháy: đã nhận nút bấm, đang gửi.
// Đèn SOS sáng liền:  máy chủ đã nhận và đã báo cho người nhà.
//
// Nút và đèn chạy ở luồng riêng nên vẫn hoạt động khi loop() đang chờ Wi-Fi hoặc broker.

#define SOS_BUTTON_PIN 27  // Nút nhấn (INPUT_PULLUP -> GND)
#define SOS_LED_PIN    26  // LED đỏ

// Gửi một gói tin SOS, trả về false nếu chưa gửi được.
typedef bool (*SosSender)(const char* payload);

void sosBegin(SosSender sender);

// Gọi trong loop(): gửi lặp lại tới khi máy chủ xác nhận.
void sosLoop();

// Gọi khi nhận được topic sos/ack.
void sosAcknowledged(const String& id);
