#include "secrets.h"
#if __has_include("hotspot_secrets.h")
#include "hotspot_secrets.h"
#else
constexpr char HOTSPOT_SSID[] = "";
constexpr char HOTSPOT_PASSWORD[] = "";
#endif

#include <WiFi.h>
#include <WiFiClientSecure.h>
#include "wifi_fallback.h"
#include "wifi_provisioning.h"
#if __has_include("wifi_setup_secrets.h")
#include "wifi_setup_secrets.h"
#else
constexpr char WIFI_SETUP_PASSWORD[] = "";
#endif
WifiProvisioning wifiProvisioning;
WifiFallback wifiFallback;
#include <freertos/FreeRTOS.h>
#include <freertos/task.h>
#include <HTTPClient.h>
#include <ArduinoJson.h>
#include <HX711.h>
#include <math.h>
#include "portion_control.h"
#include "motor_cutoff.h"
#include "scale_settings.h"
#include "scale_setup.h"
#include "weight_measurement.h"
#include <atomic>
#include <time.h>
#include <WebServer.h>

// ===== FeedSmart WiFi Provisioning =====
#include <Preferences.h>

Preferences prefs;
WebServer server(80);

String wifiSSID = "";
String wifiPassword = "";

bool loadWiFiCredentials() {
  prefs.begin("wifi", true);
  wifiSSID = prefs.getString("ssid", "");
  wifiPassword = prefs.getString("password", "");
  prefs.end();
  return wifiSSID.length() > 0;
}

void saveWiFiCredentials(String ssid, String password) {
  prefs.begin("wifi", false);
  prefs.putString("ssid", ssid);
  prefs.putString("password", password);
  prefs.end();
}
// ===== End WiFi Provisioning =====




// Filled from saved credentials in setup()
String ssid = "";
String password = "";

const char* supabaseUrl = SUPABASE_URL; // no trailing slash
const char* supabaseAnonKey = SUPABASE_ANON_KEY;
const char* deviceId = "esp32_1";
const char* deviceName = "FeedSmart Feeder 1";
const char* firmwareVersion = "feedsmart-time-1.0";

// Independent cooling task; commissioning defaults to disabled.
const int COOLING_PUMP_PIN = 13;
#include "network_guard.h"
#include "cooling_controller.h"

// ===== DC Motor Driver =====
const int MOTOR_RPWM = 27;
const int MOTOR_LPWM = 14;
const int MOTOR_ENABLE_PIN = 25;

// PWM speed: 0 = stopped, 255 = full speed
const int MOTOR_SPEED = 200;
constexpr uint32_t weightDispenseTimeoutMs = 120000;

// Maximum permitted run time (seconds)
const float MAX_FEED_SECONDS = 30.0;


// One-way UART from ESP32 #3.
constexpr int TEMPERATURE_RX_PIN = 26;
constexpr unsigned long TEMPERATURE_BAUD = 9600;

// JSN-SR04T: measure from the probe to the water surface in cm.
// Set both values for the installed 60 L container before using water readings.
const int WATER_TRIG = 32;
const int WATER_ECHO = 34;
const float WATER_EMPTY_CM = 57.0; // 57 cm and farther are treated as empty.
const float WATER_FULL_CM = 21.0;  // Measured full distance.

// HX711
const int HX711_DOUT = 4;
const int HX711_SCK  = 15;
// Previous factor * displayed kg / reference kg (empty platform tared).
const float loadCellCalFactor = 431.0f * 1.32f / 2.70f;
const float feedCapacityKg = 9.0; // Feeder 1 full food level in the app.

HX711 scale;

portMUX_TYPE sensorSnapshotMux = portMUX_INITIALIZER_UNLOCKED;
double latestAmbientC = NAN;
double latestObjectC = NAN;
uint32_t latestTemperatureAt = 0;
// Raw scale weight is used for the dispensing cutoff.
double latestFeedKg = NAN;
double latestDisplayKg = NAN;
uint32_t latestWeightAt = 0;
std::atomic<uint32_t> weightResetGeneration{0};
double diagnosticTargetG = NAN, diagnosticFinalG = NAN;
unsigned long latestSensorAt = 0;
bool sensorSnapshotReady = false;
std::atomic<bool> scaleTared{false};
std::atomic<bool> motorStopRequested{false};
std::atomic<bool> feedingEnabled{false};
String controlBootId;
Preferences scalePrefs;
bool scaleStorageReady = false;
SemaphoreHandle_t scaleOperationMutex = nullptr;
Preferences portionPrefs;
String pendingPortionId;
String pendingPortionResult;
std::atomic<bool> portionPending{false}, portionStorageReady{false}, localJogScheduled{false};

unsigned long lastPoll = 0;
const unsigned long pollInterval = 1000; // Pause after each completed command lookup.
std::atomic<uint32_t> lastHeartbeatSentAt{0};

// MLX history rules
double lastAmbient = NAN;
double lastObject = NAN;
unsigned long lastTempHistoryAt = 0;
const double minTempDelta = 1.0;
const unsigned long historyInterval = 10UL * 60UL * 1000UL;

// Feed history rules
double lastFeedKg = NAN;
const double minFeedDeltaKg = 1.0;

// Live updates
const unsigned long currentInterval = 5UL * 1000UL;
unsigned long lastCurrentAt = 0;
const unsigned long heartbeatInterval = 10UL * 1000UL;



void connectWiFi() {
  wifiFallback.begin(ssid.c_str(), password.c_str(), HOTSPOT_SSID, HOTSPOT_PASSWORD);
}

// ===== DC Motor Control =====

// The cutoff task never calls Serial, HTTP, HX711 or analogWrite. Only the
// feeding owner configures PWM, with the driver disabled. This spinlock covers
// short GPIO/state updates only; no blocking API is permitted inside it.
portMUX_TYPE motorMux = portMUX_INITIALIZER_UNLOCKED;
bool motorActive = false;
bool motorJog = false;
uint32_t motorStartedAt = 0, motorStoppedAt = 0, motorPlannedMs = 0;
std::atomic<int> motorCutoffFault{0};
std::atomic<uint32_t> maxHxReadMs{0};
std::atomic<uint32_t> maxSnapshotUs{0}, maxOwnerGapMs{0};
TaskHandle_t motorDeadlineHandle = nullptr;

