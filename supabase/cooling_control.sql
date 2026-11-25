-- Apply after schema.sql. This migration never enables the pump.
begin;
create schema if not exists cooling_private;
revoke all on schema cooling_private from public, anon, authenticated;
create table if not exists cooling_private.controller (
  device_id text primary key check (device_id = 'esp32_1'),
  token_sha256 text,
  commissioned boolean not null default false
);
revoke all on cooling_private.controller from public, anon, authenticated;
insert into cooling_private.controller(device_id) values ('esp32_1') on conflict do nothing;
alter table cooling_private.controller add column if not exists automatic_enabled boolean not null default false;
alter table cooling_private.controller add column if not exists automatic_revision bigint not null default 0;

create table if not exists public.cooling_status (
  device_id text primary key check (device_id = 'esp32_1'),
  boot_id text,
  report_seq bigint not null default -1,
  state text not null default 'ERROR' check (state in ('OFF','STARTING','RUNNING','STOPPING','ERROR')),
  output_on boolean not null default false,
  hardware_ready boolean not null default false,
  commissioned boolean not null default false,
  reason text not null default 'controller_not_registered',
  ack_id bigint not null default 0,
  reported_at timestamptz
);
alter table public.cooling_status add column if not exists control_mode text not null
  default 'interlocked' check (control_mode in ('interlocked','mosfet_only'));
alter table public.cooling_status add column if not exists automatic_supported boolean not null default false;
alter table public.cooling_status add column if not exists automatic_enabled boolean not null default false;
alter table public.cooling_status add column if not exists automatic_running boolean not null default false;
alter table public.cooling_status add column if not exists runtime_remaining_ms integer
  check (runtime_remaining_ms between 0 and 20000);
alter table public.cooling_status add column if not exists ambient_c double precision;
insert into public.cooling_status(device_id) values ('esp32_1') on conflict do nothing;
create table if not exists public.cooling_commands (
  id bigint generated always as identity primary key,
  request_id uuid not null unique,
  device_id text not null default 'esp32_1' check (device_id = 'esp32_1'),
  boot_id text not null,
  action text not null check (action in ('start','stop')),
  duration_ms integer not null check (duration_ms between 0 and 20000),
  status text not null default 'pending' check (status in ('pending','accepted','completed','rejected','expired','superseded')),
  requested_by uuid not null references auth.users(id),
  created_at timestamptz not null default now(),
  expires_at timestamptz not null,
  acknowledged_at timestamptz,
  result text
);
create index if not exists cooling_commands_device_idx on public.cooling_commands(device_id, id desc);
alter table public.cooling_status enable row level security;
alter table public.cooling_commands enable row level security;
revoke all on public.cooling_status, public.cooling_commands from public, anon, authenticated;
revoke all on sequence public.cooling_commands_id_seq from public, anon, authenticated;
grant select on public.cooling_status, public.cooling_commands to authenticated;
drop policy if exists cooling_status_read on public.cooling_status;
create policy cooling_status_read on public.cooling_status for select to authenticated
  using (exists (select 1 from public.profiles where id=auth.uid() and is_active and role in ('admin','caretaker')));
drop policy if exists cooling_commands_read on public.cooling_commands;
create policy cooling_commands_read on public.cooling_commands for select to authenticated
  using (exists (select 1 from public.profiles where id=auth.uid() and is_active and role in ('admin','caretaker')));

create or replace function public.request_cooling(p_action text, p_request_id uuid, p_duration_ms integer default 5000, p_expected_ack_id bigint default 0)
returns bigint language plpgsql security definer set search_path = '' as $$
declare s public.cooling_status%rowtype; existing public.cooling_commands%rowtype; new_id bigint;
begin
  if not exists (select 1 from public.profiles where id=auth.uid() and is_active and role in ('admin','caretaker')) then
    raise exception 'An active operator account is required';
  end if;
  if p_action is null or p_action not in ('start','stop') or p_request_id is null or
     p_duration_ms is null or p_duration_ms < 1 or p_duration_ms > 20000 then
    raise exception 'Invalid cooling request';
  end if;
  perform pg_advisory_xact_lock(130013);
  select * into existing from public.cooling_commands where request_id=p_request_id;
  if found then
    if existing.requested_by <> auth.uid() or existing.action <> p_action or
       existing.duration_ms <> (case when p_action='stop' then 0 else p_duration_ms end) then
      raise exception 'Request ID already used';
    end if;
    return existing.id; -- Retries never create a second physical run.
  end if;
  select * into s from public.cooling_status where device_id='esp32_1' for update;
  if s.boot_id is null then raise exception 'Cooling controller has not registered'; end if;
  update public.cooling_commands set status='expired', result='command_expired'
    where status='pending' and expires_at <= now();
  if p_action='start' then
    if (select automatic_enabled from cooling_private.controller where device_id='esp32_1') then
      raise exception 'Turn off automatic cooling before a manual Start';
    end if;
    if p_expected_ack_id is null or p_expected_ack_id <> s.ack_id then
      raise exception 'Controller acknowledgement changed; refresh before starting';
    end if;
    if not (select commissioned from cooling_private.controller where device_id='esp32_1') or not s.hardware_ready then
      raise exception 'Cooling output has not been commissioned or is not ready';
    end if;
    if s.reported_at is null or s.reported_at < now()-interval '10 seconds' or s.state <> 'OFF' or s.output_on then
      raise exception 'Cooling controller is offline or not OFF';
    end if;
    if exists (select 1 from public.cooling_commands where status in ('pending','accepted')) then
      raise exception 'A cooling operation is already pending';
    end if;
  else
    -- Stop also cancels automation. A delayed enable cannot overtake this revision.
    update cooling_private.controller set automatic_enabled=false, automatic_revision=automatic_revision+1
      where device_id='esp32_1';
    -- Stop supersedes every older start; it can be queued even if status is stale.
    update public.cooling_commands set status='superseded', result='superseded_by_stop'
      where status in ('pending','accepted');
  end if;
  insert into public.cooling_commands(request_id, boot_id, action, duration_ms, requested_by, expires_at)
    values (p_request_id, s.boot_id, p_action, case when p_action='stop' then 0 else p_duration_ms end,
      auth.uid(), now()+interval '15 seconds') returning id into new_id;
  return new_id;
