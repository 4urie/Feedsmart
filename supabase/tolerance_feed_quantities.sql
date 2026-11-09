-- Apply after feeder1_weight_portions.sql. Keeps the existing command protocol.
begin;
alter table public.feeding_logs
  add column if not exists requested_grams numeric(10,2),
  add column if not exists actual_dispensed_grams numeric(10,2),
  add column if not exists tolerance_grams numeric(10,2),
  add column if not exists quantity_status text
    check (quantity_status in ('Success', 'Underfed', 'Overfed', 'Unknown')),
  add column if not exists result_reason text;

create or replace function public.log_feeder1_portion()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  outcome text;
begin
  if new.device_id = 'esp32_1' and old.status = 'processing'
      and new.status in ('done', 'failed') then
    outcome := case
      when new.dispensed_grams is null then 'Unknown'
      when new.dispensed_grams < new.grams - 20 then 'Underfed'
      when new.dispensed_grams > new.grams + 20 then 'Overfed'
      when new.status = 'done' then 'Success'
      else 'Unknown' end;
    insert into public.feeding_logs
      (id, timestamp, cage_id, cage_name, schedule_name, status, grams,
       duration_seconds, motor_on, requested_grams, actual_dispensed_grams,
       tolerance_grams, quantity_status, result_reason)
    values ('portion-' || new.id, coalesce(new.handled_at, now()), new.cage_id,
      coalesce((select name from public.cages where id = new.cage_id), 'Feeder 1'),
      'Measured portion: requested ' || new.grams || ' g (' || outcome || ')',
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
