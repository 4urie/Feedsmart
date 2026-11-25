#pragma once
#include <math.h>
#include <stdint.h>

namespace cooling {
constexpr uint32_t waterTimeoutMs = 15000;

struct WaterReading {
  double level = NAN;
  uint32_t sampledAt = 0;
  bool seen = false;

  void observe(double value, uint32_t now) {
    level = isfinite(value) && value >= 0 && value <= 100 ? value : NAN;
    sampledAt = now;
    seen = true;
  }

  const char* fault(uint32_t now) const {
    if (!seen) return "water_unavailable";
    if (uint32_t(now - sampledAt) >= waterTimeoutMs) return "water_stale";
    if (!isfinite(level)) return "water_sensor_invalid";
    if (level <= 10) return "water_low";
    return nullptr;
  }

  double currentLevel(uint32_t now) const {
    return seen && uint32_t(now - sampledAt) < waterTimeoutMs ? level : NAN;
  }
};

// Retry invalid echoes only. Never average away or retry a valid low reading.
template <typename Read, typename Pause>
double readWaterWithRetry(Read read, Pause pause) {
  for (int attempt = 0; attempt < 3; ++attempt) {
    const double level = read();
    if (isfinite(level) && level >= 0 && level <= 100) return level;
    if (attempt < 2) pause();
  }
  return NAN;
}
}
