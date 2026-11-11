// ESP32-WROOM-32, Arduino ESP32 core 3.x.
// Libraries: HX711 Arduino Library by Bogdan Necula, ArduinoJson 7.x.
#include <Arduino.h>
#include <esp_system.h>
#include <freertos/FreeRTOS.h>
#include <freertos/task.h>
#include <freertos/queue.h>
#include <freertos/semphr.h>
#include <WiFi.h>
#include "wifi_fallback.h"
#include "wifi_provisioning.h"
#if __has_include("wifi_setup_secrets.h")
#include "wifi_setup_secrets.h"
#else
constexpr char WIFI_SETUP_PASSWORD[] = "";
#endif
WifiProvisioning wifiProvisioning;
WifiFallback wifiFallback;
#include <WiFiClientSecure.h>
#include <HTTPClient.h>
#include <ArduinoJson.h>
#include <Preferences.h>
#include <HX711.h>
#include <math.h>
#include <time.h>
#include "config.h"
#include "feed_level.h"
#include "portion_policy.h"
#include "weight_measurement.h"

// One feeder per ESP32. Index 0 is FEEDER_NUMBER from config.h.
// GPIO numbers, not header positions.
constexpr int FEEDER_COUNT = 1;
static_assert(managed_portion::localMotorTestMs <= MAX_FEED_MS,
              "Local motor test must fit the maximum feed duration.");
// Reverse Feeder 3: PWM drives the BTS7960 LPWM input; RPWM stays low.
const uint8_t DRIVE_PWM[] = {14};
const uint8_t INACTIVE_PWM[] = {27};
const uint8_t ENABLE[] = {25}; // Each goes to BOTH R_EN and L_EN.
const uint8_t DOUT[] = {34};
const uint8_t HX_SCK[] = {32};
HX711 scales[FEEDER_COUNT];
Preferences prefs;
float factor[FEEDER_COUNT] = {0}; // Raw ADC counts per gram; signed.
long offset[FEEDER_COUNT] = {0};
bool tared[FEEDER_COUNT] = {false};
int direction[FEEDER_COUNT] = {0}; // -1 hopper weight loss; +1 tray weight gain.
bool pwmReady = true;
bool armed = false; // Explicit arm after every boot.
String serialLine;

// The motor loop never waits on heartbeat HTTPS; a background task owns it.
enum Phase { IDLE, BASELINE, PULSE, SETTLING, MEASURE, TIMED_FEED, JOG };
Phase phase = IDLE;
int active = -1;
float target = 0, baseline = 0, delivered = 0, progress = 0;
unsigned long started = 0, phaseAt = 0, pulseMs = 0, progressAt = 0;
unsigned long timedRunMs = 0;
unsigned long lastSampleAt = 0;
weight_measurement::Pipeline portionMeasurement, idleMeasurement;
double diagnosticTarget = NAN;
String cloudId;
String pendingResult;
bool measuredValid = false;
portMUX_TYPE motorMux = portMUX_INITIALIZER_UNLOCKED;
bool motorWindowActive = false;
bool motorWindowTimingFault = false;
uint32_t motorWindowAt = 0, motorWindowMs = 0, motorWindowStoppedAt = 0;
TaskHandle_t motorCutoffHandle = nullptr;
bool cloudReady = false;
String controlBootId;
unsigned long lastPoll = 0;
struct HeartbeatState {
  bool armed, calibrated;
  int direction;
  bool feedValid;
  float feedKg;
  uint32_t feedSampleAt;
};
FeedLevelSample feedLevelSample;
QueueHandle_t heartbeatStateQueue = nullptr;
SemaphoreHandle_t cloudRequestMutex = nullptr;
// Serialize TLS allocations while keeping all motor control on the loop task.
class CloudRequestLock {
 public:
  CloudRequestLock() { xSemaphoreTake(cloudRequestMutex, portMAX_DELAY); }
  ~CloudRequestLock() { xSemaphoreGive(cloudRequestMutex); }
};

String key(const char* prefix, int i) { return String(prefix) + String(i); }

// The cutoff task only disables the driver GPIO. It never waits for the
// network, Serial, HX711, Preferences, or the LEDC driver.
void motorCutoffTask(void*) {
  for (;;) {
    portENTER_CRITICAL(&motorMux);
    const uint32_t now = millis();
    if (motorWindowActive && managed_portion::deadlineReached(now, motorWindowAt, motorWindowMs)) {
      digitalWrite(ENABLE[0], LOW);
      motorWindowStoppedAt = millis();
      motorWindowActive = false;
      if (managed_portion::timingFault(motorWindowStoppedAt - motorWindowAt, motorWindowMs))
        motorWindowTimingFault = true;
    }
    portEXIT_CRITICAL(&motorMux);
    vTaskDelay(1);
  }
}

