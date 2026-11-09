#pragma once
#include "portion_control.h"

namespace portion {
struct CutoffDecision { bool stop; int fault; };
// Pure policy shared by the independent task and native regression tests.
inline CutoffDecision cutoffDecision(uint32_t now, uint32_t started,
    uint32_t planned, uint32_t portionAt, uint32_t portionLimit,
    bool emergency, bool sampleValid, uint32_t sampleAt, double weightG,
    double baselineG, double targetG, uint32_t progressAt) {
  int fault = 0;
  if (emergency) fault = 3;
  else if (!sampleValid || !isfinite(weightG) || uint32_t(now - sampleAt) >= 750) fault = 2;
  else if (deadlineReached(now, portionAt, portionLimit)) fault = 4;
  else if (weightG < 0 || weightG > baselineG + 50) fault = 5;
  else if (uint32_t(now - progressAt) >= 8000) fault = 6;
  const bool reached = sampleValid && targetReached(baselineG - weightG, targetG);
  return {fault != 0 || deadlineReached(now, started, planned) || reached, fault};
}
}
