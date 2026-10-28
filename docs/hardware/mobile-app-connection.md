# Connect FeedSmart mobile to the three feeders

The connection is **mobile app -> Supabase -> the selected ESP32**. Both phone
and controller need internet. They do not have to be on the same Wi-Fi network.
The ESP32-WROOM-32 needs a 2.4 GHz Wi-Fi network.

## 1. Apply the database setup

Open your existing project in Supabase Dashboard -> SQL Editor. Run these files
in this order (copy their contents into the editor):

1. `supabase/add_device_heartbeat.sql`
2. `supabase/connect_three_feeders.sql`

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

Serial Monitor: **115200 baud**, **Newline**. Send:

```text
status
```

Look for Wi-Fi connected and a heartbeat message with HTTP **200, 201 or 204**.
If you see HTTP 400, check that the new database columns exist; 401/403 suggests
credentials or policy setup. `status` now shows the UTC clock, Wi-Fi signal,
free memory and Supabase DNS lookup. A heartbeat of **-103** means the clock
has not synchronized through NTP; **-1** is an HTTPS connection failure and
prints the underlying TLS error. **-101** means cloud setup is incomplete,
**-102** means Wi-Fi dropped, and **-104** means the URL could not be opened.
If DNS fails, check internet access and DNS on that board's Wi-Fi network.
Do not switch off certificate verification to hide an HTTPS error.

Feeding remains disarmed after every boot. If scales are mounted and calibrated,
confirm the correct mode (`mode 2 hopper` or `mode 2 tray`, with `3` on board #3),
then send `arm`. Configuration commands require `stop` first. `status` displays
calibration, mode and arm state. Heartbeats publish these to the app.

Calibration remains through Serial in this version. If you only checked raw
load-cell output, complete mounted calibration before attempting a portion.
ESP32 #1 continues using its existing duration-based firmware.

## 3. Install the updated mobile app

From the project directory, build with `flutter build apk --debug` and install
`build/app/outputs/flutter-apk/app-debug.apk` on the Android phone, or deploy the
updated app using your usual Flutter workflow. A previously installed APK does
not automatically receive these source-code changes.

Sign into your existing FeedSmart account. The dashboard now lists connection
status for all three feeders. Heartbeats can take around 30 seconds to appear;
use the refresh button if needed. Connection freshness allows for a 90-second
feeding cycle that temporarily pauses networking.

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

With the feeder clear and scale calibrated, open its cage. Its control card
must show Online and no setup/busy message. For Feeder 2 or 3, start with **50 g**
and tap **Dispense feed**. For Feeder 1, the control remains duration in seconds.

Watch the status change **Waiting for feeder -> Feeding -> Last feeding completed**.
Completion comes from the ESP32's database update; the app does not infer it
from a timer. Check the actual portion on another scale. A failed result means
checking feed supply, scale stability and the controller before retrying.
If sending fails or connectivity drops, refresh status before resending: the
first request may have arrived even if its acknowledgement was lost.

The same controls appear in Feed Analytics. Different boards can run at the
same time if the PSU and wiring support it. An existing pending/processing
request blocks another request to that same board, including from a second phone.

## Troubleshooting and current limits

- **Online but setup message:** verify mounted calibration, hopper/tray mode,
  then `arm`; refresh after the next heartbeat.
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
Per-feeder live weights, measured actual grams in cloud history and mobile
calibration are not implemented by this connection update. Commands use a target
amount; reported completion does not prove consumption by an animal.

## Sources

- [Supabase row-level security](https://supabase.com/docs/guides/database/postgres/row-level-security)
- [ESP32 module Wi-Fi specifications](https://www.espressif.com/en/products/modules/esp32)
- [Google Trust Services root certificate](https://pki.goog/repo/certs/gtsr4.pem)