void motorsOff() {
  portENTER_CRITICAL(&motorMux);
  for (int i = 0; i < FEEDER_COUNT; ++i) digitalWrite(ENABLE[i], LOW);
  if (motorWindowActive) motorWindowStoppedAt = millis();
  motorWindowActive = false;
  portEXIT_CRITICAL(&motorMux);
  for (int i = 0; i < FEEDER_COUNT; ++i) {
    if (pwmReady) ledcWrite(DRIVE_PWM[i], 0);
    digitalWrite(INACTIVE_PWM[i], LOW);
  }
}

bool startMotorWindow(int i, uint32_t duration) {
  motorsOff();
  if (!motorCutoffHandle || !duration || !ledcWrite(DRIVE_PWM[i], MOTOR_PWM)) return false;
  portENTER_CRITICAL(&motorMux);
  motorWindowAt = millis();
  motorWindowStoppedAt = motorWindowAt;
  motorWindowMs = duration;
  motorWindowTimingFault = false;
  motorWindowActive = true;
  digitalWrite(ENABLE[i], HIGH);
  portEXIT_CRITICAL(&motorMux);
  return true;
}

bool motorWindowRunning() {
  portENTER_CRITICAL(&motorMux);
  const bool running = motorWindowActive;
  portEXIT_CRITICAL(&motorMux);
  return running;
}

bool motorTimingFault() {
  portENTER_CRITICAL(&motorMux);
  const bool fault = motorWindowTimingFault ||
    managed_portion::timingFault(motorWindowStoppedAt - motorWindowAt, motorWindowMs);
  portEXIT_CRITICAL(&motorMux);
  return fault;
}

bool readRaw(int i, long& raw) {
  if (!scales[i].is_ready()) return false;
  raw = scales[i].read();
  return raw > -8388600L && raw < 8388600L;
}

void finish(bool success, const char* reason) {
  motorsOff();
  portENTER_CRITICAL(&motorMux);
  const uint32_t elapsed = (phase == TIMED_FEED || phase == JOG)
    ? uint32_t(motorWindowStoppedAt - motorWindowAt) : 0;
  portEXIT_CRITICAL(&motorMux);
  if (measuredValid && isfinite(delivered) && delivered >= 0)
    Serial.printf("Feeder %d: %s; measured %.1f g; %s\n",
                  FEEDER_NUMBER, success ? "DONE" : "FAILED", delivered, reason);
  else Serial.printf("Feeder %d: %s; actual weight unknown; %s\n",
                     FEEDER_NUMBER, success ? "DONE" : "FAILED", reason);
  phase = IDLE;
  active = -1;
  if (cloudId.length()) {
    JsonDocument result;
    result["status"] = success ? "done" : "failed";
    result["result_reason"] = reason;
    result["actual_duration_seconds"] = elapsed / 1000.0;
    if (measuredValid && isfinite(delivered) && delivered >= 0)
      result["dispensed_grams"] = delivered;
    else result["dispensed_grams"] = nullptr;
    pendingResult = "";
    serializeJson(result, pendingResult);
    if (prefs.putString("result", pendingResult) == 0)
      Serial.println("Result persistence failed; the saved restart outcome remains a failure.");
  }
}

bool validRequest(int i, float grams) {
  // Hopper scale stability is telemetry only; it must not gate timed feeding.
  return armed && pwmReady && phase == IDLE && i >= 0 && i < FEEDER_COUNT &&
         managed_portion::dispenseDurationMs(grams) != 0;
}

void beginFeed(int i, float grams) {
  motorsOff();
  active = i;
  target = grams;
  delivered = progress = 0;
  measuredValid = false;
  started = phaseAt = progressAt = lastSampleAt = millis();
  portionMeasurement.reset();
  diagnosticTarget = grams;
  timedRunMs = managed_portion::dispenseDurationMs(grams);
  if (!startMotorWindow(i, timedRunMs)) {
    finish(false, "motor start failed");
    return;
  }
  phase = TIMED_FEED;
  phaseAt = motorWindowAt;
  Serial.printf("Feeder %d: %.0f g => timed dispense for %lu ms at %.3f g/s; actual grams are unmeasured.\n",
    FEEDER_NUMBER, grams, timedRunMs, managed_portion::dispenseGramsPerSecond);
}

bool validTimedRequest(int i, float seconds) {
  return armed && pwmReady && phase == IDLE && i >= 0 && i < FEEDER_COUNT &&
         isfinite(seconds) && seconds >= 1 && seconds <= 30;
}

void beginTimedFeed(int i, float seconds) {
  motorsOff();
  active = i;
  delivered = 0;
  measuredValid = false;
  diagnosticTarget = NAN;
  timedRunMs = static_cast<unsigned long>(seconds * 1000);
  started = millis();
  if (!startMotorWindow(i, timedRunMs)) {
    finish(false, "motor start failed");
    return;
  }
  phase = JOG;
  phaseAt = motorWindowAt;
  Serial.printf("Feeder %d: timed dispense for %lu ms (grams unmeasured)\n", FEEDER_NUMBER, timedRunMs);
}

