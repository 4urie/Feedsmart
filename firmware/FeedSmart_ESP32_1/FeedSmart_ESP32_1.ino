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
const char* firmwareVersion = "feedsmart-weight-1.0";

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

const unsigned long sensorSampleInterval = 100;
portMUX_TYPE sensorSnapshotMux = portMUX_INITIALIZER_UNLOCKED;
double latestAmbientC = NAN;
double latestObjectC = NAN;
double latestFeedKg = NAN;
unsigned long latestSensorAt = 0;
bool sensorSnapshotReady = false;
bool scaleTared = false;
Preferences portionPrefs;
String pendingPortionId;
String pendingPortionResult;

unsigned long lastPoll = 0;
const unsigned long pollInterval = 2000;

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

// TEMP: 3-second motor test at boot. Call from setup() to debug wiring,
// remove when the motor works.
void testMotor() {
  Serial.println("Motor test start");
  digitalWrite(MOTOR_REN, HIGH);
  digitalWrite(MOTOR_LEN, HIGH);
  analogWrite(MOTOR_RPWM, 0);
  analogWrite(MOTOR_LPWM, MOTOR_SPEED);
  delay(3000);
  analogWrite(MOTOR_LPWM, 0);
  digitalWrite(MOTOR_REN, LOW);
  digitalWrite(MOTOR_LEN, LOW);
  Serial.println("Motor test end");
}

void stopMotor() {
  analogWrite(MOTOR_RPWM, 0);
  analogWrite(MOTOR_LPWM, 0);
  digitalWrite(MOTOR_REN, LOW);
  digitalWrite(MOTOR_LEN, LOW);
}

