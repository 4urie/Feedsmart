-- Run AFTER feeding_schedule_dispatch.sql. Enables automatic daily portions.
-- Supabase SQL Editor, as postgres. Enable pg_cron in Integrations > Cron first.
begin;
create extension if not exists pg_cron with schema pg_catalog;
select cron.schedule('feedsmart-feeding-schedules','* * * * *',
  'select public.dispatch_due_feeding_schedules();');
commit;