bool startUiJog(uint32_t durationMs) {
  if (durationMs < MIN_JOG_MS || durationMs > MAX_FEED_MS || !armed || !pwmReady ||
      phase != IDLE || cloudId.length() || motorCutoffHandle == nullptr) return false;
  beginTimedFeed(0, durationMs / 1000.0f);
  return phase == JOG;
}

void stopUiJog() {
  if (phase == JOG) finish(false, "operator stop");
}

void startPulse() {
  measuredValid = false; // A motor-on interval invalidates the last settled weight.
  pulseMs = managed_portion::pulseDurationMs(target - delivered);
  if (!startMotorWindow(active, pulseMs)) {
    finish(false, "motor start failed");
    return;
  }
  phaseAt = motorWindowAt;
  phase = PULSE;
}

void updateFeed() {
  if (phase == IDLE) return;
  const unsigned long now = millis();
  if (phase == JOG || phase == TIMED_FEED) {
    if (!motorWindowRunning() || managed_portion::deadlineReached(now, phaseAt, timedRunMs)) {
      motorsOff();
      if (motorTimingFault()) finish(false, "motor timing fault");
      else finish(true, phase == TIMED_FEED
          ? "time-based dispense complete" : "timed motor run complete");
    }
    return;
  }
  if (now - started >= MAX_FEED_MS) { finish(false, "time limit reached"); return; }
  if (phase == PULSE && (!motorWindowRunning() ||
      managed_portion::deadlineReached(now, phaseAt, pulseMs))) {
    motorsOff();
    if (motorTimingFault()) { finish(false, "motor timing fault"); return; }
    phase = SETTLING;
    phaseAt = millis();
    return;
  }
  // Drain readings during vibration/settling so the next window is fresh.
  long raw;
  const bool ready = readRaw(active, raw);
  if (ready) lastSampleAt = now;
  if (now - lastSampleAt > 1500) { finish(false, "HX711 missing/saturated"); return; }
  if (phase == PULSE && ready) {
    const float live = (double(raw) - offset[active]) / factor[active];
    if (!isfinite(live)) { finish(false, "invalid weight"); return; }
    const float liveDelivered = managed_portion::delivered(baseline, live, direction[active]);
    if (liveDelivered < -20) { finish(false, "weight moved in wrong direction"); return; }
    if (managed_portion::classify(liveDelivered, target) != managed_portion::Outcome::underfed) {
      motorsOff();
      if (motorTimingFault()) { finish(false, "motor timing fault"); return; }
      phase = SETTLING;
      phaseAt = millis();
      portionMeasurement.add(live, now); // The driver is already off.
      return;
    }
  }
  if (ready) {
    const double rawGrams = (double(raw) - offset[active]) / factor[active];
    portionMeasurement.add(rawGrams, now);
  }
  if (phase == SETTLING) {
    if (now - phaseAt >= 700) {
      portionMeasurement.reset();
      phase = MEASURE;
      phaseAt = now;
    }
    return;
  }
  if (phase != BASELINE && phase != MEASURE) return;
  if (now - phaseAt > 5000) { finish(false, "unstable scale"); return; }
  if (!ready) return;
  float grams = (double(raw) - offset[active]) / factor[active];
  if (!isfinite(grams)) { finish(false, "invalid weight"); return; }
  // Stability observes raw samples, not the delayed display or EMA.
  if (!portionMeasurement.stability.stable(now)) return;
  const float average = float(portionMeasurement.stability.mean);
  if (phase == BASELINE) {
    baseline = average;
    if (direction[active] == -1 && baseline < target) {
      finish(false, "insufficient hopper feed"); return;
    }
    progressAt = now;
    startPulse();
    return;
  }
  delivered = managed_portion::delivered(baseline, average, direction[active]);
  if (delivered < -20) { finish(false, "weight moved in wrong direction"); return; }
  if (delivered < 0) delivered = 0; // Minor sensor noise is not negative feed.
  measuredValid = true;
  const auto outcome = managed_portion::classify(delivered, target);
  if (outcome == managed_portion::Outcome::overfed) {
    finish(false, "amount exceeded tolerance"); return;
  }
  if (outcome == managed_portion::Outcome::success) { finish(true, "target reached"); return; }
  if (outcome == managed_portion::Outcome::unknown) { measuredValid = false; finish(false, "invalid weight"); return; }
  if (delivered >= progress + 5) { progress = delivered; progressAt = now; }
  if (now - progressAt > 8000) { finish(false, "no feed flow"); return; }
  startPulse();
}

