import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
try {
  await db.exec(`
    create role anon;
    create role authenticated;
    create schema auth;
    create function auth.uid() returns uuid language sql as
      $$ select '00000000-0000-0000-0000-000000000001'::uuid $$;
    create table profiles(id uuid, is_active boolean, role text);
    insert into profiles values ('00000000-0000-0000-0000-000000000001', true, 'caretaker');
    create table cages(id text primary key, feeder_id text);
    insert into cages values ('c1','feeder1'), ('c2','feeder_2'), ('c3','feeder_3');
    create table devices(device_id text primary key, control_boot_id text, last_seen_at timestamptz, armed boolean);
    insert into devices values ('esp32_1','boot1',now(),false),
      ('esp32_2','boot2',now(),false), ('esp32_3','boot3',now(),false);
    create table feed_commands(device_id text, status text);
    create table feeder_control_requests(device_id text, status text, expires_at timestamptz);
  `);
  const migration = await readFile(new URL('../../../supabase/feeder_empty.sql', import.meta.url), 'utf8');
  await db.exec(migration);
  await db.exec(migration);
  const rpc = async (sql, params) => (await db.query(sql, params)).rows[0].result;
  const request = (n, start) =>
    rpc('select request_feeder_empty($1,$2,$3) as result', [`c${n}`, `esp32_${n}`, start]);
  const exchange = (n, boot, idle, done = 0) =>
    rpc('select feeder_empty_exchange($1,$2,$3,$4) as result', [`esp32_${n}`, boot, idle, done]);
  const status = (n) => rpc('select get_feeder_empty($1) as result', [`esp32_${n}`]);

  await db.exec('set role anon');
  await assert.rejects(request(1, true), /permission denied/);
  await db.exec('reset role; update devices set armed=true where device_id=\'esp32_1\'; set role authenticated');
  await assert.rejects(request(1, true), /Disable feeding/);
  await db.exec("reset role; update devices set armed=false; insert into feed_commands values ('esp32_1','processing'); set role authenticated");
  await assert.rejects(request(1, true), /Feeder is busy/);
  await db.exec('reset role; delete from feed_commands; set role authenticated');

  for (const n of [1, 2, 3]) {
    await request(n, true);
    await assert.rejects(request(n, true), /Feeder is busy/);
    assert.equal((await status(n)).state, 'queued');
    await db.exec('reset role; set role anon');
    assert.deepEqual(await exchange(n, 'old-boot', true), { stop: true });
    assert.deepEqual(await exchange(n, `boot${n}`, false), {});
    const claim = await exchange(n, `boot${n}`, true);
    assert.equal(claim.start, true);
    assert.deepEqual(await exchange(n, `boot${n}`, true), {});
    await db.exec('reset role; set role authenticated');
    assert.equal((await status(n)).state, 'started');
    await request(n, false);
    assert.equal((await status(n)).state, 'stopping');
    await db.exec('reset role; set role anon');
    assert.deepEqual(await exchange(n, `boot${n}`, false), { stop: true });
    assert.deepEqual(await exchange(n, `boot${n}`, false, claim.expires), { stop: true });
    await db.exec('reset role; set role authenticated');
    assert.equal((await status(n)).state, 'finished');
  }
  await request(1, true);
  await request(1, false);
  await db.exec('reset role; set role anon');
  assert.deepEqual(await exchange(1, 'boot1', true), { stop: true });
  console.log('Empty Feeder SQL checks passed for all three feeders');
} finally {
  await db.close();
}
