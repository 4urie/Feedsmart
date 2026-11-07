import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { PGlite } from '@electric-sql/pglite';

const db = new PGlite();
await db.exec(`
  create role anon; create role authenticated; create role service_role bypassrls;
  create schema storage;
  create table storage.buckets(id text primary key,name text,public boolean,file_size_limit bigint,allowed_mime_types text[]);
  create table storage.objects(id uuid primary key default gen_random_uuid(),bucket_id text,name text,metadata jsonb);
  alter table storage.objects enable row level security;
  grant usage on schema storage to anon,authenticated,service_role;
  grant all on storage.objects to anon,authenticated,service_role;
  -- Simulate an existing overly broad storage policy; the release fences must win.
  create policy legacy_storage on storage.objects for all to anon,authenticated using (true) with check (true);
`);
await db.exec(await readFile(new URL('../../../supabase/app_updates_migration.sql', import.meta.url), 'utf8'));
const rows = async (sql) => (await db.query(sql)).rows;
const hash = 'a'.repeat(64);
const publish = async (build, mandatory = false) => db.query(
  `select public.publish_android_release($1,$2,$3,$4,4,'Notes',$5,1)`,
  [`1.0.${build}`, build, `android/${build}/app.apk`, hash, mandatory]);
await db.exec(`insert into storage.objects(bucket_id,name,metadata) values
  ('app-releases','android/2/app.apk','{"size":4}'),
  ('app-releases','android/3/app.apk','{"size":4}'),
  ('app-releases','android/4/app.apk','{"size":4}');`);
for (const role of ['anon', 'authenticated']) {
  await db.exec(`set role ${role}`);
  assert.equal((await rows('select * from public.app_versions')).length, 0);
  assert.equal((await rows("select * from storage.objects where bucket_id='app-releases'")).length, 0);
  await assert.rejects(publish(2), /permission denied/);
  await assert.rejects(db.exec("insert into storage.objects(bucket_id,name) values('app-releases','hacked.apk')"), /row-level security/);
  await db.exec('reset role');
}
await publish(2, true);
await publish(3, false);
assert.equal((await rows('select * from public.app_versions where is_active')).length, 1);
assert.equal((await rows('select minimum_supported_version_code as floor from public.app_versions where is_active'))[0].floor, 2);
await assert.rejects(publish(2), /Version code must exceed/);
await assert.rejects(publish(5), /Upload the APK first/);
await assert.rejects(db.exec("update public.app_versions set sha256=repeat('b',64) where version_code=3"), /immutable/);
for (const role of ['anon', 'authenticated']) {
  await db.exec(`set role ${role}`);
  const releases = await rows('select version_code from public.app_versions');
  assert.deepEqual(releases, [{version_code:3}]);
  assert.deepEqual(await rows("select name from storage.objects where bucket_id='app-releases'"), [{name:'android/3/app.apk'}]);
  await assert.rejects(db.exec("update public.app_versions set is_active=false"), /permission denied/);
  await assert.rejects(db.exec("delete from public.app_versions"), /permission denied/);
  assert.equal((await rows("update storage.objects set name='changed.apk' where bucket_id='app-releases' returning id")).length, 0);
  assert.equal((await rows("delete from storage.objects where bucket_id='app-releases' returning id")).length, 0);
  await db.exec('reset role');
}
await db.exec('set role service_role');
await publish(4);
await db.exec('reset role');
assert.equal((await rows('select version_code from public.app_versions where is_active'))[0].version_code, 4);
assert.equal((await rows("select public from storage.buckets where id='app-releases'"))[0].public, false);
console.log('PASS: published-only reads, protected APK objects, publisher access, increasing codes, immutable metadata, mandatory floor');
await db.close();
