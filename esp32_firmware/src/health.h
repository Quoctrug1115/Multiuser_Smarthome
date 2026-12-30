#pragma once
#include <Arduino.h>

// Đo nhịp tim, SpO2 (MAX30102) và nhiệt độ da (MLX90614) khi app yêu cầu.
//
// Bản mô phỏng (REAL_HARDWARE=0) không có hai cảm biến này nên gửi số mẫu kèm
// "simulated": true, và app ghi rõ là "Giả lập".

void healthBegin();

// Gọi trong loop(): gửi tiến độ mỗi giây và kết quả.
void healthLoop();

// Lệnh từ measure/control: {"action": "start" | "cancel", "id": "..."}
void healthCommand(const String& message);
