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

For the 5 kg feed-level display, first apply `supabase/feeder_feed_levels.sql`
while idle, then upload this sketch and update the app. The heartbeat reports
the calibrated hopper load-cell weight and its sample time. The level is
unavailable for tray mode, uncalibrated/stale/missing readings, and while a
motor operation is active. This does not change portion-control sensor reads.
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
are not cancelled by the migration. Upload this firmware to Feeder 3, wait for
its `single-feeder-cloud-1.3` heartbeat, calibrate its HX711, set the actual
scale mode, and arm the controller before requesting grams.

Measured portions are 20-2000 g with an inclusive +/-20 g tolerance. In hopper
mode the amount is initial hopper weight minus current weight; in tray mode it
is current tray weight minus initial weight. The controller stops each bounded
pulse, waits at least 700 ms for falling feed, and checks five fresh stable
samples. Below the band it pulses again; inside it reports Success; above it
stops and reports Overfed. The motor is disabled on missing/saturated or
unstable sensor readings, reversed weight change, no feed flow and the existing
90-second maximum. A high-priority task disables the driver at the pulse
deadline even if the loop or HTTPS task is delayed. Actual overruns still
produce a motor timing fault. The motor is disabled before reporting a result.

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

Hardware validation: **NOT RUN**. Before unattended use, separately weigh test
portions and verify stop timing, falling-feed overshoot, sensor disconnection,
stall/no-flow, timeout, Wi-Fi interruptions and power loss. A FreeRTOS task
cannot disable the driver while scheduling/interrupts are globally blocked.
