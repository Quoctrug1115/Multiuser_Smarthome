#include "sensors.h"

#include <Arduino.h>
#include <ArduinoJson.h>
#include <DHT.h>

#include "config.h"
#include "net.h"

namespace {

DHT dht(DHT_PIN, DHT22);

void publishTelemetry(bool motion) {
  if (!netConnected()) return;

  float temp = dht.readTemperature();
  float hum  = dht.readHumidity();

  // Trên Wokwi photoresistor: càng sáng thì giá trị ADC càng thấp
  int lux = constrain(map(analogRead(LDR_PIN), 4095, 0, 0, 1000), 0, 1000);

  StaticJsonDocument<256> doc;
  // Cảm biến lỗi thì bỏ trống, không gửi số giả: phòng quá nóng sẽ bị bỏ sót
  if (!isnan(temp)) doc["temperature"] = round(temp * 10.0) / 10.0;
  if (!isnan(hum))  doc["humidity"]    = round(hum * 10.0) / 10.0;
  doc["lux"]    = lux;
  doc["motion"] = motion;

  char payload[256];
  serializeJson(doc, payload);
  netPublish(TOPIC("telemetry"), payload);
}

}  // namespace

void sensorsBegin() {
  pinMode(PIR_PIN, INPUT);
  pinMode(LDR_PIN, INPUT);
  dht.begin();
}

// Gửi mỗi 3 giây, hoặc ngay khi vừa có chuyển động
void sensorsLoop() {
  static bool lastMotion = false;
  static unsigned long lastSendMs = 0;

  bool motion = digitalRead(PIR_PIN) == HIGH;
  bool rising = motion && !lastMotion;
  lastMotion = motion;

  unsigned long now = millis();
  if (rising || now - lastSendMs >= 3000) {
    lastSendMs = now;
    publishTelemetry(motion);
  }
}
