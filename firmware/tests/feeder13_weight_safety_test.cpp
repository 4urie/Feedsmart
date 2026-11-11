#include "../FeedSmart_ESP32_1/weight_measurement.h"
#include "../FeedSmart_ESP32_1/motor_cutoff.h"
#include "../FeedSmart_ESP32_1/scale_setup.h"
#include "../FeedSmart_ESP32_3/portion_policy.h"
#include <cassert>
#include <cstdio>

int main() {
  using weight_measurement::Pipeline;
  Pipeline p;
  // Require a full second of actual conversions before starting a portion.
  for (uint32_t t = 100; t <= 1000; t += 100) {
    p.add(5000 + (t % 200 ? -0.1 : 0.1), t);
    assert(!p.stability.stable(t));
  }
  p.add(5000, 1100);
  assert(p.stability.stable(1100));
  // One raw crossing must stop Feeder 1 even while display/EMA lag.
  p.add(4720, 1200);
  assert(p.filtered > 4900 && p.display > 4900);
  auto cutoff = portion::cutoffDecision(1200, 1100, 6000, 1100, 30000,
    false, true, 1200, p.raw, 5000, 300, 1100);
  assert(cutoff.stop && cutoff.fault == 0);
  // Feeder 3's loop makes its decision from the same raw crossing.
  assert(managed_portion::classify(
    managed_portion::delivered(5000, float(p.raw), -1), 300) ==
    managed_portion::Outcome::success);
  assert(managed_portion::classify(
    managed_portion::delivered(5000, float(p.filtered), -1), 300) ==
    managed_portion::Outcome::underfed);

  // A new post-stop window cannot inherit a prior stable result; settling food
  // resets stability and can exceed the tolerance after the live cutoff.
  p.reset();
  for (uint32_t t = 2000; t <= 2500; t += 100) p.add(4720, t);
  p.add(4670, 2600);
  assert(!p.stability.stable(2600));
  for (uint32_t t = 2700; t <= 3600; t += 100) p.add(4670, t);
  assert(p.stability.stable(3600));
  assert(managed_portion::classify(
    managed_portion::delivered(5000, float(p.stability.mean), -1), 300) ==
    managed_portion::Outcome::overfed);

  // Fixed nominal tare gain remains usable even if the stored gain is wrong.
  assert(scaleSetup::stableTareForMeasurement(100, 0.5));
  assert(!scaleSetup::stableTareForMeasurement(110, 0.5));
  assert(scaleSetup::stableReferenceForMeasurement(100, -210.71, 0.5));
  assert(!scaleSetup::stableReferenceForMeasurement(110, -210.71, 0.5));
  assert(!scaleSetup::stableReferenceForMeasurement(0, 0, 0.5));
  puts("Feeder 1 and 3 weight safety tests passed.");
}
