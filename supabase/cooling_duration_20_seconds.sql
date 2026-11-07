-- Apply after cooling_control.sql and after deploying firmware with the 20-second limit.
begin;
alter table public.cooling_commands drop constraint if exists cooling_commands_duration_ms_check;
alter table public.cooling_commands add constraint cooling_commands_duration_ms_check check (duration_ms between 0 and 20000);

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

commit;
