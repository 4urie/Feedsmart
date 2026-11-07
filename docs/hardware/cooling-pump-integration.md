# ESP32 #1 water-cooling integration

This implements explicit **Start Cooling (1?20 seconds)** and **Stop Cooling** on
GPIO 13. It does not enable automatic temperature-triggered operation. The
temperature recommendations in the app are not pump commands. Start/Stop is the
commissioning scope; no continuous-running or unattended cycle is provided.

## Wiring modes

- **Interlocked (default template):** `COOLING_MOSFET_ONLY=0`. Requires verified
  independent cutoff hardware, GPIO35 armed feedback, and
  `COOLING_HARDWARE_VERIFIED=true` before enabling database commissioning.
- **MOSFET-only (this installation):** `COOLING_MOSFET_ONLY=1` in the ignored
  local `cooling_config.h`. GPIO13 drives the existing MOSFET trigger, with common
  signal ground. Leave GPIO35 unconnected. `COOLING_HARDWARE_VERIFIED` remains
  false because no independent cutoff has been verified. The five-second limit
  is software only: a frozen ESP32 or shorted MOSFET can leave the pump running.
  Use supervised operation with a readily accessible physical power disconnect.

Both modes retain fresh water above 10%, authenticated operator commands,
validated TLS, explicit database enable, connection-loss shutdown, and no
automatic restart. Do not jumper GPIO35 to simulate a cutoff.

### Update this existing MOSFET-only installation

1. Run the full updated `supabase/cooling_control.sql` in Supabase SQL Editor.
   It is rerunnable, preserves the controller token, and adds wiring-mode and
   server-time reporting. It does not enable cooling or issue a command.
2. Upload `firmware/FeedSmart_ESP32_1/FeedSmart_ESP32_1.ino` with the local
   `#define COOLING_MOSFET_ONLY 1`. Keep pump power disconnected while uploading.
   Expect `Cooling: MOSFET-only mode, GPIO13; GPIO35 unused` in Serial Monitor.
3. Wait for a fresh OFF report with `control_mode='mosfet_only'` and
   `hardware_ready=true`. The legacy field `hardware_ready` now means the
   configured output path is ready; in MOSFET-only mode it does not claim that
   a physical cutoff exists. Send Stop if needed to clear an old fault/command.
4. Run `supabase/enable_mosfet_cooling.sql`. This enables operator requests only
   after a fresh OFF report in the correct mode; it does not start the pump.
5. Rebuild/restart the Flutter app and refresh cooling status. The updated app
   uses server time plus elapsed request time, so an incorrect phone/PC clock
   cannot by itself mark fresh reports stale. Old reports still expire at 10 s.
6. With fresh water readings and the existing pump wiring checked, use a
   supervised Start/Stop test. Start lasts at most five seconds while the control
   task runs. Confirm actual stopping locally; an app report is not flow feedback.

The independent-cutoff installation and commissioning phases below apply to
**interlocked mode**. Shared networking and troubleshooting notes apply to both.

## Phase 1: independent power shutoff - interlocked mode, NOT VERIFIED

The default interlocked template and database ship with commissioning disabled. Do not connect or
enable pump power until this phase is complete. No hardware was operated during
implementation. A successful compilation or software test is not commissioning.

Have a suitably qualified person install and verify all of the following:

- An independent, non-retriggerable timed disconnect in the pump's power path,
  set to cut power within **10 seconds or less** even if GPIO 13 stays HIGH, the
  MOSFET fails short, Wi-Fi disappears, or the ESP32 stops executing entirely.
  It must fail OFF on power loss and require physical re-arming after a trip.
  It must not be maintained indefinitely by repeated ESP32 pulses. A second
  software timer, a watchdog on the same ESP32, or an ordinary pressure switch
  does **not** satisfy this requirement.
- A readily accessible physical emergency power cutoff and appropriately rated
  wiring, fuse and switching contacts, selected for the pump's DC motor inrush.
  The reported pump is 12 V, about 6 A/70 W, with an automatic pressure switch;
  its pressure switch is not a substitute for the independent runtime cutoff.
- A hardware pull-down on the MOSFET trigger so reset/bootloader/USB disconnect
  cannot float it HIGH. Verify actual OFF behavior during reset and power-up.
- Isolated **3.3 V maximum** feedback from the independent shutoff's armed state
  to **GPIO 35**, with an external pull-down. GPIO35 has no internal pull-down.
  High means armed; low means cut off/unarmed. Do not tie it permanently HIGH,
  and never put 12 V on an ESP32 input. The feedback is an interlock signal;
  the independent device must interrupt pump power without ESP32 cooperation.
