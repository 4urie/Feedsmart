#pragma once
#include <math.h>
#include "cooling_logic.h"

namespace cooling {
constexpr double automaticStartC = 34.0;
constexpr double automaticStopC = 33.0;
constexpr uint32_t temperatureTimeoutMs = 5000;
constexpr uint32_t automaticQualificationMs = 5000;
constexpr uint32_t automaticRestMs = 60000;

struct TemperatureReading {
  double celsius = NAN;
  uint32_t sampledAt = 0;
  bool seen = false;
  void observe(double value, uint32_t now) {
    // Reject nonphysical/error values before allowing an automatic start.
    celsius = isfinite(value) && value >= -40 && value <= 125 ? value : NAN;
    sampledAt = now;
    seen = true;
  }
  const char* fault(uint32_t now) const {
    if (!seen) return "temperature_unavailable";
    if (uint32_t(now - sampledAt) >= temperatureTimeoutMs) return "temperature_stale";
    if (!isfinite(celsius)) return "temperature_invalid";
    return nullptr;
  }
};

// Coordinates automatic pulses with the same controller used by manual commands.
// Automatic starts never manufacture cloud command IDs or acknowledgements.
class Automatic {
 public:
  const char* reason = "automatic_waiting";
  void command(const Command& cmd, const Logic& logic) {
    if (cmd.id > logic.ackId && !cmd.start) inhibited_ = true;
  }
  void tick(uint32_t now, bool enabled, const TemperatureReading& temp,
            const Inputs& in, Logic& logic) {
    trackStop(now, logic);
    if (!enabled) inhibited_ = false;
    const char* temperatureFault = temp.fault(now);
    const bool allowed = enabled && !inhibited_ && in.commissioned &&
      (!in.interlockRequired || in.interlock) && in.wifi && in.cloudFresh && in.waterSafe;

    if (!enabled || inhibited_) logic.stopAutomatic("automatic_disabled");
    else if (temperatureFault) logic.stopAutomatic(temperatureFault, true);
    else if (temp.celsius <= automaticStopC) logic.stopAutomatic("automatic_cooled");
    trackStop(now, logic);

    if (!allowed || temperatureFault || temp.celsius <= automaticStopC) {
      hotSeen_ = demand_ = false;
      reason = temperatureFault ? temperatureFault :
        !in.waterSafe ? (in.waterFault ? in.waterFault : "water_low_or_stale") :
        !in.wifi ? "wifi_disconnected" : !in.cloudFresh ? "cloud_timeout" :
        "automatic_waiting";
      return;
    }
    if (temp.celsius >= automaticStartC) {
      if (!hotSeen_) { hotSeen_ = true; hotSince_ = now; }
      if (uint32_t(now - hotSince_) >= automaticQualificationMs) demand_ = true;
    } else if (!demand_) {
      hotSeen_ = false;
    }
    if (logic.state != State::Off) return; // Faults require operator Stop.
    if (restRequired_ && uint32_t(now - stoppedAt_) < automaticRestMs) {
      reason = "automatic_rest";
      return;
    }
    reason = "automatic_waiting";
    if (demand_) {
      logic.startAutomatic(now, in);
      wasActive_ = active(logic);
    }
  }
 private:
  bool hotSeen_ = false, demand_ = false, inhibited_ = false;
  bool wasActive_ = false, restRequired_ = false;
  uint32_t hotSince_ = 0, stoppedAt_ = 0;
  static bool active(const Logic& logic) {
    return logic.state == State::Starting || logic.state == State::Running;
  }
  void trackStop(uint32_t now, const Logic& logic) {
    const bool isActive = active(logic);
    if (wasActive_ && !isActive) { stoppedAt_ = now; restRequired_ = true; }
    wasActive_ = isActive;
  }
};
}
