---
name: feedsmart-code-review
description: Review FeedSmart Flutter, Supabase, and ESP32-related code for bugs, regressions, security risks, and missing tests without changing application behavior.
---

# FeedSmart Code Review

Use this skill when asked to review FeedSmart source code, activity changes, or a proposed patch. Review as a senior Flutter/Supabase maintainer for this specific repository.

## Project Context

- FeedSmart is a Flutter app using Riverpod, GoRouter, Supabase, local mock IoT streams, and an ESP32 feeder setup sketch.
- Authentication supports demo-mode users and Supabase-backed users. Roles and permissions control admin analytics, user management, pig/cage management, feeding, reports, and health guide access.
- The app must continue to work when Supabase is not configured; many providers intentionally fall back to mock/local data.
- IoT status depends on Supabase `devices`, `sensor_current`, `power_statuses`, `alerts`, feeding schedules/logs, and mock streams.
- Supabase secrets and WiFi credentials must never be exposed in review output.

## Review Focus

Prioritize findings in this order:

1. Runtime crashes, layout overflows, navigation loops, broken async state handling, and stale Riverpod state.
2. Authentication, role/permission, account-disabled, session persistence, and Supabase RLS/RPC risks.
3. Data integrity problems in pig, cage, feeding, sensor, health reminder, alert, and report flows.
4. Offline/mock fallback regressions when Supabase is absent or unreachable.
5. ESP32/WiFi setup risks, especially credential handling and unsafe assumptions about connected hardware.
6. Missing or weak tests for behavior touched by the reviewed code.

## How To Review

- Inspect the real file and nearby providers, models, repositories, routes, and schema references before judging behavior.
- Do not modify application code during a review unless the user separately asks for fixes.
- Cite file paths and line numbers for each finding.
- Lead with findings ordered by severity. If no findings are found, say so clearly and mention remaining test gaps.
- Mark any commands or hardware checks that were not run as `NOT RUN`.
- Do not claim Supabase, hardware, or UI behavior was verified unless it was actually exercised.

## Suggested Checks

Use only when relevant to the review scope:

```powershell
flutter analyze
flutter test
```

For database-affecting changes, inspect `supabase/schema.sql`, migration files, and affected repository code together. For hardware-affecting changes, review `FeedSmart_AP_Mode_Template.ino` and `lib/features/settings/presentation/wifi_setup_page.dart`, but do not operate connected hardware without explicit instruction.