// Calibration only runs with motors disabled and controller disarmed.
bool averageRaw(int i, double& average, bool calibration = false, double mass = 0) {
  const uint32_t began = millis();
  uint32_t first = 0, last = 0;
  unsigned count = 0;
  double low = INFINITY, high = -INFINITY, mean = 0;
  while (uint32_t(millis() - began) < weight_measurement::collectionTimeoutMs) {
    if (!scales[i].is_ready()) { delay(1); continue; }
    long raw;
    if (!readRaw(i, raw)) {
      Serial.println("HX711 ADC at or near saturation; check load, supply and sensor connections.");
      return false;
    }
    const uint32_t now = millis();
    if (count && uint32_t(now - last) >= weight_measurement::staleMs) {
      Serial.println("HX711 conversions stopped during sampling.");
      return false;
    }
    if (!count) first = now;
    last = now;
    low = fmin(low, raw); high = fmax(high, raw);
    mean += (raw - mean) / ++count;
    if (count < weight_measurement::minimumSamples ||
        uint32_t(now - first) < weight_measurement::stabilityDurationMs) continue;
    if (!weight_measurement::calibrationStable(low, high, mean, offset[i],
        factor[i], calibration ? mass : 0)) {
      Serial.printf("HX711 sample rejected: mean %.0f counts, range %.0f counts, reference change %.0f counts.\n",
                    mean, high - low, mean - offset[i]);
      Serial.println("Check for movement/noise; calibration also needs a sufficient change from the empty tare.");
      return false;
    }
    average = mean;
    return true;
  }
  Serial.printf("HX711 sampling timed out after %u conversions; check DOUT GPIO34, SCK GPIO32 and sensor power.\n", count);
  return false;
}

