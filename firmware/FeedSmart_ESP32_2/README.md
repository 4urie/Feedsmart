# ESP32 #2 - Feeder 2 only

This folder now controls one feeder, after moving Feeder 3 to ESP32 #3.
Upload `FeedSmart_ESP32_2.ino` with this folder's `config.h` to ESP32 #2.
It identifies as `esp32_2` / `feeder_2` and rejects Feeder 3 commands.

- Driver: RPWM 27, LPWM 14, R_EN + L_EN 25. Feeder 2 now drives
  **LPWM (GPIO 14)** and keeps **RPWM (GPIO 27) low**, reversing its previous
  direction for measured portions, timed commands and jog. Keep the wiring as is.
- HX711: DOUT 34, SCK 32.
- Serial: 115200 baud, Newline; send `arm`, then `jog 2`.
- Your existing jog duration is preserved at **90 seconds**. Send `stop` to
  stop early, or set `JOG_DURATION_MS` to `3000` and re-upload for 3 seconds.
- `stop`, then `read 2` checks the HX711; uncalibrated output is raw counts.
- Existing connection settings and channel-0 calibration are retained.
- The app requests grams and requires scale calibration. Direct diagnostic
  commands with `grams = 0` and a 1-30 second `duration_seconds` remain timed,
  unmeasured motor runs; they are not used for measured portions.
- Cloud is enabled. Local credentials are now in Git-ignored `secrets.h`.
  Run the database migration, upload, then use `status` to check the connection.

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

## Tolerance-based feed quantities

Apply `supabase/feeder1_weight_portions.sql`, then
`supabase/tolerance_feed_quantities.sql`, then
`supabase/tolerance_feed_quantities_all_feeders.sql` (after the existing
three-feeder setup). The last migration cancels queued measured commands for Feeders 2 and 3
without a recent updated-firmware heartbeat; submit them again after upgrading. Already running commands
are not cancelled by the migration. Upload this firmware to Feeder 2, wait for
its `single-feeder-cloud-1.3` heartbeat, calibrate its HX711, set the actual
scale mode, and arm the controller before requesting grams.

Measured portions now use Feeder 1's policy: 20-2000 g with an inclusive
+/-20 g tolerance. In hopper mode, the amount is initial hopper weight minus
current weight. The starting hopper must contain the target plus 20 g and
must not exceed 9500 g. Tray mode remains available and measures weight gain.

`portion_control.h` is an identical local copy of Feeder 1's policy so the
Arduino sketch folder can be uploaded on its own. `portion_runtime.h` applies
that policy as a nonblocking state machine so Serial `stop` remains responsive.
Keep both policy copies synchronized when changing the shared portion behavior.

- Above 100 g remaining: PWM 200, bounded bulk runs of up to 6 seconds,
  with live scale monitoring and 700 ms settling afterward.
- From over 50 through 100 g: PWM 190, 200 ms pulses, 400 ms settling.
- From 20 through 50 g: PWM 180, 120 ms pulses, 500 ms settling.
- Smaller remaining amounts use Feeder 1's precision policy. The same bounded
  pulse boost is applied when confirmed progress is slow.
- Five fresh samples confirm the baseline and each settled result. Spread
  above 35 g triggers one motor-off retry after 500 ms; a second unstable
  batch fails. Bulk readings are checked against the same linear trend policy.
- Two consecutive batches confirm progress. No confirmed flow for 8 seconds
  stops feeding. The adaptive portion deadline is 30-180 seconds, matching
  Feeder 1; the existing 90-second jog setting is separate.

An independent cutoff task disables the driver for the motor-window deadline,
stale scale data (750 ms), portion timeout, invalid weight movement, no flow,
or the live target threshold. Settled readings decide Success versus Overfed.
Unknown actual weights remain null. PWM is configured only while the driver
is disabled. Serial logs show target, measured grams, remaining grams and stage.

The existing uncalibrated timed operation stays available and remains unmeasured;
it cannot report a gram-based quantity result. Measured cloud commands save
requested grams, actual settled grams when known, execution reason and duration
in `feed_commands`, then create one `feeding_logs` entry. A restart never
repeats a claimed command. If a fault occurs while feed may still be moving or
without a reliable settled measurement, the actual amount is null and the
quantity result is Unknown. A no-flow stop after a settled shortfall records
Underfed. These limits and pulse durations need commissioning for the actual
auger and scale; software cannot guarantee that a physical overfeed will never
occur.

To show the last settled amount when a later failure leaves the final weight
unknown, apply `supabase/feeder_last_settled_progress.sql` while idle **before**
uploading the updated firmware. Update the app as well. The app labels the
remaining amount as based on that earlier reading; more feed may have moved
since it was taken. Past results without this saved reading remain unknown.

Hardware validation: **NOT RUN**. Before unattended use, separately weigh test
portions and verify stop timing, falling-feed overshoot, sensor disconnection,
stall/no-flow, timeout, Wi-Fi interruptions and power loss. A FreeRTOS task
cannot disable the driver while scheduling/interrupts are globally blocked.

After uploading this change, check the new direction with a short supervised
test and verify calibration before requesting a portion. `HX711 unavailable/saturated`
must be resolved first; this update does not calibrate or repair the load cell.

For the 9 kg feed-level display, first apply `supabase/feeder_feed_levels.sql`
while idle, then upload this sketch and update the app. The heartbeat reports
the calibrated hopper load-cell weight and its sample time. The level is
unavailable for tray mode, uncalibrated/stale/missing readings, and while a
motor operation is active. This does not change portion-control sensor reads.

Software verification for this change:
- ESP32 compile (`esp32:esp32:esp32`, core 3.3.8): **PASS**.
- Native portion policy, cutoff, Feeder 3 policy and Feeder 2 simulation tests:
  **PASS**. Simulations cover hopper/tray feeding, staged pulses, overshoot,
  missing/saturated/unstable samples, no flow, timeout and clock rollover.
- Feeder 1 and Feeder 2 `portion_control.h` copies: verified identical.
- Flashing, motor direction, physical portion accuracy and cloud end-to-end:
  **NOT RUN**; no connected device was operated.
