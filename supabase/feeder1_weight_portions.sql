-- Apply after schema.sql and connect_three_feeders.sql, before updated firmware/app.
begin;
alter table public.feed_commands
  add column if not exists dispensed_grams numeric(10,2) check (dispensed_grams >= 0),
  add column if not exists actual_duration_seconds numeric(8,2),
  add column if not exists result_reason text;

-- Old queued timed requests must not become weight requests on upgrade.
update public.feed_commands set status = 'failed', handled_at = now(),
  result_reason = 'Cancelled during weight-control upgrade; submit a new portion'
where device_id = 'esp32_1' and status = 'pending';

create or replace function public.guard_feeder1_portion()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.device_id <> 'esp32_1' then return new; end if;
  if new.grams not between 20 and 2000 then
    raise exception 'Feeder 1 requires 20-2000 grams per portion';
  end if;
  if not exists (select 1 from public.devices where device_id = 'esp32_1'
      and firmware_version = 'feedsmart-weight-1.0'
      and last_seen_at > now() - interval '30 seconds') then
    raise exception 'Update Feeder 1 firmware and wait for its heartbeat';
  end if;
  new.duration_seconds := 30;
  return new;
end;
$$;
drop trigger if exists feed_commands_weight_portion on public.feed_commands;
create trigger feed_commands_weight_portion before insert on public.feed_commands
for each row execute function public.guard_feeder1_portion();

create or replace function public.log_feeder1_portion()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.device_id = 'esp32_1' and old.status = 'processing'
      and new.status in ('done', 'failed') and new.dispensed_grams is not null then
    insert into public.feeding_logs
      (id, timestamp, cage_id, cage_name, schedule_name, status, grams,
       duration_seconds, motor_on)
    values ('portion-' || new.id, coalesce(new.handled_at, now()), new.cage_id,
      coalesce((select name from public.cages where id = new.cage_id), 'Feeder 1'),
      'Measured portion: requested ' || new.grams || ' g',
      (case when new.status = 'done' then 'completed' else 'failed' end)::public.feeding_log_status,
      round(new.dispensed_grams)::integer,
      coalesce(new.actual_duration_seconds, 0), false)
    on conflict (id) do nothing;
  end if;
  return new;
end;
$$;
drop trigger if exists feed_commands_log_portion on public.feed_commands;
create trigger feed_commands_log_portion after update on public.feed_commands
for each row execute function public.log_feeder1_portion();
commit;
