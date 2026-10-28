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
- Cloud is enabled. Local credentials are now in Git-ignored `secrets.h`.
  Run the database migration, upload, then use `status` to check the connection.

Follow the [complete wiring, upload and calibration guide](../SINGLE_FEEDER_SETUP.md).
For mobile control, follow the [connection guide](../../docs/hardware/mobile-app-connection.md).
