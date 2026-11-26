// ESP32 load cell + HX711 + BTS7960 motor controller
// HX711: DOUT -> GPIO 34, SCK -> GPIO 32
// BTS7960: R_EN and L_EN together -> GPIO 25
//          RPWM -> GPIO 14, LPWM -> GPIO 27
// HX711 library: install "HX711" by Bogdan Necula / library manager.

#include <Arduino.h>
#include <atomic>
#include <Preferences.h>
#include <ArduinoJson.h>
#include <HTTPClient.h>
#include <WiFiClientSecure.h>
#include <freertos/queue.h>
#include <math.h>
#include <stdlib.h>
#include <time.h>
#include "HX711.h"
#include "tls_ca.h"
#include "wifi_fallback.h"

#if __has_include("secrets.h")
#include "secrets.h"
#else
#include "secrets.example.h"
#endif
#if __has_include("hotspot_secrets.h")
#include "hotspot_secrets.h"
#else
#include "hotspot_secrets.example.h"
#endif

constexpr char deviceId[] = "esp32_1";
char scaleBootId[17];
enum ScaleRequestState { scaleIdle, scaleQueued, scaleSucceeded, scaleFailed };
std::atomic<ScaleRequestState> scaleRequestState{scaleIdle};
int64_t scaleRequestId = 0;
int scaleRequestGrams = 0;

constexpr uint8_t HX711_DOUT_PIN = 34;
constexpr uint8_t HX711_SCK_PIN = 32;
constexpr uint8_t MOTOR_ENABLE_PIN = 25;
constexpr uint8_t MOTOR_RPWM_PIN = 14;
constexpr uint8_t MOTOR_LPWM_PIN = 27;

// Default from your test: about 58,360 raw counts for 300 g.
// The calibration factor and tare offset are saved in ESP32 NVS.
constexpr float DEFAULT_CALIBRATION_FACTOR = 194.5f;

constexpr uint32_t PWM_FREQUENCY = 20000;
constexpr uint8_t PWM_RESOLUTION_BITS = 8;
constexpr int MAX_PWM = (1 << PWM_RESOLUTION_BITS) - 1;
constexpr int DISPENSE_PWM = MAX_PWM;
constexpr int DISPENSE_SLOW_PWM = 200;

HX711 scale;
Preferences preferences;
bool scaleReady = false;
int motorPwm = 0;
unsigned long lastReading = 0;
float calibrationFactor = DEFAULT_CALIBRATION_FACTOR;
bool dispensing = false;
float dispenseStartWeight = 0;
float previousWeightG = 0, olderWeightG = 0;
float dispenseStopWeight = 0;
float slowdownWindowG = 0;
unsigned long dispenseStarted = 0;
unsigned long lastSample = 0;
constexpr unsigned long DISPENSE_TIMEOUT_MS = 120000;
constexpr unsigned long SENSOR_TIMEOUT_MS = 1500;

struct HopperSample {
  float grams;
  uint32_t sampledAt;
  bool calibrated;
};

QueueHandle_t hopperSamples = nullptr;
bool calibrated = false;
bool tared = false;
float idleWeightTotal = 0;
uint8_t idleWeightCount = 0;
uint32_t lastIdleSampleAt = 0;

void clearHopperSample() {
  idleWeightCount = 0;
  idleWeightTotal = 0;
  if (hopperSamples) {
    const HopperSample unavailable{NAN, 0, calibrated && tared};
    xQueueOverwrite(hopperSamples, &unavailable);
  }
}

String utcTimestamp(time_t instant) {
  struct tm utc;
  gmtime_r(&instant, &utc);
  char formatted[25];
  strftime(formatted, sizeof(formatted), "%Y-%m-%dT%H:%M:%SZ", &utc);
  return String(formatted);
}

#include "network_guard.h"
constexpr int COOLING_PUMP_PIN = 13;
#include "cooling_controller.h"

