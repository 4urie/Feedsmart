# FeedSmart Code Review Demo

Skill demonstrated: `feedsmart-code-review`

Reviewed file: `lib/features/auth/data/auth_repository.dart`

Scope: Read-only review of actual FeedSmart authentication repository code. No application code was changed.

## Findings

1. Medium - Disabled Supabase accounts can remain usable from a previously cached local session when Supabase is later unavailable.
   - Location: `lib/features/auth/data/auth_repository.dart:75`, `lib/features/auth/data/auth_repository.dart:99`, `lib/features/auth/data/auth_repository.dart:118`
   - Details: Supabase-mode login persists a serialized `AppUser` to `SharedPreferences`. When `SupabaseConfig.isConfigured` becomes false, `restoreSession()` and `refreshCurrentUser()` return that cached user without rechecking `profiles.is_active`. If a device loses Supabase configuration or is run without `.env`, a previously disabled profile may still restore as an active local session.
   - Suggested follow-up: Separate demo-mode sessions from Supabase sessions or clear persisted Supabase users when Supabase is not configured. Add a test that simulates a cached Supabase user with missing config.

2. Low - Demo credentials are hard-coded and documented by behavior.
   - Location: `lib/features/auth/data/auth_repository.dart:16`
   - Details: Demo mode includes `admin/admin123` and `caretaker/care123`. This may be acceptable for offline demos, but it should never be mistaken for production authentication. The root guide now documents that secrets must not be committed and that checks must distinguish demo behavior from Supabase-backed behavior.
   - Suggested follow-up: Keep demo credentials clearly scoped to offline/demo mode in any user-facing documentation and screenshots.

3. Low - Supabase sign-up returns an in-memory role immediately without re-reading the created profile.
   - Location: `lib/features/auth/data/auth_repository.dart:159`
   - Details: `_registerWithSupabase()` builds `AppUser` from the requested role instead of reading back `public.profiles`. If database triggers, policies, or role defaults differ from the client request, the first session can show a role that has not been confirmed by the database.
   - Suggested follow-up: After sign-up, call `_profileForAuthUser(user.id)` when the profile row is available, or explicitly document why the local role is trusted during the initial session.

## Checks

| Check | Result |
| --- | --- |
| Source inspection | COMPLETED |
| Application code changes | NOT RUN - review only; no app code was modified |
| `flutter analyze` | NOT RUN - not needed for read-only review demo |
| `flutter test` | NOT RUN - not needed for read-only review demo |
| Supabase live auth check | NOT RUN - no live credentials or database operation requested |
