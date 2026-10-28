#pragma once

#include <mbedtls/aes.h>
#include <mbedtls/gcm.h>
#include <mbedtls/md.h>
#include <mbedtls/sha256.h>
#include <mbedtls/ecp.h>
#include <esp_random.h>

// Public, fixed test vectors; no network traffic or production keys are used.
inline int cryptoCheckRng(void*, unsigned char* output, size_t length) {
  esp_fill_random(output, length);
  return 0;
}

inline bool cryptoCheckSha() {
  static const unsigned char expected[32] = {
    0xba,0x78,0x16,0xbf,0x8f,0x01,0xcf,0xea,0x41,0x41,0x40,0xde,0x5d,0xae,0x22,0x23,
    0xb0,0x03,0x61,0xa3,0x96,0x17,0x7a,0x9c,0xb4,0x10,0xff,0x61,0xf2,0x00,0x15,0xad};
  unsigned char result[32] = {};
  const unsigned char text[] = {'a', 'b', 'c'};
  return mbedtls_sha256(text, sizeof(text), result, 0) == 0 &&
    memcmp(result, expected, sizeof(expected)) == 0;
}

inline bool cryptoCheckHmac() {
  static const unsigned char expected[32] = {
    0xb0,0x34,0x4c,0x61,0xd8,0xdb,0x38,0x53,0x5c,0xa8,0xaf,0xce,0xaf,0x0b,0xf1,0x2b,
    0x88,0x1d,0xc2,0x00,0xc9,0x83,0x3d,0xa7,0x26,0xe9,0x37,0x6c,0x2e,0x32,0xcf,0xf7};
  unsigned char key[20]; memset(key, 0x0b, sizeof(key));
  const unsigned char text[] = "Hi There";
  unsigned char result[32] = {};
  const mbedtls_md_info_t* algorithm = mbedtls_md_info_from_type(MBEDTLS_MD_SHA256);
  return algorithm && mbedtls_md_hmac(algorithm, key, sizeof(key), text, sizeof(text) - 1, result) == 0 &&
    memcmp(result, expected, sizeof(expected)) == 0;
}

inline bool cryptoCheckAes() {
  static const unsigned char key[16] = {
    0x00,0x01,0x02,0x03,0x04,0x05,0x06,0x07,0x08,0x09,0x0a,0x0b,0x0c,0x0d,0x0e,0x0f};
  static const unsigned char plain[16] = {
    0x00,0x11,0x22,0x33,0x44,0x55,0x66,0x77,0x88,0x99,0xaa,0xbb,0xcc,0xdd,0xee,0xff};
  static const unsigned char expected[16] = {
    0x69,0xc4,0xe0,0xd8,0x6a,0x7b,0x04,0x30,0xd8,0xcd,0xb7,0x80,0x70,0xb4,0xc5,0x5a};
  unsigned char result[16] = {};
  mbedtls_aes_context aes;
  mbedtls_aes_init(&aes);
  int code = mbedtls_aes_setkey_enc(&aes, key, 128);
  if (code == 0) code = mbedtls_aes_crypt_ecb(&aes, MBEDTLS_AES_ENCRYPT, plain, result);
  mbedtls_aes_free(&aes);
  return code == 0 && memcmp(result, expected, sizeof(expected)) == 0;
}

inline bool cryptoCheckGcm() {
  static const unsigned char expectedCipher[16] = {
    0x03,0x88,0xda,0xce,0x60,0xb6,0xa3,0x92,0xf3,0x28,0xc2,0xb9,0x71,0xb2,0xfe,0x78};
  static const unsigned char expectedTag[16] = {
    0xab,0x6e,0x47,0xd4,0x2c,0xec,0x13,0xbd,0xf5,0x3a,0x67,0xb2,0x12,0x57,0xbd,0xdf};
  const unsigned char key[16] = {}, iv[12] = {}, plain[16] = {};
  unsigned char cipher[16] = {}, tag[16] = {};
  mbedtls_gcm_context gcm;
  mbedtls_gcm_init(&gcm);
  int code = mbedtls_gcm_setkey(&gcm, MBEDTLS_CIPHER_ID_AES, key, 128);
  if (code == 0) code = mbedtls_gcm_crypt_and_tag(&gcm, MBEDTLS_GCM_ENCRYPT,
    sizeof(plain), iv, sizeof(iv), nullptr, 0, plain, cipher, sizeof(tag), tag);
  mbedtls_gcm_free(&gcm);
  return code == 0 && memcmp(cipher, expectedCipher, sizeof(cipher)) == 0 &&
    memcmp(tag, expectedTag, sizeof(tag)) == 0;
}