int postCloud(const char* path, const JsonDocument& body, const char* prefer, String* response) {
  CloudRequestGuard guard;
  if (!guard) return -1;
  WiFiClientSecure client;
  client.setCACert(SUPABASE_ROOT_CA);
  client.setHandshakeTimeout(5);
  HTTPClient http;
  http.setConnectTimeout(5000);
  http.setTimeout(5000);
  if (!http.begin(client, String(SUPABASE_URL) + "/rest/v1/" + path)) {
    Serial.printf("Cloud request could not initialize: %s\n", path);
    return -1;
  }
  http.addHeader("apikey", SUPABASE_ANON_KEY);
  http.addHeader("Authorization", String("Bearer ") + SUPABASE_ANON_KEY);
  http.addHeader("Content-Type", "application/json");
  if (prefer) http.addHeader("Prefer", prefer);
  String payload;
  serializeJson(body, payload);
  const int code = http.POST(payload);
  if (code < 0) {
    Serial.printf("Cloud request %s: %s (%d)\n", path,
                  HTTPClient::errorToString(code).c_str(), code);
  }
  if (response && code >= 200 && code < 300) *response = http.getString();
  http.end();
  return code;
}

enum PortionState { portionIdle, portionQueued, portionRunning, portionFinished };
std::atomic<PortionState> portionState{portionIdle};
std::atomic<bool> feedingEnabled{false};
int64_t appPortionId = 0;
int appGrams = 0;
uint32_t appQueuedAt = 0;
float appDelivered = NAN;
bool appSuccess = false;
const char* appReason = nullptr;

enum ControlState { controlIdle, controlQueued, controlFinished };
std::atomic<ControlState> controlState{controlIdle};
int64_t controlId = 0, controlExpires = 0;
bool requestedEnable = false, controlSuccess = false;

void pollDispense(bool publishedControlState) {
  JsonDocument body;
  body["p_device_id"] = deviceId;
  body["p_boot_id"] = scaleBootId;
  String response;
  if (controlState.load() == controlFinished) {
    if (!publishedControlState) return;
    body["p_id"] = controlId;
    body["p_success"] = controlSuccess;
    int code = postCloud("rpc/finish_feeder_control", body, nullptr, &response);
    if (code >= 200 && code < 300) controlState.store(controlIdle);
    return;
  }
  if (controlState.load() != controlIdle) return;
  const auto state = portionState.load();
  if (state == portionFinished) {
    body["p_id"] = appPortionId;
    body["p_success"] = appSuccess;
    body["p_reason"] = appReason;
    if (isfinite(appDelivered)) body["p_grams"] = appDelivered;
    else body["p_grams"] = nullptr;
    int code = postCloud("rpc/finish_managed_dispense", body, nullptr, nullptr);
    if (code >= 200 && code < 300) portionState.store(portionIdle);
    return;
  }
  body["p_idle"] = state == portionIdle;
  const uint32_t sentAt = millis();
  int code = postCloud("rpc/managed_dispense_work", body, nullptr, &response);
  JsonDocument job;
  if (code != 200 || deserializeJson(job, response)) return;
  if (job["control"].is<int64_t>()) {
    controlId = job["control"];
    requestedEnable = job["enabled"];
    controlExpires = job["expires"];
    controlState.store(controlQueued);
  } else if (state == portionIdle && job["feed"].is<int64_t>()) {
    appPortionId = job["feed"];
    appGrams = job["grams"] | 0;
    appQueuedAt = sentAt;
    portionState.store(portionQueued);
  }
}

int sendHeartbeat(time_t now) {
  JsonDocument body;
  const double water = coolingLatestWaterLevel();
  if (isfinite(water)) body["water_level"] = water;
  else body["water_level"] = nullptr;
  body["device_id"] = deviceId;
  body["name"] = "FeedSmart ESP32 #1";
  body["last_seen_at"] = utcTimestamp(now);
  body["online"] = true;
  body["wifi_rssi"] = WiFi.RSSI();
  body["firmware_version"] = "managed-grams-1.0";
  body["armed"] = feedingEnabled.load();
  body["control_boot_id"] = scaleBootId;
  body["scale_boot_id"] = scaleBootId;
  body["scale_mode"] = "hopper";
  HopperSample sample{NAN, 0, false};
  xQueuePeek(hopperSamples, &sample, 0);
  body["calibrated"] = sample.calibrated;
  if (isfinite(sample.grams) && millis() - sample.sampledAt <= 5000UL) {
    const uint32_t ageMs = millis() - sample.sampledAt;
    body["feed_weight_kg"] = fmaxf(0.0f, sample.grams) / 1000.0f;
    body["feed_weight_updated_at"] = utcTimestamp(now - (ageMs + 999) / 1000);
  } else {
    body["feed_weight_kg"] = nullptr;
    body["feed_weight_updated_at"] = nullptr;
  }

  const int code = postCloud("devices?on_conflict=device_id", body,
                            "resolution=merge-duplicates,return=minimal", nullptr);
  Serial.printf("Cloud heartbeat HTTP %d\n", code);
  return code;
}

