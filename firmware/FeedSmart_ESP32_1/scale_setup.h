#pragma once
#include <math.h>

namespace scaleSetup {
// Setup-only limit: about 19 g at this installation's nominal 210.71 counts/g.
// Never use a possibly incorrect saved gain to decide whether tare is stable.
constexpr double tareSpreadCounts = 4000;
inline bool stableTare(double spread) {
  return isfinite(spread) && spread >= 0 && spread <= tareSpreadCounts;
}
inline bool responsive(double delta, double spread) {
  return isfinite(delta) && isfinite(spread) && spread >= 0 &&
         fabs(delta) >= 100 && fabs(delta) >= 10 * spread;
}
inline bool stableReference(double spread, double factor) {
  return isfinite(spread) && spread >= 0 && isfinite(factor) &&
         fabs(factor) >= 0.001 && fabs(factor) <= 1000000 &&
         spread / fabs(factor) <= 20;
}
}
