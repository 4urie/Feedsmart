  -- FeedSmart database schema for Supabase.
  -- Run this in Supabase SQL Editor after setting up your project.

  create schema if not exists extensions;
  create extension if not exists pgcrypto with schema extensions;

  do $$ begin
    create type public.user_role as enum ('admin', 'caretaker');
  exception when duplicate_object then null;
  end $$;

  do $$ begin
    create type public.pig_stage as enum ('starter', 'grower', 'lactating');
  exception when duplicate_object then null;
  end $$;

  do $$ begin
    create type public.feeding_status as enum ('canEatNow', 'alreadyFed', 'nextFeeding');
  exception when duplicate_object then null;
  end $$;

  do $$ begin
    create type public.feeding_trigger as enum ('manual', 'automatic');
  exception when duplicate_object then null;
  end $$;

  do $$ begin
    create type public.feeding_log_status as enum ('completed', 'failed');
  exception when duplicate_object then null;
  end $$;

  do $$ begin
    create type public.alert_severity as enum ('info', 'warning', 'critical');
  exception when duplicate_object then null;
  end $$;

  do $$ begin
    create type public.alert_type as enum (
      'feedLow',
      'waterLow',
      'highTemperature',
      'feedingMissed',
      'airQualityBad',
      'powerFallback',
      'offlineAutonomous'
    );
  exception when duplicate_object then null;
  end $$;

  do $$ begin
    create type public.power_source as enum ('solar', 'battery', 'grid');
  exception when duplicate_object then null;
  end $$;

  create or replace function public.set_updated_at()
  returns trigger
  language plpgsql
  as $$
  begin
    new.updated_at = now();
    return new;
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

  create table if not exists public.cages (
    id text primary key,
    name text not null,
    capacity integer not null default 0 check (capacity >= 0),
    feed_consumed_grams integer not null default 0 check (feed_consumed_grams >= 0),
    water_consumed_ml integer not null default 0 check (water_consumed_ml >= 0),
    daily_feed_target_grams integer not null default 0 check (daily_feed_target_grams >= 0),
    daily_water_target_ml integer not null default 0 check (daily_water_target_ml >= 0),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
  );

  create table if not exists public.pigs (
    rfid text primary key,
    name text not null,
    breed text not null default '',
    age_days integer not null default 0 check (age_days >= 0),
    feeding_status public.feeding_status not null default 'canEatNow',
    stage public.pig_stage not null default 'grower',
    weight_kg numeric(8, 2) not null default 0 check (weight_kg >= 0),
    cage_id text references public.cages(id) on delete set null,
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

  create table if not exists public.feeding_schedules (
    id text primary key,
    name text not null,
    cage_id text references public.cages(id) on delete cascade,
    hour integer not null check (hour between 0 and 23),
    minute integer not null check (minute between 0 and 59),
    grams integer not null check (grams >= 0),
    duration_seconds numeric(8, 2) not null default 5 check (duration_seconds >= 0),
    feed_type public.pig_stage not null default 'grower',
    enabled boolean not null default true,
    last_triggered_at timestamptz,
    created_by uuid references public.profiles(id) on delete set null,
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
  );

  create table if not exists public.feeding_logs (
    id text primary key,
    timestamp timestamptz not null default now(),
    cage_id text references public.cages(id) on delete set null,
    cage_name text not null,
    schedule_name text not null,
    trigger public.feeding_trigger not null default 'manual',
    status public.feeding_log_status not null default 'completed',
    grams integer not null default 0 check (grams >= 0),
    duration_seconds numeric(8, 2) not null default 0 check (duration_seconds >= 0),
    feed_type public.pig_stage not null default 'grower',
    motor_on boolean not null default false,
    created_by uuid references public.profiles(id) on delete set null,
    created_at timestamptz not null default now()
  );

  create table if not exists public.sensor_readings (
    id uuid primary key default gen_random_uuid(),
    cage_id text references public.cages(id) on delete set null,
    feed_level numeric(5, 2) not null check (feed_level between 0 and 100),
    water_level numeric(5, 2) not null check (water_level between 0 and 100),
    temperature numeric(5, 2) not null,
    humidity numeric(5, 2) not null check (humidity between 0 and 100),
    air_quality_ppm numeric(8, 2) not null check (air_quality_ppm >= 0),
    timestamp timestamptz not null default now()
  );

  create table if not exists public.alerts (
    id uuid primary key default gen_random_uuid(),
    type public.alert_type not null,
    message text not null,
    severity public.alert_severity not null default 'info',
    acknowledged boolean not null default false,
    acknowledged_by uuid references public.profiles(id) on delete set null,
    acknowledged_at timestamptz,
    timestamp timestamptz not null default now()
  );

  create table if not exists public.power_statuses (
    id uuid primary key default gen_random_uuid(),
    source public.power_source not null,
    battery_percent integer not null check (battery_percent between 0 and 100),
    solar_watts numeric(8, 2) not null default 0 check (solar_watts >= 0),
    online boolean not null default true,
    timestamp timestamptz not null default now()
  );

  create table if not exists public.daily_consumption (
    date date primary key,
    feed_grams integer not null default 0 check (feed_grams >= 0),
    water_ml integer not null default 0 check (water_ml >= 0),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
  );

  drop trigger if exists profiles_set_updated_at on public.profiles;
  create trigger profiles_set_updated_at
  before update on public.profiles
  for each row execute function public.set_updated_at();

  drop trigger if exists cages_set_updated_at on public.cages;
  create trigger cages_set_updated_at
  before update on public.cages
  for each row execute function public.set_updated_at();

  drop trigger if exists pigs_set_updated_at on public.pigs;
  create trigger pigs_set_updated_at
  before update on public.pigs
  for each row execute function public.set_updated_at();

  drop trigger if exists feeding_schedules_set_updated_at on public.feeding_schedules;
  create trigger feeding_schedules_set_updated_at
  before update on public.feeding_schedules
  for each row execute function public.set_updated_at();

  drop trigger if exists daily_consumption_set_updated_at on public.daily_consumption;
  create trigger daily_consumption_set_updated_at
  before update on public.daily_consumption
  for each row execute function public.set_updated_at();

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

  -- Backfill profiles for users created before trigger/function existed.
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

  create or replace function public.current_user_role()
  returns public.user_role
  language sql
  security definer
  stable
  as $$
    select role from public.profiles where id = auth.uid()
  $$;

  create or replace function public.admin_create_caretaker(
    p_username text,
    p_password text
  )
  returns uuid
  language plpgsql
  security definer
  set search_path = public, auth, extensions
  as $$
  declare
    v_caller_role public.user_role;
    v_username text;
    v_email text;
    v_new_user_id uuid := gen_random_uuid();
    v_instance_id uuid;
    v_pgcrypto_schema text;
    v_encrypted_password text;
  begin
    v_caller_role := public.current_user_role();
    if v_caller_role is distinct from 'admin'::public.user_role then
      raise exception 'Only admins can create caretakers';
    end if;

    v_username := lower(trim(p_username));
    if v_username = '' then
      raise exception 'Username is required';
    end if;
    if length(p_password) < 6 then
      raise exception 'Password must be at least 6 characters';
    end if;

    v_email := case
      when position('@' in v_username) > 0 then v_username
      else v_username || '@feedsmart.local'
    end;

    if exists (select 1 from auth.users where email = v_email) then
      raise exception 'An account with this username already exists';
    end if;

    select instance_id into v_instance_id from auth.users limit 1;
    if v_instance_id is null then
      v_instance_id := '00000000-0000-0000-0000-000000000000'::uuid;
    end if;

    select n.nspname
      into v_pgcrypto_schema
      from pg_proc p
      join pg_namespace n on n.oid = p.pronamespace
      where p.proname = 'crypt'
        and pg_get_function_identity_arguments(p.oid) = 'text, text'
      order by case n.nspname when 'extensions' then 0 when 'public' then 1 else 2 end
      limit 1;

    if v_pgcrypto_schema is null then
      raise exception 'Password hashing functions are unavailable. Enable the pgcrypto extension.';
    end if;

    execute format(
      'select %I.crypt($1, %I.gen_salt($2))',
      v_pgcrypto_schema,
      v_pgcrypto_schema
    )
    using p_password, 'bf'
    into v_encrypted_password;

    insert into auth.users (
      instance_id,
      id,
      aud,
      role,
      email,
      encrypted_password,
      email_confirmed_at,
      raw_app_meta_data,
      raw_user_meta_data,
      created_at,
      updated_at,
      confirmation_token,
      recovery_token,
      email_change_token_new,
      email_change
    )
    values (
      v_instance_id,
      v_new_user_id,
      'authenticated',
      'authenticated',
      v_email,
      v_encrypted_password,
      now(),
      '{"provider":"email","providers":["email"]}'::jsonb,
      jsonb_build_object('username', v_username, 'role', 'caretaker'),
      now(),
      now(),
      '',
      '',
      '',
      ''
    );

    update public.profiles
      set username = v_username,
          role = 'caretaker',
          is_active = true
      where id = v_new_user_id;

    return v_new_user_id;
  end;
  $$;

  create or replace function public.admin_disable_account(p_user_id uuid)
  returns void
  language plpgsql
  security definer
  set search_path = public, auth
  as $$
  declare
    v_caller_role public.user_role;
  begin
    v_caller_role := public.current_user_role();
    if v_caller_role is distinct from 'admin'::public.user_role then
      raise exception 'Only admins can disable accounts';
    end if;

    update public.profiles
      set is_active = false
      where id = p_user_id
        and role <> 'admin';

    update auth.users
      set banned_until = now() + interval '100 years'
      where id = p_user_id;
  end;
  $$;

  grant execute on function public.admin_create_caretaker(text, text) to authenticated;
  grant execute on function public.admin_disable_account(uuid) to authenticated;

  alter table public.profiles enable row level security;
  alter table public.cages enable row level security;
  alter table public.pigs enable row level security;
  alter table public.feeding_schedules enable row level security;
  alter table public.feeding_logs enable row level security;
  alter table public.sensor_readings enable row level security;
  alter table public.alerts enable row level security;
  alter table public.power_statuses enable row level security;
  alter table public.daily_consumption enable row level security;

  drop policy if exists "Users can read their own profile" on public.profiles;
  create policy "Users can read their own profile"
  on public.profiles for select
  to authenticated
  using (id = auth.uid() or public.current_user_role() = 'admin');

  drop policy if exists "Users can update their own profile" on public.profiles;
  create policy "Users can update their own profile"
  on public.profiles for update
  to authenticated
  using (id = auth.uid() or public.current_user_role() = 'admin')
  with check (id = auth.uid() or public.current_user_role() = 'admin');

  drop policy if exists "Authenticated users read cages" on public.cages;
  create policy "Authenticated users read cages"
  on public.cages for select
  to authenticated
  using (true);

  drop policy if exists "Admins manage cages" on public.cages;
  create policy "Admins manage cages"
  on public.cages for all
  to authenticated
  using (public.current_user_role() = 'admin')
  with check (public.current_user_role() = 'admin');

  drop policy if exists "Authenticated users read pigs" on public.pigs;
  create policy "Authenticated users read pigs"
  on public.pigs for select
  to authenticated
  using (true);

  drop policy if exists "Authenticated users manage pigs" on public.pigs;
  create policy "Authenticated users manage pigs"
  on public.pigs for all
  to authenticated
  using (public.current_user_role() in ('admin', 'caretaker'))
  with check (public.current_user_role() in ('admin', 'caretaker'));

  drop policy if exists "Authenticated users read feeding schedules" on public.feeding_schedules;
  create policy "Authenticated users read feeding schedules"
  on public.feeding_schedules for select
  to authenticated
  using (true);

  drop policy if exists "Authenticated users manage feeding schedules" on public.feeding_schedules;
  create policy "Authenticated users manage feeding schedules"
  on public.feeding_schedules for all
  to authenticated
  using (public.current_user_role() in ('admin', 'caretaker'))
  with check (public.current_user_role() in ('admin', 'caretaker'));

  drop policy if exists "Authenticated users read feeding logs" on public.feeding_logs;
  create policy "Authenticated users read feeding logs"
  on public.feeding_logs for select
  to authenticated
  using (true);

  drop policy if exists "Authenticated users insert feeding logs" on public.feeding_logs;
  create policy "Authenticated users insert feeding logs"
  on public.feeding_logs for insert
  to authenticated
  with check (public.current_user_role() in ('admin', 'caretaker'));

  drop policy if exists "Authenticated users read sensor readings" on public.sensor_readings;
  create policy "Authenticated users read sensor readings"
  on public.sensor_readings for select
  to authenticated
  using (true);

  drop policy if exists "Authenticated users insert sensor readings" on public.sensor_readings;
  create policy "Authenticated users insert sensor readings"
  on public.sensor_readings for insert
  to authenticated
  with check (public.current_user_role() in ('admin', 'caretaker'));

  drop policy if exists "Authenticated users read alerts" on public.alerts;
  create policy "Authenticated users read alerts"
  on public.alerts for select
  to authenticated
  using (true);

  drop policy if exists "Authenticated users manage alerts" on public.alerts;
  create policy "Authenticated users manage alerts"
  on public.alerts for all
  to authenticated
  using (public.current_user_role() in ('admin', 'caretaker'))
  with check (public.current_user_role() in ('admin', 'caretaker'));

  drop policy if exists "Authenticated users read power statuses" on public.power_statuses;
  create policy "Authenticated users read power statuses"
  on public.power_statuses for select
  to authenticated
  using (true);

  drop policy if exists "Authenticated users insert power statuses" on public.power_statuses;
  create policy "Authenticated users insert power statuses"
  on public.power_statuses for insert
  to authenticated
  with check (public.current_user_role() in ('admin', 'caretaker'));

  drop policy if exists "Authenticated users read daily consumption" on public.daily_consumption;
  create policy "Authenticated users read daily consumption"
  on public.daily_consumption for select
  to authenticated
  using (true);

  drop policy if exists "Authenticated users manage daily consumption" on public.daily_consumption;
  create policy "Authenticated users manage daily consumption"
  on public.daily_consumption for all
  to authenticated
  using (public.current_user_role() in ('admin', 'caretaker'))
  with check (public.current_user_role() in ('admin', 'caretaker'));

  -- Optional seed data moved to supabase/seed.sql.
