-- Apply after the three-feeder, portion, control, and cage-archive migrations.
-- This file installs scheduling logic; feeding_schedule_cron.sql enables it.
begin;
alter table public.feeding_schedules
  add column if not exists dispatch_after timestamptz not null default now(),
  add column if not exists last_attempted_at timestamptz,
  add column if not exists last_run_status text,
  add column if not exists last_run_reason text,
  add column if not exists last_command_id bigint;
alter table public.feed_commands
  add column if not exists schedule_id text references public.feeding_schedules(id) on delete set null,
  add column if not exists schedule_name text,
  add column if not exists scheduled_for timestamptz,
  add column if not exists expires_at timestamptz;
create unique index if not exists feed_commands_schedule_occurrence_idx
  on public.feed_commands(schedule_id, scheduled_for) where schedule_id is not null;

-- Cloud clients write through authenticated RPCs, not device-accessible tables.
revoke insert, update, delete on public.feeding_schedules from anon, authenticated;

create or replace function public.save_feeding_schedule(
  p_id text, p_name text, p_cage_id text, p_hour integer, p_minute integer,
  p_grams integer, p_enabled boolean
) returns void language plpgsql security definer set search_path = '' as $$
declare feeder text; archived boolean;
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and is_active
    and role in ('admin','caretaker')) then raise exception 'An active feeding account is required'; end if;
  if p_id is null or length(p_id) not between 1 and 100 or nullif(trim(p_name),'') is null
    or length(p_name)>100 or p_hour is null or p_hour not between 0 and 23
    or p_minute is null or p_minute not between 0 and 59 or p_grams is null
    or p_grams not between 20 and 2000 or p_enabled is null then
    raise exception 'Use a name, daily time and 20-2000 grams';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('schedule:'||p_id,0));
  select feeder_id,is_archived into feeder,archived from public.cages where id=p_cage_id;
  if not found or (p_enabled and (archived or feeder is null or feeder not in ('feeder1','feeder_1','feeder_2','feeder_3'))) then
    raise exception 'Choose an active cage assigned to a feeder';
  end if;
  -- Editing/pausing never leaves an old, unclaimed portion queued.
  update public.feed_commands set status='failed', handled_at=now(), result_reason='Schedule changed before feeding started'
    where schedule_id=p_id and status='pending';
  insert into public.feeding_schedules(id,name,cage_id,hour,minute,grams,duration_seconds,enabled,created_by)
    values(p_id,trim(p_name),p_cage_id,p_hour,p_minute,p_grams,30,p_enabled,auth.uid())
  on conflict(id) do update set name=excluded.name,cage_id=excluded.cage_id,hour=excluded.hour,
    minute=excluded.minute,grams=excluded.grams,duration_seconds=30,enabled=excluded.enabled,
    created_by=coalesce(public.feeding_schedules.created_by,auth.uid()),dispatch_after=now();
end $$;
revoke all on function public.save_feeding_schedule(text,text,text,integer,integer,integer,boolean) from public,anon;
grant execute on function public.save_feeding_schedule(text,text,text,integer,integer,integer,boolean) to authenticated;

create or replace function public.delete_feeding_schedule(p_id text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and is_active
    and role in ('admin','caretaker')) then raise exception 'An active feeding account is required'; end if;
  perform pg_advisory_xact_lock(hashtextextended('schedule:'||p_id,0));
  update public.feed_commands set status='failed',handled_at=now(),result_reason='Schedule deleted before feeding started'
    where schedule_id=p_id and status='pending';
  delete from public.feeding_schedules where id=p_id;
end $$;
revoke all on function public.delete_feeding_schedule(text) from public,anon;
grant execute on function public.delete_feeding_schedule(text) to authenticated;

-- Uses the database clock and UTC+8, independent of a phone's clock/timezone.
create or replace function public.dispatch_due_feeding_schedules()
returns integer language plpgsql security definer set search_path = '' as $$
declare s public.feeding_schedules%rowtype; d public.devices%rowtype;
  c public.cages%rowtype; due_at timestamptz; local_now timestamp;
  device text; command_id bigint; failure text; queued integer := 0;
