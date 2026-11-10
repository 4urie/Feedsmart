-- Apply before uploading the updated Feeder 2 and 3 firmware.
-- The sample timestamp is separate from heartbeat freshness: an old sample
-- cannot become fresh just because an older controller sends a heartbeat.
begin;
alter table public.devices
  add column if not exists feed_weight_kg numeric(12,3)
    check (feed_weight_kg is null or feed_weight_kg >= 0),
  add column if not exists feed_weight_updated_at timestamptz;
commit;
