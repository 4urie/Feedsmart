begin;
create table if not exists public.notification_inbox (
 id uuid primary key default gen_random_uuid(),
 recipient_id uuid not null references public.profiles(id) on delete cascade,
 audit_id uuid references public.audit_logs(id),
 title text not null,
 is_read boolean not null default false,
 created_at timestamptz not null default now(),
 unique(recipient_id,audit_id)
);
alter table public.notification_inbox enable row level security;
revoke all on public.notification_inbox from anon, authenticated;
grant select on public.notification_inbox to authenticated;
grant update(is_read) on public.notification_inbox to authenticated;
drop policy if exists inbox_owner on public.notification_inbox;
create policy inbox_owner on public.notification_inbox to authenticated
 using(recipient_id=auth.uid() and exists(select 1 from public.profiles where id=auth.uid() and is_active))
 with check(recipient_id=auth.uid() and exists(select 1 from public.profiles where id=auth.uid() and is_active));
create index if not exists inbox_recipient_time on public.notification_inbox(recipient_id,created_at desc);
create or replace function public.notify_audit_activity() returns trigger
language plpgsql security definer set search_path='' as $$
begin
 if new.entity_type in ('feeding_schedule','feed_command','health_reminder','cage','user') then
 insert into public.notification_inbox(recipient_id,audit_id,title)
 select id,new.id,replace(new.action,'_',' ') || coalesce(' · ' || new.entity_name,'')
 from public.profiles
 where is_active and id is distinct from new.actor_id
 and (role='admin' or new.entity_type in ('feeding_schedule','feed_command','health_reminder','cage'));
 end if;
 return new;
end;
$$;
revoke all on function public.notify_audit_activity() from public,anon,authenticated;
drop trigger if exists audit_notifications on public.audit_logs;
create trigger audit_notifications after insert on public.audit_logs
 for each row execute function public.notify_audit_activity();
do $$ begin
 if not exists(select 1 from pg_publication_tables where pubname='supabase_realtime' and tablename='notification_inbox' and schemaname='public') then
 alter publication supabase_realtime add table public.notification_inbox;
 end if;
end $$;
commit;
