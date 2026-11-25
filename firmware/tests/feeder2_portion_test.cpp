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
      if (controller.bulk) assert(decision.pwm == 220);
      else if (!strcmp(controller.stage.name, "medium")) assert(decision.pwm == 205 || decision.pwm == 210);
      else if (!strcmp(controller.stage.name, "slow")) assert(decision.pwm == 190 || decision.pwm == 195);
      else if (!strcmp(controller.stage.name, "precision")) assert(decision.pwm == 170 || decision.pwm == 175);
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
  // Timed operation remains independent of missing or unstable scale data.
  Guard unavailable;
  unavailable.measured = true;
  unavailable.sampleValid = false;
  assert(cutoff(100, 0, 3000, unavailable).stop);
  assert(!timedCutoff(100, 0, 3000).stop);
  assert(timedCutoff(3000, 0, 3000).stop);
  // Full hopper/tray portions stop on a live threshold, then confirm settled grams.
  for (int direction : {-1, 1}) {
    Simulation sim(300, direction);
    sim.run();
    assert(sim.controller.success && sim.controller.measuredValid);
    assert(sim.controller.actual >= 300 && sim.controller.actual <= 320);
    assert(sim.sawBulk);
    assert(sim.starts == sim.stops);
  }
  // Baseline needs a full elapsed second; sub-gram noise never becomes flow.
  Simulation quiet;
  for (int i = 0; i < 10; ++i) { quiet.weight = 1000 + (i % 2 ? 0.1 : -0.1); quiet.step(); }
  assert(!quiet.running && quiet.starts == 0);
  quiet.step();
  assert(quiet.running);
  quiet.rate = 0;
  quiet.run();
  assert(!quiet.controller.success && !strcmp(quiet.controller.reason, "no feed flow"));

  // A raw target crossing stops immediately while median/EMA still show baseline.
  Simulation live;
  while (!live.running) live.step();
  live.rate = 0;
  live.weight = 700;
  live.step();
  assert(!live.running && live.controller.phase == Controller::Phase::settling);
  assert(live.controller.measurement.filtered > 990);
  assert(!live.controller.measuredValid);
  live.weight = 690; // Food still falls after driver shutdown.
  while (live.controller.phase == Controller::Phase::settling) live.step();
  assert(!live.controller.measurement.fresh(live.now));
  for (int i = 0; i < 10; ++i) live.step();
  assert(!live.running && !live.controller.measuredValid);
  live.step();
  assert(live.controller.success && live.controller.actual == 310);
  assert(live.starts == 1);

  // Motion during final measurement cannot become a successful result.
  Simulation movingFinal;
  while (movingFinal.controller.phase != Controller::Phase::measure) movingFinal.step();
  for (int i = 0; i < 100 && movingFinal.controller.phase != Controller::Phase::done; ++i) {
    movingFinal.weight = 710 + (i % 2 ? 1 : 0);
    movingFinal.step();
  }
  assert(!movingFinal.running && !movingFinal.controller.success);
  assert(!movingFinal.controller.measuredValid && movingFinal.starts == 1);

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
  while (!saturated.running) saturated.step();
  assert(saturated.running);
  saturated.step(true, true);
  assert(!saturated.running && !saturated.controller.measuredValid);
  assert(!saturated.controller.hasSettledMeasurement);
  assert(!saturated.controller.success);

  Simulation disconnected;
  while (!disconnected.running) disconnected.step();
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
  while (!noisyBulk.running) noisyBulk.step();
  noisyBulk.rate = 0;
  for (double weight : {990.0, 980.0, 900.0, 960.0, 950.0}) {
    noisyBulk.weight = weight;
    noisyBulk.step();
  }
  // Non-linear motor-on hopper loss is progress data, not a stationary-scale
  // failure. The final motor-off measurement still decides the result.
  assert(noisyBulk.running && !noisyBulk.controller.measuredValid);
  noisyBulk.rate = 100;
  noisyBulk.run();
  assert(noisyBulk.controller.success);

  // A task-latched motor fault cannot be turned into a successful settled result.
  Simulation timing;
  while (!timing.running) timing.step();
  timing.fault = 1;
  timing.step();
  assert(!timing.running && !timing.controller.success && !timing.controller.measuredValid);

  // Timeout remains a hard fault even if the last sample reaches the target.
  Simulation timeout;
  while (!timeout.running) timeout.step();
  const uint32_t deadline = timeout.controller.guard.portionAt + timeout.controller.guard.limit;
  const auto expired = timeout.controller.update(deadline, true, 700, false, true, 0, nullptr);
  assert(expired.action == Action::finished && !timeout.controller.success);
  assert(!strcmp(timeout.controller.reason, "time limit reached"));

  // One unstable baseline is retried with the motor off, a second fails.
  Simulation retry;
  for (int i = 0; i < 40; ++i) { retry.weight = 1000 + (i % 2) * 40; retry.step(); }
  assert(retry.controller.phase == Controller::Phase::retry && retry.starts == 0);
  for (int i = 0; i < 5; ++i) retry.step();
  assert(retry.controller.phase == Controller::Phase::baseline);
  retry.weight = 1000;
  retry.run();
  assert(retry.controller.success);

  Simulation unstable;
  for (int i = 0; i < 40; ++i) { unstable.weight = 1000 + (i % 2) * 40; unstable.step(); }
  for (int i = 0; i < 5; ++i) unstable.step();
  for (int i = 0; i < 40; ++i) { unstable.weight = 1000 + (i % 2) * 40; unstable.step(); }
  assert(unstable.starts == 0 && !unstable.controller.success);
  assert(unstable.controller.phase == Controller::Phase::done);

  Simulation wrap(300, -1, UINT32_MAX - 999);
  wrap.run();
  assert(wrap.controller.success);

  // Independent cutoff still works if the main loop no longer updates.
  Simulation stalled;
  while (!stalled.running) stalled.step();
  assert(cutoff(stalled.now + 750, stalled.motorAt, stalled.duration, stalled.controller.guard).fault == 2);
  auto guard = stalled.controller.guard;
  guard.sampleAt = guard.portionAt + guard.limit;
  assert(cutoff(guard.sampleAt, stalled.motorAt, stalled.duration, guard).fault == 4);
  guard = stalled.controller.guard;
  guard.sampleAt = guard.progressAt + 8000;
  assert(cutoff(guard.sampleAt, stalled.motorAt, stalled.duration, guard).fault == 6);
  guard = stalled.controller.guard;
  guard.weight = guard.baseline - guard.target + 20;
  assert(!cutoff(stalled.now, stalled.motorAt, stalled.duration, guard).stop);
  guard.weight = guard.baseline - guard.target;
  assert(cutoff(stalled.now, stalled.motorAt, stalled.duration, guard).stop);

  // Timed diagnostics use only their motor window, not a fabricated weight.
  Guard timed;
  assert(!cutoff(2999, 0, 3000, timed).stop);
  assert(cutoff(3000, 0, 3000, timed).stop);
  assert(cutoff(3000, 0, 3000, timed).fault == 0);
  puts("Feeder 2 portion simulations passed.");
}