void performFeed(float durationSeconds) {

  // Safety limit
  if (durationSeconds <= 0 ||
      durationSeconds > MAX_FEED_SECONDS) {
    Serial.println("Invalid feed duration");
    stopMotor();
    return;
  }

  Serial.println("Performing feed");

  // Enable the driver
  digitalWrite(MOTOR_REN, HIGH);
  digitalWrite(MOTOR_LEN, HIGH);

  // Reverse direction
  analogWrite(MOTOR_RPWM, 0);
  analogWrite(MOTOR_LPWM, MOTOR_SPEED);

  delay((unsigned long)(durationSeconds * 1000));

  // Stop the motor
  stopMotor();

  Serial.println("Feed complete");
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
                ",\"online\":true}";

  int code = http.POST(body);

  Serial.print("HEARTBEAT code: ");
  Serial.println(code);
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

// Owns MLX/HX711 reads after setup; never waits for cloud or motor operations.
void temperatureWeightTask(void*) {
  for (;;) {
    const unsigned long started = millis();
    const double ambientC = mlx.readAmbientTempC();
    const double objectC = mlx.readObjectTempC();
    // Wait for the next conversion instead of publishing NAN between samples.
    // Only this task reads the HX711 after setup; cloud locks are never involved.
    const bool weightReady = scale.wait_ready_timeout(500, 1);
    const double feedKg = weightReady ? scale.get_units(1) / 1000.0 : NAN;
    // Preserve signed readings for detecting scale shifts during dispensing.

    portENTER_CRITICAL(&sensorSnapshotMux);
    latestAmbientC = ambientC;
    latestObjectC = objectC;
    latestFeedKg = feedKg;
    latestSensorAt = millis();
    sensorSnapshotReady = true;
    portEXIT_CRITICAL(&sensorSnapshotMux);

    static unsigned long lastPrint = 0;
    if (millis() - lastPrint >= 1000) {
      lastPrint = millis();
      Serial.printf("MLX Ambient: %.2f C | Object: %.2f C | Feed: %.2f kg\n",
                  ambientC, objectC, feedKg);
      if (!weightReady) {
        Serial.printf("HX711: no conversion within 500 ms; DOUT GPIO%d=%d, SCK GPIO%d=%d, startup tare=%s. Check power, common ground and wiring.\n",
                      HX711_DOUT, digitalRead(HX711_DOUT), HX711_SCK,
                      digitalRead(HX711_SCK), scaleTared ? "OK" : "FAILED");
      }
    }
    const unsigned long elapsed = millis() - started;
    vTaskDelay(pdMS_TO_TICKS(elapsed < sensorSampleInterval
                             ? sensorSampleInterval - elapsed : 1));
  }
}

void upsertCurrent(double ambientC, double objectC, double feedKg) {
  if (WiFi.status() != WL_CONNECTED) return;

  String url = String(supabaseUrl) +
  "/rest/v1/sensor_current?on_conflict=device_id";

  CloudRequestGuard networkGuard;
  if (!networkGuard) return;
  const double waterLevel = coolingLatestWaterLevel();
  WiFiClientSecure tls;
  HTTPClient http;
  if (!beginCloudHttp(http, tls, url)) return;
  http.addHeader("apikey", supabaseAnonKey);
  http.addHeader("Authorization", String("Bearer ") + supabaseAnonKey);
  http.addHeader("Content-Type", "application/json");
 http.addHeader("Prefer", "resolution=merge-duplicates,return=minimal");

  String body = String("{\"device_id\":\"") + deviceId +
                "\",\"ambient_c\":" + String(ambientC, 2) +
                ",\"object_c\":" + String(objectC, 2);
  if (!isnan(feedKg)) body += ",\"feed_weight_kg\":" + String(feedKg, 2);
  body += ",\"water_level\":" + (isnan(waterLevel) ? String("null") : String(waterLevel, 2));
  body += ",\"updated_at\":\"" + isoNow() + "\"}";

  int code = http.POST(body);

  Serial.print("CURRENT UPSERT code: ");
  Serial.println(code);

  String response = http.getString();
Serial.print("CURRENT UPSERT response: ");
Serial.println(response);

  http.end();
}

void postHistory(double ambientC, double objectC, double feedKg) {
  if (WiFi.status() != WL_CONNECTED) return;

  String url = String(supabaseUrl) + "/rest/v1/sensor_readings";

  CloudRequestGuard networkGuard;
  if (!networkGuard) return;
  WiFiClientSecure tls;
  HTTPClient http;
  if (!beginCloudHttp(http, tls, url)) return;
  http.addHeader("apikey", supabaseAnonKey);
  http.addHeader("Authorization", String("Bearer ") + supabaseAnonKey);
  http.addHeader("Content-Type", "application/json");

  String body = String("{\"device_id\":\"") + deviceId +
                "\",\"ambient_c\":" + String(ambientC, 2) +
                ",\"object_c\":" + String(objectC, 2) +
                (isnan(feedKg) ? String("") : ",\"feed_weight_kg\":" + String(feedKg, 2)) +
                ",\"created_at\":\"" + isoNow() + "\"}";

  int code = http.POST(body);

  Serial.print("HISTORY POST code: ");
  Serial.println(code);

  http.end();
}

bool settledWeight(double& grams) {
  const unsigned long started = millis();
  // Begin with the next conversion, not a snapshot from before settling.
  portENTER_CRITICAL(&sensorSnapshotMux);
  unsigned long previous = latestSensorAt;
  portEXIT_CRITICAL(&sensorSnapshotMux);
  const unsigned long sampleWindowMs = 4000;
  double sum = 0, low = INFINITY, high = -INFINITY;
  int count = 0;
  while (millis() - started < sampleWindowMs && count < 5) {
    portENTER_CRITICAL(&sensorSnapshotMux);
    const double kg = latestFeedKg;
    const unsigned long at = latestSensorAt;
    const bool ready = sensorSnapshotReady;
    portEXIT_CRITICAL(&sensorSnapshotMux);
    if (ready && at != previous && millis() - at < 750 && isfinite(kg)) {
      previous = at;
      const double value = kg * 1000;
      sum += value;
      low = fmin(low, value);
      high = fmax(high, value);
      ++count;
    }
    delay(20);
  }
  if (count != 5) {
    Serial.printf("Portion blocked: only %d/5 fresh weight samples in %lu ms.\n", count, sampleWindowMs);
    return false;
  }
  if (high - low > 20) {
    Serial.printf("Portion blocked: weight spread %.1f g exceeds 20 g; check vibration and platform stability.\n", high - low);
    return false;
  }
  grams = sum / count;
  return true;
}

String dispensePortion(double targetG) {
  stopMotor();
  double startG = NAN, currentG = NAN;
  const unsigned long started = millis();
  unsigned long lastProgress = started;
  double progressG = 0;
  const char* reason = nullptr;
  if (!scaleTared) reason = "startup tare failed; restart with empty hopper";
  else if (!settledWeight(startG)) reason = "scale unavailable or unstable";
  if (!reason) reason = portion::validate(startG, targetG);
  currentG = startG;
  // Baseline collection is not time spent attempting to dispense food.
  lastProgress = millis();
  if (!reason) {
    Serial.printf("Portion ready: hopper %.1f g, requested %.1f g.\n", startG, targetG);
  } else {
    Serial.printf("Portion blocked: %s; hopper %.1f g, requested %.1f g.\n",
                  reason, startG, targetG);
  }
  bool success = false;
  while (!reason) {
    const double delivered = startG - currentG;
    reason = portion::fault(startG, currentG, millis() - started,
                             millis() - lastProgress);
    if (reason) break;
    if (delivered >= targetG - portion::toleranceG) {
      success = delivered <= targetG + portion::toleranceG;
      reason = success ? "target reached" : "amount exceeded tolerance";
      break;
    }
    // Short pulses followed by motor-off settling limit vibration and overshoot.
    Serial.printf("Motor pulse: %lu ms; dispensed %.1f / %.1f g.\n",
                  portion::pulseMs(targetG - delivered), delivered, targetG);
    digitalWrite(MOTOR_REN, HIGH);
    digitalWrite(MOTOR_LEN, HIGH);
    analogWrite(MOTOR_LPWM, MOTOR_SPEED);
    const unsigned long pulseAt = millis();
    while (millis() - pulseAt < portion::pulseMs(targetG - delivered) &&
           millis() - started < portion::maxRunMs) delay(5);
    stopMotor();
    delay(400);
    if (!settledWeight(currentG)) {
      currentG = NAN;
      reason = "scale unavailable or unstable";
      break;
    }
    if (startG - currentG > progressG + 5) {
      progressG = startG - currentG;
      lastProgress = millis();
    }
  }
  stopMotor();
  JsonDocument result;
  result["status"] = success ? "done" : "failed";
  result["result_reason"] = reason;
  if (isfinite(startG) && isfinite(currentG))
    result["dispensed_grams"] = fmax(0.0, startG - currentG);
  result["actual_duration_seconds"] = (millis() - started) / 1000.0;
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
  }
}

