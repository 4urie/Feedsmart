# Separate ESP32 controllers for Feeders 2 and 3

Each ESP32-WROOM-32 development board now controls exactly one BTS7960 driver,
one 12 V SGM370 motor, and one HX711/load cell. The boards use identical GPIOs
but different identities. ESP32 #1 continues using its existing firmware.

| Physical board | Sketch folder | Device ID | Feeder ID | Serial command |
|---|---|---|---|---|
| ESP32 #2 | `FeedSmart_ESP32_2` | `esp32_2` | `feeder_2` | `jog 2` |
| ESP32 #3 | `FeedSmart_ESP32_3` | `esp32_3` | `feeder_3` | `jog 3` |

Both boards can operate independently. If they share a motor PSU, its current
capacity and wiring must support both motors starting/running together.

## Wiring on EACH board

Turn off power before moving wires. Use GPIO labels, not header pin positions.

| Connection | Assigned ESP32 / power connection |
|---|---|
| BTS7960 RPWM | GPIO 27 |
| BTS7960 LPWM | GPIO 14 |
| BTS7960 R_EN and L_EN together | GPIO 25 |
| BTS7960 VCC | Regulated 5 V |
| BTS7960 GND | Common ground |
| BTS7960 B+ | Fused +12 V motor supply |
| BTS7960 B- | Motor supply negative |
| BTS7960 M+ / M- | This feeder's two motor power leads |
| BTS7960 R_IS / L_IS | Leave disconnected |
| HX711 DOUT / DT | GPIO 34 |
| HX711 SCK / CLK | GPIO 32 |
| HX711 GND | Common ground |
| HX711 VCC, single-supply 3.3 V compatible module | ESP32 3V3 |

**Feeder 3 no longer uses GPIO 26/13/33/35/23**, which were the second channel
on the old dual-feeder sketch. On ESP32 #3 it uses 27/14/25/34/32 instead.

Connect the ESP32 GND, driver GND, driver B-, HX711 GND, 5 V supply ground,
and motor supply negative. Return motor current directly to the PSU, not
through a breadboard or ESP32 ground wire.

Keep a 10 kOhm pull-down from the shared R_EN/L_EN line to ground. Also use
10 kOhm pull-downs on RPWM and LPWM for defined startup levels. Do not tie
enables permanently to 5 V. This wiring assumes a BTS7960 module accepting
3.3 V control signals with 5 V VCC; otherwise use a suitable logic buffer.

Use USB to power the development board during setup. A 12 V-to-5 V buck
converter can supply driver logic. For final board power, use the board's
documented input and avoid simultaneous USB/external 5 V unless supported.
A bare WROOM module requires regulated 3.3 V. Never connect 12 V to a GPIO,
ESP32 3V3, or BTS7960 VCC.

On HX711 boards with separate VCC/VDD, digital VDD must be 3.3 V; follow that
board's instructions for analog VCC. Do not put a 5 V DOUT signal on ESP32.
Each complete-bridge load cell connects excitation +/- to E+/E- and signal
+/- to A+/A-. Use the sensor's documented wire colors. Three-wire half-bridge
sensors require a different bridge arrangement. Keep sensor wires away from
motor power wires. Mount each container so its load passes through its sensor.

## Upload and test

1. Turn off motor power. Connect one ESP32 by USB so you can identify its port.
2. Open that board's `.ino` file. Keep its own `config.h` in the same folder.
3. Select the matching board or **ESP32 Dev Module**, and the correct port.
4. Use **esp32 by Espressif Systems 3.x**, **HX711 Arduino Library by Bogdan
   Necula**, and **ArduinoJson 7.x**.
5. Upload. Open Serial Monitor at **115200 baud**, with **Newline** selected.
6. Check the banner: `esp32_2 ready: Feeder 2 only, DISARMED` or
   `esp32_3 ready: Feeder 3 only, DISARMED`.
7. With the mechanism clear, turn on motor power. Send `arm`, then the matching
   `jog 2` or `jog 3`. Send `stop` after a brief check. It stops and disarms.
8. Repeat on the other board. No motor runs automatically on boot.

The current configs preserve the user's **90000 ms (90 second)** jog and
maximum feeding time settings. Set `JOG_DURATION_MS = 3000` for a 3-second
jog, then re-upload. Jog does not require load cell calibration. `stop` can
end a jog early; `arm` is required again afterward and after every restart.
A physical switch cutting motor power provides a direct stop.

