-- Used inside the restore transaction after data.sql. Hardware must stay disarmed.
-- Do not replay requests that were pending at the time of backup.
update public.feed_commands set status = 'failed', handled_at = clock_timestamp(),
  updated_at = clock_timestamp() where status in ('pending', 'processing');
update public.feeding_schedules set enabled = false, updated_at = clock_timestamp();
do $$ begin
  if to_regclass('public.feeder_control_requests') is not null then
    update public.feeder_control_requests set status = 'failed', handled_at = clock_timestamp()
      where status in ('pending', 'claimed');
  end if;
end $$;

-- Supabase CLI schema dumps omit custom triggers on managed auth tables.
drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created after insert on auth.users
  for each row execute function public.handle_new_user();

-- Resume normal triggers after bulk restoration.
set session_replication_role = origin;

-- Fail the transaction for the key relationships bypassed during COPY.
do $$
begin
  if exists (select 1 from public.profiles p left join auth.users u on u.id = p.id where u.id is null)
    or exists (select 1 from public.pigs p left join public.cages c on c.id = p.cage_id
               where p.cage_id is not null and c.id is null)
    or exists (select 1 from public.feeding_schedules s left join public.cages c on c.id = s.cage_id
               where s.cage_id is not null and c.id is null) then
    raise exception 'Restore integrity check failed: orphaned farm records.';
  end if;
end $$;

-- Re-enable Realtime without changing access policies.
do $$
declare source_name text;
begin
  if not exists (select 1 from pg_publication where pubname = 'supabase_realtime') then
    create publication supabase_realtime;
  end if;
  foreach source_name in array array['devices', 'feed_commands', 'feeder_control_requests'] loop
    if to_regclass('public.' || source_name) is not null and not exists (select 1 from pg_publication_tables where pubname = 'supabase_realtime'
        and schemaname = 'public' and tablename = source_name) then
      execute format('alter publication supabase_realtime add table public.%I', source_name);
    end if;
  end loop;
end $$;
