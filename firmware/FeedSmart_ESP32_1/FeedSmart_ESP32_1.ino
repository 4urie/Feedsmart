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
#include <SPI.h>
#include <MFRC522.h>
#include <Wire.h>
#include <Adafruit_MLX90614.h>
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
const int MOTOR_REN  = 25;
const int MOTOR_LEN  = 33;

// PWM speed: 0 = stopped, 255 = full speed
const int MOTOR_SPEED = 200;

// Maximum permitted run time (seconds)
const float MAX_FEED_SECONDS = 30.0;


// RFID
const int RFID_SDA = 5;
const int RFID_RST = 22;

// MLX90614
const int MLX_SDA = 21;
const int MLX_SCL = 26;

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

MFRC522 mfrc522(RFID_SDA, RFID_RST);
Adafruit_MLX90614 mlx = Adafruit_MLX90614();
HX711 scale;

portMUX_TYPE sensorSnapshotMux = portMUX_INITIALIZER_UNLOCKED;
double latestAmbientC = NAN;
double latestObjectC = NAN;
// Raw scale weight supports telemetry; time-based motor windows ignore it.
double latestFeedKg = NAN;
double latestFilteredKg = NAN, latestDisplayKg = NAN, latestStableMeanG = NAN;
bool latestWeightStable = false;
uint32_t latestWeightGeneration = 0, latestWeightAt = 0;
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

// RFID debounce
String lastUid = "";
unsigned long lastUidAt = 0;
const unsigned long uidCooldownMs = 2000;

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
bool motorTimedRun = false;
uint32_t motorStartedAt = 0, motorStoppedAt = 0, motorPlannedMs = 0;
uint32_t motorPortionAt = 0, motorPortionLimit = 0;
double motorFaultWeightG = NAN; // Read and written under motorMux.
std::atomic<int> motorCutoffFault{0};
std::atomic<uint32_t> motorFlowAt{0};
double motorBaselineG = 0, motorTargetG = 0;
std::atomic<uint32_t> maxHxReadMs{0};
std::atomic<uint32_t> maxSnapshotUs{0}, maxOwnerGapMs{0};
TaskHandle_t motorDeadlineHandle = nullptr;