void stopMotor() {
  portENTER_CRITICAL(&motorMux);
  digitalWrite(MOTOR_ENABLE_PIN, LOW);
  if (motorActive) motorStoppedAt = millis();
  motorActive = false;
  portEXIT_CRITICAL(&motorMux);
}

bool motorIsActive() {
  portENTER_CRITICAL(&motorMux);
  const bool active = motorActive;
  portEXIT_CRITICAL(&motorMux);
  return active;
}

uint32_t motorStoppedTime() {
  portENTER_CRITICAL(&motorMux);
  const uint32_t stoppedAt = motorStoppedAt;
  portEXIT_CRITICAL(&motorMux);
  return stoppedAt;
}

const char* motorFaultReason() {
  switch (motorCutoffFault.load()) {
    case 1: return "motor timing fault";
    case 3: return "emergency stop";
    default: return nullptr;
  }
}

void motorDeadlineTask(void*) {
  for (;;) {
    // Only time and emergency stop control the motor; no sensor lock or sample.
    portENTER_CRITICAL(&motorMux);
    const uint32_t now = millis();
    if (motorActive) {
      const auto decision = portion::localJogCutoff(
        now, motorStartedAt, motorPlannedMs, motorStopRequested.load());
      int fault = decision.fault;
      if (decision.stop) {
        digitalWrite(MOTOR_ENABLE_PIN, LOW);
        motorStoppedAt = millis();
        motorActive = false;
        if (portion::motorTimingFault(motorPlannedMs,
              uint32_t(now - motorStartedAt), uint32_t(motorStoppedAt - now))) fault = 1;
        if (fault) motorCutoffFault.store(fault);
      }
    }
    portEXIT_CRITICAL(&motorMux);
    vTaskDelay(1);
  }
}

bool startMotorWindow(uint8_t pwm, uint32_t duration, bool jog, bool reverse = false) {
  stopMotor();
  const uint32_t configAt = millis();
  analogWrite(reverse ? MOTOR_LPWM : MOTOR_RPWM, 0);
  analogWrite(reverse ? MOTOR_RPWM : MOTOR_LPWM, pwm);
  const uint32_t configMs = millis() - configAt;
  if (configMs > 20) Serial.printf("Timing: PWM setup (driver OFF) %lu ms\n", (unsigned long)configMs);
  portENTER_CRITICAL(&motorMux);
  const uint32_t now = millis();
  const bool allowed = motorDeadlineHandle && duration &&
    duration <= (jog ? portion::maxLocalJogMs : weightDispenseTimeoutMs) &&
    !motorStopRequested.load() &&
    (jog ? portion::localJogAllowed(motorStopRequested.load(), portionPending.load(), portionStorageReady.load(), motorDeadlineHandle != nullptr)
         : feedingEnabled.load()) &&
    !motorCutoffFault.load();
  if (allowed) {
    motorStartedAt = now;
    motorStoppedAt = now;
    motorPlannedMs = duration;
    motorJog = jog;
    motorActive = true;
    digitalWrite(MOTOR_ENABLE_PIN, HIGH);
  }
  portEXIT_CRITICAL(&motorMux);
  return allowed;
}

// Report the physical enable-pin window, separately from owner-loop latency.
bool motorWindowFault(uint32_t planned, uint32_t ownerAt, uint32_t ownerStopAt,
                       uint32_t stopCallMs) {
  portENTER_CRITICAL(&motorMux);
  const uint32_t actual = motorStoppedAt - motorStartedAt;
  portEXIT_CRITICAL(&motorMux);
  Serial.printf("Motor timing: planned=%lu ms, enable ON=%lu ms, owner elapsed=%lu ms, stop call=%lu ms\n",
    (unsigned long)planned, (unsigned long)actual,
    (unsigned long)(ownerStopAt - ownerAt), (unsigned long)stopCallMs);
  return portion::motorTimingFault(planned, actual, stopCallMs) || motorCutoffFault.load() == 1;
}

// Owns the existing scale/motor mutex without blocking the Serial/HX711 task.
struct LocalJogSettings {
  uint32_t durationMs;
  uint8_t pwm;
  bool reverse;
};

LocalJogSettings localJogSettings;

void localJogTask(void*) {
  const LocalJogSettings settings = localJogSettings;
  const uint32_t jogMs = settings.durationMs;
  if (xSemaphoreTake(scaleOperationMutex, 0) != pdTRUE) {
    Serial.println("Jog rejected: another scale or feeder operation is active.");
  } else {
    const char* blocked = portion::localJogBlockReason(motorStopRequested.load(),
      portionPending.load(), portionStorageReady.load(), motorDeadlineHandle != nullptr);
    if (blocked) {
      Serial.printf("Jog rejected: %s.\n", blocked);
    } else {
      portENTER_CRITICAL(&sensorSnapshotMux);
      diagnosticTargetG = diagnosticFinalG = NAN; // Jog is not a measured portion.
      portEXIT_CRITICAL(&sensorSnapshotMux);
      motorCutoffFault.store(0);
      const uint32_t started = millis();
      if (startMotorWindow(settings.pwm, jogMs, true, settings.reverse)) {
        Serial.printf("Feeder 1 %s jog: PWM %u for %lu ms. Send s to stop.\n",
                      settings.reverse ? "reverse" : "forward", unsigned(settings.pwm),
                      (unsigned long)jogMs);
        while (motorIsActive()) vTaskDelay(pdMS_TO_TICKS(5));
        const uint32_t stoppedAt = millis();
        stopMotor();
        const bool timingFault = motorWindowFault(jogMs, started, stoppedAt, 0);
        const char* fault = motorFaultReason();
        if (timingFault) Serial.println("Jog ended: motor timing fault.");
        else if (fault) Serial.printf("Jog stopped: %s.\n", fault);
        else Serial.println("Jog completed. App feeding state unchanged; dispensed weight is unknown.");
      } else Serial.println("Jog rejected: controller state changed or motor cutoff unavailable.");
    }
    xSemaphoreGive(scaleOperationMutex);
  }
  localJogScheduled.store(false);
  vTaskDelete(nullptr);
}

