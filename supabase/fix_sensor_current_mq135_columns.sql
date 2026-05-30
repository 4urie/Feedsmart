-- Repair existing Supabase projects where sensor_current was created
-- before MQ135 fields were added to FeedSmart.

alter table public.sensor_current
  add column if not exists air_quality_ppm numeric(8, 2) not null default 0,
  add column if not exists mq135_voltage numeric(6, 3) not null default 0;

alter table public.sensor_readings
  add column if not exists air_quality_ppm numeric(8, 2) not null default 0,
  add column if not exists mq135_voltage numeric(6, 3);

notify pgrst, 'reload schema';