void handleLine(String line) {
  line.trim();
  if (phase != IDLE && line != "stop") {
    Serial.println("Busy. Use stop.");
    return;
  }
  if (line == "status") {
    Serial.printf("%s / %s: WiFi %s, cloud %s, feeding %s, scale %s, mode %s\n",
      DEVICE_ID, FEEDER_ID,
      WiFi.status() == WL_CONNECTED ? "connected" : "disconnected",
      cloudReady ? "configured" : "disabled/incomplete",
      armed ? "armed" : "disarmed",
      tared[0] && isfinite(factor[0]) && fabsf(factor[0]) > 0.001f ? "calibrated" : "uncalibrated",
      direction[0] == -1 ? "hopper" : direction[0] == 1 ? "tray" : "not set");
    Serial.printf("UTC clock: %lld (%s); WiFi RSSI: %d dBm; free heap: %u bytes\n",
      static_cast<long long>(time(nullptr)),
      time(nullptr) >= 1700000000 ? "synchronized" : "waiting for NTP",
      WiFi.RSSI(), ESP.getFreeHeap());
    if (WiFi.status() == WL_CONNECTED) {
      String host = SUPABASE_URL;
      host.replace("https://", "");
      int slash = host.indexOf('/');
      if (slash >= 0) host.remove(slash);
      IPAddress address;
      bool resolved = WiFi.hostByName(host.c_str(), address);
      Serial.printf("Supabase DNS: %s\n", resolved ? address.toString().c_str() : "FAILED");
    }
    return;
  }
  if (line == "stop") {
    armed = false;
    if (phase != IDLE) finish(false, "operator stop");
    motorsOff();
    Serial.println("Disarmed.");
    return;
  }
  if (phase != IDLE) { Serial.println("Busy. Use stop."); return; }
  if (line == "arm") {
    armed = pwmReady;
    Serial.println(armed ? "Armed. Timed or calibrated feeding can run." : "PWM fault.");
    return;
  }
  char command[16] = {}, mode[16] = {};
  int feeder = 0;
  float value = 0;
  sscanf(line.c_str(), "%15s %d", command, &feeder);
  int i = feeder == FEEDER_NUMBER ? 0 : -1;
  if (i < 0 || i >= FEEDER_COUNT) {
    Serial.printf("This board controls Feeder %d only (%s).\n", FEEDER_NUMBER, DEVICE_ID);
    Serial.printf("Commands: tare %d | cal %d 1000 | mode %d hopper/tray | read %d | raw %d | arm | jog %d | feed %d 50 | test60 %d | stop.\n",
                  FEEDER_NUMBER, FEEDER_NUMBER, FEEDER_NUMBER, FEEDER_NUMBER, FEEDER_NUMBER, FEEDER_NUMBER, FEEDER_NUMBER, FEEDER_NUMBER);
    return;
  }
  if (line == "test60 3" && FEEDER_NUMBER == 3) {
    if (!managed_portion::localMotorTestAllowed(armed, pwmReady, phase == IDLE,
                                               cloudId.length() != 0, motorCutoffHandle != nullptr)) {
      Serial.println("Test rejected: send stop first; check PWM/cutoff and resolve any pending cloud result.");
      return;
    }
    beginTimedFeed(i, managed_portion::localMotorTestMs / 1000.0f);
    if (phase == JOG) Serial.println("Local motor test: 60 seconds at configured PWM; send stop to end early. Feed weight is not measured.");
    return;
  }
  if (!strcmp(command, "jog")) {
    if (!armed || !pwmReady || cloudId.length()) { Serial.println("Jog rejected: arm first; resolve pending cloud result."); return; }
    beginTimedFeed(i, JOG_DURATION_MS / 1000.0f);
    Serial.printf("Feeder %d: jogging for %lu ms. Send stop to end early.\n", feeder, JOG_DURATION_MS);
    return;
  }
  if (!strcmp(command, "feed")) {
    sscanf(line.c_str(), "%15s %d %f", command, &feeder, &value);
    if (cloudId.length() || !validRequest(i, value)) Serial.println("Rejected: check arm, amount, and pending cloud result.");
    else beginFeed(i, value);
    return;
  }
  if (armed) { Serial.println("Send stop before calibration/settings/read."); return; }
  if (!strcmp(command, "raw")) {
    const uint32_t rawStarted = millis();
    while (!scales[i].is_ready() && uint32_t(millis() - rawStarted) < 1000) delay(1);
    if (!scales[i].is_ready()) Serial.println("HX711 not ready; no conversion available now.");
    else {
      const long sample = scales[i].read();
      Serial.printf("HX711 raw ADC: %ld%s\n", sample,
                    sample <= -8388600L || sample >= 8388600L ? " (saturated)" : "");
    }
    return;
  }
  if (!strcmp(command, "mode")) {
    sscanf(line.c_str(), "%15s %d %15s", command, &feeder, mode);
    int d = !strcmp(mode, "hopper") ? -1 : !strcmp(mode, "tray") ? 1 : 0;
    if (!d) { Serial.println("Use hopper or tray."); return; }
    feedLevelSample.valid = false;
    idleMeasurement.reset();
    direction[i] = d;
    prefs.putInt(key("mode", i).c_str(), d);
    Serial.println("Mode saved.");
    return;
  }
  const bool calibrating = !strcmp(command, "cal");
  if (calibrating) {
    sscanf(line.c_str(), "%15s %d %f", command, &feeder, &value);
    if (!tared[i] || !isfinite(value) || value <= 0) {
      Serial.println("Tare empty first, then use cal with positive known grams."); return;
    }
  }
  double raw;
  if (!averageRaw(i, raw, calibrating, value)) {
    Serial.println("HX711 unavailable, saturated or unstable; settings unchanged."); return;
  }
  if (!strcmp(command, "tare")) {
    feedLevelSample.valid = false;
    idleMeasurement.reset();
    portionMeasurement.reset();
    offset[i] = lround(raw);
    tared[i] = true;
    prefs.putLong(key("zero", i).c_str(), offset[i]);
    prefs.putBool(key("tare", i).c_str(), true);
    Serial.println("Empty platform/container zero saved. No automatic boot tare.");
  } else if (!strcmp(command, "cal")) {
    sscanf(line.c_str(), "%15s %d %f", command, &feeder, &value);
    if (!tared[i] || !isfinite(value) || value <= 0 || fabs(raw - offset[i]) < 100) {
      Serial.println("Tare empty first, then add known grams and use cal."); return;
    }
    feedLevelSample.valid = false;
    idleMeasurement.reset();
    portionMeasurement.reset();
    factor[i] = (raw - offset[i]) / value;
    prefs.putFloat(key("factor", i).c_str(), factor[i]);
    Serial.printf("Saved factor %.6f counts/g. Remove mass and verify read.\n", factor[i]);
  } else if (!strcmp(command, "read")) {
    if (fabsf(factor[i]) > 0.001f) Serial.printf("Feeder %d: %.1f g\n", feeder, (raw - offset[i]) / factor[i]);
    else Serial.printf("Uncalibrated raw ADC: %.0f\n", raw);
  } else Serial.println("Unknown command.");
}

void serviceSerial() {
  while (Serial.available()) {
    char c = Serial.read();
    if (c == '\n') { handleLine(serialLine); serialLine = ""; }
    else if (c != '\r') {
      if (serialLine.length() < 96) serialLine += c;
      else serialLine = "";
    }
  }
}

int request(const char* method, const String& path, const String& body,
            String& response, const char* prefer) {
  if (!cloudReady || !cloudRequestMutex) return -101;
  CloudRequestLock lock;
  if (WiFi.status() != WL_CONNECTED) return -102;
  if (time(nullptr) < 1700000000) return -103;
  WiFiClientSecure client;
  client.setCACert(SUPABASE_ROOT_CA);
  client.setHandshakeTimeout(12);
  HTTPClient http;
  http.setConnectTimeout(10000);
  http.setTimeout(10000);
  if (!http.begin(client, String(SUPABASE_URL) + "/rest/v1/" + path)) return -104;
  http.addHeader("apikey", SUPABASE_ANON_KEY);
  http.addHeader("Authorization", String("Bearer ") + SUPABASE_ANON_KEY);
  http.addHeader("Content-Type", "application/json");
  http.addHeader("Prefer", prefer);
  int code = http.sendRequest(method, body);
  if (code < 0) {
    char tlsMessage[160] = {};
    int tlsCode = client.lastError(tlsMessage, sizeof(tlsMessage));
    Serial.printf("Cloud request error %d (%s); TLS %d (%s)\n", code,
      http.errorToString(code).c_str(), tlsCode, tlsMessage);
  }
  response = http.getString();
  http.end();
  return code;
}

