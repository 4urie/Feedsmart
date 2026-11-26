# Daily feeding schedules

Cloud schedules are stored in Supabase and dispatched by a database job even
when the phone app is closed. Daily times use **UTC+8 (Asia/Singapore)** for all
users. Enter a portion of at least 20 g. All three controllers use hopper
weight to measure the amount dispensed. The feeder must be online and enabled,
and report a fresh calibrated hopper reading with enough feed. The controller
checks the hopper weight again before starting. Saving a schedule leaves it
waiting for its next eligible daily time.

## Install on an existing database

1. Keep schedules paused during installation. Apply the existing three-feeder,
   cage-archive, time-based portion, and feeder-enable-control migrations from
   `supabase/README.md` first. Reapply the portion migrations before deploying
   the new firmware so they cancel stale pending commands and gate on updated
   firmware heartbeats.
2. Reapply `supabase/feeding_schedule_dispatch.sql` in Supabase SQL Editor as
   `postgres`. It installs the save/delete RPCs and dispatch/expiry logic, but
   does not dispatch commands itself.
3. Apply `managed_gram_dispense.sql`, `feeder_feed_levels.sql`, and
   `feeder_hopper_availability.sql` from the Supabase folder in that order.
   Upload the matching firmware to each feeder and verify its hopper reading.
4. Enable Supabase Cron, then run `supabase/feeding_schedule_cron.sql` as
   `postgres`. This installs one named job, running every minute. Running the
   installation again updates the same named job.
5. Run the updated app. In **Feed Analytics > Feeding Schedules**, choose an
   active cage assigned to a feeder, enter the grams and a future UTC+8 time,
   and enable the schedule. Use separate schedules for different daily meals.

This uses Supabase's supported [Cron module](https://supabase.com/docs/guides/cron)
and [SQL job installation](https://supabase.com/docs/guides/cron/quickstart).
The database job must remain enabled, and Supabase and the controller must be
available at the scheduled time. There is no ESP32 offline schedule executor.

## Execution and results

- A schedule can attempt one portion per UTC+8 date. The dispatcher only visits
  the current minute; missed times are not replayed later. Newly created/edited
  schedules cannot run a time that already passed before the edit.
- Offline, disabled, unassigned, archived, busy or outdated controllers,
  insufficient feed and stale hopper readings produce a **skipped** run with
  a reason. There is no catch-up feed
  when a controller reconnects. Conflicting schedules on one feeder can cause
  a skipped run; choose distinct times.
- **Queued** means the feeder command is waiting for the ESP32. The ESP32
  reports success or failure and the measured amount when available. The
  schedule card shows the last outcome and reason.
- Unclaimed scheduled commands expire two minutes after their scheduled time.
  A database guard prevents a controller claiming an expired command between
  cleanup runs. A claimed command is never automatically retried.
- Editing, pausing or deleting cancels only unclaimed commands. It does not stop
  a motor that is already running; use the controller's existing stop procedure.
- A disabled/inactive schedule owner's future portions are rejected. Only
  active admin/caretaker accounts can save/delete cloud schedules. The app also
  gates controls using the account's feeding permission.

Old phone-only schedules are not automatically promoted to live cloud
schedules. Recreate/review them in the updated cloud UI. In demo mode,
schedules continue to use local storage, the device's time and the app's timer;
the app must stay open for those demo schedules to run.

## Read-only verification

```sql
select jobname, schedule, active
from cron.job
where jobname = 'feedsmart-feeding-schedules';

select name, hour, minute, enabled, last_triggered_at,
       last_run_status, last_run_reason
from public.feeding_schedules
order by hour, minute;
```

Local tests cover the Flutter editor, schedule dispatch, command claiming and
result reporting through the ESP32 RPCs. Live Supabase Cron and physical
dispensing require verification on the deployed system.
