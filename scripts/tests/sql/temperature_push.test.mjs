import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';
const db = new PGlite();
await db.exec(`
create role anon; create role authenticated; create role service_role;
create schema auth;
create table auth.users(id uuid primary key);
create function auth.uid() returns uuid language sql as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
create table public.profiles(id uuid primary key,role text,is_active boolean);
create table public.sensor_current(device_id text primary key,ambient_c numeric,updated_at timestamptz);
insert into auth.users values ('00000000-0000-0000-0000-000000000001');
insert into public.profiles values ('00000000-0000-0000-0000-000000000001','caretaker',true);
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
`);
const sql=await readFile(new URL('../../../supabase/temperature_push.sql',import.meta.url),'utf8');
await db.exec(sql); await db.exec(sql);
const query=async (s)=> (await db.query(s)).rows;
await db.exec('set role authenticated');
await assert.rejects(db.query('select * from public.claim_temperature_push()'),/permission denied/);
await db.query("select public.register_temperature_push('device-token-12345678901234567890')");
await db.exec('reset role');
await db.exec("insert into sensor_current values ('esp32_1',35,now())");
assert.equal((await query('select * from claim_temperature_push()')).length,0);
// A gap resets the sustained-hot timer rather than trusting old samples.
await db.exec("update temperature_private.monitor set hot_since=now()-interval '5 minutes',last_seen_at=now()-interval '50 seconds'");
await db.exec("update sensor_current set ambient_c=35,updated_at=now() where device_id='esp32_1'");
assert.equal((await query('select * from claim_temperature_push()')).length,0);
await db.exec("update temperature_private.monitor set hot_since=now()-interval '4 minutes'");
let claimed=await query('select * from claim_temperature_push()');
assert.equal(claimed.length,1); assert.equal(claimed[0].alert_kind,'hot');
assert.equal((await query('select * from claim_temperature_push()')).length,0);
await db.query("select complete_temperature_push($1,'retry')",[claimed[0].delivery_id]);
await db.exec("update temperature_private.deliveries set available_at=now()-interval '1 second'");
claimed=await query('select * from claim_temperature_push()'); assert.equal(claimed.length,1);
await db.query("select complete_temperature_push($1,'sent')",[claimed[0].delivery_id]);
assert.equal((await query('select * from claim_temperature_push()')).length,0);
// A second phone joining an active hot event gets the alert without waiting
// through the first phone's reminder cooldown.
await db.query("select register_temperature_push('second-device-token-123456789012345')");
claimed=await query('select * from claim_temperature_push()');
assert.equal(claimed.length,1); assert.equal(claimed[0].push_token,'second-device-token-123456789012345');
await db.query("select complete_temperature_push($1,'sent')",[claimed[0].delivery_id]);
await db.exec("update temperature_private.monitor set last_seen_at=now()-interval '3 minutes'");
claimed=await query('select * from claim_temperature_push()');
assert.equal(claimed.length,2); assert.equal(claimed[0].alert_kind,'missing');
for (const item of claimed) await db.query("select complete_temperature_push($1,'sent')",[item.delivery_id]);
await db.exec("update sensor_current set ambient_c=30,updated_at=now() where device_id='esp32_1'");
await db.exec("update temperature_private.monitor set last_seen_at=now()-interval '3 minutes'");
claimed=await query('select * from claim_temperature_push()'); assert.equal(claimed.length,2); assert.equal(claimed[0].alert_kind,'missing');
await db.exec("update profiles set is_active=false");
await db.exec("update temperature_private.monitor set last_seen_at=now()-interval '4 minutes',last_missing_alert=null");
assert.equal((await query('select * from claim_temperature_push()')).length,0);
// Validate that scheduling refuses missing secrets and replaces its own job.
await db.exec(`
  create schema vault; create table vault.decrypted_secrets(name text,decrypted_secret text);
  create schema cron; create table cron.job(jobid bigint generated always as identity,jobname text,schedule text,command text);
  create function cron.schedule(n text,s text,c text) returns bigint language sql as $$ insert into cron.job(jobname,schedule,command) values (n,s,c) returning jobid $$;
  create function cron.unschedule(id bigint) returns boolean language sql as $$ with deleted as (delete from cron.job where jobid=id returning 1) select exists(select 1 from deleted) $$;
`);
const schedule = await readFile(new URL('../../../supabase/temperature_push_schedule.sql',import.meta.url),'utf8');
await assert.rejects(db.exec(schedule), /Vault secrets first/);
await db.exec("insert into vault.decrypted_secrets values ('temperature_project_url','https://example.invalid'),('temperature_monitor_secret','test-only-secret')");
await db.exec(schedule); await db.exec(schedule);
assert.equal((await query('select * from cron.job')).length,1);
console.log('PASS: authentication, continuous heat, throttling, retries, stale readings, recovery and inactive users');
await db.close();