bool scheduleLocalJog(uint32_t jogMs, uint8_t pwm, bool reverse) {
  if (jogMs < portion::minLocalJogMs || jogMs > portion::maxLocalJogMs ||
      !portion::localJogAllowed(motorStopRequested.load(),
        portionPending.load(), portionStorageReady.load(), motorDeadlineHandle != nullptr)) return false;
  bool expected = false;
  if (!localJogScheduled.compare_exchange_strong(expected, true)) return false;
  localJogSettings = {jogMs, pwm, reverse};
  if (xTaskCreate(localJogTask, "local-jog", 4096, nullptr, 2, nullptr) != pdPASS) {
    localJogScheduled.store(false);
    return false;
  }
  return true;
}

bool scheduleLocalJog(uint32_t jogMs) {
  return scheduleLocalJog(jogMs, MOTOR_SPEED, false);
}

String jogPage() {
  return "<!doctype html><html><head><meta name='viewport' content='width=device-width,initial-scale=1'>"
    "<title>Feeder 1 motor jog</title><style>body{font:16px sans-serif;max-width:30rem;margin:2rem auto;padding:0 1rem}"
    "input,button{font:inherit;padding:.7rem;margin:.4rem 0;width:100%}.stop{background:#b42318;color:white}</style></head><body>"
    "<h1>Feeder 1 motor test</h1><p>Jog duration (0.25–60 seconds). No scale required. The motor must be idle with emergency stop cleared.</p>"
    "<form method='post' action='/jog'><label>Seconds <input name='seconds' type='number' min='0.25' max='60' step='0.25' value='3' required></label>"
    "<button type='submit'>Run motor jog</button></form><form method='post' action='/jog-stop'>"
    "<button class='stop' type='submit'>Stop motor</button></form></body></html>";
}

void requestLocalJogStop() {
  portENTER_CRITICAL(&motorMux);
  const bool activeJog = motorActive && motorJog;
  portEXIT_CRITICAL(&motorMux);
  if (activeJog) motorStopRequested.store(true);
}

String isoNow() {
  time_t nowt = time(nullptr);
  struct tm t;
  gmtime_r(&nowt, &t);

  char buf[32];
  strftime(buf, sizeof(buf), "%Y-%m-%dT%H:%M:%SZ", &t);
  return String(buf);
}

// All requests share the TLS-memory mutex. Bound background handshakes too,
// so they cannot hold cooling updates behind the default 120-second timeout.
bool beginCloudHttp(HTTPClient& http, WiFiClientSecure& tls, const String& url) {
  http.setReuse(false);
  http.setConnectTimeout(2500);
  http.setTimeout(2500);
  if (strlen(COOLING_ROOT_CA) >= 100) {
    tls.setCACert(COOLING_ROOT_CA);
    tls.setHandshakeTimeout(3);
    return url.startsWith("https://") && http.begin(tls, url);
  }
  return http.begin(url); // Preserve non-cooling installations without a CA.
}

void sendHeartbeat() {
  if (WiFi.status() != WL_CONNECTED || time(nullptr) < 1700000000) return;

  String url = String(supabaseUrl) + "/rest/v1/devices?on_conflict=device_id";

  CloudRequestGuard networkGuard;
  if (!networkGuard) return;
  WiFiClientSecure tls;
  HTTPClient http;
  if (!beginCloudHttp(http, tls, url)) {
    Serial.println("HEARTBEAT: HTTP initialization failed; check Supabase URL/configuration.");
    return;
  }
  http.addHeader("apikey", supabaseAnonKey);
  http.addHeader("Authorization", String("Bearer ") + supabaseAnonKey);
  http.addHeader("Content-Type", "application/json");
  http.addHeader("Prefer", "resolution=merge-duplicates,return=minimal");

  String body = String("{\"device_id\":\"") + deviceId +
                "\",\"name\":\"" + deviceName +
                "\",\"last_seen_at\":\"" + isoNow() +
                "\",\"firmware_version\":\"" + firmwareVersion +
                "\",\"wifi_rssi\":" + String(WiFi.RSSI()) +
                ",\"armed\":" + (feedingEnabled.load() ? String("true") : String("false")) +
                ",\"control_boot_id\":\"" + controlBootId + "\"" +
                ",\"calibrated\":" + (scaleTared.load() ? String("true") : String("false")) +
                ",\"scale_mode\":\"hopper\",\"online\":true}";

  int code = http.POST(body);

  Serial.print("HEARTBEAT code: ");
  Serial.println(code);
  if (code >= 200 && code < 300) lastHeartbeatSentAt.store(millis());
  if (code < 0) {
    Serial.printf("HEARTBEAT transport: %s; WiFi RSSI=%d, free heap=%u\n",
                  HTTPClient::errorToString(code).c_str(), WiFi.RSSI(), ESP.getFreeHeap());
    char tlsError[160] = {};
    const int tlsCode = tls.lastError(tlsError, sizeof(tlsError));
    Serial.printf("HEARTBEAT WiFi status=%d; TLS error=%d (%s)\n",
                  int(WiFi.status()), tlsCode, tlsError);
  } else if (code >= 400) {
    Serial.println("HEARTBEAT rejected: check devices migration, API key and Supabase logs.");
  }

  http.end();
}

void heartbeatTask(void*) {
  for (;;) {
    if (WiFi.status() != WL_CONNECTED || time(nullptr) < 1700000000) {
      vTaskDelay(pdMS_TO_TICKS(500));
      continue;
    }
    const uint32_t lastBeat = lastHeartbeatSentAt.load();
    if (lastBeat && uint32_t(millis() - lastBeat) < heartbeatInterval) {
      vTaskDelay(pdMS_TO_TICKS(500));
      continue;
    }
    const unsigned long started = millis();
    sendHeartbeat();
    const unsigned long elapsed = millis() - started;
    vTaskDelay(pdMS_TO_TICKS(elapsed < heartbeatInterval ? heartbeatInterval - elapsed : 1000));
  }
}

