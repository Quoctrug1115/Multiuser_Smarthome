#include "health.h"

#include <ArduinoJson.h>

#include <atomic>

#include "config.h"
#include "net.h"
#include "ppg.h"

#if REAL_HARDWARE
#include <Adafruit_MLX90614.h>
#include <MAX30105.h>  // thư viện này dùng chung cho MAX30102
#include <Wire.h>
#endif

namespace {

struct Status {
  char id[40] = "";
  const char* phase = "";  // rỗng là không có gì để gửi
  int progress = 0;
  float heartRate = NAN, spo2 = NAN, skin = NAN;
  const char* reason = nullptr;
};

Status status;                 // dùng chung giữa hai luồng, chỉ đụng khi giữ khóa
SemaphoreHandle_t lock;
std::atomic<uint32_t> request{0};  // tăng lên mỗi khi có lệnh mới, để bỏ lần đang đo dở
TaskHandle_t worker;

struct Guard {
  Guard() { xSemaphoreTake(lock, portMAX_DELAY); }
  ~Guard() { xSemaphoreGive(lock); }
};

// Trả về false khi đã có lệnh mới: phải dừng ngay
bool report(uint32_t mine, const char* phase, int progress = 0) {
  Guard guard;
  if (request != mine) return false;
  status.phase = phase;
  status.progress = progress;
  return true;
}

void fail(uint32_t mine, const char* reason) {
  Guard guard;
  if (request != mine) return;
  status.reason = reason;
  status.phase = "failed";
  Serial.printf("🩺 [HEALTH] Đo không thành công: %s\n", reason);
}

void finish(uint32_t mine, float heartRate, float spo2, float skin) {
  Guard guard;
  if (request != mine) return;
  status.heartRate = heartRate;
  status.spo2 = spo2;
  status.skin = skin;
  status.phase = "done";
  Serial.println("🩺 [HEALTH] Đã đo xong");
}

#if REAL_HARDWARE

const uint32_t FINGER_LEVEL   = 50000;  // có ngón tay thì ánh sáng phản xạ vượt mức này
const unsigned long WAIT_MS   = 15000;
const unsigned long SETTLE_MS = 2000;   // bỏ đoạn đầu vì tay còn đang chỉnh

MAX30105 pulseSensor;
Adafruit_MLX90614 skinSensor;
float redSamples[PPG_SAMPLES], irSamples[PPG_SAMPLES];

bool wakePulseSensor() {
  // MLX90614 chỉ chạy tới 100 kHz nên cả đường I2C dùng tốc độ này
  if (!pulseSensor.begin(Wire, I2C_SPEED_STANDARD)) return false;
  // 400 mẫu/giây, gộp 4 thành 1 còn 100 mẫu/giây, khớp với PPG_RATE
  pulseSensor.setup(0x2F, 4, 2, 400, 411, 4096);
  pulseSensor.clearFIFO();
  return true;
}

float readSkin() {
  float t = skinSensor.readObjectTempC();
  return t >= 25 && t <= 43 ? t : NAN;  // ngoài khoảng này là không chĩa vào da
}

void measure(uint32_t mine) {
  if (!wakePulseSensor()) return fail(mine, "no_sensor");
  // Không có MLX90614 thì vẫn đo nhịp tim và SpO2
  bool hasSkin = skinSensor.begin(MLX90614_I2CADDR, &Wire);

  unsigned long startMs = millis(), fingerMs = 0, lastSampleMs = millis();
  size_t count = 0;
  int away = 0;
  float skinSum = 0;
  int skinCount = 0;
  unsigned long lastSkinMs = 0;

  while (count < PPG_SAMPLES) {
    if (request != mine) return;
    unsigned long now = millis();
    pulseSensor.check();
    while (pulseSensor.available() && count < PPG_SAMPLES) {
      uint32_t red = pulseSensor.getFIFORed(), ir = pulseSensor.getFIFOIR();
      pulseSensor.nextSample();
      lastSampleMs = now;
      bool hasFinger = ir > FINGER_LEVEL;
      if (fingerMs == 0) {
        if (hasFinger) fingerMs = now;
        continue;
      }
      away = hasFinger ? 0 : away + 1;
      if (away > PPG_RATE / 3) {
        // Mới chạm rồi nhấc ra thì chờ tiếp, đang đo thì phải đo lại
        if (count > 0) return fail(mine, "removed");
        fingerMs = 0;
        away = 0;
        continue;
      }
      if (now - fingerMs < SETTLE_MS) continue;
      redSamples[count] = red;
      irSamples[count] = ir;
      count++;
    }
    if (now - lastSampleMs > 2000) return fail(mine, "no_sensor");
    if (fingerMs == 0 && now - startMs > WAIT_MS) return fail(mine, "no_finger");

    if (hasSkin && fingerMs != 0 && now - lastSkinMs > 500) {
      lastSkinMs = now;
      float t = readSkin();
      if (!isnan(t)) {
        skinSum += t;
        skinCount++;
      }
    }
    if (!report(mine, fingerMs == 0 ? "waiting_finger" : "measuring", count * 100 / PPG_SAMPLES)) return;
    vTaskDelay(pdMS_TO_TICKS(10));
  }

  PpgResult r = ppgAnalyze(redSamples, irSamples, count);
  if (!r.ok) return fail(mine, "weak_signal");
  finish(mine, r.heartRate, r.spo2, skinCount >= 5 ? skinSum / skinCount : NAN);
}

void sensorsReady() { Wire.begin(I2C_SDA_PIN, I2C_SCL_PIN); }
void sensorsOff() { pulseSensor.shutDown(); }

#else

// Số mẫu trong khoảng bình thường, chỉ để thử luồng đo khi chưa có linh kiện
void measure(uint32_t mine) {
  for (int ms = 0; ms < 2000; ms += 100) {
    if (!report(mine, "waiting_finger")) return;
    vTaskDelay(pdMS_TO_TICKS(100));
  }
  for (int ms = 0; ms < 8000; ms += 100) {
    if (!report(mine, "measuring", ms / 80)) return;
    vTaskDelay(pdMS_TO_TICKS(100));
  }
  finish(mine, random(66, 83), random(96, 100), random(330, 346) / 10.0);
}

void sensorsReady() {}
void sensorsOff() {}

#endif

void healthTask(void*) {
  sensorsReady();
  for (;;) {
    ulTaskNotifyTake(pdTRUE, portMAX_DELAY);
    uint32_t mine = request;
    bool wanted;
    {
      Guard guard;
      wanted = status.id[0] != '\0';
    }
    if (!wanted) continue;
    measure(mine);
    sensorsOff();
  }
}

}  // namespace

