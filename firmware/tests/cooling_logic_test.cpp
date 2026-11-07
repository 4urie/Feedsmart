#include "../FeedSmart_ESP32_1/cooling_logic.h"
#include <assert.h>
#include <stdio.h>
#include <string.h>

using namespace cooling;
static const int64_t epoch = 1800000000;
static Inputs safe() {
  Inputs in;
  in.commissioned = in.interlock = in.wifi = in.cloudFresh = in.waterSafe = true;
  return in;
}
static Command start(uint64_t id = 1) {
  Command cmd;
  cmd.id = id; cmd.start = true; cmd.durationMs = 5000; cmd.expiresEpoch = epoch + 15;
  return cmd;
}
static Logic running(uint32_t now = 100) {
  Logic logic;
  logic.command(start(), now, epoch, safe());
  assert(logic.state == State::Starting && !logic.outputOn());
  logic.tick(now, epoch, safe());
  assert(logic.state == State::Running && logic.outputOn());
  return logic;
}
int main() {
  Logic initial;
  assert(initial.state == State::Off && !initial.outputOn());
  Inputs locked = safe(); locked.commissioned = false;
  initial.command(start(), 0, epoch, locked);
  assert(initial.state == State::Error && !initial.outputOn());

  auto timed = running();
  // No network/feeding callbacks occur during these ticks: their stalls cannot
  // extend the deadline as long as the independent control task is scheduled.
  timed.tick(5099, epoch + 4, safe()); assert(timed.outputOn());
  timed.command(start(), 5099, epoch + 4, safe()); // Duplicate must not re-arm.
  timed.tick(5100, epoch + 5, safe());
  assert(!timed.outputOn() && timed.state == State::Stopping);
  timed.tick(5110, epoch + 5, safe()); assert(timed.state == State::Off);
  timed.command(start(), 6000, epoch + 6, safe()); assert(!timed.outputOn());

  for (int failure = 0; failure < 5; ++failure) {
    auto logic = running();
    Inputs in = safe();
    if (failure == 0) in.wifi = false;
    if (failure == 1) in.cloudFresh = false;
    if (failure == 2) in.interlock = false;
    if (failure == 3) in.waterSafe = false;
    if (failure == 4) in.commissioned = false;
    logic.tick(200, epoch, in);
    assert(logic.state == State::Error && !logic.outputOn());
    logic.tick(300, epoch, safe()); assert(!logic.outputOn()); // No auto-resume.
  }
  auto stopped = running();
  Command stop; stop.id = 2;
  stopped.command(stop, 200, epoch, Inputs{});
  assert(!stopped.outputOn() && stopped.state == State::Stopping);
  stopped.command(start(), 201, epoch, safe()); // Delayed old start after Stop.
  stopped.tick(210, epoch, safe()); assert(stopped.state == State::Off);
  auto expired = start(); expired.expiresEpoch = epoch;
  Logic rejects;
  rejects.command(expired, 0, epoch, safe()); assert(!rejects.outputOn());
  Logic invalid;
  auto tooLong = start(); tooLong.durationMs = 20001;
  invalid.command(tooLong, 0, epoch, safe()); assert(invalid.state == State::Error);
  Logic maximum;
  auto maxCommand = start(); maxCommand.durationMs = 20000;
  maximum.command(maxCommand, 100, epoch, safe());
  maximum.tick(100, epoch, safe());
  maximum.tick(20099, epoch + 19, safe()); assert(maximum.outputOn());
  maximum.tick(20100, epoch + 20, safe()); assert(!maximum.outputOn());
  // Slow but successful cloud exchanges must allow the full 20-second run,
  // including across millis wrap. A missing exchange must still stop at 6 s.
  const uint32_t beginnings[] = {100, UINT32_MAX - 1000};
  for (uint32_t began : beginnings) {
    Logic refreshed;
    Inputs in = safe();
    uint32_t cloudAt = began;
    refreshed.command(maxCommand, began, epoch, in);
    for (uint32_t elapsed = 0; elapsed <= 20000; elapsed += 10) {
      const uint32_t now = began + elapsed;
      if (elapsed % 4000 == 0) cloudAt = now;
      in.cloudFresh = uint32_t(now - cloudAt) < cloudTimeoutMs;
      refreshed.tick(now, epoch + elapsed / 1000, in);
      assert(refreshed.outputOn() == (elapsed < 20000));
    }
    assert(strcmp(refreshed.reason, "runtime_complete") == 0);

    Logic disconnected;
    disconnected.command(maxCommand, began, epoch, safe());
    disconnected.tick(began, epoch, safe());
    uint32_t now = began + cloudTimeoutMs - 1;
    in.cloudFresh = uint32_t(now - began) < cloudTimeoutMs;
    disconnected.tick(now, epoch + 5, in);
    assert(disconnected.outputOn());
    ++now;
    in.cloudFresh = uint32_t(now - began) < cloudTimeoutMs;
    disconnected.tick(now, epoch + 6, in);
    assert(!disconnected.outputOn() && strcmp(disconnected.reason, "cloud_timeout") == 0);
    disconnected.tick(began + cloudTimeoutMs + 10, epoch + 6, safe());
    assert(!disconnected.outputOn());
  }
  auto conflict = running(); conflict.command(start(2), 200, epoch, safe());
  assert(conflict.state == State::Error && !conflict.outputOn());
  auto wrapping = running(UINT32_MAX - 1000);
  wrapping.tick(3999, epoch + 5, safe()); assert(!wrapping.outputOn());
  Logic afterReset; assert(!afterReset.outputOn() && afterReset.ackId == 0);
  // MOSFET-only mode ignores the absent feedback, but retains every other gate.
  Inputs mosfet = safe(); mosfet.interlockRequired = false; mosfet.interlock = false;
  for (int failure = 0; failure < 5; ++failure) {
    Logic logic;
    logic.command(start(), 100, epoch, mosfet);
    logic.tick(110, epoch, mosfet);
    assert(logic.outputOn());
    Inputs in = mosfet;
    if (failure == 0) in.wifi = false;
    if (failure == 1) in.cloudFresh = false;
    if (failure == 2) in.waterSafe = false;
    if (failure == 3) in.commissioned = false;
    logic.tick(failure == 4 ? 5110 : 200, epoch + 5, in);
    assert(!logic.outputOn());
    if (failure != 4) assert(logic.state == State::Error);
  }
  for (int failure = 0; failure < 4; ++failure) {
    Inputs in = mosfet;
    if (failure == 0) in.wifi = false;
    if (failure == 1) in.cloudFresh = false;
    if (failure == 2) in.waterSafe = false;
    if (failure == 3) in.commissioned = false;
    Logic logic;
    logic.command(start(), 100, epoch, in);
    assert(logic.state == State::Error && !logic.outputOn());
  }
  puts("PASS: both wiring modes, boot/reset OFF, commissioning, nonblocking deadline, duplicate and conflicting starts, Stop priority, Wi-Fi/cloud/interlock/water failure, expiry, millis wrap.");
  puts("NOT TESTED: hardware operation, complete CPU freeze or failed-short MOSFET; software cannot guarantee physical cutoff.");
}
