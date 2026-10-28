-- Run AFTER the base schema and add_device_heartbeat.sql, in SQL Editor.
-- Adds status visibility and validates commands; does not send any feed command.
begin;

alter table public.devices
  add column if not exists armed boolean,
  add column if not exists calibrated boolean,
  add column if not exists scale_mode text;

drop policy if exists "Authenticated users read feed commands" on public.feed_commands;
create policy "Authenticated users read feed commands"
  on public.feed_commands for select to authenticated
  using (public.current_user_role() in ('admin', 'caretaker'));

-- UPDATE/UPSERT of heartbeat rows also requires SELECT visibility for devices.
drop policy if exists "Devices read own fleet heartbeat" on public.devices;
create policy "Devices read own fleet heartbeat"
  on public.devices for select to anon
  using (device_id in ('esp32_1', 'esp32_2', 'esp32_3'));

create or replace function public.validate_feeder_command()
returns trigger language plpgsql security definer set search_path = public as $$
declare
  assigned_feeder text;
  expected_device text;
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
  if expected_device = 'esp32_2' and
      not ((new.grams between 20 and 2000) or
           (new.grams = 0 and new.duration_seconds between 1 and 30)) then
    raise exception 'Use 20-2000 grams or a 1-30 second timed dispense';
  end if;
  if expected_device = 'esp32_3' and (new.grams < 20 or new.grams > 2000) then
    raise exception 'Portion must be between 20 and 2000 grams';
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
  return new;
end;
$$;

-- Triggers of the same kind run alphabetically: validation follows set_context.
drop trigger if exists feed_commands_validate_target on public.feed_commands;
create trigger feed_commands_validate_target before insert on public.feed_commands
for each row execute function public.validate_feeder_command();

create index if not exists feed_commands_device_status_created_idx
  on public.feed_commands(device_id, status, created_at desc);

commit;
