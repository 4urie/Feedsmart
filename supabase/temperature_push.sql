-- Run after schema.sql. No pump commands are created by this migration.
begin;
create schema if not exists temperature_private;
revoke all on schema temperature_private from public, anon, authenticated;
create table if not exists temperature_private.devices (
  token text primary key check (length(token) between 20 and 4096),
  user_id uuid not null references auth.users(id) on delete cascade,
  updated_at timestamptz not null default now()
);
revoke all on temperature_private.devices from public, anon, authenticated;
create table if not exists temperature_private.monitor (
  device_id text primary key default 'esp32_1',
  started_at timestamptz not null default now(),
  last_seen_at timestamptz,
  ambient_c numeric,
  hot_since timestamptz,
  last_hot_alert timestamptz,
  last_missing_alert timestamptz,
  missing boolean not null default false
);
insert into temperature_private.monitor(device_id) values ('esp32_1') on conflict do nothing;
revoke all on temperature_private.monitor from public, anon, authenticated;
create table if not exists temperature_private.deliveries (
  id bigint generated always as identity primary key,
  token text not null,
  user_id uuid not null,
  kind text not null check (kind in ('hot','missing')),
  ambient_c numeric,
  created_at timestamptz not null default now(),
  available_at timestamptz not null default now(),
  lease_until timestamptz,
  attempts integer not null default 0,
  sent_at timestamptz
);
revoke all on temperature_private.deliveries from public, anon, authenticated;

create or replace function public.register_temperature_push(p_token text)
returns void language plpgsql security definer set search_path = '' as $$
declare previous_user uuid; s temperature_private.monitor%rowtype; t timestamptz := clock_timestamp();
begin
  if auth.uid() is null or not exists (
    select 1 from public.profiles where id=auth.uid() and is_active and role in ('admin','caretaker')
  ) then raise exception 'An active operator account is required'; end if;
  if p_token is null or length(p_token) not between 20 and 4096 then
    raise exception 'Invalid push token';
  end if;
  perform pg_advisory_xact_lock(130014);
  select user_id into previous_user from temperature_private.devices where token=p_token;
  insert into temperature_private.devices(token,user_id,updated_at)
    values (p_token,auth.uid(),now())
    on conflict(token) do update set user_id=excluded.user_id,updated_at=now();
  if previous_user is distinct from auth.uid() then
    delete from temperature_private.deliveries where token=p_token and sent_at is null;
    select * into s from temperature_private.monitor where device_id='esp32_1';
    -- A newly registered phone should not wait through an existing cooldown.
    if s.last_hot_alert is not null and s.last_seen_at >= t-interval '45 seconds'
        and s.hot_since <= t-interval '3 minutes' then
      insert into temperature_private.deliveries(token,user_id,kind,ambient_c)
        values (p_token,auth.uid(),'hot',s.ambient_c);
    elsif s.last_missing_alert is not null
        and coalesce(s.last_seen_at,s.started_at) < t-interval '2 minutes' then
      insert into temperature_private.deliveries(token,user_id,kind,ambient_c)
        values (p_token,auth.uid(),'missing',s.ambient_c);
    end if;
  end if;
end $$;
revoke all on function public.register_temperature_push(text) from public,anon,authenticated;
grant execute on function public.register_temperature_push(text) to authenticated;

create or replace function public.unregister_temperature_push(p_token text)
returns void language sql security definer set search_path = '' as $$
  delete from temperature_private.devices where token=p_token and user_id=auth.uid();
$$;
revoke all on function public.unregister_temperature_push(text) from public,anon,authenticated;
grant execute on function public.unregister_temperature_push(text) to authenticated;

create or replace function temperature_private.observe() returns trigger
language plpgsql security definer set search_path = '' as $$
declare t timestamptz := clock_timestamp();
begin
  if new.device_id <> 'esp32_1' then return new; end if;
  update temperature_private.monitor set
    hot_since=case when new.ambient_c >= 34 and new.ambient_c <= 80 then
      case when last_seen_at is not null and last_seen_at >= t-interval '45 seconds'
           then coalesce(hot_since,t) else t end
      else null end,
    last_hot_alert=case when new.ambient_c < 34 or new.ambient_c > 80
      or last_seen_at is null or last_seen_at < t-interval '45 seconds' then null else last_hot_alert end,
    ambient_c=case when new.ambient_c between -20 and 80 then new.ambient_c else null end,
    last_seen_at=case when new.ambient_c between -20 and 80 then t else last_seen_at end,
    last_missing_alert=case when missing and new.ambient_c between -20 and 80 then null else last_missing_alert end,
    missing=case when new.ambient_c between -20 and 80 then false else missing end
  where device_id='esp32_1';
  return new;
