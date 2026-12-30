#include <Arduino.h>

#include "config.h"
#include "devices.h"
#include "health.h"
#include "net.h"
#include "sensors.h"
#include "sos.h"

// Mỗi phần việc nằm ở một file riêng:
//   net      Wi-Fi và MQTT
//   devices  đèn, quạt, nút bấm, báo danh
//   sensors  nhiệt độ, độ ẩm, ánh sáng, chuyển động
//   sos      nút SOS và đèn báo
//   health   đo nhịp tim, SpO2, nhiệt độ da (tính toán ở ppg)

const char* TOPIC_SOS_ACK         = TOPIC("sos/ack");
const char* TOPIC_MEASURE_CONTROL = TOPIC("measure/control");

void onConnected() {
  netSubscribe(TOPIC_SOS_ACK, 1);
  netSubscribe(TOPIC_MEASURE_CONTROL, 1);
  devicesConnected();
}

void onMessage(const String& topic, const String& message) {
  if (topic == TOPIC_SOS_ACK) {
    sosAcknowledged(message);
  } else if (topic == TOPIC_MEASURE_CONTROL) {
    healthCommand(message);
  } else {
    devicesHandle(topic, message);
  }
}

void setup() {
  Serial.begin(115200);
  Serial.printf("ChipID: %s, topic: %s\n", CHIP_ID, TOPIC("..."));

  devicesBegin();
  sensorsBegin();
  healthBegin();
  sosBegin([](const char* payload) { return netPublish(TOPIC("sos"), payload); });
  netBegin(onConnected, onMessage);
}

void loop() {
  netLoop();
  sosLoop();
  healthLoop();
  devicesLoop();
  sensorsLoop();
}