void pollScaleRequests() {
  const auto state = scaleRequestState.load();
  if (state == scaleQueued) return;

  JsonDocument body;
  body["p_device_id"] = deviceId;
  body["p_boot_id"] = scaleBootId;
  if (state != scaleIdle) {
    body["p_id"] = scaleRequestId;
    body["p_success"] = state == scaleSucceeded;
    const int code = postCloud("rpc/finish_feeder_scale", body, nullptr, nullptr);
    if (code >= 200 && code < 300) scaleRequestState.store(scaleIdle);
    return;
  }

  String response;
  const int code = postCloud("rpc/claim_feeder_scale", body, nullptr, &response);
  if (code < 200 || code >= 300) return;
  JsonDocument request;
  if (deserializeJson(request, response) || !request["id"].is<int64_t>()) return;
  scaleRequestId = request["id"].as<int64_t>();
  scaleRequestGrams = request["grams"] | 0;
  scaleRequestState.store(scaleQueued);
}

enum CloudStage : uint32_t { cloudStartup, wifiConnecting, waitingForTime, heartbeatUpload, pollingCommands, cloudIdle };
RTC_DATA_ATTR uint32_t lastCloudStage = cloudStartup;

const char* resetCause(esp_reset_reason_t reason) {
  switch (reason) {
    case ESP_RST_POWERON: return "power on";
    case ESP_RST_BROWNOUT: return "brownout";
    case ESP_RST_PANIC: return "panic";
    case ESP_RST_INT_WDT: case ESP_RST_TASK_WDT: case ESP_RST_WDT: return "watchdog";
    case ESP_RST_SW: return "software restart";
    default: return "other";
  }
}

#include "empty_feeder.h"

void cloudTask(void*) {
  WifiFallback wifi;
  lastCloudStage = wifiConnecting;
  wifi.begin(WIFI_SSID, WIFI_PASSWORD, HOTSPOT_SSID, HOTSPOT_PASSWORD);
  configTime(0, 0, "pool.ntp.org", "time.google.com");
  uint32_t lastAttempt = millis() - 10000UL;
  unsigned int transportFailures = 0;
  bool publishedControlState = false;
  for (;;) {
    wifi.tick();
    pollEmptyFeeder();
    // Publish a completed control change before acknowledging it in Supabase.
    const bool controlFinishedNow = controlState.load() == controlFinished;
    const uint32_t interval = controlFinishedNow && !publishedControlState ? 500UL : 10000UL;
    if (!emptyExpires.load() && WiFi.status() == WL_CONNECTED && millis() - lastAttempt >= interval) {
      lastAttempt = millis();
      const time_t now = time(nullptr);
      if (now >= 1700000000) {
        lastCloudStage = heartbeatUpload;
        const int code = sendHeartbeat(now);
        lastCloudStage = cloudIdle;
        if (controlFinishedNow) publishedControlState = code >= 200 && code < 300;
        if (code > 0 && (!controlFinishedNow || publishedControlState)) {
          transportFailures = 0;
          lastCloudStage = pollingCommands;
          pollDispense(controlFinishedNow && publishedControlState);
          if (controlState.load() != controlFinished) publishedControlState = false;
          if (!feedingEnabled.load()) pollScaleRequests();
          lastCloudStage = cloudIdle;
        } else if (++transportFailures >= 2) {
          transportFailures = 0;
          if (wifi.tryAlternate()) {
            Serial.println("Cloud heartbeat failed twice; trying the other WiFi profile");
          }
        }
      } else {
        lastCloudStage = waitingForTime;
        Serial.println("Cloud heartbeat: waiting for clock sync");
        if (wifi.clockSyncTimedOut() && wifi.tryAlternate()) {
          Serial.println("Clock sync timed out; trying the other WiFi profile");
        }
      }
    }
    vTaskDelay(pdMS_TO_TICKS(100));
  }
}

