#include "ppg.h"

#include <math.h>

#include <algorithm>

namespace {

const int WINDOW   = 6 * PPG_RATE;                // xét từng đoạn 6 giây
const int STEP     = 2 * PPG_RATE;
const int MAX_WINDOWS = (PPG_SAMPLES - WINDOW) / STEP + 1;
const int MIN_LAG  = PPG_RATE * 60 / 200;         // 200 nhịp/phút
const int MAX_LAG  = PPG_RATE * 60 / 35;          // 35 nhịp/phút
const int FIRST_LAG = PPG_RATE / 20;
const int DC_HALF  = PPG_RATE * 3 / 4;            // trung bình 1,5 giây để bỏ phần nền
const int SMOOTH_HALF = 4;                        // làm mượt khoảng 0,1 giây

const float MIN_CONFIDENCE = 0.6f;  // độ lặp lại của nhịp, tối đa là 1
const float MAX_SPREAD     = 0.15f; // các đoạn lệch nhau quá 15% là không tin được

float acRed[WINDOW], acIr[WINDOW];

float meanAround(const float* x, int count, int center, int half) {
  int from = std::max(0, center - half), to = std::min(count - 1, center + half);
  float sum = 0;
  for (int i = from; i <= to; i++) sum += x[i];
  return sum / (to - from + 1);
}

// Phần dao động theo nhịp tim, tính bằng tỉ lệ so với nền. Trả về cường độ trung bình.
float extractPulse(const float* x, int count, int start, int dcHalf, float* ac) {
  float energy = 0, mean = 0;
  for (int i = 0; i < WINDOW; i++) {
    float dc = meanAround(x, count, start + i, dcHalf);
    ac[i] = dc > 0 ? meanAround(x, count, start + i, SMOOTH_HALF) / dc - 1 : 0;
    mean += ac[i];
  }
  mean /= WINDOW;
  for (int i = 0; i < WINDOW; i++) {
    ac[i] -= mean;
    energy += ac[i] * ac[i];
  }
  return sqrtf(energy / WINDOW);
}

// Tỉ số dao động đỏ / hồng ngoại, chỉ tính phần hai tín hiệu cùng thay đổi để bớt nhiễu
float pulseRatio(const float* red, const float* ir) {
  float cross = 0, energy = 0;
  for (int i = 0; i < WINDOW; i++) {
    cross += red[i] * ir[i];
    energy += ir[i] * ir[i];
  }
  return energy > 0 ? cross / energy : 0;
}

// Tín hiệu giống chính nó tới mức nào khi lệch đi `lag` mẫu
float similarity(const float* ac, int lag) {
  float cross = 0, a = 0, b = 0;
  for (int i = 0; i + lag < WINDOW; i++) {
    cross += ac[i] * ac[i + lag];
    a += ac[i] * ac[i];
    b += ac[i + lag] * ac[i + lag];
  }
  return a > 0 && b > 0 ? cross / sqrtf(a * b) : 0;
}

// Khoảng cách giữa hai nhịp tim (số mẫu), 0 là không rõ
float beatInterval(const float* ac) {
  static float score[MAX_LAG + 2];
  float best = 0;
  for (int lag = FIRST_LAG; lag <= MAX_LAG + 1; lag++) score[lag] = similarity(ac, lag);
  auto isPeak = [&](int lag) { return score[lag] >= score[lag - 1] && score[lag] > score[lag + 1]; };
  for (int lag = MIN_LAG; lag <= MAX_LAG; lag++) {
    if (isPeak(lag)) best = std::max(best, score[lag]);
  }
  if (best < MIN_CONFIDENCE) return 0;
  // Hai, ba nhịp liền cũng lặp lại: lấy đỉnh gần nhất đủ cao, không thì ra một nửa nhịp thật
  float dip = 1;
  for (int lag = FIRST_LAG; lag <= MAX_LAG; lag++) {
    dip = std::min(dip, score[lag]);
    if (lag < MIN_LAG || !isPeak(lag) || score[lag] < best * 0.85f) continue;
    // Giữa hai nhịp phải có lúc khác hẳn. Nền trôi theo hơi thở thì giống nhau suốt.
    if (dip > score[lag] * 0.4f) return 0;
    float l = score[lag - 1], m = score[lag], r = score[lag + 1];
    float bend = l - 2 * m + r;
    float shift = bend != 0 ? 0.5f * (l - r) / bend : 0;
    return lag + shift;
  }
  return 0;
}

float median(float* v, int n) {
  std::sort(v, v + n);
  return n % 2 ? v[n / 2] : (v[n / 2 - 1] + v[n / 2]) / 2;
}

}  // namespace

PpgResult ppgAnalyze(const float* red, const float* ir, size_t size) {
  PpgResult result = {false, NAN, NAN};
  const int count = (int)std::min(size, PPG_SAMPLES);
  float rates[MAX_WINDOWS], ratios[MAX_WINDOWS];
  int windows = 0, good = 0;

  for (int start = 0; start + WINDOW <= count; start += STEP) {
    windows++;
    float strength = extractPulse(ir, count, start, DC_HALF, acIr);
    // Quá yếu là đặt tay hờ, quá mạnh là đang cử động
    if (strength < 0.0003f || strength > 0.05f) continue;
    float interval = beatInterval(acIr);
    if (interval == 0) continue;
    rates[good] = 60.0f * PPG_RATE / interval;
    // Biết nhịp rồi thì lấy nền đúng bằng một nhịp, để hơi thở không lẫn vào SpO2
    int half = (int)lroundf(interval / 2);
    extractPulse(ir, count, start, half, acIr);
    extractPulse(red, count, start, half, acRed);
    ratios[good] = pulseRatio(acRed, acIr);
    good++;
  }

  if (windows == 0 || good * 10 < windows * 6) return result;
  float rate = median(rates, good);  // rates đã được xếp thứ tự sau bước này
  float spread = rates[(good * 3) / 4] - rates[good / 4];
  if (spread > rate * MAX_SPREAD) return result;

  result.ok = true;
  result.heartRate = rate;
  // Công thức mẫu của Maxim cho MAX30102
  float r = median(ratios, good);
  float spo2 = -45.060f * r * r + 30.354f * r + 94.845f;
  if (r > 0.3f && spo2 >= 70 && spo2 <= 101) result.spo2 = std::min(spo2, 100.0f);
  return result;
}
