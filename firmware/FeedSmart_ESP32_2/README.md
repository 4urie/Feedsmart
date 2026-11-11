# ESP32 #2 - Feeder 2 only

This folder now controls one feeder, after moving Feeder 3 to ESP32 #3.
Upload `FeedSmart_ESP32_2.ino` with this folder's `config.h` to ESP32 #2.
It identifies as `esp32_2` / `feeder_2` and rejects Feeder 3 commands.

- Driver: RPWM 27, LPWM 14, R_EN + L_EN 25. Feeder 2 now drives
  **LPWM (GPIO 14)** and keeps **RPWM (GPIO 27) low**, reversing its previous
  direction for time-based gram requests, timed commands and jog. Keep the wiring as is.
- HX711: DOUT 34, SCK 32.
- Serial: 115200 baud, Newline; send `arm`, then `jog 2`.
- Your existing jog duration is preserved at **90 seconds**. Send `stop` to
  stop early, or set `JOG_DURATION_MS` to `3000` and re-upload for 3 seconds.
- Gram requests use PWM **255/255** and a fixed run of 30 ms per requested gram.
  The initial estimate is 100 g per 3 seconds; actual mass depends on feed and
  auger conditions and is not measured by the motor controller.
- `stop`, then `read 2` checks the HX711; uncalibrated output is raw counts.
- Existing connection settings and channel-0 calibration are retained.
- The app requests grams; calibration and scale mode are optional for feeding.
  The load cell remains available for hopper-level monitoring. Direct
  diagnostic commands with `grams = 0` and a 1-30 second `duration_seconds`
  remain timed, unmeasured motor runs.
- Cloud is enabled. Local credentials are now in Git-ignored `secrets.h`.
  Run the database migration, upload, then use `status` to check the connection.

Follow the [complete wiring, upload and calibration guide](../SINGLE_FEEDER_SETUP.md).
For mobile control, follow the [connection guide](../../docs/hardware/mobile-app-connection.md).

## Time-based gram portions

Requested amounts convert to one motor window at 30 ms/g: 100 g = 3 seconds,
500 g = 15 seconds, and 1,000 g = 30 seconds. Feeder 2 runs at its configured
PWM of 255. The load cell does not start, stop, or extend the motor window, and
actual dispensed grams are reported as unknown. Calibration and scale mode are
used only for sensor setup and feed-level telemetry. The independent deadline
task and operator stop remain active.

## Automatic Wi-Fi fallback

Regular Wi-Fi is tried first, then the phone hotspot after 15 seconds. Set the
hotspot in this folder's ignored `hotspot_secrets.h` (copy the example if needed).
Upload the updated sketch once. A working connection is retained; offline
attempts alternate until a network returns. The hotspot needs 2.4 GHz and mobile
data for app control. See the [connection guide](../../docs/hardware/mobile-app-connection.md).

## Change Wi-Fi from the app

See the [feeder Wi-Fi setup guide](../WIFI_SETUP.md) for setup-password provisioning, BOOT-button instructions, and hardware verification.

## Historical weight-based feed quantities (removed in firmware 1.4)

The following staged PWM, live load-cell cutoff, settling, and tolerance details
describe the previous firmware. Current gram requests use the fixed time
conversion above; scale readings are telemetry only.

Apply `supabase/feeder1_weight_portions.sql`, then
`supabase/tolerance_feed_quantities.sql`, then
`supabase/tolerance_feed_quantities_all_feeders.sql` (after the existing
three-feeder setup). The last migration cancels queued measured commands for Feeders 2 and 3
without a recent updated-firmware heartbeat; submit them again after upgrading. Already running commands
are not cancelled by the migration. Upload this firmware to Feeder 2, wait for
its `single-feeder-cloud-1.4` heartbeat and arm the controller before requesting
grams. Calibration and scale mode are no longer feeding prerequisites.

Measured portions now use Feeder 1's policy: 20-2000 g with an inclusive
+/-20 g tolerance. In hopper mode, the amount is initial hopper weight minus
current weight. The starting hopper must contain the target plus 20 g and
must not exceed 9500 g. Tray mode remains available and measures weight gain.

`portion_control.h` is an identical local copy of Feeder 1's policy so the
Arduino sketch folder can be uploaded on its own. `portion_runtime.h` applies
that policy as a nonblocking state machine so Serial `stop` remains responsive.
Keep both policy copies synchronized when changing the shared portion behavior.