void startCloud() {
  if (!WifiFallback().available(WIFI_SSID, HOTSPOT_SSID) ||
      !SUPABASE_ANON_KEY[0] || !strcmp(SUPABASE_ANON_KEY, "YOUR_ANON_KEY") ||
      !String(SUPABASE_URL).startsWith("https://") ||
      String(SUPABASE_URL).startsWith("https://YOUR_")) {
    Serial.println("Cloud disabled: configure Wi-Fi and Supabase in secrets.h");
    return;
  }
  hopperSamples = xQueueCreate(1, sizeof(HopperSample));
  if (!hopperSamples) {
    Serial.println("Cloud disabled: could not allocate sample queue");
    return;
  }
  clearHopperSample();
  if (xTaskCreatePinnedToCore(cloudTask, "feeder1-cloud", 12288, nullptr, 1, nullptr, 0) != pdPASS) {
    vQueueDelete(hopperSamples);
    hopperSamples = nullptr;
    Serial.println("Cloud disabled: could not start network task");
  }
}

void motorStop() {
  if (motorPwm) clearHopperSample();
  dispensing = false;
  motorPwm = 0;
  ledcWrite(MOTOR_RPWM_PIN, 0);
  ledcWrite(MOTOR_LPWM_PIN, 0);
  digitalWrite(MOTOR_ENABLE_PIN, LOW);
}

bool tareScale() {
  int64_t total = 0;
  for (int i = 0; i < 20; ++i) {
    if (!scale.wait_ready_timeout(SENSOR_TIMEOUT_MS)) return false;
    const long raw = scale.read();
    if (raw <= -8388600L || raw >= 8388600L) return false;
    total += raw;
  }
  const long offset = total / 20;
  if (preferences.putLong64("zero", offset) != sizeof(int64_t) ||
      !preferences.putBool("hasZero", true)) return false;
  scale.set_offset(offset);
  tared = true;
  clearHopperSample();
  return true;
}

void motorRun(int pwm) {
  pwm = constrain(pwm, -MAX_PWM, MAX_PWM);
  motorStop(); // ensure both bridge inputs are off before direction changes
  if (pwm == 0) return;

  clearHopperSample();
  digitalWrite(MOTOR_ENABLE_PIN, HIGH);
  motorPwm = pwm;
  if (pwm > 0) ledcWrite(MOTOR_RPWM_PIN, pwm);
  else ledcWrite(MOTOR_LPWM_PIN, -pwm);
}

void help() {
  Serial.println("Serial Monitor: 115200 baud, newline");
  Serial.println("t = tare and save zero; f 60 = forward PWM 60");
  Serial.println("k = try the other feeders' default scale factor until restart");
  Serial.println("c 300 = calibrate and save factor with a 300 g reference weight");
  Serial.println("To calibrate: tare with an empty platform, then place the reference weight and send c <grams>.");
  Serial.println("r 60 = reverse PWM 60; s = stop motor; ? = help");
  Serial.printf("f %d and r %d use full motor power; send s to stop.\n", MAX_PWM, MAX_PWM);
  Serial.println("d 100 = dispense 100 grams from the feeder on the scale");
  Serial.println("For a net weight display, tare with the feeder empty, then add material.");
  Serial.println("Calibration and tare are saved across ESP32 restarts.");
  Serial.println("Weight is printed in grams. Test with motor disconnected first.");
}

