# ESP32 #2: Feeders 2 and 3

This sketch targets an **ESP32-WROOM-32 development board**, two 12 V SGM370
brushed DC motors, two BTS7960/IBT-2 modules accepting 3.3 V control inputs,
and two complete bridge load cells with one HX711 module each.
GPIO numbers below are printed GPIO labels, not physical header positions.
It uses Arduino ESP32 core **3.x** and leaves Feeder 1 on its existing controller.

## Motor control connections

Turn off the 12 V supply while connecting wires.

| BTS7960 terminal | Feeder 2 driver | Feeder 3 driver |
|---|---|---|
| RPWM | ESP32 GPIO 27 | ESP32 GPIO 26 |
| LPWM | ESP32 GPIO 14 | ESP32 GPIO 13 |
| R_EN | ESP32 GPIO 25 | ESP32 GPIO 33 |
| L_EN | **Also GPIO 25** | **Also GPIO 33** |
| VCC | Regulated **5 V** logic supply | Same regulated **5 V** |
| GND | Common ground | Common ground |
| B+ | Fused +12 V motor supply | Fused +12 V motor supply |
| B- | 12 V supply negative | 12 V supply negative |
| M+ / M- | Feeder 2 motor's two power leads | Feeder 3 motor's two power leads |
| R_IS / L_IS | Leave disconnected | Leave disconnected |

Join ESP32 GND, both driver GND pins, both B- terminals, 5 V supply ground,
and 12 V supply negative. Run the motor current return directly to the PSU,
not through ESP32 or breadboard wiring.

Add a **10 kΩ pull-down resistor** from each shared enable line (GPIO 25 and
GPIO 33) to GND. Also put 10 kΩ pull-downs on RPWM/LPWM inputs to keep them
defined during boot. The sketch drives both enables LOW whenever stopped.
Do not tie enables permanently to 5 V with this wiring.

Use USB to power the development board during setup and a regulated 5 V source
for BTS7960 VCC. A 12 V-to-5 V buck converter can provide logic power. For final
board power, use its documented 5 V input; avoid simultaneous USB and external
5 V unless that board supports it. A bare WROOM module requires 3.3 V regulation.
**Never connect 12 V to ESP32 GPIO, its 3V3 pin, or BTS7960 VCC.**

The cited Handson module specifies 3.3–5 V control inputs and 5 V VCC. Clone
modules can use different input buffers: if yours does not guarantee 3.3 V
input recognition at 5 V VCC, use a suitable 3.3-to-5 V logic buffer on the
control signals. Never feed a 5 V signal back into the ESP32.

Motor direction is fixed in this sketch. If rotation is wrong, power off and
swap that motor's M+/M- connections. If the motor has encoder wires, they are
not connected by this design; identify its two motor power leads first.
Size PSU, fuses and wiring using actual motor startup/stall current. The
module's advertised 43 A is a peak rating, not a guaranteed continuous rating.

## HX711 connections

| HX711 pin | Feeder 2 | Feeder 3 |
|---|---|---|
| DT / DOUT | GPIO 34 | GPIO 35 |
| SCK / CLK | GPIO 32 | GPIO 23 |
| GND | ESP32 GND | ESP32 GND |
| VCC (single-supply, 3.3 V compatible module) | ESP32 3V3 | ESP32 3V3 |

On a module with separate VCC and VDD, VDD is the digital supply and must be
3.3 V; wire the analog VCC according to that module's documentation. Do not
power a single-supply board at 5 V if that puts 5 V on DOUT.
GPIO 34 and 35 are input-only, appropriate for DOUT.

Connect each complete bridge load cell to its own HX711:

| Load cell signal | HX711 |
|---|---|
| Excitation positive | E+ |
| Excitation negative | E- |
| Signal positive | A+ |
| Signal negative | A- |

Follow the load cell's datasheet for wire colors. Three-wire half-bridge
sensors require a different bridge arrangement. Keep sensor wires away from
motor power leads. Mount each weighing assembly so its load passes through
the sensor and stays within the sensor's rated capacity.

## Upload and motor wiring test

1. Open `FeedSmart_ESP32_2.ino` in Arduino IDE.
2. Select the matching ESP32-WROOM development board, or **ESP32 Dev Module**.
3. Install **esp32 by Espressif Systems 3.x**, **HX711 Arduino Library by
   Bogdan Necula**, and **ArduinoJson 7.x**.
4. Leave `CLOUD_ENABLED = false` in `config.h` for initial testing.
5. Upload with motor supply off. Open Serial Monitor at **115200 baud**, with
   newline enabled. Motors do not run automatically at startup.
6. With the mechanism clear, enable the motor PSU. Send `arm`, then `jog 2`.
   Only Feeder 2 should turn for **3 seconds**. Send `jog 3` to check Feeder 3.
   Each command must be a separate line. `stop` disables both motors and disarms.

