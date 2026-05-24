-- FeedSmart optional sample seed data.
-- Run this only if you want demo cages and pigs.

insert into public.cages (
  id,
  name,
  capacity,
  feed_consumed_grams,
  water_consumed_ml,
  daily_feed_target_grams,
  daily_water_target_ml
) values
  ('cage1', 'Cage 1 - Growers', 10, 1000, 5600, 3600, 8000),
  ('cage2', 'Cage 2 - Starters', 8, 600, 1900, 1200, 3000),
  ('cage3', 'Cage 3 - Sows', 6, 2100, 5200, 3000, 7000),
  ('cage4', 'Cage 4 - Quarantine', 4, 0, 0, 0, 0)
on conflict (id) do update set
  name = excluded.name,
  capacity = excluded.capacity,
  feed_consumed_grams = excluded.feed_consumed_grams,
  water_consumed_ml = excluded.water_consumed_ml,
  daily_feed_target_grams = excluded.daily_feed_target_grams,
  daily_water_target_ml = excluded.daily_water_target_ml;

insert into public.pigs (
  rfid,
  name,
  breed,
  age_days,
  feeding_status,
  stage,
  weight_kg,
  cage_id,
  notes,
  last_fed_at,
  hours_until_next_feeding
) values
  ('RFID001', 'Bruno', 'Landrace', 45, 'canEatNow', 'grower', 28.4, 'cage1', 'Energetic and healthy. Gained well this week.', now() - interval '5 hours', null),
  ('RFID002', 'Pippa', 'Yorkshire', 30, 'nextFeeding', 'starter', 9.1, 'cage2', 'Recently transitioned from milk. Appetite is moderate.', now() - interval '2 hours', 2),
  ('RFID003', 'Max', 'Duroc', 60, 'alreadyFed', 'grower', 35.7, 'cage1', 'Top performer. Consistent feed conversion rate.', now() - interval '45 minutes', null),
  ('RFID004', 'Tiny', 'Pietrain', 25, 'canEatNow', 'starter', 7.2, 'cage2', 'Smallest in the batch. Needs close monitoring.', now() - interval '6 hours', null),
  ('RFID005', 'Mama Rose', 'Large White', 180, 'nextFeeding', 'lactating', 142.5, 'cage3', 'Currently nursing 9 piglets. High water intake is expected.', now() - interval '4 hours', 5)
on conflict (rfid) do nothing;
