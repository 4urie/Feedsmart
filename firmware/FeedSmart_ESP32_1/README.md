# ESP32 #1 - Feeder 1

Open `FeedSmart_ESP32_1.ino` in Arduino IDE. This is the former root
`FeedSmart_AP_Mode_Template.ino`, now stored alongside the other feeder firmware.
It identifies as `esp32_1` / FeedSmart Feeder 1.

## Credentials

Copy `secrets.example.h` to `secrets.h` in this folder, then fill in your
Supabase URL (without a trailing slash), anon key, and setup hotspot settings.
`secrets.h` is ignored by `firmware/.gitignore`; never commit it.
Existing local credentials were retained during the move.

Home WiFi credentials are supplied through the app's WiFi setup flow and saved
in ESP32 Preferences. They do not need to be compiled into the sketch.
On first setup, join the configured hotspot and use the app to submit WiFi
credentials. Keep `FeedSmart_Setup` as the hotspot name for the existing app
instructions. Use a hotspot password of 8-63 characters.

## Build and wiring

Select your ESP32 board in Arduino IDE and install its ESP32 board package.
Required libraries: ArduinoJson, MFRC522, Adafruit MLX90614 (and dependencies),
and HX711. Serial baud rate: 115200.

- Motor: RPWM 27, LPWM 14, R_EN 25, L_EN 33.
- HX711: DOUT 4, SCK 15.
- RFID: SDA/SS 5, RST 22; uses the default SPI bus.
- MLX90614: SDA 21, SCL 26.

The existing sensor, heartbeat, provisioning, and timed feeding behavior is
preserved. See the [mobile connection guide](../../docs/hardware/mobile-app-connection.md).