end $$;
drop trigger if exists temperature_monitor_observe on public.sensor_current;
create trigger temperature_monitor_observe after insert or update of ambient_c,updated_at on public.sensor_current
for each row execute function temperature_private.observe();

-- Only the service role may evaluate readings and claim deliveries.
create or replace function public.claim_temperature_push()
returns table(delivery_id bigint, push_token text, alert_kind text, temperature numeric)
language plpgsql security definer set search_path = '' as $$
declare s temperature_private.monitor%rowtype; t timestamptz := clock_timestamp(); k text := null;
begin
  perform pg_advisory_xact_lock(130014);
  select * into s from temperature_private.monitor where device_id='esp32_1' for update;
  if coalesce(s.last_seen_at,s.started_at) < t-interval '2 minutes' then
    update temperature_private.monitor set hot_since=null,last_hot_alert=null,missing=true where device_id='esp32_1';
    if s.last_missing_alert is null or s.last_missing_alert < t-interval '30 minutes' then
      k := 'missing';
      update temperature_private.monitor set last_missing_alert=t where device_id='esp32_1';
    end if;
  elsif s.last_seen_at >= t-interval '45 seconds' and s.hot_since <= t-interval '3 minutes'
      and (s.last_hot_alert is null or s.last_hot_alert < t-interval '30 minutes') then
    k := 'hot';
    update temperature_private.monitor set last_hot_alert=t,last_missing_alert=null where device_id='esp32_1';
  end if;
  if k is not null then
    insert into temperature_private.deliveries(token,user_id,kind,ambient_c)
    select d.token,d.user_id,k,s.ambient_c from temperature_private.devices d
    join public.profiles p on p.id=d.user_id and p.is_active and p.role in ('admin','caretaker');
    -- Do not start a cooldown when nobody was registered to receive the alert.
    if not found then
      if k='hot' then
        update temperature_private.monitor set last_hot_alert=null where device_id='esp32_1';
      else
        update temperature_private.monitor set last_missing_alert=null where device_id='esp32_1';
      end if;
    end if;
  end if;
  delete from temperature_private.deliveries where created_at < t-interval '1 day';
  return query
    with candidates as (
      select d.id from temperature_private.deliveries d
      join temperature_private.devices p on p.token=d.token and p.user_id=d.user_id
      join public.profiles u on u.id=d.user_id and u.is_active and u.role in ('admin','caretaker')
      where d.sent_at is null and d.available_at <= t and (d.lease_until is null or d.lease_until < t)
        and d.attempts < 10
        and ((d.kind='missing' and coalesce(s.last_seen_at,s.started_at) < t-interval '2 minutes'
              and d.created_at >= coalesce(s.last_seen_at,s.started_at))
          or (d.kind='hot' and s.last_seen_at >= t-interval '45 seconds'
              and s.hot_since <= t-interval '3 minutes' and d.created_at >= s.hot_since))
      order by d.id limit 100 for update of d skip locked
    ), claimed as (
      update temperature_private.deliveries d set lease_until=t+interval '2 minutes',attempts=d.attempts+1
      from candidates c where d.id=c.id returning d.id,d.token,d.kind,d.ambient_c
    ) select c.id,c.token,c.kind,c.ambient_c from claimed c;
end $$;
revoke all on function public.claim_temperature_push() from public,anon,authenticated;
grant execute on function public.claim_temperature_push() to service_role;

create or replace function public.complete_temperature_push(p_id bigint,p_result text)
returns void language plpgsql security definer set search_path = '' as $$
begin
  if p_result is null or p_result not in ('sent','invalid','retry') then raise exception 'Invalid result'; end if;
  if p_result='invalid' then
    delete from temperature_private.devices where token=(select token from temperature_private.deliveries where id=p_id);
  end if;
  update temperature_private.deliveries set
    sent_at=case when p_result in ('sent','invalid') then now() else null end,
    available_at=case when p_result='retry' then now()+interval '1 minute' else available_at end,
    lease_until=null where id=p_id;
end $$;
revoke all on function public.complete_temperature_push(bigint,text) from public,anon,authenticated;
grant execute on function public.complete_temperature_push(bigint,text) to service_role;
commit;
