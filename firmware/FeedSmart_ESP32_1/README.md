# ESP32 #1 - Feeder 1

Water-cooling GPIO13 now has an independent control task, bounded Start/Stop
commands and acknowledgements. It remains locked OFF by default. Follow the
[cooling integration and hardware commissioning guide](../../docs/hardware/cooling-pump-integration.md).
The optional cooling feature requires ArduinoJson 7.x and GPIO35 for isolated
3.3 V feedback from the independent power cutoff; do not bypass this interlock.

Open `FeedSmart_ESP32_1.ino` in Arduino IDE. This is the former root
`FeedSmart_AP_Mode_Template.ino`, now stored alongside the other feeder firmware.
It identifies as `esp32_1` / FeedSmart Feeder 1.

## Credentials

Copy `secrets.example.h` to `secrets.h` in this folder, then fill in your
Supabase URL (without a trailing slash), anon key, and setup hotspot settings.
`secrets.h` is ignored by `firmware/.gitignore`; never commit it.
Existing local credentials were retained during the move.

Wi-Fi profiles saved through the app take precedence over the optional
`WIFI_SSID` / `WIFI_PASSWORD` in `secrets.h`. The setup network password is
configured separately in the ignored `wifi_setup_secrets.h`; follow the
[feeder Wi-Fi setup guide](../WIFI_SETUP.md) before uploading.

## Build and wiring

Select your ESP32 board in Arduino IDE and install its ESP32 board package.
Required libraries: ArduinoJson, MFRC522, Adafruit MLX90614 (and dependencies),
and HX711. Serial baud rate: 115200.

- Motor: RPWM 27, LPWM 14, R_EN 25, L_EN 33.
- HX711: DOUT 4, SCK 15.
- RFID: SDA/SS 5, RST 22; uses the default SPI bus.
- MLX90614: SDA 21, SCL 26.
- JSN-SR04T: TRIG 32, ECHO 34 through a 5 V-to-3.3 V divider; common ground.

For water level, set `WATER_EMPTY_CM` and `WATER_FULL_CM` in the sketch to the measured probe-to-surface distances in cm. Empty must be farther than full. The percentage assumes a constant tank cross-section; the app estimates volume using 60 L capacity. Apply `supabase/add_current_water_level.sql` first. Uncalibrated or missing echoes show as unavailable.

Water sampling runs in its own task about once per second, so HTTP requests and
feeding delays cannot make the local reading stale. Invalid echoes receive up
to three attempts, 100 ms apart; valid low-water readings stop cooling without
retry. Cooling errors distinguish low water (10% or less), invalid sensor
readings, and readings older than 15 seconds. Serial Monitor records the water
level and age at the fault. The dashboard may show an earlier uploaded reading.

The existing sensor, heartbeat, provisioning, and timed feeding behavior is
preserved. See the [mobile connection guide](../../docs/hardware/mobile-app-connection.md).

## Automatic Wi-Fi fallback

Regular Wi-Fi is tried first, then the phone hotspot after 15 seconds. Set the
hotspot in this folder's ignored `hotspot_secrets.h` (copy the example if needed).
Upload the updated sketch once. A working connection is retained; offline
attempts alternate until a network returns. The hotspot needs 2.4 GHz and mobile
data for app control. See the [connection guide](../../docs/hardware/mobile-app-connection.md).

## Change Wi-Fi from the app

See the [feeder Wi-Fi setup guide](../WIFI_SETUP.md) for setup-password provisioning, BOOT-button instructions, and hardware verification.
