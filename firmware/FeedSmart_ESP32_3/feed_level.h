#pragma once
#include <math.h>
#include <stdint.h>

// A feed level requires a fresh calibrated hopper measurement, not a tray.
struct FeedLevelSample {
  float kg = 0;
  uint32_t at = 0;
  bool valid = false;

  void update(long raw, long offset, float factor, bool tared, int mode,
              uint32_t now) {
    valid = tared && mode == -1 && isfinite(factor) && fabsf(factor) > 0.001f &&
            raw > -8388600L && raw < 8388600L;
    if (!valid) return;
    const double measured = (double(raw) - offset) / factor / 1000.0;
    valid = isfinite(measured) && measured >= 0;
    if (valid) { kg = float(measured); at = now; }
  }

  bool fresh(uint32_t now) const {
    return valid && uint32_t(now - at) <= 5000;
  }
};
