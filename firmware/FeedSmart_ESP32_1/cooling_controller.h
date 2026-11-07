#pragma once
#include <WiFiClientSecure.h>
#include <HTTPClient.h>
#include <ArduinoJson.h>
#include <freertos/queue.h>
#include <esp_system.h>
#include "cooling_logic.h"
#if __has_include("cooling_config.h")
#include "cooling_config.h"
#else
constexpr bool COOLING_HARDWARE_VERIFIED = false;
constexpr char COOLING_DEVICE_TOKEN[] = "";
constexpr char COOLING_ROOT_CA[] = "";
#endif

// Explicit opt-in for installations with only a GPIO13 MOSFET driver.
#ifndef COOLING_MOSFET_ONLY
#define COOLING_MOSFET_ONLY 0
#endif
constexpr bool coolingNeedsInterlock = !COOLING_MOSFET_ONLY;
constexpr bool coolingOutputEnabled = COOLING_MOSFET_ONLY || COOLING_HARDWARE_VERIFIED;

// GPIO35 needs an EXTERNAL pull-down and isolated 3.3 V interlock feedback.
// Feedback is not the cutoff: the independent hardware must interrupt pump power.
constexpr int COOLING_INTERLOCK_PIN = 35;
struct CoolingReport {
  cooling::State state = cooling::State::Off;
  uint64_t seq = 0, ackId = 0;
  bool output = false, ready = false;
  const char* reason = "boot_off";
};
static portMUX_TYPE coolingMux = portMUX_INITIALIZER_UNLOCKED;
static QueueHandle_t coolingQueue = nullptr;
static CoolingReport coolingReport;
static uint32_t coolingCloudAt = 0, coolingWaterAt = 0;
static bool coolingServerEnabled = false, coolingWaterValid = false, coolingCloudSeen = false;
static char coolingBootId[33];

void coolingObserveWater(double level) {
  portENTER_CRITICAL(&coolingMux);
  coolingWaterValid = isfinite(level) && level > 10 && level <= 100;
  coolingWaterAt = millis();
  portEXIT_CRITICAL(&coolingMux);
}

// The only task that can raise GPIO13. No networking, sensor reads, or delays
// from feeder operation are executed here. This is NOT a hardware fail-safe.
void coolingControlTask(void*) {
  cooling::Logic logic;
  uint64_t seq = 0;
  TickType_t next = xTaskGetTickCount();
  for (;;) {
    const uint32_t now = millis();
    cooling::Inputs in;
    portENTER_CRITICAL(&coolingMux);
    in.commissioned = coolingOutputEnabled && coolingServerEnabled;
    in.interlockRequired = coolingNeedsInterlock;
    in.cloudFresh = coolingCloudSeen && uint32_t(now - coolingCloudAt) < 6000;
    in.waterSafe = coolingWaterValid && uint32_t(now - coolingWaterAt) < 15000;
    portEXIT_CRITICAL(&coolingMux);
    in.interlock = coolingNeedsInterlock && COOLING_HARDWARE_VERIFIED &&
                   digitalRead(COOLING_INTERLOCK_PIN) == HIGH;
    in.wifi = WiFi.status() == WL_CONNECTED;
    logic.tick(now, time(nullptr), in);
    cooling::Command command;
    if (xQueueReceive(coolingQueue, &command, 0) == pdTRUE) {
      logic.command(command, now, time(nullptr), in);
    }
    digitalWrite(COOLING_PUMP_PIN, logic.outputOn() ? HIGH : LOW);
    CoolingReport report;
    report.seq = ++seq;
    report.state = logic.state;
    report.ackId = logic.ackId;
    report.output = logic.outputOn();
    report.ready = coolingOutputEnabled && (!coolingNeedsInterlock || in.interlock);
    report.reason = logic.reason;
    portENTER_CRITICAL(&coolingMux);
    coolingReport = report;
    portEXIT_CRITICAL(&coolingMux);
    vTaskDelayUntil(&next, pdMS_TO_TICKS(10));
  }
}

