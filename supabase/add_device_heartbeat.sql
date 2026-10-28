-- FeedSmart ESP32 heartbeat support.
-- Run this in Supabase SQL Editor if your project was created before
-- the devices heartbeat columns/policies were added to schema.sql.

create table if not exists public.devices (
  device_id text primary key,
  name text not null default '',
  last_seen_at timestamptz not null default now(),
  firmware_version text,
  wifi_rssi integer,
  battery_percent integer check (
    battery_percent is null or battery_percent between 0 and 100
  ),
  online boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

alter table public.devices
  add column if not exists name text not null default '',
  add column if not exists last_seen_at timestamptz not null default now(),
  add column if not exists firmware_version text,
  add column if not exists wifi_rssi integer,
  add column if not exists battery_percent integer check (
    battery_percent is null or battery_percent between 0 and 100
  ),
  add column if not exists online boolean not null default true,
  add column if not exists created_at timestamptz not null default now(),
  add column if not exists updated_at timestamptz not null default now();

create index if not exists devices_last_seen_at_idx
  on public.devices (last_seen_at desc);

alter table public.devices enable row level security;

drop policy if exists "Authenticated users read devices" on public.devices;
create policy "Authenticated users read devices"
on public.devices for select
to authenticated
using (true);

drop policy if exists "Devices upsert device heartbeat" on public.devices;
drop policy if exists "Devices insert device heartbeat" on public.devices;
create policy "Devices insert device heartbeat"
on public.devices for insert
to anon
with check (true);

drop policy if exists "Devices update device heartbeat" on public.devices;
create policy "Devices update device heartbeat"
on public.devices for update
to anon
using (true)
with check (true);
