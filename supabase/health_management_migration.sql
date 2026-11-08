-- Apply after farm_reminders_migration.sql. Preserves all existing records.
begin;
alter table public.health_reminders add column if not exists product text not null default '';
alter table public.health_reminders add column if not exists dosage text not null default '';
alter table public.health_reminders add column if not exists observations text not null default '';
alter table public.pigs add column if not exists health_group text
  check (health_group in ('automatic','piglets','growers','breeding'));
alter table public.farm_reminder_records drop constraint if exists farm_reminder_category;
alter table public.farm_reminder_records add constraint farm_reminder_category check
  (payload->>'category' in ('feeding','vaccination','deworming','health','piglet','cleaning','medication','disinfection'));
alter table public.farm_reminder_records drop constraint if exists farm_reminder_approval;
-- requires_vet is retained as a compatibility wire key, not an account role.
alter table public.farm_reminder_records add constraint farm_reminder_approval check (
  kind = 'rule' or not (coalesce((payload->>'requires_vet')::boolean, false)
    or payload->>'category' in ('vaccination','deworming','medication'))
  or length(trim(coalesce(payload->>'approval', ''))) > 0);

drop policy if exists farm_reminder_insert on public.farm_reminder_records;
create policy farm_reminder_insert on public.farm_reminder_records for insert to authenticated
  with check (public.current_user_role() = 'admin');
-- Completion uses UPDATE, never an upsert, for caretakers.
create or replace function public.guard_health_schedule_write() returns trigger
language plpgsql set search_path = public as $$
declare rule_payload jsonb;
begin
  if tg_op = 'UPDATE' and old.kind = 'task' and old.payload->>'completed_at' is not null then
    -- A stale generator must never overwrite another device's treatment history.
    new.id := old.id;
    new.kind := old.kind;
    new.payload := old.payload;
    return new;
  end if;
  if public.current_user_role() = 'caretaker' then
    if tg_op <> 'UPDATE' or old.kind <> 'task' or new.kind <> old.kind or new.id <> old.id
       or (new.payload - array['completed_at','product','dosage','observations']) is distinct from
          (old.payload - array['completed_at','product','dosage','observations'])
       or new.payload->>'completed_at' is null then
      raise exception 'Only Admin can manage schedules';
    end if;
  end if;
  if new.kind = 'task' and new.payload->>'completed_at' is null
     and new.payload->>'rule_id' is not null
     and (coalesce((new.payload->>'requires_vet')::boolean,false) or new.payload->>'category' in ('medication','vaccination','deworming')) then
    select payload into rule_payload from public.farm_reminder_records where id = 'rule:' || (new.payload->>'rule_id');
    if rule_payload is null or not coalesce((rule_payload->>'enabled')::boolean,false)
       or coalesce((rule_payload->>'deleted')::boolean,false)
       or length(trim(coalesce(rule_payload->>'approval',''))) = 0 then
      raise exception 'Inactive protocol';
    end if;
  end if;
  if new.kind = 'task' and new.payload->>'completed_at' is not null then
    if (new.payload->>'completed_at')::timestamptz > now() then
      raise exception 'Future treatment date';
    end if;
    if coalesce((new.payload->>'dismissed')::boolean,false) then raise exception 'Inactive reminder'; end if;
    if new.payload->>'rule_id' is not null then
      select payload into rule_payload from public.farm_reminder_records where id = 'rule:' || (new.payload->>'rule_id');
      if rule_payload is null or not coalesce((rule_payload->>'enabled')::boolean,false)
         or coalesce((rule_payload->>'deleted')::boolean,false)
         or ((coalesce((rule_payload->>'requires_vet')::boolean,false) or rule_payload->>'category' in ('medication','vaccination','deworming'))
             and length(trim(coalesce(rule_payload->>'approval',''))) = 0) then
        raise exception 'Inactive protocol';
      end if;
    end if;
    if (coalesce((new.payload->>'requires_vet')::boolean,false) or new.payload->>'category' in ('medication','vaccination','deworming'))
       and (length(trim(coalesce(new.payload->>'product',''))) = 0 or length(trim(coalesce(new.payload->>'dosage',''))) = 0) then
      raise exception 'Actual product and dosage required';
    end if;
  end if;
  return new;
end;
$$;
drop trigger if exists guard_health_schedule_write on public.farm_reminder_records;
create trigger guard_health_schedule_write before insert or update on public.farm_reminder_records
 for each row execute function public.guard_health_schedule_write();
-- Existing guide reminders are manual reference records, never auto-generated prescriptions.
-- Preserve the existing caretaker completion policy and fence scheduling separately.
create or replace function public.guard_legacy_health_reminder() returns trigger
language plpgsql set search_path = public as $$
begin
  if tg_op <> 'INSERT' and old.completed_at is not null then
    if tg_op = 'DELETE' then raise exception 'Preserve completed history'; end if;
    return old;
  end if;
  if public.current_user_role() = 'caretaker' then
    if tg_op <> 'UPDATE' then raise exception 'Only Admin can manage schedules'; end if;
    if (to_jsonb(new) - array['status','notes','completed_at','updated_at','product','dosage','observations']) is distinct from
       (to_jsonb(old) - array['status','notes','completed_at','updated_at','product','dosage','observations']) then
      raise exception 'Only Admin can manage schedules';
    end if;
  end if;
  if tg_op = 'DELETE' then return old; end if;
  return new;
end;
$$;
drop trigger if exists guard_legacy_health_reminder on public.health_reminders;
create trigger guard_legacy_health_reminder before insert or update or delete on public.health_reminders
 for each row execute function public.guard_legacy_health_reminder();
commit;
