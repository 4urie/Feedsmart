# Connect FeedSmart mobile to the three feeders

The connection is **mobile app -> Supabase -> the selected ESP32**. Both phone
and controller need internet. They do not have to be on the same Wi-Fi network.
The ESP32-WROOM-32 needs a 2.4 GHz Wi-Fi network.

## 1. Apply the database setup

Open your existing project in Supabase Dashboard -> SQL Editor. Run these files
in this order (copy their contents into the editor):

1. `supabase/add_device_heartbeat.sql`
2. `supabase/connect_three_feeders.sql`
3. `supabase/enable_feeder_realtime.sql`
4. `supabase/feeder_enable_control.sql`

These scripts do not send a feeding command. The second adds readiness fields,
allows signed-in users to read command results, and validates feeder routing.
It prevents a second request while the same device has a pending/processing
command. Different ESP32s remain independent.

Keep the existing base schema, cage records and user accounts. Do not rerun the
demo seed or replace the database. The app uses the same project as the prepared
firmware. Database migrations have been prepared locally, not applied remotely.

## 2. Upload the cloud firmware

Upload `firmware/FeedSmart_ESP32_2/FeedSmart_ESP32_2.ino` to ESP32 #2 and
`firmware/FeedSmart_ESP32_3/FeedSmart_ESP32_3.ino` to ESP32 #3. Keep each folder's
`config.h`, `secrets.h` and `tls_ca.h` alongside the sketch.

Both local folders have cloud enabled and use the existing project's Wi-Fi
settings and Supabase configuration. Credentials are in **Git-ignored
`secrets.h`**, not in `config.h`. Check these settings if the network has changed.
On another checkout, copy `secrets.example.h` to `secrets.h` and fill it in.
Never share the Wi-Fi password or use a Supabase service-role key here.

The public `tls_ca.h` contains GTS Root R4. The project's HTTPS hostname and
certificate chain were checked with this root. TLS verification stays enabled.
NTP time synchronization must succeed before HTTPS requests can work.

ESP32 #2 uses the ESP_SSLClient 3.1.3 Arduino library for certificate-verified
software TLS. Install it through the Arduino Library Manager before compiling.
All three feeders try regular Wi-Fi first, then the phone hotspot automatically.
Configure the profiles using the instructions below. Leave Arduino's erase-all-flash
option disabled to preserve saved scale calibration and configuration.

Serial Monitor: **115200 baud**, **Newline**. Send:

```text
status
```

Look for Wi-Fi connected and a heartbeat message with HTTP **200, 201 or 204**.
If you see HTTP 400, check that the new database columns exist; 401/403 suggests
credentials or policy setup. `status` now shows the UTC clock, Wi-Fi signal,
free memory and Supabase DNS lookup. A heartbeat of **-103** means the clock
has not synchronized through NTP; **-1** is an HTTPS connection failure and
indicates a connection failure. **-101** means cloud setup is incomplete,
**-102** means Wi-Fi dropped, and **-104** means the URL could not be opened.
If DNS fails, check internet access and DNS on that board's Wi-Fi network.
Do not switch off certificate verification to hide an HTTPS error.

On ESP32 #2, the startup software AES self-test must pass. To test the same
cloud connection without running a motor, send `stop` and then `cloudcheck`.
HTTP 200 and a JSON array indicate a successful authenticated read; heartbeat
success is checked separately. The older `tlscheck`, `tlsprobe`, and
`cryptocheck` commands test the original hardware-accelerated TLS path, so
their results do not indicate whether the software TLS connection works.

If ESP32 #2 repeatedly reports TLS `-30592` after stopping the motor, its
diagnostic sketch supports `tlscheck`. Send `stop`, then `tlscheck` from the
Serial Monitor. It tests the project with the default TLS settings, the project
with HTTP/1.1 ALPN, and a separate Google HTTPS host using the configured CA.
It reports the configured project hostname, core version, chip revision and
largest free memory block; it does not send the Wi-Fi password or API key.
The tests take up to about one minute and never operate a motor. A control host
can change its certificate chain, so its result must be interpreted alongside
the project tests. Keep the motor power off during troubleshooting.

For a deeper TLS handshake trace on ESP32 #2, send `stop` followed by
`tlsprobe`. This performs a separate verified handshake using the configured
project hostname, and reports whether that hostname appears in the first
ClientHello write. When a plaintext TLS alert is visible, it reports the alert
level and description number. A fragmented ClientHello or encrypted alert can
prevent capture, so absent trace details are not proof that the hostname or
alert was missing. The probe sends no API key and does not run a motor.

