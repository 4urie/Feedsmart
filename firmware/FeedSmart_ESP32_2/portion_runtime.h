#pragma once
#include "portion_control.h"

// Feeder 1's portion policy, driven without blocking Serial or the main loop.
namespace feeder2_portion {
inline double delivered(double baseline, double weight, int direction) {
  return direction * (weight - baseline);
}

inline const char* weightFault(double baseline, double weight, int direction) {
  if (!isfinite(weight)) return "scale unavailable";
  if (direction == -1) return portion::fault(baseline, weight, 0, 0, 1);
  if (weight < 0 || delivered(baseline, weight, direction) < -50)
    return "tray weight fault during feeding";
  return nullptr;
}

struct Guard {
  bool measured = false;
  bool sampleValid = false;
  uint32_t sampleAt = 0, portionAt = 0, limit = 0, progressAt = 0;
  double weight = NAN, baseline = NAN, target = 0;
  int direction = -1;
};

struct Cutoff { bool stop; int fault; };
inline Cutoff cutoff(uint32_t now, uint32_t motorAt, uint32_t planned,
                     const Guard& guard) {
  int fault = 0;
  if (guard.measured) {
    if (!guard.sampleValid || !isfinite(guard.weight) ||
        uint32_t(now - guard.sampleAt) >= 750) fault = 2;
    else if (portion::deadlineReached(now, guard.portionAt, guard.limit)) fault = 4;
    else if (weightFault(guard.baseline, guard.weight, guard.direction)) fault = 5;
    else if (uint32_t(now - guard.progressAt) >= 8000) fault = 6;
  }
  const bool reached = guard.measured && guard.sampleValid &&
    portion::targetReached(delivered(guard.baseline, guard.weight, guard.direction), guard.target);
  return {fault != 0 || portion::deadlineReached(now, motorAt, planned) || reached, fault};
}

inline const char* cutoffReason(int fault) {
  switch (fault) {
    case 1: return "motor timing fault";
    case 2: return "scale unavailable";
    case 4: return "time limit reached";
    case 5: return "weight fault during feeding";
    case 6: return "no feed flow";
    default: return nullptr;
  }
}

enum class Action { none, start, stop, finished };
struct Decision {
  Action action = Action::none;
  uint8_t pwm = 0;
  uint32_t duration = 0;
};

class Controller {
 public:
  enum class Phase { baseline, running, settling, measure, retry, done };
  Phase phase = Phase::done;
  Guard guard;
  portion::FlowTracker flow;
  portion::Stage stage = portion::stage(0);
  double actual = 0;
  bool hasSettledMeasurement = false;
  bool measuredValid = false, success = false, bulk = false;
  const char* reason = nullptr;

  void begin(double target, int direction, uint32_t now) {
    *this = Controller();
    guard.target = target;
    guard.direction = direction;
    guard.limit = portion::timeLimitMs(target);
    guard.sampleAt = phaseAt = now;
    phase = Phase::baseline;
    if (!isfinite(target) || target < 20 || target > 2000 ||
        (direction != -1 && direction != 1)) fail("invalid amount or scale mode");
  }