begin
  if not pg_try_advisory_xact_lock(hashtextextended('feedsmart-schedule-dispatch',0)) then return 0; end if;
  update public.feed_commands set status='failed', handled_at=now(),result_reason='Scheduled command expired before the controller claimed it'
    where expires_at <= now() and status='pending';
  local_now := now() at time zone 'Asia/Singapore';
  for s in select * from public.feeding_schedules where enabled
    and hour=extract(hour from local_now)::integer and minute=extract(minute from local_now)::integer
    order by id for update skip locked
  loop
    due_at := (local_now::date + make_time(s.hour,s.minute,0)) at time zone 'Asia/Singapore';
    if due_at < s.dispatch_after or (s.last_attempted_at at time zone 'Asia/Singapore')::date = local_now::date then continue; end if;
    failure := null; command_id := null;
    begin
      if not exists(select 1 from public.profiles where id=s.created_by and is_active
        and role in ('admin','caretaker')) then raise exception 'Schedule owner is not an active feeding account'; end if;
      if s.grams not between 20 and 2000 then raise exception 'Schedule requires 20-2000 grams'; end if;
      select * into c from public.cages where id=s.cage_id;
      device := case c.feeder_id when 'feeder1' then 'esp32_1' when 'feeder_1' then 'esp32_1'
        when 'feeder_2' then 'esp32_2' when 'feeder_3' then 'esp32_3' end;
      if c.id is null or c.is_archived or device is null then raise exception 'Cage is archived, missing or has no feeder'; end if;
      perform pg_advisory_xact_lock(hashtextextended(device,0));
      select * into d from public.devices where device_id=device;
      if d.last_seen_at is null or d.last_seen_at < now()-interval '30 seconds'
        or d.last_seen_at > now()+interval '5 minutes' then raise exception 'Feeder offline'; end if;
      if d.calibrated is distinct from true then raise exception 'Scale setup required'; end if;
      if device<>'esp32_1' and d.armed is distinct from true then raise exception 'Feeding disabled'; end if;
      if device='esp32_1' and d.firmware_version is distinct from 'feedsmart-weight-1.0'
        or device<>'esp32_1' and d.firmware_version is distinct from 'single-feeder-cloud-1.3'
        then raise exception 'Update feeder firmware'; end if;
      if device<>'esp32_1' and coalesce(d.scale_mode,'') not in ('hopper','tray') then raise exception 'Set the scale mode'; end if;
      -- Existing feed-command triggers also check busy controllers and state requests.
      insert into public.feed_commands(device_id,cage_id,feeder_id,action,status,grams,duration_seconds,
        schedule_id,schedule_name,scheduled_for,expires_at)
      values(device,c.id,c.feeder_id,'feed','pending',s.grams,30,s.id,s.name,due_at,due_at+interval '2 minutes')
      returning id into command_id;
    exception when others then failure := sqlerrm;
    end;
    update public.feeding_schedules set last_attempted_at=now(),
      last_triggered_at=case when command_id is not null then now() else last_triggered_at end,
      last_command_id=command_id,last_run_status=case when command_id is null then 'skipped' else 'queued' end,
      last_run_reason=failure where id=s.id;
    if command_id is not null then queued := queued+1; end if;
  end loop;
  return queued;
end $$;
revoke all on function public.dispatch_due_feeding_schedules() from public,anon,authenticated;

-- Prevent a stale scheduled command being claimed between cron runs.
create or replace function public.guard_scheduled_feed_claim()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.status='processing' and old.status='pending' and new.expires_at is not null then
    if new.expires_at<=now() or not exists(select 1 from public.feeding_schedules s
        join public.profiles p on p.id=s.created_by
        join public.cages c on c.id=s.cage_id
        where s.id=new.schedule_id and s.enabled and p.is_active
          and p.role in ('admin','caretaker') and not c.is_archived
          and c.id=new.cage_id and c.feeder_id=new.feeder_id)
      then raise exception 'Scheduled command expired or cancelled'; end if;
  end if;
  return new;
end $$;
revoke all on function public.guard_scheduled_feed_claim() from public;
drop trigger if exists feed_commands_schedule_claim on public.feed_commands;
create trigger feed_commands_schedule_claim before update of status on public.feed_commands
  for each row execute function public.guard_scheduled_feed_claim();

create or replace function public.record_scheduled_feed_result()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if new.schedule_id is not null and new.status in ('done','failed') and old.status is distinct from new.status then
    update public.feeding_schedules set last_run_status=case when new.status='done' then 'completed' else 'failed' end,
      last_run_reason=new.result_reason where id=new.schedule_id and last_command_id=new.id;
    -- The existing portion logger runs first; retain the automatic trigger and name.
    update public.feeding_logs set trigger='automatic',schedule_name=coalesce(new.schedule_name,schedule_name)
      where id='portion-'||new.id;
  end if;
  return new;
end $$;
revoke all on function public.record_scheduled_feed_result() from public;
drop trigger if exists zzz_feed_commands_schedule_result on public.feed_commands;
create trigger zzz_feed_commands_schedule_result after update of status on public.feed_commands
  for each row execute function public.record_scheduled_feed_result();
notify pgrst, 'reload schema';
commit;
