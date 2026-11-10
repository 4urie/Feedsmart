# Daily feeding schedules

Cloud schedules are stored in Supabase and dispatched by a database job even
when the phone app is closed. Daily times use **UTC+8 (Asia/Singapore)** for all
users. Feeders use their existing measured-portion command flow (20-2000 g).
Feeder 1 uses its normal controller readiness checks; Feeders 2 and 3 must also
be enabled and have hopper/tray mode configured. Controllers must have a fresh
heartbeat and saved calibration. Saving a schedule does not turn a motor on.

## Install on an existing database

1. Keep schedules paused during installation. Apply the existing three-feeder,
   cage-archive, portion/tolerance and feeder-enable-control migrations from
   `supabase/README.md` first.
2. Run `supabase/feeding_schedule_dispatch.sql` in Supabase SQL Editor as
   `postgres`. It installs the save/delete RPCs and dispatch/expiry logic, but
   does not dispatch commands itself.
3. Enable Supabase Cron, then run `supabase/feeding_schedule_cron.sql` as
   `postgres`. This installs one named job, running every minute. Running the
   installation again updates the same named job.
4. Run the updated app. In **Feed Analytics > Feeding Schedules**, choose an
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
- Offline, disabled, uncalibrated, unassigned, archived, busy or outdated
  controllers produce a **skipped** run and a reason. There is no catch-up feed
  when a controller reconnects. Conflicting schedules on one feeder can cause
  a skipped run; choose distinct times.
- **Queued** means a command was saved, not that food was dispensed. The ESP32
  reports completion/failure and actual measured grams using the existing
  portion logic. The schedule card shows the last outcome/reason.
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

Local tests exercise RPC permissions, gram limits, routing, once-per-day
dispatch, skipped readiness checks, expiry, cancellation, result logging and
the Flutter editor at 320 px. Real Supabase Cron operation, deployments and
physical scheduled feeding: **NOT RUN**. No live command was submitted during
development.
