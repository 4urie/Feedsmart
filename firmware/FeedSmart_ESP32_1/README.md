# ESP32 #1 - Feeder 1

## Local motor jog

Upload the updated sketch and open Serial Monitor
at 115200 baud with Newline. If Serial `stop` was sent previously, send `resume`
to clear that latch. Send `jog 1` for a 60-second local motor test, or `stop` to
end it early. The jog uses LPWM at 200/255, the same direction as dispensing,
without changing the app's enabled/disabled state. Missing, unstable or
uncalibrated HX711 readings do not prevent jogging or timed app dispensing.
A locally pending cloud result
must be reported before starting. The motor cutoff task enforces the deadline;
the jog is unmeasured and does not detect no flow or an auger jam. Supervise it,
collect any feed, and keep a physical power disconnect accessible. Hardware
operation and actual cutoff timing: **NOT RUN**.

Send `status` to see the app feeding state, stop latch, motor activity, pending
result, command storage and cutoff-task readiness. Jog rejections print the
specific blocking condition. Cloud commands stay pending while a local jog or
scale setup owns the motor; they are not claimed and failed just because it is busy.

## Faster dispense requests

Apply `supabase/feeder1_fast_commands.sql` after the existing feeder migrations,
then upload this sketch. The app does not need a new command format. The firmware
requires the new `peek_feeder1_work` RPC; a missing endpoint leaves the motor OFF
and prints the migration name in Serial Monitor.

The previous loop uploaded current sensors/history before checking requests,
queried enable/disable and feeding separately, then released the network mutex
before claiming a feed. A reported 6507 ms claim-lock wait was additional to
those requests. Queue lookup, heartbeat, current readings and optional history
now share one HTTPS request. A found feed is claimed on the same connection
without releasing the mutex to other requests. Polling pauses one second after
completion, rather than immediately repeating a slow request.
Background heartbeat remains available during dispensing,
while successful batched heartbeats suppress redundant standalone uploads.

The RPC respects existing device RLS and boot binding. It does not claim or
create feed commands. Enable/disable takes precedence, and unresolved processing
commands block a second dispense. The conditional pending-to-processing claim,
saved restart failure, scale baseline and independent motor/cooling cutoffs are
retained. Claim responses that are lost/invalid cannot start the motor; inspect
an unresolved processing command instead of automatically replaying it.

Serial `Feeding claim accepted` now reports poll-lock wait, lookup request,
claim request, time since detection and server queue age at lookup. Compare these
after uploading. Network/TLS latency and the fresh stable scale baseline still
take time; no fixed start time is guaranteed. TLS reuse is only within one
lookup/claim pair and all TLS buffers are released before scale/motor work.
On a slow link, a still-unclaimed feed yields if active cooling has used half
its cloud-freshness window; the next poll can retry after cooling refreshes.

Database/trigger integration and native policy checks are covered locally.
Physical button-to-motor latency, weak-Wi-Fi behavior and actual TLS reuse on the
installed endpoint: **NOT RUN**. No hardware was operated or firmware flashed.

## Automatic cooling at 34 C

