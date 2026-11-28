-- Repair admin_create_caretaker when the RPC exists but add-caretaker fails
-- with a missing function error for crypt() or gen_salt().

create schema if not exists extensions;
create extension if not exists pgcrypto with schema extensions;

create or replace function public.admin_create_caretaker(
  p_username text,
  p_password text
)
returns uuid
language plpgsql
security definer
set search_path = public, auth, extensions
as $$
declare
  v_caller_role public.user_role;
  v_username text;
  v_email text;
  v_new_user_id uuid := gen_random_uuid();
  v_instance_id uuid;
  v_pgcrypto_schema text;
  v_encrypted_password text;
begin
  v_caller_role := public.current_user_role();
  if v_caller_role is distinct from 'admin'::public.user_role then
    raise exception 'Only admins can create caretakers';
  end if;

  v_username := lower(trim(p_username));
  if v_username = '' then
    raise exception 'Username is required';
  end if;
  if length(p_password) < 6 then
    raise exception 'Password must be at least 6 characters';
  end if;

  v_email := case
    when position('@' in v_username) > 0 then v_username
    else v_username || '@feedsmart.local'
  end;

  if exists (select 1 from auth.users where email = v_email) then
    raise exception 'An account with this username already exists';
  end if;

  select instance_id into v_instance_id from auth.users limit 1;
  if v_instance_id is null then
    v_instance_id := '00000000-0000-0000-0000-000000000000'::uuid;
  end if;

  select n.nspname
    into v_pgcrypto_schema
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where p.proname = 'crypt'
      and pg_get_function_identity_arguments(p.oid) = 'text, text'
    order by case n.nspname when 'extensions' then 0 when 'public' then 1 else 2 end
    limit 1;

  if v_pgcrypto_schema is null then
    raise exception 'Password hashing functions are unavailable. Enable the pgcrypto extension.';
  end if;

  execute format(
    'select %I.crypt($1, %I.gen_salt($2))',
    v_pgcrypto_schema,
    v_pgcrypto_schema
  )
  using p_password, 'bf'
  into v_encrypted_password;

  insert into auth.users (
    instance_id,
    id,
    aud,
    role,
    email,
    encrypted_password,
    email_confirmed_at,
    raw_app_meta_data,
    raw_user_meta_data,
    created_at,
    updated_at,
    confirmation_token,
    recovery_token,
    email_change_token_new,
    email_change
  )
  values (
    v_instance_id,
    v_new_user_id,
    'authenticated',
    'authenticated',
    v_email,
    v_encrypted_password,
    now(),
    '{"provider":"email","providers":["email"]}'::jsonb,
    jsonb_build_object('username', v_username, 'role', 'caretaker'),
    now(),
    now(),
    '',
    '',
    '',
    ''
  );

  update public.profiles
    set username = v_username,
        role = 'caretaker',
        is_active = true
    where id = v_new_user_id;

  return v_new_user_id;
end;
$$;

revoke execute on function public.admin_create_caretaker(text, text) from public, anon, authenticated;

notify pgrst, 'reload schema';