Jog is an explicit, bounded motor test and does not require load cells or
calibration. Normal `feed` commands require calibration and a measurement mode.
Set `JOG_DURATION_MS` in `config.h` to change the jog duration: `3000` means
3 seconds and `5000` means 5 seconds. Re-upload after changing it. The duration
must be positive and no greater than `MAX_FEED_MS` (30 seconds by default).
Send `stop` to end a jog early; this also disarms the controller.
The default PWM is 180/255 at 1 kHz; adjust if the motor does not start under
load. A physical switch cutting the 12 V motor supply provides a direct stop.

## Calibrate each feeder

With feeding stopped, use `stop`. Put the empty container/platform in its
normal mounting position. Do not tare a full hopper.

```text
tare 2
```

Place a known **1000 g** mass on that scale, wait for it to settle, then send:

```text
cal 2 1000
read 2
```

Remove the calibration mass and check `read 2` is near zero. Repeat with
`tare 3`, `cal 3 1000`, and `read 3` for the second scale. The known mass can be
different: enter its actual grams. Calibration and tare persist across reboot;
the sketch does not automatically zero a loaded hopper at startup.

Choose where each scale is mounted:

```text
mode 2 hopper
mode 3 hopper
```

Use `tray` instead of `hopper` when weighing a receiving tray. Hopper mode
measures starting weight minus current weight; tray mode measures current
weight minus starting weight. Keep animals from touching/eating from a tray
during measurement. There is deliberately no default mode.

Add feed to the hopper, then test a small portion:

```text
arm
feed 2 50
```

Wait for completion before `feed 3 50`. `stop` is accepted during feeding.
All settings and `read` require disarming with `stop`. `arm` is required again
after every reboot. Only one motor runs at a time; further commands while busy
are rejected, not queued locally.

## Portion control and tuning

The controller obtains a stable baseline, pulses the motor, stops, allows
700 ms settling, then averages five samples with at most 5 g spread. It uses
350 ms pulses far from target and 80 ms pulses within 100 g. These are initial
tuning values, **not a guarantee of accuracy for your mechanism**. Start with
small portions and measure the output separately before increasing amounts.

Default limits: 20–2000 g requests, 30 seconds per cycle, 8 seconds without
5 g progress, 1.5 seconds without valid HX711 data, 5 seconds for a stable
reading. A stable result within 5 g below target is accepted; substantial
overshoot is marked failed. Tune pulse duration, settling time, limits and
tolerance to your hopper capacity, scale noise and measured flow rate.
Feed loss by spills is included in hopper weight loss. This does not measure
animal consumption. No current sensor, encoder, automatic jam reversal, local
scheduler or WiFi provisioning portal is implemented in this sketch.

## Optional Supabase commands

Fill `config.h` with WiFi credentials, your project URL, the permitted anon
key, and the trusted root CA PEM for that HTTPS endpoint, then enable
`CLOUD_ENABLED`. Keep credentials private. TLS verification is required; the
sketch does not use `setInsecure()`. The database's RLS policies must permit
the configured device to read/update its commands and upsert its heartbeat.

The existing `feed_commands` table already supports routing by `feeder_id`.
Set `FEEDER_IDS` in config.h to the exact IDs assigned to your actual cages.
The app must send:

```json
{
  "device_id": "esp32_2",
  "feeder_id": "feeder_2",
  "action": "feed",
  "status": "pending",
  "grams": 500
}
```

Use `feeder_3` for Feeder 3. `duration_seconds` is ignored: this sketch uses
measured weight and its own maximum time limit. The firmware atomically claims
pending commands and updates `processing` to `done` or `failed`. It saves the
active command ID before motor operation; interrupted commands are not
automatically dispensed again, and result reporting is retried after reconnect.
If a claim response is lost or NVS fails, a command can remain `processing`:
inspect it manually and do not blindly requeue it.

Commands pending while offline remain queued and will execute after connection
and arming. Review/cancel obsolete pending commands before arming. Hardware
control continues locally if WiFi fails during a portion; network requests
only run with motors stopped. There are no offline scheduled feedings.

Heartbeat is sent to `devices` as `esp32_2`. Measured grams and failure reasons
are printed to Serial; this version does **not** store per-feeder weight
telemetry or actual grams in the database. Existing app routing still contains
`esp32_1` defaults and needs a separate app change to select ESP32 #2. Flashing
this sketch alone does not add multi-device control to the app.

## References

- [BTS7960 module pinout and voltage requirements](https://www.handsontec.com/dataspecs/module/BTS7960%20Motor%20Driver.pdf)
- [Espressif GPIO documentation](https://docs.espressif.com/projects/esp-idf/en/v4.4/esp32/api-reference/peripherals/gpio.html)
- [Arduino ESP32 PWM API](https://docs.espressif.com/projects/arduino-esp32/en/latest/api/ledc.html)
- [SparkFun HX711 hookup guide](https://learn.sparkfun.com/tutorials/load-cell-amplifier-hx711-breakout-hookup-guide)

## Verification

Compiled successfully for `esp32:esp32:esp32` using ESP32 core 3.3.8,
ArduinoJson 7.4.3 and HX711 Arduino Library 0.7.5.
Hardware operation, calibration, portion accuracy and Supabase end-to-end
operation: **NOT RUN**. This build check does not verify your physical wiring.