- Above 100 g remaining: PWM 220, bounded bulk runs of up to 6 seconds,
  with live scale monitoring and 700 ms settling afterward.
- From over 50 through 100 g: PWM 205, 200 ms pulses, 400 ms settling.
- From 20 through 50 g: PWM 190, 120 ms pulses, 500 ms settling.
- Smaller remaining amounts use Feeder 1's precision policy. The same bounded
  pulse boost is applied when confirmed progress is slow.
- Feeder 2 adds these PWM increases after the shared policy chooses its stage
  and boost; timing and the shared policy file remain unchanged. Stronger drive
  can increase falling-feed overshoot. Verify collected portions and motor/driver
  temperature under supervised conditions before relying on these settings.
- Baseline and settled results require fresh raw readings spanning at least
  1 second, at least five samples, and at most 0.5 g peak-to-peak spread.
  A 4-second collection timeout triggers one motor-off retry after 500 ms;
  a second timeout fails. Bulk readings retain the existing 35 g linear-trend
  safety check; display filtering cannot hide those faults.
- Two consecutive batches confirm progress. No confirmed flow for 8 seconds
  stops feeding. The adaptive portion deadline is 30-180 seconds, matching
  Feeder 1; the existing 90-second jog setting is separate.

The current independent cutoff task disables the driver at the planned motor
window deadline. It does not use scale freshness, flow, or target thresholds to
stop a time-based gram request. Unknown actual weights remain null. PWM is
configured only while the driver is disabled.

Current gram-based cloud commands save requested grams, motor duration and
execution result in `feed_commands`; actual dispensed weight remains null and
is not inferred. A restart never repeats a claimed command. Independently weigh
supervised samples to tune the initial 100 g / 3 s rate for the installed auger.
The motor deadline and operator stop remain active regardless of scale state.

To show the last settled amount when a later failure leaves the final weight
unknown, apply `supabase/feeder_last_settled_progress.sql` while idle **before**
uploading the updated firmware. Update the app as well. The app labels the
remaining amount as based on that earlier reading; more feed may have moved
since it was taken. Past results without this saved reading remain unknown.

Hardware validation: **NOT RUN**. Before unattended use, separately weigh test
portions and verify stop timing, falling-feed overshoot, sensor disconnection,
stall/no-flow, timeout, Wi-Fi interruptions and power loss. A FreeRTOS task
cannot disable the driver while scheduling/interrupts are globally blocked.

After uploading the timed firmware, supervise a short run and compare collected
mass to the 100 g / 3 s estimate. Resolve HX711 faults separately if feed-level
telemetry is needed; they do not block the motor run.

For the 9 kg feed-level display, first apply `supabase/feeder_feed_levels.sql`
while idle, then upload this sketch and update the app. The heartbeat reports
the calibrated hopper load-cell weight and its sample time. The level is
unavailable for tray mode, uncalibrated/stale/missing readings, and while a
motor operation is active. Missing scale data does not affect time-based feeding.

Software verification for this change:
- ESP32 compile (`esp32:esp32:esp32`, core 3.3.8): **PASS**.
- Native portion policy, cutoff, Feeder 3 policy and Feeder 2 simulation tests:
  **PASS**. Simulations cover hopper/tray feeding, staged pulses, overshoot,
  missing/saturated/unstable samples, no flow, timeout and clock rollover.
- Feeder 1 and Feeder 2 `portion_control.h` copies: verified identical.
- Flashing, motor direction, physical portion accuracy and cloud end-to-end:
  **NOT RUN**; no connected device was operated.

## HX711 measurement stability (2026-11-11)

All tuning lives in `weight_measurement.h`. Raw calibrated grams are used for
feed-level telemetry only; time-based feeding does not use live weight cutoffs,
weight faults, or bulk-flow checks. In parallel, a median-of-three rejects
isolated outliers, then a time-based EMA
(time constant 250 ms) smooths the result. During the first two conversions the
median window is warming up. Display updates require a 0.3 g difference from
the last displayed value and round to 0.1 g. This is a display hold, not a zero
tracking adjustment: gradual real changes accumulate until the threshold is
crossed. The existing idle `feed_weight_kg` heartbeat field carries that display
value in kilograms, so Flutter receives the stabilized value without changing
its code, cloud schema, validity rules or heartbeat interval.

