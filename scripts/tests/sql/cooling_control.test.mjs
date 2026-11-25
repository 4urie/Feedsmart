import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
const token = 'a'.repeat(64); // Isolated test credential, never used on hardware.
const boot = 'b'.repeat(32);
const user = '00000000-0000-0000-0000-000000000001';
await db.exec(`
  create role anon; create role authenticated;
  create schema auth;
  create table auth.users(id uuid primary key);
  create function auth.uid() returns uuid language sql as
    $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
  grant usage on schema auth to authenticated;
  create table public.profiles(id uuid primary key, role text, is_active boolean);
  grant select on public.profiles to authenticated;
  insert into auth.users values ('${user}');
  insert into profiles values ('${user}','caretaker',true);
  create table public.sensor_current(device_id text primary key, object_c numeric, updated_at timestamptz);
  insert into public.sensor_current values ('esp32_1', 100, now()), ('esp32_3', 35, now());
  create publication supabase_realtime;
`);
const migration = await readFile(new URL('../../../supabase/cooling_control.sql', import.meta.url), 'utf8');
await db.exec(migration);
await db.exec(migration);
await db.query("update cooling_private.controller set token_sha256=encode(sha256(convert_to($1,'UTF8')),'hex')", [token]);
await db.query("select set_config('request.jwt.claim.sub',$1,false)", [user]);
const query = async (sql, values=[]) => (await db.query(sql, values)).rows;
let seq = 0;
async function exchange(state='OFF', ack=0, options={}) {
  return (await query('select cooling_exchange($1,$2,$3,$4::jsonb) as value', [
    options.token ?? token, options.boot ?? boot, options.register ?? false,
    JSON.stringify({ seq: options.seq ?? ++seq, state, ack_id: ack,
      output_on: state==='RUNNING', hardware_ready: true, reason: options.reason ?? 'test', control_mode: options.mode ?? 'interlocked',
      automatic_supported: options.autoSupported ?? false,
      automatic_enabled: options.autoEnabled ?? false,
      automatic_running: options.autoRunning ?? false, ambient_c: options.ambient ?? null }),
  ]))[0].value;
}
let counter = 0;
const uuid = () => `10000000-0000-0000-0000-${String(++counter).padStart(12,'0')}`;
const request = async (action, id=uuid()) => (await query('select request_cooling($1,$2,5000,(select ack_id from cooling_status)) as id',[action,id]))[0].id;
const enableAuto = (revision, bootId=boot) => query('select enable_automatic_cooling($1,$2)',[revision,bootId]);

await db.exec('set role anon');
await assert.rejects(request('start'), /permission denied/);
await assert.rejects(enableAuto(0), /permission denied/);
await assert.rejects(exchange('OFF',0,{token:'c'.repeat(64),register:true}), /Invalid controller credential/);
await assert.rejects(db.query('select * from cooling_commands'), /permission denied/);
assert.equal((await exchange('OFF',0,{register:true})).object_temperature.celsius, 35);
await db.exec('set role authenticated');
await assert.rejects(request('start'), /not been commissioned/);
await assert.rejects(db.exec("update cooling_status set state='RUNNING'"), /permission denied/);
await assert.rejects(exchange(), /permission denied/);
await db.exec('reset role');
await db.exec("update sensor_current set updated_at=now()-interval '26 seconds' where device_id='esp32_3'");
assert.equal((await exchange()).object_temperature, null);
const enableMosfet = await readFile(new URL('../../../supabase/enable_mosfet_cooling.sql', import.meta.url), 'utf8');
await assert.rejects(db.exec(enableMosfet), /MOSFET-only firmware/);
await exchange('OFF', 0, {mode:'mosfet_only'});
await db.exec("update cooling_status set reported_at=now()-interval '1 minute'");
await assert.rejects(db.exec(enableMosfet), /fresh OFF report/);
await exchange('OFF', 0, {mode:'mosfet_only'});
await db.exec(enableMosfet);
const modeReport = (await query('select get_cooling_status() as value'))[0].value;
assert.equal(modeReport.control_mode, 'mosfet_only');
assert.ok(modeReport.server_now);
await assert.rejects(exchange('OFF',0,{mode:'invalid'}), /Invalid controller report/);
await db.exec('set role anon'); await exchange();
await db.exec('set role authenticated');
const key = uuid();
const first = await request('start',key);
assert.equal(await request('start',key), first, 'HTTP retry is idempotent');
await assert.rejects(request('stop',key), /already used/);
await assert.rejects(request('start'), /already pending/);
await db.exec('set role anon');
assert.equal((await exchange()).command.id, first);
assert.equal((await exchange()).command.id, first, 'lost response redelivers the same command');
await exchange('STARTING',first);
await exchange('RUNNING',first);
await db.exec('set role authenticated');
let status = (await query('select get_cooling_status() as value'))[0].value;
assert.equal(status.state,'RUNNING');
assert.equal(status.command.status,'accepted');
await assert.rejects(request('start'), /not OFF/);
const stop = await request('stop');
await db.exec('set role anon');
assert.equal((await exchange('RUNNING',first)).command.id,stop,'Stop wins over running Start');
await exchange('STOPPING',stop);
await exchange('OFF',stop);
await db.exec('set role authenticated');
status = (await query('select get_cooling_status() as value'))[0].value;
assert.equal(status.state,'OFF');
assert.equal(status.command.status,'completed');
await assert.rejects(query('select request_cooling($1,$2,5000,0)', ['start',uuid()]), /acknowledgement changed/, 'a delayed Start cannot overtake an acknowledged Stop');

