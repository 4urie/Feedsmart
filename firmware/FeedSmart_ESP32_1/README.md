# ESP32 #1 - Feeder 1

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

Temperature and weight sample independently about ten times per second and
print to Serial Monitor once per second. Cloud uploads use a shared snapshot every five seconds
when the main loop is available; network requests and feeding can delay uploads.
Snapshots older than one second are skipped.

Feeder 1's load-cell factor is approximately 210.71, corrected from 431 using
the reported 1.32 kg reading for a 2.70 kg reference. The scale restores saved settings on startup without taring. After explicitly
taring the empty platform with `scale tare-empty`, place the
2.70 kg reference on the platform and check Serial Monitor, then remove it and
check that the reading returns near zero. This correction still needs hardware
verification; it assumes the reference was measured after an empty-platform tare.

See the [mobile connection guide](../../docs/hardware/mobile-app-connection.md).

## Automatic Wi-Fi fallback

Regular Wi-Fi is tried first, then the phone hotspot after 15 seconds. Set the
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
1. Apply `supabase/feeder1_weight_portions.sql` after the existing database setup.
   This cancels old pending Feeder 1 commands. Do this while the feeder is idle.
2. Upload this sketch (`feedsmart-weight-1.0`) to Feeder 1. Perform the one-time saved-scale setup below before adding feed.
   Later restarts restore the saved zero even with food in the hopper.
3. Rebuild/restart the app. Open a cage assigned to Feeder 1, select **500 g**
   for half a kilogram, and tap **Dispense feed**.

The controller accepts 20-2000 g, checks available feed with a 20 g reserve,
uses timed adaptive PWM cycles followed by settling and averaging five fresh
samples, allowing up to four seconds for
sampling. A settled batch spread above 35 g triggers one fresh retry after 500 ms with the motor
off. A second unstable batch aborts; missing, stale or invalid samples abort
without a retry. Stop requests and the overall deadline remain active during
the retry wait and both sampling attempts. Completion requires measured delivery
to reach the requested target; permitted tolerance is +/-20 g. These defaults need
commissioning with actual feed and motor flow.
It stops on scale failure, added weight, no progress for eight seconds, or a
target-dependent dispensing deadline: 30 seconds minimum, estimated at 2 g/s
overall (including motor-off sampling), and capped at 180 seconds. For 250 g
this is 125 seconds. This commissioning estimate uses the observed 95 g in about
34 seconds, not the auger's motor-on rate; verify actual collected feed and tune
only from measured results. The eight-second no-progress stop still applies.
Live readings can stop a pulse early at the target threshold, followed by a
settled measurement; sample latency, feed in the chute, and vibration mean an
exact instantaneous stop at the physical target cannot be guaranteed. Amounts exceeding tolerance are reported as failed,
with measured delivery preserved. A timeout is a partial failure, never success.
Other feeders retain their existing controls.

Results are saved locally before reporting and retried after network failure.
A restart aborts a claimed feeding instead of replaying it. A restart between
cloud claim and local persistence can leave the command processing; inspect
and resolve that command manually, never automatically repeat it. The app shows
completion/failure and last measured grams; the database records measured
amounts in feeding history. Live gram-by-gram progress is not uploaded.

Verification before farm use (NOT RUN on hardware):
- Save the empty-hopper tare; verify a reference weight, then load actual feed.
- Power-cycle with food still loaded: confirm saved setup restores and weight
  remains close to its pre-restart reading; motor must remain off.
- Catch and independently weigh 250 g and 500 g portions; tune pulse widths and
  settling time if overshoot or vibration exceeds tolerance.
- Verify insufficient-feed rejection, unplugged scale, blocked food flow,
  Wi-Fi loss, and restart behavior under controlled conditions.
- Confirm results/history arrive once after network recovery.

SQL deployment and physical dispensing have not been performed by the agent.

If Serial Monitor shows `Feed: nan kg`, amount control keeps the motor off.
The sampling task waits up to 500 ms for an HX711 conversion; timeouts print
DOUT/SCK pin states and saved-setup status. Confirm `Saved scale setup restored`
after a restart. Persistent timeouts require checking HX711 power,
common ground, DOUT to GPIO4 and SCK to GPIO15. A separate diagnostic reports
missing samples versus a weight spread over 35 g. Do not bypass these checks or
retare automatically while food is loaded.