String utcNow() {
  time_t now = time(nullptr);
  struct tm tm;
  gmtime_r(&now, &tm);
  char out[25];
  strftime(out, sizeof(out), "%Y-%m-%dT%H:%M:%SZ", &tm);
  return String(out);
}

// The main loop samples HX711 while idle for telemetry; motor runs suspend reads.
void serviceIdleFeedLevel() {
  if (phase != IDLE && phase != JOG) { feedLevelSample.valid = false; idleMeasurement.reset(); return; }
  if (!scales[0].is_ready()) return;
  const long raw = scales[0].read();
  const uint32_t now = millis();
  feedLevelSample.update(raw, offset[0], factor[0], tared[0], direction[0], now);
  if (raw <= -8388600L || raw >= 8388600L || !tared[0] ||
      !isfinite(factor[0]) || fabsf(factor[0]) <= 0.001f) {
    idleMeasurement.reset(); return;
  }
  idleMeasurement.add((double(raw) - offset[0]) / factor[0], now);
  if (feedLevelSample.valid) feedLevelSample.kg = float(fmax(0.0, idleMeasurement.display) / 1000.0);
  if (phase != IDLE) feedLevelSample.valid = false;
}

String utcAt(time_t instant) {
  struct tm tm;
  gmtime_r(&instant, &tm);
  char out[25];
  strftime(out, sizeof(out), "%Y-%m-%dT%H:%M:%SZ", &tm);
  return String(out);
}

void publishHeartbeatState() {
  if (!heartbeatStateQueue) return;
  const bool calibrated = tared[0] && isfinite(factor[0]) && fabsf(factor[0]) > 0.001f;
  HeartbeatState state = {armed, calibrated, direction[0],
    phase == IDLE && calibrated && direction[0] == -1 && feedLevelSample.fresh(millis()),
    feedLevelSample.kg, feedLevelSample.at};
  xQueueOverwrite(heartbeatStateQueue, &state);
}

void heartbeatTask(void*) {
  unsigned long lastAttempt = millis() - 10000UL;
  for (;;) {
    vTaskDelay(pdMS_TO_TICKS(100));
    if (millis() - lastAttempt < 10000UL) continue;
    lastAttempt = millis();
    HeartbeatState state;
    if (xQueuePeek(heartbeatStateQueue, &state, 0) != pdTRUE) continue;
    String response;
    JsonDocument body;
    body["device_id"] = DEVICE_ID;
    body["control_boot_id"] = controlBootId;
    body["name"] = DEVICE_NAME;
    body["last_seen_at"] = utcNow();
    body["online"] = true;
    body["wifi_rssi"] = WiFi.RSSI();
    body["armed"] = state.armed;
    body["calibrated"] = state.calibrated;
    body["scale_mode"] = state.direction == -1 ? "hopper" : state.direction == 1 ? "tray" : "unset";
    // Reject a cached sample if the main loop stalls or the hopper scale fails.
    const uint32_t sampleAge = uint32_t(millis() - state.feedSampleAt);
    const time_t timestamp = time(nullptr);
    if (state.feedValid && sampleAge <= 5000 && timestamp >= 1700000000) {
      body["feed_weight_kg"] = state.feedKg;
      body["feed_weight_updated_at"] = utcAt(timestamp - ((sampleAge + 999) / 1000));
    } else {
      body["feed_weight_kg"] = nullptr;
      body["feed_weight_updated_at"] = nullptr;
    }
    body["firmware_version"] = "single-feeder-cloud-1.4";
    String payload;
    serializeJson(body, payload);
    int heartbeatCode = request("POST", "devices?on_conflict=device_id", payload, response,
            "resolution=merge-duplicates,return=minimal");
    Serial.printf("Cloud heartbeat HTTP %d (200/201/204 = OK).\n", heartbeatCode);
  }
}

bool startHeartbeatTask() {
  cloudRequestMutex = xSemaphoreCreateMutex();
  heartbeatStateQueue = xQueueCreate(1, sizeof(HeartbeatState));
  if (!cloudRequestMutex || !heartbeatStateQueue) return false;
  publishHeartbeatState();
  // The Arduino motor loop runs on core 1; networking stays on core 0.
  return xTaskCreatePinnedToCore(heartbeatTask, "heartbeat", 16384, nullptr,
                                1, nullptr, 0) == pdPASS;
}

