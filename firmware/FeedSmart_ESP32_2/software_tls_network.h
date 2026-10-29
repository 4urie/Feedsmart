#pragma once

#include <WiFi.h>
#include <ESP_SSLClient.h>
#include <time.h>

// ESP_SSLClient 3.1.3 polls available() in a tight TLS handshake loop.
// Yield a full scheduler tick so the idle task can run while waiting for data.
class CooperativeTlsTransport : public WiFiClient {
 public:
  int available() override {
    int count = WiFiClient::available();
    if (count <= 0) vTaskDelay(1);
    return count;
  }
};

// HTTPClient in Arduino ESP32 3.x expects NetworkClient. This adapter forwards
// its I/O to BearSSL, which uses software AES and verifies the configured CA.
class SoftwareTlsNetworkClient : public NetworkClient {
 public:
  explicit SoftwareTlsNetworkClient(const char* rootCA) {
    tls_.setClient(&transport_);
    tls_.setCACert(rootCA);
    tls_.setX509Time(static_cast<uint32_t>(time(nullptr)));
    tls_.setSSLVersion(BR_TLS12, BR_TLS12);
    tls_.setBufferSizes(16384, 4096);
    tls_.setTimeout(20);
  }

  int connect(const char* host, uint16_t port) override {
    return connect(host, port, 20000);
  }
  int connect(const char* host, uint16_t port, int32_t timeout) override {
    // ESP32 Arduino's random() uses esp_random unless randomSeed() changed it.
    // BearSSL obtains its entropy from random(), so restore the hardware RNG.
    useRealRandomGenerator(true);
    return tls_.connect(host, port, timeout) == 1 && tls_.isSecure() ? 1 : 0;
  }
  // HTTPS must use a hostname so BearSSL can verify it against the certificate.
  int connect(IPAddress, uint16_t) override { return 0; }
  int connect(IPAddress, uint16_t, int32_t) override { return 0; }

  size_t write(uint8_t byte) override { return tls_.write(byte); }
  size_t write(const uint8_t* data, size_t size) override { return tls_.write(data, size); }
  int available() override { return tls_.available(); }
  int read() override { return tls_.read(); }
  int read(uint8_t* buffer, size_t size) override { return tls_.read(buffer, size); }
  int peek() override { return tls_.peek(); }
  uint8_t connected() override { return tls_.connected(); }
  void stop() override { tls_.stop(); }
  int fd() const override { return transport_.fd(); }

  // NetworkClient's implementation stops on a temporary -1 read. BearSSL can
  // return -1 before the next TLS record arrives, so wait within the timeout.
  size_t readBytes(char* buffer, size_t length) override {
    size_t received = 0;
    unsigned long lastData = millis();
    while (received < length) {
      int ready = tls_.available();
      if (ready > 0) {
        int count = tls_.read(reinterpret_cast<uint8_t*>(buffer) + received,
                              length - received);
        if (count > 0) {
          received += static_cast<size_t>(count);
          lastData = millis();
          continue;
        }
      }
      if (!tls_.connected() || millis() - lastData >= getTimeout()) break;
      delay(1);
    }
    return received;
  }
  size_t readBytes(uint8_t* buffer, size_t length) override {
    return readBytes(reinterpret_cast<char*>(buffer), length);
  }

 private:
  CooperativeTlsTransport transport_;
  ESP_SSLClient tls_;
};

inline bool softwareTlsAesSelfTest() {
  static const unsigned char expected[16] = {
    0x66,0xe9,0x4b,0xd4,0xef,0x8a,0x2c,0x3b,
    0x88,0x4c,0xfa,0x59,0xca,0x34,0x2b,0x2e
  };
  const unsigned char key[16] = {}, iv[12] = {};
  unsigned char result[16] = {};
  br_aes_ct_ctr_keys context;
  br_aes_ct_ctr_init(&context, key, sizeof(key));
  br_aes_ct_ctr_run(&context, iv, 0, result, sizeof(result));
  return memcmp(result, expected, sizeof(expected)) == 0;
}