double readWaterLevel() {
  digitalWrite(WATER_TRIG, LOW);
  delayMicroseconds(2);
  digitalWrite(WATER_TRIG, HIGH);
  delayMicroseconds(10);
  digitalWrite(WATER_TRIG, LOW);
  const unsigned long duration = pulseIn(WATER_ECHO, HIGH, 30000);
  if (duration == 0) {
    Serial.println("Water sensor: no echo");
    return NAN;
  }
  const float distance = duration * 0.0343f / 2.0f;
  Serial.printf("Water distance: %.1f cm\n", distance);
  if (WATER_FULL_CM <= 0 || WATER_EMPTY_CM <= WATER_FULL_CM) {
    Serial.println("Set WATER_EMPTY_CM and WATER_FULL_CM to calibrate water level.");
    return NAN;
  }
  return constrain((WATER_EMPTY_CM - distance) * 100.0f /
                   (WATER_EMPTY_CM - WATER_FULL_CM), 0.0f, 100.0f);
}

// This is the only task that reads the ultrasonic pins. Cloud requests and
// the feeder's blocking motor delay cannot prevent local water sampling.
void waterSensorTask(void*) {
  for (;;) {
    const double level = cooling::readWaterWithRetry(
      []() { return readWaterLevel(); },
      []() { vTaskDelay(pdMS_TO_TICKS(100)); });
    coolingObserveWater(level);
    vTaskDelay(pdMS_TO_TICKS(1000));
  }
}

bool readSetupScaleRaw(double& average) {
  int64_t total = 0;
  for (int i = 0; i < 20; ++i) {
    if (!scale.wait_ready_timeout(1500)) {
      Serial.println("Scale setup failed: HX711 timed out. Check DOUT GPIO4, SCK GPIO15, power and ground.");
      return false;
    }
    const long raw = scale.read();
    if (raw <= -8388600L || raw >= 8388600L) {
      Serial.println("Scale setup failed: HX711 reading saturated. Check load cell wiring and load.");
      return false;
    }
    total += raw;
  }
  average = double(total) / 20;
  return true;
}

bool saveScaleSettings(int32_t offset, float factor) {
  const auto record = scaleSettings::make(offset, factor);
  if (!scaleStorageReady || !scaleSettings::valid(record)) {
    Serial.println("Scale setup failed: storage unavailable or invalid calibration.");
    return false;
  }
  scaleSettings::Record verified{};
  // One versioned blob keeps offset and factor together across power loss.
  if (scalePrefs.putBytes("config", &record, sizeof(record)) != sizeof(record) ||
      scalePrefs.getBytes("config", &verified, sizeof(verified)) != sizeof(verified) ||
      !scaleSettings::valid(verified) || memcmp(&record, &verified, sizeof(record))) {
    scaleTared.store(false);
    Serial.println("Scale save failed verification. Hopper level unavailable; retry scale setup.");
    return false;
  }
  scale.set_offset(offset);
  scale.set_scale(factor);
  weightResetGeneration.fetch_add(1);
  portENTER_CRITICAL(&sensorSnapshotMux);
  latestFeedKg = latestDisplayKg = NAN;
  sensorSnapshotReady = false;
  portEXIT_CRITICAL(&sensorSnapshotMux);
  scaleTared.store(true);
  Serial.printf("Scale settings SAVED: offset=%ld, factor=%.6f. Retained after power loss.\n",
                long(offset), factor);
  return true;
}

// Called by the HX711 task while holding the scale operation lock.
bool applyScaleSetup(bool tare, double knownGrams) {
  stopMotor();
  double raw = 0;
  Serial.println(tare ? "Taring: keep the empty hopper still..." :
                       "Calibrating: keep the reference weight still...");
  if (!readSetupScaleRaw(raw)) return false;
  if (tare) return saveScaleSettings(int32_t(raw), scale.get_scale());
  const double netCounts = raw - scale.get_offset();
  if (fabs(netCounts / scale.get_scale()) < 1.5) {
    Serial.println("Reference too small. Tare empty and add the known weight.");
    return false;
  }
  return saveScaleSettings(scale.get_offset(), float(netCounts / knownGrams));
}

enum ScaleRequestState { scaleIdle, scaleQueued, scaleSucceeded, scaleFailed };
std::atomic<ScaleRequestState> scaleRequestState{scaleIdle};
int64_t scaleRequestId = 0;
int scaleRequestGrams = 0;

void applyAppScaleRequest() {
  if (scaleRequestState.load() != scaleQueued) return;
  bool success = false;
  if (xSemaphoreTake(scaleOperationMutex, 0) == pdTRUE) {
    if (!feedingEnabled.load() && !localJogScheduled.load() && !motorIsActive() &&
        (scaleRequestGrams == 0 ||
         (scaleTared.load() && scaleRequestGrams >= 100 && scaleRequestGrams <= 9000))) {
      success = applyScaleSetup(scaleRequestGrams == 0, scaleRequestGrams);
    }
    xSemaphoreGive(scaleOperationMutex);
  }
  scaleRequestState.store(success ? scaleSucceeded : scaleFailed);
}

