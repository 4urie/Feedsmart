# SwineSense Android APK updates

## Implementation and deployment status

The updater is implemented in `lib/features/app_update/` with a native Android
bridge in `android/app/src/main/kotlin/com/example/feedsmart/`. It is for direct
APK distribution. It does not install silently or uninstall the existing app.
The Supabase migration and example publication SQL are separate files; they have
**not been applied to the live project** and no APK has been uploaded or published.
Android device download, installer, and data-preservation testing is **NOT RUN**:
`adb devices` reported no connected devices during implementation.

### Existing signing configuration (inspected, unchanged)

- Application ID and namespace: `com.example.feedsmart`.
- `android/app/build.gradle.kts` explicitly uses
  `signingConfig = signingConfigs.getByName("debug")` for release builds.
- No `.jks`, `.keystore`, or `key.properties` file was found in the project.
- The standard `%USERPROFILE%\.android\debug.keystore` exists on this computer.
- No production signing configuration is present. A key stored elsewhere may
  exist; this inspection cannot prove otherwise.
- No signing files, credentials, Gradle signing settings, or application ID were
  changed. No keystore was generated. `pubspec.yaml` remains `1.0.0+1` until the
  release owner chooses the next build number.

An APK originally installed with `flutter run` normally uses the debug key from
the machine that built it. Building on a different machine, losing/recreating
that key, or using a new production key will produce an incompatible signature.
Confirm the certificate of an APK already installed on a representative phone
against the candidate release with Android SDK Build Tools:

```powershell
# Use your installed SDK Build Tools version and actual APK paths.
apksigner verify --print-certs existing-installed-build.apk
apksigner verify --print-certs candidate-update.apk
```

The signer certificate SHA-256 digests must match. This is a **certificate** hash,
different from the APK file checksum used below. If you do not have the old APK,
`adb shell pm path com.example.feedsmart` identifies its installed base APK; pull
it to a private local directory for inspection. Do not uninstall it to obtain it.

### Safely adopting a production signing key later

Do not replace the current key as part of an ordinary update. First inventory
existing installations/certificates and verify backup and restore of local-only
records, preferences, sessions, and cloud data. With the release owner's approval,
create a dedicated production keystore outside source control, store its passwords
in a password manager or CI secrets, keep encrypted backups, and configure a
separate release signing configuration using an ignored `key.properties` or CI
environment variables. Pin that identity for all subsequent production builds.

That newly signed APK **cannot normally update existing debug-signed installs**.
Moving those users requires a separately tested migration and installation plan;
an uninstall can erase local data. Keep the current key for compatible interim
updates until that plan is agreed. Android signing-key rotation is a separate,
version-dependent signing-lineage project; this implementation deliberately accepts
only the same current signing certificate and does not attempt rotation.

## Architecture and security

- The existing `SupabaseConfig.client` fetches only the latest active Android row.
  RLS additionally hides drafts, future publications, and inactive releases.
- `app_versions` uses positive increasing Android version codes, an immutable
  published checksum/path, exact byte size, release notes, and a minimum supported
  build. Exactly one active release per platform is permitted.
- `anon` and `authenticated` can read published metadata so the startup check
  works before login. Neither can publish, update metadata, nor upload/delete APKs.
  Even an in-app Admin is not a release publisher. Only a trusted project owner in
  SQL Editor or a backend with the service-role credential can publish.
- The private `app-releases` bucket grants SELECT only for the active published
  APK. Restrictive policies protect it even if another bucket has broad policies.
  No mobile upload/write permission is granted. A signed URL expires after one
  hour and is generated for each download attempt; URLs are not stored in prefs.
- HTTPS is required. Signed downloads must have the configured Supabase origin;
  redirects are refused. APKs are streamed to private app cache, bounded by the
  published size (maximum 512 MiB), and verified using SHA-256 before installation.
  The Supabase plan's global upload limit must also accommodate the actual APK.