const expires = await request('start');
await db.exec('reset role');
await db.query("update cooling_commands set expires_at=now()-interval '1 second' where id=$1",[expires]);
await db.exec('set role anon');
assert.equal((await exchange()).command,null,'expired starts never dispatch');
await db.exec('set role authenticated');
const rebooted = await request('start');
await db.exec('set role anon');
const newBoot = 'c'.repeat(32);
await assert.rejects(exchange('RUNNING',rebooted,{boot:newBoot,register:true}),/Register OFF/);
assert.equal((await exchange('OFF',0,{boot:newBoot,register:true})).command,null);
await assert.rejects(exchange('RUNNING',rebooted),/Register OFF/);
await db.exec('reset role');
assert.equal((await query('select status from cooling_commands where id=$1',[rebooted]))[0].status,'rejected');

// A stuck pump-control task must not look healthy because networking still works.
const frozenSeq = (await query('select report_seq from cooling_status'))[0].report_seq;
await db.exec("update cooling_status set reported_at=now()-interval '1 minute'");
await db.exec('set role anon');
await exchange('OFF',0,{boot:newBoot,seq:frozenSeq});
await db.exec('set role authenticated');
await assert.rejects(request('start'),/offline or not OFF/);
await request('stop'); // Stop remains available while a controller is offline.
await db.exec('reset role');
await db.exec('update profiles set is_active=false');
await db.exec('set role authenticated');
await assert.rejects(request('start'),/active operator/);
await assert.rejects(query('select get_cooling_status()'),/active operator/);
await db.exec('reset role');
// Automatic mode requires updated firmware, an active operator and a fresh OFF
// report. Stop advances the revision so a delayed enable cannot undo it.
await db.exec('update profiles set is_active=true');
await exchange('OFF',0,{boot:newBoot,autoSupported:false});
status = (await query('select get_cooling_status() as value'))[0].value;
await assert.rejects(enableAuto(status.automatic_revision,newBoot), /updated firmware/);
const clearStop = await request('stop');
await exchange('OFF',clearStop,{boot:newBoot,autoSupported:true,ambient:34});
status = (await query('select get_cooling_status() as value'))[0].value;
const revision = status.automatic_revision;
await db.exec('set role authenticated');
await enableAuto(revision,newBoot);
status = (await query('select get_cooling_status() as value'))[0].value;
assert.equal(status.automatic_requested,true);
assert.equal(status.automatic_enabled,false,'requested is separate from device acknowledgement');
await assert.rejects(request('start'), /Turn off automatic/);
await db.exec('set role anon');
let automaticResponse = await exchange('RUNNING',clearStop,{boot:newBoot,autoSupported:true,autoEnabled:true,autoRunning:true,ambient:34.2});
assert.equal(automaticResponse.automatic_enabled,true);
await db.exec('set role authenticated');
status = (await query('select get_cooling_status() as value'))[0].value;
assert.equal(status.automatic_running,true);
assert.equal(status.ambient_c,34.2);
assert.equal(status.command.status,'completed','automatic runs cannot re-acknowledge an old command');
const autoStop = await request('stop');
await assert.rejects(enableAuto(revision,newBoot), /settings changed/);
await db.exec('set role anon');
automaticResponse = await exchange('RUNNING',clearStop,{boot:newBoot,autoSupported:true,autoEnabled:true,autoRunning:true});
assert.equal(automaticResponse.automatic_enabled,false);
assert.equal(automaticResponse.command.id,autoStop);
await exchange('OFF',autoStop,{boot:newBoot,autoSupported:true});
await db.exec('set role authenticated');
status = (await query('select get_cooling_status() as value'))[0].value;
await assert.rejects(enableAuto(status.automatic_revision,boot), /settings changed/);
await enableAuto(status.automatic_revision,newBoot);
await db.exec('set role anon');
const restartedBoot = 'd'.repeat(32);
automaticResponse = await exchange('OFF',0,{boot:restartedBoot,register:true,autoSupported:true});
assert.equal(automaticResponse.automatic_enabled,false,'reboot requires explicit automatic enable again');
await db.exec('reset role');
await db.exec('update profiles set is_active=false');
await db.exec('set role authenticated');
await assert.rejects(enableAuto(0,restartedBoot), /active operator/);
await db.exec('reset role');
await db.close();
console.log('PASS: cooling roles, device secret, commissioning, idempotency, Stop priority, expiry, reboot, stalled-task heartbeat, automatic configuration and delayed-enable protection.');
