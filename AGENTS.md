# FeedSmart Agent Guide

Project: FeedSmart

Private repository: https://github.com/4urie/Feedsmart

Group members:
- Aurie Nellas
- Almomento Karl
- Jehan Paccial

## Project Overview

FeedSmart is a Flutter capstone app for pig-farm feeding and monitoring. The app uses Riverpod for state management, GoRouter for navigation, Supabase for optional cloud persistence/authentication, and mock/local IoT streams when Supabase or hardware is not configured. It also includes an ESP32 Arduino sketch for feeder setup and sensor/device integration.

## Important Paths

- `lib/main.dart` initializes Flutter, loads Supabase configuration, and mounts the root Riverpod `ProviderScope`.
- `lib/app/` contains the app shell, router, and theme.
- `lib/features/auth/` contains login, registration, role/permission logic, and session persistence.
- `lib/features/dashboard/` shows live sensor, feeder, alert, health reminder, and KPI summaries.
- `lib/features/iot/iot_providers.dart` connects mock IoT streams, Supabase sensor tables, device heartbeat status, alerts, schedules, and feeding logs.
- `lib/features/pigs/` contains pig CRUD, QR scanning, pig detail pages, and Supabase sync.
- `lib/features/cages/` contains cage management and pig assignment.
- `lib/features/health/` contains health guide and reminder features.
- `lib/features/settings/presentation/wifi_setup_page.dart` sends WiFi credentials to the ESP32 setup portal.
- `lib/models/` contains shared domain models.
- `lib/services/mock_iot_service.dart` provides local demo sensor, power, alert, pig, and feed data.
- `supabase/schema.sql` and `supabase/*.sql` define database tables, RLS-related setup, RPCs, migrations, and seed data.
- `supabase/README.md` documents Supabase setup and the ESP32 heartbeat contract.
- `firmware/FeedSmart_ESP32_1/FeedSmart_ESP32_1.ino` is the ESP32 setup/firmware template.
- `test/widget_test.dart` contains current Flutter widget tests.
- `.agents/skills/` contains project-specific custom Codex skills for this activity.
- `docs/agent-skills/` contains demonstration outputs and the activity report.

## Setup

1. Install Flutter and platform tooling for the target device.
2. Run dependency restore:

```powershell
flutter pub get
```

3. For Supabase-backed runs, create `.env` from `.env.example` with:

```env
SUPABASE_URL=https://your-project-ref.supabase.co
SUPABASE_ANON_KEY=your-anon-public-key
```

4. Apply database setup from `supabase/README.md`. For a new database, run `supabase/schema.sql`; for existing FeedSmart databases, prefer the migration scripts named in that README.
5. Run the app:

```powershell
flutter run
```

The app can start without Supabase credentials and will use local/mock data for supported flows.

## Verification Commands

Use these commands when relevant and report their real output honestly:

```powershell
flutter pub get
flutter analyze
flutter test
```

Optional platform checks:

```powershell
flutter run
flutter build apk
```

Do not operate connected ESP32 hardware or farm devices unless the user explicitly asks for that hardware action.

## Coding Conventions

- Follow `analysis_options.yaml`, which includes `package:flutter_lints/flutter.yaml`.
- Use the existing feature-first layout under `lib/features/<feature>/`.
- Prefer Riverpod providers/notifiers for shared app state.
- Keep navigation changes in `lib/app/app_router.dart`.
- Preserve offline/mock behavior when adding Supabase-backed features.
- Keep Supabase access behind repository/provider classes where the codebase already does so.
- Treat role and permission checks as user-facing security behavior; review redirects and UI gating together.
- Keep UI responsive on phone-sized screens; existing tests already check a pig detail layout regression.
- Keep comments short and useful. Do not add broad rewrites or formatting churn while doing focused work.

## Secrets And Safety

- Do not commit `.env`, real Supabase keys, passwords, WiFi credentials, device tokens, or personal data.
- `.env.example` may contain placeholders only.
- Public Supabase anon keys still belong in local configuration or deployment settings, not in screenshots or activity evidence.
- Do not expose screenshots containing real credentials, live personal accounts, private database rows, or local network passwords.
- Never fabricate screenshots, test passes, PDF evidence, deployments, or hardware results.
- If a check is planned but not run, mark it `NOT RUN` and explain why.

## Git Guidance

- Check `git status --short --branch` before making changes.
- Preserve user changes. Do not reset, checkout, or overwrite unrelated modified files.
- For the agent-skills activity, commit only the files created or updated for the activity.
