-- MyMess.X migration 0007: developer-only system controls
-- Moves system-level controls from main admin to developer only:
-- role changes, admin invite codes, admin suspend, admin/main-admin password
-- reset, audit log + AUDIT report, leaderboard/headline/mess settings,
-- due limits, seat rent, rice policy, month close/reopen.
-- Guardian-waiver invite codes stay with main admin (owner decision 2026-12-06).
-- Daily operations (payments, bills, duty, notices, member management) unchanged.

CREATE OR REPLACE FUNCTION public.set_app_setting(p_key text, p_value jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_old jsonb;
begin
  if not public.is_developer() then raise exception 'forbidden'; end if;
  if p_key not in ('mess_name','max_members','max_admins','leaderboard_enabled') then raise exception 'unknown_setting'; end if;
  if p_key = 'leaderboard_enabled' and jsonb_typeof(p_value) <> 'boolean' then raise exception 'invalid_value'; end if;
  if p_key in ('max_members','max_admins') and (jsonb_typeof(p_value) <> 'number' or (p_value #>> '{}')::numeric not between 1 and 100) then raise exception 'invalid_value'; end if;
  if p_key = 'mess_name' and (jsonb_typeof(p_value) <> 'string' or char_length(trim(p_value #>> '{}')) not between 1 and 60) then raise exception 'invalid_value'; end if;
  select value into v_old from public.app_settings where key = p_key;
  insert into public.app_settings(key, value, updated_by, updated_at) values (p_key, p_value, auth.uid(), now())
    on conflict (key) do update set value = excluded.value, updated_by = excluded.updated_by, updated_at = now();
  perform public.write_audit(auth.uid(), 'SETTING_CHANGE', 'app_setting', p_key, to_jsonb(v_old), p_value, null);
end $function$;

CREATE OR REPLACE FUNCTION public.set_due_policy(p_warning bigint, p_critical bigint, p_suspend boolean, p_notify boolean, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_old jsonb; r record;
begin
  if not public.is_developer() then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  if p_warning is null or p_critical is null or p_warning < 0 or p_critical < 0 or p_warning > 100000000 or p_critical > 100000000 then raise exception 'invalid_value'; end if;
  if p_warning > 0 and p_critical > 0 and p_critical <= p_warning then raise exception 'invalid_value'; end if;
  if coalesce(p_suspend, false) and p_critical = 0 then raise exception 'invalid_value'; end if;
  v_old := public.get_due_policy();
  insert into public.app_settings(key, value, updated_by, updated_at) values
    ('due_warning_minor', to_jsonb(p_warning), auth.uid(), now()),
    ('due_critical_minor', to_jsonb(p_critical), auth.uid(), now()),
    ('due_suspend_enabled', to_jsonb(coalesce(p_suspend, false)), auth.uid(), now()),
    ('due_notify_enabled', to_jsonb(coalesce(p_notify, true)), auth.uid(), now())
    on conflict (key) do update set value = excluded.value, updated_by = excluded.updated_by, updated_at = now();
  perform public.write_audit(auth.uid(), 'DUE_POLICY_SET', 'app_setting', 'due_policy', v_old, public.get_due_policy(), trim(p_reason));
  for r in select id from public.profiles where role = 'MEMBER' loop
    perform public.evaluate_due(r.id);
  end loop;
end $function$;

CREATE OR REPLACE FUNCTION public.set_rice_policy(p_grams bigint, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_old text;
begin
  if not public.is_developer() then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  if p_grams is null or p_grams < 0 or p_grams > 1000000 then raise exception 'invalid_value'; end if;
  select value #>> '{}' into v_old from public.app_settings where key = 'rice_required_grams';
  insert into public.app_settings(key, value, updated_by, updated_at) values ('rice_required_grams', to_jsonb(p_grams), auth.uid(), now())
    on conflict (key) do update set value = excluded.value, updated_by = excluded.updated_by, updated_at = now();
  perform public.write_audit(auth.uid(), 'RICE_POLICY_SET', 'app_setting', 'rice_required_grams',
    jsonb_build_object('grams', v_old), jsonb_build_object('grams', p_grams), trim(p_reason));
end $function$;

CREATE OR REPLACE FUNCTION public.set_seat_rent_policy(p_daily_minor bigint, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_old text;
begin
  if not public.is_developer() then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  if p_daily_minor is null or p_daily_minor < 0 or p_daily_minor > 1000000 then raise exception 'invalid_value'; end if;
  select value #>> '{}' into v_old from public.app_settings where key = 'seat_rent_daily_minor';
  insert into public.app_settings(key, value, updated_by, updated_at) values ('seat_rent_daily_minor', to_jsonb(p_daily_minor), auth.uid(), now())
    on conflict (key) do update set value = excluded.value, updated_by = excluded.updated_by, updated_at = now();
  perform public.write_audit(auth.uid(), 'RENT_POLICY_SET', 'app_setting', 'seat_rent_daily_minor', jsonb_build_object('daily_minor', v_old),
    jsonb_build_object('daily_minor', p_daily_minor), trim(p_reason));
end $function$;

CREATE OR REPLACE FUNCTION public.close_month(p_month date, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_m date := date_trunc('month', p_month)::date; v_block text; v_snap jsonb; r record;
begin
  if not public.is_developer() then raise exception 'forbidden'; end if;
  v_block := public.month_close_blocker(v_m);
  if v_block is not null then raise exception '%', v_block; end if;
  v_snap := jsonb_build_object(
    'mess', public.get_transparency('MESS', v_m), 'utility', public.get_transparency('UTILITY', v_m),
    'member_balances', coalesce((select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.full_name, 'code', p.member_code,
        'mess_minor', coalesce((select sum(amount_minor) from public.ledger_entries l where l.member_id = p.id and l.book = 'MESS' and l.period_month <= v_m), 0),
        'utility_minor', coalesce((select sum(amount_minor) from public.ledger_entries l where l.member_id = p.id and l.book = 'UTILITY' and l.period_month <= v_m), 0))
        order by p.member_code) from public.profiles p where p.role = 'MEMBER'), '[]'::jsonb));
  insert into public.month_locks(month, closed_by, note, snapshot) values (v_m, auth.uid(), nullif(trim(coalesce(p_note, '')), ''), v_snap);
  insert into public.month_lock_events(month, action, actor_id, reason) values (v_m, 'CLOSE', auth.uid(), nullif(trim(coalesce(p_note, '')), ''));
  perform public.write_audit(auth.uid(), 'MONTH_CLOSE', 'month', to_char(v_m, 'YYYY-MM'), null, null, nullif(trim(coalesce(p_note, '')), ''));
  for r in select id from public.profiles where role in ('ADMIN','MAIN_ADMIN') and status = 'ACTIVE' and id <> auth.uid() loop
    perform public.notify(r.id, 'STATUS', 'IMPORTANT', 'মাস বন্ধ করা হয়েছে', to_char(v_m, 'YYYY-MM') || ' মাসের হিসাব বন্ধ (তালাবদ্ধ) করা হয়েছে।', null, auth.uid());
  end loop;
end $function$;

CREATE OR REPLACE FUNCTION public.reopen_month(p_month date, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_m date := date_trunc('month', p_month)::date; r record;
begin
  if not public.is_developer() then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  if not exists (select 1 from public.month_locks where month = v_m) then raise exception 'not_found'; end if;
  if exists (select 1 from public.month_locks where month > v_m) then raise exception 'later_month_closed'; end if;
  delete from public.month_locks where month = v_m;
  insert into public.month_lock_events(month, action, actor_id, reason) values (v_m, 'REOPEN', auth.uid(), trim(p_reason));
  perform public.write_audit(auth.uid(), 'MONTH_REOPEN', 'month', to_char(v_m, 'YYYY-MM'), null, null, trim(p_reason));
  for r in select id from public.profiles where role in ('ADMIN','MAIN_ADMIN') and status = 'ACTIVE' and id <> auth.uid() loop
    perform public.notify(r.id, 'STATUS', 'IMPORTANT', 'বন্ধ মাস আবার খোলা হয়েছে', to_char(v_m, 'YYYY-MM') || ' মাস আবার খোলা হয়েছে। কারণ: ' || trim(p_reason), null, auth.uid());
  end loop;
end $function$;

CREATE OR REPLACE FUNCTION public.get_audit_logs(p_limit integer DEFAULT 50, p_before bigint DEFAULT NULL::bigint, p_action text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_lim int := greatest(1, least(coalesce(p_limit, 50), 100));
begin
  if not public.is_developer() then raise exception 'forbidden'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', a.id,
      'at_local', to_char(a.created_at at time zone 'Asia/Dhaka', 'YYYY-MM-DD HH24:MI'),
      'actor_name', (select full_name from public.profiles where id = a.actor_id),
      'action', a.action, 'target_type', a.target_type,
      'target_name', case when a.target_type = 'profile' and a.target_id ~ '^[0-9a-f-]{36}$'
                          then (select full_name from public.profiles where id = a.target_id::uuid) else null end,
      'reason', a.reason, 'old_value', left(a.old_value::text, 300), 'new_value', left(a.new_value::text, 300)) order by a.id desc)
    from (select * from public.audit_logs where (p_before is null or id < p_before) and (p_action is null or action = p_action)
          order by id desc limit v_lim) a), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.get_audit_actions()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_developer() then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('action', action, 'count', c) order by c desc)
                   from (select action, count(*) as c from public.audit_logs group by action) x), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.set_member_role(p_target uuid, p_role user_role, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_old public.user_role;
begin
  if not public.is_developer() then raise exception 'forbidden'; end if;
  if p_target = auth.uid() then raise exception 'cannot_change_self'; end if;
  if p_role = 'MAIN_ADMIN' then raise exception 'use_transfer'; end if;
  if p_role = 'DEVELOPER' then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  select role into v_old from public.profiles where id = p_target for update;
  if not found then raise exception 'not_found'; end if;
  if p_role = 'ADMIN' and v_old <> 'ADMIN'
     and (select count(*) from public.profiles where role = 'ADMIN') >= public.setting_int('max_admins', 5) then
    raise exception 'admin_limit';
  end if;
  if p_role = 'ADMIN' and v_old = 'MEMBER'
     and coalesce((select sum(amount_minor) from public.ledger_entries where member_id = p_target), 0) <> 0 then
    raise exception 'clear_balance_first';
  end if;
  update public.profiles set role = p_role where id = p_target;
  perform public.write_audit(auth.uid(), 'ROLE_CHANGE', 'profile', p_target::text,
    jsonb_build_object('role', v_old), jsonb_build_object('role', p_role), trim(p_reason));
end $function$;

CREATE OR REPLACE FUNCTION public.set_headline(p_text text, p_enabled boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_old jsonb;
begin
  if not public.is_developer() then raise exception 'forbidden'; end if;
  if p_text is null or char_length(trim(p_text)) > 200 then raise exception 'invalid_value'; end if;
  if coalesce(p_enabled, false) and char_length(trim(p_text)) = 0 then raise exception 'invalid_value'; end if;
  v_old := public.get_headline();
  insert into public.app_settings(key, value, updated_by, updated_at) values
    ('headline_text', to_jsonb(trim(p_text)), auth.uid(), now()),
    ('headline_enabled', to_jsonb(coalesce(p_enabled, false)), auth.uid(), now())
    on conflict (key) do update set value = excluded.value, updated_by = excluded.updated_by, updated_at = now();
  perform public.write_audit(auth.uid(), 'HEADLINE_SET', 'app_setting', 'headline', v_old,
    jsonb_build_object('enabled', coalesce(p_enabled, false), 'text', trim(p_text)), null);
end $function$;

CREATE OR REPLACE FUNCTION public.create_invite_code(p_role user_role DEFAULT 'MEMBER'::user_role, p_waive_guardian boolean DEFAULT false)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_code text;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  if p_role in ('MAIN_ADMIN','DEVELOPER') then raise exception 'forbidden'; end if;
  if p_role = 'ADMIN' and not public.is_developer() then raise exception 'forbidden'; end if;
  if coalesce(p_waive_guardian, false) and not public.is_main_admin() then raise exception 'forbidden'; end if;
  v_code := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 10));
  insert into public.invite_codes(code, role, created_by, expires_at, guardian_waived)
    values (v_code, p_role, auth.uid(), now() + interval '7 days', coalesce(p_waive_guardian, false));
  perform public.write_audit(auth.uid(), 'INVITE_CREATE', 'invite_code', left(v_code, 3) || '***', null,
    jsonb_build_object('role', p_role, 'guardian_waived', coalesce(p_waive_guardian, false)), null);
  return v_code;
end $function$;

CREATE OR REPLACE FUNCTION public.admin_reset_password(p_target uuid, p_new_password text, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public', 'extensions', 'auth'
AS $function$
declare v_role public.user_role;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  if p_target = auth.uid() then raise exception 'forbidden'; end if;
  select role into v_role from public.profiles where id = p_target;
  if not found then raise exception 'not_found'; end if;
  if v_role <> 'MEMBER' and not public.is_developer() then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  if p_new_password is null or char_length(p_new_password) < 8 or char_length(p_new_password) > 72 then raise exception 'invalid_password'; end if;
  if (select count(*) from public.audit_logs where actor_id = auth.uid() and action = 'PASSWORD_RESET' and created_at > now() - interval '1 hour') >= 5 then
    raise exception 'too_many_requests';
  end if;
  update auth.users set encrypted_password = extensions.crypt(p_new_password, extensions.gen_salt('bf', 10)), updated_at = now() where id = p_target;
  delete from auth.sessions where user_id = p_target;
  update public.profiles set must_change_password = true where id = p_target;
  -- The password itself is never written to the audit log.
  perform public.write_audit(auth.uid(), 'PASSWORD_RESET', 'profile', p_target::text, null, jsonb_build_object('must_change_password', true), trim(p_reason));
end $function$;

CREATE OR REPLACE FUNCTION public.set_member_status(p_target uuid, p_status account_status, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_actor public.user_role := public.app_role(); v_old public.profiles%rowtype;
begin
  if v_actor is null or v_actor = 'MEMBER' then raise exception 'forbidden'; end if;
  if p_target = auth.uid() then raise exception 'cannot_change_self'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  select * into v_old from public.profiles where id = p_target for update;
  if not found then raise exception 'not_found'; end if;
  if v_old.role in ('MAIN_ADMIN','DEVELOPER') then raise exception 'forbidden'; end if;
  if v_old.role = 'ADMIN' and v_actor <> 'DEVELOPER' then raise exception 'forbidden'; end if;
  update public.profiles set status = p_status where id = p_target;
  perform public.write_audit(auth.uid(), 'STATUS_CHANGE', 'profile', p_target::text,
    jsonb_build_object('status', v_old.status), jsonb_build_object('status', p_status), trim(p_reason));
end $function$;

CREATE OR REPLACE FUNCTION public.log_report_export(p_kind text, p_month date)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  if not public.setting_bool('feature_reports', true) and not public.is_developer() then raise exception 'feature_disabled'; end if;
  if p_kind is null or p_kind not in ('MEMBERS','CASH_MESS','CASH_UTILITY','FINES','DUTY','MEAL_OFF','RICE','AUDIT') then raise exception 'invalid_value'; end if;
  if p_kind = 'AUDIT' and not public.is_developer() then raise exception 'forbidden'; end if;
  perform public.write_audit(auth.uid(), 'REPORT_EXPORT', 'report', p_kind, null, jsonb_build_object('month', p_month), null);
end $function$;