// Executed by the sole HX711-owning task, including while the main loop feeds.
void handleScaleCommand(String command) {
  if (command == "stop" || command == "s") {
    motorStopRequested.store(true);
    Serial.println("Stop requested and latched. Send resume only when safe to accept NEW portions.");
    return;
  }
  if (command == "resume") {
    if (localJogScheduled.load() || xSemaphoreTake(scaleOperationMutex, 0) != pdTRUE) {
      Serial.println("Resume rejected: wait for the active portion to finish stopping.");
      return;
    }
    motorStopRequested.store(false);
    xSemaphoreGive(scaleOperationMutex);
    Serial.println("Stop latch cleared. No portion automatically resumed.");
    return;
  }
  if (command == "jog 1") {
    if (!scheduleLocalJog(portion::localJogMs)) {
      const char* blocked = portion::localJogBlockReason(motorStopRequested.load(),
        portionPending.load(), portionStorageReady.load(), motorDeadlineHandle != nullptr);
      Serial.printf("Jog rejected: %s.\n", blocked ? blocked : "another jog is scheduled or the jog task could not start");
    }
    return;
  }
  if (command.startsWith("f ") || command.startsWith("r ")) {
    const String amount = command.substring(2);
    char* end = nullptr;
    const long pwm = strtol(amount.c_str(), &end, 10);
    if (end == amount.c_str() || *end != '\0' || pwm < 1 || pwm > 255) {
      Serial.println("Enter f or r followed by PWM from 1 to 255.");
    } else if (!scheduleLocalJog(portion::localJogMs, static_cast<uint8_t>(pwm), command[0] == 'r')) {
      Serial.println("Jog rejected: check status and clear the stop latch with resume when safe.");
    }
    return;
  }
  if (command == "status") {
    Serial.printf("Feeder 1: app feeding=%s, stop latch=%s, motor=%s, jog=%s, pending result=%s, command storage=%s, cutoff=%s. Scale controls gram-based dispensing.\n",
      feedingEnabled.load() ? "enabled" : "disabled", motorStopRequested.load() ? "SET" : "clear",
      motorIsActive() ? "running" : "idle", localJogScheduled.load() ? "scheduled/running" : "idle",
      portionPending.load() ? "YES" : "no", portionStorageReady.load() ? "ready" : "unavailable",
      motorDeadlineHandle ? "ready" : "unavailable");
    return;
  }
  if (command == "scale status") {
    Serial.printf("Scale: %s; offset=%ld, factor=%.6f; storage=%s.\n",
                  scaleTared.load() ? "saved setup ready" : "SETUP REQUIRED",
                  scale.get_offset(), scale.get_scale(), scaleStorageReady ? "ready" : "failed");
    return;
  }
  if (command.startsWith("c ")) command = "scale calibrate " + command.substring(2);
  const bool tare = command == "scale tare-empty" || command == "t";
  const bool calibrate = command.startsWith("scale calibrate ");
  if (!tare && !calibrate) {
    Serial.println("Commands: f <PWM> | r <PWM> | s | t | c <known grams> | status | scale status | jog 1 | resume");
    return;
  }
  char* end = nullptr;
  const String amount = calibrate ? command.substring(16) : String("");
  const double knownGrams = calibrate ? strtod(amount.c_str(), &end) : 0;
  if (calibrate && (!scaleTared.load() || end == amount.c_str() || *end != '\0' ||
                    !isfinite(knownGrams) || knownGrams < 100 || knownGrams > 9000)) {
    Serial.println("Tare empty first, then calibrate with a known 100-9000 g reference.");
    return;
  }
  if (xSemaphoreTake(scaleOperationMutex, 0) != pdTRUE) {
    Serial.println("Scale setup rejected: feeding is running. Retry when idle.");
    return;
  }
  if (applyScaleSetup(tare, knownGrams)) {
    Serial.println(tare ? "Tare saved. Add a known weight and send c <grams>." :
                         "Calibration saved.");
  }
  xSemaphoreGive(scaleOperationMutex);
}

void serviceScaleSerial() {
  static String line;
  static bool overflow = false;
  static uint32_t lastByteAt = 0;
  // Bound work per sample even if the serial input is continuously flooded.
  for (int i = 0; i < 96 && Serial.available(); ++i) {
    const char c = char(Serial.read());
    lastByteAt = millis();
    if (c == '\r' || c == '\n') {
      if (!overflow && line.length()) {
        line.trim();
        handleScaleCommand(line);
      }
      line = "";
      overflow = false;
    } else if (line.length() < 80 && !overflow) {
      line += c;
    } else {
      overflow = true;
    }
  }
  // Match the other feeders' serial read timeout without blocking HX711 reads.
  if ((line.length() || overflow) && !Serial.available() &&
      uint32_t(millis() - lastByteAt) >= 1000) {
    if (!overflow) {
      line.trim();
      if (line.length()) handleScaleCommand(line);
    }
    line = "";
    overflow = false;
  }
}

// Sole HX711 owner. Poll readiness without blocking Serial stop handling.
void weightTask(void*) {
  unsigned long lastConversion = millis();
  double totalG = 0;
  unsigned count = 0;
  uint32_t generation = weightResetGeneration.load();
  for (;;) {
    applyAppScaleRequest();
    serviceScaleSerial();
    const uint32_t currentGeneration = weightResetGeneration.load();
    if (generation != currentGeneration || millis() - lastConversion >= 1500) {
      totalG = 0;
      count = 0;
      generation = currentGeneration;
    }
    if (scale.is_ready()) {
      const long raw = scale.read();
      const double factor = scale.get_scale();
      const bool valid = raw > -8388600L && raw < 8388600L && scaleTared.load() &&
                         isfinite(factor) && fabs(factor) > 0.001;
      const double grams = valid ? (double(raw) - scale.get_offset()) / factor : NAN;
      const bool idle = !motorIsActive();
      lastConversion = millis();
      if (valid && idle) {
        totalG += grams;
        ++count;
      } else {
        totalG = 0;
        count = 0;
      }
      portENTER_CRITICAL(&sensorSnapshotMux);
      latestFeedKg = grams / 1000.0;
      latestSensorAt = lastConversion;
      sensorSnapshotReady = true;
      if (count == 10) {
        latestDisplayKg = totalG / 10000.0;
        latestWeightAt = lastConversion;
        totalG = 0;
        count = 0;
      } else if (!idle || !valid) {
        latestDisplayKg = NAN;
      }
      portEXIT_CRITICAL(&sensorSnapshotMux);
    } else if (millis() - lastConversion >= 1500) {
      portENTER_CRITICAL(&sensorSnapshotMux);
      latestFeedKg = latestDisplayKg = NAN;
      portEXIT_CRITICAL(&sensorSnapshotMux);
    }
    vTaskDelay(pdMS_TO_TICKS(10));
  }
}

