#pragma once
#include <Arduino.h>

// Đèn, quạt và nút bấm của chúng.

void devicesBegin();
void devicesLoop();

// Gọi khi vừa nối được broker: đăng ký lệnh, gửi trạng thái hiện tại và báo danh.
void devicesConnected();

// Trả về true nếu topic thuộc về đèn, quạt hoặc yêu cầu báo danh.
bool devicesHandle(const String& topic, const String& message);
