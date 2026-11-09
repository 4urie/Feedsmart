# ESP32 #3 - Feeder 3 only

Upload `FeedSmart_ESP32_3.ino` with this folder's `config.h` to ESP32 #3.
It identifies as `esp32_3` / `feeder_3` and controls one motor and one HX711.

- Driver wiring: RPWM 27, LPWM 14, R_EN + L_EN 25. Feeder 3 drives LPWM and keeps RPWM low, reversing its previous motor direction for timed dispensing, calibrated feeding, and jog. No wiring change is required.
- HX711: DOUT 34, SCK 32.
- Serial: 115200 baud, Newline; send `arm`, then `jog 3`.
- Current jog duration: **90 seconds**. Send `stop` to stop early, or change
  `JOG_DURATION_MS` to `3000` and re-upload for 3 seconds.
- `stop`, then `read 3` checks the HX711; uncalibrated output is raw counts.
- Until the load cell is calibrated, Feeder 3 accepts an armed cloud feeding command with `grams = 0` and a 1-30 second `duration_seconds`. This runs the motor for that time without measuring feed weight. Apply `supabase/connect_three_feeders.sql` again and upload this firmware before using the app's timed control. Calibrated feeding still uses grams.
- Cloud is enabled in the prepared local folder. Credentials are in Git-ignored
  `secrets.h`; `secrets.example.h` is the template for another checkout.
- Run the database migration before using cloud mode. Send `status` to inspect
  Wi-Fi, calibration and arm state.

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