## Adaptive dispensing (Feeder 1)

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
checks five fresh readings. If still far from the target, it starts another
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
period and five-sample stability check always follow each pulse.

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
slow-cycle count and confirmation status. With a 35 g stability-spread limit,
these thresholds do not prove that small changes are real feed flow. A false
progress indication remains possible; the overall runtime deadline still
applies. Do not use the boost as evidence that an auger blockage is clear.
The eight-second no-progress deadline can be reached before both boost levels
are tried when measurements are slow; it is not extended for boosting.

The HX711 now has its own task, separate from MLX I2C reads and periodic output.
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

Setup recovery: tare checks raw spread against a fixed 4000-count setup limit
(about 19 g at the installation's nominal gain), independent of the saved gain.
Reference calibration checks stability using the newly calculated gain, not
the old one. A bad saved gain can therefore be recalibrated without erasing NVS.
The reference must change the ADC by at least 100 counts and ten times the batch
spread; its spread must also be at most 20 g at the candidate gain. Negative
gain is supported. Timeouts, saturation and storage verification remain faults.
Serial setup output reports raw mean, spread, reference change and candidate
gain to help distinguish poor response from noise. These checks do not prove
correct mounting or calibration; remove/reapply a verified weight afterward.
The fixed tare threshold needs verification on the installed hardware. Feeding
stability checks are unchanged. If recovery is needed, upload, tare the EMPTY
hopper, then ADD a known reference and run `scale calibrate <grams>`.

The offset and factor are stored together as a versioned, checksummed record in
ESP32 Preferences (`scale1/config`). Writes happen only for explicit setup,
not on each reading. Saved records are verified before use; missing or invalid
settings block portions and publish unavailable weight. The app displays
**Scale setup required** until the heartbeat reports saved calibration ready.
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
   only tare; calibration is recommended to verify portion accuracy.
5. Remove the reference and verify near zero, then replace it and verify its
   mass. Send `scale status` to inspect saved configuration.
6. Add food and power-cycle. Expect **Saved scale setup restored** and roughly
   the same weight; do not tare again with food loaded.

Setup is rejected while a portion is running; missing conversions, saturation,
unstable reference readings, and failed storage verification do not silently
create a usable calibration. Missing storage keeps feeding blocked. Recalibrate
only after checking the empty zero or changing the mounting/load cell. Erasing
ESP32 flash/NVS removes saved settings and requires empty-hopper setup again.

Validation: native record restore/corruption tests and targeted app tests run
locally. Physical power-cycle, interrupted-save, and dispensing checks are
**NOT RUN**: no hardware was operated. Verify these before farm deployment.

## Tolerance-based custom quantities

Feeder 1 accepts whole-gram requests from 20 to 2000 g using the existing
Supabase command queue and HX711 hopper scale. Dispensed grams are initial
hopper weight minus settled current hopper weight. The default tolerance is
**+/-20 g**: 300 g accepts 280 through 320 g, inclusively. A positive measured
loss is required, including for the minimum 20 g request.

The live threshold cuts power at the lower tolerance boundary to leave room
for falling feed. Motor-off settling and five fresh stable samples determine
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

The task also stops on the lower tolerance boundary, stale/invalid samples,
hopper weight faults, no confirmed flow for 8 s, total dispensing deadline,
and the Serial stop latch. Motor-off settling and stable five-sample checks
still decide completion and controlled correction pulses. A normal completed
window does not fail merely because the owner loop resumes late. The original
100 ms actual-window/stop-call timing safeguard is unchanged; a late cutoff
latches a fault and prevents further windows during that portion. Driver pins
are disabled before diagnostic output, result serialization or persistence.
Unknown final measurements are printed as `actual weight unknown` and sent as
JSON `null`, never as a numeric NaN or an invented measured quantity.

Diagnostics distinguish planned duration, actual enable-pin ON time, owner
elapsed time and stop-call time. Since-boot maxima report PWM setup latency
(per slow setup), HX711 read time, TLS mutex wait, network lock hold time,
sensor snapshot lock/copy time and motor-owner loop gaps. The network metric
includes HTTP/TLS and response handling while holding the lock. Correlate these
with the existing command poll/claim request durations; they do not claim that
a simultaneous network operation necessarily caused a motor delay.

Native cutoff policy tests cover deadline cutoff despite a stalled owner,
actual overruns, tolerance cutoff, no flow, invalid/stale scale, emergency
stop, total deadline and millis rollover. Physical timing under blocked UART,
TLS load, disconnected scale and a jammed auger: **NOT RUN**. No task-based
cutoff can run while interrupts/scheduling are globally disabled; verify
enable-pin timing on the installed hardware before unattended use.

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
