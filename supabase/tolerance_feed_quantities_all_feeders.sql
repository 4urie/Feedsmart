-- Reapply after tolerance_feed_quantities.sql and connect_three_feeders.sql.
-- Require the time-based controller firmware before queuing gram-based portions.
begin;

-- Prevent portions queued under older firmware from running during upgrade.
update public.feed_commands fc set status = 'failed', handled_at = now(),
  result_reason = 'Cancelled during timed-control upgrade; submit a new portion'
where fc.device_id in ('esp32_2', 'esp32_3') and fc.status = 'pending' and fc.grams > 0
  and not exists (select 1 from public.devices d where d.device_id = fc.device_id
    and d.firmware_version = 'single-feeder-cloud-1.4'
    and d.last_seen_at > now() - interval '30 seconds');

create or replace function public.guard_managed_feeder_tolerance()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.device_id in ('esp32_2', 'esp32_3') and new.grams > 0
      and not exists (
        select 1 from public.devices d
        where d.device_id = new.device_id
          and d.firmware_version = 'single-feeder-cloud-1.4'
          and d.last_seen_at > now() - interval '30 seconds'
      ) then
    raise exception 'Update feeder firmware and wait for its heartbeat before time-based feeding';
  end if;
  return new;
end;
$$;
drop trigger if exists feed_commands_managed_tolerance on public.feed_commands;
create trigger feed_commands_managed_tolerance before insert on public.feed_commands
for each row execute function public.guard_managed_feeder_tolerance();

-- Reuse the existing trigger created by feeder1_weight_portions.sql.
-- Gram-based time runs also remain unmeasured by the controller.
create or replace function public.log_feeder1_portion()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  outcome text;
begin
  if new.device_id in ('esp32_1', 'esp32_2', 'esp32_3') and new.grams > 0
      and old.status = 'processing' and new.status in ('done', 'failed') then
    outcome := case
      when new.dispensed_grams is null then 'Unknown'
      when new.dispensed_grams <= 0 or new.dispensed_grams < new.grams - 20 then 'Underfed'
      when new.dispensed_grams > new.grams + 20 then 'Overfed'
      when new.status = 'done' and new.dispensed_grams > 0 then 'Success'
      else 'Unknown' end;
    insert into public.feeding_logs
      (id, timestamp, cage_id, cage_name, schedule_name, status, grams,
       duration_seconds, motor_on, requested_grams, actual_dispensed_grams,
       tolerance_grams, quantity_status, result_reason)
    values ('portion-' || new.id, coalesce(new.handled_at, now()), new.cage_id,
      coalesce((select name from public.cages where id = new.cage_id), new.device_id),
      'Timed portion: requested ' || new.grams || ' g (' || outcome || ')',
      (case when new.status = 'done' then 'completed' else 'failed' end)::public.feeding_log_status,
      coalesce(round(new.dispensed_grams)::integer, 0),
      coalesce(new.actual_duration_seconds, 0), false, new.grams,
      new.dispensed_grams, 20, outcome, new.result_reason)
    on conflict (id) do nothing;
  end if;
  return new;
end;
$$;
commit;
