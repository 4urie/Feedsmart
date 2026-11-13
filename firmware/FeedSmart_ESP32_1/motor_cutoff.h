#pragma once
#include "portion_control.h"

namespace portion {
struct CutoffDecision { bool stop; int fault; };
constexpr double overweightFaultMarginG = 50.0;
constexpr uint8_t overweightFaultSamples = 3;

// Ignore isolated positive load-cell spikes caused by motor vibration. Each
// count represents a distinct HX711 conversion, never a cutoff-task iteration.
class WeightFaultMonitor {
 public:
  bool update(uint32_t motorStartedAt, uint32_t sampleAt, bool sampleValid,
              double weightG, double baselineG) {
    if (!initialized || startedAt != motorStartedAt) {
      initialized = true;
      startedAt = motorStartedAt;
      hasSample = false;
      highSamples = 0;
    }
    if (!sampleValid || !isfinite(weightG) || (hasSample && sampleAt == lastSampleAt))
      return highSamples >= overweightFaultSamples;
    if (static_cast<int32_t>(sampleAt - motorStartedAt) < 0) return false;

    hasSample = true;
    lastSampleAt = sampleAt;
    if (weightG > baselineG + overweightFaultMarginG) {
      if (highSamples < overweightFaultSamples) ++highSamples;
    } else {
      highSamples = 0;
    }
    return highSamples >= overweightFaultSamples;
  }

 private:
  bool initialized = false, hasSample = false;
  uint32_t startedAt = 0, lastSampleAt = 0;
  uint8_t highSamples = 0;
};

constexpr uint32_t minLocalJogMs = 250;
constexpr uint32_t maxLocalJogMs = 60000;
constexpr uint32_t localJogMs = maxLocalJogMs; // Default serial jog duration.
inline const char* localJogBlockReason(bool stopRequested, bool pendingResult,
                                      bool storageReady, bool cutoffReady) {
  if (stopRequested) return "emergency stop is latched; send resume, then jog 1";
  if (pendingResult) return "a claimed app command/result is unresolved; wait for result synchronization";
  if (!storageReady) return "command storage is unavailable";
  if (!cutoffReady) return "motor deadline task is unavailable";
  return nullptr;
}
inline bool localJogAllowed(bool stopRequested, bool pendingResult,
                            bool storageReady, bool cutoffReady) {
  // Local jogging is valid whether app feeding is enabled or disabled.
  // Scale availability and stability are deliberately not prerequisites.
  return localJogBlockReason(stopRequested, pendingResult, storageReady, cutoffReady) == nullptr;
}
inline CutoffDecision localJogCutoff(uint32_t now, uint32_t started,
                                    uint32_t planned, bool emergency) {
  return {emergency || deadlineReached(now, started, planned), emergency ? 3 : 0};
}
// Pure policy shared by the independent task and native regression tests.
inline CutoffDecision cutoffDecision(uint32_t now, uint32_t started,
    uint32_t planned, uint32_t portionAt, uint32_t portionLimit,
    bool emergency, bool sampleValid, uint32_t sampleAt, double weightG,
    double baselineG, double targetG, uint32_t progressAt,
    bool overweightFaultConfirmed = true) {
  int fault = 0;
  if (emergency) fault = 3;
  else if (!sampleValid || !isfinite(weightG) || uint32_t(now - sampleAt) >= 750) fault = 2;
  else if (deadlineReached(now, portionAt, portionLimit)) fault = 4;
  else if (weightG < 0 ||
           (weightG > baselineG + overweightFaultMarginG && overweightFaultConfirmed)) fault = 5;
  else if (uint32_t(now - progressAt) >= 8000) fault = 6;
  const bool reached = sampleValid && targetReached(baselineG - weightG, targetG);
  return {fault != 0 || deadlineReached(now, started, planned) || reached, fault};
}
}
