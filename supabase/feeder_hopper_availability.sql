-- Apply after managed_gram_dispense.sql, feeder_feed_levels.sql and feeding_schedule_dispatch.sql.
begin;

create or replace function public.validate_feeder_command()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  assigned_feeder text;
  expected_device text;
  hopper public.devices%rowtype;
begin
  if new.cage_id is null then
    raise exception 'A cage assignment is required for feeding';
  end if;
  select feeder_id into assigned_feeder from public.cages where id = new.cage_id;
  expected_device := case assigned_feeder
    when 'feeder1' then 'esp32_1'
    when 'feeder_1' then 'esp32_1'
    when 'feeder_2' then 'esp32_2'
    when 'feeder_3' then 'esp32_3'
    else null end;
  if expected_device is null or new.device_id is distinct from expected_device
      or new.feeder_id is distinct from assigned_feeder then
    raise exception 'Feeder and device must match the saved cage assignment';
  end if;
  if new.action <> 'feed' or new.status <> 'pending' then
    raise exception 'New commands must be pending feed requests';
  end if;
  if new.grams is null or new.grams < 20 then
    raise exception 'Enter at least 20 grams';
  end if;
  if expected_device = 'esp32_1' and (new.duration_seconds < 1 or new.duration_seconds > 30) then
    raise exception 'Duration must be between 1 and 30 seconds';
  end if;
  -- Serialize requests to the SAME device, while other devices remain independent.
  perform pg_advisory_xact_lock(hashtextextended(new.device_id, 0));
  if exists (select 1 from public.feed_commands
             where device_id = new.device_id and status in ('pending', 'processing')) then
    raise exception 'This feeder already has a pending or processing command';
  end if;
  select * into hopper from public.devices where device_id=expected_device;
  if hopper.calibrated is distinct from true or hopper.scale_mode is distinct from 'hopper'
     or hopper.feed_weight_kg is null or hopper.feed_weight_kg::text in ('NaN','Infinity','-Infinity')
     or hopper.feed_weight_kg < 0 or hopper.feed_weight_updated_at is null
     or hopper.feed_weight_updated_at not between now()-interval '25 seconds' and now()+interval '5 seconds' then
    raise exception 'A fresh calibrated hopper reading is required before dispensing';
  end if;
  if hopper.feed_weight_kg * 1000 < new.grams then
    raise exception 'Insufficient feed for the requested portion';
  end if;
  return new;
end;
$$;

create or replace function public.guard_feeder1_portion()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.device_id <> 'esp32_1' then return new; end if;
  if new.grams < 20 then
    raise exception 'Feeder 1 requires at least 20 grams per portion';
  end if;
  if not exists (select 1 from public.devices where device_id = 'esp32_1'
      and firmware_version in ('feedsmart-time-1.0','managed-grams-1.0')
      and last_seen_at > now() - interval '30 seconds') then
    raise exception 'Update Feeder 1 firmware and wait for its heartbeat';
  end if;
  new.duration_seconds := 30;
  return new;
end;
$$;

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
    or p_grams < 20 or p_enabled is null then
    raise exception 'Use a name, daily time and at least 20 grams';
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
      if s.grams < 20 then raise exception 'Schedule requires at least 20 grams'; end if;
      select * into c from public.cages where id=s.cage_id;
      device := case c.feeder_id when 'feeder1' then 'esp32_1' when 'feeder_1' then 'esp32_1'
        when 'feeder_2' then 'esp32_2' when 'feeder_3' then 'esp32_3' end;
      if c.id is null or c.is_archived or device is null then raise exception 'Cage is archived, missing or has no feeder'; end if;
      perform pg_advisory_xact_lock(hashtextextended(device,0));
      select * into d from public.devices where device_id=device;
      if d.last_seen_at is null or d.last_seen_at < now()-interval '30 seconds'
        or d.last_seen_at > now()+interval '5 minutes' then raise exception 'Feeder offline'; end if;
      if d.armed is distinct from true then raise exception 'Feeding disabled'; end if;
      if d.firmware_version is distinct from 'managed-grams-1.0'
        then raise exception 'Update feeder firmware'; end if;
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

create or replace function public.managed_dispense_work(p_device_id text, p_boot_id text, p_idle boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c public.feeder_control_requests%rowtype; f public.feed_commands%rowtype; enabled boolean;
begin
  if p_device_id not in ('esp32_1','esp32_2','esp32_3') then return null; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_device_id,0));
  select armed into enabled from public.devices where device_id=p_device_id and control_boot_id=p_boot_id and firmware_version='managed-grams-1.0';
  if not found then return null; end if;
  -- Expired scheduled requests must not block fresh work or state changes.
  update public.feed_commands
    set status='failed', handled_at=now(), result_reason='Scheduled command expired before the controller claimed it'
    where device_id=p_device_id and status='pending' and expires_at<=now();
  select * into c from public.feeder_control_requests where device_id=p_device_id and boot_id=p_boot_id
    and status='pending' and expires_at>now() order by id limit 1 for update;
  if found then
    if c.enabled and (not p_idle or exists(select 1 from public.feed_commands
      where device_id=p_device_id and status in ('pending','processing'))) then return null; end if;
    if not exists(select 1 from public.cages where id=c.cage_id and (feeder_id=replace(p_device_id,'esp32','feeder') or (p_device_id='esp32_1' and feeder_id='feeder1'))) then
      update public.feeder_control_requests set status='failed',handled_at=now() where id=c.id;
      return null;
    end if;
    update public.feeder_control_requests set status='claimed' where id=c.id;
    return jsonb_build_object('control',c.id,'enabled',c.enabled,'expires',extract(epoch from c.expires_at)::bigint);
  end if;
  if not p_idle then return null; end if;
  update public.feed_commands set status='failed',handled_at=now(),result_reason='Interrupted or expired request'
    where device_id=p_device_id and status in ('pending','processing') and
    (status='processing' or dispense_boot_id is distinct from p_boot_id or (expires_at is null and created_at < now()-interval '60 seconds') or not enabled);
  if not enabled then return null; end if;
  update public.feed_commands set status='processing' where id=(select id from public.feed_commands
    where device_id=p_device_id and status='pending' and dispense_boot_id=p_boot_id order by id limit 1 for update)
    returning * into f;
  if found then return jsonb_build_object('feed',f.id,'grams',f.grams); end if;
  return null;
end $$;

commit;
