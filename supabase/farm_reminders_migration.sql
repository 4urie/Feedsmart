-- Apply after schema.sql (or the existing project's role/auth migrations).
-- FeedSmart currently models one shared farm, with admin/caretaker access.
begin;
alter table public.pigs add column if not exists birth_date date;

create table if not exists public.farm_reminder_records (
  id text primary key,
  kind text not null check (kind in ('rule', 'task')),
  payload jsonb not null,
  updated_at timestamptz not null default now(),
  updated_by uuid default auth.uid() references auth.users(id) on delete set null,
  constraint farm_reminder_payload_id check (id = kind || ':' || (payload->>'id')),
  constraint farm_reminder_title check (length(trim(payload->>'title')) > 0),
  constraint farm_reminder_category check (payload->>'category' in ('feeding','vaccination','deworming','health','piglet','cleaning')),
  constraint farm_reminder_approval check (
    kind = 'rule' or not (coalesce((payload->>'requires_vet')::boolean, false)
      or payload->>'category' in ('vaccination','deworming'))
    or length(trim(coalesce(payload->>'approval', ''))) > 0
  )
);
create index if not exists farm_reminder_kind_idx on public.farm_reminder_records(kind);
alter table public.farm_reminder_records enable row level security;
revoke all on public.farm_reminder_records from anon;
grant select, insert, update on public.farm_reminder_records to authenticated;
drop policy if exists farm_reminder_read on public.farm_reminder_records;
create policy farm_reminder_read on public.farm_reminder_records for select to authenticated
  using (public.current_user_role() in ('admin','caretaker'));
drop policy if exists farm_reminder_insert on public.farm_reminder_records;
create policy farm_reminder_insert on public.farm_reminder_records for insert to authenticated
  with check (public.current_user_role() in ('admin','caretaker'));
drop policy if exists farm_reminder_update on public.farm_reminder_records;
create policy farm_reminder_update on public.farm_reminder_records for update to authenticated
  using (public.current_user_role() in ('admin','caretaker'))
  with check (public.current_user_role() in ('admin','caretaker'));

create or replace function public.stamp_farm_reminder() returns trigger
language plpgsql set search_path = public as $$
begin
  new.updated_at = now();
  new.updated_by = auth.uid();
  return new;
end;
$$;
drop trigger if exists stamp_farm_reminder on public.farm_reminder_records;
create trigger stamp_farm_reminder before insert or update on public.farm_reminder_records
  for each row execute function public.stamp_farm_reminder();
commit;