// Keep serial diagnostics and temperature reception off the HX711 task.
void temperatureLinkTask(void*) {
  char frame[48];
  size_t length = 0;
  bool overflow = false;
  uint32_t lastPrintAt = millis();
  for (;;) {
    while (Serial1.available()) {
      const char byte = Serial1.read();
      if (byte != '\n') {
        if (length < sizeof(frame)) frame[length++] = byte;
        else overflow = true;
        continue;
      }
      JsonDocument sample;
      if (!overflow && !deserializeJson(sample, frame, length) &&
          sample.is<JsonArray>() && sample.size() == 2 &&
          sample[0].is<double>() && sample[1].is<double>()) {
        const double ambient = sample[0].as<double>();
        const double object = sample[1].as<double>();
        if (ambient >= -40 && ambient <= 125 && object >= -70 && object <= 380) {
          coolingObserveTemperature(ambient);
          portENTER_CRITICAL(&sensorSnapshotMux);
          latestAmbientC = ambient;
          latestObjectC = object;
          latestTemperatureAt = millis();
          portEXIT_CRITICAL(&sensorSnapshotMux);
        }
      }
      length = 0;
      overflow = false;
    }
    vTaskDelay(pdMS_TO_TICKS(20));
    if (uint32_t(millis() - lastPrintAt) < 1000) continue;
    lastPrintAt = millis();
    portENTER_CRITICAL(&sensorSnapshotMux);
    const double grams = uint32_t(millis() - latestWeightAt) <= 5000
      ? latestDisplayKg * 1000.0 : NAN;
    portEXIT_CRITICAL(&sensorSnapshotMux);
    if (isfinite(grams)) Serial.printf("Weight: %.1f g\n", grams);
    else Serial.println("HX711 weight unavailable: missing conversion, saturation, or scale setup required.");
  }
}

// The command service holds scaleOperationMutex throughout this operation.
String dispensePortion(double targetG) {
  stopMotor();
  motorCutoffFault.store(0);
  constexpr uint32_t duration = weightDispenseTimeoutMs;
  double startG = NAN, actualG = NAN;
  uint32_t sampleAt = 0;
  bool success = false;
  const char* reason = nullptr;
  uint32_t actualMotorMs = 0;
  portENTER_CRITICAL(&sensorSnapshotMux);
  diagnosticTargetG = targetG;
  diagnosticFinalG = NAN;
  portEXIT_CRITICAL(&sensorSnapshotMux);

  if (!isfinite(targetG) || targetG < 20 || targetG > 2000) reason = "invalid amount";
  else if (motorStopRequested.load()) reason = "emergency stop";
  else if (!feedingEnabled.load()) reason = "feeding disabled";

  if (!reason) {
    portENTER_CRITICAL(&sensorSnapshotMux);
    if (uint32_t(millis() - latestSensorAt) < 1500) {
      startG = latestFeedKg * 1000.0;
      sampleAt = latestSensorAt;
    }
    portEXIT_CRITICAL(&sensorSnapshotMux);
    if (!isfinite(startG)) reason = "scale unavailable";
    else if (startG < targetG) reason = "insufficient hopper feed";
  }

  if (!reason) {
    Serial.printf("Feeder 1: dispensing %.1f g from %.1f g; stop at %.1f g.\n",
      targetG, startG, startG - targetG);
    bool slow = false;
    if (!startMotorWindow(slow ? 200 : 255, duration, false)) {
      reason = motorFaultReason();
      if (!reason) reason = "motor start rejected";
    } else {
      const uint32_t motorOnAt = motorStartedAt;
      uint32_t ownerPreviousAt = motorOnAt;
      double olderG = startG;
      double previousG = startG;
      while (motorIsActive()) {
        const uint32_t now = millis();
        recordCloudMaximum(maxOwnerGapMs, uint32_t(now - ownerPreviousAt));
        ownerPreviousAt = now;
        if (motorStopRequested.load()) { reason = "emergency stop"; break; }
        double currentG = NAN;
        uint32_t currentSampleAt;
        portENTER_CRITICAL(&sensorSnapshotMux);
        currentSampleAt = latestSensorAt;
        if (uint32_t(millis() - currentSampleAt) < 1500)
          currentG = latestFeedKg * 1000.0;
        portEXIT_CRITICAL(&sensorSnapshotMux);
        if (!isfinite(currentG)) { reason = "scale unavailable"; break; }
        if (currentSampleAt != sampleAt) {
          sampleAt = currentSampleAt;
          const double remainingG = fmax(fmin(olderG, previousG),
                                         fmin(currentG, fmax(olderG, previousG)));
          olderG = previousG;
          previousG = currentG;
          actualG = fmax(0.0, startG - remainingG);
          if (actualG >= targetG) { success = true; break; }
          if (!slow && actualG >= targetG * 0.80) {
            analogWrite(MOTOR_LPWM, 200);
            slow = true;
          }
        }
        if (portion::deadlineReached(now, motorOnAt, duration)) break;
        delay(1);
      }
      const uint32_t stopRequestedAt = millis();
      stopMotor();
      const uint32_t stopCallMs = millis() - stopRequestedAt;
      const uint32_t motorOffAt = motorStoppedTime();
      actualMotorMs = motorOffAt - motorOnAt;
      if (motorWindowFault(duration, motorOnAt, stopRequestedAt, stopCallMs)) {
        reason = "motor timing fault";
      }
      if (!reason) reason = motorFaultReason();
      if (motorStopRequested.load()) reason = "emergency stop";
      if (!reason) reason = success ? "target reached" : "time limit reached";
      else success = false;
    }
  }

  stopMotor();
  if (motorStopRequested.load()) { success = false; reason = "emergency stop"; }
  Serial.printf("Portion result: %s; requested %.1f g, measured %.1f g, motor ON %lu ms.\n",
    reason, targetG, actualG, (unsigned long)actualMotorMs);
  Serial.printf("Timing operations: max HX711 read=%lu ms, TLS mutex wait=%lu ms, network lock held=%lu ms. Driver OFF.\n",
    (unsigned long)maxHxReadMs.load(), (unsigned long)maxCloudWaitMs.load(),
    (unsigned long)maxCloudHeldMs.load());
  Serial.printf("Timing contention: max motor-owner loop gap=%lu ms, sensor snapshot lock/copy=%lu us (since boot).\n",
    (unsigned long)maxOwnerGapMs.load(), (unsigned long)maxSnapshotUs.load());
  Serial.println("Driver OFF.");
  JsonDocument result;
  result["status"] = success ? "done" : "failed";
  result["result_reason"] = reason;
  if (isfinite(actualG)) result["dispensed_grams"] = actualG;
  else result["dispensed_grams"] = nullptr;
  result["actual_duration_seconds"] = actualMotorMs / 1000.0;
  result["handled_at"] = isoNow();
  String payload;
  serializeJson(result, payload);
  Serial.println(payload);
  return payload;
}
void flushPortionResult() {
  if (!pendingPortionId.length() || WiFi.status() != WL_CONNECTED) return;
  CloudRequestGuard guard;
  if (!guard) return;
  WiFiClientSecure tls;
  HTTPClient http;
  const String url = String(supabaseUrl) + "/rest/v1/feed_commands?id=eq." +
    pendingPortionId + "&device_id=eq.esp32_1";
  if (!beginCloudHttp(http, tls, url)) return;
  http.addHeader("apikey", supabaseAnonKey);
  http.addHeader("Authorization", String("Bearer ") + supabaseAnonKey);
  http.addHeader("Content-Type", "application/json");
  http.addHeader("Prefer", "return=representation");
  JsonDocument body;
  if (deserializeJson(body, pendingPortionResult)) return;
  if (body["handled_at"].isNull()) body["handled_at"] = isoNow();
  String payload;
  serializeJson(body, payload);
  const int code = http.sendRequest("PATCH", payload);
  const String response = http.getString();
  http.end();
  JsonDocument rows;
  if (code == 200 && !deserializeJson(rows, response) &&
      rows.is<JsonArray>() && rows.size() == 1) {
    portionPrefs.remove("id");
    pendingPortionId = "";
    pendingPortionResult = "";
    portionPending.store(false);
  }
}

