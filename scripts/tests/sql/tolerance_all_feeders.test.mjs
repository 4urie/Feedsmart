import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
await db.exec(`
  create type public.feeding_log_status as enum ('completed','failed');
  create table public.cages(id text primary key, name text);
  create table public.devices(device_id text primary key, firmware_version text, last_seen_at timestamptz);
  create table public.feed_commands(id bigint primary key, device_id text, status text,
    grams numeric, dispensed_grams numeric, handled_at timestamptz, cage_id text,
    actual_duration_seconds numeric, result_reason text);
  create table public.feeding_logs(id text primary key, timestamp timestamptz,
    cage_id text, cage_name text, schedule_name text, status public.feeding_log_status,
    grams integer not null, duration_seconds numeric, motor_on boolean);
  insert into devices values ('esp32_2','single-feeder-cloud-1.2',now()),
    ('esp32_3','single-feeder-cloud-1.4',now());
  insert into feed_commands(id,device_id,status,grams) values
    (101,'esp32_2','pending',300), (102,'esp32_3','pending',0),
    (103,'esp32_3','pending',300);
`);
for (const file of ['tolerance_feed_quantities.sql', 'tolerance_feed_quantities_all_feeders.sql']) {
  const sql = await readFile(new URL(`../../../supabase/${file}`, import.meta.url), 'utf8');
  await db.exec(sql);
  if (file.includes('all_feeders')) await db.exec(sql);
}
assert.equal((await db.query('select status from feed_commands where id=101')).rows[0].status, 'failed');
assert.equal((await db.query('select status from feed_commands where id=102')).rows[0].status, 'pending');
assert.equal((await db.query('select status from feed_commands where id=103')).rows[0].status, 'pending');
await db.exec(`create trigger feed_commands_log_portion after update on public.feed_commands
  for each row execute function public.log_feeder1_portion()`);
await assert.rejects(db.exec("insert into feed_commands values (1,'esp32_2','pending',300)"), /Update feeder firmware/);
await db.exec("insert into feed_commands(id,device_id,status,grams) values (2,'esp32_2','processing',0)");
await db.exec("update feed_commands set status='done' where id=2");
assert.equal((await db.query('select * from feeding_logs')).rows.length, 0);
await db.exec("update devices set firmware_version='single-feeder-cloud-1.4' where device_id='esp32_2'");
let id = 3;
for (const device of ['esp32_2', 'esp32_3']) {
  for (const [weight, status, expected] of [
    [279, 'failed', 'Underfed'], [280, 'done', 'Success'],
    [320, 'done', 'Success'], [321, 'failed', 'Overfed'],
    [null, 'failed', 'Unknown'], [300, 'failed', 'Unknown']]) {
    await db.query("insert into feed_commands(id,device_id,status,grams) values ($1,$2,'processing',300)", [id,device]);
    await db.query('update feed_commands set status=$2,dispensed_grams=$3 where id=$1', [id,status,weight]);
    const row = (await db.query('select * from feeding_logs where id=$1', [`portion-${id}`])).rows[0];
    assert.equal(row.quantity_status, expected);
    assert.equal(Number(row.requested_grams), 300);
    assert.equal(row.actual_dispensed_grams == null ? null : Number(row.actual_dispensed_grams), weight);
    await db.query("update feed_commands set result_reason='retry' where id=$1", [id]);
    id++;
  }
}
await db.exec("insert into feed_commands(id,device_id,status,grams) values (100,'esp32_1','processing',300)");
await db.exec("update feed_commands set status='done',dispensed_grams=300 where id=100");
assert.equal((await db.query("select quantity_status from feeding_logs where id='portion-100'")).rows[0].quantity_status, 'Success');
assert.equal((await db.query('select * from feeding_logs')).rows.length, 13);
await db.exec("update devices set last_seen_at=now()-interval '31 seconds' where device_id='esp32_3'");
await assert.rejects(db.exec("insert into feed_commands(id,device_id,status,grams) values (99,'esp32_3','pending',300)"), /Update feeder firmware/);
await db.close();
console.log('Managed feeder tolerance persistence checks passed');
