#pragma once
#include <WiFi.h>
#include <WebServer.h>
#include <Preferences.h>
#include <ArduinoJson.h>

bool scheduleLocalJog(uint32_t jogMs);
extern std::atomic<bool> motorStopRequested;
void requestLocalJogStop();

// One atomic NVS value keeps the previous profile intact until a new one works.
class WifiProvisioning {
 public:
  bool load(String& ssid, String& password) {
    Preferences store;
    if (!store.begin("wifi", true)) return false;
    String profile = store.getString("profile", "");
    store.end();
    JsonDocument doc;
    if (deserializeJson(doc, profile)) return false;
    ssid = doc["ssid"] | "";
    password = doc["password"] | "";
    return ssid.length() > 0;
  }

  // Press BOOT after power-on, never while resetting: GPIO0 is a boot strap.
  // Call only after motor outputs have been disabled, before cloud tasks start.
  void checkBootButton(int feeder, const char* apPassword) {
    pinMode(0, INPUT_PULLUP);
    unsigned long start = millis(), pressedAt = 0;
    Serial.println("Within 8 seconds, hold BOOT for 2 seconds for WiFi setup.");
    while (millis() - start < 8000UL) {
      if (digitalRead(0) == LOW) {
        if (!pressedAt) pressedAt = millis();
        if (millis() - pressedAt >= 2000UL) {
          while (digitalRead(0) == LOW) delay(10);
          portal(feeder, apPassword);
          return;
        }
      } else pressedAt = 0;
      delay(10);
    }
  }

  void portal(int feeder, const char* apPassword) {
    const size_t passwordLength = strlen(apPassword);
    if (passwordLength < 8 || passwordLength > 63 ||
        strncmp(apPassword, "YOUR_", 5) == 0) {
      Serial.println("WiFi setup unavailable: configure a private setup password.");
      return;
    }
    String apName = "SwineSense-Feeder-" + String(feeder);
    WiFi.mode(WIFI_AP_STA);
    if (!WiFi.softAP(apName.c_str(), apPassword)) {
      Serial.println("Could not start setup network.");
      ESP.restart();
      return;
    }
    WebServer server(80);
    server.on("/info", HTTP_GET, [&server, feeder]() {
      server.send(200, "application/json", String("{\"feeder\":") + feeder + ",\"protocol\":1}");
    });
    server.on("/", HTTP_GET, [&server, feeder]() {
      if (feeder != 1) { server.send(404, "text/plain", "Not found"); return; }
      server.send(200, "text/html", "<!doctype html><html><head><meta name='viewport' content='width=device-width,initial-scale=1'>"
        "<title>Feeder 1 motor jog</title><style>body{font:16px sans-serif;max-width:30rem;margin:2rem auto;padding:0 1rem}"
        "input,button{font:inherit;padding:.7rem;margin:.4rem 0;width:100%}.stop{background:#b42318;color:white}</style></head><body>"
        "<h1>Feeder 1 motor test</h1><p>Jog duration (0.25–60 seconds). No scale required. The motor must be idle with emergency stop cleared.</p>"
        "<form method='post' action='/jog'><label>Seconds <input name='seconds' type='number' min='0.25' max='60' step='0.25' value='3' required></label>"
        "<button type='submit'>Run motor jog</button></form><form method='post' action='/jog-stop'>"
        "<button class='stop' type='submit'>Stop motor</button></form></body></html>");
    });
    server.on("/jog", HTTP_POST, [&server, feeder]() {
      if (feeder != 1) { server.send(404, "text/plain", "Not found"); return; }
      const String raw = server.arg("seconds");
      char* end = nullptr;
      const double seconds = strtod(raw.c_str(), &end);
      if (raw.length() == 0 || end == raw.c_str() || *end != '\0' || !isfinite(seconds) ||
          seconds < 0.25 || seconds > 60) {
        server.send(400, "text/plain", "Duration must be 0.25 to 60 seconds.");
        return;
      }
      if (!scheduleLocalJog(static_cast<uint32_t>(seconds * 1000.0 + 0.5))) {
        server.send(409, "text/plain", "Jog unavailable. Clear emergency stop with resume, resolve pending results, and ensure the motor is idle. Send status in Serial Monitor for details.");
        return;
      }
      server.send(202, "text/plain", "Jog started. Return to the page to stop it early.");
    });
    server.on("/jog-stop", HTTP_POST, [&server, feeder]() {
      if (feeder != 1) { server.send(404, "text/plain", "Not found"); return; }
      requestLocalJogStop();
      server.send(200, "text/plain", "Stop requested if a jog is running.");
    });
    server.on("/wifi", HTTP_POST, [&server]() {
      String ssid = server.arg("ssid");
      String password = server.arg("password");
      if (!ssid.length() || ssid.length() > 32 || password.length() < 8 || password.length() > 63) {
        server.send(400, "text/plain", "Invalid network name or password.");
        return;
      }
      WiFi.disconnect();
      WiFi.begin(ssid.c_str(), password.c_str());
      unsigned long started = millis();
      while (WiFi.status() != WL_CONNECTED && millis() - started < 20000UL) delay(50);
      if (WiFi.status() != WL_CONNECTED) {
        WiFi.disconnect();
        server.send(422, "text/plain", "Could not connect. Check the network name, password and 2.4 GHz signal.");
        return;
      }
      JsonDocument profile;
      profile["ssid"] = ssid;
      profile["password"] = password;
      String encoded;
      serializeJson(profile, encoded);
      Preferences store;
      if (!store.begin("wifi", false)) {
        server.send(500, "text/plain", "Could not open device storage.");
        return;
      }
      size_t written = store.putString("profile", encoded);
      store.end();
      if (written != encoded.length()) {
        server.send(500, "text/plain", "Could not save network settings.");
        return;
      }
      server.send(200, "application/json", "{\"saved\":true}");
      delay(1000);
      ESP.restart();
    });
    server.begin();
    Serial.printf("WiFi setup active: %s at 192.168.4.1 (5 minutes).\n", apName.c_str());
    unsigned long started = millis();
    while (millis() - started < 300000UL) {
      server.handleClient();
      delay(10);
    }
    server.stop();
    ESP.restart();
  }
};