- Confirm the pump's actual duty cycle, pressure protection, hose/nozzle rating,
  supply capacity, and motor transient suppression with its documentation.
  The five-second software cap is an initial engineering limit, not a
  manufacturer-approved duty rating or proof of livestock cooling effectiveness.

Existing connections remain GPIO13 → MOSFET PWM+/TRIG, ESP32 GND → signal GND,
external 12 V supply → driver → pump. Add the independent disconnect in series
with the pump power circuit so it cannot be bypassed by a failed MOSFET.

First verify the independent cutoff with an appropriate dummy load and the
pump disconnected: sustained trigger, repeated triggers, MCU halted, MCU reset,
and loss of interlock wiring must not permit an unlimited run. Record the
measured cutoff time and hardware used. A software test cannot establish these
properties. Keep the pump isolated until the electrical verification passes.

## Phase 2: Supabase, without enabling the pump

1. Apply `supabase/cooling_control.sql` after the existing schema/migrations.
   It creates a separate command/status path because feeding tables permit
   broad legacy device access. It does not modify feeding commands or RLS.
2. Only active `admin` and `caretaker` accounts can call `request_cooling` or
   read cooling status. Direct client writes are revoked. Anonymous requests
   cannot start/stop cooling. The device uses a separate secret for its
   `cooling_exchange` RPC; the public Supabase key alone is insufficient.
3. Obtain the trusted PEM root CA for the project's HTTPS hostname. Verify its
   source and validity. The cooling client validates TLS and has no insecure
   fallback. Do not copy a CA from an unrelated endpoint just to clear an error.
4. Generate a private device config, without printing its token:

   ```powershell
   python scripts/provision_cooling.py --ca-file C:\path\to\trusted-root.pem
   ```

   This writes ignored `firmware/FeedSmart_ESP32_1/cooling_config.h`, with
   `COOLING_HARDWARE_VERIFIED = false`, and prints SQL containing only the token's
   SHA-256 digest. Execute that SQL in Supabase SQL Editor. Never share or commit
   the token or put a service-role key in firmware. The script refuses to
   overwrite an existing config. Rotate a lost token and keep commissioning OFF.
5. Realtime publication includes `cooling_status` and `cooling_commands`; the app
   also polls every two seconds. Its server-based clock marks reports stale after ten
   seconds even when no new realtime event arrives.

The controller credential is a bearer secret stored locally on the ESP32; a
person extracting firmware can compromise it. Secure provisioning, physical
access control and rotation are still required. Existing feeding/sensor device
authentication is not changed or strengthened by this migration.

## Phase 3: firmware and app, with pump isolated

### Troubleshooting an offline controller

`cooling_status.reported_at IS NULL` means no report has been accepted; the
initial ERROR/false values do not describe a measured pump fault. Heartbeats
are separate: mobile device presence comes from `public.devices.last_seen_at`.

- `HTTP -1` is a transport/connect failure, not a database response. Check
  internet access on the ESP32's Wi-Fi, Supabase URL, clock synchronization,
  and trusted CA. Updated firmware logs the transport description, RSSI and
  free heap; a negative result alone cannot identify DNS versus TCP/TLS failure.
- Intermittent `HTTP -1` between successful heartbeats does not by itself
  prove that Wi-Fi disconnected. ESP32 #1 now serializes cloud requests to
  avoid concurrent TLS handshakes, closes connections after each request,
  and disables station power saving. The network lock is released during
  feeding and never taken by the pump-control task. Waiting or failed requests
  do not extend the cooling runtime or freshness limits.
- Look for `WiFi disconnected: reason=...` to identify an actual station
  disconnection. Heartbeat/cooling failures also report Wi-Fi status and the
  secure client's TLS error. Record those lines after uploading the updated
  sketch; never share credentials. These diagnostics distinguish transport
  failures from lost Wi-Fi without assuming a cause from RSSI alone.
- `MLX90614 temperature read invalid` identifies a temperature/I2C read failure,
  separate from the water distance and cloud transport messages.
- `HTTP 400` means the API responded but rejected the exchange. Updated firmware
  prints known RPC errors without exposing credentials. For `Invalid controller
  credential`, recover the SQL for the **existing** local token:

  ```powershell
  python scripts/provision_cooling.py --existing
  ```

  Execute its digest-only SQL in the matching Supabase project's SQL Editor.
  This keeps commissioning disabled and does not rotate or print the token.
  The uploaded firmware must use this same local config. For other failures,
  inspect Supabase API/Postgres logs; do not guess from the HTTP status alone.
- `Water sensor: no echo` means GPIO34 saw no echo within 30 ms. Check the
  sensor's power, common ground, GPIO32 trigger/GPIO34 echo wiring, signal-level
  compatibility and mounting/range against its datasheet. This is not fixed by
  changing the 21 cm full / 57 cm empty calibration. Invalid water blocks Start.
