#pragma once

#include <WiFi.h>
#include <mbedtls/ssl.h>
#include <mbedtls/net_sockets.h>
#include <mbedtls/ctr_drbg.h>
#include <mbedtls/entropy.h>
#include <mbedtls/x509_crt.h>
#include <mbedtls/error.h>
#include <new>

// Diagnostics only: report metadata, never dump random bytes or credentials.
struct TlsProbeTrace {
  mbedtls_net_context net;
  const char* expectedHost;
  bool helloReported = false;
  bool encrypted = false;
  bool alertReported = false;
  unsigned char header[5] = {};
  unsigned headerBytes = 0;
  unsigned remaining = 0;
  unsigned char recordType = 0;
  unsigned char alert[2] = {};
  unsigned alertBytes = 0;
  unsigned char handshakeHeader[4] = {};
  unsigned handshakeHeaderBytes = 0;
  unsigned handshakeRemaining = 0;
  unsigned char handshakeType = 0;
  unsigned char handshakePrefix[80] = {};
  unsigned handshakePrefixBytes = 0;
  bool cipherReported = false;
  bool curveReported = false;
};

struct TlsProbeContext {
  mbedtls_ssl_context ssl;
  mbedtls_ssl_config config;
  mbedtls_ctr_drbg_context rng;
  mbedtls_entropy_context entropy;
  mbedtls_x509_crt ca;
  TlsProbeTrace trace;
};

inline int tlsProbeSend(void* context, const unsigned char* data, size_t length) {
  auto* trace = static_cast<TlsProbeTrace*>(context);
  if (!trace->helloReported && length >= 6 && data[0] == 22 && data[5] == 1) {
    const size_t hostLength = strlen(trace->expectedHost);
    bool present = false;
    for (size_t i = 0; hostLength && i + hostLength <= length; ++i) {
      if (memcmp(data + i, trace->expectedHost, hostLength) == 0) {
        present = true;
        break;
      }
    }
    Serial.printf("TLS probe first ClientHello write: %u bytes; hostname %s\n",
      static_cast<unsigned>(length), present ? "present" : "not found (may be fragmented)");
    // A TLS 1.2 ClientHello starts with record, handshake, version, random,
    // then session ID and the offered cipher suites. Never print random bytes.
    size_t index = 5 + 4 + 2 + 32;
    if (index < length) {
      index += 1 + data[index];
      if (index + 2 <= length) {
        const size_t cipherBytes = (static_cast<size_t>(data[index]) << 8) | data[index + 1];
        index += 2;
        if (index + cipherBytes <= length) {
          bool ecdsaGcm = false;
          bool rsaGcm = false;
          for (size_t i = 0; i + 1 < cipherBytes; i += 2) {
            unsigned cipher = (static_cast<unsigned>(data[index + i]) << 8) | data[index + i + 1];
            ecdsaGcm = ecdsaGcm || cipher == 0xc02b;
            rsaGcm = rsaGcm || cipher == 0xc02f;
          }
          Serial.printf("TLS probe offered AES-128-GCM: ECDSA %s; RSA %s\n",
            ecdsaGcm ? "yes" : "no", rsaGcm ? "yes" : "no");
        }
      }
    }
    trace->helloReported = true;
  }
  return mbedtls_net_send(&trace->net, data, length);
}

inline int tlsProbeReceive(void* context, unsigned char* data, size_t length) {
  auto* trace = static_cast<TlsProbeTrace*>(context);
  int count = mbedtls_net_recv(&trace->net, data, length);
  for (int i = 0; i < count; ++i) {
    if (trace->remaining == 0) {
      trace->header[trace->headerBytes++] = data[i];
      if (trace->headerBytes == sizeof(trace->header)) {
        trace->recordType = trace->header[0];
        trace->remaining = (static_cast<unsigned>(trace->header[3]) << 8) | trace->header[4];
        trace->headerBytes = 0;
        trace->alertBytes = 0;
        if (trace->recordType == 20) trace->encrypted = true;
      }
    } else {
      if (trace->recordType == 22 && !trace->encrypted) {
        if (trace->handshakeRemaining == 0) {
          trace->handshakeHeader[trace->handshakeHeaderBytes++] = data[i];
          if (trace->handshakeHeaderBytes == 4) {
            trace->handshakeType = trace->handshakeHeader[0];
            trace->handshakeRemaining =
              (static_cast<unsigned>(trace->handshakeHeader[1]) << 16) |
              (static_cast<unsigned>(trace->handshakeHeader[2]) << 8) |
              trace->handshakeHeader[3];
            trace->handshakeHeaderBytes = 0;
            trace->handshakePrefixBytes = 0;
          }
        } else {
          if (trace->handshakePrefixBytes < sizeof(trace->handshakePrefix)) {
            trace->handshakePrefix[trace->handshakePrefixBytes++] = data[i];
          }
          // ServerHello body: version, 32-byte random, session ID, cipher.
          if (trace->handshakeType == 2 && !trace->cipherReported && trace->handshakePrefixBytes > 34) {
            const unsigned cipherOffset = 35 + trace->handshakePrefix[34];
            if (cipherOffset + 1 < trace->handshakePrefixBytes) {
              unsigned cipher = (static_cast<unsigned>(trace->handshakePrefix[cipherOffset]) << 8) |
                trace->handshakePrefix[cipherOffset + 1];
              Serial.printf("TLS probe server selected cipher: 0x%04x\n", cipher);
              trace->cipherReported = true;
            }
          }
          // ECDHE ServerKeyExchange begins with named-curve type and ID.
          if (trace->handshakeType == 12 && !trace->curveReported && trace->handshakePrefixBytes >= 3 &&
              trace->handshakePrefix[0] == 3) {
            unsigned curve = (static_cast<unsigned>(trace->handshakePrefix[1]) << 8) |
              trace->handshakePrefix[2];
            Serial.printf("TLS probe server selected curve: 0x%04x\n", curve);
            trace->curveReported = true;
          }
          --trace->handshakeRemaining;
        }
      }
      if (trace->recordType == 21 && !trace->encrypted && trace->alertBytes < 2) {
        trace->alert[trace->alertBytes++] = data[i];
        if (trace->alertBytes == 2 && !trace->alertReported) {
          Serial.printf("TLS probe peer alert: level %u, description %u\n",
            trace->alert[0], trace->alert[1]);
          trace->alertReported = true;
        }
      }
      --trace->remaining;
    }
  }
  return count;
}

