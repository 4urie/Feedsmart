-- Apply after schema.sql and the existing feeder migrations. No device commands.
begin;
create schema if not exists alerts_private;
revoke all on schema alerts_private from public, anon, authenticated;
alter table public.alerts add column if not exists device_id text;
alter table public.alerts add column if not exists source_key text;
alter table public.alerts add column if not exists resolved_at timestamptz;
create unique index if not exists alerts_active_source_idx on public.alerts(source_key)
  where source_key is not null and resolved_at is null;
-- Sensor/device triggers own alert creation; clients acknowledge through the RPC.
revoke insert, update, delete on public.alerts from authenticated;

-- One row per continuous condition. Recovery ends the episode; a later
-- recurrence creates a new ID. Acknowledging is not a sensor recovery.
create or replace function alerts_private.condition(
  p_key text, p_device text, p_type public.alert_type,
  p_severity public.alert_severity, p_message text, p_active boolean
) returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_active then
    insert into public.alerts(source_key,device_id,type,severity,message)
      values (p_key,p_device,p_type,p_severity,p_message)
      on conflict(source_key) where source_key is not null and resolved_at is null
      do update set message=excluded.message, severity=excluded.severity,
        acknowledged=case when excluded.severity > alerts.severity then false else alerts.acknowledged end,
        acknowledged_by=case when excluded.severity > alerts.severity then null else alerts.acknowledged_by end,
        acknowledged_at=case when excluded.severity > alerts.severity then null else alerts.acknowledged_at end
      where alerts.message is distinct from excluded.message or alerts.severity is distinct from excluded.severity;
  else
    update public.alerts set resolved_at=now() where source_key=p_key and resolved_at is null;
  end if;
end $$;
revoke all on function alerts_private.condition(text,text,public.alert_type,public.alert_severity,text,boolean)
  from public, anon, authenticated;

create or replace function alerts_private.sensor_observe() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.device_id <> 'esp32_1' or new.updated_at < now()-interval '60 seconds'
     or new.updated_at > now()+interval '5 seconds' then return new; end if;
  if new.ambient_c between -20 and 80 then
    perform alerts_private.condition('esp32_1:temperature','esp32_1','highTemperature',
      case when new.ambient_c >= 36 then 'critical'::public.alert_severity else 'warning'::public.alert_severity end,
      'Feeder 1 ambient temperature is ' || new.ambient_c || ' C. Check ventilation and cooling.', new.ambient_c >= 34);
  end if;
  if new.water_level between 0 and 100 then
    perform alerts_private.condition('esp32_1:water','esp32_1','waterLow',
      case when new.water_level <= 10 then 'critical'::public.alert_severity else 'warning'::public.alert_severity end,
      'Shared water tank is at ' || new.water_level || '%. Check and refill the tank.', new.water_level <= 15);
  end if;
  if new.feed_weight_kg >= 0 and exists(select 1 from public.devices d
      where d.device_id='esp32_1' and (to_jsonb(d)->>'calibrated')::boolean is true
      and d.last_seen_at >= now()-interval '30 seconds') then
    perform alerts_private.condition('esp32_1:feed','esp32_1','feedLow',
      case when new.feed_weight_kg <= 0.9 then 'critical'::public.alert_severity else 'warning'::public.alert_severity end,
      'Feeder 1 has ' || new.feed_weight_kg || ' kg remaining (9 kg capacity). Refill feed.', new.feed_weight_kg <= 1.8);
  end if;
  return new;
end $$;
revoke all on function alerts_private.sensor_observe() from public, anon, authenticated;
drop trigger if exists live_alerts_sensor on public.sensor_current;
create trigger live_alerts_sensor after insert or update on public.sensor_current
  for each row execute function alerts_private.sensor_observe();

create or replace function alerts_private.device_observe() returns trigger
language plpgsql security definer set search_path = '' as $$
declare j jsonb := to_jsonb(new); weight numeric; capacity numeric;
begin
  if new.device_id not in ('esp32_1','esp32_2','esp32_3') then return new; end if;
  perform alerts_private.condition(new.device_id || ':offline',new.device_id,'offlineAutonomous','warning',
    coalesce(nullif(new.name,''),new.device_id) || ' is offline. Check power and Wi-Fi.',
    new.last_seen_at is null or new.last_seen_at < now()-interval '30 seconds');
  if new.device_id in ('esp32_2','esp32_3') and (j->>'calibrated')::boolean is true
     and j->>'scale_mode'='hopper' and new.last_seen_at >= now()-interval '30 seconds'
     and (j->>'feed_weight_updated_at')::timestamptz >= now()-interval '60 seconds'
     and (j->>'feed_weight_updated_at')::timestamptz <= now()+interval '5 seconds' then
    weight := (j->>'feed_weight_kg')::numeric;
    capacity := case when new.device_id='esp32_3' then 5 else 9 end;
    if weight >= 0 then
      perform alerts_private.condition(new.device_id || ':feed',new.device_id,'feedLow',
        case when weight <= capacity*0.1 then 'critical'::public.alert_severity else 'warning'::public.alert_severity end,
        coalesce(nullif(new.name,''),new.device_id) || ' has ' || weight || ' kg remaining. Refill feed.', weight <= capacity*0.2);
    end if;
  end if;
  return new;
