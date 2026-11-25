# ESP32 #3

The sketch sends HTTPS heartbeats to the Supabase `devices` table as
`esp32_3`. The Flutter app uses that row for Feeder 3 online status and
hopper weight. The motor uses the Serial commands listed by `?` at 115200
baud. App feeding starts disabled after every restart.

## Setup

1. If needed, configure `secrets.h` from `secrets.example.h` with a 2.4 GHz
   network and the project's Supabase URL and anon key. An optional
   `hotspot_secrets.h` config takes priority at startup and after a disconnect.
   The sketch tries regular Wi-Fi if the hotspot fails to connect within
   15 seconds, the clock is still unsynced 30 seconds into the connection
   attempt, or two consecutive Supabase heartbeats fail at the transport
   layer. The network needs internet access and NTP for HTTPS certificate
   validation.
2. The database must have the heartbeat, three-feeder, feeder control, and
   feed level migrations described in the [Supabase setup guide](../../supabase/README.md).
3. Build and upload with Arduino ESP32 core 3.x and the ArduinoJson, HX711, and Adafruit MLX90614
   libraries. Install the Adafruit BusIO dependency as well. Open Serial Monitor at 115200 baud. A successful heartbeat prints
   `Cloud heartbeat HTTP 201 (OK)` or another 2xx status. Open Feeder 3 in
   the app to verify it is online.
4. With the hopper empty, run `t`, then place a known reference weight and run
   `c <grams>`. The firmware reports hopper weight in kilograms once
   tared and calibrated. During motor runs or if the measurement goes stale,
   the next heartbeat clears the hopper reading.

Connect both BTS7960 enable inputs (R_EN and L_EN) to ESP32 #3 GPIO 25.
Connect RPWM to GPIO 14, LPWM to GPIO 27, and the driver's signal GND to
ESP32 GND. The HX711 uses DOUT GPIO 34 and SCK GPIO 32.

## Temperature sensor

Move the MLX90614 from ESP32 #1 to ESP32 #3. Use the sensor module's rated
supply and keep SDA and SCL at 3.3 V logic levels.

| From | To |
| --- | --- |
| MLX90614 SDA | ESP32 #3 GPIO 21 |
| MLX90614 SCL | ESP32 #3 GPIO 22 |
| MLX90614 GND | ESP32 #3 GND |
| ESP32 #3 GPIO 26 (TX) | ESP32 #1 GPIO 26 (RX) |
| ESP32 #3 GND | ESP32 #1 GND |

Upload the updated sketches to both boards. ESP32 #3 prints ambient and
object temperature at 115200 baud and sends readings to ESP32 #1 about once
per second over the separate UART link. ESP32 #1 uses the readings for
automatic cooling. ESP32 #3 uploads current temperatures directly to Supabase
for the app.
