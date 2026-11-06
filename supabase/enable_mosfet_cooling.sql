-- Run after cooling_control.sql and after uploading MOSFET-only firmware.
-- Enables operator Start requests; does not create a Start command.
do $$
begin
  perform pg_advisory_xact_lock(130013);
  if not exists (
    select 1 from public.cooling_status
    where device_id='esp32_1' and control_mode='mosfet_only'
      and hardware_ready and state='OFF' and not output_on
      and reported_at >= now()-interval '10 seconds'
  ) then
    raise exception 'Upload MOSFET-only firmware and wait for a fresh OFF report first';
  end if;
  if exists (select 1 from public.cooling_commands where status in ('pending','accepted')) then
    raise exception 'Send Stop and wait for its acknowledgement before enabling';
  end if;
  update cooling_private.controller set commissioned=true where device_id='esp32_1';
end $$;
