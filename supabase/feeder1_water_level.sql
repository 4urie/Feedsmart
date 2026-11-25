alter table public.devices add column if not exists water_level numeric(5,2)
  check (water_level between 0 and 100);
notify pgrst, 'reload schema';
