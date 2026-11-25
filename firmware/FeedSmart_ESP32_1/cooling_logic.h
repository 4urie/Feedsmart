#pragma once
#include <stdint.h>

// Hardware-free state machine, shared by the ESP32 task and host fault tests.
namespace cooling {
constexpr uint32_t cloudTimeoutMs = 6000;
enum class State { Off, Starting, Running, Stopping, Error };
inline const char* name(State state) {
  switch (state) {
    case State::Off: return "OFF";
    case State::Starting: return "STARTING";
    case State::Running: return "RUNNING";
    case State::Stopping: return "STOPPING";
    default: return "ERROR";
  }
}
struct Inputs {
  bool commissioned = false;
  bool interlock = false;
  bool interlockRequired = true;
  bool wifi = false;
  bool cloudFresh = false;
  bool waterSafe = false;
  const char* waterFault = "water_low_or_stale";
};
struct Command {
  uint64_t id = 0;
  bool start = false;
  uint32_t durationMs = 0;
  int64_t expiresEpoch = 0;
};
class Logic {
 public:
  static constexpr uint32_t maxRuntimeMs = 20000;
  State state = State::Off;
  uint64_t ackId = 0;
  const char* reason = "boot_off";
  bool automaticRun = false;
  bool outputOn() const { return state == State::Running; }

  uint32_t remainingMs(uint32_t now) const {
    const uint32_t elapsed = now - started_;
    return outputOn() && elapsed < duration_ ? duration_ - elapsed : 0;
  }

  void startAutomatic(uint32_t now, const Inputs& in) {
    if (state != State::Off || blocked(in)) return;
    automaticRun = true;
    duration_ = maxRuntimeMs;
    started_ = now;
    state = State::Starting;
    reason = "automatic_start";
  }

  void stopAutomatic(const char* why, bool fault = false) {
    if (!automaticRun || (state != State::Starting && state != State::Running)) return;
    state = fault ? State::Error : State::Stopping;
    reason = why;
  }

  void command(const Command& cmd, uint32_t now, int64_t epoch, const Inputs& in) {
    if (cmd.id == 0 || cmd.id <= ackId) return; // Never extend an existing run.
    ackId = cmd.id;
    if (!cmd.start) { automaticRun = false; state = State::Stopping; reason = "stop_requested"; return; }
    if (epoch < 1700000000 || cmd.expiresEpoch <= epoch) { fail("command_expired"); return; }
    if (cmd.durationMs < 1 || cmd.durationMs > maxRuntimeMs) { fail("invalid_duration"); return; }
    if (state != State::Off) { fail("conflicting_start"); return; }
    const char* error = blocked(in);
    if (error) { fail(error); return; }
    duration_ = cmd.durationMs;
    automaticRun = false;
    expires_ = cmd.expiresEpoch;
    started_ = now;
    state = State::Starting;
    reason = "start_accepted";
  }

  void tick(uint32_t now, int64_t epoch, const Inputs& in) {
    if (state == State::Stopping) { state = State::Off; return; }
    if (state != State::Starting && state != State::Running) return;
    const char* error = blocked(in);
    if (error) { fail(error); return; }
    if (state == State::Starting) {
      if (!automaticRun && (epoch < 1700000000 || expires_ <= epoch)) { fail("command_expired"); return; }
      started_ = now;
      state = State::Running;
      reason = automaticRun ? "automatic_running" : "output_enabled";
    } else if (uint32_t(now - started_) >= duration_) {
      state = State::Stopping;
      reason = "runtime_complete";
    }
  }
 private:
  uint32_t started_ = 0, duration_ = 0;
  int64_t expires_ = 0;
  void fail(const char* error) { state = State::Error; reason = error; }
  static const char* blocked(const Inputs& in) {
    if (!in.commissioned) return "not_commissioned";
    if (in.interlockRequired && !in.interlock) return "hardware_interlock_open";
    if (!in.wifi) return "wifi_disconnected";
    if (!in.cloudFresh) return "cloud_timeout";
    if (!in.waterSafe) return in.waterFault ? in.waterFault : "water_low_or_stale";
    return nullptr;
  }
};
}