bool calibrateScale(float grams) {
  if (!scaleReady) {
    Serial.println("Calibration failed: HX711 not ready");
    return false;
  }

  constexpr int sampleCount = 20;
  int64_t total = 0;
  int samplesRead = 0;
  Serial.println("Calibrating: keep the reference weight still...");
  for (; samplesRead < sampleCount; ++samplesRead) {
    if (!scale.wait_ready_timeout(SENSOR_TIMEOUT_MS)) break;
    const long raw = scale.read();
    if (raw <= -8388600L || raw >= 8388600L) return false;
    total += raw;
  }
  if (samplesRead != sampleCount) {
    Serial.println("Calibration failed: HX711 sample timeout");
    return false;
  }

  float netCounts = static_cast<float>(total - static_cast<int64_t>(scale.get_offset()) * sampleCount) / sampleCount;
  Serial.printf("Calibration raw mean=%.1f, tare=%ld, change=%.1f counts\n",
                double(total) / sampleCount, scale.get_offset(), netCounts);
  float newFactor = netCounts / grams;
  if (!isfinite(newFactor) || fabsf(netCounts) < 10.0f || newFactor == 0.0f) {
    Serial.println("Calibration failed: re-tare and use a reference weight the scale can reliably detect");
    return false;
  }
  if (preferences.putFloat("factor", newFactor) != sizeof(newFactor)) {
    Serial.println("Calibration failed: could not save factor");
    return false;
  }
  calibrationFactor = newFactor;
  scale.set_scale(calibrationFactor);
  calibrated = true;
  preferences.putBool("calibrated", true);
  clearHopperSample();
  Serial.printf("Calibration saved: %.3f counts/g\n", calibrationFactor);
  return true;
}

void applyAppScaleRequest() {
  if (scaleRequestState.load() != scaleQueued) return;
  bool success = false;
  if (!feedingEnabled.load() && !motorPwm && !dispensing && scaleReady) {
    clearHopperSample();
    if (scaleRequestGrams == 0) {
      success = tareScale();
    } else if (tared && scaleRequestGrams >= 100 && scaleRequestGrams <= 9000) {
      success = calibrateScale(scaleRequestGrams);
    }
  }
  scaleRequestState.store(success ? scaleSucceeded : scaleFailed);
}

const char* startGramDispense(float grams) {
  if (dispensing || motorPwm) return "Motor busy";
  if (!scaleReady || !scale.wait_ready_timeout(SENSOR_TIMEOUT_MS)) return "Scale unavailable";
  const long raw = scale.read();
  if (raw <= -8388600L || raw >= 8388600L) return "Scale saturated";
  dispenseStartWeight = (float(raw) - scale.get_offset()) / calibrationFactor;
  dispenseStopWeight = dispenseStartWeight - grams;
  if (!isfinite(dispenseStopWeight) || dispenseStopWeight >= dispenseStartWeight) return "Invalid scale reading";
  if (dispenseStartWeight < grams) return "Insufficient feed";
  slowdownWindowG = grams * 0.20f;
  motorRun(DISPENSE_PWM);
  previousWeightG = olderWeightG = dispenseStartWeight;
  dispensing = true;
  dispenseStarted = lastSample = millis();
  return nullptr;
}

void applyAppFeeding() {
  if (controlState.load() == controlQueued) {
    controlSuccess = time(nullptr) < controlExpires && (!requestedEnable || (!dispensing && !motorPwm));
    if (controlSuccess) {
      feedingEnabled.store(requestedEnable);
      if (!requestedEnable) motorStop();
    }
    controlState.store(controlFinished);
  }
  if (portionState.load() == portionRunning && !dispensing) {
    appReason = "Dispensing stopped";
    portionState.store(portionFinished);
  }
  if (portionState.load() != portionQueued) return;
  appDelivered = NAN;
  appSuccess = false;
  if (!feedingEnabled.load()) appReason = "Feeding disabled";
  else if (!calibrated || !tared) appReason = "Calibrate and tare the hopper first";
  else if (appGrams < 20 || millis() - appQueuedAt > 15000) appReason = "Invalid or expired portion";
  else appReason = startGramDispense(appGrams);
  portionState.store(appReason ? portionFinished : portionRunning);
}

extern std::atomic<int> coolingRequest;

