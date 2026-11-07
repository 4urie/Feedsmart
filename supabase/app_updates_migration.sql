-- Apply once in Supabase SQL Editor as the project owner, after the base schema.
-- No application user (including an in-app admin) can publish executable code.
begin;

create table public.app_versions (
  id uuid primary key default gen_random_uuid(),
  platform text not null default 'android' check (platform = 'android'),
  package_name text not null default 'com.example.feedsmart'
    check (package_name = 'com.example.feedsmart'),
  version_name text not null check (version_name ~ '^[0-9]+\.[0-9]+\.[0-9]+([+-][0-9A-Za-z.-]+)?$'),
  version_code integer not null check (version_code between 1 and 2100000000),
  minimum_supported_version_code integer not null default 1
    check (minimum_supported_version_code between 1 and version_code),
  is_mandatory boolean not null default false,
  release_notes text not null default '' check (length(release_notes) <= 20000),
  storage_path text not null unique
    check (storage_path ~ '^android/[A-Za-z0-9_-]+/[A-Za-z0-9_.-]+\.apk$'),
  sha256 text not null check (sha256 ~ '^[a-f0-9]{64}$'),
  size_bytes bigint not null check (size_bytes between 1 and 536870912),
  is_active boolean not null default false,
  published_at timestamptz,
  created_at timestamptz not null default now(),
  unique (platform, version_code),
  check (not is_active or published_at is not null),
  check (not is_mandatory or minimum_supported_version_code = version_code)
);
create unique index app_versions_one_active_platform
  on public.app_versions (platform) where is_active;

alter table public.app_versions enable row level security;
revoke all on public.app_versions from public, anon, authenticated;
grant select on public.app_versions to anon, authenticated;
grant all on public.app_versions to service_role;
create policy "Read active published Android release" on public.app_versions
  for select to anon, authenticated
  using (platform = 'android' and is_active and published_at <= now());

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('app-releases', 'app-releases', false, 536870912,
  array['application/vnd.android.package-archive', 'application/octet-stream']);

create policy "Download published app release" on storage.objects
  for select to anon, authenticated
  using (bucket_id = 'app-releases' and exists (
    select 1 from public.app_versions v
    where v.storage_path = name and v.is_active and v.published_at <= now()
  ));

-- Restrictive fences also protect this bucket against unrelated permissive
-- policies that a project might already have on storage.objects.
create policy "App release read fence" on storage.objects as restrictive
  for select to anon, authenticated
  using (bucket_id <> 'app-releases' or exists (
    select 1 from public.app_versions v
    where v.storage_path = name and v.is_active and v.published_at <= now()
  ));
create policy "App release insert fence" on storage.objects as restrictive
  for insert to anon, authenticated with check (bucket_id <> 'app-releases');
create policy "App release update fence" on storage.objects as restrictive
  for update to anon, authenticated
  using (bucket_id <> 'app-releases') with check (bucket_id <> 'app-releases');
create policy "App release delete fence" on storage.objects as restrictive
  for delete to anon, authenticated using (bucket_id <> 'app-releases');

create function public.protect_published_app_version()
returns trigger language plpgsql set search_path = '' as $$
begin
  if old.published_at is not null and
     (to_jsonb(new) - 'is_active') is distinct from (to_jsonb(old) - 'is_active') then
    raise exception 'Published release metadata is immutable; publish a new build';
  end if;
  return new;
end;
$$;
create trigger protect_published_app_version before update on public.app_versions
  for each row execute function public.protect_published_app_version();

create function public.publish_android_release(
  p_version_name text,
  p_version_code integer,
  p_storage_path text,
  p_sha256 text,
  p_size_bytes bigint,
  p_release_notes text default '',
  p_mandatory boolean default false,
  p_minimum_supported_version_code integer default 1
) returns uuid
language plpgsql security definer set search_path = '' as $$
declare
  release_id uuid;
  previous_code integer;
  previous_minimum integer;
begin
  perform pg_advisory_xact_lock(728190345);
  select coalesce(max(version_code), 0), coalesce(max(minimum_supported_version_code), 1)
    into previous_code, previous_minimum from public.app_versions where platform = 'android';
  if p_version_code <= previous_code then
    raise exception 'Version code must exceed every previously published build (%)', previous_code;
  end if;
  if not exists (
    select 1 from storage.objects where bucket_id = 'app-releases'
      and name = p_storage_path and (metadata ->> 'size')::bigint = p_size_bytes
  ) then
    raise exception 'Upload the APK first and verify its stored byte size';
  end if;
  update public.app_versions set is_active = false where platform = 'android' and is_active;
  insert into public.app_versions (version_name, version_code, storage_path, sha256,
    size_bytes, release_notes, is_mandatory, minimum_supported_version_code, is_active, published_at)
  values (p_version_name, p_version_code, p_storage_path, p_sha256, p_size_bytes,
    p_release_notes, p_mandatory,
    greatest(previous_minimum, p_minimum_supported_version_code,
      case when p_mandatory then p_version_code else 1 end), true, now())
  returning id into release_id;
  return release_id;
end;
$$;
revoke all on function public.publish_android_release(text, integer, text, text, bigint, text, boolean, integer)
  from public, anon, authenticated;
grant execute on function public.publish_android_release(text, integer, text, text, bigint, text, boolean, integer)
  to service_role;
revoke all on function public.protect_published_app_version() from public, anon, authenticated;
commit;
