#pragma once
#include <math.h>
#include <stdint.h>

// Hopper weight-loss controller. Motor is off while settled samples are taken.
namespace portion {
constexpr double toleranceG = 10;
constexpr uint32_t maxRunMs = 30000;
inline const char* validate(double startG, double targetG) {
  if (!isfinite(startG) || !isfinite(targetG)) return "invalid weight";
  if (targetG < 20 || targetG > 2000) return "invalid amount";
  if (startG < targetG + 20) return "not enough feed";
  if (startG > 9500) return "hopper over capacity";
  return nullptr;
}
inline const char* fault(double startG, double currentG, uint32_t elapsed,
                         uint32_t sinceProgress) {
  if (!isfinite(currentG)) return "scale unavailable";
  if (elapsed >= maxRunMs) return "time limit reached";
  if (currentG > startG + 50) return "weight increased during feeding";
  if (currentG < 0) return "hopper empty or scale shifted";
  if (sinceProgress >= 8000) return "no feed flow";
  return nullptr;
}
inline uint32_t pulseMs(double remainingG) {
  return remainingG > 100 ? 200 : 60;
}
}