end $$;
revoke all on function public.request_cooling(text,uuid,integer,bigint) from public, anon, authenticated;
grant execute on function public.request_cooling(text,uuid,integer,bigint) to authenticated;

create or replace function public.enable_automatic_cooling(p_expected_revision bigint, p_expected_boot_id text)
returns void language plpgsql security definer set search_path = '' as $$
declare s public.cooling_status%rowtype; cfg cooling_private.controller%rowtype;
begin
  if not exists (select 1 from public.profiles where id=auth.uid() and is_active and role in ('admin','caretaker')) then
    raise exception 'An active operator account is required';
  end if;
  perform pg_advisory_xact_lock(130013);
  select * into cfg from cooling_private.controller where device_id='esp32_1' for update;
  select * into s from public.cooling_status where device_id='esp32_1' for update;
  if p_expected_revision is distinct from cfg.automatic_revision or
     p_expected_boot_id is distinct from s.boot_id or s.boot_id is null then
    raise exception 'Cooling settings changed; refresh before enabling automatic cooling';
  end if;
  if not cfg.commissioned or not s.hardware_ready or not s.automatic_supported then
    raise exception 'Automatic cooling requires commissioned, updated firmware';
  end if;
  if s.reported_at is null or s.reported_at < now()-interval '10 seconds' or s.state <> 'OFF' or s.output_on then
    raise exception 'Cooling controller is offline or not OFF';
  end if;
  if exists (select 1 from public.cooling_commands where status in ('pending','accepted')) then
    raise exception 'A cooling operation is already pending';
  end if;
  update cooling_private.controller set automatic_enabled=true, automatic_revision=automatic_revision+1
    where device_id='esp32_1';
end $$;
revoke all on function public.enable_automatic_cooling(bigint,text) from public, anon, authenticated;
grant execute on function public.enable_automatic_cooling(bigint,text) to authenticated;

-- Separate device secret: the public anon key alone cannot read/ack commands.
create or replace function public.cooling_exchange(p_token text, p_boot_id text, p_register boolean, p_report jsonb)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare cfg cooling_private.controller%rowtype; s public.cooling_status%rowtype;
  cmd public.cooling_commands%rowtype; seq bigint; ack bigint; st text; output boolean; ready boolean; why text;
