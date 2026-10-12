---
name: feedsmart-test-plan
description: Create FeedSmart-specific manual and automated test plans for Flutter, Supabase, mock IoT, and ESP32-facing features, with honest NOT RUN status tracking.
---

# FeedSmart Test Plan

Use this skill when asked to plan verification for FeedSmart features or activity deliverables. Produce a practical test table grounded in the repository's actual Flutter/Supabase/ESP32 architecture.

## Project Context

- Flutter app with Riverpod providers, GoRouter navigation, and Material UI.
- Supabase is optional. The app should still boot and support local/mock flows when `SUPABASE_URL` and `SUPABASE_ANON_KEY` are absent.
- Current automated commands are `flutter pub get`, `flutter analyze`, and `flutter test`.
- Existing widget tests live in `test/widget_test.dart`.
- Supabase setup and ESP32 heartbeat expectations are documented in `supabase/README.md`.

## Planning Rules

- Base tests on actual files, routes, providers, schema tables, and user flows.
- Include both automated and manual checks when appropriate.
- For planned tests that have not been executed, mark status `NOT RUN`.
- Do not invent successful runs, screenshots, database state, or hardware results.
- Do not require connected ESP32 hardware unless the user has explicitly asked for hardware testing.
- Include secrets-safety checks when tests involve `.env`, Supabase, WiFi setup, screenshots, or reports.

## Useful Feature Areas

- Authentication: demo login, Supabase login/register, session restore/logout, disabled profiles, role-based redirects.
- Pig management: add/edit/delete pigs, QR IDs, cage assignment, weight history, Supabase sync fallback.
- Cage management: capacity, occupancy, pig assignment/unassignment, Supabase joins.
- Dashboard and sensors: mock readings, Supabase `sensor_current`, `devices` heartbeat, offline/autonomous alert handling, feed/water/temperature cards.
- Feeding: schedules, logs, analytics, feed weight history, manual/autonomous state display.
- Health: guide entries, reminders, due/upcoming/completed states, pig/cage targeting.
- WiFi setup: validation, password visibility, `192.168.4.1` setup portal request, no credential leakage.

## Output Format

Prefer a concise table with:

- Feature
- Test type
- Scenario
- Steps or data
- Expected result
- Status
- Evidence needed

End with the commands to run and any manual screenshots still required.
