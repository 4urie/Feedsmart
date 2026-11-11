-- Apply after feeder_enable_control.sql and feeder1_weight_portions.sql.
-- Batches telemetry and queue lookup; never starts or claims a motor command.
begin;
-- Unknown scale weight must remain unavailable, never a fabricated zero.
alter table public.sensor_current alter column feed_weight_kg drop not null;
create index if not exists feeder1_pending_lookup_idx on public.feed_commands(device_id,created_at,id)
  where status in ('pending','processing');

create or replace function public.peek_feeder1_work(p_boot_id text, p_feeding_enabled boolean, p_snapshot jsonb default null)
returns jsonb language plpgsql security invoker set search_path = '' as $$
declare request public.feeder_control_requests%rowtype; command public.feed_commands%rowtype;
  saved boolean := false; snapshot_at timestamptz; ambient numeric; object_c numeric; feed numeric; water numeric;
begin
  if p_boot_id is null or p_boot_id !~ '^[0-9a-f]{16}$' or p_feeding_enabled is null then
    raise exception 'Invalid Feeder 1 lookup';
  end if;
  if not exists(select 1 from public.devices where device_id='esp32_1' and control_boot_id=p_boot_id) then
    return jsonb_build_object('kind','wait_boot');
  end if;
  -- Same invoker/RLS boundary as the existing device REST uploads. Keeping
  -- these writes in the lookup removes three competing TLS handshakes.
  update public.devices set last_seen_at=now(),armed=p_feeding_enabled,
    calibrated=coalesce((p_snapshot->>'calibrated')::boolean,calibrated),
    wifi_rssi=coalesce((p_snapshot->>'wifi_rssi')::integer,wifi_rssi)
    where device_id='esp32_1' and control_boot_id=p_boot_id;
  if jsonb_typeof(p_snapshot->'ambient_c')='number' and jsonb_typeof(p_snapshot->'object_c')='number' then
    ambient := (p_snapshot->>'ambient_c')::numeric;
    object_c := (p_snapshot->>'object_c')::numeric;
    snapshot_at := (p_snapshot->>'sampled_at')::timestamptz;
    feed := (p_snapshot->>'feed_weight_kg')::numeric;
    water := (p_snapshot->>'water_level')::numeric;
    if ambient between -40 and 125 and object_c between -70 and 380 and
       (feed is null or feed>=0) and (water is null or water between 0 and 100) and
       snapshot_at between now()-interval '60 seconds' and now()+interval '5 seconds' then
      insert into public.sensor_current(device_id,ambient_c,object_c,feed_weight_kg,water_level,updated_at)
        values ('esp32_1',ambient,object_c,feed,water,snapshot_at)
        on conflict(device_id) do update set ambient_c=excluded.ambient_c,object_c=excluded.object_c,
          feed_weight_kg=excluded.feed_weight_kg,water_level=excluded.water_level,updated_at=excluded.updated_at;
      if (p_snapshot->>'save_history')::boolean is true then
        insert into public.sensor_readings(device_id,ambient_c,object_c,feed_weight_kg,timestamp)
          values ('esp32_1',ambient,object_c,feed,snapshot_at);
      end if;
      saved := true;
    end if;
  end if;
  select * into request from public.feeder_control_requests
    where device_id='esp32_1' and boot_id=p_boot_id and status in ('pending','claimed') and expires_at>now()
    order by created_at desc,id desc limit 1;
  if found then
    return jsonb_build_object('kind',case when request.status='pending' then 'control' else 'wait_control' end,
      'id',request.id,'telemetry_saved',saved);
  end if;
  if not p_feeding_enabled then return jsonb_build_object('kind','idle','telemetry_saved',saved); end if;
  if exists(select 1 from public.feed_commands where device_id='esp32_1' and status='processing') then
    return jsonb_build_object('kind','wait_result','telemetry_saved',saved);
  end if;
  select * into command from public.feed_commands where device_id='esp32_1' and status='pending'
    order by created_at,id limit 1;
  if not found then return jsonb_build_object('kind','idle','telemetry_saved',saved); end if;
  return jsonb_build_object('kind','feed','id',command.id,'action',command.action,
    'grams',command.grams,'feeder_id',command.feeder_id,
    'queued_ms',greatest(0,extract(epoch from (now()-command.created_at))*1000)::bigint,'telemetry_saved',saved);
end $$;
revoke all on function public.peek_feeder1_work(text,boolean,jsonb) from public, anon, authenticated;
grant execute on function public.peek_feeder1_work(text,boolean,jsonb) to anon;
notify pgrst, 'reload schema';
commit;