The Water cooling card now has an **Automatic cooling** switch for admins and
caretakers. Reapply `supabase/cooling_control.sql`, upload this sketch and
rebuild/restart the app. With the commissioned controller online and OFF, enable
the switch. MLX90614 **ambient** temperature at or above 34 C for five seconds
starts a five-second pump pulse, followed by at least 60 seconds OFF. Demand ends
at 33 C or below. Stop Cooling disables automation; a reboot also disables it.
Water, connection and hardware gates remain required. Sensor/fault recovery never
automatically clears a latched controller error. See the
[automatic cooling setup](../../docs/hardware/cooling-pump-integration.md#automatic-ambient-cooling).
Physical validation: **NOT RUN**; verify actual water delivery and temperature
response before relying on these initial pulse/rest settings.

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
Required libraries: ArduinoJson and HX711. Serial baud rate: 115200.

- BTS7960: connect both R_EN and L_EN to GPIO25, RPWM to GPIO27,
  LPWM to GPIO14, and signal GND to ESP32 GND.
- HX711: DOUT 4, SCK 15.
- Cooling pump driver: GPIO13 to trigger and common signal ground. GPIO35
  accepts isolated 3.3 V interlock feedback with an external pull-down in
  interlocked mode. Leave GPIO35 disconnected in MOSFET-only mode. See the
  [cooling wiring guide](../../docs/hardware/cooling-pump-integration.md).
- Temperature UART: RX GPIO 26 from ESP32 #3 TX GPIO 26 with a shared ground. See the [ESP32 #3 wiring](../FeedSmart_ESP32_3/README.md#temperature-sensor).
- JSN-SR04T: TRIG 32, ECHO 34 through a 5 V-to-3.3 V divider; common ground.

For water level, set `WATER_EMPTY_CM` and `WATER_FULL_CM` in the sketch to the measured probe-to-surface distances in cm. Empty must be farther than full. The percentage assumes a constant tank cross-section; the app estimates volume using 60 L capacity. Apply `supabase/add_current_water_level.sql` first. Uncalibrated or missing echoes show as unavailable.

Water sampling runs in its own task about once per second, so HTTP requests and
feeding delays cannot make the local reading stale. Invalid echoes receive up
to three attempts, 100 ms apart; valid low-water readings stop cooling without
retry. Cooling errors distinguish low water (10% or less), invalid sensor
readings, and readings older than 15 seconds. Serial Monitor records the water
level and age at the fault. The dashboard may show an earlier uploaded reading.

ESP32 #3 sends ambient and object temperature about once per second. ESP32 #1
reads weight independently and uploads both readings in its shared snapshot every
five seconds when the main loop is available. Network requests and feeding can
delay uploads. The snapshot requires a scale reading no more than one second old
and a temperature reading less than five seconds old. Automatic cooling stops
when the temperature link goes stale.

Feeder 1's load-cell factor is approximately 210.71, corrected from 431 using
the reported 1.32 kg reading for a 2.70 kg reference. The scale restores saved settings on startup without taring. After explicitly
taring the empty platform with `scale tare-empty`, place the
2.70 kg reference on the platform and check Serial Monitor, then remove it and
check that the reading returns near zero. This correction still needs hardware
verification; it assumes the reference was measured after an empty-platform tare.

See the [mobile connection guide](../../docs/hardware/mobile-app-connection.md).

## Automatic Wi-Fi fallback

The phone hotspot is tried first, then regular Wi-Fi after 15 seconds. Set the
hotspot in this folder's ignored `hotspot_secrets.h` (copy the example if needed).
Upload the updated sketch once. A working connection is retained; offline
attempts alternate until a network returns. The hotspot needs 2.4 GHz and mobile
data for app control. See the [connection guide](../../docs/hardware/mobile-app-connection.md).

## Change Wi-Fi from the app

See the [feeder Wi-Fi setup guide](../WIFI_SETUP.md) for setup-password provisioning, BOOT-button instructions, and hardware verification.

## Feeder 1 food capacity

The app converts Feeder 1 weight to food level using a 9 kg capacity: 2.70 kg
is 30%, 4.50 kg is 50%, and 9 kg is 100%. Percentages are capped at 100%;
the measured weight remains unchanged. Other feeders are unaffected.

## Feed by amount

Deployment order:
1. Reapply `supabase/feeder1_weight_portions.sql` after the existing database
   setup. This cancels queued Feeder 1 commands; do it while the feeder is idle.
2. Upload this sketch (`feedsmart-time-1.0`). Scale calibration is optional for
   feeding and remains available for hopper-level telemetry.
3. Rebuild/restart the app. Open a cage assigned to Feeder 1, select an amount,
   and tap **Dispense feed**.

All three feeders convert requested grams into one motor window at the initial
rate of 100 g per 3 seconds (30 ms per gram). Examples: 200 g = 6 seconds,
500 g = 15 seconds, and 1,000 g = 30 seconds. Feeder 1 uses PWM 200. The
load cell does not start, stop, or extend that window; its readings remain
available for monitoring. Actual dispensed weight is reported as unknown unless
measured independently. The independent cutoff task enforces the planned motor
deadline, and the stop latch can end a run early.

Verification before farm use (NOT RUN on hardware):
- Supervise 100 g, 500 g and 1,000 g timed runs; compare collected mass to the
  initial rate and recalibrate the 30 ms/g estimate for the installed auger.
- Verify the motor stops at the requested deadline and the stop latch ends a run.
- Check hopper telemetry separately with a calibrated scale, if required.
- Confirm results/history arrive once after network recovery.

SQL deployment and physical dispensing have not been performed by the agent.
Results are saved locally before reporting and retried after network failure.
A restart aborts a claimed feeding instead of replaying it. A restart between
cloud claim and local persistence can leave the command processing; inspect
and resolve that command manually, never automatically repeat it. The app shows
the requested grams and planned motor run. Timed results store actual weight as
unknown; no measured mass is inferred from the requested amount.

SQL deployment and physical dispensing have not been performed by the agent.

If Serial Monitor shows `Feed: nan kg`, hopper-level telemetry is unavailable;
timed dispensing can still run because weight is not part of motor control.
The sampling task waits up to 500 ms for an HX711 conversion; timeouts print
DOUT/SCK pin states and saved-setup status. Confirm `Saved scale setup restored`
after a restart. Persistent timeouts require checking HX711 power,
common ground, DOUT to GPIO4 and SCK to GPIO15. A separate diagnostic reports
missing samples versus an unstable weight. Do not bypass these checks or
retare automatically while food is loaded.

## Historical weight-based controller (removed)

The following adaptive PWM, live weight cutoff, settling, and correction-pulse
notes describe the previous Feeder 1 implementation. Current gram requests use
the fixed 30 ms/g motor window described above; scale readings are telemetry only.

Remaining grams = requested grams minus measured hopper weight loss. Stage
selection changes LPWM duty. RPWM stays at zero; both enable pins go low when
the motor stops. PWM uses an explicit 8-bit
resolution. The existing PWM frequency is retained. There is no RPM sensor:
duty is a speed command, not a measured or guaranteed motor RPM.

| Remaining | Stage | PWM / 255 | Operation |
|---|---|---:|---|
| >100 g | Fast | 200 | Timed bulk cycle, then settle |
| >50 through 100 g | Medium | 190 | Short pulses, then settle |
| 20 through 50 g | Slow | 180 | Short pulses, then settle |
| >0 and <20 g | Precision | 170–185 | Short pulses, then settle |
| <=0 g after settling | Target reached | 0 | No new pulse |

These are commissioning defaults, not measured flow or RPM values. Lower duty
may stall an auger under load; the eight-second no-progress protection remains.
The 180-second maximum and target-dependent deadlines are unchanged. When more
than 100 g remains, bulk ON time is 3 seconds plus 10 ms per remaining gram,
capped at 6 seconds: 200 g starts with 5 seconds and 300 g with 6 seconds.
After each run the motor stays off for at least 700 ms, then the controller
checks a fresh one-second stable window. If still far from the target, it starts another
bounded cycle; within 100 g it uses shorter stage pulses. PWM is fixed during each bounded motor window and selected again with
the driver disabled before the next window. A live reading at
20 g remaining stops the motor early. Feed can continue falling after power is
removed; settling and fresh samples measure that loss.
Near the target, short pulses stop early at 20 g remaining and settled readings
decide whether another pulse is needed. Sampling latency, vibration, mechanical
coast and falling feed can cause overshoot; final weight is not guaranteed.
Delivery more than 20 g above target is still reported as failed with the
measured amount. Measure the actual amount and tune only after supervised tests.

After two consecutive settled batches without confirmed cumulative progress,
the controller may add 40 ms to the next pulse. After a third, it may add
80 ms and increase PWM by 5, with duty capped at 200/255. ON time is capped at
100 ms when above 0 through 15 g remains, 120 ms above 15 to below 20 g, 200 ms from 20–50 g,
280 ms above 50–100 g, and 400 ms above 100 g. The normal stage's settling
period and fresh time-based stability check always follow each pulse.

During a bulk run, five fresh readings are checked against the straight-line
trend between the first and last sample. A deviation above 35 g aborts feeding.
This permits a steady falling hopper weight but can still flag uneven flow or
vibration. It cannot detect every sensor fault, including a consistent drift;
check its behavior with actual hardware before relying on it.
Progress is confirmed when two consecutive valid batches show more than 5 g
cumulative loss since the last confirmed point, and the second has not fallen
back more than 2 g from the first. One isolated change will not reset the
eight-second watchdog. A possible progress confirmation temporarily holds the
boost at zero; confirmed progress resets it. Serial output shows the boost,
slow-cycle count and confirmation status. These thresholds do not prove that
small changes are real feed flow. A false
progress indication remains possible; the overall runtime deadline still
applies. Do not use the boost as evidence that an auger blockage is clear.
The eight-second no-progress deadline can be reached before both boost levels
are tried when measurements are slow; it is not extended for boosting.

The HX711 now has its own task, separate from temperature reception and periodic output.
Missing conversions, saturated readings and stale samples remain faults;
unstable batches are rejected, not filtered away. Calibration and the existing
local stability setting are unchanged. Each cycle logs stage, PWM, requested
and actual ON time, minimum settling and total OFF time, hopper weight,
dispensed grams and remaining grams (negative remaining means overshoot).
Failed measurements are logged as unknown.

The driver enable pins are disabled at each stop. PWM is configured only
while the driver is disabled before the next window.
The firmware logs owner-loop, actual enable-pin and stop-call durations
separately and aborts further dispensing if actual ON time exceeds its planned
bound by more than 100 ms or the stop call takes more than 100 ms.
The bulk cycle also checks its planned run and stop-call durations; the overall
dispensing deadline remains active while the motor runs.
This software check runs after a stop attempt: scheduler stalls or a blocked
driver call can still cause an extended pulse, so it is not an independent
hardware cutoff. Investigate any `Motor timing fault` before further operation.
An instantaneous hopper-weight fault now logs its actual reading and baseline.

Serial `stop` latches a software stop request. The active motor loop checks it
every 5 ms after it is parsed; sampling and settling also check it. Serial input
is serviced by the HX711 task. Send `resume` only after the active portion has
stopped to allow new requests; it does not resume the interrupted portion. The
latch is RAM-only and resets on reboot. This is not a physical emergency cutoff
or an app stop button. Feeder 1 previously had no Serial stop command.

Hardware validation: **NOT RUN**. Before unattended use, collect and separately
weigh test portions crossing all four stages, compare measured/actual grams,
check delayed falling feed and low-duty stalls, and exercise stop during ON,
settling and sampling. Verify sensor loss and no-flow still stop the motor.

## Persistent scale setup (Feeder 1 only)

Setup recovery: tare checks raw spread against both the original 4000-count
safety limit and a stricter 0.5 g equivalent calculated using the configurable
nominal 210.71 counts/g in `scale_setup.h`, independent of a potentially bad
saved factor. This nominal gain must be commissioned on the installed scale; it
does not prove 0.5 g accuracy before calibration. Reference calibration retains
the minimum response and 20 g checks and additionally requires spread <= 0.5 g
using the new candidate gain, not the saved one. Tare and calibration collect at
least one second of fresh readings; failure leaves settings unchanged. Negative
gain, saturation/timeout detection and storage verification remain supported.
After calibration, remove and reapply a verified reference mass.

The offset and factor are stored together as a versioned, checksummed record in
ESP32 Preferences (`scale1/config`). Writes happen only for explicit setup,
not on each reading. Saved records are verified before use; missing or invalid
settings disable calibrated telemetry and publish unavailable weight. Scale
setup is optional for timed feeding. The heartbeat still reports saved
calibration readiness because it is used for calibrated feed-level telemetry.
No additional SQL migration is needed beyond the existing three-feeder setup.

One-time setup after uploading this firmware:
1. Make sure there are no queued/running feed commands. Open Serial Monitor at
   **115200 baud**, with **Newline** or **Both NL & CR** selected.
2. Empty the hopper, keeping its normal container and mounting in place.
3. Send `scale tare-empty`. Wait for **Scale settings SAVED**. This explicitly
   confirms the hopper is empty; the software cannot detect food left inside.
4. For calibration, place a verified reference on the platform. For a **1.10 kg**
   reference, send `scale calibrate 1100` (use its actual mass in grams).
   Wait for **Scale settings SAVED**. The existing factor is retained if you
   only tare; calibration verifies scale readings, not timed feed control.
5. Remove the reference and verify near zero, then replace it and verify its
   mass. Send `scale status` to inspect saved configuration.
6. Add food and power-cycle. Expect **Saved scale setup restored** and roughly
   the same weight; do not tare again with food loaded.

Setup is rejected while a motor is running; missing conversions, saturation,
unstable reference readings, and failed storage verification do not silently
create a usable calibration. Missing scale setup disables calibrated telemetry,
but does not block timed feeding. Recalibrate only after checking the empty zero
or changing the mounting/load cell. Erasing
ESP32 flash/NVS removes saved settings and requires empty-hopper setup again.

Validation: native record restore/corruption tests and targeted app tests run
locally. Physical power-cycle, interrupted-save, and dispensing checks are
**NOT RUN**: no hardware was operated. Verify these before farm deployment.

## Historical tolerance-based quantities (removed)

The current firmware no longer controls the motor from requested-versus-measured
weight tolerance. Gram requests use the timed conversion above; actual feed
quantity is unmeasured by this control path.

Feeder 1 accepts whole-gram requests from 20 to 2000 g using the existing
Supabase command queue and HX711 hopper scale. Dispensed grams are initial
hopper weight minus settled current hopper weight. The default tolerance is
**+/-20 g**: 300 g accepts 280 through 320 g, inclusively. A positive measured
loss is required, including for the minimum 20 g request.

The live threshold cuts power at the lower tolerance boundary to leave room
for falling feed. Motor-off settling and a fresh time-based stable window determine
the final quantity. Below the boundary, bounded small pulses and remeasurement
continue; inside the band, no further pulse runs; above it, feeding fails as
Overfed. Existing stale/unstable sensor, no-flow/jam, emergency-stop and total
time limits remain active. Execution faults cannot become Success merely
because a previous measurement was inside the band.

Apply `supabase/tolerance_feed_quantities.sql` after the existing portion
migration. The app displays requested/actual grams and Success, Underfed or
Overfed when a final measurement supports that result. Faults with unknown
weight remain failed with no invented measurement. Feeders 2 and 3 retain
their existing managed-scale/timed firmware controls.

Hardware acceptance: **NOT RUN** (no hardware operated). Separately weigh
300, 500 and 1000 g portions, check falling-feed overshoot, and verify blocked
auger, disconnected HX711 and timeout shutdown before deployment. Pulse and
settling durations depend on the actual auger and must be commissioned.

## Independent motor deadline cutoff

The previous owner loop stopped the motor itself. Its motor-on Serial writes
could wait for the UART buffer/lock; a delayed loop consequently extended ON
time. A reported 6000/6489 ms window proves lateness, but does not by itself
identify the specific blocked call. Command HTTP and claim mutex waits finish
before dispensing; background TLS, sensor tasks and shared Serial output can
still contend for CPU/locks. No hardware trace was available to attribute the
reported 489 ms stall to one operation.

The `motor-cutoff` FreeRTOS task runs on core 1 at priority
`configMAX_PRIORITIES - 2`, checks every scheduler tick and directly disables
both driver enable pins at the window deadline. It never waits on a semaphore,
prints, reads HX711, calls PWM or performs HTTP. Short spinlocks synchronize
GPIO state and sensor snapshots; they are acquired separately. PWM setup is
performed only while disabled. Unused unguarded timed/test motor helpers were
removed so every feeding start uses the cutoff window.

For current gram requests, the task disables the driver at the planned timed
window deadline or when the Serial stop latch is set. Load-cell readings,
no-flow estimates, and target thresholds do not stop or extend the run. The
100 ms actual-window/stop-call timing safeguard remains; a late cutoff latches a
fault. Driver pins are disabled before result serialization or persistence.
Because this path does not weigh delivered feed, `dispensed_grams` is JSON
`null` rather than an invented measurement.

Diagnostics distinguish planned duration, actual enable-pin ON time, owner
elapsed time and stop-call time. Since-boot maxima report PWM setup latency
(per slow setup), HX711 read time, TLS mutex wait, network lock hold time,
sensor snapshot lock/copy time and motor-owner loop gaps. The network metric
includes HTTP/TLS and response handling while holding the lock. Correlate these
with the existing command poll/claim request durations; they do not claim that
a simultaneous network operation necessarily caused a motor delay.

Older native cutoff tests also cover weight-based behavior that the current
timed path no longer uses. Physical timing under blocked UART, TLS load and a
jammed auger: **NOT RUN**. No task-based cutoff can run while scheduling is
globally disabled; verify enable-pin timing on installed hardware before
unattended use.

## App enable/disable feeding

Reapply `supabase/feeder_enable_control.sql`, then upload this firmware and
update the app. Feeder 1 starts with feeding disabled after each boot. Use
**Enable feeding** on its cage control card before dispensing or scheduling
feed. Enable/disable requests apply only while idle and are bound to the
current boot; enabling never starts the motor. A latched Serial `stop` must
still be cleared with `resume` before enabling. Disabling is not an emergency
stop. Older firmware shows an update notice instead of an active control.

Database deployment, firmware compilation, flashing and hardware validation
for this change: **NOT RUN**.

## HX711 stability pipeline

Each standalone firmware folder includes `weight_measurement.h` with adjustable
parameters: median-of-three, 250 ms EMA, 0.3 g display hysteresis with 0.1 g
rounding, 0.5 g raw stability range over at least 1 second and five conversions,
and a 4 second measurement timeout. Stability resets on movement, invalid input
or a 750 ms sample gap. No automatic tare or predictive cutoff is used.

Feeder 1's sole HX711 task publishes calibrated samples and separate
filtered/display and stable values for telemetry. The timed dispensing path does
not wait for those readings and does not use them for motor cutoff or portion
completion. Missing or unstable scale data affects level telemetry only.

Set `weight_measurement::serialDebug` to true to emit optional rate-limited
`raw`, `filt`, `disp`, `stable`, `motor`, `target` and `final` fields (grams).
Feeder 1 prints from its temperature link task about once per second, skipping the
extra line if the serial buffer cannot accept it. `nan` means unavailable or
unconfirmed. Motor state is the software driver-enable state, not measured motion.

Manual hardware verification: **NOT RUN**. Under supervision, measure collected
feed for representative timed requests, check deadline and stop-latch behavior,
and confirm an unavailable scale does not affect the motor window. Scale tare,
calibration, restart persistence, and level telemetry still need separate checks.
No device was flashed or operated for this update.

Verification for this stability update: **PASS** all 12 native firmware test
executables with g++ C++17, including the shared filter and Feeder 1/3 raw-cutoff,
settling and calibration tests. **PASS** ESP32 #1 compilation with Arduino
ESP32 core 3.3.8 (`esp32:esp32:esp32`). Flashing, physical timing, measured
accuracy and cloud end-to-end tests remain **NOT RUN**.
