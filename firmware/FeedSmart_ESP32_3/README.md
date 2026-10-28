# ESP32 #3 - Feeder 3 only

Upload `FeedSmart_ESP32_3.ino` with this folder's `config.h` to ESP32 #3.
It identifies as `esp32_3` / `feeder_3` and controls one motor and one HX711.

- Driver: RPWM 27, LPWM 14, R_EN + L_EN 25.
- HX711: DOUT 34, SCK 32.
- Serial: 115200 baud, Newline; send `arm`, then `jog 3`.
- Current jog duration: **90 seconds**. Send `stop` to stop early, or change
  `JOG_DURATION_MS` to `3000` and re-upload for 3 seconds.
- `stop`, then `read 3` checks the HX711; uncalibrated output is raw counts.
- Cloud is enabled in the prepared local folder. Credentials are in Git-ignored
  `secrets.h`; `secrets.example.h` is the template for another checkout.
- Run the database migration before using cloud mode. Send `status` to inspect
  Wi-Fi, calibration and arm state.

Follow the [complete wiring, upload and calibration guide](../SINGLE_FEEDER_SETUP.md).
For mobile control, follow the [connection guide](../../docs/hardware/mobile-app-connection.md).
