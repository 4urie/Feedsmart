#include "../FeedSmart_ESP32_1/cooling_auto.h"
#include <cassert>
#include <cstring>
#include <cstdio>
#include <initializer_list>

using namespace cooling;
constexpr int64_t epoch = 1800000000;
struct Fixture {
  Logic logic;
  Automatic automatic;
  TemperatureReading temperature;
  Inputs in;
  bool enabled = true;
  Fixture() { in.commissioned = in.interlock = in.wifi = in.cloudFresh = in.waterSafe = true; }
  void tick(uint32_t now, double celsius = 35, bool sample = true) {
    if (sample) temperature.observe(celsius, now);
    logic.tick(now, epoch, in);
    automatic.tick(now, enabled, temperature, in, logic);
  }
  void run(uint32_t start = 0) {
    for (uint32_t t = 0; t <= 5000; t += 1000) tick(start + t);
    assert(logic.state == State::Starting && !logic.outputOn());
    tick(start + 5010);
    assert(logic.outputOn() && logic.automaticRun);
    assert(logic.ackId == 0);
  }
};

int main() {
  Fixture off; off.enabled = false;
  off.tick(0, 40); off.tick(6000, 40);
  assert(!off.logic.outputOn() && off.logic.state == State::Off);
  Fixture threshold;
  threshold.tick(0, 33.9); threshold.tick(6000, 33.9);
  assert(threshold.logic.state == State::Off);
  threshold.tick(1, 34); threshold.tick(6001, 34);
  assert(threshold.logic.state == State::Off);
  threshold.tick(7000, 35); threshold.tick(11999, 35);
  assert(threshold.logic.state == State::Off);
  threshold.tick(12000, 35); threshold.tick(12010, 35);
  assert(threshold.logic.outputOn());
  // A dip before qualification resets the five-second requirement.
  Fixture dip;
  dip.tick(0); dip.tick(4000, 33.9); dip.tick(5000); dip.tick(9000);
  assert(dip.logic.state == State::Off);
  dip.tick(10000); assert(dip.logic.state == State::Starting);

  for (uint32_t start : {0U, UINT32_MAX - 2000}) {
    Fixture pulse; pulse.run(start);
    pulse.tick(start + 25009); assert(pulse.logic.outputOn());
    pulse.tick(start + 25010); assert(!pulse.logic.outputOn());
    pulse.tick(start + 25020); assert(pulse.logic.state == State::Off);
    pulse.tick(start + 85009); assert(pulse.logic.state == State::Off);
    pulse.tick(start + 85010); assert(pulse.logic.state == State::Starting);
    pulse.tick(start + 85020); assert(pulse.logic.outputOn());
    // Hysteresis avoids toggling on small temperature changes.
    pulse.tick(start + 86000, 33.5); assert(pulse.logic.outputOn());
    pulse.tick(start + 87000, 33); assert(!pulse.logic.outputOn());
    pulse.tick(start + 140000, 33.5); assert(pulse.logic.state == State::Off);
  }
  for (int fault = 0; fault < 8; ++fault) {
    Fixture failed; failed.run();
    if (fault == 0) failed.in.waterSafe = false;
    if (fault == 1) failed.in.wifi = false;
    if (fault == 2) failed.in.cloudFresh = false;
    if (fault == 3) failed.in.interlock = false;
    if (fault == 4) failed.in.commissioned = false;
    if (fault == 6) failed.temperature.sampledAt = 6000U - temperatureTimeoutMs;
    failed.tick(6000, fault == 5 ? NAN : fault == 7 ? 1037.55 : 34, fault != 6);
    assert(failed.logic.state == State::Error && !failed.logic.outputOn());
    failed.in = Fixture{}.in;
    failed.tick(90000); failed.tick(96000);
    assert(failed.logic.state == State::Error); // Never auto-clear a fault.
  }
  for (int gate = 0; gate < 6; ++gate) {
    Fixture blocked;
    if (gate == 0) blocked.in.waterSafe = false;
    if (gate == 1) blocked.in.wifi = false;
    if (gate == 2) blocked.in.cloudFresh = false;
    if (gate == 3) blocked.in.interlock = false;
    if (gate == 4) blocked.in.commissioned = false;
    blocked.tick(0, gate == 5 ? NAN : 40);
    blocked.tick(6000, gate == 5 ? NAN : 40);
    assert(blocked.logic.state == State::Off);
  }
  Fixture disabled; disabled.run(); disabled.enabled = false; disabled.tick(6000);
  assert(!disabled.logic.outputOn());
  Fixture stopped; stopped.run();
  Command stop; stop.id = 7;
  stopped.automatic.command(stop, stopped.logic);
  stopped.logic.command(stop, 6000, epoch, stopped.in);
  stopped.tick(6000); stopped.tick(90000); stopped.tick(96000);
  assert(stopped.logic.state == State::Off && stopped.logic.ackId == 7);
  // Stop cannot be undone by a stale enabled response. A new enable is required.
  stopped.enabled = false; stopped.tick(97000);
  stopped.enabled = true; stopped.tick(98000); stopped.tick(103000); stopped.tick(103010);
  assert(stopped.logic.outputOn() && stopped.logic.ackId == 7);
  Fixture manual;
  Command start; start.id = 1; start.start = true; start.durationMs = 20000; start.expiresEpoch = epoch + 30;
  manual.logic.command(start, 0, epoch, manual.in);
  manual.tick(0); manual.tick(5000); manual.tick(19999);
  assert(manual.logic.outputOn() && !manual.logic.automaticRun);
  manual.tick(20000); manual.tick(20010); manual.tick(79999);
  assert(manual.logic.state == State::Off);
  manual.tick(80000); assert(manual.logic.state == State::Starting);
  Fixture mosfet; mosfet.in.interlockRequired = false; mosfet.in.interlock = false; mosfet.run();
  Fixture missing; missing.tick(0, 34, false); missing.tick(6000, 34, false);
  assert(missing.logic.state == State::Off);
  Fixture stale; stale.tick(0); stale.tick(temperatureTimeoutMs, 35, false);
  assert(stale.logic.state == State::Off);
  puts("PASS: automatic threshold, qualification, hysteresis, pulse/rest deadlines, Stop, manual priority, gates, sensor faults, no fault restart, command IDs and millis wrap.");
}