end $$;
revoke all on function alerts_private.device_observe() from public, anon, authenticated;
drop trigger if exists live_alerts_device on public.devices;
create trigger live_alerts_device after insert or update on public.devices
  for each row execute function alerts_private.device_observe();

create or replace function alerts_private.feeding_observe() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if new.status='failed' then
    perform alerts_private.condition('command:' || new.id,new.device_id,'feedingMissed','critical',
      'Feeding command ' || new.id || ' on ' || new.device_id || ' failed: ' ||
      coalesce(nullif(to_jsonb(new)->>'result_reason',''),'reason not reported') || '. Check the feeder before retrying.',true);
  elsif new.status='done' then
    perform alerts_private.condition('command:' || new.id,new.device_id,'feedingMissed','critical','',false);
  end if;
  return new;
end $$;
revoke all on function alerts_private.feeding_observe() from public, anon, authenticated;
drop trigger if exists live_alerts_feeding on public.feed_commands;
create trigger live_alerts_feeding after insert or update of status on public.feed_commands
  for each row execute function alerts_private.feeding_observe();

-- Runs without an open app when pg_cron is available; the app also requests
-- evaluation before reading, so a missing cron extension cannot imply health.
create or replace function alerts_private.monitor() returns void
language plpgsql security definer set search_path = '' as $$
declare d record; s public.sensor_current%rowtype;
begin
  for d in select * from public.devices where device_id in ('esp32_1','esp32_2','esp32_3') loop
    perform alerts_private.condition(d.device_id || ':offline',d.device_id,'offlineAutonomous','warning',
      coalesce(nullif(d.name,''),d.device_id) || ' is offline. Check power and Wi-Fi.',
      d.last_seen_at is null or d.last_seen_at < now()-interval '30 seconds');
  end loop;
  if exists(select 1 from public.devices where device_id='esp32_1') then
    select * into s from public.sensor_current where device_id='esp32_1';
    perform alerts_private.condition('esp32_1:sensor_stale','esp32_1','offlineAutonomous','warning',
      'Feeder 1 sensor readings are unavailable or older than 2 minutes. Check the sensors and connection.',
      s.updated_at is null or s.updated_at < now()-interval '2 minutes' or s.updated_at > now()+interval '5 seconds');
  end if;
end $$;
revoke all on function alerts_private.monitor() from public, anon, authenticated;

create or replace function public.refresh_live_alerts() returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and is_active and role in ('admin','caretaker')) then
    raise exception 'An active operator account is required';
  end if;
  perform alerts_private.monitor();
end $$;
revoke all on function public.refresh_live_alerts() from public, anon, authenticated;
grant execute on function public.refresh_live_alerts() to authenticated;

create or replace function public.acknowledge_live_alert(p_id uuid, p_expected_severity public.alert_severity) returns void
language plpgsql security definer set search_path = '' as $$
begin
  if not exists(select 1 from public.profiles where id=auth.uid() and is_active and role in ('admin','caretaker')) then
    raise exception 'An active operator account is required';
  end if;
  update public.alerts set acknowledged=true, acknowledged_by=auth.uid(), acknowledged_at=now()
    where id=p_id and severity=p_expected_severity and not acknowledged;
  if not found and not exists(select 1 from public.alerts where id=p_id) then
    raise exception 'Alert not found';
  end if;
  if exists(select 1 from public.alerts where id=p_id and severity is distinct from p_expected_severity) then
    raise exception 'Alert severity changed; refresh before acknowledging';
  end if;
end $$;
revoke all on function public.acknowledge_live_alert(uuid,public.alert_severity) from public, anon, authenticated;
grant execute on function public.acknowledge_live_alert(uuid,public.alert_severity) to authenticated;

do $$ begin
  if exists(select 1 from pg_publication where pubname='supabase_realtime') and not exists
    (select 1 from pg_publication_tables where pubname='supabase_realtime' and schemaname='public' and tablename='alerts') then
    alter publication supabase_realtime add table public.alerts;
  end if;
  if exists(select 1 from pg_extension where extname='pg_cron') then
    perform cron.schedule('feedsmart-live-alerts','* * * * *','select alerts_private.monitor()');
  else
    raise notice 'pg_cron unavailable: alerts refresh when the app reads; enable pg_cron and rerun for closed-app monitoring.';
  end if;
end $$;
commit;