If the peer reports alert 20 (`bad_record_mac`), `cryptocheck` runs public
known-answer tests for SHA-256, HMAC, AES, AES-GCM, P-256 and X25519 without
network traffic. Each is run five times. A failure can indicate an issue in the
test, library, board or power; a pass does not rule out an intermittent fault.
`tlsprobe p256` performs the same verified project handshake restricted to
P-256, so its result can be compared with the default `tlsprobe`. These commands
require the feeder to be disarmed. They do not change calibration or credentials.

## Automatic hotspot fallback (all three feeders)

Each sketch folder uses private, Git-ignored `secrets.h` for regular Wi-Fi and
Supabase, plus `hotspot_secrets.h` for `HOTSPOT_SSID` and `HOTSPOT_PASSWORD`.
Copy the corresponding example headers if the private files are absent. Use the
same hotspot profile in all three folders. Never paste credentials into chat.
Feeder 1 prefers Wi-Fi saved through the app; its optional `WIFI_SSID` and
`WIFI_PASSWORD` in `secrets.h` are used if no saved profile exists. Its setup
portal opens if neither a regular profile nor a hotspot is configured.

Upload each updated sketch once to its matching ESP32, keeping all-flash erase
disabled. After that, network switching requires no flag changes or re-upload.
Enable a 2.4 GHz phone hotspot with mobile data before powering the feeders.
Each tries regular Wi-Fi for 15 seconds, then the hotspot for 15 seconds, and
repeats while offline. Empty or example SSIDs are skipped. A connected network
is retained until it disconnects; reboot to prefer regular Wi-Fi again.
Feeder 2 and 3 retry network connections only while their motor state is idle.

Fallback detects Wi-Fi disconnection, not loss of internet on a connected
network. If a router remains connected but has no internet, turn that router
off or take the feeders out of its range so they can use the hotspot.
The app and feeders still need internet access to Supabase.

Serial Monitor at 115200 shows the attempted and connected profile without
printing passwords. Confirm all three appear online in the app. Feeders 2 and 3
require Enable feeding again after reboot.

Build verification (2026-10-30): all three sketches compiled successfully with
Arduino CLI, ESP32 core 3.3.8, and `esp32:esp32:esp32` (ESP32 Dev Module).
Program storage: Feeder 1 87%, Feeder 2 91%, Feeder 3 84%.

Verification on hardware: **NOT RUN**. Before the defense, with motor power off,
check regular Wi-Fi startup, hotspot-only startup, loss of regular Wi-Fi, loss
of both networks followed by hotspot restoration, and successful heartbeats
from all three devices. Also verify Feeder 1's saved Wi-Fi and first-time setup.

Feeders 2 and 3 remain disarmed after every boot. After applying the fourth SQL
script, uploading the new sketches and installing the app, open the assigned
cage or Feeding page and select **Enable feeding** or **Disable feeding**.
The app shows the state only after the controller heartbeat confirms it. The
button requests a state change; it does not dispense feed. A request expires in
45 seconds and is tied to the current boot, so an old request cannot arm a
restarted board. Changes are allowed only while no feeding command is pending
or processing. Disable is not an emergency stop: use the physical/Serial stop
procedure for an active motor. Each controller requires explicit enable after
reboot.

