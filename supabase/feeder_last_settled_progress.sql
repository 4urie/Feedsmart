-- Apply while Feeder 2 is idle, before uploading the updated firmware.
-- Earlier settled readings are separate from an unknown final amount.
begin;
alter table public.feed_commands
  add column if not exists last_settled_grams numeric(10,2)
    check (last_settled_grams >= 0);
commit;