- Interrupted downloads delete the `.part` file and retry from the beginning.
  Process death can leave a partial file; the next attempt cleans it. Verified
  cached APKs can be reused after re-hashing. The updater only cleans its own
  `cacheDir/app-updates` directory, never app databases or preferences.
- A checksum protects against corruption when the published metadata is trusted;
  it is not a substitute for signing. Android independently enforces signatures.
  The native bridge also checks the package name, exact higher version code, same
  signing certificate, and hashes the bytes written into the installer session.
- Android `PackageInstaller` is used through Flutter `MethodChannel`, with
  `USER_ACTION_REQUIRED` on Android 12+ and normal system confirmation on older
  versions. This is the maintained Android SDK, not an abandoned install plugin.
  The installer reads its own private session; no broad FileProvider or external
  storage access is added.
- `REQUEST_INSTALL_PACKAGES` and a non-exported status receiver are added.
  Permission is checked before installation. Users explicitly open Android's
  per-app installation settings and return to tap **Install Update**. Denial,
  cancellation, restricted devices, and installer failures leave a retry path.
- Installer status is persisted natively and polled while waiting. A two-minute
  wait enables retry if Android does not return a terminal status. A retry abandons
  the prior owned session. Opening the installer is never reported as success.
- The app checks once on startup, caches successful metadata for six hours, and
  coalesces overlapping checks. Settings > **Check for Updates** bypasses the
  six-hour cache. Failed automatic checks are throttled for one minute in process.
  Updates are not downloaded automatically, avoiding unexpected mobile data use.
- A mandatory update redirects all app routes to the update screen and blocks
  Back/Later. A previously known required update stays enforced across restart and
  offline errors. If the server has never been reachable, the app cannot know about
  a new mandate and preserves offline access. This is a client UX gate, not a
  replacement for server-side authorization or API compatibility controls.
- Later optional releases inherit the earlier minimum supported version. Publishing
  an optional patch must not let a much older client evade a prior mandatory update.
- Offline/mock configurations and non-Android builds do not attempt APK installs.

Dependency change: `crypto: ^3.0.7` is now a direct dependency (already present
transitively). Existing `http`, Riverpod, SharedPreferences, and Supabase are reused.
No package-info, permission, storage, or third-party installer plugin was added;
the native bridge obtains Android package information and the private cache path.

## First installation of the updater

Existing APKs that do not contain this feature cannot discover an update by
themselves. Distribute the first updater-enabled APK once using your current
method (a direct download link is sufficient; a computer is not required).
It must use the same certificate and a higher version code than the installed
build. Keep the package ID unchanged. Verify this in-place update on a test phone.
Subsequent higher builds can then be discovered and installed inside SwineSense.

## Release workflow

1. Apply `supabase/app_updates_migration.sql` **once** as the project owner in
   Supabase SQL Editor. It creates the table, private bucket, policies, and publishing
   function. Do not rerun the full application schema on an existing database.
2. Make the Flutter changes, test them, and increase `version` in `pubspec.yaml`.
   For example `1.0.1+2` is valid only if **every existing installed/published build
   is below 2**. The integer after `+` is Android's version code. Each release
   must increase it. Flutter `--build-number` overrides also count: track them.
3. Confirm the signing certificate against existing installations and retain the
   same application ID. Ensure local build configuration contains only the public
   Supabase URL/anon key; never put a service-role credential in Flutter assets,
   dart-defines, APK metadata, screenshots, or source control.
4. Build the universal APK and run QA:

   ```powershell
   flutter pub get
   flutter analyze
   flutter test
   flutter build apk --release
   ```

   Output: `build/app/outputs/flutter-apk/app-release.apk`. The current project
   signs this with the existing debug key; **release mode does not imply a
   production signing key**. Do not publish without the signing/device checks.