void stopMotor() {
  portENTER_CRITICAL(&motorMux);
  digitalWrite(MOTOR_REN, LOW);
  digitalWrite(MOTOR_LEN, LOW);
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

double motorFaultWeight() {
  portENTER_CRITICAL(&motorMux);
  const double weightG = motorFaultWeightG;
  portEXIT_CRITICAL(&motorMux);
  return weightG;
}

const char* motorFaultReason() {
  switch (motorCutoffFault.load()) {
    case 1: return "motor timing fault";
    case 2: return "scale unavailable";
    case 3: return "emergency stop";
    case 4: return "time limit reached";
    case 5: return "hopper weight fault";
    case 6: return "no feed flow";
    default: return nullptr;
  }
}

void motorDeadlineTask(void*) {
  portion::WeightFaultMonitor weightFaultMonitor;
  for (;;) {
    // Snapshot sensor state before acquiring motorMux: no nested spinlocks.
    portENTER_CRITICAL(&sensorSnapshotMux);
    const bool valid = sensorSnapshotReady && isfinite(latestFeedKg);
    const double weightG = latestFeedKg * 1000;
    const uint32_t sampleAt = latestSensorAt;
    portEXIT_CRITICAL(&sensorSnapshotMux);
    portENTER_CRITICAL(&motorMux);
    const uint32_t now = millis();
    if (motorActive) {
      const bool overweightConfirmed = !motorJog && !motorTimedRun && weightFaultMonitor.update(
        motorStartedAt, sampleAt, valid, weightG, motorBaselineG);
      const auto decision = (motorJog || motorTimedRun)
        ? portion::localJogCutoff(now, motorStartedAt, motorPlannedMs, motorStopRequested.load())
        : portion::cutoffDecision(now, motorStartedAt, motorPlannedMs,
            motorPortionAt, motorPortionLimit, motorStopRequested.load(),
            valid, sampleAt, weightG, motorBaselineG, motorTargetG,
            motorFlowAt.load(), overweightConfirmed);
      int fault = decision.fault;
      if (decision.stop) {
        digitalWrite(MOTOR_REN, LOW);
        digitalWrite(MOTOR_LEN, LOW);
        motorStoppedAt = millis();
        motorActive = false;
        if (fault == 5) motorFaultWeightG = weightG;
        if (portion::motorTimingFault(motorPlannedMs,
              uint32_t(now - motorStartedAt), uint32_t(motorStoppedAt - now))) fault = 1;
        if (fault) motorCutoffFault.store(fault);
      }
    }
    portEXIT_CRITICAL(&motorMux);
    vTaskDelay(1);
  }
}

bool startMotorWindow(uint8_t pwm, uint32_t duration, uint32_t portionAt,
                      uint32_t portionLimit, double baselineG, double targetG,
                      bool jog, bool timedRun = false) {
  stopMotor();
  const uint32_t configAt = millis();
  analogWrite(MOTOR_RPWM, 0);
  analogWrite(MOTOR_LPWM, pwm);
  const uint32_t configMs = millis() - configAt;
  if (configMs > 20) Serial.printf("Timing: PWM setup (driver OFF) %lu ms\n", (unsigned long)configMs);
  portENTER_CRITICAL(&motorMux);
  const uint32_t now = millis();
  const bool allowed = motorDeadlineHandle && duration && !motorStopRequested.load() &&
    (jog ? portion::localJogAllowed(feedingEnabled.load(), motorStopRequested.load(), portionPending.load(), portionStorageReady.load(), motorDeadlineHandle != nullptr)
         : feedingEnabled.load()) &&
    !motorCutoffFault.load() && !portion::deadlineReached(now, portionAt, portionLimit);
  if (allowed) {
    motorStartedAt = now;
    motorStoppedAt = now;
    motorPlannedMs = duration;
    motorFaultWeightG = NAN;
    motorTargetG = targetG;
    motorJog = jog;
    motorTimedRun = timedRun;
    motorBaselineG = baselineG;
    motorPortionAt = portionAt;
    motorPortionLimit = portionLimit;
    motorActive = true;
    digitalWrite(MOTOR_REN, HIGH);
    digitalWrite(MOTOR_LEN, HIGH);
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
void localJogTask(void* parameter) {
  const uint32_t jogMs = static_cast<uint32_t>(reinterpret_cast<uintptr_t>(parameter));
  if (xSemaphoreTake(scaleOperationMutex, 0) != pdTRUE) {
    Serial.println("Jog rejected: another scale or feeder operation is active.");
  } else {
    const bool allowed = portion::localJogAllowed(feedingEnabled.load(), motorStopRequested.load(),
      portionPending.load(), portionStorageReady.load(), motorDeadlineHandle != nullptr);
    if (!allowed) {
      Serial.println("Jog rejected: disable feeding, clear stop with resume, and resolve pending results.");
    } else {
      portENTER_CRITICAL(&sensorSnapshotMux);
      diagnosticTargetG = diagnosticFinalG = NAN; // Jog is not a measured portion.
      portEXIT_CRITICAL(&sensorSnapshotMux);
      motorCutoffFault.store(0);
      const uint32_t started = millis();
      if (startMotorWindow(MOTOR_SPEED, jogMs, started, jogMs + 1000, 0, 0, true)) {
        Serial.printf("Feeder 1 jog: %lu ms, same direction as dispensing. Send stop to end early; feed is unmeasured.\n", (unsigned long)jogMs);
        while (motorIsActive()) vTaskDelay(pdMS_TO_TICKS(5));
        const uint32_t stoppedAt = millis();
        stopMotor();
        const bool timingFault = motorWindowFault(jogMs, started, stoppedAt, 0);
        const char* fault = motorFaultReason();
        if (timingFault) Serial.println("Jog ended: motor timing fault.");
        else if (fault) Serial.printf("Jog stopped: %s.\n", fault);
        else Serial.println("Jog completed. Feeding remains disabled; dispensed weight is unknown.");
      } else Serial.println("Jog rejected: controller state changed or motor cutoff unavailable.");
    }
    xSemaphoreGive(scaleOperationMutex);
  }
  localJogScheduled.store(false);
  vTaskDelete(nullptr);
}

bool scheduleLocalJog(uint32_t jogMs) {
  if (jogMs < portion::minLocalJogMs || jogMs > portion::maxLocalJogMs ||
      !portion::localJogAllowed(feedingEnabled.load(), motorStopRequested.load(),
        portionPending.load(), portionStorageReady.load(), motorDeadlineHandle != nullptr)) return false;
  bool expected = false;
  if (!localJogScheduled.compare_exchange_strong(expected, true)) return false;
  if (xTaskCreate(localJogTask, "local-jog", 4096,
        reinterpret_cast<void*>(static_cast<uintptr_t>(jogMs)), 2, nullptr) != pdPASS) {
    localJogScheduled.store(false);
    return false;
  }
  return true;
}

String jogPage() {
  return "<!doctype html><html><head><meta name='viewport' content='width=device-width,initial-scale=1'>"
    "<title>Feeder 1 motor jog</title><style>body{font:16px sans-serif;max-width:30rem;margin:2rem auto;padding:0 1rem}"
    "input,button{font:inherit;padding:.7rem;margin:.4rem 0;width:100%}.stop{background:#b42318;color:white}</style></head><body>"
    "<h1>Feeder 1 motor test</h1><p>Jog duration (0.25–60 seconds). The test is unmeasured and requires feeding disabled.</p>"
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

String readUid() {
  if (!mfrc522.PICC_IsNewCardPresent()) return "";
  if (!mfrc522.PICC_ReadCardSerial()) return "";

  String uid = "";
  for (byte i = 0; i < mfrc522.uid.size; i++) {
    if (mfrc522.uid.uidByte[i] < 0x10) uid += "0";
    uid += String(mfrc522.uid.uidByte[i], HEX);
  }

  uid.toUpperCase();

  mfrc522.PICC_HaltA();
  mfrc522.PCD_StopCrypto1();

  return uid;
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

void postRfidScan(const String& uid) {
  if (WiFi.status() != WL_CONNECTED) return;

  String url = String(supabaseUrl) + "/rest/v1/rfid_scans";

  CloudRequestGuard networkGuard;
  if (!networkGuard) return;
  WiFiClientSecure tls;
  HTTPClient http;
  if (!beginCloudHttp(http, tls, url)) return;
  http.addHeader("apikey", supabaseAnonKey);
  http.addHeader("Authorization", String("Bearer ") + supabaseAnonKey);
  http.addHeader("Content-Type", "application/json");

  String body = String("{\"device_id\":\"") + deviceId +
                "\",\"uid\":\"" + uid +
                "\",\"scanned_at\":\"" + isoNow() + "\"}";

  int code = http.POST(body);

  Serial.print("RFID POST code: ");
  Serial.println(code);

  http.end();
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

bool readSetupScaleRaw(double& average, double& spread) {
  const uint32_t started = millis();
  uint32_t first = 0, last = 0;
  unsigned count = 0;
  double mean = 0, low = INFINITY, high = -INFINITY;
  while (uint32_t(millis() - started) < weight_measurement::collectionTimeoutMs) {
    if (!scale.is_ready()) { delay(1); continue; }
    const long raw = scale.read();
    if (raw <= -8388608L || raw >= 8388607L) {
      Serial.println("Scale setup failed: saturated sensor. Settings unchanged.");
      return false;
    }
    const uint32_t now = millis();
    if (count && uint32_t(now - last) >= weight_measurement::staleMs) {
      Serial.println("Scale setup failed: stale conversions. Settings unchanged.");
      return false;
    }
    if (!count) first = now;
    last = now;
    low = fmin(low, raw); high = fmax(high, raw);
    mean += (raw - mean) / ++count;
    if (count >= weight_measurement::minimumSamples &&
        uint32_t(now - first) >= weight_measurement::stabilityDurationMs) {
      average = mean;
      spread = high - low;
      Serial.printf("Scale setup raw: mean=%.1f, spread=%.1f counts; saved factor=%.6f.\n",
                    average, spread, scale.get_scale());
      return true;
    }
  }
  Serial.println("Scale setup failed: conversion timeout. Settings unchanged.");
  return false;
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
  latestFeedKg = latestFilteredKg = latestDisplayKg = NAN;
  latestWeightStable = false;
  sensorSnapshotReady = false;
  portEXIT_CRITICAL(&sensorSnapshotMux);
  scaleTared.store(true);
  Serial.printf("Scale settings SAVED: offset=%ld, factor=%.6f. Retained after power loss.\n",
                long(offset), factor);
  return true;
}

// Executed by the sole HX711-owning task, including while the main loop feeds.
void handleScaleCommand(const String& command) {
  if (command == "stop") {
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
      Serial.println("Jog rejected: disable feeding, clear stop with resume, resolve pending results, and retry when idle.");
    }
    return;
  }
  if (command == "scale status") {
    Serial.printf("Scale: %s; offset=%ld, factor=%.6f; storage=%s.\n",
                  scaleTared.load() ? "saved setup ready" : "SETUP REQUIRED",
                  scale.get_offset(), scale.get_scale(), scaleStorageReady ? "ready" : "failed");
    return;
  }
  const bool tare = command == "scale tare-empty";
  const bool calibrate = command.startsWith("scale calibrate ");
  if (!tare && !calibrate) {
    Serial.println("Commands: scale status | scale tare-empty | scale calibrate <known grams> | jog 1 | stop | resume");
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
  stopMotor();
  Serial.println(tare ? "Taring EMPTY hopper; keep it still." : "Measuring known reference; keep it still.");
  double raw = 0, spread = 0;
  if (readSetupScaleRaw(raw, spread)) {
    if (tare) {
      if (scaleSetup::stableTareForMeasurement(spread, weight_measurement::stabilityRangeG))
        saveScaleSettings(int32_t(lround(raw)), scale.get_scale());
      else Serial.println("Scale tare failed: raw readings unstable (nominal 0.5 g limit). Check mounting, wiring and vibration. Settings unchanged.");
    } else {
      const double delta = raw - scale.get_offset();
      const double candidate = delta / knownGrams;
      Serial.printf("Scale reference: change=%.1f counts, candidate factor=%.6f counts/g.\n", delta, candidate);
      if (!scaleSetup::responsive(delta, spread))
        Serial.println("Scale calibration failed: reference change too small relative to noise. Tare EMPTY, then ADD the reference; check load-cell wiring and mounting. Settings unchanged.");
      else if (!scaleSetup::stableReferenceForMeasurement(
                   spread, candidate, weight_measurement::stabilityRangeG))
        Serial.println("Scale calibration failed: reference unstable or gain invalid. Keep the reference still; check wiring. Settings unchanged.");
      else saveScaleSettings(scale.get_offset(), float(candidate));
    }
  }
  xSemaphoreGive(scaleOperationMutex);
}

void serviceScaleSerial() {
  static String line;
  static bool overflow = false;
  // Bound work per sample even if the serial input is continuously flooded.
  for (int i = 0; i < 96 && Serial.available(); ++i) {
    const char c = char(Serial.read());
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
}

// Sole HX711 owner. Poll readiness without blocking Serial stop handling.
void weightTask(void*) {
  unsigned long lastConversion = millis();
  weight_measurement::Pipeline measurement;
  uint32_t generation = weightResetGeneration.load();
  for (;;) {
    serviceScaleSerial();
    const uint32_t requestedGeneration = weightResetGeneration.load();
    if (generation != requestedGeneration) {
      measurement.reset();
      generation = requestedGeneration;
    }
    if (scale.is_ready()) {
      const uint32_t readAt = millis();
      const long raw = scale.read();
      const uint32_t readMs = millis() - readAt;
      if (readMs > maxHxReadMs.load()) maxHxReadMs.store(readMs);
      const double factor = scale.get_scale();
      const bool valid = raw > -8388608L && raw < 8388607L &&
                         scaleTared.load() && isfinite(factor) && fabs(factor) > 0.001;
      const double kg = valid ? (double(raw) - scale.get_offset()) / factor / 1000.0 : NAN;
      lastConversion = millis();
      // Publish raw weight before display filtering so telemetry stays current.
      portENTER_CRITICAL(&sensorSnapshotMux);
      latestFeedKg = kg;
      latestSensorAt = lastConversion;
      sensorSnapshotReady = true;
      portEXIT_CRITICAL(&sensorSnapshotMux);
      measurement.add(kg * 1000.0, lastConversion);
      portENTER_CRITICAL(&sensorSnapshotMux);
      latestFilteredKg = measurement.filtered / 1000.0;
      latestDisplayKg = measurement.display / 1000.0;
      latestWeightStable = measurement.stability.stable(lastConversion);
      latestStableMeanG = measurement.stability.mean;
      latestWeightGeneration = generation;
      latestWeightAt = lastConversion;
      portEXIT_CRITICAL(&sensorSnapshotMux);
    } else if (millis() - lastConversion >= 500) {
      portENTER_CRITICAL(&sensorSnapshotMux);
      latestFeedKg = latestFilteredKg = latestDisplayKg = NAN;
      latestWeightStable = false;
      portEXIT_CRITICAL(&sensorSnapshotMux);
      measurement.reset();
    }
    vTaskDelay(pdMS_TO_TICKS(10));
  }
}

// Temperature I2C and serial output cannot hold up the HX711 task.
void temperatureTask(void*) {
  for (;;) {
    const double ambient = mlx.readAmbientTempC();
    coolingObserveTemperature(ambient);
    const double object = mlx.readObjectTempC();
    portENTER_CRITICAL(&sensorSnapshotMux);
    latestAmbientC = ambient;
    latestObjectC = object;
    const double kg = latestDisplayKg;
    const double rawG = latestFeedKg * 1000.0;
    const double filteredG = latestFilteredKg * 1000.0;
    const bool stable = latestWeightStable && latestWeightAt == latestSensorAt &&
      uint32_t(millis() - latestSensorAt) < weight_measurement::staleMs;
    const double targetG = diagnosticTargetG, finalG = diagnosticFinalG;
    portEXIT_CRITICAL(&sensorSnapshotMux);
    if (weight_measurement::serialDebug) {
      char line[128];
      const int size = snprintf(line, sizeof(line),
        "W raw=%.2f filt=%.2f disp=%.2f stable=%d motor=%d target=%.1f final=%.2f g\n",
        rawG, filteredG, kg * 1000.0, stable, motorIsActive(), targetG, finalG);
      if (size > 0 && size < int(sizeof(line)) && Serial.availableForWrite() >= size)
        Serial.write(reinterpret_cast<const uint8_t*>(line), size);
    }
    Serial.printf("MLX Ambient: %.2f C | Object: %.2f C | Feed: %.2f kg\n", ambient, object, kg);
    if (!isfinite(kg)) Serial.println("HX711 weight unavailable: missing conversion, saturation, or scale setup required.");
    vTaskDelay(pdMS_TO_TICKS(1000));
  }
}

ScaleBatchResult settledWeightBatch(double& grams, unsigned long dispensingStarted,
                                   unsigned long timeLimit) {
  const uint32_t started = millis();
  // The HX711-owning task resets its pipeline on this generation and reports
  // stability only after observing every conversion from the new window.
  const uint32_t wantedGeneration = weightResetGeneration.fetch_add(1) + 1;
  while (uint32_t(millis() - started) < weight_measurement::collectionTimeoutMs) {
    if (motorStopRequested.load()) return ScaleBatchResult::unavailable;
    if (portion::deadlineReached(millis(), dispensingStarted, timeLimit)) {
      Serial.println("Scale sampling stopped: portion time limit reached.");
      return ScaleBatchResult::unavailable;
    }
    portENTER_CRITICAL(&sensorSnapshotMux);
    const double kg = latestFeedKg;
    const uint32_t at = latestSensorAt;
    const bool ready = sensorSnapshotReady;
    const bool stable = latestWeightStable;
    const double mean = latestStableMeanG;
    const uint32_t generation = latestWeightGeneration;
    const uint32_t weightAt = latestWeightAt;
    portEXIT_CRITICAL(&sensorSnapshotMux);
    if (!ready || !isfinite(kg) || uint32_t(millis() - at) >= 750) {
      Serial.println("Portion blocked: missing, invalid or stale HX711 sample.");
      return ScaleBatchResult::unavailable;
    }
    if (generation == wantedGeneration && weightAt == at && stable && isfinite(mean)) {
      grams = mean;
      return ScaleBatchResult::stable;
    }
    delay(20);
  }
  Serial.println("Scale batch unstable: no full stable window within 4 seconds.");
  return ScaleBatchResult::unstable;
}

// Retry one unstable batch with the motor disabled. Invalid, stale or missing
// sensor samples remain immediate faults; never energize during the retry.
bool settledWeight(double& grams, unsigned long dispensingStarted = 0,
                   unsigned long timeLimit = 0) {
  const auto first = settledWeightBatch(grams, dispensingStarted, timeLimit);
  if (first == ScaleBatchResult::stable) return true;
  if (first != ScaleBatchResult::unstable || motorStopRequested.load()) return false;
  Serial.println("Scale unstable; motor off, waiting 500 ms before one fresh retry.");
  const unsigned long waitStarted = millis();
  while (millis() - waitStarted < 500) {
    if (motorStopRequested.load() ||
        (timeLimit && millis() - dispensingStarted >= timeLimit)) return false;
    delay(10);
  }
  if (timeLimit && millis() - dispensingStarted >= timeLimit) return false;
  const auto retry = settledWeightBatch(grams, dispensingStarted, timeLimit);
  if (retry == ScaleBatchResult::stable) {
    Serial.println("Scale retry stable; proceeding with fresh measurement.");
    return true;
  }
  Serial.println("Scale retry failed; feeding remains stopped.");
  return false;
}

String dispensePortion(double targetG) {
  stopMotor();
  motorCutoffFault.store(0);
  const uint32_t duration = portion::dispenseDurationMs(targetG);
  const uint32_t requestedAt = millis();
  bool success = false;
  const char* reason = nullptr;
  uint32_t actualMotorMs = 0;
  portENTER_CRITICAL(&sensorSnapshotMux);
  diagnosticTargetG = targetG;
  diagnosticFinalG = NAN;
  portEXIT_CRITICAL(&sensorSnapshotMux);

  if (!duration) reason = "invalid amount";
  else if (motorStopRequested.load()) reason = "emergency stop";
  else if (!feedingEnabled.load()) reason = "feeding disabled";
  if (!reason) {
    Serial.printf("Feeder 1 timed dispense: %.0f g => %lu ms at %.3f g/s; actual grams are unmeasured.\n",
      targetG, (unsigned long)duration, portion::dispenseGramsPerSecond);
    if (!startMotorWindow(MOTOR_SPEED, duration, requestedAt, duration + 1000,
                          NAN, targetG, false, true)) {
      reason = motorFaultReason();
      if (!reason) reason = "motor start rejected";
    } else {
      const uint32_t motorOnAt = motorStartedAt;
      uint32_t ownerPreviousAt = motorOnAt;
      while (motorIsActive()) {
        const uint32_t now = millis();
        recordCloudMaximum(maxOwnerGapMs, uint32_t(now - ownerPreviousAt));
        ownerPreviousAt = now;
        if (motorStopRequested.load()) { reason = "emergency stop"; break; }
        if (portion::deadlineReached(millis(), motorOnAt, duration)) break;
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
      if (!reason) {
        success = true;
        reason = "time-based dispense complete";
      }
    }
  }

  stopMotor();
  if (motorStopRequested.load()) { success = false; reason = "emergency stop"; }
  Serial.printf("Portion result: %s; requested %.0f g, planned %lu ms, motor ON %lu ms; actual weight unknown.\n",
    reason ? reason : "unknown", targetG, (unsigned long)duration,
    (unsigned long)actualMotorMs);
  Serial.printf("Timing operations: max HX711 read=%lu ms, TLS mutex wait=%lu ms, network lock held=%lu ms. Driver OFF.\n",
    (unsigned long)maxHxReadMs.load(), (unsigned long)maxCloudWaitMs.load(),
    (unsigned long)maxCloudHeldMs.load());
  Serial.printf("Timing contention: max motor-owner loop gap=%lu ms, sensor snapshot lock/copy=%lu us (since boot).\n",
    (unsigned long)maxOwnerGapMs.load(), (unsigned long)maxSnapshotUs.load());
  Serial.println("Driver OFF.");
  JsonDocument result;
  result["status"] = success ? "done" : "failed";
  result["result_reason"] = reason;
  result["dispensed_grams"] = nullptr;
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
pinMode(MOTOR_REN, OUTPUT);
pinMode(MOTOR_LEN, OUTPUT);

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
digitalWrite(MOTOR_REN, LOW);
digitalWrite(MOTOR_LEN, LOW);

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

  SPI.begin();
  mfrc522.PCD_Init();
  Serial.println("RFID ready");

  Wire.begin(MLX_SDA, MLX_SCL);
  if (!mlx.begin()) {
    Serial.println("MLX90614 not found.");
  } else {
    Serial.println("MLX90614 ready");
  }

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
  Serial.println("Scale persistence v1. Commands: scale status | scale tare-empty | scale calibrate <grams>");

  if (xTaskCreatePinnedToCore(weightTask, "weight", 4096, nullptr,
                              1, nullptr, 1) != pdPASS) {
    Serial.println("Weight task failed; restarting.");
    ESP.restart();
    return;
  }

  if (xTaskCreatePinnedToCore(temperatureTask, "temperature", 4096, nullptr,
                              1, nullptr, 0) != pdPASS) {
    stopMotor();
    Serial.println("Temperature task failed; restarting.");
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
      digitalWrite(MOTOR_REN, LOW);
      digitalWrite(MOTOR_LEN, LOW);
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

void serviceRfid() {
  String uid = readUid();
  if (uid.length() > 0) {
    unsigned long now = millis();

    if (uid != lastUid || (now - lastUidAt) > uidCooldownMs) {
      Serial.print("RFID UID: ");
      Serial.println(uid);

      postRfidScan(uid);

      lastUid = uid;
      lastUidAt = now;
    }
  }
}

void loop() {
  wifiFallback.tick();
  serviceFeederCommands();
  serviceRfid();
  delay(10);
}
