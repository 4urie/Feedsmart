-- Apply before using pig archiving in an existing FeedSmart database.
alter table public.pigs
  add column if not exists archive_reason text check (archive_reason in ('sold', 'slaughtered', 'died', 'other')),
  add column if not exists archived_at date,
  add column if not exists archive_notes text not null default '';

-- Only administrators may permanently delete pig records.
drop policy if exists "Authenticated users manage pigs" on public.pigs;
drop policy if exists "Authenticated users insert pigs" on public.pigs;
create policy "Authenticated users insert pigs" on public.pigs for insert
to authenticated with check (public.current_user_role() in ('admin', 'caretaker'));
drop policy if exists "Authenticated users update pigs" on public.pigs;
create policy "Authenticated users update pigs" on public.pigs for update
to authenticated using (public.current_user_role() in ('admin', 'caretaker'))
with check (public.current_user_role() in ('admin', 'caretaker'));
drop policy if exists "Admins delete pigs" on public.pigs;
create policy "Admins delete pigs" on public.pigs for delete
to authenticated using (public.current_user_role() = 'admin');