5. Compute the byte count and checksum **after the final signed build**:

   ```powershell
   $releaseApk = Get-Item -LiteralPath 'build/app/outputs/flutter-apk/app-release.apk'
   $releaseApk.Length
   (Get-FileHash -LiteralPath $releaseApk.FullName -Algorithm SHA256).Hash.ToLowerInvariant()
   ```

6. In Supabase Dashboard > Storage > `app-releases`, upload that exact APK to a
   new path such as `android/2/swinesense-1.0.1-2.apk`. Set APK MIME type to
   `application/vnd.android.package-archive` (octet-stream is also accepted).
   Never overwrite an existing release object. Keep old objects during rollout;
   an already issued signed URL can remain usable until its expiry.
7. Copy `supabase/publish_android_release.example.sql`, replace version, build,
   object path, lowercase SHA-256, byte size, notes, and mandatory setting.
   Execute in SQL Editor as project owner. The function checks object existence
   and byte size, rejects reused/lower codes, and atomically activates the new
   release while deactivating the old one. It cannot calculate the remote file
   checksum itself; supply the locally verified final artifact hash.
8. On a phone running the updater-enabled build, open Settings > Check for
   Updates. Download, deny and then grant permission, confirm installation in
   Android, reopen, and verify the version and retained farm records/preferences.
   A normal startup uses the six-hour cache; the manual check is immediate.

Use `is_mandatory` only after testing the APK on supported devices. To require
only users below a specific build, publish with
`p_minimum_supported_version_code` set to that floor. Publication never lowers
the previous floor. Do not mark an update mandatory before its artifact is tested.

### Withdraw or replace a bad release

As project owner, `update public.app_versions set is_active=false where
version_code=<bad_build>;` withdraws it from new metadata/download requests.
Clients that cached it need **Check for Updates** to fetch the withdrawal. Existing
signed links and downloaded copies cannot be instantly revoked by RLS. Fix the
problem and publish a **higher** build, keeping the required minimum floor.
Do not overwrite the bad object or advertise a lower Android version code as a
rollback. Android does not perform a normal in-place downgrade.

## Verification record and device acceptance plan

Implementation checks on November 7, 2026:

- `flutter pub get`: PASS; only `crypto` changed from transitive to direct.
- `flutter analyze --no-pub`: PASS, no issues.
- All 14 updater tests: PASS, including actual file streaming/hash checks with
  mocked HTTP and real router mandatory-update enforcement.
- `node scripts/tests/sql/app_updates.test.mjs`: PASS in local PGlite.
- Full `flutter test --no-pub`: 135 passed, 4 failed in existing sensor/water UI
  expectations (`farm_art_test.dart`, `shared_water_test.dart`, and
  `water_tank_card_test.dart`). All four failures were reproduced in an isolated
  archive of the original HEAD commit. These unrelated widgets/tests were not modified.
- `flutter build apk --release --no-pub`: PASS, universal APK approximately
  79.9 MB. Kotlin reported cross-drive incremental-cache errors before falling
  back successfully. No signing or Gradle workaround was applied.
- Final APK inspection: package `com.example.feedsmart`, version `1.0.0` / code
  `1`, minimum API 24, target/compile API 36, `REQUEST_INSTALL_PACKAGES` present.
  `apksigner verify` passed and identifies an Android Debug certificate. This
  validation build is not a published update; increase the version code before
  distributing it. No installed-phone certificate comparison was possible.
- Supabase live migration, real Storage download, Android installation, and
  in-place data retention: **NOT RUN**; no connected Android device, and no live
  release was published.

The universal APK is larger than 50 MB. Confirm the project's global Supabase
Storage upload limit accommodates it; the bucket's limit alone cannot override
the project/plan limit. Do not publish a smaller ABI-specific APK to all phones
without verifying that every intended phone supports that ABI.

Automated tests are in `test/app_update_test.dart`; database tests run with
`node scripts/tests/sql/app_updates.test.mjs` using local PGlite and a minimal
Storage schema. They do not contact the production database or Storage API.

