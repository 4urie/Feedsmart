# ESP32 #3 - Feeder 3 only

Upload `FeedSmart_ESP32_3.ino` with this folder's `config.h` to ESP32 #3.
It identifies as `esp32_3` / `feeder_3` and controls one motor and one HX711.

- Driver wiring: RPWM 27, LPWM 14, R_EN + L_EN 25. Feeder 3 drives LPWM and keeps RPWM low, reversing its previous motor direction for time-based gram requests, timed commands, and jog. No wiring change is required.
- HX711: DOUT 34, SCK 32.
- Serial: 115200 baud, Newline; send `arm`, then `jog 3`.
- Current jog duration: **6 seconds**, at PWM **200/255**, matching Feeder 1's
  configured speed. Send `stop` to stop early.
- For a supervised 60-second motor test, open Serial Monitor at **115200 baud**
  with **Newline**, send `stop` to disarm, then send `test60 3`. It runs the
  Feeder 3 motor at the configured PWM for at most 60 seconds; send `stop` to
  end early. It stays disarmed afterward and rejects the test if the motor
  cutoff is unavailable or a cloud result is pending. The test does not measure
  dispensed feed, detect an auger jam or verify motor/power-supply duty rating.
  Keep a physical power disconnect accessible and supervise the motor and feed.
  Physical test and cutoff timing: **NOT RUN**.
- `stop`, then `read 3` checks the HX711; uncalibrated output is raw counts.
- Gram requests use a fixed run of 30 ms per requested gram at PWM 200. The
  initial estimate is 100 g per 3 seconds; actual mass depends on feed and auger
  conditions and is not measured by the motor controller. Scale calibration and
  mode are optional for feeding and remain available for hopper-level telemetry.
- Cloud is enabled in the prepared local folder. Credentials are in Git-ignored
  `secrets.h`; `secrets.example.h` is the template for another checkout.
- Run the database migration before using cloud mode. Send `status` to inspect
  Wi-Fi, calibration and arm state.

Follow the [complete wiring, upload and calibration guide](../SINGLE_FEEDER_SETUP.md).

## Time-based gram portions

Requested amounts convert to one motor window at 30 ms/g: 100 g = 3 seconds,
500 g = 15 seconds, and 1,000 g = 30 seconds. The load cell does not start,
stop, or extend that window; actual dispensed grams are reported as unknown.
The independent deadline task and operator stop remain active.

For the 5 kg feed-level display, first apply `supabase/feeder_feed_levels.sql`
while idle, then upload this sketch and update the app. The heartbeat reports
the calibrated hopper load-cell weight and its sample time. The level is
unavailable for tray mode, uncalibrated/stale/missing readings, and while a
motor operation is active. Missing scale data does not affect time-based feeding.
For mobile control, follow the [connection guide](../../docs/hardware/mobile-app-connection.md).

## Automatic Wi-Fi fallback

Regular Wi-Fi is tried first, then the phone hotspot after 15 seconds. Set the
hotspot in this folder's ignored `hotspot_secrets.h` (copy the example if needed).
Upload the updated sketch once. A working connection is retained; offline
attempts alternate until a network returns. The hotspot needs 2.4 GHz and mobile
data for app control. See the [connection guide](../../docs/hardware/mobile-app-connection.md).

## Change Wi-Fi from the app

See the [feeder Wi-Fi setup guide](../WIFI_SETUP.md) for setup-password provisioning, BOOT-button instructions, and hardware verification.

## Historical weight-based feed quantities (removed in firmware 1.4)

The following scale-controlled pulse, settling, and tolerance details describe
the previous firmware. Current gram requests use the fixed time conversion
above; scale readings are telemetry only.

Apply `supabase/feeder1_weight_portions.sql`, then
`supabase/tolerance_feed_quantities.sql`, then
`supabase/tolerance_feed_quantities_all_feeders.sql` (after the existing
three-feeder setup). The last migration cancels queued measured commands for Feeders 2 and 3
without a recent updated-firmware heartbeat; submit them again after upgrading. Already running commands
are not cancelled by the migration. Upload this firmware to Feeder 3, wait for
its `single-feeder-cloud-1.4` heartbeat and arm the controller before requesting
grams. Calibration and scale mode are no longer feeding prerequisites.

Measured portions are 20-2000 g with an inclusive +/-20 g tolerance. In hopper
mode the amount is initial hopper weight minus current weight; in tray mode it
is current tray weight minus initial weight. The controller stops each bounded
pulse, waits at least 700 ms for falling feed, and checks a fresh stable raw
window spanning at least 1 second and five samples within 0.5 g. Below the band it pulses again; inside it reports Success; above it
stops and reports Overfed. The motor is disabled on missing/saturated or
unstable sensor readings, reversed weight change, no feed flow and the existing
90-second maximum. A high-priority task disables the driver at the pulse
deadline even if the loop or HTTPS task is delayed. Actual overruns still
produce a motor timing fault. The motor is disabled before reporting a result.

Current gram-based cloud commands save requested grams, motor duration and
execution result in `feed_commands`; actual dispensed weight remains null and
is not inferred. A restart never repeats a claimed command. Independently weigh
supervised samples to tune the initial 100 g / 3 s rate for the installed auger.
The motor deadline and operator stop remain active regardless of scale state.

Hardware validation: **NOT RUN**. Before unattended use, separately weigh test
portions and verify stop timing, falling-feed overshoot, sensor disconnection,
stall/no-flow, timeout, Wi-Fi interruptions and power loss. A FreeRTOS task
cannot disable the driver while scheduling/interrupts are globally blocked.

## HX711 stability pipeline

This folder includes `weight_measurement.h` with configurable median, EMA,
display hysteresis, and raw stability settings. The idle hopper heartbeat uses
stabilized readings for feed-level telemetry. Load-cell values do not control
gram-based motor start, cutoff, or completion. No post-run scale settling is
required for a timed dispense.

Tare and calibration still reject unstable one-second batches. With a saved
factor, tare checks 0.5 g spread; before first calibration it uses a configurable
100 raw-count spread, which must be commissioned for the installed scale.
Reference calibration uses its newly calculated factor; failed setup leaves
stored settings unchanged.
Set `weight_measurement::serialDebug` true for optional `raw`, `filt`, `disp`,
`stable`, `motor`, `target`, and `final` diagnostics. Output is rate limited and
skipped if the serial buffer cannot accept the line. `nan` means unavailable or
unconfirmed; motor state represents driver enable, not measured rotation.

Manual hardware verification: **NOT RUN**. With the motor disarmed, record a
minute of stationary raw and display readings; add/remove known small masses;
and verify stability clears on movement. Tare empty and calibrate with a known
mass, then disturb each setup operation to verify rejection. Under supervision,
check live raw cutoff and physical motor enable, observe falling feed and final
stable results, independently weigh portions, and test serial stop, disconnected
scale, no flow, timeout, power loss and app/cloud reporting. No device was
flashed or operated for this update.

Verification for this stability update: **PASS** all 12 native firmware test
executables with g++ C++17, including the shared filter and Feeder 1/3 raw-cutoff,
settling and calibration tests. **PASS** ESP32 #3 compilation with Arduino
ESP32 core 3.3.8 (`esp32:esp32:esp32`). Flashing, physical timing, measured
accuracy and cloud end-to-end tests remain **NOT RUN**.
