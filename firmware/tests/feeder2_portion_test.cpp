#include "../FeedSmart_ESP32_2/portion_runtime.h"
#include <cassert>
#include <cstring>
#include <cstdio>
#include <initializer_list>

using namespace feeder2_portion;

struct Simulation {
  Controller controller;
  uint32_t now = 0, motorAt = 0, motorOffAt = 0, duration = 0;
  double weight = 1000, rate = 100;
  bool running = false;
  int mode = -1, fault = 0, starts = 0, stops = 0;
  bool sawBulk = false, sawMedium = false, sawSlow = false;

  Simulation(double target = 300, int direction = -1, uint32_t start = 0)
      : now(start), mode(direction) {
    controller.begin(target, mode, now);
  }
  void step(bool ready = true, bool invalid = false) {
    now += 100;
    if (running) {
      weight += mode * rate * 0.1;
      auto safety = cutoff(now, motorAt, duration, controller.guard);
      if (safety.stop) {
        running = false;
        motorOffAt = now;
        fault = safety.fault;
        ++stops;
      }
    }
    const auto decision = controller.update(now, ready, weight, invalid,
      running, motorOffAt, cutoffReason(fault));
    if (decision.action == Action::start) {
      assert(!running);
      assert(controller.guard.sampleValid);
      assert(controller.guard.measured);
      assert(!controller.measuredValid);
      assert(!cutoff(now, now, decision.duration, controller.guard).stop);
      motorAt = now;
      duration = decision.duration;
      running = true;
      ++starts;
      sawBulk |= controller.bulk;
      sawMedium |= !strcmp(controller.stage.name, "medium");
      sawSlow |= !strcmp(controller.stage.name, "slow");
    } else if (decision.action == Action::stop || decision.action == Action::finished) {
      if (running) { motorOffAt = now; ++stops; }
      running = false;
    }
  }
  void run(int ticks = 2000) {
    while (controller.phase != Controller::Phase::done && ticks-- > 0) step();
    assert(controller.phase == Controller::Phase::done);
    assert(!running);
  }
};

