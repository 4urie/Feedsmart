# Admin and Caretaker health management

## Inspection and scope

The checked-in app, auth flows, routes, and SQL already define only Admin and
Caretaker. No veterinarian login, registration, dashboard, profile, account table,
or approval portal existed to delete. Protocol approval wording was the dependency.
Unknown persisted account roles now fail validation instead of becoming Caretaker.
Clinical reference disclaimers still recommend qualified professional verification;
they are not an application role or portal.

Live schema inspection using the configured public API credential was rejected.
No privileged database connection or Supabase connector was available. Production
schema, account inventory, RLS, and migration application are **NOT RUN**. Do not
infer that the live project matches the checked-in schema.

## Behavior

- Admin manages schedules, audience, age windows, repeat intervals, enable/disable,
  protocol verification reference, and deletion. Deletion retains a tombstone and
  completed history, including bundled defaults.
- Caretaker views schedules and records completion separately, with actual date,
  product, actual dosage/units, and observations. Medical completion requires product
  and dosage. Existing guide-based manual records also retain treatment details.
- Pig health group can be Piglets, Growers, or Breeding, independently of feeding
  stage. Existing pigs retain their feeding-stage fallback until explicitly assigned.
- Automatic occurrences use stable IDs and birth dates. Pending generated dates
  follow birth-date changes; schedule changes hide obsolete occurrences. Completed
  records and explicitly customized dates are preserved.
- Medication, vaccination, and deworming require a recorded approval reference and
  an enabled protocol. Bundled medical templates remain unapproved reference data.
  The supplied manuals were not used to prescribe or prefill actual dosages.
- Admin app sessions reconcile shared schedules on open/resume, pig changes, and
  runtime refresh, within the existing 60-day horizon. Caretakers sync generated
  records and complete them. No server-side scheduler was introduced; a caretaker-
  only deployment needs an Admin refresh to extend the stored horizon.
- Legacy health-guide reminders remain manual reference-review records, separate
  from automatic farm protocols; no manual catalog entry auto-generates treatment.

## Database rollout

Apply `supabase/health_management_migration.sql` after the existing
`farm_reminders_migration.sql` and health-guide/base schema. Apply before deploying
this app version. The migration is transactional and rerunnable.

No new tables and no dropped records. Existing `farm_reminder_records` stores
schedules and occurrences. `pigs` gains nullable `health_group`; `health_reminders`
gains product, dosage, and observations. `health_guides`, profiles, cages, auth
roles, and IoT tables retain their structure. The legacy JSON key `requires_vet`
is deliberately retained for stored-record compatibility; Dart uses
`requiresApproval`. Its meaning is protocol verification, not a veterinarian role.

RLS restricts schedule inserts to Admin. Triggers restrict Caretaker changes to
completion fields, reject inactive medical protocols and future treatment dates,
and preserve completed records against stale generation. Caretaker completion uses
UPDATE rather than UPSERT to avoid insertion privileges. Historical guide reminders
are paged when fetched and no longer truncated to 100 records in local storage.

## Changed areas

- Auth repository and AppUser: reject unsupported roles.
- Pig model, repository, and edit screen: separate health-group persistence.
- Reminder domain, controller, repository, care-plan and schedule screens:
  Admin management, protocol gating, deletion, completion form and history.
- Health reminder model/repositories/screens: actual treatment fields, Admin-only
  schedule actions, retained local history and paginated cloud reads.
- `supabase/health_management_migration.sql`: additive schema and write guards.
- Flutter and PGlite tests: role rejection, audience matching, history preservation,
  caretaker permissions, medical completion, narrow layouts and SQL authorization.

## Verification

- `flutter analyze`: PASS, no issues.
- Targeted health, reminders, care-plan, login, dashboard and widget tests: 36 PASS.
- Full suite: 135 passed, 4 failed before adding the three new unit tests.
  The same four failures reproduce on unchanged revision `97a576b`:
  `farm_art_test.dart` (sensor readings), `shared_water_test.dart` (two cases),
  `water_tank_card_test.dart` (unavailable label). These modules were not changed.
- `node scripts/tests/sql/health_management.test.mjs`: PASS against local PGlite;
  migration rerun, Admin writes, Caretaker restrictions/completion, approval checks,
  inactive protocols, actual treatment fields and stale history preservation.
- Production SQL/RLS, physical mobile screenshots, APK build, hardware: NOT RUN.

After rollout, verify with real Admin/Caretaker accounts: create and approve a
protocol, edit a birth date, disable/delete a protocol, complete a task from a
second device, and confirm actual details remain after both devices sync.
