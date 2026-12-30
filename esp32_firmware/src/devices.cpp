#include "devices.h"

#include <ArduinoJson.h>

#include "config.h"
#include "net.h"

namespace {

const char* TOPIC_DISCOVERY     = "smarthome/discovery";
const char* TOPIC_DISCOVERY_REQ = "smarthome/discovery/request";
const unsigned long DEBOUNCE_MS = 50;

struct Device {
  const char* name;
  const char* type;
  const char* baseTopic;
  const char* controlTopic;
  const char* stateTopic;
  uint8_t ledPin;
  uint8_t buttonPin;
  bool isOn;
  // Chống dội nút nhấn không chặn vòng lặp
  bool lastReading;
  bool stable;
  unsigned long changedMs;
};

Device devices[] = {
    {"Đèn thông minh", "light", TOPIC("light"), TOPIC("light/control"), TOPIC("light/state"),
     LED_LIGHT_PIN, BTN_LIGHT_PIN, false, HIGH, HIGH, 0},
    {"Quạt thông minh", "fan", TOPIC("fan"), TOPIC("fan/control"), TOPIC("fan/state"),
     LED_FAN_PIN, BTN_FAN_PIN, false, HIGH, HIGH, 0},
};

void publishState(const Device& d, const char* source) {
  if (!netConnected()) return;
  StaticJsonDocument<192> doc;
  doc["is_on"]  = d.isOn;
  doc["status"] = d.isOn ? "ON" : "OFF";
  doc["source"] = source;

  char payload[192];
  serializeJson(doc, payload);
  netPublish(d.stateTopic, payload, true);
  Serial.printf("🔄 [STATE ACK] %s -> %s\n", d.stateTopic, payload);
}

void publishDiscovery() {
  if (!netConnected()) return;
  for (const Device& d : devices) {
    StaticJsonDocument<256> doc;
    doc["chip_id"]     = CHIP_ID;
    doc["name"]        = d.name;
    doc["device_type"] = d.type;
    doc["mqtt_topic"]  = d.baseTopic;

    char payload[256];
    serializeJson(doc, payload);
    netPublish(TOPIC_DISCOVERY, payload);
  }
  Serial.printf("📢 [DISCOVERY] Đã báo danh chip %s\n", CHIP_ID);
}

void set(Device& d, bool isOn, const char* source) {
  d.isOn = isOn;
  digitalWrite(d.ledPin, isOn ? HIGH : LOW);
  publishState(d, source);
}

bool parseCommandOn(const String& msg) {
  String trimmed = msg;
  trimmed.trim();

  if (trimmed.startsWith("{")) {
    StaticJsonDocument<192> doc;
    if (deserializeJson(doc, trimmed) == DeserializationError::Ok) {
      if (doc.containsKey("is_on")) return doc["is_on"].as<bool>();
      if (doc.containsKey("status")) {
        String st = doc["status"].as<String>();
        st.toUpperCase();
        return st == "ON" || st == "1" || st == "TRUE";
      }
    }
  }

  trimmed.toUpperCase();
  return trimmed == "ON" || trimmed == "1" || trimmed == "TRUE";
}

void readButton(Device& d) {
  unsigned long now = millis();
  bool reading = digitalRead(d.buttonPin);
  if (reading != d.lastReading) d.changedMs = now;
  d.lastReading = reading;
  if (now - d.changedMs <= DEBOUNCE_MS || reading == d.stable) return;
  d.stable = reading;
  if (d.stable == LOW) {
    Serial.printf("🔘 [BUTTON] %s -> %s\n", d.name, d.isOn ? "OFF" : "ON");
    set(d, !d.isOn, "button");
  }
}

}  // namespace

void devicesBegin() {
  for (const Device& d : devices) {
    pinMode(d.ledPin, OUTPUT);
    digitalWrite(d.ledPin, LOW);
    pinMode(d.buttonPin, INPUT_PULLUP);
  }
}

void devicesLoop() {
  for (Device& d : devices) readButton(d);
}

void devicesConnected() {
  for (const Device& d : devices) netSubscribe(d.controlTopic, 1);
  netSubscribe(TOPIC_DISCOVERY_REQ, 0);
  for (const Device& d : devices) publishState(d, "sync_reconnect");
  publishDiscovery();
}

bool devicesHandle(const String& topic, const String& message) {
  if (topic == TOPIC_DISCOVERY_REQ) {
    publishDiscovery();
    return true;
  }
  for (Device& d : devices) {
    if (topic == d.controlTopic) {
      set(d, parseCommandOn(message), "mqtt");
      return true;
    }
  }
  return false;
}
