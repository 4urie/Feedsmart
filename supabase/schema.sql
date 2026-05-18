create table if not exists public.pigs (
  rfid text primary key,
  name text not null,
  breed text not null default '',
  age_days integer not null default 0 check (age_days >= 0),
  feeding_status text not null default 'canEatNow'
    check (feeding_status in ('canEatNow', 'alreadyFed', 'nextFeeding')),
  stage text not null default 'grower'
    check (stage in ('starter', 'grower', 'lactating')),
  weight_kg numeric(8, 2) not null default 0 check (weight_kg >= 0),
  cage_id text,
  weight_history jsonb not null default '[]'::jsonb,
  vaccinations jsonb not null default '[]'::jsonb,
  notes text not null default '',
  last_fed_at timestamptz,
  hours_until_next_feeding integer check (
    hours_until_next_feeding is null or hours_until_next_feeding >= 0
  ),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create or replace function public.set_updated_at()
returns trigger
language plpgsql
as $$
begin
  new.updated_at = now();
  return new;
end;
$$;

drop trigger if exists pigs_set_updated_at on public.pigs;
create trigger pigs_set_updated_at
before update on public.pigs
for each row
execute function public.set_updated_at();

alter table public.pigs enable row level security;

drop policy if exists "Allow anon read pigs" on public.pigs;
create policy "Allow anon read pigs"
on public.pigs for select
to anon
using (true);

drop policy if exists "Allow anon write pigs" on public.pigs;
create policy "Allow anon write pigs"
on public.pigs for all
to anon
using (true)
with check (true);