void handleSerial() {
  if (!Serial.available()) return;
  String line = Serial.readStringUntil('\n');
  line.trim();
  if (!line.length()) return;

  char command = tolower(line.charAt(0));
  int value = line.substring(1).toInt();
  if (portionState.load() != portionIdle && command != 's' && command != '?') {
    Serial.println("App portion in progress; send s to stop");
    return;
  }
  switch (command) {
    case 'p': coolingRequest.store(1); break;
    case 'x': coolingRequest.store(-1); break;
    case 'k':
      motorStop();
      calibrationFactor = DEFAULT_CALIBRATION_FACTOR;
      scale.set_scale(calibrationFactor);
      calibrated = false;
      clearHopperSample();
      Serial.printf("Using %.3f counts/g for this session; verify with a known weight.\n", calibrationFactor);
      break;
    case 't':
      motorStop();
      clearHopperSample();
      if (!scaleReady || !scale.wait_ready_timeout(3000)) {
        Serial.println("Tare failed: HX711 not ready");
      } else {
        Serial.println("Taring: leave platform empty and still...");
        Serial.println(tareScale() ? "Tare complete and saved" :
                                    "Tare failed: check samples and stored settings");
      }
      break;
    case 'c': {
      motorStop();
      clearHopperSample();
      String argument = line.substring(1);
      argument.trim();
      const char *start = argument.c_str();
      char *end = nullptr;
      float grams = strtof(start, &end);
      if (end == start || *end != '\0' || !isfinite(grams) || grams <= 0) {
        Serial.println("Enter a positive reference weight, for example: c 300");
        break;
      }
      calibrateScale(grams);
      break;
    }
    case 'f': motorRun(abs(value)); Serial.println("Forward command sent"); break;
    case 'r': motorRun(-abs(value)); Serial.println("Reverse command sent"); break;
    case 'd': {
      motorStop();
      String argument = line.substring(1);
      argument.trim();
      char *end = nullptr;
      float grams = strtof(argument.c_str(), &end);
      if (end == argument.c_str() || *end != '\0' || !isfinite(grams) || grams <= 0) {
        Serial.println("Enter a positive weight, for example: d 100");
        break;
      }
      const char* error = startGramDispense(grams);
      if (error) Serial.println(error);
      break;
    }
    case 's': motorStop(); Serial.println("Motor stopped and driver disabled"); break;
    case '?': help(); break;
    default: Serial.println("Unknown command; enter ? for help"); break;
  }
}

// AJ-SR04M in pulse/echo mode. Echo must be limited to 3.3 V.
constexpr uint8_t WATER_TRIGGER_PIN = 26;
constexpr uint8_t WATER_ECHO_PIN = 35;
constexpr uint8_t COOLING_MOSFET_PIN = 13; // Active HIGH trigger.
constexpr float WATER_MIN_CM = 20.0f;
constexpr float WATER_FULL_CM = 21.0f;
constexpr float WATER_EMPTY_CM = 57.0f;
std::atomic<int> coolingRequest{0};

void waterCoolingTask(void*) {
  uint32_t lastWaterLog = millis() - 1000;
  bool running = false;
  uint32_t started = 0;
  for (;;) {
    digitalWrite(WATER_TRIGGER_PIN, LOW);
    delayMicroseconds(3);
    digitalWrite(WATER_TRIGGER_PIN, HIGH);
    delayMicroseconds(20);
    digitalWrite(WATER_TRIGGER_PIN, LOW);
    const unsigned long echo = pulseIn(WATER_ECHO_PIN, HIGH, 30000);
    const float cm = echo / 58.0f;
    const bool valid = echo && cm >= WATER_MIN_CM && cm <= WATER_EMPTY_CM + 5;
    const float percent = valid ? constrain(100.0f * (WATER_EMPTY_CM - cm) /
                          (WATER_EMPTY_CM - WATER_FULL_CM), 0.0f, 100.0f) : NAN;
    coolingObserveWater(percent);
    if (strlen(COOLING_DEVICE_TOKEN) >= 64) {
      vTaskDelay(pdMS_TO_TICKS(100));
      continue;
    }
    const int request = coolingRequest.exchange(0);
    if (request == -1 || !valid || percent <= 10 ||
        (running && millis() - started >= 5000)) running = false;
    else if (request == 1 && !running) {
      running = true;
      started = millis();
    }
    digitalWrite(COOLING_MOSFET_PIN, running ? HIGH : LOW);
    if (millis() - lastWaterLog >= 1000) {
      lastWaterLog = millis();
      if (!echo) {
        Serial.println("Water: no echo on GPIO35 within 30 ms; cooling OFF");
      } else if (!valid) {
        Serial.printf("Water: %.1f cm (%lu us), outside %.1f-%.1f cm; cooling OFF\n",
                      cm, echo, WATER_MIN_CM, WATER_EMPTY_CM + 5.0f);
      } else {
        Serial.printf("Water: %.1f cm, %.1f%%; cooling %s\n",
                      cm, percent, running ? "ON" : "OFF");
      }
    }
    vTaskDelay(pdMS_TO_TICKS(100));
  }
}

