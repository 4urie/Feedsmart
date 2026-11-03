#pragma once
// Copy to secrets.h and replace the placeholders before compiling.
constexpr char SUPABASE_URL[] = "https://YOUR_PROJECT.supabase.co";
constexpr char SUPABASE_ANON_KEY[] = "YOUR_ANON_KEY";
// Configure the setup network password separately in wifi_setup_secrets.h.

// Optional regular WiFi; saved app-provisioned WiFi takes precedence.
constexpr char WIFI_SSID[] = "";
constexpr char WIFI_PASSWORD[] = "";
