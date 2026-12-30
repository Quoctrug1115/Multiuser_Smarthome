#pragma once
#include <stddef.h>

// Tính nhịp tim và SpO2 từ tín hiệu ánh sáng của MAX30102.
// Không phụ thuộc phần cứng, nên thử được trên máy tính (test/test_ppg).
//
// Kết quả chỉ để tham khảo: công thức SpO2 là công thức mẫu của hãng, chưa hiệu chuẩn
// với máy y tế.

const int    PPG_RATE    = 100;                // mẫu mỗi giây
const size_t PPG_SAMPLES = 25 * PPG_RATE;      // đo trong 25 giây

struct PpgResult {
  bool  ok;         // false: tín hiệu không đủ tin
  float heartRate;  // nhịp/phút
  float spo2;       // %, NAN khi không tính được
};

PpgResult ppgAnalyze(const float* red, const float* ir, size_t count);
