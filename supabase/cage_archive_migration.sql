-- Apply after the base schema and fix_cage_feeder_assignment.sql.
-- Preserves cage/history records; sends no hardware commands.
begin;
alter table public.cages
  add column if not exists is_archived boolean not null default false,
  add column if not exists archive_reason text,
  add column if not exists archived_at timestamptz,
  add column if not exists archived_by uuid references auth.users(id) on delete set null;

create table if not exists public.cage_archive_events (
  id bigint generated always as identity primary key,
  cage_id text not null references public.cages(id),
  archived boolean not null,
  reason text not null,
  actor_id uuid references auth.users(id) on delete set null,
  occurred_at timestamptz not null default now()
);
alter table public.cage_archive_events enable row level security;
revoke all on public.cage_archive_events from anon, authenticated;
grant select on public.cage_archive_events to authenticated;
drop policy if exists "Operators read cage archive history" on public.cage_archive_events;
create policy "Operators read cage archive history" on public.cage_archive_events
for select to authenticated using (exists (
  select 1 from public.profiles where id = auth.uid() and is_active
    and role in ('admin', 'caretaker')
));

create or replace function public.guard_cage_archive()
returns trigger language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    if new.is_archived then raise exception 'Create an active cage before archiving it.'; end if;
    new.archive_reason := null; new.archived_at := null; new.archived_by := null;
    return new;
  end if;
  if new.is_archived is distinct from old.is_archived then
    if not exists (select 1 from public.profiles where id = auth.uid()
        and is_active and role in ('admin', 'caretaker')) then
      raise exception 'An active cage management account is required.';
    end if;
    if new.is_archived then
      new.archive_reason := btrim(new.archive_reason);
      if new.archive_reason is null or char_length(new.archive_reason) not between 1 and 500 then
        raise exception 'Enter an archive reason of 1 to 500 characters.';
      end if;
      if new.feeder_id is not null then raise exception 'Unassign the feeder before archiving.'; end if;
      if exists (select 1 from public.pigs where cage_id = new.id) then
        raise exception 'Move all pigs out before archiving.';
      end if;
      if exists (select 1 from public.feed_commands where cage_id = new.id and status in ('pending', 'processing')) then
        raise exception 'Wait for pending feeding commands to finish before archiving.';
      end if;
      if exists (select 1 from public.feeding_schedules where cage_id = new.id and enabled) then
        raise exception 'Disable this cage’s feeding schedules before archiving.';
      end if;
      new.archived_at := now(); new.archived_by := auth.uid();
    else
      new.archive_reason := old.archive_reason;
      new.archived_at := old.archived_at; new.archived_by := old.archived_by;
    end if;
    insert into public.cage_archive_events(cage_id, archived, reason, actor_id)
      values(new.id, new.is_archived, coalesce(new.archive_reason, ''), auth.uid());
  else
    new.archive_reason := old.archive_reason;
    new.archived_at := old.archived_at; new.archived_by := old.archived_by;
  end if;
  if new.is_archived and new.feeder_id is not null then
    raise exception 'Restore this cage before assigning a feeder.';
  end if;
  return new;
end;
$$;
drop trigger if exists cages_guard_archive on public.cages;
create trigger cages_guard_archive before insert or update on public.cages
for each row execute function public.guard_cage_archive();

-- Serialize new assignments/requests against archive updates on the cage row.
create or replace function public.require_active_cage()
returns trigger language plpgsql security definer set search_path = '' as $$
declare archived boolean;
begin
  if new.cage_id is null then return new; end if;
  if tg_table_name = 'feeding_schedules' then
    if not new.enabled then return new; end if;
  elsif tg_table_name = 'feed_commands' then
    if new.status not in ('pending', 'processing') then return new; end if;
  end if;
  select is_archived into archived from public.cages where id = new.cage_id for update;
  if archived then raise exception 'Restore this cage before assigning pigs or scheduling feeding.'; end if;
  return new;
end;
$$;
drop trigger if exists pigs_require_active_cage on public.pigs;
create trigger pigs_require_active_cage before insert or update of cage_id on public.pigs
for each row execute function public.require_active_cage();
drop trigger if exists schedules_require_active_cage on public.feeding_schedules;
create trigger schedules_require_active_cage before insert or update of cage_id, enabled on public.feeding_schedules
for each row execute function public.require_active_cage();
drop trigger if exists zzz_commands_require_active_cage on public.feed_commands;
create trigger zzz_commands_require_active_cage before insert or update of cage_id, status on public.feed_commands
for each row execute function public.require_active_cage();

grant update (is_archived, archive_reason) on public.cages to authenticated;
notify pgrst, 'reload schema';
commit;