Commands for the other feeder are rejected on each board, even if that
feeder has the same GPIO layout. Each board runs one operation at a time.
If a motor turns backward, power off before swapping its M+/M- leads.

## Scale connectivity and later calibration

Before mounting, `stop` then `read 2` (or `read 3`) can check for a response.
An uncalibrated board prints raw ADC counts, not grams. This verifies only
that the HX711 is responding; meaningful weight readings require mounting
and calibration. Missing or saturated data produces an error.

After the frame is built, leave the empty container/platform mounted. Send
`stop`, then `tare 2`. Add a known mass, such as exactly 1000 g, wait for it
to settle, and send `cal 2 1000`. Enter its actual grams if different.
Use `read 2` with the mass present and again after removal to verify roughly
1000 g and zero respectively. Repeat with another known mass if available.
Use `3` in those commands on ESP32 #3. Each `read` prints one averaged sample.

Set `mode 2 hopper` for loss of weight from a storage hopper, or `mode 2 tray`
for gain of weight in a receiving tray. Use `mode 3 ...` on ESP32 #3. Keep
animals from touching/eating from a tray while measuring a portion.
There is no default mode; feeding requires calibration and an explicit mode.
Calibration, tare and mode persist, with no automatic tare on boot.

ESP32 #2 retains its existing channel-0 calibration in NVS namespace `feeder2`.
ESP32 #3 uses namespace `feeder3`; calibration does not transfer between boards.
Recalibrate a sensor when its mounting changes. Keep pending operations resolved
before changing device identities or moving a previously configured board.

When ready, add feed, send `arm`, then `feed 2 50` or `feed 3 50`. Check actual
output on a separate scale. The controller uses a stable baseline, short motor
pulses and settled weight readings. Initial pulse lengths are 350 ms far from
target and 80 ms within 100 g, with 700 ms settling and five-sample windows.
These settings require tuning for your mechanism; they do not guarantee accuracy.

The firmware stops on timeout, missing/saturated readings, unstable weight,
wrong weight direction, substantial overshoot, or no measured feed flow. Default
portion limits are 20-2000 g, with a 5 g target tolerance. Current cycle time
limit is 90 seconds. Hopper loss includes spills and does not measure consumption.

## Cloud connection

The prepared local folders now enable cloud mode. Each uses Git-ignored
`secrets.h` for Wi-Fi and Supabase credentials, plus the public `tls_ca.h`
trust certificate. `secrets.example.h` is the template for another checkout.
Apply `add_device_heartbeat.sql` followed by `connect_three_feeders.sql`, upload
the updated sketches, check `status`, then arm each calibrated controller.

The updated app routes cage assignments to the correct board and reads actual
command status. Follow the [mobile connection guide](../docs/hardware/mobile-app-connection.md).

Each board atomically claims its pending commands and reports `processing`
then `done`/`failed`. It saves the claimed ID before motor operation to avoid
automatically repeating an interrupted command after restart. If a claim
response is lost or NVS fails, a command may remain `processing`; inspect
manually rather than blindly requeueing it. Pending commands can execute on
reconnect once armed, so review obsolete queued commands before arming.

Network requests run only when feeding is idle. An active portion can finish
locally if WiFi drops. There is no offline scheduler. For the BOOT-button
Wi-Fi setup portal, see [Wi-Fi setup](WIFI_SETUP.md).
Heartbeat uses the board's own ID/name. Actual grams and failure details are
printed to Serial; per-feeder weight telemetry is not stored in Supabase by
this firmware. Separate requests for the same feeder remain separate portions.

## References

- [BTS7960 module guide](https://www.handsontec.com/dataspecs/module/BTS7960%20Motor%20Driver.pdf)
- [Espressif GPIO reference](https://docs.espressif.com/projects/esp-idf/en/v4.4/esp32/api-reference/peripherals/gpio.html)
- [HX711 hookup guide](https://learn.sparkfun.com/tutorials/load-cell-amplifier-hx711-breakout-hookup-guide)

## Verification

Both single-feeder sketches compiled successfully for `esp32:esp32:esp32`
using Espressif core 3.3.8, ArduinoJson 7.4.3 and HX711 Arduino Library 0.7.5.
Each cloud-enabled build uses 1,099,383 bytes of program storage (83%) and
49,220 bytes of global RAM (15%).
Hardware operation and Supabase end-to-end operation for the split setup:
**NOT RUN**. No board was flashed or motor operated by the assistant.