void setup() {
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
  if (xTaskCreate(waterSensorTask, "water-sensor", 4096, nullptr, 2, nullptr) != pdPASS) {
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
  if (scale.wait_ready_timeout(1000)) {
    Serial.println("Taring load cell: keep the weighing platform empty at startup.");
    scale.tare();
    scaleTared = true;
    Serial.println("HX711 startup tare complete.");
  } else {
    Serial.println("HX711 not found; feed weight unavailable.");
  }

  if (xTaskCreate(temperatureWeightTask, "temp-weight", 4096, nullptr,
                  1, nullptr) != pdPASS) {
    Serial.println("Temperature/weight task failed; restarting.");
    ESP.restart();
    return;
  }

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
  Serial.println("Ready");
}

void loop() {
  wifiFallback.tick();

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

  if (millis() - lastCurrentAt >= currentInterval) {
    lastCurrentAt = millis();

    portENTER_CRITICAL(&sensorSnapshotMux);
    const double ambientC = latestAmbientC;
    const double objectC = latestObjectC;
    const double feedKg = isnan(latestFeedKg) ? NAN : fmax(0.0, latestFeedKg);
    const unsigned long sampledAt = latestSensorAt;
    const bool sampleReady = sensorSnapshotReady;
    portEXIT_CRITICAL(&sensorSnapshotMux);

    if (!sampleReady || millis() - sampledAt > 1000) {
      Serial.println("Temperature/weight sample unavailable or stale.");
      return;
    }

    if (isnan(ambientC) || isnan(objectC)) {
      Serial.println("MLX90614 temperature read invalid; check sensor power and I2C wiring.");
      return;
    }

    upsertCurrent(ambientC, objectC, feedKg);

    bool tempChanged = isnan(lastAmbient) || isnan(lastObject) ||
                       fabs(ambientC - lastAmbient) >= minTempDelta ||
                       fabs(objectC - lastObject) >= minTempDelta;

    bool feedChanged = !isnan(feedKg) && (isnan(lastFeedKg) ||
                       fabs(feedKg - lastFeedKg) >= minFeedDeltaKg);

    bool timePassed = (millis() - lastTempHistoryAt) >= historyInterval;

    if (tempChanged || feedChanged || timePassed) {
      postHistory(ambientC, objectC, feedKg);

      lastAmbient = ambientC;
      lastObject = objectC;
      lastFeedKg = feedKg;
      lastTempHistoryAt = millis();

      Serial.println("History saved");
    } else {
      Serial.println("History skipped");
    }
  }

  if (millis() - lastPoll < pollInterval) {
    delay(50);
    return;
  }

  lastPoll = millis();

  // No point polling the command queue while offline
  if (WiFi.status() != WL_CONNECTED) {
    delay(100);
    return;
  }

  if (pendingPortionId.length()) {
    flushPortionResult();
    return;
  }

  String url = String(supabaseUrl) + "/rest/v1/feed_commands?"
               + "device_id=eq." + deviceId
               + "&status=eq.pending&order=created_at.asc&limit=1";

  CloudRequestGuard networkGuard;
  if (!networkGuard) return;
  WiFiClientSecure tls;
  HTTPClient http;
  if (!beginCloudHttp(http, tls, url)) return;
  http.addHeader("apikey", supabaseAnonKey);
  http.addHeader("Authorization", String("Bearer ") + supabaseAnonKey);
  http.addHeader("Accept", "application/json");

  int code = http.GET();

  if (code == 200) {
    String payload = http.getString();
    http.end(); // Release TLS buffers before claim/feeding requests.
    tls.stop();
    networkGuard.release(); // Let a waiting cooling exchange run before claim.

    if (payload.length() > 3) {
      DynamicJsonDocument doc(1024);
      auto err = deserializeJson(doc, payload);

      if (!err && doc.is<JsonArray>() && doc.size() > 0) {
        JsonObject obj = doc[0];

        const int64_t id = obj["id"] | int64_t(0);
        const char* action = obj["action"] | "";
        const double grams = obj["grams"] | 0.0;
        const char* assigned = obj["feeder_id"] | "";
        if (id <= 0 || strcmp(action, "feed") != 0) return;
        const String idString = String((long long)id);
        const String updateUrl = String(supabaseUrl) +
          "/rest/v1/feed_commands?id=eq." + idString +
          "&device_id=eq.esp32_1&status=eq.pending";
        if (!networkGuard.acquire()) return;
        HTTPClient claimHttp;
        if (!beginCloudHttp(claimHttp, tls, updateUrl)) return;
        claimHttp.addHeader("apikey", supabaseAnonKey);
        claimHttp.addHeader("Authorization", String("Bearer ") + supabaseAnonKey);
        claimHttp.addHeader("Content-Type", "application/json");
        claimHttp.addHeader("Prefer", "return=representation");
        const int claimCode = claimHttp.sendRequest("PATCH", "{\"status\":\"processing\"}");
        const String claimResponse = claimHttp.getString();
        claimHttp.end();
        tls.stop();
        networkGuard.release();
        JsonDocument claimed;
        if (claimCode != 200 || deserializeJson(claimed, claimResponse) ||
            !claimed.is<JsonArray>() || claimed.size() != 1) return;
        // Persist an abort result before energizing; reboot never repeats a portion.
        pendingPortionId = idString;
        pendingPortionResult = "{\"status\":\"failed\",\"result_reason\":\"controller restarted or storage failure\"}";
        if (portionPrefs.putString("result", pendingPortionResult) == 0 ||
            portionPrefs.putString("id", pendingPortionId) == 0) return;
        if (strcmp(assigned, "feeder1") != 0 && strcmp(assigned, "feeder_1") != 0) {
          pendingPortionResult = "{\"status\":\"failed\",\"result_reason\":\"wrong feeder assignment\"}";
        } else {
          pendingPortionResult = dispensePortion(grams);
        }
        portionPrefs.putString("result", pendingPortionResult);
        flushPortionResult();
      }
    }
  } else {
    Serial.print("GET failed, code=");
    Serial.println(code);
  }

  http.end();
}