void coolingNetworkTask(void*) {
  bool registered = false;
  uint64_t lastLoggedCommand = 0;
  cooling::State lastLogged = cooling::State::Error;
  for (;;) {
    if (WiFi.status() != WL_CONNECTED || time(nullptr) < 1700000000 ||
        strlen(COOLING_DEVICE_TOKEN) < 64 || strlen(COOLING_ROOT_CA) < 100) {
      vTaskDelay(pdMS_TO_TICKS(500));
      continue;
    }
    CloudRequestGuard networkGuard;
    if (!networkGuard) {
      vTaskDelay(pdMS_TO_TICKS(50));
      continue;
    }
    CoolingReport report;
    portENTER_CRITICAL(&coolingMux);
    report = coolingReport;
    portEXIT_CRITICAL(&coolingMux);
    if (report.state != lastLogged) {
      Serial.printf("Cooling: %s (%s), ack=%llu\n", cooling::name(report.state), report.reason,
                    static_cast<unsigned long long>(report.ackId));
      lastLogged = report.state;
    }
    JsonDocument payload;
    payload["p_token"] = COOLING_DEVICE_TOKEN;
    payload["p_boot_id"] = coolingBootId;
    payload["p_register"] = !registered;
    JsonObject r = payload["p_report"].to<JsonObject>();
    r["seq"] = report.seq;
    r["ack_id"] = report.ackId;
    r["state"] = cooling::name(report.state);
    r["output_on"] = report.output;
    r["hardware_ready"] = report.ready; // Legacy field: output readiness, not proof of a cutoff.
    r["control_mode"] = COOLING_MOSFET_ONLY ? "mosfet_only" : "interlocked";
    r["reason"] = report.reason;
    String body;
    serializeJson(payload, body);
    WiFiClientSecure tls;
    tls.setCACert(COOLING_ROOT_CA);
    tls.setHandshakeTimeout(3);
    HTTPClient http;
    http.setReuse(false);
    http.setConnectTimeout(2500);
    http.setTimeout(2500);
    const String url = String(supabaseUrl) + "/rest/v1/rpc/cooling_exchange";
    int code = -1;
    if (url.startsWith("https://") && http.begin(tls, url)) {
      http.addHeader("apikey", supabaseAnonKey);
      http.addHeader("Authorization", String("Bearer ") + supabaseAnonKey);
      http.addHeader("Content-Type", "application/json");
      code = http.POST(body);
    }
    JsonDocument response;
    if (code == 200 && !deserializeJson(response, http.getString()) && response["commissioned"].is<bool>()) {
      registered = true;
      portENTER_CRITICAL(&coolingMux);
      coolingCloudAt = millis();
      coolingCloudSeen = true;
      coolingServerEnabled = response["commissioned"].as<bool>();
      portEXIT_CRITICAL(&coolingMux);
      JsonObject c = response["command"].as<JsonObject>();
      if (!c.isNull() && strcmp(c["boot_id"] | "", coolingBootId) == 0 &&
          c["id"].is<uint64_t>() && c["expires_epoch"].is<int64_t>()) {
        const char* action = c["action"] | "";
        if (strcmp(action, "start") == 0 || strcmp(action, "stop") == 0) {
          cooling::Command cmd;
          cmd.id = c["id"].as<uint64_t>();
          cmd.start = strcmp(action, "start") == 0;
          cmd.durationMs = c["duration_ms"] | 0U;
          cmd.expiresEpoch = c["expires_epoch"].as<int64_t>();
          if (cmd.id != lastLoggedCommand) {
            Serial.printf("Cooling command: %llu %s\n", static_cast<unsigned long long>(cmd.id), action);
            lastLoggedCommand = cmd.id;
          }
          xQueueOverwrite(coolingQueue, &cmd);
        }
      }
    } else {
      Serial.printf("Cooling exchange failed, HTTP %d; output timeout remains local.\n", code);
      if (code < 0) {
        Serial.printf("Cooling transport: %s; WiFi RSSI=%d, free heap=%u\n",
                      HTTPClient::errorToString(code).c_str(), WiFi.RSSI(), ESP.getFreeHeap());
        char tlsError[160] = {};
        const int tlsCode = tls.lastError(tlsError, sizeof(tlsError));
        Serial.printf("Cooling WiFi status=%d; TLS error=%d (%s)\n",
                      int(WiFi.status()), tlsCode, tlsError);
      } else if (code == 200) {
        Serial.println("Cooling response invalid: expected JSON with boolean commissioned.");
      } else {
        // Print only known messages, never raw responses (which may echo secrets).
        JsonDocument error;
        if (!deserializeJson(error, http.getString())) {
          const char* message = error["message"] | "";
          const char* known[] = {"Invalid controller credential", "Invalid boot ID",
                                 "Invalid controller report", "Register OFF after reboot"};
          bool matched = false;
          for (const char* candidate : known) {
            if (strcmp(message, candidate) == 0) {
              Serial.printf("Cooling RPC: %s\n", candidate);
              matched = true;
              break;
            }
          }
          if (!matched) Serial.println("Cooling RPC rejected: check Supabase API/Postgres logs (response withheld).");
        }
      }
      // Transient transport/server failures may retry within the existing
      // freshness window. Reject bad credentials or invalid responses now.
      if (code == 200 || (code >= 400 && code < 500)) {
        portENTER_CRITICAL(&coolingMux);
        coolingCloudSeen = false;
        portEXIT_CRITICAL(&coolingMux);
      }
    }
    http.end();
    tls.stop();
    networkGuard.release();
    vTaskDelay(pdMS_TO_TICKS(500));
  }
}

void beginCooling() {
  digitalWrite(COOLING_PUMP_PIN, LOW);
  pinMode(COOLING_PUMP_PIN, OUTPUT);
  if (coolingNeedsInterlock) pinMode(COOLING_INTERLOCK_PIN, INPUT);
  snprintf(coolingBootId, sizeof(coolingBootId), "%08lx%08lx%08lx%08lx",
    static_cast<unsigned long>(esp_random()), static_cast<unsigned long>(esp_random()),
    static_cast<unsigned long>(esp_random()), static_cast<unsigned long>(esp_random()));
  coolingQueue = xQueueCreate(1, sizeof(cooling::Command));
  if (!coolingQueue || xTaskCreate(coolingControlTask, "cooling-control", 4096, nullptr, 3, nullptr) != pdPASS ||
      xTaskCreate(coolingNetworkTask, "cooling-network", 16384, nullptr, 1, nullptr) != pdPASS) {
    digitalWrite(COOLING_PUMP_PIN, LOW);
    Serial.println("Cooling task initialization failed; restarting with output OFF.");
    ESP.restart();
  }
  if (COOLING_MOSFET_ONLY) {
    Serial.println("Cooling: MOSFET-only mode, GPIO13; GPIO35 unused. Software limit 20 seconds.");
    Serial.println("Cooling: database enable and fresh water are still required.");
    return;
  }
  Serial.println(COOLING_HARDWARE_VERIFIED ? "Cooling commissioning gate enabled." : "Cooling locked: hardware shutoff not commissioned.");
}
