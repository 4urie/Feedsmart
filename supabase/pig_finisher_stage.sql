-- Add Finisher without changing existing pig stages or historical feeding logs.
-- Apply before deploying an app that writes stage/feed_type = finisher.
-- Existing lactating records remain intact and require explicit review in the app.
alter type public.pig_stage add value if not exists 'finisher';
