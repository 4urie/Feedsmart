# FeedSmart Test Plan Demo

Skill demonstrated: `feedsmart-test-plan`

Scope: Planned verification table for actual FeedSmart features. These tests are planned only and are intentionally marked `NOT RUN`.

| Feature | Test type | Scenario | Steps or data | Expected result | Status | Evidence needed |
| --- | --- | --- | --- | --- | --- | --- |
| Authentication and role routing | Automated widget/provider plus manual Supabase smoke test | Demo-mode and Supabase-mode login, session restore, logout, disabled profile handling, and role redirects | Run app without `.env` and verify demo login. With test Supabase credentials, create admin/caretaker users, disable a profile, and revisit `/app/more/admin/users` as different roles. | Unauthenticated users land on login, authenticated users land on dashboard, caretakers cannot access admin/user-management routes, disabled profiles are signed out, and no credentials appear in logs or screenshots. | NOT RUN | Terminal output for `flutter test`; screenshots of login/dashboard/admin redirect states with secrets hidden |
| Pig and cage management | Automated widget/provider plus manual UI test | Add/edit pig, generated QR ID, duplicate QR validation, cage assignment, and Supabase sync fallback | Use `AddEditPigScreen` with mocked `pigsNotifierProvider` and `cagesNotifierProvider`; manually add a pig, assign it to a cage, edit weight/stage, and test behavior without Supabase config. | Pig form validates required fields and numeric fields, duplicate QR IDs are rejected, cage occupancy updates, local state updates immediately, and Supabase absence does not crash the app. | NOT RUN | Widget test output; screenshots of add/edit pig and cage occupancy after assignment |
| Dashboard, sensors, and offline feeder status | Automated provider/unit plus manual UI test | Mock sensor readings, Supabase `sensor_current`, `devices` heartbeat, offline/autonomous alert, and feed/temperature status cards | Override IoT providers with fresh and stale heartbeat timestamps; inspect dashboard and sensor pages; optionally seed Supabase rows using a test database. Do not operate hardware unless explicitly requested. | Fresh heartbeat shows online status, stale or missing heartbeat shows Offline / Autonomous Mode, feed/temperature cards use fallback mock data when Supabase is absent, and offline alerts are not spammed more than intended. | NOT RUN | Provider test output; dashboard screenshots for online and offline/autonomous states |

## Planned Commands

```powershell
flutter pub get
flutter analyze
flutter test
```

Command status: `NOT RUN` for this demonstration. The table is a plan, not evidence of successful execution.

## Manual Screenshots To Capture

- Login screen and successful dashboard after demo or test Supabase login.
- Caretaker blocked from an admin-only route.
- Add/edit pig form with cage assignment.
- Dashboard online feeder status.
- Dashboard Offline / Autonomous Mode status.