void setup() {
  char bootToken[17];
  snprintf(bootToken, sizeof(bootToken), "%08lx%08lx",
           (unsigned long)esp_random(), (unsigned long)esp_random());
  controlBootId = bootToken;
  digitalWrite(COOLING_PUMP_PIN, LOW);
  pinMode(COOLING_PUMP_PIN, OUTPUT);
  Serial.begin(115200);
  Serial.println("Feeder 1 uses hopper weight loss for dispensing; jog works with app feeding enabled or disabled.");
  Serial.printf("Firmware: %s\n", firmwareVersion);
  cloudRequestMutex = xSemaphoreCreateMutex();
  if (!cloudRequestMutex) {
    Serial.println("Network mutex allocation failed; restarting with outputs OFF.");
    ESP.restart();
    return;
  }
  WiFi.onEvent([](WiFiEvent_t, WiFiEventInfo_t info) {
    Serial.printf("WiFi disconnected: reason=%u\n", info.wifi_sta_disconnected.reason);
  }, ARDUINO_EVENT_WIFI_STA_DISCONNECTED);
  beginCooling();
  delay(500);

  // ===== Initialize DC Motor Driver =====
pinMode(MOTOR_RPWM, OUTPUT);
pinMode(MOTOR_LPWM, OUTPUT);
pinMode(MOTOR_ENABLE_PIN, OUTPUT);

  pinMode(WATER_TRIG, OUTPUT);
  digitalWrite(WATER_TRIG, LOW);
  pinMode(WATER_ECHO, INPUT);
  if (xTaskCreatePinnedToCore(waterSensorTask, "water-sensor", 4096, nullptr,
                              2, nullptr, 0) != pdPASS) {
    digitalWrite(COOLING_PUMP_PIN, LOW);
    Serial.println("Water sensor task failed; restarting with output OFF.");
    ESP.restart();
    return;
  }

  analogReadResolution(12);

 // Keep driver disabled at startup
digitalWrite(MOTOR_ENABLE_PIN, LOW);

stopMotor();
analogWriteResolution(MOTOR_RPWM, 8);
analogWriteResolution(MOTOR_LPWM, 8);
  if (xTaskCreatePinnedToCore(motorDeadlineTask, "motor-cutoff", 3072, nullptr,
        configMAX_PRIORITIES - 2, &motorDeadlineHandle, 1) != pdPASS) {
    stopMotor();
    Serial.println("Motor cutoff task unavailable; restarting with driver OFF.");
    ESP.restart();
    return;
  }
  wifiProvisioning.checkBootButton(1, WIFI_SETUP_PASSWORD);

  Serial1.begin(TEMPERATURE_BAUD, SERIAL_8N1, TEMPERATURE_RX_PIN, -1);

  scale.begin(HX711_DOUT, HX711_SCK);
  pinMode(HX711_DOUT, INPUT_PULLUP);
  scale.set_scale(loadCellCalFactor);
  scaleOperationMutex = xSemaphoreCreateMutex();
  if (!scaleOperationMutex) {
    Serial.println("Scale lock unavailable; restarting with motor OFF.");
    ESP.restart();
    return;
  }
  scaleStorageReady = scalePrefs.begin("scale1", false);
  scaleSettings::Record saved{};
  if (scaleStorageReady && scalePrefs.getBytesLength("config") == sizeof(saved) &&
      scalePrefs.getBytes("config", &saved, sizeof(saved)) == sizeof(saved) &&
      scaleSettings::valid(saved)) {
    scale.set_offset(saved.offset);
    scale.set_scale(saved.factor);
    scaleTared.store(true);
    Serial.printf("Saved scale setup restored: offset=%ld, factor=%.6f. No startup tare.\n",
                  long(saved.offset), saved.factor);
  } else {
    Serial.println("Scale setup required. Empty hopper, then send: scale tare-empty");
  }
  Serial.println("Scale commands: t = tare empty | c <grams> = calibrate | scale status");

  if (xTaskCreatePinnedToCore(weightTask, "weight", 4096, nullptr,
                              1, nullptr, 1) != pdPASS) {
    Serial.println("Weight task failed; restarting.");
    ESP.restart();
    return;
  }

  if (xTaskCreatePinnedToCore(temperatureLinkTask, "temperature-link", 4096, nullptr,
                              1, nullptr, 0) != pdPASS) {
    stopMotor();
    Serial.println("Temperature link task failed; restarting.");
    ESP.restart();
    return;
  }
  Serial.println("Motor commands: stop (latched) | resume (allow new portions).");

  // ===== WiFi: use saved credentials, or open the setup portal =====
  if (wifiProvisioning.load(ssid, password)) {
    Serial.println("Loaded provisioned WiFi profile.");
  } else if (loadWiFiCredentials()) {
    ssid = wifiSSID;
    password = wifiPassword;
    Serial.print("Loaded saved WiFi credentials: ");
    Serial.println(ssid);
  } else if (wifiFallback.configured(WIFI_SSID)) {
    ssid = WIFI_SSID;
    password = WIFI_PASSWORD;
  } else if (!wifiFallback.configured(HOTSPOT_SSID)) {
    Serial.println("No saved WiFi credentials - starting config portal.");
    wifiProvisioning.portal(1, WIFI_SETUP_PASSWORD);
  }

  connectWiFi();

  configTime(0, 0, "pool.ntp.org", "time.nist.gov");
  if (xTaskCreatePinnedToCore(heartbeatTask, "heartbeat", 12288, nullptr,
                              1, nullptr, 0) != pdPASS) {
    Serial.println("Heartbeat task failed; restart before using this controller.");
    while (true) delay(1000);
  }

  if (!portionPrefs.begin("portion", false)) {
    Serial.println("Portion storage unavailable; feeding disabled.");
    while (true) delay(1000);
  }
  pendingPortionId = portionPrefs.getString("id", "");
  pendingPortionResult = portionPrefs.getString("result", "");
  portionPending.store(pendingPortionId.length() != 0);
  portionStorageReady.store(true);
  Serial.println("Ready");
}

