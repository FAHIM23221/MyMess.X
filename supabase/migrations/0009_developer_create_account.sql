-- MyMess.X migration 0009: developer creates admin accounts directly
-- Owner decision 2026-12-06: the developer account stays developer-only and
-- no admin account exists until the developer creates one from the Developer
-- app. developer_create_account creates a ready-to-use ADMIN or MAIN_ADMIN
-- account (phone + temporary password, forced password change on first
-- login). It reuses the normal signup path: an internal invite code is
-- created and consumed by the auth triggers, so profile creation, member
-- code and limit checks behave exactly like a normal registration.
-- Creating a MAIN_ADMIN replaces the current one (previous becomes ADMIN).

CREATE OR REPLACE FUNCTION public.developer_create_account(
  p_full_name text,
  p_phone text,
  p_password text,
  p_role public.user_role,
  p_reason text
)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'auth'
AS $function$
declare
  v_phone text := trim(coalesce(p_phone, ''));
  v_name text := trim(coalesce(p_full_name, ''));
  v_code text;
  v_id uuid := gen_random_uuid();
  v_email text;
  v_meta jsonb;
  v_old_main uuid;
  v_member_code text;
begin
  if not public.is_developer() then raise exception 'forbidden'; end if;
  if p_role not in ('ADMIN', 'MAIN_ADMIN') then raise exception 'forbidden'; end if;
  if v_phone !~ '^01[3-9][0-9]{8}$' then raise exception 'invalid_phone'; end if;
  if char_length(v_name) not between 2 and 60 then raise exception 'invalid_name'; end if;
  if p_password is null or char_length(p_password) < 8 or char_length(p_password) > 72 then raise exception 'invalid_password'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  if exists (select 1 from public.profiles where phone = v_phone) then raise exception 'phone_taken'; end if;
  v_email := v_phone || '@mess.app';
  if exists (select 1 from auth.users where email = v_email) then raise exception 'phone_taken'; end if;

  -- Creating a MAIN_ADMIN replaces the current one.
  if p_role = 'MAIN_ADMIN' then
    select id into v_old_main from public.profiles where role = 'MAIN_ADMIN' and status = 'ACTIVE';
    if v_old_main is not null then
      perform set_config('app.developer_change', 'on', true);
      update public.profiles set role = 'ADMIN', updated_at = now() where id = v_old_main;
      perform public.write_audit(auth.uid(), 'ROLE_CHANGE', 'profile', v_old_main::text,
        jsonb_build_object('role', 'MAIN_ADMIN'), jsonb_build_object('role', 'ADMIN'), trim(p_reason));
    end if;
  end if;

  -- Internal invite consumed by the signup triggers (guardian waived for
  -- admin accounts; room/seat are placeholders the trigger requires).
  v_code := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 10));
  insert into public.invite_codes(code, role, created_by, expires_at, guardian_waived)
    values (v_code, p_role, auth.uid(), now() + interval '7 days', true);

  v_meta := jsonb_build_object(
    'sub', v_id::text,
    'email', v_email,
    'phone', v_phone,
    'full_name', v_name,
    'invite_code', v_code,
    'room_no', '—',
    'seat_no', '—',
    'email_verified', false,
    'phone_verified', false
  );

  insert into auth.users(
    id, instance_id, aud, role, email, encrypted_password,
    email_confirmed_at, raw_app_meta_data, raw_user_meta_data,
    confirmation_token, recovery_token, email_change_token_new, email_change,
    phone_change, phone_change_token, reauthentication_token,
    is_sso_user, is_anonymous, created_at, updated_at
  ) values (
    v_id, '00000000-0000-0000-0000-000000000000', 'authenticated', 'authenticated',
    v_email, extensions.crypt(p_password, extensions.gen_salt('bf', 10)),
    now(), '{"provider":"email","providers":["email"]}'::jsonb, v_meta,
    '', '', '', '', '', '', '', false, false, now(), now()
  );

  insert into auth.identities(provider_id, user_id, identity_data, provider, created_at, updated_at)
    values (v_id::text, v_id, v_meta, 'email', now(), now());

  update public.profiles set must_change_password = true where id = v_id;
  select member_code into v_member_code from public.profiles where id = v_id;

  perform public.write_audit(auth.uid(), 'ACCOUNT_CREATE', 'profile', v_id::text, null,
    jsonb_build_object('role', p_role, 'phone', v_phone), trim(p_reason));

  return jsonb_build_object('id', v_id, 'member_code', v_member_code, 'phone', v_phone, 'role', p_role);
end $function$;

revoke all on function public.developer_create_account(text, text, text, public.user_role, text) from public;
revoke all on function public.developer_create_account(text, text, text, public.user_role, text) from anon;
grant execute on function public.developer_create_account(text, text, text, public.user_role, text) to authenticated;
