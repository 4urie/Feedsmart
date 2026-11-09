# ESP32 #1 - Feeder 1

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
uses 200 ms pulses (60 ms within 100 g of target), and settles for 400 ms before
averaging five fresh samples, allowing up to four seconds for slower conversions.
The motor remains off throughout sampling. A spread above 30 g aborts. Target tolerance is
10 g; these defaults need commissioning with actual feed and motor flow.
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
missing samples versus a weight spread over 30 g. Do not bypass these checks or
retare automatically while food is loaded.

## Persistent scale setup (Feeder 1 only)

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