| Scenario | Automated coverage | Android device acceptance |
| --- | --- | --- |
| No update | Equal build and no active release | NOT RUN: compare installed build with active metadata |
| New update | Higher code, cache, manual refresh, overlapping checks | NOT RUN: startup notice and manual check on phone |
| Mandatory update | Required floor, persisted offline gate, real router/back restriction, narrow UI | NOT RUN: cold start/offline/restart and system Back on phone |
| APK download success | Stream to private test directory, SHA-256, exact bytes, cache reuse, progress | NOT RUN: HTTPS signed URL from real Storage on phone |
| APK download failure | Interrupted stream cleanup and retry, rejected redirects/sizes | NOT RUN: disable network mid-download, low disk, kill/reopen app |
| Incorrect checksum | Corrupt bytes rejected, partial deleted, changed cached file never installed | NOT RUN: publish a test-only wrong hash and confirm installation blocked |
| Installation permission denied | No install call, explicit settings action, denied/granted return, cancellation | NOT RUN: Android 8+ per-app permission and managed-device restriction |
| Network unavailable | Non-blocking error before first successful check; known mandatory gate persists | NOT RUN: airplane mode and invalid/expired signed URL |
| Existing user's data retained | No uninstall or data-deletion code; same package/cert enforced natively | NOT RUN: snapshot real test records/settings, update in place, verify all remain |
| Security/publishing | Local SQL RLS, storage fences, immutable metadata, increasing codes, private bucket | NOT RUN: validate policies and signed URLs on the deployed Supabase project |

Run installation acceptance on the minimum supported Android API and current
Android 14/15/16 devices or emulators, including one OEM phone. Also test wrong
certificate, wrong application ID, lower build, installer cancellation, installer
failure, and successful reopening after replacement. Never use production farm
records for destructive test setup. Record actual results before describing the
feature as fully working or production verified.

## Platform references

- [Android PackageInstaller](https://developer.android.com/reference/android/content/pm/PackageInstaller)
- [Require user action](https://developer.android.com/reference/android/content/pm/PackageInstaller.SessionParams#setRequireUserAction(int))
- [Android app signing](https://developer.android.com/studio/publish/app-signing)
- [Supabase Storage access control](https://supabase.com/docs/guides/storage/security/access-control)
- [Supabase signed URLs for Flutter](https://supabase.com/docs/reference/dart/storage-from-createsignedurl)

This direct-APK flow is separate from Google Play distribution. Review Google
Play's installation-permission rules before using this same manifest in a Play
release; do not assume a direct-distribution updater is an approved Play update flow.

## Created and modified files

Created:

```text
lib/features/app_update/domain/app_release.dart
lib/features/app_update/data/android_update_platform.dart
lib/features/app_update/data/apk_downloader.dart
lib/features/app_update/data/apk_downloader_io.dart
lib/features/app_update/data/apk_downloader_stub.dart
lib/features/app_update/data/app_release_repository.dart
lib/features/app_update/data/app_update_providers.dart
lib/features/app_update/data/app_update_service.dart
lib/features/app_update/presentation/app_update_runtime.dart
lib/features/app_update/presentation/app_update_screen.dart
android/app/src/main/kotlin/com/example/feedsmart/AppUpdateChannel.kt
android/app/src/main/kotlin/com/example/feedsmart/UpdateInstallReceiver.kt
supabase/app_updates_migration.sql
supabase/publish_android_release.example.sql
test/app_update_test.dart
scripts/tests/sql/app_updates.test.mjs
docs/android-app-updates.md
```

Modified:

```text
android/app/src/main/AndroidManifest.xml
android/app/src/main/kotlin/com/example/feedsmart/MainActivity.kt
lib/app/app_router.dart
lib/app/feed_smart_app.dart
lib/features/settings/presentation/settings_screen.dart
pubspec.yaml
pubspec.lock
supabase/README.md
```

Generated APKs, build logs, and temporary baseline-test files live under ignored
`build/`; they are not source changes or published releases.