begin
  -- Read the configuration under the same lock as Stop and automatic enable.
  perform pg_advisory_xact_lock(130013);
  select * into cfg from cooling_private.controller where device_id='esp32_1';
  if p_token is null or length(p_token) < 64 or cfg.token_sha256 is null or
     encode(sha256(convert_to(p_token,'UTF8')),'hex') <> cfg.token_sha256 then
    raise exception 'Invalid controller credential';
  end if;
  if p_boot_id is null or p_boot_id !~ '^[0-9a-f]{32}$' or p_register is null then raise exception 'Invalid boot ID'; end if;
  st := p_report->>'state'; seq := (p_report->>'seq')::bigint;
  ack := (p_report->>'ack_id')::bigint; output := (p_report->>'output_on')::boolean;
  ready := (p_report->>'hardware_ready')::boolean; why := left(coalesce(p_report->>'reason',''),120);
  if st is null or st not in ('OFF','STARTING','RUNNING','STOPPING','ERROR') or seq is null or seq < 0 or
     ack is null or ack < 0 or output is null or ready is null or output <> (st='RUNNING') then
    raise exception 'Invalid controller report';
  end if;
  if coalesce(p_report->>'control_mode','interlocked') not in ('interlocked','mosfet_only') then
    raise exception 'Invalid controller report';
  end if;
  if coalesce((p_report->>'automatic_running')::boolean,false) and
     (not output or not coalesce((p_report->>'automatic_enabled')::boolean,false) or
      not coalesce((p_report->>'automatic_supported')::boolean,false)) then
    raise exception 'Invalid controller report';
  end if;
  select * into s from public.cooling_status where device_id='esp32_1' for update;
  if s.boot_id is distinct from p_boot_id then
    if not p_register or st <> 'OFF' or output or ack <> 0 then raise exception 'Register OFF after reboot'; end if;
    update public.cooling_commands set status='rejected', result='controller_rebooted'
      where status in ('pending','accepted');
    update public.cooling_status set boot_id=p_boot_id, report_seq=-1 where device_id='esp32_1';
    s.report_seq := -1;
    -- Reboot always requires an operator to enable automation again.
    update cooling_private.controller set automatic_enabled=false, automatic_revision=automatic_revision+1
      where device_id='esp32_1' returning * into cfg;
  end if;
  if seq > s.report_seq then
    update public.cooling_status set report_seq=seq, state=st, output_on=output,
      hardware_ready=ready, commissioned=cfg.commissioned,
      control_mode=coalesce(p_report->>'control_mode','interlocked'), reason=why, ack_id=ack, reported_at=now(),
      runtime_remaining_ms=(p_report->>'runtime_remaining_ms')::integer,
      automatic_supported=coalesce((p_report->>'automatic_supported')::boolean,false),
      automatic_enabled=coalesce((p_report->>'automatic_enabled')::boolean,false),
      automatic_running=coalesce((p_report->>'automatic_running')::boolean,false),
      ambient_c=case when (p_report->>'ambient_c')::double precision between -40 and 125
                      then (p_report->>'ambient_c')::double precision else null end
      where device_id='esp32_1';
    update public.cooling_commands set
      status=case when st='ERROR' then 'rejected' when st='OFF' then 'completed' else 'accepted' end,
      acknowledged_at=now(), result=why
      where id=ack and boot_id=p_boot_id and status in ('pending','accepted');
  end if; -- Replayed reports cannot refresh a stalled control task's heartbeat.
  update public.cooling_commands set status='expired', result='command_expired'
    where status='pending' and expires_at<=now();
  update public.cooling_commands c set status='rejected', result='operator_disabled'
    where c.action='start' and c.status='pending' and not exists
      (select 1 from public.profiles where id=c.requested_by and is_active and role in ('admin','caretaker'));
  select * into cmd from public.cooling_commands where boot_id=p_boot_id and status='pending'
    and expires_at>now() order by id desc limit 1;
  return jsonb_build_object('commissioned',cfg.commissioned,'automatic_enabled',cfg.automatic_enabled,
    'object_temperature', (
      select jsonb_build_object('celsius', t.object_c,
        'age_ms', ceil(extract(epoch from (clock_timestamp()-t.updated_at))*1000)::integer)
      from public.sensor_current t where t.device_id='esp32_3'
        and t.object_c between -40 and 125
        and t.updated_at between clock_timestamp()-interval '25 seconds' and clock_timestamp()
    ), 'command',
    case when cmd.id is null then null else jsonb_build_object('id',cmd.id,'boot_id',cmd.boot_id,
      'action',cmd.action,'duration_ms',cmd.duration_ms,'expires_epoch',floor(extract(epoch from cmd.expires_at))) end);
end $$;
revoke all on function public.cooling_exchange(text,text,boolean,jsonb) from public, anon, authenticated;
grant execute on function public.cooling_exchange(text,text,boolean,jsonb) to anon;

create or replace function public.get_cooling_status()
returns jsonb language plpgsql security definer set search_path = '' as $$
begin
  if not exists (select 1 from public.profiles where id=auth.uid() and is_active and role in ('admin','caretaker')) then
    raise exception 'An active operator account is required';
  end if;
  return (select to_jsonb(s) || jsonb_build_object('server_now',now(),
    'automatic_requested',cfg.automatic_enabled,'automatic_revision',cfg.automatic_revision,'command',
    (select to_jsonb(c) from public.cooling_commands c order by id desc limit 1))
    from public.cooling_status s join cooling_private.controller cfg using (device_id) where s.device_id='esp32_1');
end $$;
revoke all on function public.get_cooling_status() from public, anon, authenticated;
grant execute on function public.get_cooling_status() to authenticated;

do $$ begin
  if exists (select 1 from pg_publication where pubname='supabase_realtime') then
    if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and tablename='cooling_status') then
      alter publication supabase_realtime add table public.cooling_status;
    end if;
    if not exists (select 1 from pg_publication_tables where pubname='supabase_realtime' and tablename='cooling_commands') then
      alter publication supabase_realtime add table public.cooling_commands;
    end if;
  end if;
end $$;
commit;
