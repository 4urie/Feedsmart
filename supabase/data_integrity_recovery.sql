-- Apply once to an existing FeedSmart database; safe to re-run.
-- Preserve device event time separately from the authoritative database receipt time.
begin;

create table if not exists public.metric_history (
  id bigint generated always as identity primary key,
  source_table text not null,
  source_key text not null,
  operation text not null check (operation in ('insert', 'update', 'delete', 'baseline')),
  device_id text,
  source_time timestamptz,
  recorded_at timestamptz not null default clock_timestamp(),
  clock_warning boolean not null,
  payload jsonb not null check (jsonb_typeof(payload) = 'object')
);
create index if not exists metric_history_recorded_idx
  on public.metric_history (recorded_at desc, id desc);
create index if not exists metric_history_source_idx
  on public.metric_history (source_table, source_key, recorded_at desc);
create unique index if not exists metric_history_baseline_idx
  on public.metric_history (source_table, source_key) where operation = 'baseline';

alter table public.metric_history enable row level security;
revoke all on public.metric_history from anon, authenticated;
grant select on public.metric_history to authenticated;
drop policy if exists "Active users read metric history" on public.metric_history;
create policy "Active users read metric history" on public.metric_history
  for select to authenticated using (
    exists (select 1 from public.profiles where id = auth.uid() and is_active)
  );

create or replace function public.metric_source_time(row_data jsonb)
returns timestamptz language sql stable set search_path = '' as $$
  select coalesce(row_data->>'timestamp', row_data->>'scanned_at',
    row_data->>'handled_at', row_data->>'last_seen_at', row_data->>'updated_at', row_data->>'created_at')::timestamptz;
$$;
revoke all on function public.metric_source_time(jsonb) from public;

create or replace function public.capture_metric_history()
returns trigger language plpgsql security definer set search_path = '' as $$
declare
  row_data jsonb;
  event_time timestamptz;
  received_time timestamptz := clock_timestamp();
begin
  if tg_op = 'UPDATE' and to_jsonb(new) = to_jsonb(old) then return new; end if;
  if tg_op = 'UPDATE' and tg_table_name = 'devices'
    and (to_jsonb(new) - array['last_seen_at', 'updated_at']) =
        (to_jsonb(old) - array['last_seen_at', 'updated_at']) then return new; end if;
  if tg_op = 'DELETE' then row_data := to_jsonb(old);
  else row_data := to_jsonb(new); end if;
  event_time := public.metric_source_time(row_data);
  insert into public.metric_history (
    source_table, source_key, operation, device_id, source_time,
    recorded_at, clock_warning, payload
  ) values (
    tg_table_name, row_data->>tg_argv[0], lower(tg_op), row_data->>'device_id', event_time,
    received_time, event_time is null or not isfinite(event_time)
      or event_time > received_time + interval '5 minutes'
      or event_time < timestamptz '2000-01-01 00:00:00+00', row_data
  );
  if tg_op = 'DELETE' then return old; else return new; end if;
end;
$$;
revoke all on function public.capture_metric_history() from public;

create or replace function public.protect_metric_history()
returns trigger language plpgsql set search_path = '' as $$
begin
  raise exception 'Metric history is append-only; correct the source record instead.';
end;
$$;
revoke all on function public.protect_metric_history() from public;
drop trigger if exists metric_history_immutable on public.metric_history;
create trigger metric_history_immutable before update or delete on public.metric_history
  for each row execute function public.protect_metric_history();

-- Keep every received farm metric, feeding result, RFID event and pig revision.
-- Device metric/state changes are retained; timestamp-only heartbeats are not duplicated.
do $$
declare
  source_name text;
  key_name text;
begin
  for source_name, key_name in
    select * from (values
      ('sensor_current', 'device_id'), ('sensor_readings', 'id'),
      ('power_statuses', 'id'), ('daily_consumption', 'date'),
      ('feeding_logs', 'id'), ('feed_commands', 'id'),
      ('rfid_scans', 'id'), ('pigs', 'rfid'), ('cages', 'id'), ('devices', 'device_id')
    ) as sources(table_name, primary_key)
  loop
    if to_regclass('public.' || source_name) is null then
      raise exception 'Missing FeedSmart table: %. Apply schema.sql first.', source_name;
    end if;
    execute format('drop trigger if exists capture_metric_history on public.%I', source_name);
    execute format('create trigger capture_metric_history after insert or update or delete on public.%I
      for each row execute function public.capture_metric_history(%L)', source_name, key_name);
    -- Existing data is explicitly a baseline, never a fabricated receipt time.
    execute format($sql$
      insert into public.metric_history
        (source_table, source_key, operation, device_id, source_time, clock_warning, payload)
      select %L, row_data->>%L, 'baseline', row_data->>'device_id',
        public.metric_source_time(row_data),
        public.metric_source_time(row_data) is null
          or not isfinite(public.metric_source_time(row_data))
          or public.metric_source_time(row_data) > clock_timestamp() + interval '5 minutes'
          or public.metric_source_time(row_data) < timestamptz '2000-01-01 00:00:00+00', row_data
      from (select to_jsonb(t) as row_data from public.%I t) rows
      on conflict (source_table, source_key) where operation = 'baseline' do nothing
    $sql$, source_name, key_name, source_name);
  end loop;
end $$;

create table if not exists public.backup_runs (
  id text primary key,
  status text not null check (status in ('running', 'completed', 'failed')),
  started_at timestamptz not null default clock_timestamp(),
  completed_at timestamptz,
  expires_at timestamptz,
  artifact_name text,
  archive_sha256 text check (archive_sha256 is null or archive_sha256 ~ '^[0-9a-f]{64}$'),
  archive_bytes bigint check (archive_bytes is null or archive_bytes > 0),
  constraint completed_backup_has_artifact check (
    status <> 'completed' or (completed_at is not null and expires_at is not null
      and artifact_name is not null and archive_sha256 is not null and archive_bytes is not null)
  )
);
alter table public.backup_runs enable row level security;
revoke all on public.backup_runs from anon, authenticated;
grant select on public.backup_runs to authenticated;
drop policy if exists "Admins read backup runs" on public.backup_runs;
create policy "Admins read backup runs" on public.backup_runs for select to authenticated
  using (exists (select 1 from public.profiles
    where id = auth.uid() and is_active and role = 'admin'));
-- Only the database backup operator writes status, never a mobile client.
commit;
