#pragma once
#include <math.h>
#include <stdint.h>

enum class ScaleBatchResult { stable, unstable, unavailable };

// Hopper weight-loss controller. Motor is off while settled samples are taken.
namespace portion {
constexpr double toleranceG = 20;
constexpr double continuousCutoffG = 100;
// Calibrate this feeder independently using collected grams / motor-on seconds.
constexpr double dispenseGramsPerSecond = 100.0 / 3.0;
constexpr uint32_t maxTimedDispenseMs = 90000;
inline uint32_t dispenseDurationMs(double requestedG) {
  if (!isfinite(requestedG) || requestedG < 20 || requestedG > 2000 ||
      !isfinite(dispenseGramsPerSecond) || dispenseGramsPerSecond <= 0) return 0;
  const double ms = requestedG * 1000.0 / dispenseGramsPerSecond;
  if (!isfinite(ms) || ms < 1 || ms > maxTimedDispenseMs) return 0;
  return uint32_t(ms + 0.5);
}
inline bool continuousDispensing(double remainingG) {
  return isfinite(remainingG) && remainingG > continuousCutoffG;
}
// Commissioning durations: 200 g -> 5 s, 300 g -> 6 s, capped at 6 s.
inline uint32_t bulkRunMs(double remainingG) {
  if (!continuousDispensing(remainingG)) return 0;
  return uint32_t(fmin(6000.0, 3000.0 + remainingG * 10.0));
}
// Motor-on readings are expected to move and can be non-linear as feed first
// catches, then falls. Filter only the no-flow progress estimate; callers keep
// raw readings for invalid-sensor, direction and target-cutoff safety checks.
class RunningProgress {
 public:
  void reset() { *this = RunningProgress(); }

  double add(double grams, uint32_t now) {
    if (!isfinite(grams)) { reset(); return NAN; }
    if (count && now == at) return filtered;
    const uint32_t elapsed = count ? uint32_t(now - at) : 0;
    samples[next] = grams;
    next = (next + 1) % 3;
    if (count < 3) ++count;
    double median = grams;
    if (count == 3) {
      median = fmax(fmin(samples[0], samples[1]),
                    fmin(fmax(samples[0], samples[1]), samples[2]));
    }
    if (!isfinite(filtered)) filtered = median;
    else {
      constexpr double timeConstantMs = 250;
      filtered += (1.0 - exp(-double(elapsed) / timeConstantMs)) *
          (median - filtered);
    }
    at = now;
    return filtered;
  }

 private:
  double samples[3] = {};
  double filtered = NAN;
  unsigned count = 0, next = 0;
  uint32_t at = 0;
};
inline bool targetReached(double deliveredG, double targetG) {
  return isfinite(deliveredG) && isfinite(targetG) && targetG > 0 && deliveredG > 0 &&
         deliveredG >= targetG - toleranceG;
}
inline bool deadlineReached(uint32_t now, uint32_t started, uint32_t limit) {
  return limit && uint32_t(now - started) >= limit;
}
// Commissioning estimate: 2 g/s overall, including settling and sampling.
// The observed test was about 95 g in 34 s; this allows margin without
// pretending to know the auger's motor-on flow rate.
constexpr uint32_t maxRunMs = 180000;
inline bool motorTimingFault(uint32_t plannedMs, uint32_t loopMs,
                             uint32_t stopCallMs) {
  return loopMs > plannedMs + 100 || stopCallMs > 100;
}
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
struct Stage {
  const char* name;
  uint8_t pwm;
  uint32_t onMs;
  uint32_t settleMs;
};
inline Stage stage(double remainingG) {
  if (!isfinite(remainingG) || remainingG <= 0) return {"stop", 0, 0, 0};
  if (remainingG > 100) return {"fast", 200, 400, 300};
  if (remainingG > 50) return {"medium", 190, 200, 400};
  if (remainingG >= 20) return {"slow", 180, 120, 500};
  return {"precision", 170, 80, 700};
}

// Call only after a valid, stable five-sample batch. The watchdog is reset
// only after two consecutive batches confirm the same cumulative loss.
struct FlowTracker {
  double confirmedG = 0;
  double candidateG = 0;
  uint8_t slowCycles = 0;
  bool awaitingConfirmation = false;

  bool observe(double deliveredG) {
    if (!isfinite(deliveredG)) return false;
    if (deliveredG > confirmedG + 5) {
      if (awaitingConfirmation && deliveredG >= candidateG - 2) {
        confirmedG = deliveredG;
        slowCycles = 0;
        awaitingConfirmation = false;
        return true;
      }
      awaitingConfirmation = true;
      candidateG = deliveredG;
    } else {
      awaitingConfirmation = false;
    }
    if (slowCycles < 3) ++slowCycles;
    return false;
  }

  uint8_t boostLevel() const {
    if (awaitingConfirmation || slowCycles < 2) return 0;
    return slowCycles >= 3 ? 2 : 1;
  }
};

inline Stage boostedStage(double remainingG, uint8_t level) {
  Stage selected = stage(remainingG);
  if (!selected.onMs || !level) return selected;
  if (level > 2) level = 2;
  // Near the target, cap extra ON time more tightly to limit overshoot.
  const uint32_t cap = remainingG <= 15 ? 100 : remainingG < 20 ? 120 :
                       remainingG <= 50 ? 200 : remainingG <= 100 ? 280 : 400;
  const uint32_t boostedOn = selected.onMs + uint32_t(level) * 40;
  selected.onMs = boostedOn < cap ? boostedOn : cap;
  if (level >= 2 && selected.pwm < 200) {
    selected.pwm = uint8_t(selected.pwm + 5 > 200 ? 200 : selected.pwm + 5);
  }
  return selected;
}
}
