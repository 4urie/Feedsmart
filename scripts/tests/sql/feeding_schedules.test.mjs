import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
await db.exec(`
create role anon; create role authenticated;
create schema auth;
create table auth.users(id uuid primary key);
create function auth.uid() returns uuid language sql as $$
  select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
grant usage on schema auth to authenticated;
create table profiles(id uuid primary key,role text,is_active boolean);
create function current_user_role() returns text language sql as $$ select role from profiles where id=auth.uid() $$;
insert into auth.users values ('00000000-0000-0000-0000-000000000001');
insert into profiles values ('00000000-0000-0000-0000-000000000001','caretaker',true);
create table cages(id text primary key,name text,feeder_id text,is_archived boolean default false);
insert into cages values ('c1','Cage 1','feeder1',false),('c2','Cage 2','feeder_2',false),('c3','Cage 3','feeder_3',false);
create table devices(device_id text primary key,firmware_version text,last_seen_at timestamptz,
  armed boolean,calibrated boolean,scale_mode text);
insert into devices values ('esp32_1','feedsmart-time-1.0',now(),true,false,'unset'),
  ('esp32_2','single-feeder-cloud-1.4',now(),true,false,'unset'),
  ('esp32_3','single-feeder-cloud-1.4',now(),true,false,'unset');
create table feeding_schedules(id text primary key,name text,cage_id text references cages(id),
  hour integer,minute integer,grams integer,duration_seconds numeric,enabled boolean,
  created_by uuid,last_triggered_at timestamptz);
grant select,insert,update,delete on feeding_schedules to authenticated;
create table feed_commands(id bigint generated always as identity primary key,device_id text,
  cage_id text,feeder_id text,action text,status text,grams integer,duration_seconds numeric,
  handled_at timestamptz,created_at timestamptz default now());
create type feeding_log_status as enum ('completed','failed');
create table feeding_logs(id text primary key,timestamp timestamptz,cage_id text,cage_name text,
  schedule_name text,status feeding_log_status,grams integer,duration_seconds numeric,motor_on boolean,
  trigger text default 'manual');
create publication supabase_realtime;
select set_config('request.jwt.claim.sub','00000000-0000-0000-0000-000000000001',false);
`);
const apply = async name => db.exec(await readFile(new URL(`../../../supabase/${name}.sql`, import.meta.url), 'utf8'));
for (const file of ['connect_three_feeders','feeder1_weight_portions','tolerance_feed_quantities',
  'tolerance_feed_quantities_all_feeders','feeder_enable_control','feeding_schedule_dispatch']) await apply(file);
await apply('feeding_schedule_dispatch');
const rows = async (sql, params=[]) => (await db.query(sql,params)).rows;
const save = async (id,cage='c2',enabled=true,grams=300) => db.query(`select save_feeding_schedule(
  $1,'Morning feed',$2,extract(hour from now() at time zone 'Asia/Singapore')::int,
  extract(minute from now() at time zone 'Asia/Singapore')::int,$3,$4)`,[id,cage,grams,enabled]);
