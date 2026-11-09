#pragma once
#include <math.h>
#include <stdint.h>

// Hopper weight-loss controller. Motor is off while settled samples are taken.
namespace portion {
constexpr double toleranceG = 10;
// Commissioning estimate: 2 g/s overall, including settling and sampling.
// The observed test was about 95 g in 34 s; this allows margin without
// pretending to know the auger's motor-on flow rate.
constexpr uint32_t maxRunMs = 180000;
inline uint32_t timeLimitMs(double targetG) {
  if (!isfinite(targetG) || targetG <= 0) return 30000;
  const double estimate = targetG * 500.0;
  return (uint32_t)fmin(maxRunMs, fmax(30000.0, estimate));
}
inline const char* validate(double startG, double targetG) {
  if (!isfinite(startG) || !isfinite(targetG)) return "invalid weight";
  if (targetG < 20 || targetG > 2000) return "invalid amount";
  if (startG < targetG + 20) return "not enough feed";
  if (startG > 9500) return "hopper over capacity";
  return nullptr;
}
inline const char* fault(double startG, double currentG, uint32_t elapsed,
                         uint32_t sinceProgress, uint32_t timeLimit) {
  if (!isfinite(currentG)) return "scale unavailable";
  if (elapsed >= timeLimit) return "time limit reached";
  if (currentG > startG + 50) return "weight increased during feeding";
  if (currentG < 0) return "hopper empty or scale shifted";
  if (sinceProgress >= 8000) return "no feed flow";
  return nullptr;
}
inline uint32_t pulseMs(double remainingG) {
  return remainingG > 100 ? 200 : 60;
}
}
