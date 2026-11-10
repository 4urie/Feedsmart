#include "../FeedSmart_ESP32_2/feed_level.h"
#include <cassert>
#include <cmath>

int main() {
  FeedLevelSample sample;
  assert(!sample.fresh(0));
  sample.update(450100, 100, 100, true, -1, 1000);
  assert(sample.fresh(1000) && fabs(sample.kg - 4.5) < 0.001);
  assert(sample.fresh(6000) && !sample.fresh(6001));
  sample.update(450100, 100, 100, true, 1, 1000);
  assert(!sample.fresh(1000)); // A tray is not a hopper inventory.
  sample.update(450100, 100, 100, false, -1, 1000);
  assert(!sample.fresh(1000));
  sample.update(8388600, 100, 100, true, -1, 1000);
  assert(!sample.fresh(1000));
  sample.update(99, 100, 100, true, -1, 1000);
  assert(!sample.fresh(1000));
  sample.update(100, 100, 100, true, -1, UINT32_MAX - 1000);
  assert(sample.fresh(0)); // millis() rollover.
  sample.update(-449900, 100, -100, true, -1, 1000);
  assert(sample.fresh(1000) && fabs(sample.kg - 4.5) < 0.001);
}
