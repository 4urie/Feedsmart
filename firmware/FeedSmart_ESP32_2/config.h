#pragma once

// Local Serial commands work with cloud disabled. Fill these before enabling it.
constexpr bool CLOUD_ENABLED = false;
constexpr char WIFI_SSID[] = "COVID-19"; // Fill in your WiFi SSID and password for cloud mode.
constexpr char WIFI_PASSWORD[] = "MFK23bCn";
constexpr char SUPABASE_URL[] = "https://luhfobvydecwvgleqnpm.supabase.co";
constexpr char SUPABASE_ANON_KEY[] = "eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6Imx1aGZvYnZ5ZGVjd3ZnbGVxbnBtIiwicm9sZSI6ImFub24iLCJpYXQiOjE3Nzg5MTYxMzMsImV4cCI6MjA5NDQ5MjEzM30.pRdQ6Riio8kuRi1rBuaSO8djc-N-dhtS3uEAkeQxonc"; // Never use a service_role key.
// Trusted root CA PEM for your project's HTTPS certificate chain.
constexpr char SUPABASE_ROOT_CA[] = "";

constexpr char DEVICE_ID[] = "esp32_2";
// Must exactly match cages.feeder_id / feed_commands.feeder_id in your database.
constexpr const char* FEEDER_IDS[] = {"feeder_2", "feeder_3"};

constexpr unsigned long MAX_FEED_MS = 90000;
constexpr unsigned long JOG_DURATION_MS = 90000; // 3000 = 3 seconds; 5000 = 5 seconds.
static_assert(JOG_DURATION_MS > 0 && JOG_DURATION_MS <= MAX_FEED_MS,
              "Jog duration must be positive and within MAX_FEED_MS.");
constexpr float MAX_PORTION_G = 2000.0f;
constexpr float STABLE_SPREAD_G = 5.0f;
constexpr float TARGET_TOLERANCE_G = 5.0f;
constexpr int MOTOR_PWM = 180; // 0..255; tune under load.