// Executed only when idle; a state change never starts a motor.
bool serviceControlRequest() {
  String response;
  int code = request("GET", String("feeder_control_requests?device_id=eq.") + DEVICE_ID +
      "&boot_id=eq." + controlBootId + "&status=eq.pending&order=created_at.desc&limit=1",
      "", response, "return=representation");
  JsonDocument list;
  if (code != 200 || deserializeJson(list, response) || !list.is<JsonArray>() || list.size() != 1) return false;
  int64_t id = list[0]["id"] | int64_t(0);
  if (id <= 0) return true;
  JsonDocument claimBody;
  claimBody["p_id"] = id;
  claimBody["p_device_id"] = DEVICE_ID;
  claimBody["p_boot_id"] = controlBootId;
  String payload;
  serializeJson(claimBody, payload);
  code = request("POST", "rpc/claim_feeder_control", payload, response, "return=representation");
  JsonDocument claim;
  if (code != 200 || deserializeJson(claim, response) || !claim.is<JsonObject>() ||
      !claim["enabled"].is<bool>()) return true;
  int64_t expiry = claim["expires_at_epoch"] | int64_t(0);
  bool wanted = claim["enabled"].as<bool>();
  bool valid = time(nullptr) >= 1700000000 && time(nullptr) < expiry && phase == IDLE;
  bool success = valid && (!wanted || pwmReady);
  if (success) {
    armed = wanted;
    if (!armed) motorsOff();
    publishHeartbeatState();
    Serial.println(armed ? "Cloud: feeding enabled." : "Cloud: feeding disabled.");
  }
  JsonDocument result;
  result["p_id"] = id;
  result["p_device_id"] = DEVICE_ID;
  result["p_boot_id"] = controlBootId;
  result["p_success"] = success;
  payload = "";
  serializeJson(result, payload);
  request("POST", "rpc/finish_feeder_control", payload, response, "return=representation");
  return true;
}

void serviceCloud() {
  if (!cloudReady || phase != IDLE) return;
  wifiFallback.tick();
  if (WiFi.status() != WL_CONNECTED) {
    return;
  }
  if (millis() - lastPoll < 3000) return;
  lastPoll = millis();
  String response;
  if (cloudId.length()) {
    // Retried after network failure; never rerun a claimed command.
    JsonDocument body;
    if (deserializeJson(body, pendingResult) || !body.is<JsonObject>()) {
      body.clear();
      body["status"] = pendingResult == "done" ? "done" : "failed";
      body["result_reason"] = pendingResult == "done"
        ? "legacy unmeasured result" : "controller restarted before result was saved";
      body["dispensed_grams"] = nullptr;
    }
    body["handled_at"] = utcNow();
    String payload;
    serializeJson(body, payload);
    int code = request("PATCH", "feed_commands?id=eq." + cloudId + "&device_id=eq." + DEVICE_ID,
                       payload, response, "return=representation");
    JsonDocument result;
    if (code == 200 && !deserializeJson(result, response) && result.is<JsonArray>() && result.size() == 1) {
      prefs.remove("command");
      prefs.remove("result");
      cloudId = "";
      pendingResult = "";
    }
    return;
  }
  if (serviceControlRequest()) return;
  if (!armed) return;
  int code = request("GET", String("feed_commands?device_id=eq.") + DEVICE_ID +
      "&status=eq.pending&order=created_at.asc&limit=1", "", response, "return=representation");
  JsonDocument doc;
  if (code != 200 || deserializeJson(doc, response) || !doc.is<JsonArray>() || doc.size() != 1) return;
  JsonObject cmd = doc[0];
  int64_t id = cmd["id"] | int64_t(0);
  if (id <= 0) return;
  String idString = String((long long)id);
  const char* feederId = cmd["feeder_id"] | "";
  const char* action = cmd["action"] | "";
  float grams = cmd["grams"] | 0.0f;
  float seconds = cmd["duration_seconds"] | 0.0f;
  int i = !strcmp(feederId, FEEDER_ID) ? 0 : -1;
  bool timed = grams == 0;
  bool valid = !strcmp(action, "feed") &&
    (timed ? validTimedRequest(i, seconds) : validRequest(i, grams));
  // Atomic pending -> processing transition; require the updated row back.
  code = request("PATCH", "feed_commands?id=eq." + idString + "&device_id=eq." + DEVICE_ID + "&status=eq.pending",
                 "{\"status\":\"processing\"}", response, "return=representation");
  JsonDocument claimed;
  if (code != 200 || deserializeJson(claimed, response) || !claimed.is<JsonArray>() || claimed.size() != 1) return;
  // Save a failure outcome BEFORE running. A restart aborts instead of repeating.
  const String restartResult = "{\"status\":\"failed\",\"result_reason\":\"controller restarted before result was saved\",\"dispensed_grams\":null}";
  if (prefs.putString("result", restartResult) == 0 || prefs.putString("command", idString) == 0) {
    Serial.println("NVS failure; command left processing; inspect manually."); armed = false; return;
  }
  cloudId = idString;
  pendingResult = restartResult;
  if (valid) {
    if (timed) beginTimedFeed(i, seconds);
    else beginFeed(i, grams);
  }
  else {
    measuredValid = false;
    started = millis();
    finish(false, "feeder assignment, arm state, or amount invalid");
  }
}

