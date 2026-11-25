#include "../FeedSmart_ESP32_2/weight_measurement.h"
#include <cassert>
#include <cstdio>

using namespace weight_measurement;
int main() {
  Pipeline p;
  for (uint32_t t = 100; t <= 3000; t += 100) p.add(100 + (t % 300 ? 0.1 : -0.1), t);
  assert(p.stability.stable(3000));
  assert(fabs(p.filtered - 100) < 0.1);
  const double held = p.display;
  p.add(100.1, 3100);
  assert(p.display == held);
  const double beforeSpike = p.filtered;
  p.add(200, 3200);
  assert(fabs(p.filtered - beforeSpike) < 0.1); // Median rejects isolated spike.
  assert(!p.stability.stable(3200)); // Raw stability still sees it.
  for (uint32_t t = 3300; t <= 4500; t += 100) p.add(100, t);
  assert(p.stability.stable(4500));
  assert(!p.stability.stable(5250) && !p.fresh(5250));
  p.add(110, 5300); // Gap resets history rather than retaining a stale value.
  assert(p.filtered == 110 && p.display == 110 && !p.stability.stable(5300));
  p.reset();
  assert(!p.fresh(5300) && !isfinite(p.filtered));
  p.add(100, 100);
  p.add(100, 200);
  p.add(100, 300);
  p.add(102, 400);
  assert(p.filtered == 100); // First changed sample is held by median.
  p.add(102, 500);
  assert(p.filtered > 100 && p.filtered < 102 && p.display > 100);
  for (uint32_t t = 600; t <= 1600; t += 100) p.add(102, t);
  assert(p.stability.stable(1600) && p.stability.mean == 102);
  p.add(NAN, 1700);
  assert(!p.fresh(1700) && !p.stability.stable(1700));

  Pipeline hopper;
  for (uint32_t t = 100; t <= 900; t += 100) hopper.add(-1.0, t);
  assert(!isfinite(hopper.hopperDisplay()));
  hopper.add(-1.0, 1000);
  assert(hopper.hopperDisplay() == 0.0 && hopper.raw == -1.0);
  hopper.add(24.0, 1100);
  assert(hopper.hopperDisplay() == 1.5);
  hopper.add(NAN, 1200);
  assert(!isfinite(hopper.hopperDisplay()));

  Stability s;
  for (unsigned i = 0; i < 100; ++i) s.add(100, 100); // Reused timestamp isn't fresh.
  assert(s.count == 1 && !s.stable(1100));
  s.reset();
  for (uint32_t t = 0; t <= 4000; t += 100) {
    s.add(100 + t * 0.001, t);
    assert(!s.stable(t)); // Cumulative drift exceeds range despite small increments.
  }
  s.reset();
  for (uint32_t i = 0; i <= 10; ++i) s.add(100, UINT32_MAX - 499 + i * 100);
  assert(s.stable(500));

  assert(calibrationStable(1000, 1040, 1020, 0, 100, 0));
  assert(!calibrationStable(1000, 1060, 1030, 0, 100, 0));
  assert(calibrationStable(1000, 1100, 1050, 0, 0, 0));
  assert(!calibrationStable(1000, 1101, 1050, 0, 0, 0));
  assert(calibrationStable(99980, 100020, 100000, 0, 0.01, 1000));
  assert(calibrationStable(-100020, -99980, -100000, 0, 0.01, 1000));
  assert(!calibrationStable(99900, 100100, 100000, 0, 99999, 1000));
  assert(!calibrationStable(0, 0, 0, 0, 100, 1000));
  puts("Weight measurement tests passed.");
}