inline bool cryptoCheckP256() {
  static const unsigned char expected[65] = {
    0x04,0x7c,0xf2,0x7b,0x18,0x8d,0x03,0x4f,0x7e,0x8a,0x52,0x38,0x03,0x04,0xb5,0x1a,
    0xc3,0xc0,0x89,0x69,0xe2,0x77,0xf2,0x1b,0x35,0xa6,0x0b,0x48,0xfc,0x47,0x66,0x99,
    0x78,0x07,0x77,0x55,0x10,0xdb,0x8e,0xd0,0x40,0x29,0x3d,0x9a,0xc6,0x9f,0x74,0x30,
    0xdb,0xba,0x7d,0xad,0xe6,0x3c,0xe9,0x82,0x29,0x9e,0x04,0xb7,0x9d,0x22,0x78,0x73,0xd1};
  mbedtls_ecp_group group; mbedtls_ecp_point point; mbedtls_mpi scalar;
  mbedtls_ecp_group_init(&group); mbedtls_ecp_point_init(&point); mbedtls_mpi_init(&scalar);
  unsigned char encoded[65] = {}; size_t length = 0;
  int code = mbedtls_ecp_group_load(&group, MBEDTLS_ECP_DP_SECP256R1);
  if (code == 0) code = mbedtls_mpi_lset(&scalar, 2);
  if (code == 0) code = mbedtls_ecp_mul(&group, &point, &scalar, &group.G, cryptoCheckRng, nullptr);
  if (code == 0) code = mbedtls_ecp_point_write_binary(&group, &point,
    MBEDTLS_ECP_PF_UNCOMPRESSED, &length, encoded, sizeof(encoded));
  mbedtls_mpi_free(&scalar); mbedtls_ecp_point_free(&point); mbedtls_ecp_group_free(&group);
  if (code != 0 || length != sizeof(expected)) {
    Serial.printf("Crypto check P-256 detail: library result %d, output length %u\n",
      code, static_cast<unsigned>(length));
  }
  return code == 0 && length == sizeof(expected) && memcmp(encoded, expected, sizeof(expected)) == 0;
}

inline bool cryptoCheckX25519() {
  // RFC 7748 Alice's private key, clamped per X25519 before import.
  const unsigned char privateKey[32] = {
    0x70,0x07,0x6d,0x0a,0x73,0x18,0xa5,0x7d,0x3c,0x16,0xc1,0x72,0x51,0xb2,0x66,0x45,
    0xdf,0x4c,0x2f,0x87,0xeb,0xc0,0x99,0x2a,0xb1,0x77,0xfb,0xa5,0x1d,0xb9,0x2c,0x6a};
  static const unsigned char expected[32] = {
    0x85,0x20,0xf0,0x09,0x89,0x30,0xa7,0x54,0x74,0x8b,0x7d,0xdc,0xb4,0x3e,0xf7,0x5a,
    0x0d,0xbf,0x3a,0x0d,0x26,0x38,0x1a,0xf4,0xeb,0xa4,0xa9,0x8e,0xaa,0x9b,0x4e,0x6a};
  mbedtls_ecp_keypair key; mbedtls_ecp_group group; mbedtls_ecp_point point;
  mbedtls_ecp_keypair_init(&key); mbedtls_ecp_group_init(&group); mbedtls_ecp_point_init(&point);
  unsigned char encoded[65] = {}; size_t length = 0;
  int code = mbedtls_ecp_read_key(MBEDTLS_ECP_DP_CURVE25519, &key, privateKey, sizeof(privateKey));
  if (code == 0) code = mbedtls_ecp_keypair_calc_public(&key, cryptoCheckRng, nullptr);
  if (code == 0) code = mbedtls_ecp_export(&key, &group, nullptr, &point);
  if (code == 0) code = mbedtls_ecp_point_write_binary(&group, &point,
    MBEDTLS_ECP_PF_UNCOMPRESSED, &length, encoded, sizeof(encoded));
  mbedtls_ecp_point_free(&point); mbedtls_ecp_group_free(&group); mbedtls_ecp_keypair_free(&key);
  if (code != 0 || length != sizeof(expected)) {
    Serial.printf("Crypto check X25519 detail: library result %d, output length %u\n",
      code, static_cast<unsigned>(length));
  }
  return code == 0 && length == sizeof(expected) && memcmp(encoded, expected, sizeof(expected)) == 0;
}

inline void runCryptoCheck() {
  struct Test { const char* name; bool (*run)(); };
  const Test tests[] = {
    {"SHA-256", cryptoCheckSha}, {"HMAC-SHA-256", cryptoCheckHmac},
    {"AES-128", cryptoCheckAes}, {"AES-128-GCM", cryptoCheckGcm},
    {"ECDH P-256", cryptoCheckP256}, {"ECDH X25519", cryptoCheckX25519},
  };
  Serial.println("Crypto check: running public test vectors, no network traffic.");
  for (const auto& test : tests) {
    unsigned passes = 0;
    for (int i = 0; i < 5; ++i) { if (test.run()) ++passes; yield(); }
    Serial.printf("Crypto check %s: %s (%u/5)\n", test.name, passes == 5 ? "PASS" : "FAIL", passes);
  }
  Serial.println("Crypto check finished.");
}
