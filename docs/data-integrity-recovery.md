# Data integrity, daily backups, and recovery

## Activate the feature

1. On an existing FeedSmart database, run `supabase/data_integrity_recovery.sql`
   in Supabase SQL Editor. Do not rerun the full schema or seed scripts on live data.
   For a new database, apply the existing schema and feeder migrations first.
2. Build and install the updated Flutter app. Supabase-backed Reports now reads
   saved database history; local/demo mode continues to use demo records.
3. Commit the workflow and scripts to the **private** repository's default branch.
4. In GitHub Settings > Secrets and variables > Actions, add:
   - `SUPABASE_DB_URL`: database password connection string, using the direct
     endpoint or **session pooler on port 5432**. This is not the anon API key.
     Use `sslmode=require` or stronger. The session pooler supports IPv4 runners.
   - `BACKUP_PASSPHRASE`: a unique random secret of at least 32 characters, with no
     line breaks. Keep an independent copy in a password manager for recovery.
     Do not put either secret in the app, a commit, screenshots, or chat.
5. In Actions > Daily database backup, run **Run workflow** once. Confirm that
   the encrypted artifact uploads and Reports > Recovery records a completed run.

The workflow is scheduled for **02:17 Asia/Singapore**, or **18:17 UTC** the
preceding day, with 7-day artifact retention. GitHub schedules can be delayed or
missed; a daily schedule is not a guarantee of an exact execution time. Use the
admin Recovery tab and GitHub's workflow failure notifications. No run or a last
successful run older than 26 hours is shown as overdue/unavailable.

Supabase Free does not provide the paid daily-backup feature. This workflow uses
off-site CLI exports. GitHub Actions minutes/artifact storage and Supabase storage
and egress limits still apply. Monitor usage as history grows; no history is
silently deleted to stay within a quota. Keep another encrypted off-site copy if
seven days or reliance on one GitHub account is insufficient.

## Check data integrity in the app

Open **Reports & History > Sensors** after activating the migration and app:

1. Find a saved reading. Its **Source time** is the time supplied by the source;
   **Recorded** is the database's receipt time. The app displays your device's
   timezone. CSV exports include full UTC timestamps and raw measurement fields.
2. After the next normal sensor update, refresh. The new entry should appear and
   the previous entry should remain. Identical sensor values at different sample
   times are legitimate separate records.
3. Existing records imported by the migration are labeled **Imported existing
   record**. Their receipt time is the import time, not a claim about when they
   originally arrived.
4. A missing source clock, a non-finite time, a time before 2000, or a source time
   more than five minutes ahead of the database is flagged. A delayed but valid
   past measurement keeps its original timestamp.
5. If Supabase cannot be read, the app shows an error; it does not replace cloud
   history with demo readings. An empty history is shown as empty.

The tabs display the latest **200** matching history entries. “Export displayed”
exports that visible set, not the entire database. Full history remains in the
database and the backup. Feeding includes both command state changes and feeding
logs; these are separate events, not multiple physical portions.

For a database-side check, run **`supabase/verify_data_integrity.sql`** in SQL
Editor. It is read-only. Confirm:
- Capture triggers are enabled on all ten source tables.
- Both history timestamp columns use `timestamp with time zone`.
- History grows as normal source records arrive.
- Clock warnings are understood rather than silently replacing event times.
- Direct client writes to history and backup status are not granted.

Do not test history deletion or update against live records. The local SQL test
does that in an isolated PostgreSQL-compatible database instead.

## What is recorded

`metric_history` stores the complete source row as JSON, a stable source key,
operation, source time, database receipt time, and clock-warning flag. Inserts,
updates, and deletes are captured transactionally for:

- Sensor current values and sensor readings: temperature, feed, water, humidity,
  air quality and voltage fields present in those rows.
- Power status and daily consumption.
- Feeding logs, command state changes, RFID scans, pig records and cage totals.
- Device battery/Wi-Fi/readiness state changes. A heartbeat that changes only
  `last_seen_at`/`updated_at` does not create a redundant history row.

Regular clients can read authorized history but cannot insert, edit, delete or
truncate it. Corrections are made to source records and create new history. The
database owner still has maintenance authority; this is not cryptographic
tamper-proof storage. If history capture fails, the source transaction also fails
instead of quietly dropping its history.

