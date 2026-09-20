-- Repair FeedSmart auth profile creation.
-- Run this in the Supabase SQL Editor if new registrations appear in
-- Authentication > Users but do not appear in public.profiles.

do $$
begin
  create type public.user_role as enum ('admin', 'caretaker');
exception
  when duplicate_object then null;
end;
$$;

create table if not exists public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  username text not null unique,
  role public.user_role not null default 'caretaker',
  is_active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.profiles
  add column if not exists is_active boolean not null default true;

create or replace function public.handle_new_user()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.profiles (id, username, role, is_active)
  values (
    new.id,
    coalesce(new.raw_user_meta_data->>'username', split_part(new.email, '@', 1)),
    coalesce((new.raw_user_meta_data->>'role')::public.user_role, 'caretaker'),
    true
  )
  on conflict (id) do update
    set username = excluded.username,
        role = excluded.role,
        is_active = true;

  return new;
end;
$$;

drop trigger if exists on_auth_user_created on auth.users;
create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_user();

-- Backfill profile rows for accounts that were created before the trigger
-- existed or before it was repaired.
insert into public.profiles (id, username, role, is_active)
select
  u.id,
  coalesce(u.raw_user_meta_data->>'username', split_part(u.email, '@', 1)),
  coalesce((u.raw_user_meta_data->>'role')::public.user_role, 'caretaker'),
  true
from auth.users u
on conflict (id) do update
  set username = excluded.username,
      role = excluded.role,
      is_active = coalesce(public.profiles.is_active, true);