const due = async (id,cage='c2') => {
  await save(id,cage);
  await db.query("update feeding_schedules set dispatch_after=now()-interval '1 day' where id=$1",[id]);
};
const dispatch = async () => (await rows('select dispatch_due_feeding_schedules() as n'))[0].n;
await db.exec('set role authenticated');
await assert.rejects(db.exec('select dispatch_due_feeding_schedules()'),/permission denied/);
await assert.rejects(db.exec("insert into feeding_schedules(id) values ('forged')"),/permission denied/);
await assert.rejects(save('invalid','c2',true,19),/20-2000/);
await save('saved');
assert.equal((await rows("select grams from feeding_schedules where id='saved'"))[0].grams,300);
await db.exec('reset role');
// Newly saved current-minute schedules do not cause an immediate surprise dispense.
assert.equal(await dispatch(),0);
await db.exec("delete from feeding_schedules where id='saved'");
for (const [id,cage] of [['one','c1'],['two','c2'],['three','c3']]) await due(id,cage);
assert.equal(await dispatch(),3);
assert.equal(await dispatch(),0,'a daily occurrence cannot queue twice');
assert.deepEqual((await rows('select device_id from feed_commands order by device_id')).map(r=>r.device_id),['esp32_1','esp32_2','esp32_3']);
assert.equal((await rows("select status from feed_commands where schedule_id='two'"))[0].status,'pending');
assert.equal((await rows("select last_run_status from feeding_schedules where id='two'"))[0].last_run_status,'queued');
await due('busy');
await dispatch();
assert.match((await rows("select last_run_reason from feeding_schedules where id='busy'"))[0].last_run_reason,/pending or processing/);
await db.exec("update feed_commands set status='processing' where schedule_id='two'");
await db.exec("update feed_commands set status='done',dispensed_grams=290 where schedule_id='two'");
assert.equal((await rows("select last_run_status from feeding_schedules where id='two'"))[0].last_run_status,'completed');
assert.equal((await rows("select trigger from feeding_logs where cage_id='c2'"))[0].trigger,'automatic');
await db.exec("update feed_commands set expires_at=now()-interval '1 second' where schedule_id='three'");
await assert.rejects(db.exec("update feed_commands set status='processing' where schedule_id='three'"),/expired or cancelled/);
await dispatch();
assert.equal((await rows("select status from feed_commands where schedule_id='three'"))[0].status,'failed');
await save('one','c1',false);
assert.equal((await rows("select status from feed_commands where schedule_id='one'"))[0].status,'failed','pausing cancels only unclaimed work');
for (const [id,change,reason] of [
  ['offline',"update devices set last_seen_at=now()-interval '31 seconds' where device_id='esp32_2'",/offline/],
  ['disabled',"update devices set last_seen_at=now(),armed=false where device_id='esp32_2'",/disabled/],
  ['firmware',"update devices set armed=true,calibrated=true,firmware_version='old' where device_id='esp32_2'",/firmware/],
  ['archived',"update devices set calibrated=true where device_id='esp32_2'; update cages set is_archived=true where id='c2'",/archived/],
]) {
  await db.exec("update cages set is_archived=false where id='c2'");
  await due(id);
  await db.exec(change);
  await dispatch();
  assert.match((await rows('select last_run_reason from feeding_schedules where id=$1',[id]))[0].last_run_reason,reason);
}
await db.exec("update cages set is_archived=false where id='c2'; update devices set firmware_version='single-feeder-cloud-1.4',last_seen_at=now(),armed=true,calibrated=true,scale_mode='hopper' where device_id='esp32_2'");
await due('missed');
await db.exec("update feeding_schedules set hour=extract(hour from (now() at time zone 'Asia/Singapore')-interval '1 minute')::int,minute=extract(minute from (now() at time zone 'Asia/Singapore')-interval '1 minute')::int where id='missed'");
await dispatch();
assert.equal((await rows("select last_attempted_at from feeding_schedules where id='missed'"))[0].last_attempted_at,null,'missed times do not catch up');
await due('changed'); await dispatch();
await db.exec("update cages set feeder_id='feeder_3' where id='c2'");
await assert.rejects(db.exec("update feed_commands set status='processing' where schedule_id='changed'"),/expired or cancelled/);
await db.exec("update cages set feeder_id='feeder_2' where id='c2'");
await db.query("select delete_feeding_schedule('changed')");
assert.equal((await rows("select * from feeding_schedules where id='changed'")).length,0);
await due('owner-disabled');
await db.exec("update profiles set is_active=false");
await dispatch();
assert.match((await rows("select last_run_reason from feeding_schedules where id='owner-disabled'"))[0].last_run_reason,/active feeding account/);
await assert.rejects(save('inactive'),/active feeding account/);
await assert.rejects(db.exec("select delete_feeding_schedule('two')"),/active feeding account/);
await db.exec('set role anon');
await assert.rejects(db.exec('select dispatch_due_feeding_schedules()'),/permission denied/);
await assert.rejects(save('anonymous'),/permission denied/);
await db.exec('reset role');
await apply('feeder_feed_levels');
await apply('managed_gram_dispense');
await apply('feeder_hopper_availability');
await apply('feeder_hopper_availability');
await db.exec(`
  delete from feed_commands;
  delete from feeding_schedules;
  update profiles set is_active=true;
  update devices set firmware_version='managed-grams-1.0',last_seen_at=now(),
    armed=true,calibrated=true,scale_mode='hopper',feed_weight_kg=8,feed_weight_updated_at=now(),
    control_boot_id=lpad(right(device_id,1),16,'0');
`);
for (const [id, cage, feeder] of [[1,'c1','feeder1'],[2,'c2','feeder_2'],[3,'c3','feeder_3']]) {
  const insert = grams => db.query(
    "insert into feed_commands(device_id,cage_id,feeder_id,action,status,grams,duration_seconds) values ($1,$2,$3,'feed','pending',$4,30)",
    [`esp32_${id}`, cage, feeder, grams],
  );
  await assert.rejects(insert(8001), /Insufficient feed/);
  await insert(2500);
}
await db.exec("delete from feed_commands; update devices set feed_weight_updated_at=now()-interval '26 seconds' where device_id='esp32_2'");
await assert.rejects(db.exec(
  "insert into feed_commands(device_id,cage_id,feeder_id,action,status,grams,duration_seconds) values ('esp32_2','c2','feeder_2','feed','pending',2500,30)"
), /fresh calibrated hopper reading/);
await db.exec("update devices set feed_weight_kg=1,feed_weight_updated_at=now() where device_id='esp32_2'");
await assert.rejects(db.exec(
  "insert into feed_commands(device_id,cage_id,feeder_id,action,status,grams,duration_seconds) values ('esp32_2','c2','feeder_2','feed','pending',2500,30)"
), /Insufficient feed/);
await db.exec('begin');
for (const n of [1,2,3]) await save(`large-${n}`,`c${n}`,true,2500);
await save('low-feed','c2',true,3000);
await save('expired-before-claim','c3',true,2500);
await db.exec(`
  update devices set feed_weight_kg=2.6 where device_id='esp32_2';
  update feeding_schedules set dispatch_after=now()-interval '1 day' where id='low-feed';
`);
assert.equal(await dispatch(),0);
assert.match((await rows("select last_run_reason from feeding_schedules where id='low-feed'"))[0].last_run_reason,/Insufficient feed/);
await db.exec("update feeding_schedules set dispatch_after=now()-interval '1 day' where id='expired-before-claim'");
assert.equal(await dispatch(),1);
await db.exec("update feed_commands set expires_at=now()-interval '1 second' where schedule_id='expired-before-claim'");
await db.exec('set local role anon');
assert.equal((await rows("select managed_dispense_work('esp32_3','0000000000000003',true) as job"))[0].job,null);
await db.exec('reset role');
assert.equal((await rows("select last_run_status from feeding_schedules where id='expired-before-claim'"))[0].last_run_status,'failed');
await db.exec("update feeding_schedules set dispatch_after=now()-interval '1 day' where id like 'large-%'");
assert.equal(await dispatch(),3);
await db.exec("update feed_commands set created_at=now()-interval '70 seconds' where schedule_id='large-1'");
await db.exec('set local role anon');
for (const n of [1,2,3]) {
  const device = `esp32_${n}`;
  const boot = String(n).padStart(16,'0');
  const claim = async (bootId, idle) => (await rows(
    'select managed_dispense_work($1,$2,$3) as job',[device,bootId,idle],
  ))[0].job;
  assert.equal(await claim('ffffffffffffffff',true),null);
  assert.equal(await claim(boot,false),null);
  const job = await claim(boot,true);
  assert.equal(job.grams,2500);
  assert.equal(await claim(boot,false),null,'running work is not redelivered');
  await rows('select finish_managed_dispense($1,$2,$3,true,2498,null)',[device,boot,job.feed]);
  assert.equal(await claim(boot,true),null,'completed work is not redelivered');
}
await db.exec('reset role');
assert.deepEqual((await rows("select last_run_status from feeding_schedules where id like 'large-%' order by id")).map(row=>row.last_run_status),
  ['completed','completed','completed']);
assert.equal((await rows("select grams,trigger from feeding_logs where cage_id='c1' and schedule_name='Morning feed' order by timestamp desc limit 1"))[0].trigger,'automatic');
await db.exec('commit');
await db.close();
console.log('PASS: schedule dispatch, hopper availability, and portions over 2 kg.');
