# ESP32 #2 - Feeder 2 only

This folder now controls one feeder, after moving Feeder 3 to ESP32 #3.
Upload `FeedSmart_ESP32_2.ino` with this folder's `config.h` to ESP32 #2.
It identifies as `esp32_2` / `feeder_2` and rejects Feeder 3 commands.

- Driver: RPWM 27, LPWM 14, R_EN + L_EN 25.
- HX711: DOUT 34, SCK 32.
- Serial: 115200 baud, Newline; send `arm`, then `jog 2`.
- Your existing jog duration is preserved at **90 seconds**. Send `stop` to
  stop early, or set `JOG_DURATION_MS` to `3000` and re-upload for 3 seconds.
- `stop`, then `read 2` checks the HX711; uncalibrated output is raw counts.
- Existing connection settings and channel-0 calibration are retained.
- Until the load cell is calibrated, Feeder 2 can accept an armed cloud feeding command with `grams = 0` and a 1-30 second `duration_seconds`. This runs the motor for that time and does not measure feed weight. Apply `supabase/connect_three_feeders.sql` again and upload this firmware before using the app's timed control. Calibrated feeding still uses grams.
- Cloud is enabled. Local credentials are now in Git-ignored `secrets.h`.
  Run the database migration, upload, then use `status` to check the connection.

Follow the [complete wiring, upload and calibration guide](../SINGLE_FEEDER_SETUP.md).
For mobile control, follow the [connection guide](../../docs/hardware/mobile-app-connection.md).

## Automatic Wi-Fi fallback

Regular Wi-Fi is tried first, then the phone hotspot after 15 seconds. Set the
hotspot in this folder's ignored `hotspot_secrets.h` (copy the example if needed).
Upload the updated sketch once. A working connection is retained; offline
attempts alternate until a network returns. The hotspot needs 2.4 GHz and mobile
data for app control. See the [connection guide](../../docs/hardware/mobile-app-connection.md).

## Change Wi-Fi from the app

See the [feeder Wi-Fi setup guide](../WIFI_SETUP.md) for setup-password provisioning, BOOT-button instructions, and hardware verification.