// Idle-only state requests use the same boot-bound protocol as Feeders 2 and 3.
int feederControlRequest(const char* method, const String& path, const String& body, String& response) {
  CloudRequestGuard guard;
  if (!guard) return -1;
  WiFiClientSecure tls;
  HTTPClient http;
  if (!beginCloudHttp(http, tls, String(supabaseUrl) + "/rest/v1/" + path)) return -1;
  http.addHeader("apikey", supabaseAnonKey);
  http.addHeader("Authorization", String("Bearer ") + supabaseAnonKey);
  http.addHeader("Content-Type", "application/json");
  int code = http.sendRequest(method, body);
  response = http.getString();
  http.end();
  return code;
}

bool serviceFeederControl(int64_t id) {
  String response;
  if (id <= 0) return true;
  JsonDocument body;
  body["p_id"] = id;
  body["p_device_id"] = deviceId;
  body["p_boot_id"] = controlBootId;
  String payload;
  serializeJson(body, payload);
  int code = feederControlRequest("POST", "rpc/claim_feeder_control", payload, response);
  JsonDocument claim;
  if (code != 200 || deserializeJson(claim, response) || !claim["enabled"].is<bool>()) return true;
  int64_t expiry = claim["expires_at_epoch"] | int64_t(0);
  bool wanted = claim["enabled"].as<bool>();
  const bool unexpired = time(nullptr) >= 1700000000 && time(nullptr) < expiry;
  portENTER_CRITICAL(&motorMux);
  bool success = unexpired && !motorActive && !localJogScheduled.load() &&
    (!wanted || (motorDeadlineHandle && !motorStopRequested.load()));
  if (success) {
    feedingEnabled.store(wanted);
    if (!wanted) {
      digitalWrite(MOTOR_ENABLE_PIN, LOW);
    }
  }
  portEXIT_CRITICAL(&motorMux);
  if (success) {
    Serial.println(wanted ? "Cloud: feeding enabled." : "Cloud: feeding disabled.");
  }
  body["p_success"] = success;
  payload = "";
  serializeJson(body, payload);
  feederControlRequest("POST", "rpc/finish_feeder_control", payload, response);
  sendHeartbeat();
  return true;
}

#include "feeder1_command_service.h"

void serviceAppScaleRequests() {
  static uint32_t lastPollAt = 0;
  if (WiFi.status() != WL_CONNECTED || millis() - lastPollAt < 5000) return;
  lastPollAt = millis();
  const auto state = scaleRequestState.load();
  if (state == scaleQueued || (state == scaleIdle && feedingEnabled.load())) return;

  JsonDocument body;
  body["p_boot_id"] = controlBootId;
  const char* path = "rpc/claim_feeder1_scale";
  if (state != scaleIdle) {
    path = "rpc/finish_feeder1_scale";
    body["p_id"] = scaleRequestId;
    body["p_success"] = state == scaleSucceeded;
  }
  String payload, response;
  serializeJson(body, payload);
  const int code = feederControlRequest("POST", path, payload, response);
  if (code < 200 || code >= 300) return;
  if (state != scaleIdle) {
    scaleRequestState.store(scaleIdle);
    return;
  }
  JsonDocument request;
  if (!deserializeJson(request, response) && request["id"].is<int64_t>()) {
    scaleRequestId = request["id"].as<int64_t>();
    scaleRequestGrams = request["grams"] | 0;
    scaleRequestState.store(scaleQueued);
  }
}

void loop() {
  wifiFallback.tick();
  if (scaleRequestState.load() != scaleQueued) serviceFeederCommands();
  serviceAppScaleRequests();
  delay(10);
}
