#include "../FeedSmart_ESP32_1/portion_control.h"
#include <cassert>
#include <cstring>

int main() {
  using namespace portion;
  assert(continuousDispensing(200));
  assert(continuousDispensing(100.01));
  assert(!continuousDispensing(100));
  assert(!continuousDispensing(20));
  assert(!continuousDispensing(0));
  assert(!continuousDispensing(NAN));
  assert(bulkRunMs(200) == 5000);
  assert(bulkRunMs(300) == 6000);
  assert(bulkRunMs(2000) == 6000);
  assert(bulkRunMs(100) == 0);
  assert(bulkRunMs(NAN) == 0);
  // Motor-on hopper loss is not stationary or necessarily linear. The
  // progress estimate follows it while a one-sample vibration spike is held
  // by the median filter. Raw safety checks remain the caller's job.
  RunningProgress running;
  assert(running.add(1300, 100) == 1300);
  assert(running.add(1260, 200) < 1300);
  const double beforeSpike = running.add(1210, 300);
  const double afterSpike = running.add(1320, 400);
  assert(afterSpike < beforeSpike); // Median rejects the isolated rise.
  const double nonLinear = running.add(1160, 500);
  assert(isfinite(nonLinear) && nonLinear < afterSpike);
  assert(running.add(NAN, 600) != running.add(NAN, 600));
  assert(targetReached(190, 200));
  assert(targetReached(199.9, 200));
  assert(!targetReached(279.9, 300));
  assert(targetReached(280, 300));
  assert(targetReached(320, 300));
  assert(!targetReached(0, 20));
  assert(targetReached(200, 200));
  assert(targetReached(201, 200));
  assert(!targetReached(NAN, 200));
  assert(!targetReached(200, NAN));
  assert(!deadlineReached(100, 0, 0));
  assert(!deadlineReached(1099, 100, 1000));
  assert(deadlineReached(1100, 100, 1000));
  assert(deadlineReached(1101, 100, 1000));
  assert(!deadlineReached(5, UINT32_MAX - 10, 20));
  assert(deadlineReached(9, UINT32_MAX - 10, 20));
  assert(validate(7000, 500) == nullptr);
  assert(validate(500, 500) != nullptr);
  assert(validate(NAN, 500) != nullptr);
  assert(validate(7000, 0) != nullptr);
  assert(validate(7000, 2001) != nullptr);
  assert(validate(10000, 500) != nullptr);
  assert(!motorTimingFault(400, 400, 1));
  assert(!motorTimingFault(400, 500, 100));
  assert(motorTimingFault(400, 501, 1));
  assert(motorTimingFault(200, 200, 101));
  assert(motorTimingFault(200, 1922, 1));
  assert(timeLimitMs(250) == 125000);
  assert(timeLimitMs(20) == 30000);
  assert(timeLimitMs(2000) == maxRunMs);
  assert(timeLimitMs(NAN) == 30000);
  assert(fault(7000, 6500, 10000, 100, 125000) == nullptr);
  assert(!strcmp(fault(7000, NAN, 1000, 0, 125000), "scale unavailable"));
  assert(!strcmp(fault(7000, 6900, 125000, 0, 125000), "time limit reached"));
  assert(!strcmp(fault(7000, 7100, 1000, 0, 125000), "weight increased during feeding"));
  assert(!strcmp(fault(7000, 7000, 8000, 8000, 125000), "no feed flow"));
  assert(fault(7000, -1, 1000, 0, 125000) != nullptr);
  assert(!strcmp(stage(100.1).name, "fast"));
  assert(!strcmp(stage(100).name, "medium"));
  assert(!strcmp(stage(50.1).name, "medium"));
  assert(!strcmp(stage(50).name, "slow"));
  assert(!strcmp(stage(20).name, "slow"));
  assert(!strcmp(stage(19.9).name, "precision"));
  assert(!strcmp(stage(10).name, "precision"));
  assert(stage(0.1).onMs == 80 && stage(0.1).pwm == 170);
  assert(stage(0).onMs == 0 && stage(0).pwm == 0);
  assert(stage(-1).onMs == 0 && stage(NAN).pwm == 0);
  uint32_t previousOn = 0;
  unsigned previousPwm = 0;
  for (int remaining = 1; remaining <= 2000; ++remaining) {
    const auto selected = stage(remaining);
    assert(selected.onMs >= previousOn && selected.onMs <= 400);
    assert(selected.pwm >= previousPwm && selected.pwm <= 200);
    assert(selected.settleMs >= 300 && selected.settleMs <= 700);
    previousOn = selected.onMs;
    previousPwm = selected.pwm;
  }

  FlowTracker flow;
  assert(!flow.observe(1));
  assert(flow.boostLevel() == 0);
  assert(!flow.observe(2));
  assert(flow.boostLevel() == 1);
  auto boosted = boostedStage(22.8, flow.boostLevel());
  assert(boosted.onMs == 160 && boosted.pwm == 180 && boosted.settleMs == 500);
  assert(!flow.observe(3));
  assert(flow.boostLevel() == 2);
  boosted = boostedStage(22.8, flow.boostLevel());
  assert(boosted.onMs == 200 && boosted.pwm == 185);
  // A single spike is not confirmed; a subsequent drop does not reset flow.
  assert(!flow.observe(10));
  assert(flow.awaitingConfirmation && flow.boostLevel() == 0);
  assert(!flow.observe(3));
  assert(flow.boostLevel() == 2);
  assert(!flow.observe(7));
  assert(flow.observe(6));
  assert(flow.confirmedG == 6 && flow.boostLevel() == 0);
  assert(!flow.observe(7));
  assert(!flow.observe(8));
  assert(flow.boostLevel() == 1);
  assert(!flow.observe(14));
  assert(!flow.observe(11)); // Drops below candidate by over 2 g.
  assert(flow.boostLevel() == 2);
  assert(!flow.observe(NAN));
  assert(boostedStage(15, 2).onMs == 100);
  assert(boostedStage(19, 2).onMs == 120);
  assert(boostedStage(20, 2).onMs == 200);
  assert(boostedStage(100, 2).onMs == 280);
  assert(boostedStage(101, 2).onMs == 400);
  assert(boostedStage(101, 9).pwm == 200);
  assert(boostedStage(10, 2).onMs == 100);
  assert(boostedStage(0, 2).onMs == 0);
  assert(boostedStage(NAN, 2).onMs == 0);
}
