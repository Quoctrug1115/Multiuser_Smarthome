#include "sos.h"

#include <atomic>

#include "config.h"

namespace {

enum State { IDLE, SENDING, SENT };

const unsigned long HOLD_MS    = 1500;   // giữ đủ lâu để không báo nhầm
const unsigned long RESEND_MS  = 3000;
const unsigned long SHOW_OK_MS = 60000;  // sáng liền một phút sau khi đã báo được

std::atomic<int> state{IDLE};
char pressId[17] = "";  // chỉ ghi khi chưa ở SENDING, nên loop() đọc được an toàn
std::atomic<unsigned long> sentAtMs{0};
SosSender send = nullptr;

void startAlarm() {
  snprintf(pressId, sizeof(pressId), "%08x%08x", (unsigned)esp_random(), (unsigned)esp_random());
  state = SENDING;
  Serial.printf("🆘 [SOS] Đã giữ nút, đang báo (%s)\n", pressId);
}

void buttonAndLedTask(void*) {
  unsigned long pressedAtMs = 0;
  bool fired = false;
  for (;;) {
    unsigned long now = millis();

    if (digitalRead(SOS_BUTTON_PIN) == LOW) {
      if (pressedAtMs == 0) pressedAtMs = now;
      // Đang gửi thì không cần báo thêm; giữ mãi cũng chỉ tính một lần
      if (!fired && now - pressedAtMs >= HOLD_MS) {
        fired = true;
        if (state != SENDING) startAlarm();
      }
    } else {
      pressedAtMs = 0;
      fired = false;
    }

    if (state == SENT && now - sentAtMs >= SHOW_OK_MS) state = IDLE;
    bool lit = state == SENT || (state == SENDING && (now / 150) % 2 == 0);
    digitalWrite(SOS_LED_PIN, lit ? HIGH : LOW);

    vTaskDelay(pdMS_TO_TICKS(20));
  }
}

}  // namespace

void sosBegin(SosSender sender) {
  send = sender;
  pinMode(SOS_BUTTON_PIN, INPUT_PULLUP);
  pinMode(SOS_LED_PIN, OUTPUT);
  xTaskCreatePinnedToCore(buttonAndLedTask, "sos", 3072, nullptr, 2, nullptr, 0);
}

void sosLoop() {
  static unsigned long lastSendMs = 0;
  static char lastId[17] = "";
  if (state != SENDING) return;

  unsigned long now = millis();
  bool isNew = strcmp(lastId, pressId) != 0;
  if (!isNew && now - lastSendMs < RESEND_MS) return;

  char payload[40];
  snprintf(payload, sizeof(payload), "{\"id\":\"%s\"}", pressId);
  // Chưa có mạng thì giữ nguyên, có mạng lại là gửi ngay
  if (send && send(payload)) {
    strcpy(lastId, pressId);
    lastSendMs = now;
  }
}

void sosAcknowledged(const String& id) {
  if (state != SENDING || id != pressId) return;
  sentAtMs = millis();
  state = SENT;
  Serial.println("✅ [SOS] Người nhà đã được báo");
}