Stability uses consecutive **raw** readings, not the EMA. The current window
restarts when its entire range exceeds 0.5 g or samples are 750 ms apart; a
repeated timestamp cannot count as a new sample. It requires 1 second and at
least five conversions. Stable readings support tare, calibration, and sensor
reporting only. Timed feeding does not wait for a stable scale window.

Tare, calibration and `read 2` collect at least a second of fresh readings and
reject an unstable batch, saturation or missing samples. Collection is bounded
by 4 seconds and occurs only while disarmed. A reference calibration evaluates
spread using its newly derived signed gain, so an incorrect saved gain does not
prevent recalibration. Tare uses the saved gain when valid; before the first
calibration it uses the configurable 100-count peak-to-peak limit because grams
are not yet known. Commission this limit for the actual scale; it is not a claim
of 0.5 g accuracy before calibration. Failed collection leaves settings unchanged.
Successful tare/calibration and mode changes clear display history. There is
no automatic boot tare.

Set `weight_measurement::serialDebug = true` to enable diagnostics at up to
2 lines/second (115200 baud). Each line contains `raw`, `filt`, `disp`, `stable`,
`motor`, `target`, and `final` in grams. `nan` indicates unavailable/unconfirmed
weight; `motor` is the driver window state, not measured physical rotation.
Timed/jog runs remain unmeasured even though scale diagnostics can be sampled.
New diagnostic lines are skipped when the serial transmit buffer has insufficient
room. Existing event logs and serial `stop` behavior are preserved.

### Repeatable verification

Native tests (PowerShell, requires g++):

```powershell
New-Item -ItemType Directory -Force "$env:TEMP/feedsmart-weight-tests" | Out-Null
Get-ChildItem firmware/tests/*_test.cpp | ForEach-Object {
  $testExe = Join-Path $env:TEMP ("feedsmart-weight-tests/" + $_.BaseName + ".exe")
  g++ -std=c++17 -Wall -Wextra -pedantic $_.FullName -o $testExe
  if ($LASTEXITCODE -ne 0) { throw "Compile failed: $($_.Name)" }
  & $testExe
  if ($LASTEXITCODE -ne 0) { throw "Test failed: $($_.Name)" }
}
```

Compile without uploading:

```powershell
arduino-cli compile --fqbn esp32:esp32:esp32 firmware/FeedSmart_ESP32_2
```

Manual hardware validation (**NOT RUN**, no device operated):

1. Enable diagnostics, leave the controller disarmed, and record unloaded and
   known-load readings for 60 seconds each. Verify raw noise remains visible,
   display flicker decreases, and stability becomes true only after a full second.
2. Verify tare on the empty container, then calibrate with a known mass. Disturb
   the platform during each operation: it must reject the measurement without
   saving new settings. Verify negative-polarity calibration if applicable.
3. Add/remove small known masses above 0.3 g and a larger step. Verify the display
   follows real changes, does not drift-lock, and stability clears during movement.
4. Supervise hopper/tray portions at representative targets. Verify driver cutoff
   occurs on the raw threshold despite a lagging display, final weight remains
   unconfirmed while food falls, and the result matches an independent collected
   weight within the existing portion tolerance. Record actual post-stop delivery.
5. Verify serial `stop` during baseline, running, and settling; motor-off behavior
   for disconnected/saturated scale, no flow and timeout; and recovery after power
   loss/network interruptions. Confirm Flutter idle feed-level updates and cloud
   final-result fields. No predictive calibration is inferred from these tests.

Executed verification for the HX711 stability update:

- **PASS:** all 11 native `firmware/tests/*_test.cpp` executables, compiled with
  `g++ -std=c++17 -Wall -Wextra -pedantic`. The two affected suites were rerun
  after final code cleanup and passed again.
- Coverage added: 0.1 g noise, isolated spike rejection, display hysteresis, real
  weight steps, accumulated drift, stale samples, duplicate timestamps, rollover,
  calibration spread/gain rejection, full-duration baseline, raw cutoff despite
  filter lag, falling food, and unstable final results. Existing motor/portion,
  cooling, feed-level and scale-setup suites also passed.
- **PASS:** ESP32 sketch compilation for `esp32:esp32:esp32`, core 3.3.8.
- **NOT RUN:** flashing, actual sensor noise/accuracy, GPIO stop latency,
  physical settling, emergency-stop hardware behavior and Flutter/Supabase
  end-to-end checks. Native simulations do not establish those hardware results.
