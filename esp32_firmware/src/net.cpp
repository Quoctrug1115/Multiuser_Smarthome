#include "net.h"

#include <PubSubClient.h>
#include <WiFi.h>

#include "config.h"

namespace {

#if REAL_HARDWARE
const char* WIFI_NAME   = WIFI_SSID;
const char* WIFI_PASS   = WIFI_PASSWORD;
const char* MQTT_BROKER = MQTT_HOST_LAN;
#else
// Wokwi: host.wokwi.internal là máy tính đang chạy mô phỏng
const char* WIFI_NAME   = "Wokwi-GUEST";
const char* WIFI_PASS   = "";
const char* MQTT_BROKER = "host.wokwi.internal";
#endif
const int MQTT_PORT = 1883;

WiFiClient espClient;
PubSubClient mqttClient(espClient);
NetHandler connectedHandler = nullptr;
NetMessageHandler messageHandler = nullptr;

void onMqttMessage(char* topic, byte* payload, unsigned int length) {
  String msg;
  msg.reserve(length);
  for (unsigned int i = 0; i < length; i++) msg += (char)payload[i];
  Serial.printf("📥 [MQTT CMD] %s -> %s\n", topic, msg.c_str());
  messageHandler(String(topic), msg);
}

// Mất Wi-Fi thì nút bấm đèn, quạt vẫn phải dùng được
void ensureWiFi() {
  static bool wasConnected = false;
  static unsigned long lastBeginMs = 0;

  if (WiFi.status() == WL_CONNECTED) {
    if (!wasConnected) {
      wasConnected = true;
      Serial.printf("✅ Đã kết nối WiFi! IP: %s\n", WiFi.localIP().toString().c_str());
    }
    return;
  }

  unsigned long now = millis();
  if (lastBeginMs != 0 && now - lastBeginMs < 15000) return;
  lastBeginMs = now;
  wasConnected = false;
  Serial.println("Đang kết nối WiFi...");
  WiFi.mode(WIFI_STA);
  WiFi.begin(WIFI_NAME, WIFI_PASS);
}

void ensureMqtt() {
  static unsigned long lastTryMs = 0;
  if (mqttClient.connected() || WiFi.status() != WL_CONNECTED) return;

  unsigned long now = millis();
  if (now - lastTryMs < 3000) return;
  lastTryMs = now;

  String clientId = String("esp32_") + CHIP_ID + "_" + String((uint32_t)esp_random(), HEX);

  // Last Will: broker tự báo OFFLINE nếu chip mất kết nối đột ngột
  if (mqttClient.connect(clientId.c_str(), CHIP_ID, MQTT_PASSWORD, TOPIC("availability"), 1, true, "OFFLINE")) {
    Serial.println("✅ Đã kết nối MQTT Broker!");
    mqttClient.publish(TOPIC("availability"), "ONLINE", true);
    connectedHandler();
  } else {
    Serial.printf("❌ Kết nối MQTT thất bại (rc=%d), thử lại sau 3s...\n", mqttClient.state());
  }
}

}  // namespace

void netBegin(NetHandler onConnected, NetMessageHandler onMessage) {
  connectedHandler = onConnected;
  messageHandler = onMessage;
  ensureWiFi();
  mqttClient.setServer(MQTT_BROKER, MQTT_PORT);
  mqttClient.setBufferSize(512);  // đủ cho gói JSON dài nhất
  mqttClient.setCallback(onMqttMessage);
}

void netLoop() {
  ensureWiFi();
  ensureMqtt();
  mqttClient.loop();
}

bool netConnected() { return mqttClient.connected(); }

bool netPublish(const char* topic, const char* payload, bool retain) {
  return mqttClient.connected() && mqttClient.publish(topic, payload, retain);
}

void netSubscribe(const char* topic, uint8_t qos) { mqttClient.subscribe(topic, qos); }
