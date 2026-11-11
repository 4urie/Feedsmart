#include "../FeedSmart_ESP32_3/portion_policy.h"
#include <cassert>

int main() {
  using namespace managed_portion;
  assert(delivered(1000, 720, -1) == 280); // Hopper weight loss.
  assert(delivered(100, 380, 1) == 280);   // Tray weight gain.
  assert(classify(279.9f, 300) == Outcome::underfed);
  assert(classify(280, 300) == Outcome::success);
  assert(classify(320, 300) == Outcome::success);
  assert(classify(320.1f, 300) == Outcome::overfed);
  assert(classify(0, 20) == Outcome::underfed);
  assert(classify(1, 20) == Outcome::success);
  assert(classify(NAN, 300) == Outcome::unknown);
  assert(pulseDurationMs(101) == 350);
  assert(pulseDurationMs(100) == 80);
  assert(!deadlineReached(1349, 1000, 350));
  assert(deadlineReached(1350, 1000, 350));
  assert(deadlineReached(9, UINT32_MAX - 10, 20));
  assert(!timingFault(450, 350));
  assert(timingFault(451, 350));
  assert(localMotorTestMs == 60000);
  assert(localMotorTestAllowed(false, true, true, false, true));
  assert(!localMotorTestAllowed(true, true, true, false, true));
  assert(!localMotorTestAllowed(false, false, true, false, true));
  assert(!localMotorTestAllowed(false, true, false, false, true));
  assert(!localMotorTestAllowed(false, true, true, true, true));
  assert(!localMotorTestAllowed(false, true, true, false, false));
  assert(!deadlineReached(60999, 1000, localMotorTestMs));
  assert(deadlineReached(61000, 1000, localMotorTestMs));
  assert(deadlineReached(59989, UINT32_MAX - 10, localMotorTestMs));

  // A short settled delivery requires another pulse; delayed falling feed can
  // reach the band or overshoot and must be classified before further pulses.
  float baseline = 1000;
  float settled[] = {900, 755, 718};
  assert(classify(delivered(baseline, settled[0], -1), 300) == Outcome::underfed);
  assert(classify(delivered(baseline, settled[1], -1), 300) == Outcome::underfed);
  assert(classify(delivered(baseline, settled[2], -1), 300) == Outcome::success);
  assert(classify(delivered(baseline, 679, -1), 300) == Outcome::overfed);
}
