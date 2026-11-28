# FeedSmart Supabase Setup

## Registration email verification

1. Apply [registration_email_verification.sql](registration_email_verification.sql)
   in the SQL Editor for an existing project. Fresh installations use
   [schema.sql](schema.sql). Public registrations receive the Caretaker role.
   Existing roles are preserved. For a new deployment, a project operator can
   verify a trusted account and set its profile role to `admin` in the SQL Editor.
2. In the hosted project, enable **Confirm email** for the Email provider. Set
   email OTP length to six digits, expiry to 3,600 seconds, and the minimum
   resend interval to 60 seconds. The local CLI config includes these settings.
3. Set the **Confirm signup** subject to **Verify your SwineSense email** and
   use [confirm_signup.html](templates/confirm_signup.html) as the HTML body.
   Serve the official [horizontal logo](../assets/image/swinesense/horizontalLogo.png)
   at `<Site URL>/swinesense-logo.png` over HTTPS, or replace the image source
   with the public HTTPS URL of the logo.
4. Configure [custom SMTP](https://supabase.com/docs/guides/auth/auth-smtp) to
   deliver to evaluator and user inboxes outside the Supabase project team.
   Keep SMTP credentials in the Supabase dashboard. For local CLI testing, use
   the local mail inbox.
5. On a configured build, register with a fresh inbox. Confirm the app stays
   signed out. Try an invalid code, request a replacement, and use the latest
   code to open the dashboard. Then sign out and verify normal login works.
   To resume after closing the app, sign in with the unverified email and
   password to reopen the code screen.

## Password recovery

In the hosted dashboard, open **Authentication ? Emails ? Templates ? Reset
password**. Set the subject to **Reset your SwineSense password**, then paste
[reset_password.html](templates/reset_password.html) into the body. Keep
`{{ .Token }}` and use the same public HTTPS logo as the signup email.
Recovery uses the project's existing SMTP and six-digit email OTP settings.

On the app's sign-in screen, tap **Forgot password?**, enter the account's
email, and use the emailed code to set a new password. Verify that an incorrect
or previously used code fails and that the new password works at sign-in.

## Admin-created Caretaker accounts

1. Apply [admin_caretaker_invitations.sql](admin_caretaker_invitations.sql) in the
   hosted SQL Editor. For a fresh database, run it after the base schema and
   registration email verification setup. This migration also revokes the
   previous manual account-creation RPC.
2. In [Resend](https://resend.com/docs/dashboard/domains/introduction), verify a
   sender domain and create a sending API key. In the Supabase Edge Function
   secrets, add `CARETAKER_RESEND_API_KEY`, `CARETAKER_EMAIL_FROM` (for example,
   `SwineSense <no-reply@your-verified-domain.example>`), and
   `CARETAKER_EMAIL_LOGO_URL` (the public HTTPS URL of the official logo).
   The invite sender is configured separately from the Supabase Auth SMTP
   settings used by registration and password recovery.
3. From the project root, link the Supabase CLI to the app's project and
   deploy the function.

   ```powershell
   supabase link --project-ref <project-ref>
   supabase functions deploy caretaker-invitations
   ```

   The function verifies the Auth token and active Admin role for invitations.
   Activation is reachable before sign-in and requires the emailed credential.
4. In **User Management ? Create**, enter a fresh Caretaker email. Check that
   the email arrives, then use **Activate Caretaker account** on the sign-in
   screen. Enter the temporary password and choose a different password.
   Confirm ordinary sign-in with the temporary password fails, and confirm the
   new password signs in as a Caretaker. Test that the original credential
   cannot be reused.
5. A temporary password expires after 24 hours. To replace an outstanding
   invitation, enter the same address in **Create** again. Only the latest
   invitation is valid. The account appears in User Management after
   activation. Confirm real email delivery on the hosted deployment before
   filming the demo.

## Activity Logs and Audit Trail

1. Apply [activity_audit_trail.sql](activity_audit_trail.sql) in the hosted SQL
   Editor after the base schema and feature migrations, including
   `farm_reminders_migration.sql` if installed. The migration retains existing
   audit rows and adds automatic server logging for cage changes, feeder
   outcomes, handovers, reminders, and Caretaker activation.
2. In **Authentication ? Audit Logs**, enable **Write audit logs to the
   database**. The app reads selected sign-in, sign-out, registration, and
   password events from Supabase Auth. Their timestamp and actor come from the
   Auth log. The role shown for those events comes from the current profile.
3. As an Admin, open **More ? Reports & History ? Activity**. Search by actor,
   action, record, or status, or filter by module and role. Confirm that a
   Caretaker changing a farm record generates an entry under their name and
   role. Check that Caretakers cannot open the audit view or read, insert,
   update, or delete audit rows through the app API.

For Starter/Grower/Finisher life stages, apply
[`pig_finisher_stage.sql`](pig_finisher_stage.sql) to an existing database before
using the updated app. The migration adds the Finisher enum value and preserves
legacy Lactating pigs and feeding history; it does not move pigs or change cages.
For a new database, `schema.sql` already defines Finisher. Assign each physical
feeder to its correct cage in the app: Finisher = Feeder 1, Grower = Feeder 2,
Starter = Feeder 3. The pig form picks the active cage associated with that
feeder; it refuses missing, duplicate or full destinations. Confirm the physical
pig is moved to the displayed cage. Existing pig assignments are not bulk moved;
legacy Lactating records require an explicit current stage when edited. Finisher
has no automatic health-schedule audience; choose one explicitly if needed.
Migration/database deployment and physical cage checks are NOT RUN.

For faster Feeder 1 dispense detection, apply
[`feeder1_fast_commands.sql`](feeder1_fast_commands.sql) after
`feeder_enable_control.sql` and the existing portion migrations, then upload the
updated Feeder 1 firmware. It batches telemetry and queue lookup and issues no
feeding commands. See [Feeder 1 setup](../firmware/FeedSmart_ESP32_1/README.md#faster-dispense-requests).

For live sensor/device alerts and durable acknowledgements, apply
[`live_alerts.sql`](live_alerts.sql) after existing schema/feeder migrations, then
rebuild the app. See [live alert activation and delivery](../docs/notifications/live-alerts.md).
The app shows live records instead of sample alerts when Supabase is configured.
Enable phone notifications separately in Notifications & Alerts.

For the Admin/Caretaker health module, apply `farm_reminders_migration.sql`, then
[`health_management_migration.sql`](health_management_migration.sql), after the base
schema (including for new installations). Deploy the migration before the updated
app. Do not rerun the destructive base schema on an existing database.
See [health management changes and verification](../docs/health-management.md).


For Android in-app updates, apply [`app_updates_migration.sql`](app_updates_migration.sql)
once after the base schema. It creates a private `app-releases` bucket and read-only
published release metadata. See [the release guide](../docs/android-app-updates.md)
for signing checks, upload/publish steps, and device verification requirements.

For Android temperature push notifications, see the [temperature push guide](../docs/notifications/temperature-push.md).

For ESP32 #1 water cooling, apply `cooling_control.sql` after the existing schema. For an existing cooling installation, deploy the updated ESP32 firmware and apply `cooling_duration_20_seconds.sql` to support durations up to 20 seconds.
For automatic ambient cooling at 34 C, reapply the latest `cooling_control.sql`
after older cooling migrations, upload the updated Feeder 1 firmware, and rebuild
the app. Automatic mode starts disabled; an operator enables it in the Water
cooling card. Stop and controller reboot disable it. The migration preserves
existing credentials and commissioning and does not issue a pump command.
It ships disabled and requires a separate controller credential. Choose the documented
interlocked or MOSFET-only wiring mode; see `enable_mosfet_cooling.sql` for the latter. Follow the complete
[cooling integration guide](../docs/hardware/cooling-pump-integration.md) before commissioning.

## Cage archive and restore

Apply `fix_cage_feeder_assignment.sql`, then
[`cage_archive_migration.sql`](cage_archive_migration.sql), including on newly
created databases after the base schema. Do not rerun `schema.sql` on an existing
database. The migration has not been applied automatically by the app.

Active admins and caretakers can archive an empty, unassigned cage with a required
reason (1–500 characters). Disable its feeding schedules and finish pending
feeding commands first. Open **Cage Management → Archived cages** to view the
reason/date and restore. Restore keeps the last archive reason/date and does not
restore assignments or enable schedules. Supabase retains every archive/restore
event in `cage_archive_events`; demo mode persists the most recent archive locally.
Existing feed history is kept. Archived cages cannot receive new pigs, feeders,
enabled schedules, or pending feeding commands.

For feeder assignment failures on caretaker accounts, apply
[`fix_cage_feeder_assignment.sql`](fix_cage_feeder_assignment.sql) in SQL Editor.
The app allows both roles to manage cages, but older databases allow only admins
to update them. This migration adds an active-operator update policy without
changing cage assignments or sending hardware commands. Feeder 1's database
device ID is `esp32_1`; cage assignments use `feeder1` (legacy `feeder_1` is also
recognized). A missing/recent heartbeat is separate from assignment permission.

For the ESP32 #1 shared water sensor, see [Managed Feeder 1 water and cooling](#managed-feeder-1-water-and-cooling).
`add_current_water_level.sql` supports older firmware that reports to `sensor_current`.

For immutable metric history and daily encrypted backups, apply
`data_integrity_recovery.sql` after the base/feeder migrations, then follow the
[data integrity and recovery guide](../docs/data-integrity-recovery.md).
Use `verify_data_integrity.sql` for read-only checks. The scheduled workflow
requires private GitHub Actions secrets and is not activated by applying SQL alone.

For the three-controller mobile connection, run `add_device_heartbeat.sql`,
then `connect_three_feeders.sql`, `enable_feeder_realtime.sql`, and
`feeder_enable_control.sql` on the existing database. Follow
[the mobile connection guide](../docs/hardware/mobile-app-connection.md).
The new script adds readiness fields, command-result visibility and a guard
against mismatched or duplicate active feeder requests. It sends no feed commands.

1. Open your Supabase project, then go to SQL Editor.
2. Run `schema.sql` to create/update the FeedSmart tables, auth profiles, and user-management RPCs. (If you already have a FeedSmart database, run `health_guide_migration.sql` instead of re-running everything.)
3. Optional: run `seed.sql` only if you want demo farm records (cages/pigs).
4. Get your Project URL and anon public key from Project Settings > API.
5. Create a `.env` file in the project root:

```env
SUPABASE_URL=https://your-project-ref.supabase.co
SUPABASE_ANON_KEY=your-anon-public-key
```

6. Run the app:

```powershell
flutter run
```

You can also pass the values without a `.env` file:

```powershell
flutter run `
  --dart-define=SUPABASE_URL=https://your-project-ref.supabase.co `
  --dart-define=SUPABASE_ANON_KEY=your-anon-public-key
```

If those values are not provided, FeedSmart still starts with local mock data.

Public registration creates Caretaker accounts. To invite a Caretaker as an
Admin, use [admin-created Caretaker accounts](#admin-created-caretaker-accounts).

Admin user management RPCs included in `schema.sql`:

- `public.admin_update_account(p_user_id uuid, p_username text, p_role user_role, p_is_active boolean, p_password text)`:
  edits username, role, active/deactivated state, and optionally password.
- `public.admin_disable_account(p_user_id uuid)`:
  disables a non-admin profile and bans auth sign-in.

The `profiles` table includes `is_active` for disabled-account state. Access is
based on the user's role: admins can use user management and admin analytics;
caretakers can use operational pages including cages.

Tables created:

- `profiles`
- `cages`
- `pigs`
- `feeding_schedules`
- `feeding_logs`
- `feed_commands`
- `sensor_readings`
- `alerts`
- `power_statuses`
- `devices`
- `daily_consumption`
- `health_guides` (panel-provided pig health guide catalog, seeded by `schema.sql` / `health_guide_migration.sql`)
- `health_reminders` (per-pig or per-group reminders tied to a guide item)

ESP32 heartbeat:

The updated firmware upserts `public.devices` every 10 seconds from a background
heartbeat task, including during feeding. Apply `enable_feeder_realtime.sql` to
publish `devices` and `feed_commands` changes under the existing RLS policies.
The app subscribes per feeder, reads the current state on reconnect, and retains
a 10-second HTTP fallback if Realtime is unavailable. A local one-second timer
marks a heartbeat offline at 30 seconds without needing a new database event.
The dashboard uses the same Feeder 1 status source as the feeder controls.

Update all controller firmware before using the new timeout: old 30-second
heartbeat firmware may appear offline intermittently. `processing` no longer
extends online status. Expect approximately 20?31 seconds to detect idle power
loss with healthy networking; request latency and app suspension can add delay.
These are timing targets, not a guarantee or live hardware test result.

```json
{
  "device_id": "esp32_1",
  "name": "Main ESP32",
  "last_seen_at": "current timestamp",
  "firmware_version": "1.0.0",
  "battery_percent": 87,
  "online": true
}
```

For pig archiving on an existing database, apply `pig_archive_migration.sql` before updating the app.


## Farm Reminders

After the base schema and existing role migrations, apply
[`farm_reminders_migration.sql`](farm_reminders_migration.sql). This adds
`pigs.birth_date` and `farm_reminder_records` with admin/caretaker RLS, JSON
rule/task records, and server-stamped modification actor/time. Apply it before
using the updated pig editor. Do not rerun the destructive base schema on an
existing database.

See [`docs/farm-reminders.md`](../docs/farm-reminders.md) for defaults,
notification behavior, offline synchronization, and verification steps.

For time-based gram requests, reapply `feeder1_weight_portions.sql` while idle,
then deploy the updated Feeder 1 firmware and app. The script cancels queued
Feeder 1 commands and gates new commands on the time-based firmware heartbeat.
Scale setup remains optional for feed-level telemetry.

### Time-based gram portions on all feeders

After `tolerance_feed_quantities.sql` and `connect_three_feeders.sql`, reapply
`tolerance_feed_quantities_all_feeders.sql` to gate Feeder 2 and 3 gram commands
on a recent `single-feeder-cloud-1.4` heartbeat. Together with
`feeder1_weight_portions.sql`, this makes all three feeders convert requested
grams to a single motor window at 30 ms/g (100 g per 3 seconds). Load-cell
measurements do not control motor start or stop. Timed results keep
`dispensed_grams` null because actual delivered weight is not measured; the logs
retain requested grams, runtime, and an Unknown quantity result.

For Feeder 2's last settled progress after a failed portion, apply
`feeder_last_settled_progress.sql` while the feeder is idle, then upload the
updated Feeder 2 firmware and update the app. The optional
`feed_commands.last_settled_grams` is a historical reading; it does not replace
`dispensed_grams` when the final amount is unknown. Existing failures cannot
be backfilled from Serial Monitor output automatically.

### Individual feeder feed levels

Apply `feeder_feed_levels.sql` before uploading the updated Feeder 2 and 3
sketches; their heartbeat writes the new `devices` columns, and a missing
migration prevents that heartbeat from being saved. Feeder 1 uses its existing
`sensor_current` weight. The app uses capacities of 9 kg, 9 kg, and 5 kg for
Feeders 1, 2, and 3. Feeder 2 and 3 report a fresh calibrated hopper sample
while idle; a tray scale, missing/stale sample, or operation in progress is
shown as unavailable. Update the app and both controller sketches after the
migration. No database or physical device is changed by this file alone.

### Functional daily feeding schedules

Apply `feeding_schedule_dispatch.sql` and the
`feeder_hopper_availability.sql` migration in that order, then enable
Supabase Cron and apply `feeding_schedule_cron.sql`. The database dispatches
daily UTC+8 schedules while the app is closed. The feeder must be online,
armed, and running the updated gram-based firmware with a fresh calibrated
hopper reading and enough feed for the requested portion.
See [feeding schedule setup and verification](../docs/hardware/feeding-schedules.md)
for prerequisites, skipped runs, command expiry, pausing and demo behavior.

### Feeder 1 enable/disable control

Reapply `feeder_enable_control.sql` to extend existing control tables and RPCs
to Feeder 1 (including both `feeder1` and `feeder_1` cage IDs). Upload the updated
Feeder 1 firmware and update the app. Feeding starts disabled after each boot;
use **Enable feeding** in its cage before requesting feed. Requests apply only
while idle, expire after 45 seconds, and require controller confirmation.
The migration does not change the current device state or start a motor.


### Feeder load-cell calibration

Apply or reapply `feeder_scale_calibration.sql` after `feeder_enable_control.sql`
before flashing the ESP32 #2 and #3 updates. Feeder 1 uses the same calibration
firmware as before. Configure each board with its own local Wi-Fi and
Supabase settings using its example headers. An active admin or caretaker
can open the appropriate feed-level card and select **Calibrate load cell**.

Disable app feeding for Feeder 1 or stop dispensing on Feeder 2 or 3. Tare the
empty hopper, then place a known 100-9000 g weight in the hopper and submit
its weight. Each step waits for that feeder to confirm it saved the settings.

### App-controlled gram portions on Feeders 2 and 3

For **Empty Feeder**, apply `feeder_empty.sql` after `managed_gram_dispense.sql`
and upload the matching ESP32 sketch to each feeder. Disable feeding before
requesting an emptying run. Each board limits the forward run to three seconds.

Apply `feeder_hopper_availability.sql` after `managed_gram_dispense.sql`,
`feeder_feed_levels.sql`, and `feeding_schedule_dispatch.sql`. Upload the updated
firmware to all three feeders for portions above 2 kg. The database requires a
fresh calibrated hopper reading to queue a portion, and the controller rechecks
the weight before starting. Feed level displays use 8 kg as full. Reapply
`live_alerts.sql` to update the low-feed alert thresholds if live alerts are installed.

Apply `managed_gram_dispense.sql` after the feeder enable, weight portion and
managed tolerance migrations. Flash each board's matching sketch. With a
calibrated and tared hopper, select **Enable feeding** on its cage, wait for
confirmation, then submit a portion of at least 20 g. The board measures hopper
weight loss and reports the result. Disable requests take effect when received
by the board. Its local timeout and Serial stop also work during a portion.

### Managed Feeder 1 water and cooling

Apply `feeder1_water_level.sql` before updating the firmware. ESP32 #1 sends
the shared tank percentage to the `esp32_1` row in `public.devices`. The app
reads it every five seconds and displays it under **Sensors → Water** and on
the dashboard. The firmware sends a null for invalid readings. The app also
treats heartbeats older than 60 seconds as unavailable.

Remote manual cooling uses the existing `cooling_control.sql`
exchange and a private `cooling_config.h` with the installation's device
token and trusted CA. The managed firmware accepts pulses of up to five
seconds and does not advertise automatic temperature control.

## Real-time notification inbox

Apply `notification_inbox.sql` after `activity_audit_trail.sql`. The bell is available throughout the main app and shows a live unread count. Open it to mark individual notifications read or unread. Active Admins receive account and operational audit notifications. Caretakers receive feeding schedule, feeder outcome, health reminder, and cage notifications from other actors. This uses the shared-farm access model. Test with two signed-in users by changing a schedule while the recipient stays on the dashboard.