The system preserves metrics **received by Supabase**. It cannot reconstruct
samples never transmitted by an offline controller, or overwritten data from
before this migration. Existing device timing/NTP and source access policies
remain necessary. A server receipt timestamp does not prove a sensor's accuracy.

## Backup contents and verification

The job exports roles, schema and data through the pinned Supabase CLI. The data
dump is a consistent PostgreSQL snapshot; avoid schema migrations during the
separate role/schema/data export commands. The job requires vital farm tables and
Auth users to be present in the COPY export, computes file checksums and row
counts, then encrypts the compressed bundle using GPG AES-256.

Before upload it decrypts the exact archive into temporary storage and checks the
manifest, file hashes and COPY row counts. Only encrypted data and a checksum file
are uploaded. A completed `backup_runs` record is written **after** artifact upload.
That confirms export/integrity/upload, not a successful database restore drill.
Interrupted runs can remain “running”; the app labels old ones stalled.

The backup includes vital records, historical metrics, Auth user data, public
schema/functions/policies and storage metadata supported by the CLI. It does not
include Storage object bytes, firmware, external secrets, project API keys, OAuth
configuration, Edge Function deployments, or Supabase's encryption root key.
Keep those separately. This project currently relies on a custom `auth.users`
trigger; `after_database_restore.sql` recreates it from the restored public
function and re-enables feeder Realtime publications.

## Recovery drill / disaster recovery

1. Keep controllers disarmed and disconnect the app from the recovery target.
   Choose the last known-good encrypted artifact from the private repository's
   Actions run. Download it before its seven-day retention expires.
2. Install Python 3.11+, GPG, and PostgreSQL `psql` on a trusted machine. Load
   `BACKUP_PASSPHRASE` into the process environment from your password manager.
3. Verify and extract without connecting to a database:

   ```powershell
   python scripts/backup_database.py verify --archive backups/database.tar.gz.gpg --output recovery-output
   ```

   The output directory must not already exist. Keep extracted SQL private: it
   contains farm records and Auth data. Never commit it.
4. Create a **new, empty Supabase project**, enable any required extensions and
   configure its Auth settings. Set `RESTORE_DB_URL` in the process environment.
   Do not use the original/live database as a drill target.
5. Run:

   ```powershell
   python scripts/restore_database.py --archive backups/database.tar.gz.gpg --confirm-new-project
   ```

   The script re-verifies the encrypted archive, rejects the same source identity
   and a populated destination, and uses a single fail-on-error transaction.
   It restores records, fails old pending/processing commands, disables schedules,
   checks key relationships, restores the Auth trigger, and enables Realtime.
   It never sends a feeding command. Do not use this automated path for projects
   with Vault/column encryption without following Supabase's encryption-key
   migration process. Custom managed-schema changes beyond the known Auth trigger
   require separate restoration.
6. Run `supabase/verify_data_integrity.sql`. Compare vital table counts against the
   archive's `manifest.json`, check a sample of UTC readings, sign-in/roles, pig/cage
   relationships and history. Reconfigure project credentials in a test app.
7. Record the drill duration and outcome. Only after validation should you change
   production connection settings, review/re-enable schedules, and separately
   authorize hardware operation. Also update the backup job's connection secret.

Daily backups can lose all changes since the last successful snapshot (normally
up to about a day, longer after a missed job). There is no point-in-time recovery
in this implementation. Recovery time depends on archive size and validation;
measure it in a drill rather than claiming an untested recovery time.

## Local verification

```powershell
flutter analyze
flutter test
python -m unittest discover -s scripts/tests -p 'test_*.py' -v
npm ci --prefix scripts/tests/sql
node scripts/tests/sql/integrity.test.mjs
```

The SQL checks run in PGlite, not the live Supabase service. Backup tests use
synthetic data and exercise real encryption/decryption and corruption rejection.
Deployment, an actual scheduled export, and a full new-project restore drill
are **NOT RUN** until credentials are configured and those steps are performed.

References: [Supabase backups](https://supabase.com/docs/guides/platform/backups),
[CLI backup/restore](https://supabase.com/docs/guides/platform/migrating-within-supabase/backup-restore),
[GitHub schedule limitations](https://docs.github.com/en/actions/how-tos/troubleshoot-workflows).