  // ready means one NEW valid HX711 conversion; invalid means saturation or NaN.
  Decision update(uint32_t now, bool ready, double weight, bool invalid,
                  bool motorRunning, uint32_t motorStoppedAt, const char* motorFault) {
    if (phase == Phase::done) return {Action::finished};
    if (motorFault) return fail(motorFault, true);
    if (invalid || (ready && !isfinite(weight))) return fail("scale unavailable", true);
    if (ready) {
      guard.sampleValid = true;
      guard.weight = weight;
      guard.sampleAt = now;
    }
    if (uint32_t(now - guard.sampleAt) >= 750) return fail("scale unavailable", true);
    if (guard.measured && portion::deadlineReached(now, guard.portionAt, guard.limit))
      return fail("time limit reached");

    if (phase == Phase::running) {
      if (ready) {
        const char* fault = weightFault(guard.baseline, weight, guard.direction);
        if (fault) return fail(fault, true);
      }
      if (uint32_t(now - guard.progressAt) >= 8000) return fail("no feed flow", true);
      if (!motorRunning || portion::deadlineReached(now, phaseAt, runMs) ||
          (ready && portion::targetReached(delivered(guard.baseline, weight, guard.direction), guard.target))) {
        phase = Phase::settling;
        phaseAt = motorRunning ? now : motorStoppedAt;
        return {Action::stop};
      }
      if (bulk && ready) {
        values[count] = weight;
        times[count] = now;
        sum += weight;
        if (++count == 5) {
          double deviation;
          if (!portion::runningBatchStable(values, times, deviation))
            return fail("scale unstable during continuous dispensing", true);
          observe(delivered(guard.baseline, sum / count, guard.direction), now);
          resetSamples();
        }
      }
      return {};
    }
    if (phase == Phase::settling || phase == Phase::retry) {
      const uint32_t wait = phase == Phase::retry ? 500 : bulk ? 700 : stage.settleMs;
      if (uint32_t(now - phaseAt) >= wait) {
        phase = guard.measured ? Phase::measure : Phase::baseline;
        phaseAt = now;
        resetSamples(); // Discard conversions acquired before settling ended.
      }
      return {};
    }
    if (uint32_t(now - phaseAt) >= 4000) return fail("scale unavailable or unstable", true);
    if (!ready) return {};
    low = fmin(low, weight);
    high = fmax(high, weight);
    sum += weight;
    if (++count < 5) return {};
    const double average = sum / count;
    const bool stable = high - low <= 35;
    resetSamples();
    if (!stable) {
      if (retried) return fail("scale unavailable or unstable", true);
      retried = true;
      phase = Phase::retry;
      phaseAt = now;
      return {};
    }
    if (phase == Phase::baseline) {
      const char* fault = guard.direction == -1 ? portion::validate(average, guard.target) :
        average < 0 ? "invalid tray baseline" : nullptr;
      if (fault) return fail(fault, true);
      guard.baseline = average;
      guard.portionAt = guard.progressAt = now;
      guard.measured = true;
    } else {
      const char* fault = weightFault(guard.baseline, average, guard.direction);
      if (fault) return fail(fault, true);
      actual = fmax(0.0, delivered(guard.baseline, average, guard.direction));
      hasSettledMeasurement = true;
      measuredValid = true;
      observe(actual, now);
      if (portion::targetReached(actual, guard.target)) {
        success = actual <= guard.target + portion::toleranceG;
        reason = success ? "target reached" : "amount exceeded tolerance";
        phase = Phase::done;
        return {Action::finished};
      }
      if (uint32_t(now - guard.progressAt) >= 8000) return fail("no feed flow");
    }
    const double remaining = guard.target - actual;
    bulk = portion::continuousDispensing(remaining);
    stage = bulk ? portion::stage(remaining) : portion::boostedStage(remaining, flow.boostLevel());
    runMs = bulk ? portion::bulkRunMs(remaining) : stage.onMs;
    phase = Phase::running;
    phaseAt = now;
    retried = false;
    measuredValid = false; // Actual delivery is unknown while feed is moving.
    resetSamples();
    return {Action::start, stage.pwm, runMs};
  }

 private:
  uint32_t phaseAt = 0, runMs = 0;
  int count = 0;
  double sum = 0, low = INFINITY, high = -INFINITY, values[5] = {};
  uint32_t times[5] = {};
  bool retried = false;

  void resetSamples() { count = 0; sum = 0; low = INFINITY; high = -INFINITY; }
  void observe(double amount, uint32_t now) {
    if (flow.observe(amount)) guard.progressAt = now;
  }
  Decision fail(const char* message, bool unknown = false) {
    if (unknown) measuredValid = false;
    success = false;
    reason = message;
    phase = Phase::done;
    return {Action::finished};
  }
};
}