void setup() {
  Serial.begin(115200);
  // Pull-down resistors on enables also keep drivers disabled before setup.
  for (int i = 0; i < FEEDER_COUNT; ++i) {
    pinMode(ENABLE[i], OUTPUT); digitalWrite(ENABLE[i], LOW);
    pinMode(INACTIVE_PWM[i], OUTPUT); digitalWrite(INACTIVE_PWM[i], LOW);
    pinMode(DRIVE_PWM[i], OUTPUT); digitalWrite(DRIVE_PWM[i], LOW);
    if (!ledcAttach(DRIVE_PWM[i], 1000, 8)) pwmReady = false;
  }
  motorsOff();
  if (xTaskCreatePinnedToCore(motorCutoffTask, "motor-cutoff", 3072, nullptr,
        configMAX_PRIORITIES - 2, &motorCutoffHandle, 1) != pdPASS) {
    pwmReady = false;
    Serial.println("Motor cutoff task unavailable; feeding disabled.");
  }
  wifiProvisioning.checkBootButton(3, WIFI_SETUP_PASSWORD);
  if (!prefs.begin(NVS_NAMESPACE, false)) { pwmReady = false; Serial.println("NVS unavailable; feeding disabled."); }
  for (int i = 0; i < FEEDER_COUNT; ++i) {
    scales[i].begin(DOUT[i], HX_SCK[i]);
    factor[i] = prefs.getFloat(key("factor", i).c_str(), 0);
    offset[i] = prefs.getLong(key("zero", i).c_str(), 0);
    tared[i] = prefs.getBool(key("tare", i).c_str(), false);
    direction[i] = prefs.getInt(key("mode", i).c_str(), 0);
  }
  cloudId = prefs.getString("command", "");
  pendingResult = prefs.getString("result", "failed");
  static String provisionedSsid, provisionedPassword;
  wifiProvisioning.load(provisionedSsid, provisionedPassword);
  const char* primarySsid = provisionedSsid.length() ? provisionedSsid.c_str() : WIFI_SSID;
  const char* primaryPassword = provisionedSsid.length() ? provisionedPassword.c_str() : WIFI_PASSWORD;
  cloudReady = CLOUD_ENABLED && wifiFallback.available(primarySsid, HOTSPOT_SSID) && strlen(SUPABASE_ANON_KEY) &&
               strstr(SUPABASE_ROOT_CA, "BEGIN CERTIFICATE");
  if (cloudReady) {
    wifiFallback.begin(primarySsid, primaryPassword, HOTSPOT_SSID, HOTSPOT_PASSWORD);
    configTime(0, 0, "pool.ntp.org", "time.google.com");
    Serial.println("Connecting to WiFi and synchronizing time for HTTPS. Type status to check.");
  } else {
    Serial.println("Cloud disabled or configuration incomplete. Check config.h and secrets.h.");
  }
  char bootToken[17];
  snprintf(bootToken, sizeof(bootToken), "%08lx%08lx",
           static_cast<unsigned long>(esp_random()), static_cast<unsigned long>(esp_random()));
  controlBootId = bootToken;
  if (cloudReady && !startHeartbeatTask()) {
    cloudReady = false;
    Serial.println("Heartbeat task unavailable; cloud feeding disabled.");
  }
  Serial.printf("%s ready: Feeder %d only, DISARMED. Type help. Nothing runs on boot.\n", DEVICE_ID, FEEDER_NUMBER);
}

void serviceWeightDebug() {
  if (!weight_measurement::serialDebug) return;
  static uint32_t last = 0;
  const uint32_t now = millis();
  if (uint32_t(now - last) < weight_measurement::debugIntervalMs) return;
  last = now;
  const auto& sample = (phase != IDLE && phase != JOG) ? portionMeasurement : idleMeasurement;
  const bool fresh = sample.fresh(now);
  char line[128];
  const int size = snprintf(line, sizeof(line),
    "W raw=%.2f filt=%.2f disp=%.2f stable=%d motor=%d target=%.1f final=%.2f g\n",
    fresh ? sample.raw : NAN, fresh ? sample.filtered : NAN, fresh ? sample.display : NAN,
    fresh && sample.stability.stable(now), motorWindowRunning(), diagnosticTarget,
    measuredValid ? double(delivered) : NAN);
  if (size > 0 && size < int(sizeof(line)) && Serial.availableForWrite() >= size)
    Serial.write(reinterpret_cast<const uint8_t*>(line), size);
}

void loop() {
  serviceSerial();
  updateFeed();
  serviceIdleFeedLevel();
  publishHeartbeatState();
  serviceWeightDebug();
  serviceCloud();
  delay(1);
}
