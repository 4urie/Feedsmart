import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';
const db = new PGlite();
const boot='1234567890abcdef';
await db.exec(`
create role anon; create role authenticated;
create table devices(device_id text primary key,control_boot_id text,last_seen_at timestamptz,
  armed boolean, calibrated boolean, wifi_rssi integer);
create table feeder_control_requests(id bigint primary key,device_id text,boot_id text,status text,expires_at timestamptz,created_at timestamptz default now());
create table feed_commands(id bigint primary key,device_id text,status text,action text,grams integer,feeder_id text,created_at timestamptz default now());
create table sensor_current(device_id text primary key,ambient_c numeric,object_c numeric,feed_weight_kg numeric not null,water_level numeric,updated_at timestamptz);
create table sensor_readings(device_id text,ambient_c numeric,object_c numeric,feed_weight_kg numeric,timestamp timestamptz);
grant select,update on devices to anon;
grant select on feeder_control_requests,feed_commands to anon;
grant select,insert,update on sensor_current to anon;
grant insert on sensor_readings to anon;
insert into devices values ('esp32_1','${boot}',now(),true,true,-65),('esp32_2','${boot}',now(),true,true,-70);
insert into feed_commands values (1,'esp32_2','pending','feed',100,'feeder_2',now()-interval '1 minute'),
  (2,'esp32_1','pending','feed',200,'feeder1',now()-interval '5 seconds'),
  (3,'esp32_1','pending','feed',300,'feeder1',now());
`);
const migration=await readFile(new URL('../../../supabase/feeder1_fast_commands.sql',import.meta.url),'utf8');
await db.exec(migration); await db.exec(migration);
const query=async(sql,args=[]) => (await db.query(sql,args)).rows;
const peek=async(enabled=true,snapshot=null,bootId=boot) => (await query('select peek_feeder1_work($1,$2,$3::jsonb) as value',[bootId,enabled,JSON.stringify(snapshot)]))[0].value;
await db.exec('set role authenticated');
await assert.rejects(peek(),/permission denied/);
await db.exec('set role anon');
await assert.rejects(peek(true,null,'bad-boot'),/Invalid Feeder 1 lookup/);
assert.equal((await peek(true,null,'ffffffffffffffff')).kind,'wait_boot');
let work=await peek();
assert.equal(work.kind,'feed'); assert.equal(work.id,2); assert.equal(work.grams,200);
assert.ok(work.queued_ms>=5000);
assert.equal((await peek()).id,2,'lookup never claims or replays a motor operation');
assert.equal((await peek(false)).kind,'idle');
await db.exec('reset role');
assert.equal((await query("select status from feed_commands where id=2"))[0].status,'pending');
assert.equal((await query("select calibrated from devices where device_id='esp32_1'"))[0].calibrated,true,'omitted snapshot does not erase scale setup status');
assert.equal((await query("select armed from devices where device_id='esp32_2'"))[0].armed,true);
await db.exec(`insert into feeder_control_requests values (1,'esp32_1','${boot}','pending',now()+interval '30 seconds',now())`);
await db.exec('set role anon');
assert.equal((await peek()).kind,'control','enable/disable requests take precedence');
await db.exec('reset role'); await db.exec("update feeder_control_requests set status='claimed'");
await db.exec('set role anon'); assert.equal((await peek()).kind,'wait_control');
await db.exec('reset role'); await db.exec("update feeder_control_requests set expires_at=now()-interval '1 second'");
await db.exec("update feed_commands set status='processing' where id=2");
await db.exec('set role anon'); assert.equal((await peek()).kind,'wait_result','unresolved processing commands block a second dispense');
await db.exec('reset role'); await db.exec("update feed_commands set status='done' where id=2");
await db.exec('set role anon'); assert.equal((await peek()).id,3);
const snapshot={calibrated:true,wifi_rssi:-53,ambient_c:33.5,object_c:32.5,feed_weight_kg:2.7,water_level:55,sampled_at:new Date().toISOString(),save_history:true};
work=await peek(true,snapshot); assert.equal(work.telemetry_saved,true); assert.equal(work.id,3);
await db.exec('reset role');
assert.equal((await query('select feed_weight_kg from sensor_current'))[0].feed_weight_kg,'2.7');
assert.equal((await query('select count(*)::int as n from sensor_readings'))[0].n,1);
assert.equal((await query("select wifi_rssi from devices where device_id='esp32_1'"))[0].wifi_rssi,-53);
await db.exec('set role anon');
work=await peek(true,{...snapshot,sampled_at:'2020-01-01T00:00:00Z'});
assert.equal(work.telemetry_saved,false); assert.equal(work.kind,'feed','stale sensor data cannot starve command polling');
work=await peek(true,{...snapshot,ambient_c:1037.55});
assert.equal(work.telemetry_saved,false); assert.equal(work.kind,'feed');
work=await peek(true,{...snapshot,calibrated:false,feed_weight_kg:null,save_history:false,sampled_at:new Date().toISOString()});
assert.equal(work.telemetry_saved,true); assert.equal(work.kind,'feed','missing scale cannot block control/queue lookup');
await db.exec('reset role');
assert.equal((await query('select feed_weight_kg from sensor_current'))[0].feed_weight_kg,null,'unknown weight is not zero');
assert.equal((await query('select count(*)::int as n from sensor_readings'))[0].n,1);
assert.equal((await query('select count(*)::int as n from feed_commands'))[0].n,3,'no commands are generated by telemetry or lookup');
// Batching must still run the installed live-alert triggers with anonymous
// device/RLS permissions, without requiring direct access to private helpers.
await db.exec(`
create schema auth;
create function auth.uid() returns uuid language sql as $$ select null::uuid $$;
create table profiles(id uuid primary key,is_active boolean,role text);
create type alert_type as enum ('feedLow','waterLow','highTemperature','feedingMissed','airQualityBad','powerFallback','offlineAutonomous');
create type alert_severity as enum ('info','warning','critical');
create table alerts(id uuid primary key default gen_random_uuid(),type alert_type,message text,severity alert_severity,
 acknowledged boolean default false,acknowledged_by uuid,acknowledged_at timestamptz,timestamp timestamptz default now());
alter table devices add column name text;
`);
await db.exec(await readFile(new URL('../../../supabase/live_alerts.sql',import.meta.url),'utf8'));
await db.exec('set role anon');
work=await peek(true,{...snapshot,ambient_c:36,water_level:8,feed_weight_kg:0.5,save_history:false,sampled_at:new Date().toISOString()});
assert.equal(work.telemetry_saved,true); assert.equal(work.kind,'feed');
await db.exec('reset role');
assert.equal((await query("select count(*)::int as n from alerts where severity='critical' and resolved_at is null"))[0].n,3);
await db.close();
console.log('PASS: combined lookup/telemetry, device isolation, invoker permissions, boot binding, FIFO, control priority, disabled feeding, unresolved claims and sensor freshness.');
