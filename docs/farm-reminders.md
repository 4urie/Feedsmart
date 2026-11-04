# Farm Reminders

Open **More → Farm Reminders**, or the dashboard shortcut. The panel includes
Today (including overdue), Upcoming, and Completed tasks. Each task shows the
pig name/ID or farm scope, due date, details, and status. Complete, reopen, edit,
or dismiss a task; add individual tasks with the floating button.

Each pig's detail page also has a **Care plan**. It shows the pig's age and
matching configured feeding schedule, due and upcoming tasks, pending
veterinarian approvals, and completed reminder history. Tap a task for its
details or complete it from this view. The separate pig stage field remains
the farm's manually selected stage; the age-based feeding plan is derived from
the editable reminder age ranges. If age ranges overlap, the care plan shows
all matches and asks the caretaker to review them.

When a pig is added after a one-time milestone's planned date, the plan shows
that milestone under **Past milestones to review** if no automatic reminder
record exists. This is an informational preview: the date and lack of a
reminder do not establish whether care was given. Check other records and
consult a veterinarian before taking action. Previews are not stored as tasks,
cannot be completed, and do not trigger notifications. Future medical
schedules without approval are shown as inactive previews. Long-range upcoming
milestones are previews until they enter the 60-day scheduling window. An
archived pig's completed reminder history remains visible, while its active
reminders and previews are paused.

## Setup

1. Apply `supabase/farm_reminders_migration.sql` after the existing database
   setup. This migration is additive and supplies `pigs.birth_date`, reminder
   records, role-based policies, and actor/time stamps. It has not been applied
   to a live database by this implementation.
2. Set a pig's birth date in Add/Edit Pig. Existing age-only records are not
   silently assigned an invented birth date. Their manual reminders still work.
   Age automatically advances from the recorded date; age-only legacy records
   retain their existing behavior.
3. Open Customize schedules. Adjust feed age ranges and farm routines to the
   farm's actual management plan. Add any additional vaccine or health schedule.
4. Record veterinarian name, approval date, and plan/reference for medical
   schedules. The app records the caretaker's approval reference; it does not
   authenticate veterinarians or certify clinical appropriateness. Vaccination,
   deworming, and iron templates remain inactive until this is entered. Custom
   medication tasks also require a reference.
5. Tap Enable local notifications and grant OS permission on Android/iOS.

## Planning defaults and guide references

The bundled health catalog is the supplied reference: iron day 3 (`hg_14`),
Hog Cholera day 21 (`hg_18`) and booster day 42 (`hg_03`), deworming days 35
and 66 (`hg_01`, `hg_08`). These are inactive medical templates, not a
prescription. No dosages, antibiotics, or conditional treatments are scheduled
automatically. Colostrum is a birth-day care check; weaning readiness defaults
to day 28 within the bundled guide's weaning window.

The supplied repository does not establish all five feed-stage boundaries.
Editable planning defaults are Booster 7–20 days, Pre-Starter 21–34, Starter
35–60, Grower 61–120, and Finisher 121 onward. These are feeding *checks*, not
automatic feeder commands or ration calculations. Daily health observations,
daily pen cleaning, and a weekly disinfection-plan review are configurable
operational defaults. They are not represented as veterinarian-approved dates.

## Persistence and scheduling

- Rules and task occurrences live in `farm_reminder_records`. IDs are stable
  across devices. Generated inserts ignore existing remote IDs, preserving
  completions when another device generates the same task.
- Explicit edits use last successful write semantics. There is no collaborative
  conflict editor; refresh before editing on another device. Dismissals are
  retained as tombstones so generated tasks do not reappear.
- Local JSON storage and a durable pending-write outbox are scoped to the
  account and Supabase endpoint. Pending changes retry on launch, resume,
  pull-to-refresh, Retry, and every 15 minutes while the app is running.
  Cloud errors remain visible; local-only mode requires no Supabase setup.
- This follows the repository's **single shared farm** model: admin and
  caretaker roles share records. It is not a multi-farm tenant model.
- Tasks are generated 60 days ahead. Initial enrollment skips old milestones;
  already-created missed tasks remain overdue. Completed records and custom
  edits survive generation. Birth-date corrections move pending automatic
  tasks; schedule changes filter out occurrences outside the updated window.
- Archived/deleted pigs and disabled/unapproved rules are excluded from active
  reminders and notification scheduling. Completion data remains stored.

## Local notifications

A daily digest at 8 AM in the device's IANA timezone summarizes pending tasks.
It uses at most 60 scheduled notifications, below iOS's 64-request limit.
It includes outstanding tasks from earlier dates. Completing or editing tasks
rebuilds the digest. Sign-out cancels farm notifications. Tapping a notification
opens Farm Reminders for an authorized signed-in user.

Android uses inexact alarms, notification permission, desugaring, and boot/update
receivers. iOS requests alert/badge/sound permission and supports foreground
delivery. Timezone changes are picked up on resume. Open the app at least once
every 60 days to extend the horizon. The OS may delay or suppress alerts; denied
permission does not stop in-app reminders. An 8 AM alert is not replayed if
notifications are first enabled later that day.

Notification implementation reference:
[flutter_local_notifications 19.5.0 documentation](https://pub.dev/packages/flutter_local_notifications/versions/19.5.0).

## Device/database acceptance checks

These checks require a migrated test database and physical mobile devices and
are **NOT RUN** in this workspace:

- Sign in as caretaker/admin; verify another device sees completion, edits,
  approval changes, and disabled schedules. Verify unauthenticated requests
  cannot read/write reminder rows.
- Disconnect networking, edit/complete, restart, reconnect, and Retry. Confirm
  local pending changes reach Supabase once and error messaging clears.
- Grant/deny notification permission; background the app through 8 AM; verify
  tap navigation, Android reboot rescheduling, and iOS foreground delivery.
- Complete/archive/disable, then verify obsolete pending notifications are
  removed. Sign out and verify no further farm alerts arrive.
- Change device timezone and resume; verify next digest uses local 8 AM.

Verification on November 4, 2026:

- `flutter pub get`: PASS.
- `flutter analyze`: PASS, no issues.
- Reminder domain/repository/widget tests: PASS, 13 tests. The 320px widget
  test was also rerun after the final list pagination change and passed.
- `flutter build apk --debug`: PASS for the initial Farm Reminders implementation;
  NOT RUN again after adding the pig care plan.
- Full `flutter test` run: 73 passed, 3 failed in `shared_water_test.dart`.
  All three failures were reproduced on unchanged commit `5a6b197` in an
  isolated baseline checkout (stale water-panel text expectations). That full
  run preceded the additional two repository tests and the new widget test;
  all three additional tests subsequently passed in the focused suite.
- iOS build and physical-device notification delivery: NOT RUN (Windows host;
  no mobile notification acceptance session performed).
- Live Supabase migration and RLS acceptance: NOT RUN (no database admin
  connection used).

Domain tests
cover growth boundaries, calendar age, approvals, IDs, completion preservation,
birth corrections, schedule changes, offline restart, and archive cancellation.
The widget test exercises task details, editing, and completion at 320px width.

The pig care plan follow-up was checked with focused domain, reminder, and
widget tests, including the pig detail screen at 320px. The prior full-suite
water-panel failures were not rerun for that follow-up. Live Supabase and
physical-device notification acceptance remain NOT RUN.
