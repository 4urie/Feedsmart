#include "../FeedSmart_ESP32_1/cooling_water.h"
#include "../FeedSmart_ESP32_1/cooling_logic.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

using namespace cooling;
static Inputs inputs(const WaterReading& water, uint32_t now) {
  Inputs in;
  in.commissioned = in.interlock = in.wifi = in.cloudFresh = true;
  in.waterFault = water.fault(now);
  in.waterSafe = in.waterFault == nullptr;
  return in;
}
static Logic start(const WaterReading& water, uint32_t now) {
  Command cmd;
  cmd.id = 1;
  cmd.start = true;
  cmd.durationMs = 20000;
  cmd.expiresEpoch = 1800000015;
  Logic logic;
  logic.command(cmd, now, 1800000000, inputs(water, now));
  logic.tick(now, 1800000000, inputs(water, now));
  return logic;
}
int main() {
  WaterReading water;
  assert(strcmp(water.fault(0), "water_unavailable") == 0);
  assert(isnan(water.currentLevel(0)));

  // One lost echo recovers within the sample; it must not stop a valid run.
  water.observe(43.6, 0);
  auto logic = start(water, 0);
  assert(logic.outputOn());
  int reads = 0, pauses = 0;
  double level = readWaterWithRetry(
    [&]() { return ++reads == 1 ? NAN : 43.5; }, [&]() { ++pauses; });
  assert(reads == 2 && pauses == 1);
  water.observe(level, 1100);
  logic.tick(1100, 1800000001, inputs(water, 1100));
  assert(logic.outputOn());

  // Real low water stops immediately, without retrying for a higher value.
  reads = pauses = 0;
  level = readWaterWithRetry([&]() { ++reads; return 10.0; }, [&]() { ++pauses; });
  assert(reads == 1 && pauses == 0);
  water.observe(level, 2000);
  logic.tick(2000, 1800000002, inputs(water, 2000));
  assert(!logic.outputOn() && strcmp(logic.reason, "water_low") == 0);
  assert(water.currentLevel(2000) == 10); // Display low water, not unavailable.

  water.observe(43.6, 3000);
  logic = start(water, 3000);
  reads = pauses = 0;
  level = readWaterWithRetry([&]() { ++reads; return NAN; }, [&]() { ++pauses; });
  assert(reads == 3 && pauses == 2);
  water.observe(level, 4200);
  logic.tick(4200, 1800000001, inputs(water, 4200));
  assert(!logic.outputOn() && strcmp(logic.reason, "water_sensor_invalid") == 0);
  assert(isnan(water.currentLevel(4200))); // Never publish the last good value.
  water.observe(44, 5000);
  logic.tick(5000, 1800000002, inputs(water, 5000));
  assert(!logic.outputOn()); // Recovery cannot restart a faulted pump.

  const uint32_t beginnings[] = {100, UINT32_MAX - 1000};
  for (uint32_t began : beginnings) {
    water.observe(44, began);
    logic = start(water, began);
    // Independent samples keep water fresh during a blocked main loop.
    for (uint32_t elapsed = 0; elapsed <= 20000; elapsed += 10) {
      uint32_t now = began + elapsed;
      if (elapsed % 1000 == 0) water.observe(44 - elapsed / 10000.0, now);
      logic.tick(now, 1800000000 + elapsed / 1000, inputs(water, now));
      assert(logic.outputOn() == (elapsed < 20000));
    }
    assert(strcmp(logic.reason, "runtime_complete") == 0);

    water.observe(44, began);
    logic = start(water, began);
    logic.tick(began + waterTimeoutMs - 1, 1800000014,
               inputs(water, began + waterTimeoutMs - 1));
    assert(logic.outputOn());
    logic.tick(began + waterTimeoutMs, 1800000015,
               inputs(water, began + waterTimeoutMs));
    assert(!logic.outputOn() && strcmp(logic.reason, "water_stale") == 0);
    assert(isnan(water.currentLevel(began + waterTimeoutMs)));
  }
  const double invalid[] = {-1, 101, INFINITY, NAN};
  for (double value : invalid) {
    water.observe(value, 0);
    assert(strcmp(water.fault(0), "water_sensor_invalid") == 0);
  }
  puts("PASS: transient echo retry, immediate low-water cutoff, persistent sensor failure, independent refresh, stale cutoff, no auto-restart, millis wrap.");
}