inline void runTlsProbe(const char* host, const char* rootCA, bool onlyP256 = false) {
  static const uint16_t p256Only[] = {
    MBEDTLS_SSL_IANA_TLS_GROUP_SECP256R1, MBEDTLS_SSL_IANA_TLS_GROUP_NONE
  };
  auto* probe = new (std::nothrow) TlsProbeContext();
  if (!probe) {
    Serial.println("TLS probe: cannot allocate context.");
    return;
  }
  mbedtls_ssl_init(&probe->ssl);
  mbedtls_ssl_config_init(&probe->config);
  mbedtls_ctr_drbg_init(&probe->rng);
  mbedtls_entropy_init(&probe->entropy);
  mbedtls_x509_crt_init(&probe->ca);
  mbedtls_net_init(&probe->trace.net);
  probe->trace.expectedHost = host;
  WiFiClient socket;
  int result = 0;
  const char* stage = "random generator";
  const char* personalization = "feedsmart-tls-probe";
  unsigned long started = 0;

  Serial.printf("TLS probe: starting verified handshake (%s; no API key is sent).\n",
    onlyP256 ? "P-256 only" : "default groups");
  result = mbedtls_ctr_drbg_seed(&probe->rng, mbedtls_entropy_func, &probe->entropy,
    reinterpret_cast<const unsigned char*>(personalization), strlen(personalization));
  if (result != 0) goto cleanup;
  stage = "CA certificate";
  result = mbedtls_x509_crt_parse(&probe->ca,
    reinterpret_cast<const unsigned char*>(rootCA), strlen(rootCA) + 1);
  if (result < 0) goto cleanup;
  stage = "TLS configuration";
  result = mbedtls_ssl_config_defaults(&probe->config, MBEDTLS_SSL_IS_CLIENT,
    MBEDTLS_SSL_TRANSPORT_STREAM, MBEDTLS_SSL_PRESET_DEFAULT);
  if (result != 0) goto cleanup;
  if (onlyP256) mbedtls_ssl_conf_groups(&probe->config, p256Only);
  mbedtls_ssl_conf_authmode(&probe->config, MBEDTLS_SSL_VERIFY_REQUIRED);
  mbedtls_ssl_conf_ca_chain(&probe->config, &probe->ca, nullptr);
  mbedtls_ssl_conf_rng(&probe->config, mbedtls_ctr_drbg_random, &probe->rng);
  stage = "TLS setup";
  result = mbedtls_ssl_setup(&probe->ssl, &probe->config);
  if (result != 0) goto cleanup;
  // Set the hostname after setup as recommended by Mbed TLS.
  stage = "hostname";
  result = mbedtls_ssl_set_hostname(&probe->ssl, host);
  if (result != 0) goto cleanup;
  stage = "TCP connection";
  if (!socket.connect(host, 443, 10000)) {
    Serial.println("TLS probe: TCP connection failed.");
    result = -1;
    goto cleanup;
  }
  probe->trace.net.fd = socket.fd();
  stage = "nonblocking socket";
  result = mbedtls_net_set_nonblock(&probe->trace.net);
  if (result != 0) goto cleanup;
  mbedtls_ssl_set_bio(&probe->ssl, &probe->trace, tlsProbeSend, tlsProbeReceive, nullptr);
  stage = "handshake";
  started = millis();
  do {
    result = mbedtls_ssl_handshake(&probe->ssl);
    if (result == MBEDTLS_ERR_SSL_WANT_READ || result == MBEDTLS_ERR_SSL_WANT_WRITE) {
      if (millis() - started > 20000) {
        Serial.println("TLS probe: handshake timed out.");
        break;
      }
      delay(2);
    } else {
      break;
    }
  } while (true);
  if (result == 0) {
    const uint32_t verifyFlags = mbedtls_ssl_get_verify_result(&probe->ssl);
    if (verifyFlags == 0) {
      Serial.printf("TLS probe: VERIFIED; %s; %s\n",
        mbedtls_ssl_get_version(&probe->ssl), mbedtls_ssl_get_ciphersuite(&probe->ssl));
    } else {
      Serial.printf("TLS probe: certificate verification FAILED; flags 0x%08lx\n",
        static_cast<unsigned long>(verifyFlags));
    }
  }

cleanup:
  if (result != 0) {
    char description[160] = {};
    mbedtls_strerror(result, description, sizeof(description));
    Serial.printf("TLS probe: FAILED at %s; %d (%s)\n", stage, result, description);
  }
  if (!probe->trace.alertReported && result != 0) {
    Serial.println("TLS probe: no readable plaintext peer alert was captured.");
  }
  socket.stop();
  mbedtls_ssl_free(&probe->ssl);
  mbedtls_ssl_config_free(&probe->config);
  mbedtls_x509_crt_free(&probe->ca);
  mbedtls_ctr_drbg_free(&probe->rng);
  mbedtls_entropy_free(&probe->entropy);
  delete probe;
  Serial.println("TLS probe finished.");
}
