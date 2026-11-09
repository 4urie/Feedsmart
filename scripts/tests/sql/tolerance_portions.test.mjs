import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';
const db = new PGlite();
await db.exec(`
create type public.feeding_log_status as enum ('completed','failed');
create table public.cages(id text primary key, name text);
create table public.feed_commands(id bigint primary key, device_id text, status text,
 grams numeric, dispensed_grams numeric, handled_at timestamptz, cage_id text,
 actual_duration_seconds numeric, result_reason text);
create table public.feeding_logs(id text primary key, timestamp timestamptz,
 cage_id text, cage_name text, schedule_name text, status public.feeding_log_status,
 grams integer not null, duration_seconds numeric, motor_on boolean);
`);
const sql = await readFile(new URL('../../../supabase/tolerance_feed_quantities.sql', import.meta.url), 'utf8');
await db.exec(sql);
await db.exec(sql);
await db.exec(`create trigger feed_commands_log_portion after update on public.feed_commands
 for each row execute function public.log_feeder1_portion()`);
for (const [index, actual, status, expected] of [
 [1, 279, 'failed', 'Underfed'], [2, 280, 'done', 'Success'],
 [3, 320, 'done', 'Success'], [4, 321, 'failed', 'Overfed'],
 [5, null, 'failed', 'Unknown'], [6, 300, 'failed', 'Unknown']]) {
 await db.query(`insert into feed_commands(id,device_id,status,grams) values ($1,'esp32_1','processing',300)`, [index]);
 await db.query(`update feed_commands set status=$2,dispensed_grams=$3 where id=$1`, [index,status,actual]);
 const row = (await db.query('select * from feeding_logs where id=$1', ['portion-'+index])).rows[0];
 assert.equal(row.quantity_status, expected);
 assert.equal(Number(row.requested_grams), 300);
 assert.equal(row.actual_dispensed_grams == null ? null : Number(row.actual_dispensed_grams), actual);
 await db.query('update feed_commands set result_reason=$2 where id=$1', [index,'retry']);
}
assert.equal((await db.query('select * from feeding_logs')).rows.length, 6);
await db.close();
console.log('Tolerance portion persistence checks passed');
