#pragma once

// The cloud task only publishes requests. The main loop alone drives the motor.
void motorRun(int pwm);
void motorStop();
static std::atomic<uint32_t> emptyExpires{0}, emptyFinished{0};
static std::atomic<bool> emptyIdle{false}, emptyStop{false};

static void pollEmptyFeeder() {
  static uint32_t lastPoll = millis() - 1000UL;
  if (WiFi.status() != WL_CONNECTED || time(nullptr) < 1700000000 ||
      millis() - lastPoll < 1000UL) return;
  const uint32_t finished = emptyFinished.load();
  const bool idle = emptyIdle.load() && !feedingEnabled.load();
  if (!idle && !emptyExpires.load() && !finished) return;
  lastPoll = millis();
  JsonDocument body;
  body["p_device_id"] = deviceId;
  body["p_boot_id"] = scaleBootId;
  body["p_idle"] = idle && !emptyExpires.load();
  body["p_done"] = finished;
  String response;
  if (postCloud("rpc/feeder_empty_exchange", body, nullptr, &response) != 200) return;
  if (finished) emptyFinished.store(0);
  JsonDocument result;
  if (deserializeJson(result, response)) return;
  if (result["stop"] == true) emptyStop.store(true);
  if (result["start"] == true) {
    emptyStop.store(false);
    emptyExpires.store(result["expires"] | 0U);
  }
}

static bool applyEmptyFeeder() {
  static uint32_t startedAt = 0;
  static bool running = false;
  const bool idle = !motorPwm && !dispensing &&
    !feedingEnabled.load() && portionState.load() == portionIdle;
  emptyIdle.store(idle);
  const uint32_t expires = emptyExpires.load();
  if (!expires) return false;
  if (emptyStop.load() || WiFi.status() != WL_CONNECTED ||
      time(nullptr) >= expires ||
      (running ? millis() - startedAt >= 3000UL : !idle)) {
    if (running) motorStop();
    running = false;
    emptyFinished.store(expires);
    emptyExpires.store(0);
    return false;
  }
  if (!running) {
    startedAt = millis();
    motorRun(DISPENSE_PWM);
    running = true;
  }
  delay(1);
  return true;
}
