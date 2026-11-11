# Live alerts and phone notifications

Apply `supabase/live_alerts.sql` after the existing schema and feeder migrations,
then rebuild/restart the Flutter app. The migration does not send motor or pump
commands. It adds sensor/device/feed-result triggers, recovery tracking, an
operator-only acknowledgement RPC, Realtime publication and an optional minute
monitor. Existing alert records are preserved. Clients cannot write alert rows
directly after this migration; acknowledgements use the RPC and the existing
database audit trigger.

## Conditions

| Source | Warning | Critical | Recovery |
|---|---|---|---|
| Feeder 1 ambient temperature | At least 34 C | At least 36 C | Valid reading below 34 C |
| Shared water tank | At most 15% | At most 10% | Valid reading above 15% |
| Calibrated hopper feed | At most 20% capacity | At most 10% capacity | Valid reading above 20% |
| Registered device heartbeat | No update for 30 seconds | — | Fresh heartbeat |
| Feeder 1 sensor uploads | No row/update for two minutes | — | Fresh sensor upload |
| Failed feeding command | — | Firmware reports `failed` | Acknowledgement records review; no automatic retry |

Capacities follow the app: Feeder 1 and 2 use 9 kg; Feeder 3 uses 5 kg. Feeders 2/3
require calibrated hopper mode and a fresh weight; tray mode is not hopper stock.
Sensor thresholds use valid uploads no older than 60 seconds. Missing readings
do not establish recovery. No air-quality, power-switch or missed-schedule event
is invented from demo data. Failed commands are not labeled successful or retried.

A continuous condition retains one stable alert ID. Recovery closes that episode;
a recurrence creates a new ID. Critical escalation clears a prior acknowledgement
and permits a new phone notification. Acknowledging an alert records the operator
and time; it does not refill the tank, cool the farm, or restore a connection.
Acknowledgements compare severity to prevent an old warning view acknowledging a
new critical escalation. Acknowledged and recovered records remain in Recent
history. The active list shows unresolved, unacknowledged records.

## Delivery and activation

The dashboard and Notifications & Alerts read the same live records. The list
updates on Realtime events with a 15-second polling fallback. Read failures show
an unavailable state rather than an empty healthy list. Demo alerts are labeled
and used only when no Supabase source is configured.

In **Notifications & Alerts**, enable **Phone alerts while app is open** and
allow Android/iOS notification permission. This posts new live warning/critical
alerts through the existing local notification plugin. Account-scoped preferences
and delivery IDs persist across navigation/restarts. Acknowledged/recovered
alerts and repeated samples are skipped. Tapping a notification opens the alert
center, after sign-in if needed. Disabling/signing out cancels shown local alerts.
The app runtime must be running; this is not background delivery after termination.

For temperature alerts while the app is closed, use the separate **Temperature
notifications** registration card. Its existing Firebase/Supabase monitor sends
after three minutes continuously at or above 34 C, with 30-minute reminders and
sensor-missing push. Follow [temperature push setup](temperature-push.md). Its
phone registration, permission and server deployment are separate from local
alerts. This change does not extend closed-app push to other alert types.

If `pg_cron` is already enabled, the migration installs/replaces the named
`feedsmart-live-alerts` minute monitor for offline/stale detection while the app
is closed. Otherwise the app evaluates those conditions before fetching alerts;
enable `pg_cron` and reapply the migration for minute monitoring without an open
app. Sensor and failed-command triggers operate on uploads regardless of the app.
Minute monitoring can add up to one minute of detection delay.

## Verification

Run `node scripts/tests/sql/live_alerts.test.mjs` for isolated thresholds,
deduplication, acknowledgement, escalation, recovery, stale readings, heartbeat,
feeder capacities, failure and permission checks. Flutter alert repository,
notification delivery and alert-screen tests cover persistence, account isolation,
denied permission, errors, duplicates and waiting for acknowledgement.

Live Supabase deployment, physical sensors, real phone delivery, notification
taps on a real phone and terminated-app delivery: **NOT RUN for this change**.
An APK build or mock platform test is not proof of phone delivery.

Local verification for this change: **PASS** — 16 focused Flutter tests, the
isolated live-alert SQL test, `flutter analyze`, and Android debug APK build.
Additional shared-water checks retain two UI expectation failures (`8% (demo)`
and `Shared water container`); both were reproduced on unchanged HEAD in an
isolated temporary checkout. The full Flutter suite was not run for this change.