- `hardware_ready=false` and `commissioned=false` keep Start locked even after
  networking is fixed. Follow the commissioning phases; do not bypass the
  interlock or substitute a made-up water reading.

Read-only checks in Supabase SQL Editor:

```sql
select device_id, online, last_seen_at from public.devices
where device_id = 'esp32_1';
select device_id, state, reason, output_on, hardware_ready, commissioned,
       reported_at from public.cooling_status where device_id = 'esp32_1';
```

Expected communication recovery: heartbeat HTTP 200/201/204 and advancing
`last_seen_at`; cooling reports with advancing `reported_at`. Neither proves
the physical pump works or that commissioning has passed.

Use ESP32 Arduino core 3.3.8 and ArduinoJson 7.x, plus the existing libraries.
Upload the normal `FeedSmart_ESP32_1.ino`, not the earlier alternating test sketch.
The pump pin is forced LOW before other setup, and a new 128-bit boot ID is
generated for every boot. No previous cooling operation resumes after reset.

The controller has three independent paths:

- Existing feeding, RFID, temperature, water, Wi-Fi setup and heartbeat behavior.
- A high-priority pump-control task runs every 10 ms, with no HTTP requests,
  sensor reads or feeding delays. It owns GPIO13 after initialization.
- A separate cooling network task exchanges commands/reports over verified TLS.
  Its requests have timeouts; blocked networking does not extend pump runtime.

Pump-control transitions are OFF → STARTING → RUNNING → STOPPING → OFF.
Failures transition to ERROR with GPIO LOW. A Stop request clears the error
after disabling the output. Local shutdown occurs on Wi-Fi loss, an invalid or
rejected cloud response, no fresh cloud response for six seconds, an open hardware interlock,
or low/invalid/stale water. The hardware-interlock condition applies only in
interlocked mode. Water must exceed 10% and be sampled within 15 seconds.
No automatic restart occurs after those failures. A fresh accepted Start is
required. Feeding can continue; if its main-loop delay prevents water sampling,
cooling fails closed instead of assuming the water reading is still current.

The selected duration (up to 20 seconds) is measured with a monotonic elapsed counter, including wrap
handling. Duplicate/older command IDs cannot reset it. Starts expire after
15 seconds and are bound to the current boot. Stop supersedes previous starts.
Server-side locks serialize operators. Expired starts and inactive operators'
pending starts are not delivered. Repeated report sequence numbers cannot make
a frozen pump-control task appear healthy just because networking still runs.
Starts also carry the last acknowledged command ID: a delayed Start cannot
overtake an already acknowledged Stop. The app keeps Stop available while a
Start response is blocked and ignores late responses from superseded requests.

**Important limits:** if the entire ESP32 freezes, its output can remain HIGH.
If the MOSFET fails short, LOW may not stop the motor. Only the independent power
disconnect addresses these failures. Remote Stop is not an emergency stop.

Run the Flutter app, sign in as an active operator, then open
**Sensors → Temperature & Cooling**. Start is locked before commissioning.
The UI shows controller-reported OFF/STARTING/RUNNING/STOPPING or ERROR. A queued
request is labeled separately and never pretends to be an acknowledgement.
RUNNING confirms the controller's output command, **not measured pump current,
flow or pressure**; no such feedback sensor is installed. Missing/stale reports
mean output is unknown, not confirmed OFF. A network failure during submission
offers retry with the same request UUID so an ambiguous response cannot create
a second run. Stop remains available while controller status is stale.

### MOSFET-only update verification (November 6, 2026)

- ESP32 #1 compilation: PASS, 1,171,675 bytes (89%) flash and 51,316 bytes
  (15%) static RAM. No firmware was uploaded.
- Flutter analysis: PASS, no issues.
- Targeted cooling status/UI tests: PASS, 9 tests, including server-clock
  freshness and MOSFET-only readiness/enable gates.
- Native C++ controller tests: PASS for both modes, including MOSFET-only
  five-second timeout, water rejection, Wi-Fi/cloud loss and database disable.
- Isolated SQL tests: PASS, including mode reporting, server time, and rejecting
  enable requests before a fresh MOSFET-only OFF report.
- Live database application, firmware upload and physical pump operation:
  NOT RUN. Local configuration opts into MOSFET-only mode; deployment steps above
  must still be completed before the app can offer Start.

### Connection reliability update verification (November 6, 2026)

- ESP32 #1 compilation with core 3.3.8: PASS (1,170,855 bytes / 89% flash;
  51,316 bytes / 15% static RAM).
- Recompiled native cooling state-machine tests: PASS, including local timeout
  and Wi-Fi/cloud-loss shutdown. These tests do not emulate TLS or Wi-Fi.
