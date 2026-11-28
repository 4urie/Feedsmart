begin;

create table if not exists public.caretaker_invitations (
  email text primary key,
  password_digest text not null,
  expires_at timestamptz not null,
  claimed_at timestamptz
);

alter table public.caretaker_invitations enable row level security;
revoke all on public.caretaker_invitations from public, anon, authenticated;
grant select, insert, update, delete on public.caretaker_invitations to service_role;

create or replace function public.issue_caretaker_invitation(
  p_actor_id uuid,
  p_email text,
  p_digest text
)
returns boolean
language plpgsql
security definer
set search_path = ''
as $$
declare
  v_actor public.profiles%rowtype;
begin
  select * into v_actor from public.profiles
    where id = p_actor_id and role = 'admin' and is_active
    for share;
  if not found then
    raise insufficient_privilege using message = 'Active admin required';
  end if;

  if exists (select 1 from auth.users where lower(email) = p_email) then
    return false;
  end if;

  insert into public.caretaker_invitations (email, password_digest, expires_at)
    values (p_email, p_digest, now() + interval '24 hours')
    on conflict (email) do update
      set password_digest = excluded.password_digest,
          expires_at = excluded.expires_at,
          claimed_at = null
      where caretaker_invitations.claimed_at is null
         or caretaker_invitations.claimed_at < now() - interval '5 minutes';

  if not found then
    return false;
  end if;

  insert into public.audit_logs (
    actor_id, actor_username, actor_role, action, entity_type, entity_name
  ) values (
    v_actor.id, v_actor.username, v_actor.role,
    'issue_caretaker_invitation', 'user', p_email
  );
  return true;
end;
$$;

revoke all on function public.issue_caretaker_invitation(uuid, text, text)
  from public, anon, authenticated;
grant execute on function public.issue_caretaker_invitation(uuid, text, text)
  to service_role;

-- Supabase Auth runs this in the same transaction as account creation.
create or replace function public.consume_caretaker_invitation()
returns trigger
language plpgsql
security definer
set search_path = ''
as $$
begin
  if new.raw_app_meta_data->>'caretaker_invitation_claim' is not null then
    delete from public.caretaker_invitations
    where email = lower(new.email)
      and claimed_at = (new.raw_app_meta_data->>'caretaker_invitation_claim')::timestamptz
      and claimed_at >= now() - interval '5 minutes'
      and expires_at > now();

    if not found then
      raise exception 'Caretaker invitation is no longer valid';
    end if;
  elsif exists (
    select 1 from public.caretaker_invitations where email = lower(new.email)
  ) then
    raise exception 'Caretaker invitation must be activated first';
  end if;
  return new;
end;
$$;

revoke all on function public.consume_caretaker_invitation()
  from public, anon, authenticated;

drop trigger if exists consume_caretaker_invitation on auth.users;
create trigger consume_caretaker_invitation
before insert on auth.users
for each row execute function public.consume_caretaker_invitation();

-- The previous RPC creates accounts with a permanent password chosen by an admin.
revoke execute on function public.admin_create_caretaker(text, text)
  from public, anon, authenticated;

commit;
