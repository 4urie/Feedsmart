begin;

alter table public.audit_logs enable row level security;
revoke insert, update, delete, truncate on public.audit_logs from public, anon, authenticated;
revoke execute on function public.write_audit_log(text, text, text, text, jsonb)
  from public, anon, authenticated;

drop policy if exists "Admins read all audit logs" on public.audit_logs;
drop policy if exists "Users read own audit logs" on public.audit_logs;
drop policy if exists "Active admins read audit logs" on public.audit_logs;
create policy "Active admins read audit logs"
  on public.audit_logs for select to authenticated
  using (exists (
    select 1 from public.profiles
    where id = (select auth.uid()) and role = 'admin' and is_active
  ));

create or replace function public.audit_operational_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor public.profiles%rowtype;
  module text := tg_argv[0];
  before_row jsonb := coalesce(to_jsonb(old), '{}'::jsonb);
  after_row jsonb := coalesce(to_jsonb(new), '{}'::jsonb);
  row_data jsonb := case when tg_op = 'DELETE' then before_row else after_row end;
  details jsonb := '{}'::jsonb;
  field text;
  action text;
begin
  select * into actor from public.profiles where id = auth.uid();
  if module = 'user' then
    if not exists (
      select 1 from auth.users
      where id = new.id and raw_app_meta_data ? 'caretaker_invitation_claim'
    ) then
      return new;
    end if;
    actor := new;
    action := 'activate_caretaker_account';
  elsif module = 'feed_command' then
    if after_row->>'status' is not distinct from before_row->>'status'
       or after_row->>'status' not in ('done', 'failed') then
      return new;
    end if;
    action := 'record_feeding_result';
  elsif actor.id is null then
    return coalesce(new, old);
  elsif module = 'cage' and tg_op = 'UPDATE'
      and after_row->'is_archived' is distinct from before_row->'is_archived' then
    action := case when after_row->>'is_archived' = 'true' then 'archive_cage' else 'restore_cage' end;
  else
    action := case tg_op when 'INSERT' then 'create' when 'DELETE' then 'delete' else 'update' end
      || '_' || module;
  end if;

  if module = 'farm_reminder' then
    before_row := before_row || (coalesce(before_row->'payload', '{}'::jsonb) - 'id');
    after_row := after_row || (coalesce(after_row->'payload', '{}'::jsonb) - 'id');
    row_data := case when tg_op = 'DELETE' then before_row else after_row end;
  end if;

  foreach field in array string_to_array(tg_argv[1], ',') loop
    if row_data ? field and (
      tg_op <> 'UPDATE' or after_row->field is distinct from before_row->field or module = 'feed_command'
    ) then
      details := details || jsonb_build_object(field, row_data->field);
    end if;
  end loop;
  if tg_op = 'UPDATE' and details = '{}'::jsonb then
    return new;
  end if;

  insert into public.audit_logs (
    actor_id, actor_username, actor_role, action, entity_type, entity_id, entity_name, details
  ) values (
    actor.id, actor.username, actor.role, action, module,
    row_data->>'id', coalesce(row_data->>'name', row_data->>'title', row_data->>'username',
      row_data->>'device_id', row_data->>'cage_id'),
    details
  );
  return coalesce(new, old);
end;
$$;

revoke execute on function public.audit_operational_change() from public, anon, authenticated;

drop trigger if exists cages_audit_changes on public.cages;
create trigger cages_audit_changes after insert or update or delete on public.cages
  for each row execute function public.audit_operational_change(
    'cage', 'name,feeder_id,capacity,daily_feed_target_grams,daily_water_target_ml,is_archived'
  );

drop trigger if exists health_reminders_audit_changes on public.health_reminders;
create trigger health_reminders_audit_changes after insert or update or delete on public.health_reminders
  for each row execute function public.audit_operational_change(
    'health_reminder', 'pig_rfid,cage_id,health_guide_id,reminder_date,status,completed_at'
  );

drop trigger if exists handover_audit_changes on public.task_handover_logs;
create trigger handover_audit_changes after insert on public.task_handover_logs
  for each row execute function public.audit_operational_change('handover', 'cage_id,pig_rfid');

drop trigger if exists feed_commands_audit_results on public.feed_commands;
create trigger feed_commands_audit_results after update of status on public.feed_commands
  for each row execute function public.audit_operational_change(
    'feed_command', 'status,device_id,feeder_id,cage_id,grams'
  );

drop trigger if exists caretaker_activation_audit on public.profiles;
create trigger caretaker_activation_audit after insert on public.profiles
  for each row execute function public.audit_operational_change('user', 'role');

do $$
begin
  if to_regclass('public.farm_reminder_records') is not null then
    drop trigger if exists farm_reminders_audit_changes on public.farm_reminder_records;
    create trigger farm_reminders_audit_changes after insert or update or delete on public.farm_reminder_records
      for each row execute function public.audit_operational_change(
        'farm_reminder', 'kind,title,category,enabled,completed_at,due_date,assigned_to'
      );
  end if;
end;
$$;

create or replace function public.search_activity_audit(
  p_search text default '',
  p_role text default '',
  p_module text default '',
  p_limit integer default 51,
  p_before_at timestamptz default null,
  p_before_id uuid default null
)
returns setof public.audit_logs
language plpgsql
stable
security definer
set search_path = ''
as $$
begin
  if not exists (
    select 1 from public.profiles
    where id = auth.uid() and role = 'admin' and is_active
  ) then
    raise insufficient_privilege using message = 'Active administrator required';
  end if;

  return query
  select event.*
  from (
    select log.* from public.audit_logs log
    union all
    select auth_log.id,
      case when auth_log.payload->>'actor_id' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
        then (auth_log.payload->>'actor_id')::uuid end,
      coalesce(auth_log.payload->>'actor_username', actor.username),
      actor.role,
      case auth_log.payload->>'action'
        when 'login' then 'sign_in'
        when 'logout' then 'sign_out'
        when 'user_signedup' then 'register_account'
        when 'user_updated_password' then 'change_password'
        when 'user_recovery_requested' then 'request_password_reset'
      end,
      'authentication'::text, null::text, null::text, '{}'::jsonb, auth_log.created_at
    from auth.audit_log_entries auth_log
    left join public.profiles actor on actor.id = case
      when auth_log.payload->>'actor_id' ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
      then (auth_log.payload->>'actor_id')::uuid end
    where auth_log.payload->>'action' in (
      'login', 'logout', 'user_signedup', 'user_updated_password', 'user_recovery_requested'
    ) and auth_log.created_at is not null
  ) event
  where (coalesce(p_role, '') = '' or event.actor_role::text = p_role)
    and (coalesce(p_module, '') = '' or event.entity_type = p_module)
    and (p_before_at is null or (event.created_at, event.id) < (p_before_at, p_before_id))
    and strpos(lower(concat_ws(' ', event.actor_id::text, event.actor_username,
      replace(event.action, '_', ' '), replace(event.entity_type, '_', ' '),
      event.entity_id, event.entity_name, event.details->>'status')),
      lower(left(trim(coalesce(p_search, '')), 100))) > 0
  order by event.created_at desc, event.id desc
  limit least(greatest(coalesce(p_limit, 51), 1), 101);
end;
$$;

revoke execute on function public.search_activity_audit(text, text, text, integer, timestamptz, uuid)
  from public, anon, authenticated;
grant execute on function public.search_activity_audit(text, text, text, integer, timestamptz, uuid)
  to authenticated;

commit;

