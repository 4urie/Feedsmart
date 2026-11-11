// ESP32-WROOM-32, Arduino ESP32 core 3.x.
// Libraries: HX711 Arduino Library, ArduinoJson 7.x, ESP_SSLClient 3.1.3.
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
#include <esp_arduino_version.h>
#include <esp_heap_caps.h>
#include <math.h>
#include <time.h>
#include "config.h"
#include "feed_level.h"
#include "portion_runtime.h"
#include "tls_probe.h"
#include "crypto_check.h"
#include "software_tls_network.h"

// One feeder per ESP32. Index 0 is FEEDER_NUMBER from config.h.
// GPIO numbers, not header positions.
constexpr int FEEDER_COUNT = 1;
const uint8_t RPWM[] = {27};
const uint8_t LPWM[] = {14};
// Reverse Feeder 2: drive LPWM, keep RPWM low.
const uint8_t* const DRIVE_PWM = LPWM;
const uint8_t* const INACTIVE_PWM = RPWM;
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
enum Phase { IDLE, FEED, TIMED_FEED, JOG };
Phase phase = IDLE;
int active = -1;
unsigned long started = 0, phaseAt = 0, timedRunMs = 0;
double delivered = 0;
double diagnosticTarget = NAN;
feeder2_portion::Controller portionController;
String cloudId;
String pendingResult;
bool measuredValid = false;
portMUX_TYPE motorMux = portMUX_INITIALIZER_UNLOCKED;
bool motorWindowActive = false;
bool motorWindowTimed = false;
int motorWindowFault = 0;
feeder2_portion::Guard motorGuard;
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
weight_measurement::Pipeline idleMeasurement;
QueueHandle_t heartbeatStateQueue = nullptr;
SemaphoreHandle_t cloudRequestMutex = nullptr;
// Serialize TLS allocations while keeping all motor control on the loop task.
class CloudRequestLock {
 public:
  CloudRequestLock() { xSemaphoreTake(cloudRequestMutex, portMAX_DELAY); }
  ~CloudRequestLock() { xSemaphoreGive(cloudRequestMutex); }
};

int request(const char* method, const String& path, const String& body,
            String& response, const char* prefer);

String key(const char* prefix, int i) { return String(prefix) + String(i); }