Scale calibration and mode are optional for feeding. If a scale is used for
feed-level telemetry, confirm its setup (`mode 2 hopper` or `mode 2 tray`, with
`3` on board #3). Configuration commands require `stop` first. Serial `arm`
remains available as a local alternative. `status` displays calibration, mode
and arm state. Heartbeats publish these to the app.

For an idle, disarmed bench test with the motor power off, confirm that each
button changes only its assigned board's reported armed state, then reboot and
check that it returns to disarmed. Check a request while offline expires rather
than enabling later. A supervised motor test must be separately authorized.
This is NOT RUN on hardware by the code change. The existing fleet uses a shared
Supabase anon credential, not per-device authentication; protect database access
and replace it with per-device credentials before treating command acknowledgements
as proof of device identity.

Calibration remains available through Serial for feed-level telemetry. It is
optional for feeding: all three ESP32 controllers convert requested grams to a
motor window at the initial rate of 100 g per 3 seconds. Actual dispensed weight
is not measured by this control path. ESP32 #1 also uses the time-based control.

## 3. Install the updated mobile app

From the project directory, build with `flutter build apk --debug` and install
`build/app/outputs/flutter-apk/app-debug.apk` on the Android phone, or deploy the
updated app using your usual Flutter workflow. A previously installed APK does
not automatically receive these source-code changes.

Sign into your existing FeedSmart account. The dashboard now lists connection
status for all three feeders. Heartbeats normally arrive every 10 seconds after Wi-Fi and time sync;
status updates automatically, including during feeding. Missing heartbeats
expire after 30 seconds; the refresh button remains available for troubleshooting.

## 4. Assign each feeder to a cage

As an account with cage-edit permission, open **Cages -> the intended cage ->
Assign feeder** (the edit icon). Select its feeder and save:

| App selection | Stored feeder ID | Controller |
|---|---|---|
| Feeder 1 | `feeder1` (existing `feeder_1` also recognized) | `esp32_1` |
| Feeder 2 | `feeder_2` | `esp32_2` |
| Feeder 3 | `feeder_3` | `esp32_3` |

Each feeder can be assigned to one cage. The app waits for the save to succeed.
The device ID is resolved automatically from that assignment; an unknown feeder
never falls back to ESP32 #1. Do not upload one board's identity to another.

## 5. Send a first portion from the phone

With the feeder clear and enabled, open its cage. Its control card must show
Online and no setup/busy message. Start with **50 g** and tap **Dispense feed**.
All three controllers convert grams to a motor run using the initial rate of
100 g per 3 seconds; load-cell calibration is not required.

Watch the status change **Waiting for feeder -> Feeding -> Last feeding completed**.
Completion comes from the ESP32's database update; the app does not infer it
from a timer. Compare collected mass on another scale to tune the initial rate.
Actual weight is not measured by the control path. A failed result means
checking feed supply and the controller before retrying.
If sending fails or connectivity drops, refresh status before resending: the
first request may have arrived even if its acknowledgement was lost.

The same controls appear in Feed Analytics. Different boards can run at the
same time if the PSU and wiring support it. An existing pending/processing
request blocks another request to that same board, including from a second phone.

## Troubleshooting and current limits

- **Online but setup message:** update to time-based firmware, enable feeding,
  and refresh after the next heartbeat. Scale calibration and mode are optional.
- **Offline:** check controller power and Wi-Fi, then `status` and heartbeat
  response codes. An active portion can keep running locally during Wi-Fi loss.
- **Status unavailable:** verify the database migration, login and internet.
- **Waiting forever:** check the controller is armed and polling. Old pending
  commands remain queued after disconnect. Inspect old records before arming.
- **Processing after a restart:** do not blindly send another portion. The
  controller normally reports failure from its saved command; a lost claim
  response can require manual inspection of that command in Supabase.
- **Can't assign feeder:** the base schema permits cage changes to admins;
  sign in with the appropriate account. Another cage may already use it.

New feeding requests require a fresh connection. There is no offline firmware
scheduler. Existing app schedules are checked while the app runs and now use
the saved cage-to-device assignment. Closing the app is not a reliable scheduler.
Commands use a target amount converted at 100 g per 3 seconds. Reported
completion does not include measured grams or prove consumption by an animal.

## Sources

- [Supabase row-level security](https://supabase.com/docs/guides/database/postgres/row-level-security)
- [ESP32 module Wi-Fi specifications](https://www.espressif.com/en/products/modules/esp32)
- [Google Trust Services root certificate](https://pki.goog/repo/certs/gtsr4.pem)

## Fast online/offline status (10-second heartbeat)

Deploy the migration above and install the updated app together with firmware
`single-feeder-cloud-1.4` on controllers 2/3 and `feedsmart-time-1.0` from
`firmware/FeedSmart_ESP32_1/FeedSmart_ESP32_1.ino` on controller 1. Preserve local secrets,
calibration, and the existing Wi-Fi configuration. Do not erase flash.

Heartbeat HTTPS now runs on a background FreeRTOS task. Controllers 2/3 copy
readiness into a queue; the heartbeat task never reads the scales, writes motor
pins, or changes feeding state. TLS requests are serialized to limit memory
pressure. The main loop still controls all motor timing and command execution.
Controller 1 also sends heartbeats independently of its timed feeding delay.

Supabase Realtime updates the app after a device or command change. The local
clock marks the feeder offline once its last heartbeat is 30 seconds old,
including during feeding. A 10-second fallback read recovers missing events.
No paid-plan feature is required, but normal Supabase quotas still apply.

Deployment/live validation is NOT RUN by the coding change. Before using feed:
- With motors disarmed, confirm heartbeat HTTP success roughly every 10 seconds.
- Confirm all three feeders become online and the displayed identities match.
- Unplug an idle controller and check that only that feeder goes offline around
  20?31 seconds later; reconnect and check automatic recovery.
- In a supervised feeding test, verify heartbeats continue while the motor runs
  for the requested time. Confirm scale state does not change the motor window.
  Check free heap and resets,
  particularly on controller 2 with software TLS.
- Disconnect the phone network and reconnect; verify status recovers and cached
  online status does not remain indefinitely. Repeat after backgrounding the app.

The migration and firmware sources are prepared locally; they are not applied
or uploaded automatically. The app accepts gram commands only from the listed
time-based firmware versions.
