-- Apply after connect_three_feeders.sql and enable_feeder_realtime.sql.
-- It changes no feeder state and does not start a motor.
begin;
alter table public.devices add column if not exists control_boot_id text;

create table if not exists public.feeder_control_requests (
  id bigint generated always as identity primary key,
  device_id text not null check (device_id in ('esp32_1', 'esp32_2', 'esp32_3')),
  cage_id text not null,
  boot_id text not null,
  enabled boolean not null,
  status text not null default 'pending' check (status in ('pending', 'claimed', 'done', 'failed')),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  handled_at timestamptz,
  requested_by uuid references auth.users(id) on delete set null
);
alter table public.feeder_control_requests drop constraint if exists feeder_control_requests_device_id_check;
alter table public.feeder_control_requests add constraint feeder_control_requests_device_id_check
  check (device_id in ('esp32_1', 'esp32_2', 'esp32_3'));

create index if not exists feeder_control_requests_lookup_idx
  on public.feeder_control_requests(device_id, created_at desc);
alter table public.feeder_control_requests enable row level security;
revoke all on public.feeder_control_requests from public, anon, authenticated;
grant select on public.feeder_control_requests to anon, authenticated;
drop policy if exists "Controllers read their fleet requests" on public.feeder_control_requests;
create policy "Controllers read their fleet requests" on public.feeder_control_requests
  for select to anon using (device_id in ('esp32_1', 'esp32_2', 'esp32_3'));
drop policy if exists "Active users read feeder control requests" on public.feeder_control_requests;
create policy "Active users read feeder control requests" on public.feeder_control_requests
  for select to authenticated using (exists (select 1 from public.profiles
    where id = auth.uid() and is_active and role in ('admin', 'caretaker')));

create or replace function public.request_feeder_control(
  p_cage_id text, p_device_id text, p_enabled boolean
) returns bigint language plpgsql security definer set search_path = '' as $$
declare
  feeder text; device public.devices%rowtype; new_id bigint;
begin
  if not exists (select 1 from public.profiles where id = auth.uid()
                 and is_active and role in ('admin', 'caretaker')) then
    raise exception 'An active feeding account is required';
  end if;
  if p_device_id not in ('esp32_1', 'esp32_2', 'esp32_3') or p_enabled is null then
    raise exception 'This controller does not support app enable/disable';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_device_id, 0));
  select feeder_id into feeder from public.cages where id = p_cage_id for update;
  if (p_device_id = 'esp32_1' and (feeder is null or feeder not in ('feeder1', 'feeder_1'))) or
     (p_device_id = 'esp32_2' and feeder is distinct from 'feeder_2') or
     (p_device_id = 'esp32_3' and feeder is distinct from 'feeder_3') then
    raise exception 'Feeder assignment changed';
  end if;
  select * into device from public.devices where device_id = p_device_id;
  if device.control_boot_id is null or device.control_boot_id !~ '^[0-9a-f]{16}$'
     or device.last_seen_at is null or device.last_seen_at < now() - interval '30 seconds'
     or device.last_seen_at > now() + interval '5 minutes' then
    raise exception 'Feeder is offline or needs updated firmware';
  end if;
  if exists (select 1 from public.feed_commands where device_id = p_device_id
             and status in ('pending', 'processing')) then
    raise exception 'Wait for the feeding command to finish before changing feeder state';
  end if;
  if exists (select 1 from public.feeder_control_requests where device_id = p_device_id
             and status in ('pending', 'claimed') and expires_at > now()) then
    raise exception 'A feeder state request is already pending';
  end if;
  insert into public.feeder_control_requests(device_id, cage_id, boot_id, enabled, expires_at, requested_by)
    values (p_device_id, p_cage_id, device.control_boot_id, p_enabled, now() + interval '45 seconds', auth.uid())
    returning id into new_id;
  return new_id;
end $$;
revoke all on function public.request_feeder_control(text, text, boolean) from public, anon;
grant execute on function public.request_feeder_control(text, text, boolean) to authenticated;

-- A request is bound to one boot and can be claimed only once before expiry.
create or replace function public.claim_feeder_control(p_id bigint, p_device_id text, p_boot_id text)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare request public.feeder_control_requests%rowtype;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_device_id, 0));
  if exists (select 1 from public.feed_commands where device_id = p_device_id
             and status in ('pending', 'processing')) then return null; end if;
  update public.feeder_control_requests set status = 'claimed'
    where id = p_id and device_id = p_device_id and boot_id = p_boot_id
      and status = 'pending' and expires_at > now()
      and exists (select 1 from public.devices where device_id = p_device_id
                  and control_boot_id = p_boot_id)
      and exists (select 1 from public.cages where id = feeder_control_requests.cage_id
                  and (case when p_device_id = 'esp32_1' then feeder_id in ('feeder1', 'feeder_1')
                  else feeder_id = case p_device_id when 'esp32_2' then 'feeder_2' when 'esp32_3' then 'feeder_3' end end))
    returning * into request;
  if not found then return null; end if;
  return jsonb_build_object('id', request.id, 'enabled', request.enabled,
    'expires_at_epoch', extract(epoch from request.expires_at)::bigint);
end $$;
revoke all on function public.claim_feeder_control(bigint, text, text) from public, authenticated;
grant execute on function public.claim_feeder_control(bigint, text, text) to anon;

create or replace function public.finish_feeder_control(p_id bigint, p_device_id text, p_boot_id text, p_success boolean)
returns boolean language plpgsql security definer set search_path = '' as $$
begin
  update public.feeder_control_requests set status = case when p_success then 'done' else 'failed' end,
    handled_at = now()
    where id = p_id and device_id = p_device_id and boot_id = p_boot_id and status = 'claimed';
  return found;
end $$;
revoke all on function public.finish_feeder_control(bigint, text, text, boolean) from public, authenticated;
grant execute on function public.finish_feeder_control(bigint, text, text, boolean) to anon;

-- Reuse the existing feed validation and device lock; prevent a feed being
-- queued between an enable/disable request and its acknowledgement or expiry.
create or replace function public.guard_feed_during_control()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  perform pg_advisory_xact_lock(hashtextextended(new.device_id, 0));
  if exists (select 1 from public.feeder_control_requests where device_id = new.device_id
             and status in ('pending', 'claimed') and expires_at > now()) then
    raise exception 'Wait for the feeder state request to finish';
  end if;
  if new.device_id = 'esp32_1' and exists (select 1 from public.devices
      where device_id = new.device_id and control_boot_id is not null and armed is distinct from true) then
    raise exception 'Enable feeding on this controller first';
  end if;
  return new;
end $$;
revoke all on function public.guard_feed_during_control() from public;
drop trigger if exists feed_commands_guard_control on public.feed_commands;
create trigger feed_commands_guard_control before insert on public.feed_commands
  for each row execute function public.guard_feed_during_control();

do $$ begin
  if not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime'
      and schemaname = 'public' and tablename = 'feeder_control_requests') then
    alter publication supabase_realtime add table public.feeder_control_requests;
  end if;
end $$;
commit;
