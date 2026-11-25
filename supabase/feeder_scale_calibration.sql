begin;
create table if not exists public.feeder_scale_requests (
  id bigint generated always as identity primary key,
  boot_id text not null,
  grams integer check (grams between 100 and 9000),
  requested_by uuid not null references auth.users(id) on delete cascade,
  expires_at timestamptz not null default now() + interval '45 seconds',
  status text not null default 'pending'
    check (status in ('pending', 'claimed', 'done', 'failed'))
);
alter table public.devices add column if not exists scale_boot_id text;
alter table public.feeder_scale_requests add column if not exists device_id text
  not null default 'esp32_1' check (device_id in ('esp32_1', 'esp32_2', 'esp32_3'));
alter table public.feeder_scale_requests enable row level security;
revoke all on public.feeder_scale_requests from public, anon, authenticated;
grant select on public.feeder_scale_requests to authenticated;
drop policy if exists "Read own scale requests" on public.feeder_scale_requests;
create policy "Read own scale requests" on public.feeder_scale_requests
  for select to authenticated using (requested_by = auth.uid());

create or replace function public.request_feeder_scale(p_device_id text, p_grams integer)
returns bigint language plpgsql security definer set search_path = '' as $$
declare boot text; request_id bigint;
begin
  if not exists (select 1 from public.profiles where id = auth.uid()
      and is_active and role in ('admin', 'caretaker')) then
    raise exception 'An active feeding account is required';
  end if;
  if p_device_id is null or p_device_id not in ('esp32_1', 'esp32_2', 'esp32_3') then
    raise exception 'Unknown feeder';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('scale:' || p_device_id, 0));
  select case when p_device_id = 'esp32_1' then control_boot_id else scale_boot_id end into boot from public.devices
    where device_id = p_device_id and last_seen_at between now() - interval '30 seconds' and now() + interval '5 seconds'
      and armed is false;
  if boot is null then
    raise exception 'Feeder must be online with updated firmware and app feeding disabled';
  end if;
  if exists (select 1 from public.feeder_scale_requests where device_id = p_device_id and boot_id = boot
      and status in ('pending', 'claimed') and expires_at > now()) then
    raise exception 'A scale request is already pending';
  end if;
  insert into public.feeder_scale_requests (device_id, boot_id, grams, requested_by)
    values (p_device_id, boot, p_grams, auth.uid()) returning id into request_id;
  return request_id;
end $$;

create or replace function public.claim_feeder_scale(p_device_id text, p_boot_id text)
returns jsonb language sql security definer set search_path = '' as $$
  update public.feeder_scale_requests r set status = 'claimed'
  where r.id = (
    select q.id from public.feeder_scale_requests q
    join public.devices d on d.device_id = q.device_id
      and (case when d.device_id = 'esp32_1' then d.control_boot_id else d.scale_boot_id end) = q.boot_id
    where q.device_id = p_device_id and q.boot_id = p_boot_id and d.armed is false
      and q.status = 'pending' and q.expires_at > now()
    order by q.id limit 1 for update of q skip locked
  )
  returning jsonb_build_object('id', r.id, 'grams', r.grams)
$$;

create or replace function public.finish_feeder_scale(p_device_id text, p_boot_id text, p_id bigint, p_success boolean)
returns void language sql security definer set search_path = '' as $$
  update public.feeder_scale_requests set status = case when p_success then 'done' else 'failed' end
  where id = p_id and device_id = p_device_id and boot_id = p_boot_id and status = 'claimed'
$$;
create or replace function public.request_feeder1_scale(p_grams integer)
returns bigint language sql set search_path = '' as $$
  select public.request_feeder_scale('esp32_1', p_grams)
$$;
create or replace function public.claim_feeder1_scale(p_boot_id text)
returns jsonb language sql set search_path = '' as $$
  select public.claim_feeder_scale('esp32_1', p_boot_id)
$$;
create or replace function public.finish_feeder1_scale(p_boot_id text, p_id bigint, p_success boolean)
returns void language sql set search_path = '' as $$
  select public.finish_feeder_scale('esp32_1', p_boot_id, p_id, p_success)
$$;
revoke all on function public.request_feeder_scale(text,integer),
  public.request_feeder1_scale(integer),
  public.claim_feeder_scale(text,text), public.claim_feeder1_scale(text),
  public.finish_feeder_scale(text,text,bigint,boolean),
  public.finish_feeder1_scale(text,bigint,boolean) from public, anon, authenticated;
grant execute on function public.request_feeder_scale(text,integer),
  public.request_feeder1_scale(integer) to authenticated;
grant execute on function public.claim_feeder_scale(text,text), public.claim_feeder1_scale(text),
  public.finish_feeder_scale(text,text,bigint,boolean),
  public.finish_feeder1_scale(text,bigint,boolean) to anon;
notify pgrst, 'reload schema';
commit;
