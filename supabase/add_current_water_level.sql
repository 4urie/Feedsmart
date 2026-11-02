-- Add the shared container reading to the existing current-sensor row.
alter table public.sensor_current
  add column if not exists water_level numeric(5, 2)
  check (water_level between 0 and 100);
