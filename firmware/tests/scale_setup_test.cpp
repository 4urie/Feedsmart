#include "../FeedSmart_ESP32_1/scale_setup.h"
#include <cassert>
#include <limits>

int main() {
  using namespace scaleSetup;
  // Tare does not depend on the corrupt gain that exaggerated the weight.
  const double badSavedGain = 0.278;
  assert(1000 / badSavedGain > 20); // The old setup gate rejected this batch.
  assert(stableTare(1000));
  assert(stableTare(4000));
  assert(!stableTare(4001));
  // A 1.1 kg reference can recover either polarity using its own gain.
  const double delta = 1100 * 210.71;
  assert(responsive(delta, 1000));
  assert(stableReference(1000, delta / 1100));
  assert(responsive(-delta, 1000));
  assert(stableReference(1000, -delta / 1100));
  // Missing load response and noisy/drifting samples must not create a gain.
  assert(!responsive(0, 0));
  assert(!responsive(99, 0));
  assert(!responsive(1000, 101));
  assert(!stableReference(5000, 210.71));
  assert(!stableReference(1000, 0.01));
  assert(!stableReference(1, 0));
  assert(!stableReference(1, std::numeric_limits<double>::quiet_NaN()));
  assert(!stableTare(std::numeric_limits<double>::infinity()));
}
