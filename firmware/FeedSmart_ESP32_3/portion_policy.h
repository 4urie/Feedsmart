#pragma once
#include <math.h>
#include <stdint.h>

namespace managed_portion {
constexpr float toleranceG = 20.0f;
enum class Outcome { underfed, success, overfed, unknown };
constexpr uint32_t localMotorTestMs = 60000;
// Calibrate this feeder independently using collected grams / motor-on seconds.
constexpr float dispenseGramsPerSecond = 100.0f / 3.0f;
constexpr uint32_t maxTimedDispenseMs = 90000;

inline uint32_t dispenseDurationMs(float requestedG) {
  if (!isfinite(requestedG) || requestedG < 20 || requestedG > 2000 ||
      !isfinite(dispenseGramsPerSecond) || dispenseGramsPerSecond <= 0) return 0;
  const float ms = requestedG * 1000.0f / dispenseGramsPerSecond;
  if (!isfinite(ms) || ms < 1 || ms > maxTimedDispenseMs) return 0;
  return uint32_t(ms + 0.5f);
}

inline bool localMotorTestAllowed(bool armed, bool pwmReady, bool idle,
                                  bool pendingResult, bool cutoffReady) {
  return !armed && pwmReady && idle && !pendingResult && cutoffReady;
}

inline float delivered(float baseline, float current, int direction) {
  return direction * (current - baseline);
}

inline Outcome classify(float actual, float requested) {
  if (!isfinite(actual) || !isfinite(requested) || requested < 20) return Outcome::unknown;
  if (actual < requested - toleranceG || actual <= 0) return Outcome::underfed;
  if (actual > requested + toleranceG) return Outcome::overfed;
  return Outcome::success;
}

inline uint32_t pulseDurationMs(float remaining) {
  return remaining > 100 ? 350 : 80;
}

inline bool deadlineReached(uint32_t now, uint32_t started, uint32_t duration) {
  return duration != 0 && uint32_t(now - started) >= duration;
}

inline bool timingFault(uint32_t elapsed, uint32_t planned) {
  return elapsed > planned + 100;
}
}
