// Thử ppg.cpp bằng tín hiệu tổng hợp có sẵn đáp án: pio test -e native
#include <math.h>
#include <unity.h>

#include <random>
#include <vector>

#include "../../src/ppg.h"

namespace {

struct Signal {
  double rate = 72;         // nhịp/phút
  double ratio = 0.55;      // tỉ số đỏ/hồng ngoại, quyết định SpO2
  double strength = 0.01;   // độ mạnh của mạch so với nền
  double noise = 0.0005;    // nhiễu, so với nền
  double variation = 0.03;  // nhịp nhanh chậm tự nhiên
  double drift = 0.01;      // nền trôi theo hơi thở
  bool hasPulse = true;
};

PpgResult run(const Signal& s, unsigned seed) {
  std::mt19937 rng(seed);
  std::normal_distribution<double> gauss(0, 1);
  std::vector<float> red(PPG_SAMPLES), ir(PPG_SAMPLES);
  double phase = 0, speed = s.rate;
  for (size_t i = 0; i < PPG_SAMPLES; i++) {
    double t = (double)i / PPG_RATE;
    phase += speed / 60 / PPG_RATE;
    if (phase >= 1) {
      phase -= 1;
      speed = s.rate * (1 + s.variation * gauss(rng));
    }
    // Một nhịp: sóng chính và sóng dội nhỏ hơn đi sau
    double wave = exp(-pow((phase - 0.25) / 0.09, 2)) + 0.35 * exp(-pow((phase - 0.58) / 0.1, 2));
    if (!s.hasPulse) wave = 0;
    double base = 1 + s.drift * sin(2 * M_PI * 0.25 * t);
    ir[i]  = 100000 * (base - s.strength * wave + s.noise * gauss(rng));
    red[i] = 80000 * (base - s.strength * s.ratio * wave + s.noise * gauss(rng));
  }
  return ppgAnalyze(red.data(), ir.data(), PPG_SAMPLES);
}

double expectedSpo2(double r) { return fmin(100, -45.060 * r * r + 30.354 * r + 94.845); }

}  // namespace

void setUp() {}
void tearDown() {}

void test_heart_rate_across_range() {
  for (double rate : {42, 50, 60, 72, 85, 100, 120, 150, 175}) {
    for (unsigned seed = 1; seed <= 20; seed++) {
      Signal s;
      s.rate = rate;
      PpgResult r = run(s, seed);
      char note[64];
      snprintf(note, sizeof(note), "nhip %.0f, seed %u, ra %.1f", rate, seed, r.heartRate);
      TEST_ASSERT_TRUE_MESSAGE(r.ok, note);
      TEST_ASSERT_TRUE_MESSAGE(fabs(r.heartRate - rate) <= fmax(3, rate * 0.04), note);
    }
  }
}

void test_spo2_follows_ratio() {
  for (double ratio : {0.45, 0.55, 0.7, 0.9}) {
    for (unsigned seed = 1; seed <= 20; seed++) {
      Signal s;
      s.ratio = ratio;
      PpgResult r = run(s, seed);
      char note[64];
      snprintf(note, sizeof(note), "ti so %.2f, can %.1f, ra %.1f", ratio, expectedSpo2(ratio), r.spo2);
      TEST_ASSERT_TRUE_MESSAGE(r.ok && fabs(r.spo2 - expectedSpo2(ratio)) <= 2, note);
    }
  }
}

void test_noise_gives_no_result() {
  for (unsigned seed = 1; seed <= 50; seed++) {
    Signal s;
    s.hasPulse = false;
    s.noise = 0.003;
    TEST_ASSERT_FALSE(run(s, seed).ok);
    s.drift = 0;
    TEST_ASSERT_FALSE(run(s, seed).ok);
  }
}

void test_weak_pulse_is_never_wrong() {
  // Mạch chìm trong nhiễu: được phép không ra kết quả, không được ra số sai
  int given = 0;
  for (double strength : {0.0008, 0.0015, 0.003}) {
    for (unsigned seed = 1; seed <= 30; seed++) {
      Signal s;
      s.strength = strength;
      s.noise = 0.001;
      PpgResult r = run(s, seed);
      if (!r.ok) continue;
      given++;
      TEST_ASSERT_FLOAT_WITHIN(6, 72, r.heartRate);
    }
  }
  printf("mach yeu: co ket qua %d/90\n", given);
}

void test_too_short_or_flat() {
  std::vector<float> flat(PPG_SAMPLES, 90000);
  TEST_ASSERT_FALSE(ppgAnalyze(flat.data(), flat.data(), PPG_SAMPLES).ok);
  TEST_ASSERT_FALSE(ppgAnalyze(flat.data(), flat.data(), 300).ok);
}

int main() {
  UNITY_BEGIN();
  RUN_TEST(test_heart_rate_across_range);
  RUN_TEST(test_spo2_follows_ratio);
  RUN_TEST(test_noise_gives_no_result);
  RUN_TEST(test_weak_pulse_is_never_wrong);
  RUN_TEST(test_too_short_or_flat);
  return UNITY_END();
}
