-- Apply to an existing FeedSmart database in Supabase SQL Editor.
-- Matches the app's manageCages permission for active admins/caretakers.
-- Does not change assignments, device heartbeats, or enqueue feed commands.
begin;

alter table public.cages enable row level security;

drop policy if exists "Active operators update cages" on public.cages;
create policy "Active operators update cages"
on public.cages for update to authenticated
using (exists (
  select 1 from public.profiles
  where id = auth.uid() and is_active and role in ('admin', 'caretaker')
))
with check (exists (
  select 1 from public.profiles
  where id = auth.uid() and is_active and role in ('admin', 'caretaker')
));

-- PostgREST needs both UPDATE and SELECT to return the saved assignment.
grant select on public.cages to authenticated;
grant update (feeder_id) on public.cages to authenticated;
notify pgrst, 'reload schema';
commit;
