#pragma once
#include <math.h>
#include <stdint.h>

namespace managed_portion {
constexpr float toleranceG = 20.0f;
enum class Outcome { underfed, success, overfed, unknown };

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
