// ESP32 #2 diagnostics only. Does not modify calibration or send feed commands.
// Dependency: ESP_SSLClient 3.1.3 (BearSSL software TLS implementation).
#include <Arduino.h>
#include <WiFi.h>
#include <ESP_SSLClient.h>
#include <time.h>
#include "../FeedSmart_ESP32_2/config.h"
#include "wrong_ca.h"
// Diagnostic-only selection; production feeders now switch automatically.
constexpr bool USE_HOTSPOT = true;

String projectHost() {
  String host = SUPABASE_URL;
  if (host.startsWith("https://")) host.remove(0, 8);
  int slash = host.indexOf('/');
  if (slash >= 0) host.remove(slash);
  int at = host.lastIndexOf('@');
  if (at >= 0) host = host.substring(at + 1);
  return host;
}

bool softwareAesCheck() {
  static const unsigned char expected[] = {
    0x66, 0xe9, 0x4b, 0xd4, 0xef, 0x8a, 0x2c, 0x3b,
    0x88, 0x4c, 0xfa, 0x59, 0xca, 0x34, 0x2b, 0x2e
  };
  const unsigned char key[16] = {}, iv[12] = {};
  unsigned char result[16] = {};
  br_aes_ct_ctr_keys context;
  br_aes_ct_ctr_init(&context, key, sizeof(key));
  br_aes_ct_ctr_run(&context, iv, 0, result, sizeof(result));
  return memcmp(result, expected, sizeof(result)) == 0;
}

bool verifiedHandshake(const char* host, const char* ca) {
  WiFiClient transport;
  ESP_SSLClient client;
  client.setClient(&transport);
  client.setCACert(ca);
  client.setX509Time(static_cast<uint32_t>(time(nullptr)));
  client.setSSLVersion(BR_TLS12, BR_TLS12);
  client.setBufferSizes(16384, 4096);
  client.setTimeout(20); // seconds
  // Arduino ESP32 defaults to the hardware RNG, but randomSeed() can change it.
  useRealRandomGenerator(true);
  bool connected = client.connect(host, 443, 20000) == 1;
  client.stop();
  return connected;
}

void runSoftwareTlsTest() {
  if (WiFi.status() != WL_CONNECTED || time(nullptr) < 1700000000) {
    Serial.println("Software TLS test: WiFi or time not ready. Wait and retry.");
    return;
  }
  bool aesOk = softwareAesCheck();
  Serial.printf("Software AES known-answer test: %s\n", aesOk ? "PASS" : "FAIL");
  if (!aesOk) return;
  const String host = projectHost();
  Serial.println("Software TLS test: checking project certificate...");
  bool validFirst = verifiedHandshake(host.c_str(), SUPABASE_ROOT_CA);
  Serial.printf("Software TLS trusted CA: %s\n", validFirst ? "VERIFIED" : "FAILED");
  if (!validFirst) {
    Serial.println("Software TLS test finished; no API key or feed command sent.");
    return;
  }
  Serial.println("Software TLS test: checking unrelated CA is rejected...");
  bool untrustedAccepted = verifiedHandshake(host.c_str(), WRONG_TEST_CA);
  Serial.printf("Software TLS unrelated CA: %s\n", untrustedAccepted ? "ACCEPTED (FAIL)" : "REJECTED");
  bool validAgain = verifiedHandshake(host.c_str(), SUPABASE_ROOT_CA);
  Serial.printf("Software TLS trusted CA retry: %s\n", validAgain ? "VERIFIED" : "FAILED");
  if (validAgain && !untrustedAccepted) {
    Serial.println("Software TLS test: PASS. Trusted connection works and unrelated CA was rejected.");
  } else {
    Serial.println("Software TLS test: INCONCLUSIVE or FAIL. Do not use as a workaround yet.");
  }
  Serial.println("Software TLS test finished; no API key or feed command sent.");
}

void setup() {
  // Drive the feeder enable and motor input low throughout this temporary sketch.
  pinMode(25, OUTPUT); digitalWrite(25, LOW);
  pinMode(27, OUTPUT); digitalWrite(27, LOW);
  pinMode(14, OUTPUT); digitalWrite(14, LOW);
  Serial.begin(115200);
  const char* ssid = USE_HOTSPOT ? HOTSPOT_SSID : WIFI_SSID;
  const char* password = USE_HOTSPOT ? HOTSPOT_PASSWORD : WIFI_PASSWORD;
  WiFi.persistent(false);
  WiFi.mode(WIFI_STA);
  WiFi.begin(ssid, password);
  configTime(0, 0, "pool.ntp.org", "time.google.com");
  Serial.println("Software TLS diagnostic ready. Wait for WiFi and clock, then type softtls.");
}

void loop() {
  static String line;
  while (Serial.available()) {
    char c = Serial.read();
    if (c == '\n') {
      line.trim();
      if (line == "softtls") runSoftwareTlsTest();
      else if (line == "status") {
        Serial.printf("WiFi: %s; clock: %s; profile: %s\n",
          WiFi.status() == WL_CONNECTED ? "connected" : "disconnected",
          time(nullptr) >= 1700000000 ? "synchronized" : "waiting",
          USE_HOTSPOT ? "phone hotspot" : "saved WiFi");
      } else Serial.println("Commands: status, softtls");
      line = "";
    } else if (c != '\r') {
      if (line.length() < 48) line += c;
      else line = "";
    }
  }
  delay(1);
}