void setup() {
  digitalWrite(COOLING_MOSFET_PIN, LOW);
  pinMode(COOLING_MOSFET_PIN, OUTPUT);
  pinMode(WATER_TRIGGER_PIN, OUTPUT);
  pinMode(WATER_ECHO_PIN, INPUT);
  snprintf(scaleBootId, sizeof(scaleBootId), "%08lx%08lx",
           static_cast<unsigned long>(esp_random()), static_cast<unsigned long>(esp_random()));
  Serial.begin(115200);
  Serial.setTimeout(50);
  const esp_reset_reason_t cause = esp_reset_reason();
  const char* stages[] = {"startup", "Wi-Fi connection", "clock sync", "heartbeat HTTPS", "command polling", "idle"};
  Serial.printf("Feeder 1 boot: %s (%d), previous cloud stage: %s\n",
                resetCause(cause), int(cause), lastCloudStage <= cloudIdle ? stages[lastCloudStage] : "unknown");
  lastCloudStage = cloudStartup;

  preferences.begin("loadcell", false);
  if (preferences.isKey("factor")) {
    calibrationFactor = preferences.getFloat("factor", DEFAULT_CALIBRATION_FACTOR);
  } else {
    calibrationFactor = DEFAULT_CALIBRATION_FACTOR;
    preferences.putFloat("factor", calibrationFactor);
  }
  calibrated = isfinite(calibrationFactor) && fabsf(calibrationFactor) > 0.001f &&
               preferences.getBool("calibrated", calibrationFactor != DEFAULT_CALIBRATION_FACTOR);
  if (!isfinite(calibrationFactor) || fabsf(calibrationFactor) <= 0.001f) {
    calibrationFactor = DEFAULT_CALIBRATION_FACTOR;
  }

  pinMode(MOTOR_ENABLE_PIN, OUTPUT);
  digitalWrite(MOTOR_ENABLE_PIN, LOW);
  if (!ledcAttach(MOTOR_RPWM_PIN, PWM_FREQUENCY, PWM_RESOLUTION_BITS) ||
      !ledcAttach(MOTOR_LPWM_PIN, PWM_FREQUENCY, PWM_RESOLUTION_BITS)) {
    Serial.println("PWM setup failed: this sketch requires Arduino-ESP32 core 3.x");
    while (true) delay(1000);
  }
  motorStop();

  scale.begin(HX711_DOUT_PIN, HX711_SCK_PIN);
  scale.set_scale(calibrationFactor);
  Serial.println("Starting HX711...");
  if (scale.wait_ready_timeout(3000)) {
    if (preferences.getBool("hasZero", false)) {
      scale.set_offset(preferences.getLong64("zero", 0));
      tared = true;
      Serial.println("Restored saved tare offset.");
    } else if (tareScale()) {
      Serial.println("No saved tare; startup zero captured and saved.");
    } else {
      Serial.println("Startup tare failed; send t with the hopper empty.");
    }
    scaleReady = true;
    Serial.printf("HX711 ready. Calibration factor: %.3f counts/g\n", calibrationFactor);
  } else {
    Serial.println("HX711 not ready; check wiring. Motor remains disabled.");
  }
  help();
  cloudRequestMutex = xSemaphoreCreateMutex();
  if (strlen(COOLING_DEVICE_TOKEN) >= 64) {
    beginCooling();
  } else {
    Serial.println("Remote cooling unavailable: configure cooling_config.h with the registered device token and trusted CA.");
  }
  startCloud();
  if (xTaskCreatePinnedToCore(waterCoolingTask, "water-cooling", 3072, nullptr, 2, nullptr, 1) != pdPASS)
    Serial.println("Water/cooling task failed; pump remains OFF");
  Serial.println("p = cooling pulse (maximum 5 seconds); x = cooling stop");
}

