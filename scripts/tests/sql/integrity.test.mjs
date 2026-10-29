import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
const migration = await readFile(new URL('../../../supabase/data_integrity_recovery.sql', import.meta.url), 'utf8');
await db.exec(`
  CREATE ROLE anon; CREATE ROLE authenticated;
  CREATE SCHEMA auth;
  CREATE FUNCTION auth.uid() RETURNS uuid LANGUAGE sql AS
    $$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
  GRANT USAGE ON SCHEMA auth TO authenticated;
  CREATE TABLE public.profiles(id uuid PRIMARY KEY, role text, is_active boolean);
  GRANT SELECT ON public.profiles TO authenticated;
  INSERT INTO public.profiles VALUES
    ('00000000-0000-0000-0000-000000000001', 'admin', true),
    ('00000000-0000-0000-0000-000000000002', 'caretaker', true),
    ('00000000-0000-0000-0000-000000000003', 'caretaker', false);
  CREATE TABLE public.sensor_current(device_id text PRIMARY KEY, ambient_c numeric, updated_at timestamptz);
  CREATE TABLE public.sensor_readings(id text PRIMARY KEY, temperature numeric, timestamp timestamptz);
  CREATE TABLE public.power_statuses(id text PRIMARY KEY, battery_percent int, timestamp timestamptz);
  CREATE TABLE public.daily_consumption(date date PRIMARY KEY, feed_grams int, updated_at timestamptz);
  CREATE TABLE public.feeding_logs(id text PRIMARY KEY, grams int, timestamp timestamptz);
  CREATE TABLE public.feed_commands(id text PRIMARY KEY, status text, created_at timestamptz);
  CREATE TABLE public.rfid_scans(id text PRIMARY KEY, uid text, scanned_at timestamptz);
  CREATE TABLE public.pigs(rfid text PRIMARY KEY, weight_kg numeric, updated_at timestamptz);
  CREATE TABLE public.cages(id text PRIMARY KEY, feed_consumed_grams int, updated_at timestamptz);
  CREATE TABLE public.devices(device_id text PRIMARY KEY, battery_percent int, last_seen_at timestamptz, updated_at timestamptz);
  INSERT INTO public.sensor_current VALUES ('esp32_1', 25, '2026-10-29T10:00:00+08:00');
`);
await db.exec(migration);
const rows = async (sql) => (await db.query(sql)).rows;
let history = await rows('SELECT * FROM metric_history ORDER BY id');
assert.equal(history.length, 1);
assert.equal(history[0].operation, 'baseline');
assert.equal(history[0].source_time.toISOString(), '2026-10-29T02:00:00.000Z');
await db.exec(migration);
assert.equal((await rows('SELECT * FROM metric_history')).length, 1, 'idempotent baseline');

await db.exec("UPDATE sensor_current SET ambient_c = 27, updated_at = clock_timestamp() WHERE device_id = 'esp32_1'");
history = await rows('SELECT * FROM metric_history ORDER BY id');
assert.equal(history.length, 2);
assert.equal(history[0].payload.ambient_c, 25, 'old measurement retained');
assert.equal(history[1].payload.ambient_c, 27);
assert.equal(history[1].clock_warning, false);
await db.exec("DELETE FROM sensor_current WHERE device_id = 'esp32_1'");
assert.equal((await rows('SELECT * FROM metric_history ORDER BY id DESC LIMIT 1'))[0].operation, 'delete');
await assert.rejects(db.exec("UPDATE metric_history SET payload = '{}'"), /append-only/);
await assert.rejects(db.exec('DELETE FROM metric_history'), /append-only/);
await db.exec("INSERT INTO sensor_readings VALUES ('future', 99, clock_timestamp() + interval '1 day'), ('missing', 25, NULL)");
assert.equal((await rows("SELECT count(*)::int AS n FROM metric_history WHERE clock_warning AND operation = 'insert'"))[0].n, 2);
await db.exec("INSERT INTO backup_runs(id, status) VALUES ('test-run', 'running')");
await assert.rejects(db.exec("UPDATE backup_runs SET status = 'completed'"), /completed_backup_has_artifact/);

