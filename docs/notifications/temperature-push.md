# Temperature phone alerts

Android push alerts use the real `esp32_1` ambient temperature in Supabase,
not mock values. A database trigger tracks continuous samples: at least 34 °C
for 3 minutes, with no gap over 45 seconds, causes a push alert. It repeats at
most every 30 minutes while hot. No reading for 2 minutes produces a sensor
unavailable alert, repeated every 30 minutes until readings return. The monitor
runs each minute, so initial notification timing has up to a minute of normal
scheduler delay plus network/FCM delay. Threshold is the app's existing
cooling-recommended threshold, not veterinary guidance. Alerts never start the
pump. Fresh sensor data, network access, scheduled jobs, notification
permissions, Firebase and Google Play services are required.

## Installation

1. Run `supabase/temperature_push.sql` in the existing project SQL Editor. It
   adds only the temperature monitoring trigger, push registration RPCs and
   private queue. The service-role-only claim RPC queues and leases delivery;
   failed sends retry and expired/unneeded alerts are not sent. Applying SQL
   does not start the pump or register a phone.
2. A Firebase Android app was registered in the existing FeedSmart Firebase
   project for `com.example.feedsmart`, with its configuration downloaded to
   ignored `android/app/google-services.json`. For another checkout, use the
   Firebase console to download the matching file. Do not commit configuration.
   This implementation supports Android; iOS requires an Apple Developer/APNs
   setup and additional integration and is not yet supported.
3. In Firebase/Google Cloud, enable the Cloud Messaging API and create a
   minimally scoped service account with Firebase Cloud Messaging send access.
   Store its JSON **only in Supabase Edge Function secrets** as
   `FIREBASE_SERVICE_ACCOUNT`; never paste it in chat, source control, app code,
   screenshots, or SQL. Create a second long random secret in Edge Function
   secrets as `TEMPERATURE_MONITOR_SECRET`. The server function checks this
   secret on every request. Service-account creation and secret provisioning are
   deployment steps. Local service-account downloads matching
   `feedsmart-*-*.json` are ignored by Git.
4. Deploy `supabase/functions/temperature-push` to the same Supabase project.
   `supabase/config.toml` disables JWT verification for this function because
   its scheduled caller uses the private monitor secret instead; the handler
   rejects requests that lack the matching bearer secret. Keep both secrets
   private and rotate them if exposed. With the Supabase CLI installed and
   logged in to the correct project, deploy with:

   ```powershell
   npx supabase functions deploy temperature-push --remote=YOUR_PROJECT_REF --use-api
   ```

   The function obtains the standard `SUPABASE_URL` and
   `SUPABASE_SERVICE_ROLE_KEY` from its server environment. Configure the two
   custom secrets through Supabase's Edge Function secrets UI or CLI before
   enabling the schedule. Never send the service-account JSON in chat.
5. Enable `pg_cron`, `pg_net`, and Vault in Supabase. Store the project URL in
   Vault under `temperature_project_url` and the **same** monitor secret under
   `temperature_monitor_secret`. Run `supabase/temperature_push_schedule.sql`.
   For example, in your own SQL Editor replace the placeholders privately:

   ```sql
   select vault.create_secret('https://YOUR_PROJECT_REF.supabase.co', 'temperature_project_url');
   select vault.create_secret('YOUR_SAME_LONG_RANDOM_MONITOR_SECRET', 'temperature_monitor_secret');
   ```

   The monitor secret must match the function secret. Treat SQL editor history
   and internal HTTP job logs as sensitive, and never share their contents.
   The schedule runs one request per minute and its source contains no credentials.
   Restrict database/Vault access: pg_net temporarily stores queued headers,
   including the bearer secret, in its internal request queue.
6. Build/install the updated Android app, sign in as an active admin or
   caretaker, open **Sensors → Temperature & Cooling**, tap **Enable phone
   notifications**, and allow notifications in Android. Each phone must register
   separately. Sign-out attempts to unregister the phone. If signing out while
   offline, server-side unregistration cannot be guaranteed immediately.
7. Verify using a controlled test source and a real phone, with the pump power
   disconnected. Test sustained hot readings, a short spike, reminders, missing
   sensor, recovery, permission denial, notification tap, and a terminated app.
   Never heat or operate actual farm hardware merely to produce evidence.

FCM delivery is not guaranteed and Android force-stop requires reopening the
app. Do not rely on phone push as the sole animal-welfare monitoring method.
Real phone delivery and physical sensor checks remain NOT RUN until independently
verified on the installed system.

## Verification record

- Flutter analysis: PASS.
- Targeted notification and cooling widget/domain tests: PASS, 11 tests.
- Isolated SQL monitor, access, retry and schedule tests: PASS.
- Edge Function TypeScript check: PASS.
- Android debug APK build: PASS. Kotlin emitted cross-drive incremental-cache
  warnings on the first build; a subsequent build succeeded.
- Supabase migration/function deployment: PASS, verified 2026-11-07. Firebase
  service-account and monitor secrets are configured in Edge Function secrets;
  matching monitor configuration is stored in Vault. No credentials are stored
  in this guide.
- Authenticated monitor invocation: PASS, HTTP 200 with zero sent/retry/invalid
  deliveries. Firebase OAuth authorization and the database claim RPC succeeded.
- Scheduled monitor: active every minute, latest cron run succeeded, and a
  scheduled HTTP response returned 200. Requests without the monitor secret
  were rejected with HTTP 401.
- Edge Function errors now identify a fixed failure stage without exposing
  credentials, phone tokens, database errors, or Firebase response details.
- Full Flutter suite: 109 passed, 5 failed, including shared-water UI expectations
  and app-boot teardown/timer errors. No Flutter application code was changed in
  this deployment; the full suite is not green.
- FCM delivery, Android permissions/tap on a real phone, and sensor tests:
  NOT RUN. There were zero registered phones at deployment verification. In the
  Android app, sign in as an active operator and use Sensors > Temperature &
  Cooling > Enable phone notifications, then allow Android notifications.
