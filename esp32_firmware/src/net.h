#pragma once
#include <Arduino.h>

// Wi-Fi và MQTT. Tự kết nối lại, không bao giờ dừng chờ trong loop().

typedef void (*NetHandler)();
typedef void (*NetMessageHandler)(const String& topic, const String& message);

// onConnected chạy mỗi lần nối được broker: đăng ký topic và đồng bộ trạng thái ở đó.
void netBegin(NetHandler onConnected, NetMessageHandler onMessage);
void netLoop();

bool netConnected();
bool netPublish(const char* topic, const char* payload, bool retain = false);
void netSubscribe(const char* topic, uint8_t qos);