int main() {
  // Full hopper/tray portions stop on a live threshold, then confirm settled grams.
  for (int direction : {-1, 1}) {
    Simulation sim(300, direction);
    sim.run();
    assert(sim.controller.success && sim.controller.measuredValid);
    assert(sim.controller.actual >= 280 && sim.controller.actual <= 320);
    assert(sim.sawBulk);
    assert(sim.starts == sim.stops);
  }
  // Smaller portions use medium -> slow pulses without losing progress.
  Simulation staged(100);
  staged.rate = 30;
  staged.run();
  assert(staged.controller.success);
  assert(!staged.sawBulk && staged.sawMedium && staged.sawSlow);

  Simulation noFlow;
  noFlow.rate = 0;
  noFlow.run();
  assert(!noFlow.controller.success);
  assert(!strcmp(noFlow.controller.reason, "no feed flow"));

  // A failed motor run preserves an earlier settled sample as historical data,
  // while the final amount remains unknown.
  Simulation partial;
  partial.rate = 30;
  while (!partial.controller.hasSettledMeasurement) partial.step();
  const double lastSettled = partial.controller.actual;
  assert(lastSettled > 0 && partial.running);
  partial.fault = 6;
  partial.step();
  assert(!partial.controller.success && !partial.controller.measuredValid);
  assert(partial.controller.hasSettledMeasurement && partial.controller.actual == lastSettled);
  assert(!strcmp(partial.controller.reason, "no feed flow"));
  partial.controller.begin(300, -1, partial.now);
  assert(!partial.controller.hasSettledMeasurement); // Never reuse a prior command's reading.

  Simulation insufficient;
  insufficient.weight = 310; // Feeder 1 requires target + 20 g in a hopper.
  insufficient.run();
  assert(insufficient.starts == 0 && !insufficient.controller.success);

  Simulation overloaded;
  overloaded.weight = 9600;
  overloaded.run();
  assert(overloaded.starts == 0 && !overloaded.controller.success);

  Simulation saturated;
  for (int i = 0; i < 5; ++i) saturated.step();
  assert(saturated.running);
  saturated.step(true, true);
  assert(!saturated.running && !saturated.controller.measuredValid);
  assert(!saturated.controller.hasSettledMeasurement);
  assert(!saturated.controller.success);

  Simulation disconnected;
  for (int i = 0; i < 5; ++i) disconnected.step();
  for (int i = 0; i < 8; ++i) disconnected.step(false);
  assert(!disconnected.running && !disconnected.controller.measuredValid);
  assert(!strcmp(disconnected.controller.reason, "scale unavailable"));

  Simulation wrongDirection;
  wrongDirection.rate = -100;
  wrongDirection.run();
  assert(!wrongDirection.controller.success && !wrongDirection.controller.measuredValid);

  Simulation overshoot;
  overshoot.rate = 2000;
  overshoot.run();
  assert(!overshoot.controller.success && overshoot.controller.measuredValid);
  assert(overshoot.controller.actual > 320);
  assert(!strcmp(overshoot.controller.reason, "amount exceeded tolerance"));

  // A live target is provisional: falling feed can overshoot while the motor is off.
  Simulation falling;
  while (falling.controller.phase != Controller::Phase::settling) falling.step();
  assert(!falling.running && !falling.controller.measuredValid);
  falling.weight = 650;
  falling.run();
  assert(falling.controller.actual == 350 && !falling.controller.success);
  assert(falling.starts == 1);

  Simulation noisyBulk;
  for (int i = 0; i < 5; ++i) noisyBulk.step();
  noisyBulk.rate = 0;
  for (double weight : {990.0, 980.0, 900.0, 960.0, 950.0}) {
    noisyBulk.weight = weight;
    noisyBulk.step();
  }
  assert(!noisyBulk.running && !noisyBulk.controller.measuredValid);
  assert(!strcmp(noisyBulk.controller.reason, "scale unstable during continuous dispensing"));

  // A task-latched motor fault cannot be turned into a successful settled result.
  Simulation timing;
  for (int i = 0; i < 5; ++i) timing.step();
  timing.fault = 1;
  timing.step();
  assert(!timing.running && !timing.controller.success && !timing.controller.measuredValid);

  // Timeout remains a hard fault even if the last sample reaches the target.
  Simulation timeout;
  for (int i = 0; i < 5; ++i) timeout.step();
  const uint32_t deadline = timeout.controller.guard.portionAt + timeout.controller.guard.limit;
  const auto expired = timeout.controller.update(deadline, true, 700, false, true, 0, nullptr);
  assert(expired.action == Action::finished && !timeout.controller.success);
  assert(!strcmp(timeout.controller.reason, "time limit reached"));

  // One unstable baseline is retried with the motor off, a second fails.
  Simulation retry;
  for (int i = 0; i < 5; ++i) { retry.weight = 1000 + (i % 2) * 40; retry.step(); }
  assert(retry.controller.phase == Controller::Phase::retry && retry.starts == 0);
  for (int i = 0; i < 5; ++i) retry.step();
  assert(retry.controller.phase == Controller::Phase::baseline);
  retry.weight = 1000;
  retry.run();
  assert(retry.controller.success);

  Simulation unstable;
  for (int i = 0; i < 5; ++i) { unstable.weight = 1000 + (i % 2) * 40; unstable.step(); }
  for (int i = 0; i < 5; ++i) unstable.step();
  for (int i = 0; i < 5; ++i) { unstable.weight = 1000 + (i % 2) * 40; unstable.step(); }
  assert(unstable.starts == 0 && !unstable.controller.success);
  assert(unstable.controller.phase == Controller::Phase::done);

  Simulation wrap(300, -1, UINT32_MAX - 999);
  wrap.run();
  assert(wrap.controller.success);

  // Independent cutoff still works if the main loop no longer updates.
  Simulation stalled;
  for (int i = 0; i < 5; ++i) stalled.step();
  assert(cutoff(stalled.now + 750, stalled.motorAt, stalled.duration, stalled.controller.guard).fault == 2);
  auto guard = stalled.controller.guard;
  guard.sampleAt = guard.portionAt + guard.limit;
  assert(cutoff(guard.sampleAt, stalled.motorAt, stalled.duration, guard).fault == 4);
  guard = stalled.controller.guard;
  guard.sampleAt = guard.progressAt + 8000;
  assert(cutoff(guard.sampleAt, stalled.motorAt, stalled.duration, guard).fault == 6);
  guard = stalled.controller.guard;
  guard.weight = guard.baseline - guard.target + 20;
  assert(cutoff(stalled.now, stalled.motorAt, stalled.duration, guard).stop);

  // Timed diagnostics use only their motor window, not a fabricated weight.
  Guard timed;
  assert(!cutoff(2999, 0, 3000, timed).stop);
  assert(cutoff(3000, 0, 3000, timed).stop);
  assert(cutoff(3000, 0, 3000, timed).fault == 0);
  puts("Feeder 2 portion simulations passed.");
}
