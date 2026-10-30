#pragma once

// Cloud is configured locally; motors still require an explicit arm after boot.
#include "secrets.h"
#if __has_include("hotspot_secrets.h")
#include "hotspot_secrets.h"
#else
constexpr char HOTSPOT_SSID[] = "";
constexpr char HOTSPOT_PASSWORD[] = "";
#endif

#include "tls_ca.h"
constexpr bool CLOUD_ENABLED = true;

constexpr char DEVICE_ID[] = "esp32_3";
constexpr int FEEDER_NUMBER = 3;
constexpr char DEVICE_NAME[] = "FeedSmart Feeder 3";
constexpr char NVS_NAMESPACE[] = "feeder3";
// Must exactly match cages.feeder_id / feed_commands.feeder_id in your database.
constexpr char FEEDER_ID[] = "feeder_3";

constexpr unsigned long MAX_FEED_MS = 90000;
constexpr unsigned long JOG_DURATION_MS = 90000; // 3000 = 3 seconds; 5000 = 5 seconds.
static_assert(JOG_DURATION_MS > 0 && JOG_DURATION_MS <= MAX_FEED_MS,
              "Jog duration must be positive and within MAX_FEED_MS.");
constexpr float MAX_PORTION_G = 2000.0f;
constexpr float STABLE_SPREAD_G = 5.0f;
constexpr float TARGET_TOLERANCE_G = 5.0f;
constexpr int MOTOR_PWM = 180; // 0..255; tune under load.