// The cutoff task only disables the driver GPIO. It never waits for the
// network, Serial, HX711, Preferences, or the LEDC driver.
void motorCutoffTask(void*) {
  for (;;) {
    portENTER_CRITICAL(&motorMux);
    const uint32_t now = millis();
    if (motorWindowActive) {
      const auto decision = motorWindowTimed
        ? feeder2_portion::timedCutoff(now, motorWindowAt, motorWindowMs)
        : feeder2_portion::cutoff(now, motorWindowAt, motorWindowMs, motorGuard);
      if (decision.stop) {
        digitalWrite(ENABLE[0], LOW);
        motorWindowStoppedAt = millis();
        motorWindowActive = false;
        if (decision.fault) motorWindowFault = decision.fault;
        if (portion::motorTimingFault(motorWindowMs, motorWindowStoppedAt - motorWindowAt, 0))
          motorWindowFault = 1;
      }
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

bool startMotorWindow(int i, uint32_t duration, uint8_t pwm, bool timed = false) {
  motorsOff();
  if (!motorCutoffHandle || !duration || !ledcWrite(DRIVE_PWM[i], pwm)) return false;
  portENTER_CRITICAL(&motorMux);
  const uint32_t now = millis();
  const auto decision = timed ? feeder2_portion::timedCutoff(now, now, duration)
                              : feeder2_portion::cutoff(now, now, duration, motorGuard);
  const bool allowed = !motorWindowFault && !decision.stop;
  if (allowed) {
    motorWindowAt = motorWindowStoppedAt = now;
    motorWindowMs = duration;
    motorWindowTimed = timed;
    motorWindowActive = true;
    digitalWrite(ENABLE[i], HIGH);
  } else if (decision.fault) motorWindowFault = decision.fault;
  portEXIT_CRITICAL(&motorMux);
  return allowed;
}

bool motorWindowRunning() {
  portENTER_CRITICAL(&motorMux);
  const bool running = motorWindowActive;
  portEXIT_CRITICAL(&motorMux);
  return running;
}

const char* motorFaultReason() {
  portENTER_CRITICAL(&motorMux);
  const int fault = motorWindowFault;
  portEXIT_CRITICAL(&motorMux);
  return feeder2_portion::cutoffReason(fault);
}

void resetMotorGuard() {
  motorsOff();
  portENTER_CRITICAL(&motorMux);
  motorWindowFault = 0;
  motorGuard = feeder2_portion::Guard();
  portEXIT_CRITICAL(&motorMux);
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
  const bool hasLastSettled = phase == FEED && portionController.hasSettledMeasurement &&
    isfinite(portionController.actual) && portionController.actual >= 0;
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
    if (!success && !measuredValid && hasLastSettled)
      result["last_settled_grams"] = portionController.actual;
    pendingResult = "";
    serializeJson(result, pendingResult);
    if (prefs.putString("result", pendingResult) == 0)
      Serial.println("Result persistence failed; the saved restart outcome remains a failure.");
  }
}

bool validRequest(int i, float grams) {
  return armed && pwmReady && phase == IDLE && i >= 0 && i < FEEDER_COUNT &&
         portion::dispenseDurationMs(grams) != 0;
}

void beginFeed(int i, float grams) {
  resetMotorGuard();
  active = i;
  delivered = 0;
  measuredValid = false;
  started = millis();
  diagnosticTarget = grams;
  timedRunMs = portion::dispenseDurationMs(grams);
  if (!startMotorWindow(i, timedRunMs, MOTOR_PWM, true)) {
    finish(false, "motor start failed");
    return;
  }
  phase = TIMED_FEED;
  phaseAt = motorWindowAt;
  Serial.printf("Feeder %d: %.0f g => timed dispense for %lu ms at %.3f g/s; actual grams are unmeasured.\n",
    FEEDER_NUMBER, grams, timedRunMs, portion::dispenseGramsPerSecond);
}

bool validTimedRequest(int i, float seconds) {
  return armed && pwmReady && phase == IDLE && i >= 0 && i < FEEDER_COUNT &&
         isfinite(seconds) && seconds >= 1 && seconds <= 30;
}

void beginTimedFeed(int i, float seconds) {
  resetMotorGuard();
  active = i;
  delivered = 0;
  measuredValid = false;
  diagnosticTarget = NAN;
  timedRunMs = static_cast<unsigned long>(seconds * 1000);
  started = millis();
  if (!startMotorWindow(i, timedRunMs, MOTOR_PWM, true)) {
    finish(false, "motor start failed");
    return;
  }
  phase = JOG;
  phaseAt = motorWindowAt;
  Serial.printf("Feeder %d: timed dispense for %lu ms (grams unmeasured)\n", FEEDER_NUMBER, timedRunMs);
}

bool startUiJog(uint32_t durationMs) {
  if (durationMs < MIN_JOG_MS || durationMs > MAX_JOG_MS || !armed || !pwmReady ||
      phase != IDLE || cloudId.length()) return false;
  beginTimedFeed(0, durationMs / 1000.0f);
  return phase == JOG;
}

void stopUiJog() {
  if (phase == JOG) finish(false, "operator stop");
}


void updateFeed() {
  if (phase == IDLE) return;
  if (phase == TIMED_FEED) {
    if (!motorWindowRunning() || portion::deadlineReached(millis(), phaseAt, timedRunMs)) {
      motorsOff();
      const char* fault = motorFaultReason();
      finish(!fault, fault ? fault : "time-based dispense complete");
    }
    return;
  }
  if (phase == JOG) {
    if (!motorWindowRunning() || portion::deadlineReached(millis(), phaseAt, timedRunMs)) {
      motorsOff();
      const char* fault = motorFaultReason();
      finish(!fault, fault ? fault : "timed motor run complete");
    }
    return;
  }
  bool ready = false, invalid = false;
  double weight = NAN;
  if (scales[active].is_ready()) {
    const long raw = scales[active].read();
    invalid = raw <= -8388600L || raw >= 8388600L;
    if (!invalid) {
      weight = (double(raw) - offset[active]) / factor[active];
      ready = true;
    }
  }
  // The independent task may already have stopped the driver during a read.
  portENTER_CRITICAL(&motorMux);
  const bool running = motorWindowActive;
  const uint32_t stoppedAt = motorWindowStoppedAt;
  const int fault = motorWindowFault;
  portEXIT_CRITICAL(&motorMux);
  const auto previousPhase = portionController.phase;
  const auto decision = portionController.update(millis(), ready, weight, invalid,
    running, stoppedAt, feeder2_portion::cutoffReason(fault));
  portENTER_CRITICAL(&motorMux);
  motorGuard = portionController.guard;
  portEXIT_CRITICAL(&motorMux);
  delivered = portionController.actual;
  measuredValid = portionController.measuredValid;
  if (decision.action == feeder2_portion::Action::finished) {
    finish(portionController.success, portionController.reason);
  } else if (decision.action == feeder2_portion::Action::stop) {
    motorsOff();
  } else if (decision.action == feeder2_portion::Action::start) {
    Serial.printf("Feeder %d: target %.1f g, measured %.1f g, remaining %.1f g; %s %s, PWM %u, ON %lu ms.\n",
      FEEDER_NUMBER, portionController.guard.target, delivered,
      portionController.guard.target - delivered, portionController.bulk ? "bulk" : "pulse",
      portionController.stage.name, unsigned(decision.pwm), (unsigned long)decision.duration);
    if (!startMotorWindow(active, decision.duration, decision.pwm)) {
      const char* reason = motorFaultReason();
      finish(false, reason ? reason : "motor start rejected");
    }
  } else if (previousPhase != portionController.phase &&
             portionController.phase == feeder2_portion::Controller::Phase::retry) {
    Serial.println("Scale unstable; motor off, waiting 500 ms before one fresh retry.");
  }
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
    if (!readRaw(i, raw)) return false;
    const uint32_t now = millis();
    if (count && uint32_t(now - last) >= weight_measurement::staleMs) return false;
    if (!count) first = now;
    last = now;
    low = fmin(low, raw); high = fmax(high, raw);
    mean += (raw - mean) / ++count;
    if (count < weight_measurement::minimumSamples ||
        uint32_t(now - first) < weight_measurement::stabilityDurationMs) continue;
    if (!weight_measurement::calibrationStable(low, high, mean, offset[i],
        factor[i], calibration ? mass : 0)) return false;
    average = mean;
    return true;
  }
  return false;
}

String supabaseHost() {
  String host = SUPABASE_URL;
  host.replace("https://", "");
  int slash = host.indexOf('/');
  if (slash >= 0) host.remove(slash);
  // Do not print credentials if someone has accidentally put them in the URL.
  int at = host.lastIndexOf('@');
  if (at >= 0) host = host.substring(at + 1);
  return host;
}

void testTlsHost(const char* label, const char* host, bool useHttp11Alpn) {
  static const char* protocols[] = {"http/1.1", nullptr};
  WiFiClientSecure testClient;
  testClient.setCACert(SUPABASE_ROOT_CA);
  testClient.setHandshakeTimeout(12);
  if (useHttp11Alpn) testClient.setAlpnProtocols(protocols);
  Serial.printf("TLS test %s: connecting...\n", label);
  if (testClient.connect(host, 443, 10000)) {
    Serial.printf("TLS test %s: VERIFIED\n", label);
  } else {
    char tlsMessage[160] = {};
    int tlsCode = testClient.lastError(tlsMessage, sizeof(tlsMessage));
    Serial.printf("TLS test %s: FAILED; TLS %d (%s)\n", label, tlsCode, tlsMessage);
  }
  testClient.stop();
}

void runTlsCheck() {
  if (armed || phase != IDLE) {
    Serial.println("Send stop before tlscheck.");
    return;
  }
  if (WiFi.status() != WL_CONNECTED || time(nullptr) < 1700000000) {
    Serial.println("Connect Wi-Fi and wait for the clock before tlscheck.");
    return;
  }
  const String host = supabaseHost();
  Serial.printf("TLS check: project host %s; Arduino ESP32 core %s\n",
    host.c_str(), ESP_ARDUINO_VERSION_STR);
  Serial.printf("Chip: %s revision %u; largest free block: %u bytes\n",
    ESP.getChipModel(), ESP.getChipRevision(),
    static_cast<unsigned>(heap_caps_get_largest_free_block(MALLOC_CAP_8BIT)));
  testTlsHost("project default", host.c_str(), false);
  testTlsHost("project HTTP/1.1", host.c_str(), true);
  // The current Google chain is also trusted by the configured GTS Root R4.
  // This control checks another HTTPS endpoint without sending any API key.
  testTlsHost("Google default", "www.google.com", false);
  Serial.println("TLS check finished. Normal heartbeat retry continues.");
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
    Serial.printf("WiFi profile: %s\n", wifiFallback.profile());
    Serial.println("Cloud TLS: certificate-verified software AES (TLS 1.2)");
    Serial.printf("UTC clock: %lld (%s); WiFi RSSI: %d dBm; free heap: %u bytes\n",
      static_cast<long long>(time(nullptr)),
      time(nullptr) >= 1700000000 ? "synchronized" : "waiting for NTP",
      WiFi.RSSI(), ESP.getFreeHeap());
    if (WiFi.status() == WL_CONNECTED) {
      String host = supabaseHost();
      IPAddress address;
      bool resolved = WiFi.hostByName(host.c_str(), address);
      Serial.printf("Supabase host: %s; DNS: %s\n", host.c_str(),
        resolved ? address.toString().c_str() : "FAILED");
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
  if (line == "cloudcheck") {
    if (armed) { Serial.println("Send stop before cloudcheck."); return; }
    String response;
    int code = request("GET", String("devices?select=device_id&device_id=eq.") + DEVICE_ID,
      "", response, "return=representation");
    if (code == 200) {
      JsonDocument doc;
      const auto error = deserializeJson(doc, response);
      if (!error && doc.is<JsonArray>()) {
        Serial.printf("Cloud check: GET HTTP 200, JSON array with %u device row(s).\n",
          static_cast<unsigned>(doc.size()));
      } else {
        Serial.println("Cloud check: HTTP 200 but response JSON was not an array.");
      }
    } else {
      Serial.printf("Cloud check: GET HTTP %d.\n", code);
    }
      return;
  }
  if (line == "cryptocheck") {
    if (armed) { Serial.println("Send stop before cryptocheck."); return; }
    runCryptoCheck();
    return;
  }
  if (line == "tlscheck") { runTlsCheck(); return; }
  if (line == "tlsprobe" || line == "tlsprobe p256") {
    if (armed) { Serial.println("Send stop before tlsprobe."); return; }
    if (WiFi.status() != WL_CONNECTED || time(nullptr) < 1700000000) {
      Serial.println("Connect Wi-Fi and wait for the clock before tlsprobe.");
      return;
    }
    const String host = supabaseHost();
    runTlsProbe(host.c_str(), SUPABASE_ROOT_CA, line == "tlsprobe p256");
      return;
  }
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
    Serial.printf("Commands: tare %d | cal %d 1000 | mode %d hopper/tray | read %d | arm | jog %d | feed %d 50 | stop.\n",
                  FEEDER_NUMBER, FEEDER_NUMBER, FEEDER_NUMBER, FEEDER_NUMBER, FEEDER_NUMBER, FEEDER_NUMBER);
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
  SoftwareTlsNetworkClient client(SUPABASE_ROOT_CA);
  HTTPClient http;
  http.setConnectTimeout(5000);
  http.setTimeout(5000);
  http.setReuse(false);
  if (!http.begin(client, String(SUPABASE_URL) + "/rest/v1/" + path)) return -104;
  http.addHeader("apikey", SUPABASE_ANON_KEY);
  http.addHeader("Authorization", String("Bearer ") + SUPABASE_ANON_KEY);
  http.addHeader("Content-Type", "application/json");
  http.addHeader("Prefer", prefer);
  int code = http.sendRequest(method, body);
  if (code < 0) {
    Serial.printf("Cloud request error %d (%s). Check WiFi, clock, and certificate.\n",
      code, http.errorToString(code).c_str());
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
  if (phase != IDLE) { feedLevelSample.valid = false; idleMeasurement.reset(); return; }
  if (!scales[0].is_ready()) return;
  const long raw = scales[0].read();
  const uint32_t now = millis();
  feedLevelSample.update(raw, offset[0], factor[0], tared[0], direction[0], now);
  if (raw <= -8388600L || raw >= 8388600L || !tared[0] ||
      !isfinite(factor[0]) || fabsf(factor[0]) <= 0.001f) {
    idleMeasurement.reset(); return;
  }
  idleMeasurement.add((double(raw) - offset[0]) / factor[0], now);
  // Preserve validity/timestamps and cloud fields; only the display value changes.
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
    pinMode(LPWM[i], OUTPUT); digitalWrite(LPWM[i], LOW);
    pinMode(RPWM[i], OUTPUT); digitalWrite(RPWM[i], LOW);
    if (!ledcAttach(DRIVE_PWM[i], 1000, 8)) pwmReady = false;
  }
  motorsOff();
  if (xTaskCreatePinnedToCore(motorCutoffTask, "motor-cutoff", 3072, nullptr,
        configMAX_PRIORITIES - 2, &motorCutoffHandle, 1) != pdPASS) {
    pwmReady = false;
    Serial.println("Motor cutoff task unavailable; feeding disabled.");
  }
  wifiProvisioning.checkBootButton(2, WIFI_SETUP_PASSWORD);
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
  bool wifiConfigured = wifiFallback.available(primarySsid, HOTSPOT_SSID);
  bool softwareAesOk = softwareTlsAesSelfTest();
  Serial.printf("Software AES self-test: %s\n", softwareAesOk ? "PASS" : "FAIL");
  cloudReady = CLOUD_ENABLED && wifiConfigured && softwareAesOk && strlen(SUPABASE_ANON_KEY) &&
               strstr(SUPABASE_ROOT_CA, "BEGIN CERTIFICATE");
  if (cloudReady) {
    wifiFallback.begin(primarySsid, primaryPassword, HOTSPOT_SSID, HOTSPOT_PASSWORD);
    configTime(0, 0, "pool.ntp.org", "time.google.com");
    Serial.println("Connecting to WiFi and synchronizing time for HTTPS. Type status to check.");
  } else {
    Serial.println("Cloud disabled or configuration incomplete. Check config.h and the selected WiFi credentials.");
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
  const auto& sample = phase == FEED ? portionController.measurement : idleMeasurement;
  const bool fresh = sample.fresh(now);
  char line[128];
  const int size = snprintf(line, sizeof(line),
    "W raw=%.2f filt=%.2f disp=%.2f stable=%d motor=%d target=%.1f final=%.2f g\n",
    fresh ? sample.raw : NAN, fresh ? sample.filtered : NAN, fresh ? sample.display : NAN,
    fresh && sample.stability.stable(now), motorWindowRunning(),
    diagnosticTarget,
    measuredValid ? delivered : NAN);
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