- Firmware upload, intermittent-network reproduction, and pump operation:
  NOT RUN. The cause on the physical ESP32 remains unconfirmed until the new
  serial diagnostics and connection behavior are checked on that device.

## Phase 4: commissioning — must be performed and recorded on site

Keep the pump disconnected during initial GPIO/interlock/timeout checks. After
Phase 1 passes, set `COOLING_HARDWARE_VERIFIED = true` in the ignored local config
and upload. Still with the pump disconnected and using the verified dummy-load
setup, the database owner may enable the command path for the remaining dry checks:

```sql
update cooling_private.controller set commissioned = true where device_id = 'esp32_1';
```

Rebuild/restart the app and re-arm the independent disconnect. Complete the dry
checks with the dummy load first. Only after they pass, verify fresh water
readings and the nozzle/plumbing setup before connecting the pump for a supervised wet test.
Press Start once: observe controller acknowledgements and actual water flow;
the software run should end within five seconds. Try Stop during that run.
Observe the physical cutoff and pump output independently of the app. Do not
treat a successful UI update as proof of physical shutoff.

To lock it again, set `commissioned = false` in the same table and use the physical
cutoff. The controller sees the database change at the next successful exchange;
it is not an instantaneous emergency disconnect. Local builds should also return
`COOLING_HARDWARE_VERIFIED` to false when removing or changing the safety hardware.

## Verification record and commands

Automated checks live in:

- `scripts/tests/sql/cooling_control.test.mjs`: isolated PostgreSQL-compatible
  migration/RLS/RPC tests, including credentials, replay, conflict, Stop priority,
  expiry, inactive accounts, reboot and frozen report sequence.
- `firmware/tests/cooling_logic_test.cpp`: actual C++ state machine under a fake
  clock. It tests boot/reset OFF, duplicate commands, expiration, maximum runtime,
  Wi-Fi/cloud loss, interlock/water failure, conflicting starts and counter wrap.
  Advancing only the control task simulates a blocked feeder/network path; it
  does not test ESP32 scheduler behavior or an entire frozen CPU.
- `test/cooling_status_test.dart` and `test/cooling_control_test.dart`: stale and
  invalid reports, all five states, permission gating, pending acknowledgements,
  mobile layout and idempotent retries after lost command responses.

```powershell
flutter analyze
flutter test
node scripts/tests/sql/cooling_control.test.mjs
# With a native C++ compiler, for example Zig:
zig c++ -std=c++11 firmware/tests/cooling_logic_test.cpp -o .build/cooling_logic_test.exe
.build/cooling_logic_test.exe
# Compile only; no upload:
arduino-cli compile --fqbn esp32:esp32:esp32 firmware/FeedSmart_ESP32_1
```

Hardware/live deployment checks are **NOT RUN** during implementation:

Software verification on November 6, 2026:

- Flutter analysis: PASS, no issues.
- Targeted cooling and feeder tests: PASS, 28 tests.
- Isolated SQL command/security tests: PASS.
- Native C++ controller state-machine tests: PASS.
- ESP32 firmware compilation: PASS, 88% program storage and 15% static RAM.
- Full Flutter suite: four failures in existing water UI expectations
  (`farm_art_test.dart`, `water_tank_card_test.dart`, `shared_water_test.dart`).
  Those water UI changes predate this integration and were preserved.
- Live Supabase deployment, firmware upload and physical pump testing: NOT RUN.

| Check | Required observation |
|---|---|
| ESP32/main feeding loop deliberately delayed | Pump task still stops by its own deadline |
| Cooling HTTP request stalled | Local deadline still ends run; UI eventually reports stale/ERROR |
| Wi-Fi removed during run | Output LOW, ERROR; no resume after reconnect |
| Reset during run and replay old request | Output OFF; old boot's command rejected |
| Whole MCU halted / GPIO stuck HIGH | Independent hardware removes power within its verified limit |
| Driver short simulated by qualified installer | Independent series cutoff still removes pump power |
| Interlock disconnected | Output LOW, Start unavailable |
| Duplicate and simultaneous operator requests | One bounded run; Stop supersedes earlier Start |
| Invalid credentials / inactive account | No authorized start; explicit request error |
| Water invalid, low, or older than 15 s | Start rejected or running output stopped |
| Live Supabase migration, TLS and acknowledgements | Correct status and command rows; no secret logs |

Serial messages prefix cooling events with `Cooling:` or `Cooling exchange`.
They include state/reason/ack ID or HTTP status, never tokens or request bodies.
Command rows retain requester, boot ID, expiry, acknowledgement and result for
debugging. Keep the existing full-database backups; cooling is included in those
backups but is not added to the separate immutable metric-history triggers.