void loop() {
  if (applyEmptyFeeder()) return;
  applyAppFeeding();
  applyAppScaleRequest();
  handleSerial();

  if (dispensing) {
    if (millis() - dispenseStarted >= DISPENSE_TIMEOUT_MS ||
        millis() - lastSample >= SENSOR_TIMEOUT_MS) {
      motorStop();
      Serial.println("Dispensing stopped: time limit or missing scale readings");
    } else if (scale.is_ready()) {
      const long raw = scale.read();
      if (raw <= -8388600L || raw >= 8388600L) {
        motorStop();
        return;
      }
      const float sampleG = (float(raw) - scale.get_offset()) / calibrationFactor;
      // Ignore impossible hopper weights. Only valid samples renew the scale timeout.
      if (!isfinite(sampleG) || sampleG < -1.5f) return;
      // A median of three prevents one noisy conversion from ending the portion.
      const float remaining = fmaxf(fminf(olderWeightG, previousWeightG),
                                    fminf(sampleG, fmaxf(olderWeightG, previousWeightG)));
      olderWeightG = previousWeightG;
      previousWeightG = sampleG;
      if (portionState.load() == portionRunning) appDelivered = fmaxf(0, dispenseStartWeight - remaining);
      lastSample = millis();
      if (remaining <= dispenseStopWeight) {
        motorStop();
        if (portionState.load() == portionRunning) {
          appSuccess = true;
          appReason = "Target reached";
          portionState.store(portionFinished);
        }
        Serial.printf("Dispensing complete: %.1f g dispensed, %.1f g remaining\n",
                      dispenseStartWeight - remaining, remaining);
      } else {
        // Reduce flow near the target to limit overshoot.
        if (remaining - dispenseStopWeight <= slowdownWindowG) motorPwm = DISPENSE_SLOW_PWM;
        ledcWrite(MOTOR_RPWM_PIN, motorPwm);
      }
      if (millis() - lastReading >= 500) {
        lastReading = millis();
        Serial.printf("Remaining: %.1f g (stop at %.1f g)\n", remaining, dispenseStopWeight);
      }
    }
    return;
  }

  if (scaleReady && scale.is_ready()) {
    const long raw = scale.read();
    const uint32_t now = millis();
    if (now - lastIdleSampleAt >= SENSOR_TIMEOUT_MS) clearHopperSample();
    lastIdleSampleAt = now;
    if (raw <= -8388600L || raw >= 8388600L) {
      clearHopperSample();
      return;
    }
    idleWeightTotal += (static_cast<float>(raw) - scale.get_offset()) / calibrationFactor;
    if (++idleWeightCount == 10) {
      const float weight = idleWeightTotal / idleWeightCount;
      idleWeightTotal = 0;
      idleWeightCount = 0;
      if (now - lastReading >= 1000) {
        lastReading = now;
        Serial.printf("Weight: %.3f g; raw=%ld; tare=%ld; factor=%.3f\n",
                      weight, raw, scale.get_offset(), calibrationFactor);
      }
      if (hopperSamples && !motorPwm && calibrated && tared && isfinite(weight)) {
        const HopperSample sample{weight, now, true};
        xQueueOverwrite(hopperSamples, &sample);
      }
    }
  } else if (scaleReady && millis() - lastIdleSampleAt >= SENSOR_TIMEOUT_MS &&
             millis() - lastReading >= SENSOR_TIMEOUT_MS) {
    lastReading = millis();
    clearHopperSample();
    Serial.println("HX711 timeout: no sample for 1.5 seconds; check wiring/power");
  }
}
