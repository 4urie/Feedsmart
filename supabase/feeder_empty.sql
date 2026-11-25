-- Run after managed_gram_dispense.sql.
create table if not exists public.feeder_empty_runs (
  device_id text primary key references public.devices(device_id),
  cage_id text not null references public.cages(id) on delete cascade,
  boot_id text not null,
  expires_at timestamptz not null,
  started_at timestamptz,
  stop_requested boolean not null default false,
  finished boolean not null default false
);
alter table public.feeder_empty_runs enable row level security;
revoke all on public.feeder_empty_runs from anon, authenticated;

create or replace function public.request_feeder_empty(p_cage_id text, p_device_id text, p_start boolean)
returns void language plpgsql security definer set search_path = '' as $$
declare d public.devices%rowtype;
begin
  if not exists (select 1 from public.profiles where id=auth.uid() and is_active and role in ('admin','caretaker')) then
    raise exception 'An active feeding account is required';
  end if;
  if p_device_id not in ('esp32_1','esp32_2','esp32_3') or not exists (
    select 1 from public.cages where id=p_cage_id and
    (feeder_id=replace(p_device_id,'esp32','feeder') or (p_device_id='esp32_1' and feeder_id='feeder1'))
  ) then raise exception 'Feeder assignment changed'; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_device_id,0));
  if p_start is null then raise exception 'Specify Start or Stop'; end if;
  if not p_start then
    update public.feeder_empty_runs set stop_requested=true where device_id=p_device_id and not finished;
    return;
  end if;
  select * into d from public.devices where device_id=p_device_id;
  if d.armed is distinct from false or d.control_boot_id is null or d.last_seen_at is null
     or d.last_seen_at < now()-interval '25 seconds' or d.last_seen_at > now()+interval '5 minutes' then
    raise exception 'Disable feeding and verify that the feeder is online';
  end if;
  if exists(select 1 from public.feed_commands where device_id=p_device_id and status in ('pending','processing'))
    or exists(select 1 from public.feeder_control_requests where device_id=p_device_id and status in ('pending','claimed') and expires_at>now())
    or exists(select 1 from public.feeder_empty_runs where device_id=p_device_id and not finished and expires_at>now()) then
    raise exception 'Feeder is busy';
  end if;
  insert into public.feeder_empty_runs(device_id,cage_id,boot_id,expires_at)
    values(p_device_id,p_cage_id,d.control_boot_id,now()+interval '8 seconds')
  on conflict(device_id) do update set cage_id=excluded.cage_id, boot_id=excluded.boot_id, expires_at=excluded.expires_at,
    started_at=null, stop_requested=false, finished=false;
end $$;

create or replace function public.feeder_empty_exchange(p_device_id text,p_boot_id text,p_idle boolean,p_done bigint)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare r public.feeder_empty_runs%rowtype;
begin
  perform pg_advisory_xact_lock(hashtextextended(p_device_id,0));
  select * into r from public.feeder_empty_runs where device_id=p_device_id and boot_id=p_boot_id
    and not finished for update;
  if not found then return jsonb_build_object('stop',true); end if;
  if p_done = floor(extract(epoch from r.expires_at)) or (r.started_at is null and r.stop_requested) then
    update public.feeder_empty_runs set finished=true where device_id=p_device_id;
    return jsonb_build_object('stop',true);
  end if;
  if r.stop_requested or r.expires_at<=now() then return jsonb_build_object('stop',true); end if;
  if r.started_at is null and p_idle and exists (
    select 1 from public.devices where device_id=p_device_id and control_boot_id=p_boot_id and armed=false
  ) and exists (
    select 1 from public.cages where id=r.cage_id and
    (feeder_id=replace(p_device_id,'esp32','feeder') or (p_device_id='esp32_1' and feeder_id='feeder1'))
  ) and not exists (
    select 1 from public.feed_commands where device_id=p_device_id and status in ('pending','processing')
  ) and not exists (
    select 1 from public.feeder_control_requests where device_id=p_device_id
      and status in ('pending','claimed') and expires_at>now()
  ) then
    update public.feeder_empty_runs set started_at=clock_timestamp() where device_id=p_device_id;
    return jsonb_build_object('start',true,'expires',floor(extract(epoch from r.expires_at)));
  end if;
  return '{}'::jsonb;
end $$;

create or replace function public.get_feeder_empty(p_device_id text)
returns jsonb language sql security definer set search_path = '' as $$
  select case when r.finished then jsonb_build_object('state','finished')
    when r.expires_at<=now() then jsonb_build_object('state','expired')
    when r.stop_requested then jsonb_build_object('state','stopping')
    when r.started_at is null then jsonb_build_object('state','queued')
    else jsonb_build_object('state','started','seconds',greatest(0,ceil(extract(epoch from
      (r.started_at+interval '3 seconds'-clock_timestamp()))))) end
  from public.feeder_empty_runs r where r.device_id=p_device_id;
$$;
revoke all on function public.request_feeder_empty(text,text,boolean), public.feeder_empty_exchange(text,text,boolean,bigint), public.get_feeder_empty(text) from public, anon, authenticated;
grant execute on function public.request_feeder_empty(text,text,boolean), public.get_feeder_empty(text) to authenticated;
grant execute on function public.feeder_empty_exchange(text,text,boolean,bigint) to anon;