async function asUser(id, body) {
  await db.query("SELECT set_config('request.jwt.claim.sub', $1, false)", [id]);
  await db.exec('SET ROLE authenticated');
  try { await body(); } finally { await db.exec('RESET ROLE'); }
}
await asUser('00000000-0000-0000-0000-000000000002', async () => {
  assert.equal((await rows('SELECT count(*)::int AS n FROM metric_history'))[0].n, 5);
  assert.equal((await rows('SELECT * FROM backup_runs')).length, 0, 'caretaker cannot read backup details');
  await assert.rejects(db.exec("INSERT INTO backup_runs(id,status) VALUES ('fake','completed')"), /permission denied/);
  await assert.rejects(db.exec('DELETE FROM metric_history'), /permission denied/);
  await assert.rejects(db.exec('TRUNCATE metric_history'), /permission denied/);
});
await asUser('00000000-0000-0000-0000-000000000001', async () => {
  assert.equal((await rows('SELECT * FROM backup_runs')).length, 1);
});
await asUser('00000000-0000-0000-0000-000000000003', async () => {
  assert.equal((await rows('SELECT * FROM metric_history')).length, 0, 'inactive user denied');
});
await db.exec('SET ROLE anon');
await assert.rejects(db.exec('SELECT * FROM metric_history'), /permission denied/);
await db.exec('RESET ROLE');
await db.exec("INSERT INTO devices VALUES ('esp32_1', 80, clock_timestamp(), clock_timestamp())");
const deviceCount = (await rows('SELECT count(*)::int AS n FROM metric_history'))[0].n;
await db.exec("UPDATE devices SET last_seen_at = clock_timestamp() + interval '10 seconds', updated_at = clock_timestamp()");
assert.equal((await rows('SELECT count(*)::int AS n FROM metric_history'))[0].n, deviceCount);
await db.exec('UPDATE devices SET battery_percent = 79');
assert.equal((await rows('SELECT count(*)::int AS n FROM metric_history'))[0].n, deviceCount + 1);
// Exercise the post-restore safeguards without a live database or hardware.
await db.exec(`
  CREATE TABLE auth.users(id uuid PRIMARY KEY);
  INSERT INTO auth.users SELECT id FROM profiles;
  ALTER TABLE pigs ADD COLUMN cage_id text;
  CREATE TABLE feeding_schedules(id text, cage_id text, enabled boolean, updated_at timestamptz);
  INSERT INTO feeding_schedules VALUES ('daily', NULL, true, now());
  ALTER TABLE feed_commands ADD COLUMN handled_at timestamptz, ADD COLUMN updated_at timestamptz;
  INSERT INTO feed_commands(id, status, created_at) VALUES ('old', 'pending', now());
  CREATE TABLE feeder_control_requests(id bigint, status text, handled_at timestamptz);
  INSERT INTO feeder_control_requests VALUES (1, 'pending', NULL), (2, 'claimed', NULL);
  CREATE FUNCTION public.handle_new_user() RETURNS trigger LANGUAGE plpgsql AS $$ BEGIN RETURN NEW; END; $$;
  SET session_replication_role = replica;
`);
const beforeRestore = (await rows('SELECT count(*)::int AS n FROM metric_history'))[0].n;
await db.exec(await readFile(new URL('../../../supabase/after_database_restore.sql', import.meta.url), 'utf8'));
assert.equal((await rows("SELECT status FROM feed_commands WHERE id = 'old'"))[0].status, 'failed');
assert.equal((await rows('SELECT enabled FROM feeding_schedules'))[0].enabled, false);
assert.equal((await rows("SELECT count(*)::int AS n FROM feeder_control_requests WHERE status = 'failed'"))[0].n, 2);
assert.equal((await rows('SELECT count(*)::int AS n FROM metric_history'))[0].n, beforeRestore);
await assert.rejects(db.exec('DELETE FROM metric_history'), /append-only/);
await db.close();
console.log('PASS: timestamps, immutable history, corrections, baseline rerun, clock flags, access policies, and restore safeguards.');
