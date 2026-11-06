#pragma once
// Set to 1 only for the documented MOSFET-only setup (no GPIO35 feedback).
// Software cannot stop a frozen MCU or a failed-short MOSFET.
#define COOLING_MOSFET_ONLY 0
// Copy to ignored cooling_config.h. Never put a token in this example file.
// Keep false until the independent, non-retriggerable power cutoff is verified.
constexpr bool COOLING_HARDWARE_VERIFIED = false;
constexpr char COOLING_DEVICE_TOKEN[] = ""; // Unique random 32-byte token, hex encoded.
// PEM root CA for your Supabase HTTPS host. Never use setInsecure().
constexpr char COOLING_ROOT_CA[] = "";
