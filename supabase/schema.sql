  -- FeedSmart database schema for Supabase.
  -- Run this in Supabase SQL Editor after setting up your project.

  create schema if not exists extensions;
  create extension if not exists pgcrypto with schema extensions;

  do $$ begin
    create type public.user_role as enum ('admin', 'caretaker');
  exception when duplicate_object then null;
  end $$;

  do $$ begin
    create type public.pig_stage as enum ('starter', 'grower', 'finisher', 'lactating');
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
    create type public.health_reminder_status as enum ('upcoming', 'completed', 'skipped');
  exception when duplicate_object then null;
  end $$;

  do $$ begin
    create type public.power_source as enum ('solar', 'battery', 'grid');
  exception when duplicate_object then null;
  end $$;

  drop function if exists public.current_user_permissions();
  drop table if exists public.role_permissions;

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
    feeder_id text unique,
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
    archive_reason text check (archive_reason in ('sold', 'slaughtered', 'died', 'other')),
    archived_at date,
    archive_notes text not null default '',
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

  create table if not exists public.feed_commands (
    id bigserial primary key,
    device_id text not null,
    cage_id text references public.cages(id) on delete set null,
    feeder_id text,
    action text not null default 'feed',
    status text not null default 'pending',
    grams integer not null default 0 check (grams >= 0),
    duration_seconds numeric(8, 2) not null default 5 check (duration_seconds >= 0),
    created_at timestamptz not null default now(),
    handled_at timestamptz,
    updated_at timestamptz not null default now(),
    constraint feed_commands_action_check check (action in ('feed')),
    constraint feed_commands_status_check check (status in ('pending', 'processing', 'done', 'failed'))
  );

  alter table public.feed_commands
    add column if not exists cage_id text references public.cages(id) on delete set null,
    add column if not exists feeder_id text,
    add column if not exists action text not null default 'feed' check (action in ('feed')),
    add column if not exists status text not null default 'pending' check (status in ('pending', 'processing', 'done', 'failed')),
    add column if not exists grams integer not null default 0 check (grams >= 0),
    add column if not exists duration_seconds numeric(8, 2) not null default 5 check (duration_seconds >= 0),
    add column if not exists created_at timestamptz not null default now(),
    add column if not exists handled_at timestamptz,
    add column if not exists updated_at timestamptz not null default now();

  create or replace function public.set_feed_command_context()
  returns trigger
  language plpgsql
  security definer
  set search_path = public
  as $$
  begin
    if new.cage_id is null and new.feeder_id is not null then
      select id
        into new.cage_id
        from public.cages
        where feeder_id = new.feeder_id
        limit 1;
    end if;

    if new.feeder_id is null and new.cage_id is not null then
      select feeder_id
        into new.feeder_id
        from public.cages
        where id = new.cage_id
        limit 1;
    end if;

    if new.cage_id is null and new.feeder_id is null then
      select id, feeder_id
        into new.cage_id, new.feeder_id
        from public.cages
        where feeder_id is not null
        order by id
        limit 1;
    end if;

    return new;
  end;
  $$;

  drop trigger if exists feed_commands_set_context on public.feed_commands;
  create trigger feed_commands_set_context
  before insert on public.feed_commands
  for each row execute function public.set_feed_command_context();

  create table if not exists public.rfid_scans (
    id uuid primary key default gen_random_uuid(),
    device_id text not null,
    uid text not null check (length(trim(uid)) > 0),
    scanned_at timestamptz not null default now(),
    created_at timestamptz not null default now()
  );

  create table if not exists public.sensor_current (
    device_id text primary key,
    ambient_c numeric(5, 2) not null default 0,
    object_c numeric(5, 2) not null default 0,
    feed_weight_kg numeric(8, 2) not null default 0 check (feed_weight_kg >= 0),
    water_level numeric(5, 2) check (water_level between 0 and 100),
    air_quality_ppm numeric(8, 2) not null default 0 check (air_quality_ppm >= 0),
    mq135_voltage numeric(6, 3) not null default 0 check (mq135_voltage >= 0),
    updated_at timestamptz not null default now()
  );

  alter table public.sensor_current
    add column if not exists water_level numeric(5, 2) check (water_level between 0 and 100),
    add column if not exists air_quality_ppm numeric(8, 2) not null default 0,
    add column if not exists mq135_voltage numeric(6, 3) not null default 0;

  create table if not exists public.sensor_readings (
    id uuid primary key default gen_random_uuid(),
    device_id text,
    cage_id text references public.cages(id) on delete set null,
    feed_level numeric(5, 2) not null default 0 check (feed_level between 0 and 100),
    water_level numeric(5, 2) not null default 0 check (water_level between 0 and 100),
    temperature numeric(5, 2) not null default 0,
    humidity numeric(5, 2) not null default 0 check (humidity between 0 and 100),
    air_quality_ppm numeric(8, 2) not null default 0 check (air_quality_ppm >= 0),
    ambient_c numeric(5, 2),
    object_c numeric(5, 2),
    feed_weight_kg numeric(8, 2) check (feed_weight_kg is null or feed_weight_kg >= 0),
    mq135_voltage numeric(6, 3) check (mq135_voltage is null or mq135_voltage >= 0),
    timestamp timestamptz not null default now(),
    created_at timestamptz not null default now()
  );

  alter table public.sensor_readings
    add column if not exists device_id text,
    add column if not exists ambient_c numeric(5, 2),
    add column if not exists object_c numeric(5, 2),
    add column if not exists feed_weight_kg numeric(8, 2),
    add column if not exists mq135_voltage numeric(6, 3),
    add column if not exists created_at timestamptz not null default now();

  alter table public.sensor_readings
    alter column feed_level set default 0,
    alter column water_level set default 0,
    alter column temperature set default 0,
    alter column humidity set default 0,
    alter column air_quality_ppm set default 0;

  alter table public.cages
    add column if not exists feeder_id text unique;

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

  create table if not exists public.daily_consumption (
    date date primary key,
    feed_grams integer not null default 0 check (feed_grams >= 0),
    water_ml integer not null default 0 check (water_ml >= 0),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now()
  );

  create table if not exists public.audit_logs (
    id uuid primary key default gen_random_uuid(),
    actor_id uuid references public.profiles(id) on delete set null,
    actor_username text,
    actor_role public.user_role,
    action text not null,
    entity_type text not null,
    entity_id text,
    entity_name text,
    details jsonb not null default '{}'::jsonb,
    created_at timestamptz not null default now()
  );

  create table if not exists public.task_handover_logs (
    id uuid primary key default gen_random_uuid(),
    note text not null check (length(trim(note)) > 0),
    cage_id text references public.cages(id) on delete set null,
    pig_rfid text references public.pigs(rfid) on delete set null,
    created_by uuid references public.profiles(id) on delete set null default auth.uid(),
    created_by_username text,
    created_by_role public.user_role,
    created_at timestamptz not null default now()
  );

  -- Reference catalog of the panel-provided guide "Para sa Palakihing Baboy".
  -- title/dosage/instructions are the EXACT panel text (Tagalog). Rows with
  -- NULL age_min/age_max (hg_04, hg_11) had no clear age in the panel image;
  -- they are conditional instructions flagged for verification.
  create table if not exists public.health_guides (
    id text primary key,
    title text not null check (length(trim(title)) > 0),
    action text,  -- reserved for a future short action key; always NULL in v1
    age_min integer,
    age_max integer,
    weight_min numeric(8, 2),
    weight_max numeric(8, 2),
    dosage text not null default '',
    instructions text not null default '',
    notes text not null default '',
    source text not null default 'Panel-provided pig health guide',
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    constraint health_guides_age_range_check
      check (age_min is null or age_max is null or age_min <= age_max),
    constraint health_guides_weight_range_check
      check (weight_min is null or weight_max is null or weight_min <= weight_max)
  );

  -- A reminder targets EITHER one pig (pigs.rfid) OR one group (cages.id),
  -- never both, and references one guide item.
  create table if not exists public.health_reminders (
    id text primary key,
    pig_rfid text references public.pigs(rfid) on delete cascade,
    cage_id text references public.cages(id) on delete cascade,
    health_guide_id text references public.health_guides(id) on delete set null,
    reminder_date date not null,
    status public.health_reminder_status not null default 'upcoming',
    notes text not null default '',
    completed_at timestamptz,
    created_by uuid references public.profiles(id) on delete set null default auth.uid(),
    created_at timestamptz not null default now(),
    updated_at timestamptz not null default now(),
    constraint health_reminders_target_check
      check ((pig_rfid is null) <> (cage_id is null))
  );

  create index if not exists audit_logs_created_at_idx
    on public.audit_logs (created_at desc);

  create index if not exists audit_logs_actor_id_idx
    on public.audit_logs (actor_id);

  create index if not exists task_handover_logs_created_at_idx
    on public.task_handover_logs (created_at desc);

  create index if not exists task_handover_logs_created_by_idx
    on public.task_handover_logs (created_by);

  create index if not exists task_handover_logs_cage_id_idx
    on public.task_handover_logs (cage_id);

  create index if not exists health_reminders_status_date_idx
    on public.health_reminders (status, reminder_date);

  create index if not exists health_reminders_pig_rfid_idx
    on public.health_reminders (pig_rfid);

  create index if not exists health_reminders_cage_id_idx
    on public.health_reminders (cage_id);

  create index if not exists health_reminders_guide_id_idx
    on public.health_reminders (health_guide_id);

  create index if not exists health_reminders_created_by_idx
    on public.health_reminders (created_by);

  create index if not exists rfid_scans_device_scanned_at_idx
    on public.rfid_scans (device_id, scanned_at desc);

  create index if not exists devices_last_seen_at_idx
    on public.devices (last_seen_at desc);

  create index if not exists cages_feeder_id_idx
    on public.cages (feeder_id);

  update public.feed_commands fc
    set cage_id = c.id
    from public.cages c
    where fc.cage_id is null
      and fc.feeder_id is not null
      and c.feeder_id = fc.feeder_id;

  create or replace function public.set_task_handover_author()
  returns trigger
  language plpgsql
  security definer
  set search_path = public
  as $$
  declare
    v_actor public.profiles%rowtype;
  begin
    if new.created_by is null then
      new.created_by := auth.uid();
    end if;

    select *
      into v_actor
      from public.profiles
      where id = new.created_by;

    new.created_by_username := coalesce(new.created_by_username, v_actor.username);
    new.created_by_role := coalesce(new.created_by_role, v_actor.role);

    return new;
  end;
  $$;

  create or replace function public.audit_table_change()
  returns trigger
  language plpgsql
  security definer
  set search_path = public
  as $$
  declare
    v_actor public.profiles%rowtype;
    v_action text;
    v_entity_type text := tg_argv[0];
    v_entity_id text;
    v_entity_name text;
    v_details jsonb := '{}'::jsonb;
  begin
    if auth.uid() is null then
      return coalesce(new, old);
    end if;

    select *
      into v_actor
      from public.profiles
      where id = auth.uid();

    if tg_op = 'INSERT' then
      v_action := 'create_' || v_entity_type;
    elsif tg_op = 'DELETE' then
      v_action := 'delete_' || v_entity_type;
    else
      v_action := 'update_' || v_entity_type;
    end if;

    if v_entity_type = 'pig' then
      v_entity_id := coalesce(new.rfid, old.rfid);
      v_entity_name := coalesce(new.name, old.name);
      v_details := jsonb_build_object(
        'cage_id', coalesce(new.cage_id, old.cage_id),
        'stage', coalesce(new.stage, old.stage)
      );
    elsif v_entity_type = 'feeding_schedule' then
      v_entity_id := coalesce(new.id, old.id);
      v_entity_name := coalesce(new.name, old.name);
      if tg_op = 'UPDATE' and new.enabled is distinct from old.enabled then
        v_action := case when new.enabled then 'enable_schedule' else 'disable_schedule' end;
      end if;
      v_details := jsonb_build_object(
        'hour', coalesce(new.hour, old.hour),
        'minute', coalesce(new.minute, old.minute),
        'grams', coalesce(new.grams, old.grams),
        'cage_id', coalesce(new.cage_id, old.cage_id),
        'enabled', coalesce(new.enabled, old.enabled)
      );
    elsif v_entity_type = 'feeding_log' then
      v_entity_id := coalesce(new.id, old.id);
      v_entity_name := coalesce(new.schedule_name, old.schedule_name);
      v_action := 'trigger_feeding';
      v_details := jsonb_build_object(
        'cage_id', new.cage_id,
        'trigger', new.trigger,
        'grams', new.grams,
        'status', new.status
      );
    elsif v_entity_type = 'feed_command' then
      v_entity_id := coalesce(new.id::text, old.id::text);
      v_entity_name := coalesce(new.device_id, old.device_id);
      v_action := 'trigger_feeding';
      v_details := jsonb_build_object(
        'device_id', new.device_id,
        'cage_id', new.cage_id,
        'feeder_id', new.feeder_id,
        'grams', new.grams,
        'duration_seconds', new.duration_seconds,
        'status', new.status
      );
    elsif v_entity_type = 'alert' then
      if tg_op <> 'UPDATE' or new.acknowledged is not true or old.acknowledged is true then
        return new;
      end if;
      v_entity_id := new.id::text;
      v_entity_name := new.message;
      v_action := 'acknowledge_alert';
      v_details := jsonb_build_object('type', new.type, 'severity', new.severity);
    elsif v_entity_type = 'user' then
      if tg_op <> 'UPDATE' or new.is_active is not false or old.is_active is false then
        return new;
      end if;
      v_entity_id := new.id::text;
      v_entity_name := new.username;
      v_action := 'disable_account';
      v_details := jsonb_build_object('role', new.role);
    end if;

    insert into public.audit_logs (
      actor_id,
      actor_username,
      actor_role,
      action,
      entity_type,
      entity_id,
      entity_name,
      details
    )
    values (
      auth.uid(),
      v_actor.username,
      v_actor.role,
      v_action,
      v_entity_type,
      v_entity_id,
      v_entity_name,
      v_details
    );

    return coalesce(new, old);
  end;
  $$;

  drop trigger if exists task_handover_logs_set_author on public.task_handover_logs;
  create trigger task_handover_logs_set_author
  before insert on public.task_handover_logs
  for each row execute function public.set_task_handover_author();

  drop trigger if exists pigs_audit_changes on public.pigs;
  create trigger pigs_audit_changes
  after insert or update or delete on public.pigs
  for each row execute function public.audit_table_change('pig');

  drop trigger if exists feeding_schedules_audit_changes on public.feeding_schedules;
  create trigger feeding_schedules_audit_changes
  after insert or update or delete on public.feeding_schedules
  for each row execute function public.audit_table_change('feeding_schedule');

  drop trigger if exists feeding_logs_audit_changes on public.feeding_logs;
  create trigger feeding_logs_audit_changes
  after insert on public.feeding_logs
  for each row execute function public.audit_table_change('feeding_log');

  drop trigger if exists feed_commands_audit_changes on public.feed_commands;
  create trigger feed_commands_audit_changes
  after insert on public.feed_commands
  for each row execute function public.audit_table_change('feed_command');

  drop trigger if exists alerts_audit_acknowledgement on public.alerts;
  create trigger alerts_audit_acknowledgement
  after update on public.alerts
  for each row execute function public.audit_table_change('alert');

  drop trigger if exists profiles_audit_disable on public.profiles;
  create trigger profiles_audit_disable
  after update on public.profiles
  for each row execute function public.audit_table_change('user');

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

  drop trigger if exists feed_commands_set_updated_at on public.feed_commands;
  create trigger feed_commands_set_updated_at
  before update on public.feed_commands
  for each row execute function public.set_updated_at();

  drop trigger if exists devices_set_updated_at on public.devices;
  create trigger devices_set_updated_at
  before update on public.devices
  for each row execute function public.set_updated_at();

  drop trigger if exists daily_consumption_set_updated_at on public.daily_consumption;
  create trigger daily_consumption_set_updated_at
  before update on public.daily_consumption
  for each row execute function public.set_updated_at();

  drop trigger if exists health_guides_set_updated_at on public.health_guides;
  create trigger health_guides_set_updated_at
  before update on public.health_guides
  for each row execute function public.set_updated_at();

  drop trigger if exists health_reminders_set_updated_at on public.health_reminders;
  create trigger health_reminders_set_updated_at
  before update on public.health_reminders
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

  create or replace function public.write_audit_log(
    p_action text,
    p_entity_type text,
    p_entity_id text default null,
    p_entity_name text default null,
    p_details jsonb default '{}'::jsonb
  )
  returns uuid
  language plpgsql
  security definer
  set search_path = public
  as $$
  declare
    v_actor public.profiles%rowtype;
    v_log_id uuid;
  begin
    if auth.uid() is null then
      raise exception 'Authentication required';
    end if;

    if nullif(trim(p_action), '') is null then
      raise exception 'Audit action is required';
    end if;

    if nullif(trim(p_entity_type), '') is null then
      raise exception 'Audit entity type is required';
    end if;

    select *
      into v_actor
      from public.profiles
      where id = auth.uid();

    insert into public.audit_logs (
      actor_id,
      actor_username,
      actor_role,
      action,
      entity_type,
      entity_id,
      entity_name,
      details
    )
    values (
      auth.uid(),
      v_actor.username,
      v_actor.role,
      lower(trim(p_action)),
      lower(trim(p_entity_type)),
      nullif(trim(p_entity_id), ''),
      nullif(trim(p_entity_name), ''),
      coalesce(p_details, '{}'::jsonb)
    )
    returning id into v_log_id;

    return v_log_id;
  end;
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

    perform public.write_audit_log(
      'create_caretaker',
      'user',
      v_new_user_id::text,
      v_username,
      jsonb_build_object('role', 'caretaker')
    );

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
    v_target_username text;
  begin
    v_caller_role := public.current_user_role();
    if v_caller_role is distinct from 'admin'::public.user_role then
      raise exception 'Only admins can disable accounts';
    end if;

    select username
      into v_target_username
      from public.profiles
      where id = p_user_id
        and role <> 'admin';

    update public.profiles
      set is_active = false
      where id = p_user_id
        and role <> 'admin';

    if v_target_username is not null then
      update auth.users
        set banned_until = now() + interval '100 years'
        where id = p_user_id;

      perform public.write_audit_log(
        'disable_account',
        'user',
        p_user_id::text,
        v_target_username,
        '{}'::jsonb
      );
    end if;
  end;
  $$;

  create or replace function public.admin_update_account(
    p_user_id uuid,
    p_username text,
    p_role public.user_role,
    p_is_active boolean,
    p_password text default null
  )
  returns void
  language plpgsql
  security definer
  set search_path = public, auth, extensions
  as $$
  declare
    v_caller_role public.user_role;
    v_username text;
    v_email text;
    v_old_profile public.profiles%rowtype;
    v_active_admin_count integer;
    v_pgcrypto_schema text;
    v_encrypted_password text;
  begin
    v_caller_role := public.current_user_role();
    if v_caller_role is distinct from 'admin'::public.user_role then
      raise exception 'Only admins can update accounts';
    end if;

    select *
      into v_old_profile
      from public.profiles
      where id = p_user_id;

    if v_old_profile.id is null then
      raise exception 'Account was not found';
    end if;

    v_username := lower(trim(p_username));
    if v_username = '' then
      raise exception 'Username is required';
    end if;

    if p_password is not null and length(p_password) < 6 then
      raise exception 'Password must be at least 6 characters';
    end if;

    if exists (
      select 1
      from public.profiles
      where username = v_username
        and id <> p_user_id
    ) then
      raise exception 'An account with this username already exists';
    end if;

    if v_old_profile.role = 'admin'::public.user_role
      and (p_role <> 'admin'::public.user_role or p_is_active is not true) then
      select count(*)
        into v_active_admin_count
        from public.profiles
        where role = 'admin'::public.user_role
          and is_active
          and id <> p_user_id;

      if v_active_admin_count = 0 then
        raise exception 'At least one active admin account is required';
      end if;
    end if;

    v_email := case
      when position('@' in v_username) > 0 then v_username
      else v_username || '@feedsmart.local'
    end;

    if p_password is not null then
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
    end if;

    update public.profiles
      set username = v_username,
          role = p_role,
          is_active = p_is_active
      where id = p_user_id;

    update auth.users
      set email = v_email,
          raw_user_meta_data = coalesce(raw_user_meta_data, '{}'::jsonb) ||
            jsonb_build_object('username', v_username, 'role', p_role::text),
          encrypted_password = coalesce(v_encrypted_password, encrypted_password),
          banned_until = case
            when p_is_active then null
            else now() + interval '100 years'
          end,
          updated_at = now()
      where id = p_user_id;

    perform public.write_audit_log(
      'update_account',
      'user',
      p_user_id::text,
      v_username,
      jsonb_build_object(
        'old_username', v_old_profile.username,
        'old_role', v_old_profile.role,
        'old_is_active', v_old_profile.is_active,
        'new_role', p_role,
        'new_is_active', p_is_active,
        'password_changed', p_password is not null
      )
    );
  end;
  $$;

  grant execute on function public.write_audit_log(text, text, text, text, jsonb) to authenticated;
  grant execute on function public.admin_create_caretaker(text, text) to authenticated;
  grant execute on function public.admin_disable_account(uuid) to authenticated;
  grant execute on function public.admin_update_account(uuid, text, public.user_role, boolean, text) to authenticated;

  alter table public.profiles enable row level security;
  alter table public.cages enable row level security;
  alter table public.pigs enable row level security;
  alter table public.feeding_schedules enable row level security;
  alter table public.feeding_logs enable row level security;
  alter table public.feed_commands enable row level security;
  alter table public.rfid_scans enable row level security;
  alter table public.sensor_current enable row level security;
  alter table public.sensor_readings enable row level security;
  alter table public.alerts enable row level security;
  alter table public.power_statuses enable row level security;
  alter table public.devices enable row level security;
  alter table public.daily_consumption enable row level security;
  alter table public.audit_logs enable row level security;
  alter table public.task_handover_logs enable row level security;
  alter table public.health_guides enable row level security;
  alter table public.health_reminders enable row level security;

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

  drop policy if exists "Authenticated users read pigs" on public.pigs;
  create policy "Authenticated users read pigs"
  on public.pigs for select
  to authenticated
  using (true);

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

  drop policy if exists "Authenticated users insert feed commands" on public.feed_commands;
  create policy "Authenticated users insert feed commands"
  on public.feed_commands for insert
  to authenticated
  with check (public.current_user_role() in ('admin', 'caretaker'));

  drop policy if exists "Devices read feed commands" on public.feed_commands;
  create policy "Devices read feed commands"
  on public.feed_commands for select
  to anon
  using (true);

  drop policy if exists "Devices update feed commands" on public.feed_commands;
  create policy "Devices update feed commands"
  on public.feed_commands for update
  to anon
  using (true)
  with check (true);

  drop policy if exists "Authenticated users read RFID scans" on public.rfid_scans;
  create policy "Authenticated users read RFID scans"
  on public.rfid_scans for select
  to authenticated
  using (true);

  drop policy if exists "Devices insert RFID scans" on public.rfid_scans;
  create policy "Devices insert RFID scans"
  on public.rfid_scans for insert
  to anon
  with check (true);

  drop policy if exists "Authenticated users read current sensors" on public.sensor_current;
  create policy "Authenticated users read current sensors"
  on public.sensor_current for select
  to authenticated
  using (true);

  drop policy if exists "Devices upsert current sensors" on public.sensor_current;
  create policy "Devices upsert current sensors"
  on public.sensor_current for all
  to anon
  using (true)
  with check (true);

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

  drop policy if exists "Devices insert sensor readings" on public.sensor_readings;
  create policy "Devices insert sensor readings"
  on public.sensor_readings for insert
  to anon
  with check (true);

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

  drop policy if exists "Admins read all audit logs" on public.audit_logs;
  create policy "Admins read all audit logs"
  on public.audit_logs for select
  to authenticated
  using (public.current_user_role() = 'admin');

  drop policy if exists "Users read own audit logs" on public.audit_logs;
  create policy "Users read own audit logs"
  on public.audit_logs for select
  to authenticated
  using (actor_id = auth.uid());

  drop policy if exists "Authenticated users read handover logs" on public.task_handover_logs;
  create policy "Authenticated users read handover logs"
  on public.task_handover_logs for select
  to authenticated
  using (true);

  drop policy if exists "Authenticated users insert handover logs" on public.task_handover_logs;
  create policy "Authenticated users insert handover logs"
  on public.task_handover_logs for insert
  to authenticated
  with check (public.current_user_role() in ('admin', 'caretaker'));

  drop policy if exists "Authenticated users read health guides" on public.health_guides;
  create policy "Authenticated users read health guides"
  on public.health_guides for select
  to authenticated
  using (true);

  drop policy if exists "Admins manage health guides" on public.health_guides;
  create policy "Admins manage health guides"
  on public.health_guides for all
  to authenticated
  using (public.current_user_role() = 'admin')
  with check (public.current_user_role() = 'admin');

  drop policy if exists "Authenticated users read health reminders" on public.health_reminders;
  create policy "Authenticated users read health reminders"
  on public.health_reminders for select
  to authenticated
  using (true);

  drop policy if exists "Authenticated users manage health reminders" on public.health_reminders;
  create policy "Authenticated users manage health reminders"
  on public.health_reminders for all
  to authenticated
  using (public.current_user_role() in ('admin', 'caretaker'))
  with check (public.current_user_role() in ('admin', 'caretaker'));

  -- Required reference data: panel-provided guide catalog (EXACT panel text).
  -- Kept in schema.sql (not seed.sql) because the guide is required for the
  -- Health Guide feature to work, not optional demo data.
  insert into public.health_guides (
    id, title, age_min, age_max, dosage, instructions, notes
  ) values
    ('hg_01', 'Purgahin ng LATIGO-1000 upang maalis ang mga bulate na nagpapabagal sa paglaki',
     35, 35, '1 sachet bawat 10 biik', 'Ihalo sa tamang dami ng tubig o pakain', ''),
    ('hg_02', 'VETRACIN GOLD pulse medication upang maiwasan ang pagkakaroon ng pneumonia',
     36, 42, '2 kutsarita kada galon ng tubig at ipainom', '', ''),
    ('hg_03', 'Bakunahan laban sa Hog Cholera (Booster Shot) — Gumamit ng COGLAPEST',
     42, 42, '2 mL kada ulo', '', ''),
    ('hg_04', 'Turukan ng BACTERID kapag may sintomas ng matinding pagtatae',
     null, null, '1 mL kada 20 kg na timbang', '',
     'Age/weight window not clear in the panel image — for verification; follow veterinarian advice'),
    ('hg_05', 'Turukan ng BEXAN SP upang makatulong sa mabilis na paglaki',
     60, 60, '3 mL kada ulo', '', ''),
    ('hg_06', 'Turukan ng SUSTALIN LA kapag may sintomas ng matinding pneumonia',
     60, 60, '1 mL kada 10 kg na timbang', '', ''),
    ('hg_07', 'VETRACIN GOLD pulse medication upang maiwasan ang pneumonia',
     66, 72, '2 kutsarita kada galon ng tubig at ipainom', '', ''),
    ('hg_08', 'Purgahin ng LATIGO-1000 upang maalis ang mga bulate na nagpapabagal sa paglaki',
     66, 72, '1 sachet kada 3 grower', 'Ihalo sa tamang dami ng tubig o pakain', ''),
    ('hg_09', 'VETRACIN GOLD pulse medication upang maiwasan ang pneumonia',
     96, 102, '2 kutsarita kada galon ng tubig at ipainom', '', ''),
    ('hg_10', 'VETRACIN GOLD pulse medication upang maiwasan ang pneumonia',
     115, 120, '2 kutsarita kada galon ng tubig at ipainom', '', ''),
    ('hg_11', 'Bigyan ng VETRACIN ULTIMA kung may malalang impeksyon at komplikasyon dulot ng pneumonia',
     null, null, 'Maghalo ng isang sachet sa 1 galon ng inuming tubig at ipainom sa loob ng 5–7 araw', '',
     'No age given — conditional/additional instruction; follow veterinarian advice'),
    ('hg_12', 'Pulbuhan ng MISTRAL ang buong katawan ng bagong silang na biik upang mabilis matuyo',
     0, 0, '1 pouch bawat 10 biik', 'Ilagay sa malinis at tuyong palanggana', ''),
    ('hg_13', 'Linisin ang biik, pasusuhin ng colostrum, putulan ng ngipin, pusod at buntot; bigyan ng APRALYTE upang maiwasan ang pagtatae sa mga bagong silang na biik',
     1, 3, 'Maghalo ng 2 kutsarang APRALYTE sa 40 mL na tubig; ipainom ang 1 mL bawat biik o 1 mL kada kg na timbang kung malala ang pagtatae', '', ''),
    ('hg_14', 'Turukan ng JECTRAN PREMIUM with ZINC ang mga biik upang maiwasan ang anemia, pagkabansot at tumibay ang resistensya',
     3, 3, '1 mL bawat biik', 'Intramuscular injection', ''),
    ('hg_15', 'Turukan ng BEXAN SP upang makatulong sa mabilis na paglaki ng mga biik',
     10, 10, '1 mL bawat biik', 'Intramuscular injection', ''),
    ('hg_16', 'Maghalo ng VETRACIN PREMIUM sa tubig upang mapalakas ang resistensya ng mga biik at makaiwas sa sakit; kapunin ang mga biik',
     10, 14, '2 kutsarita kada galon ng tubig at ipainom', '', ''),
    ('hg_17', 'Mag-booster shot ng JECTRAN PREMIUM with ZINC upang maiwasan ang anemia at tumibay ang resistensya',
     14, 14, '1 mL bawat biik', 'Intramuscular injection', ''),
    ('hg_18', 'Bakunahan ng COGLAPEST ang mga biik upang magkaroon ng proteksyon laban sa Hog Cholera',
     21, 21, '2 mL bawat biik', '', ''),
    ('hg_19', 'Maghalo ng DIGESTIAIDE 4X sa tubig upang mabawasan ang stress sa pagwawalay; kailangan ng mga biik ang probiotics, acidifiers, electrolytes at enzymes',
     23, 33, '2 kutsarita kada galon ng tubig at ipainom', '', ''),
    ('hg_20', 'Mag-booster shot ng BEXAN SP upang maihanda sa pagwawalay',
     25, 25, '1 mL bawat biik', 'Intramuscular injection', ''),
    ('hg_21', 'DUMALAGA / JR. BOAR: Bakunahan ng COGLAPEST, proteksyon kontra Hog Cholera; bigyan din ng bakuna laban sa mga sakit na umiiral sa lugar (Parvo-Lepto, Pseudorabies, etc.)',
     null, null, '2 mL kada ulo', '', 'Timing: 6 - 7.5 na buwan'),
    ('hg_22', 'DUMALAGA / JR. BOAR: Purgahin ng Latigo-1000 upang maalis ang bulate o turukan ng GenVet IVERMEC kung may problema sa galis',
     null, null, '1 sachet kada ulo, ihalo sa tubig o pakain; 1 mL kada 33 kg na timbang', '', 'Timing: 7.5 na buwan'),
    ('hg_23', 'SENIOR BOAR: Bakunahan ng COGLAPEST, proteksyon kontra Hog Cholera; bigyan din ng bakuna laban sa mga sakit na talamak sa lugar',
     null, null, '2 mL kada ulo', '', 'Timing: kada 6 na buwan'),
    ('hg_24', 'SENIOR BOAR: Purgahin ng Latigo-1000 upang maalis ang bulate o turukan ng GenVet IVERMEC kung may problema sa galis',
     null, null, '1 sachet kada ulo, ihalo sa tubig o pakain; 1 mL kada 33 kg na timbang', '', 'Timing: kada 4 na buwan'),
    ('hg_25', 'SENIOR BOAR: Turukan ng BEXAN SP upang mapanatili ang sigla ng katawan',
     null, null, '5 mL kada ulo', '', 'Timing: kada buwan'),
    ('hg_26', 'INAHIN: Turukan ng BEXAN SP upang madaling mabuntis ang inahin',
     null, null, '5 mL kada ulo', '', 'Timing: bago pakastahan'),
    ('hg_27', 'INAHIN: Purgahin ang inahin ng LATIGO-1000 upang maalis ang mga bulate',
     null, null, '1 sachet kada ulo, ihalo sa tubig o pakain', '', 'Timing: bago pakastahan at bago manganak'),
    ('hg_28', 'INAHIN: Turukan ng GenVet OXYN kung nahihirapan ang inahing manganak at tulong upang lumakas ang gatas; turukan ng Pen-Strep upang maiwasan ang mga komplikasyon pagkatapos manganak',
     null, null, '2 mL kada ulo', '', 'Timing: habang nanganganak'),
    ('hg_29', 'INAHIN: Turukan ng BEXAN SP upang madaling manumbalik ang masiglang pangangatawan ng inahin',
     null, null, '5 mL kada ulo', '', 'Timing: araw ng panganganak'),
    ('hg_30', 'INAHIN: Bakunahan ng COGLAPEST, proteksyon kontra Hog Cholera; turukan ng BEXAN SP upang madaling mabuntis ang inahin',
     null, null, 'COGLAPEST: 2 mL kada ulo; BEXAN SP: 5 mL kada ulo', '', 'Timing: ika-21 na araw ng pagpapasuso'),
    ('hg_31', 'INAHIN: Purgahin ng Latigo-1000 upang maalis ang bulate o turukan ng GenVet IVERMEC kung may problema sa galis',
     null, null, '1 sachet kada ulo, ihalo sa tubig o pakain; 1 mL kada 33 kg na timbang', '', 'Timing: araw ng walay')
  on conflict (id) do update set
    title = excluded.title,
    age_min = excluded.age_min,
    age_max = excluded.age_max,
    dosage = excluded.dosage,
    instructions = excluded.instructions,
    notes = excluded.notes,
    updated_at = now();

  -- Optional seed data moved to supabase/seed.sql.
