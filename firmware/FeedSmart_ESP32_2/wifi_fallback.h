#pragma once
#include <WiFi.h>
#include <cstring>

// Kept in each sketch folder so Arduino IDE can build it independently.
class WifiFallback {
 public:
  bool configured(const char* ssid) const {
    return ssid && ssid[0] && strncmp(ssid, "YOUR_", 5) != 0;
  }
  bool available(const char* primary, const char* hotspot) const {
    return configured(primary) || configured(hotspot);
  }
  void begin(const char* primary, const char* password,
             const char* hotspot, const char* hotspotPassword) {
    primary_ = primary; password_ = password;
    hotspot_ = hotspot; hotspotPassword_ = hotspotPassword;
    WiFi.mode(WIFI_STA);
    WiFi.setAutoReconnect(false);
    active_ = true;
    attempt(true);
  }
  void tick() {
    if (!active_) return;
    if (WiFi.status() == WL_CONNECTED) {
      if (!connected_) Serial.printf("WiFi connected: %s\n", profile());
      connected_ = true;
      return;
    }
    if (connected_) {
      connected_ = false;
      attempt(true); // Prefer the hotspot at the start of each connection cycle.
    } else if (millis() - started_ >= 15000UL) {
      attempt(!usingHotspot_);
    }
  }
  const char* profile() const { return usingHotspot_ ? "phone hotspot" : "regular WiFi"; }
  bool clockSyncTimedOut() const { return millis() - started_ >= 30000UL; }
  bool tryAlternate() {
    if (!configured(primary_) || !configured(hotspot_)) return false;
    connected_ = false;
    attempt(!usingHotspot_);
    return true;
  }
 private:
  void attempt(bool hotspot) {
    if (!available(primary_, hotspot_)) return;
    usingHotspot_ = hotspot ? configured(hotspot_) : !configured(primary_);
    WiFi.disconnect();
    WiFi.begin(usingHotspot_ ? hotspot_ : primary_,
               usingHotspot_ ? hotspotPassword_ : password_);
    started_ = millis();
    Serial.printf("WiFi trying: %s\n", profile());
  }
  const char *primary_ = "", *password_ = "", *hotspot_ = "", *hotspotPassword_ = "";
  unsigned long started_ = 0;
  bool active_ = false, connected_ = false, usingHotspot_ = false;
};
