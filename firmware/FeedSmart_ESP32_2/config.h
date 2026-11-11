#pragma once

// Cloud is configured locally; motors still require an explicit arm after boot.
#include "secrets.h"
#include "tls_ca.h"
constexpr bool CLOUD_ENABLED = true;

// Optional fallback profile; regular WiFi is always tried first.
#if __has_include("hotspot_secrets.h")
#include "hotspot_secrets.h"
#else
constexpr char HOTSPOT_SSID[] = "";
constexpr char HOTSPOT_PASSWORD[] = "";
#endif

constexpr char DEVICE_ID[] = "esp32_2";
constexpr int FEEDER_NUMBER = 2;
constexpr char DEVICE_NAME[] = "FeedSmart Feeder 2";
constexpr char NVS_NAMESPACE[] = "feeder2";
// Must exactly match cages.feeder_id / feed_commands.feeder_id in your database.
constexpr char FEEDER_ID[] = "feeder_2";

// Time-based gram portions are capped by the 20-2000 g conversion policy.
constexpr unsigned long MAX_JOG_MS = 90000;
constexpr unsigned long MIN_JOG_MS = 250;
constexpr unsigned long JOG_DURATION_MS = 90000; // Default for serial jog; UI duration is selected per run.
static_assert(JOG_DURATION_MS > 0 && JOG_DURATION_MS <= MAX_JOG_MS,
              "Jog duration must be positive and within MAX_JOG_MS.");
constexpr float MAX_PORTION_G = 2000.0f;

constexpr int MOTOR_PWM = 255; // Fixed PWM for time-based gram portions and jog.
