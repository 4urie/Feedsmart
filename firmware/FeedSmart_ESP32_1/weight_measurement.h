#pragma once
#include <math.h>
#include <stdint.h>

namespace weight_measurement {
// Measurement/display settings only; never used by the live motor guard.
constexpr double emaTimeConstantMs = 250;
constexpr double displayThresholdG = 0.3;
constexpr double displayResolutionG = 0.1;
constexpr double stabilityRangeG = 0.5;
constexpr uint32_t stabilityDurationMs = 1000;
constexpr uint32_t staleMs = 750;
constexpr unsigned minimumSamples = 5;
constexpr uint32_t collectionTimeoutMs = 4000;
// Before the first calibration, grams are unknown. Commission this ADC limit.
constexpr double uncalibratedTareRangeCounts = 100;
constexpr bool serialDebug = false;
constexpr uint32_t debugIntervalMs = 500;

inline bool calibrationStable(double low, double high, double mean,
                              double offset, double savedFactor, double mass) {
  // A reference mass supplies its own gain so a bad saved factor is recoverable.
  const double gain = mass > 0 ? fabs((mean - offset) / mass) : fabs(savedFactor);
  if (mass > 0 && (!isfinite(gain) || gain <= 0.001 || fabs(mean - offset) < 100))
    return false;
  const double allowed = isfinite(gain) && gain > 0.001
    ? gain * stabilityRangeG : uncalibratedTareRangeCounts;
  return isfinite(low) && isfinite(high) && isfinite(mean) && high >= low &&
    high - low <= allowed;
}

class Stability {
 public:
  unsigned count = 0;
  uint32_t firstAt = 0, lastAt = 0;
  double low = 0, high = 0, mean = NAN;
  void reset() { *this = Stability(); }
  bool add(double value, uint32_t now, double range = stabilityRangeG) {
    if (!isfinite(value)) { reset(); return false; }
    if (count && now == lastAt) return stable(now);
    if (!count || uint32_t(now - lastAt) >= staleMs ||
        fmax(high, value) - fmin(low, value) > range) {
      count = 1; firstAt = lastAt = now; low = high = mean = value;
      return false;
    }
    lastAt = now;
    low = fmin(low, value); high = fmax(high, value);
    ++count;
    mean += (value - mean) / count;
    return stable(now);
  }
  bool stable(uint32_t now) const {
    return count >= minimumSamples && uint32_t(now - firstAt) >= stabilityDurationMs &&
      uint32_t(now - lastAt) < staleMs;
  }
};

class Pipeline {
 public:
  double raw = NAN, filtered = NAN, display = NAN;
  Stability stability;
  double hopperDisplay() const {
    if (displayCount < 10) return NAN;
    const double grams = displaySum / displayCount;
    return fabs(grams) < 1.5 ? 0.0 : grams;
  }
  void reset() { *this = Pipeline(); }
  bool fresh(uint32_t now) const { return count && uint32_t(now - at) < staleMs; }
  void add(double grams, uint32_t now) {
    if (!isfinite(grams)) { reset(); return; }
    if (count && now == at) return;
    if (count && !fresh(now)) reset();
    const uint32_t elapsed = count ? uint32_t(now - at) : 0;
    raw = grams;
    displaySum += grams - displaySamples[displayNext];
    displaySamples[displayNext] = grams;
    displayNext = (displayNext + 1) % 10;
    if (displayCount < 10) ++displayCount;
    stability.add(raw, now); // Raw range prevents EMA from hiding motion/drift.
    samples[next] = grams; next = (next + 1) % 3;
    if (count < 3) ++count;
    double median = grams;
    if (count == 3) {
      median = fmax(fmin(samples[0], samples[1]),
        fmin(fmax(samples[0], samples[1]), samples[2]));
    }
    if (!isfinite(filtered)) filtered = median;
    else filtered += (1.0 - exp(-double(elapsed) / emaTimeConstantMs)) * (median - filtered);
    if (!isfinite(display) || fabs(filtered - display) >= displayThresholdG)
      display = round(filtered / displayResolutionG) * displayResolutionG;
    at = now;
  }
 private:
  double displaySamples[10] = {}, displaySum = 0;
  unsigned displayNext = 0, displayCount = 0;
  double samples[3] = {};
  unsigned next = 0, count = 0;
  uint32_t at = 0;
};
}
