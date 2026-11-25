-- Apply after feeder_enable_control.sql and feeder1_weight_portions.sql.
begin;
create or replace function public.guard_managed_feeder_tolerance()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.device_id in ('esp32_2', 'esp32_3') and new.grams > 0
      and not exists (
        select 1 from public.devices d
        where d.device_id = new.device_id
          and d.firmware_version in ('single-feeder-cloud-1.4','managed-grams-1.0')
          and d.last_seen_at > now() - interval '30 seconds'
      ) then
    raise exception 'Update feeder firmware and wait for its heartbeat before dispensing';
  end if;
  return new;
end;
$$;
create or replace function public.guard_feeder1_portion()
returns trigger language plpgsql security definer set search_path = public as $$
begin
  if new.device_id <> 'esp32_1' then return new; end if;
  if new.grams not between 20 and 2000 then
    raise exception 'Feeder 1 requires 20-2000 grams per portion';
  end if;
  if not exists (select 1 from public.devices where device_id = 'esp32_1'
      and firmware_version in ('feedsmart-time-1.0','managed-grams-1.0')
      and last_seen_at > now() - interval '30 seconds') then
    raise exception 'Update Feeder 1 firmware and wait for its heartbeat';
  end if;
  new.duration_seconds := 30;
  return new;
end;
$$;
alter table public.feed_commands add column if not exists dispense_boot_id text;
create or replace function public.bind_dispense_boot() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  select control_boot_id into new.dispense_boot_id from public.devices where device_id = new.device_id;
  return new;
end $$;
drop trigger if exists feeder_bind_dispense_boot on public.feed_commands;
create trigger feeder_bind_dispense_boot before insert on public.feed_commands
for each row when (new.device_id in ('esp32_1','esp32_2','esp32_3')) execute function public.bind_dispense_boot();

create or replace function public.request_feeder_control(
  p_cage_id text, p_device_id text, p_enabled boolean
) returns bigint language plpgsql security definer set search_path = '' as $$
declare
  feeder text; device public.devices%rowtype; new_id bigint;
begin
  if not exists (select 1 from public.profiles where id = auth.uid()
                 and is_active and role in ('admin', 'caretaker')) then
    raise exception 'An active feeding account is required';
  end if;
  if p_device_id not in ('esp32_1', 'esp32_2', 'esp32_3') or p_enabled is null then
    raise exception 'This controller does not support app enable/disable';
  end if;
  perform pg_advisory_xact_lock(hashtextextended(p_device_id, 0));
  select feeder_id into feeder from public.cages where id = p_cage_id for update;
  if (p_device_id = 'esp32_1' and (feeder is null or feeder not in ('feeder1', 'feeder_1'))) or
     (p_device_id = 'esp32_2' and feeder is distinct from 'feeder_2') or
     (p_device_id = 'esp32_3' and feeder is distinct from 'feeder_3') then
    raise exception 'Feeder assignment changed';
  end if;
  select * into device from public.devices where device_id = p_device_id;
  if device.control_boot_id is null or device.control_boot_id !~ '^[0-9a-f]{16}$'
     or device.last_seen_at is null or device.last_seen_at < now() - interval '30 seconds'
     or device.last_seen_at > now() + interval '5 minutes' then
    raise exception 'Feeder is offline or needs updated firmware';
  end if;
  if (p_enabled or device.firmware_version is distinct from 'managed-grams-1.0') and exists (select 1 from public.feed_commands where device_id = p_device_id
             and status in ('pending', 'processing')) then
    raise exception 'Wait for the feeding command to finish before changing feeder state';
  end if;
  if exists (select 1 from public.feeder_control_requests where device_id = p_device_id
             and status in ('pending', 'claimed') and expires_at > now()) then
    raise exception 'A feeder state request is already pending';
  end if;
  insert into public.feeder_control_requests(device_id, cage_id, boot_id, enabled, expires_at, requested_by)
    values (p_device_id, p_cage_id, device.control_boot_id, p_enabled, now() + interval '45 seconds', auth.uid())
    returning id into new_id;
  return new_id;
end $$;

create or replace function public.managed_dispense_work(p_device_id text, p_boot_id text, p_idle boolean)
returns jsonb language plpgsql security definer set search_path = '' as $$
declare c public.feeder_control_requests%rowtype; f public.feed_commands%rowtype; enabled boolean;
begin
  if p_device_id not in ('esp32_1','esp32_2','esp32_3') then return null; end if;
  perform pg_advisory_xact_lock(hashtextextended(p_device_id,0));
  select armed into enabled from public.devices where device_id=p_device_id and control_boot_id=p_boot_id and firmware_version='managed-grams-1.0';
  if not found then return null; end if;
  select * into c from public.feeder_control_requests where device_id=p_device_id and boot_id=p_boot_id
    and status='pending' and expires_at>now() order by id limit 1 for update;
  if found then
    if c.enabled and (not p_idle or exists(select 1 from public.feed_commands
      where device_id=p_device_id and status in ('pending','processing'))) then return null; end if;
    if not exists(select 1 from public.cages where id=c.cage_id and (feeder_id=replace(p_device_id,'esp32','feeder') or (p_device_id='esp32_1' and feeder_id='feeder1'))) then
      update public.feeder_control_requests set status='failed',handled_at=now() where id=c.id;
      return null;
    end if;
    update public.feeder_control_requests set status='claimed' where id=c.id;
    return jsonb_build_object('control',c.id,'enabled',c.enabled,'expires',extract(epoch from c.expires_at)::bigint);
  end if;
  if not p_idle then return null; end if;
  update public.feed_commands set status='failed',handled_at=now(),result_reason='Interrupted or expired request'
    where device_id=p_device_id and status in ('pending','processing') and
    (status='processing' or dispense_boot_id is distinct from p_boot_id or created_at < now()-interval '60 seconds' or not enabled);
  if not enabled then return null; end if;
  update public.feed_commands set status='processing' where id=(select id from public.feed_commands
    where device_id=p_device_id and status='pending' and dispense_boot_id=p_boot_id order by id limit 1 for update)
    returning * into f;
  if found then return jsonb_build_object('feed',f.id,'grams',f.grams); end if;
  return null;
end $$;
create or replace function public.finish_managed_dispense(p_device_id text,p_boot_id text,p_id bigint,p_success boolean,p_grams numeric,p_reason text)
returns void language sql security definer set search_path = '' as $$
  update public.feed_commands set status=case when p_success then 'done' else 'failed' end,
    dispensed_grams=p_grams,result_reason=p_reason,handled_at=now()
    where device_id=p_device_id and p_device_id in ('esp32_1','esp32_2','esp32_3') and dispense_boot_id=p_boot_id and id=p_id and status='processing'
$$;
revoke all on function public.managed_dispense_work(text,text,boolean), public.finish_managed_dispense(text,text,bigint,boolean,numeric,text) from public,anon,authenticated;
grant execute on function public.managed_dispense_work(text,text,boolean), public.finish_managed_dispense(text,text,bigint,boolean,numeric,text) to anon;
notify pgrst,'reload schema';
commit;