void healthBegin() {
  lock = xSemaphoreCreateMutex();
  xTaskCreatePinnedToCore(healthTask, "health", 6144, nullptr, 1, &worker, 0);
}

void healthCommand(const String& message) {
  StaticJsonDocument<192> doc;
  if (deserializeJson(doc, message) != DeserializationError::Ok) return;
  const char* id = doc["id"] | "";
  const char* action = doc["action"] | "";
  bool isStart = strcmp(action, "start") == 0;
  if (strlen(id) < 8 || strlen(id) >= sizeof(status.id)) return;
  {
    Guard guard;
    // Broker có thể gửi lại cùng một lệnh; lệnh dừng của phiên cũ thì bỏ qua
    if (isStart == (strcmp(id, status.id) == 0)) return;
    status = Status();
    if (isStart) strcpy(status.id, id);
    request++;
  }
  xTaskNotifyGive(worker);
}

void healthLoop() {
  static unsigned long lastSendMs = 0;
  static uint32_t lastRequest = 0;
  static const char* lastPhase = "";
  static int finalSends = 0;

  Status now;
  uint32_t current;
  {
    Guard guard;
    now = status;
    current = request;
  }
  if (now.phase[0] == '\0') return;

  bool isFinal = strcmp(now.phase, "done") == 0 || strcmp(now.phase, "failed") == 0;
  bool changed = current != lastRequest || now.phase != lastPhase;
  if (changed) finalSends = 0;
  // Kết quả gửi ba lần phòng khi rớt gói; máy chủ chỉ nhận lần đầu
  if (isFinal && finalSends >= 3) return;
  if (!changed && millis() - lastSendMs < 1000) return;

  StaticJsonDocument<256> doc;
  doc["id"] = now.id;
  doc["status"] = now.phase;
  doc["progress"] = now.progress;
  if (!isnan(now.heartRate)) doc["heart_rate"] = round(now.heartRate);
  if (!isnan(now.spo2)) doc["spo2"] = round(now.spo2);
  if (!isnan(now.skin)) doc["skin_temperature"] = round(now.skin * 10.0) / 10.0;
  if (now.reason) doc["reason"] = now.reason;
  doc["simulated"] = REAL_HARDWARE == 0;

  char payload[256];
  serializeJson(doc, payload);
  if (!netPublish(TOPIC("measure"), payload)) return;  // mất mạng: gửi khi nối lại
  lastSendMs = millis();
  lastRequest = current;
  lastPhase = now.phase;
  if (isFinal) finalSends++;
}
