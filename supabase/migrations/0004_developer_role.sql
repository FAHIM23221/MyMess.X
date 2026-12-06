-- MyMess.X migration 0004: DEVELOPER role + developer panel backend
-- Run the ALTER TYPE statement FIRST, on its own, before the rest of this file
-- (PostgreSQL cannot use a new enum value in the transaction that adds it).

alter type public.user_role add value if not exists 'DEVELOPER';

-- Role helpers: DEVELOPER sits above MAIN_ADMIN and passes every admin check.
create or replace function public.is_developer()
 returns boolean
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  select coalesce(public.app_role() = 'DEVELOPER', false)
$function$;

create or replace function public.is_admin()
 returns boolean
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  select coalesce(public.app_role() in ('ADMIN','MAIN_ADMIN','DEVELOPER'), false)
$function$;

create or replace function public.is_main_admin()
 returns boolean
 language sql
 stable security definer
 set search_path to 'public'
as $function$
  select coalesce(public.app_role() in ('MAIN_ADMIN','DEVELOPER'), false)
$function$;

-- Protect DEVELOPER rows like MAIN_ADMIN rows; DEVELOPER grants/revokes and
-- main-admin appointments happen only inside developer RPCs (flag-guarded).
create or replace function public.tg_protect_main_admin()
 returns trigger
 language plpgsql
 set search_path to 'public'
as $function$
begin
  if tg_op = 'DELETE' then
    if old.role in ('MAIN_ADMIN','DEVELOPER') then raise exception 'main_admin_protected'; end if;
    return old;
  end if;
  if old.role in ('MAIN_ADMIN','DEVELOPER') and new.status <> 'ACTIVE' then
    raise exception 'main_admin_protected';
  end if;
  if old.role = 'DEVELOPER' and new.role <> 'DEVELOPER'
     and coalesce(current_setting('app.developer_change', true), '') <> 'on' then
    raise exception 'developer_protected';
  end if;
  if new.role = 'DEVELOPER' and old.role <> 'DEVELOPER'
     and coalesce(current_setting('app.developer_change', true), '') <> 'on' then
    raise exception 'developer_protected';
  end if;
  if coalesce(current_setting('app.main_admin_transfer', true), '') <> 'on'
     and coalesce(current_setting('app.developer_change', true), '') <> 'on' then
    if old.role = 'MAIN_ADMIN' and new.role <> 'MAIN_ADMIN' then
      raise exception 'main_admin_protected';
    end if;
    if new.role = 'MAIN_ADMIN' and old.role <> 'MAIN_ADMIN' then
      raise exception 'main_admin_protected';
    end if;
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.set_member_role(p_target uuid, p_role user_role, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_old public.user_role;
begin
  if not public.is_main_admin() then raise exception 'forbidden'; end if;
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
end $function$
;

create or replace function public.transfer_main_admin(p_target uuid, p_reason text)
 returns void
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_me uuid := auth.uid();
  v_target public.profiles%rowtype;
begin
  if not public.is_main_admin() then raise exception 'forbidden'; end if;
  if (select role from public.profiles where id = v_me) <> 'MAIN_ADMIN' then raise exception 'forbidden'; end if;
  if p_target = v_me then raise exception 'cannot_change_self'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;

  perform 1 from public.profiles where id = v_me for update;
  select * into v_target from public.profiles where id = p_target for update;
  if not found then raise exception 'not_found'; end if;
  if v_target.status <> 'ACTIVE' then raise exception 'target_not_active'; end if;
  if v_target.role = 'MEMBER'
     and coalesce((select sum(amount_minor) from public.ledger_entries where member_id = p_target), 0) <> 0 then
    raise exception 'clear_balance_first';
  end if;

  perform set_config('app.main_admin_transfer', 'on', true);
  update public.profiles set role = 'MAIN_ADMIN' where id = p_target;
  update public.profiles set role = 'ADMIN' where id = v_me;

  perform public.write_audit(v_me, 'MAIN_ADMIN_TRANSFER', 'profile', p_target::text,
    jsonb_build_object('role', v_target.role), jsonb_build_object('role', 'MAIN_ADMIN'), trim(p_reason));
  perform public.write_audit(v_me, 'ROLE_CHANGE', 'profile', v_me::text,
    jsonb_build_object('role', 'MAIN_ADMIN'), jsonb_build_object('role', 'ADMIN'), trim(p_reason));
end $function$;



-- Developer appoints/replaces the main admin (previous one becomes ADMIN).
create or replace function public.developer_set_main_admin(p_target uuid, p_reason text)
 returns void
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_me uuid := auth.uid();
  v_target public.profiles%rowtype;
  v_prev uuid;
begin
  if not public.is_developer() then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  select * into v_target from public.profiles where id = p_target for update;
  if not found then raise exception 'not_found'; end if;
  if v_target.status <> 'ACTIVE' then raise exception 'target_not_active'; end if;
  if v_target.role = 'DEVELOPER' then raise exception 'developer_protected'; end if;
  if v_target.role = 'MAIN_ADMIN' then raise exception 'already_main_admin'; end if;
  if v_target.role = 'MEMBER'
     and coalesce((select sum(amount_minor) from public.ledger_entries where member_id = p_target), 0) <> 0 then
    raise exception 'clear_balance_first';
  end if;
  select id into v_prev from public.profiles where role = 'MAIN_ADMIN' and id <> p_target limit 1;
  perform set_config('app.developer_change', 'on', true);
  if v_prev is not null then
    update public.profiles set role = 'ADMIN' where id = v_prev;
    perform public.write_audit(v_me, 'ROLE_CHANGE', 'profile', v_prev::text,
      jsonb_build_object('role', 'MAIN_ADMIN'), jsonb_build_object('role', 'ADMIN'), trim(p_reason));
  end if;
  update public.profiles set role = 'MAIN_ADMIN' where id = p_target;
  perform public.write_audit(v_me, 'MAIN_ADMIN_APPOINT', 'profile', p_target::text,
    jsonb_build_object('role', v_target.role), jsonb_build_object('role', 'MAIN_ADMIN'), trim(p_reason));
end $function$;

-- Developer grants/revokes the DEVELOPER role (revoke lands on ADMIN).
create or replace function public.developer_set_developer(p_target uuid, p_grant boolean, p_reason text)
 returns void
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_me uuid := auth.uid();
  v_target public.profiles%rowtype;
begin
  if not public.is_developer() then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  select * into v_target from public.profiles where id = p_target for update;
  if not found then raise exception 'not_found'; end if;
  if v_target.status <> 'ACTIVE' then raise exception 'target_not_active'; end if;
  if p_grant then
    if v_target.role = 'DEVELOPER' then raise exception 'already_developer'; end if;
    perform set_config('app.developer_change', 'on', true);
    update public.profiles set role = 'DEVELOPER' where id = p_target;
    perform public.write_audit(v_me, 'DEVELOPER_GRANT', 'profile', p_target::text,
      jsonb_build_object('role', v_target.role), jsonb_build_object('role', 'DEVELOPER'), trim(p_reason));
  else
    if v_target.role <> 'DEVELOPER' then raise exception 'not_developer'; end if;
    if (select count(*) from public.profiles where role = 'DEVELOPER' and status = 'ACTIVE') <= 1 then
      raise exception 'last_developer';
    end if;
    perform set_config('app.developer_change', 'on', true);
    update public.profiles set role = 'ADMIN' where id = p_target;
    perform public.write_audit(v_me, 'DEVELOPER_REVOKE', 'profile', p_target::text,
      jsonb_build_object('role', 'DEVELOPER'), jsonb_build_object('role', 'ADMIN'), trim(p_reason));
  end if;
end $function$;

-- Developer-only app settings (maintenance, feature toggles, support, updates).
insert into public.app_settings(key, value) values
  ('maintenance_enabled', 'false'::jsonb),
  ('maintenance_message', '"রক্ষণাবেক্ষণ চলছে। কিছুক্ষণ পরে আবার চেষ্টা করুন।"'::jsonb),
  ('feature_chat', 'true'::jsonb),
  ('feature_feedback', 'true'::jsonb),
  ('feature_reports', 'true'::jsonb),
  ('feature_notices', 'true'::jsonb),
  ('support_whatsapp', '""'::jsonb),
  ('support_email', '""'::jsonb),
  ('min_version_user', '0'::jsonb),
  ('min_version_admin', '0'::jsonb),
  ('update_url', '""'::jsonb),
  ('announcement_text', '""'::jsonb),
  ('announcement_enabled', 'false'::jsonb)
on conflict (key) do nothing;

create or replace function public.developer_update_settings(p_settings jsonb)
 returns void
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
declare
  v_me uuid := auth.uid();
  v_key text;
  v_val jsonb;
  v_old jsonb;
begin
  if not public.is_developer() then raise exception 'forbidden'; end if;
  if p_settings is null or jsonb_typeof(p_settings) <> 'object' then raise exception 'invalid_value'; end if;
  for v_key, v_val in select key, value from jsonb_each(p_settings) loop
    if v_key in ('maintenance_enabled','feature_chat','feature_feedback','feature_reports','feature_notices','announcement_enabled') then
      if jsonb_typeof(v_val) <> 'boolean' then raise exception 'invalid_value'; end if;
    elsif v_key in ('min_version_user','min_version_admin') then
      if jsonb_typeof(v_val) <> 'number' or (v_val #>> '{}')::numeric not between 0 and 10000 then raise exception 'invalid_value'; end if;
    elsif v_key in ('maintenance_message','support_whatsapp','support_email','update_url','announcement_text') then
      if jsonb_typeof(v_val) <> 'string' or char_length(v_val #>> '{}') > 500 then raise exception 'invalid_value'; end if;
    else
      raise exception 'unknown_setting';
    end if;
    select value into v_old from public.app_settings where key = v_key;
    insert into public.app_settings(key, value) values (v_key, v_val)
      on conflict (key) do update set value = excluded.value;
    perform public.write_audit(v_me, 'DEVELOPER_SETTING', 'app_settings', v_key, v_old, v_val, null);
  end loop;
end $function$;

-- Developer dashboard numbers.
create or replace function public.developer_stats()
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
declare v_month date := date_trunc('month', public.mess_today())::date;
begin
  if not public.is_developer() then raise exception 'forbidden'; end if;
  return jsonb_build_object(
    'members_active', (select count(*) from public.profiles where status = 'ACTIVE'),
    'members_total', (select count(*) from public.profiles),
    'admins', (select count(*) from public.profiles where role = 'ADMIN' and status = 'ACTIVE'),
    'main_admins', (select count(*) from public.profiles where role = 'MAIN_ADMIN' and status = 'ACTIVE'),
    'developers', (select count(*) from public.profiles where role = 'DEVELOPER' and status = 'ACTIVE'),
    'month_ledger_minor', coalesce((select sum(amount_minor) from public.ledger_entries where entry_date >= v_month), 0),
    'fines_month_minor', coalesce((select sum(amount_minor) from public.fines where fine_date >= v_month), 0),
    'messages_total', (select count(*) from public.messages),
    'audit_total', (select count(*) from public.audit_logs),
    'feedback_total', (select count(*) from public.feedback)
  );
end $function$;

-- Report exports: accept the new CSV kinds and honour the reports toggle.
create or replace function public.log_report_export(p_kind text, p_month date)
 returns void
 language plpgsql
 security definer
 set search_path to 'public'
as $function$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  if not public.setting_bool('feature_reports', true) and not public.is_developer() then raise exception 'feature_disabled'; end if;
  if p_kind is null or p_kind not in ('MEMBERS','CASH_MESS','CASH_UTILITY','FINES','DUTY','MEAL_OFF','RICE','AUDIT') then raise exception 'invalid_value'; end if;
  perform public.write_audit(auth.uid(), 'REPORT_EXPORT', 'report', p_kind, null, jsonb_build_object('month', p_month), null);
end $function$;

revoke execute on function public.is_developer() from public, anon;
grant execute on function public.is_developer() to authenticated;
revoke execute on function public.developer_set_main_admin(uuid, text) from public, anon;
grant execute on function public.developer_set_main_admin(uuid, text) to authenticated;
revoke execute on function public.developer_set_developer(uuid, boolean, text) from public, anon;
grant execute on function public.developer_set_developer(uuid, boolean, text) to authenticated;
revoke execute on function public.developer_update_settings(jsonb) from public, anon;
grant execute on function public.developer_update_settings(jsonb) to authenticated;
revoke execute on function public.developer_stats() from public, anon;
grant execute on function public.developer_stats() to authenticated;

CREATE OR REPLACE FUNCTION public.send_message(p_conversation uuid, p_id uuid, p_body text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_body text := trim(coalesce(p_body, '')); m public.messages%rowtype;
begin
  if not public.setting_bool('feature_chat', true) and not public.is_developer() then raise exception 'feature_disabled'; end if;
  if not public.chat_can_access(p_conversation) then raise exception 'forbidden'; end if;
  if p_id is null then raise exception 'request_id_required'; end if;
  select * into m from public.messages where id = p_id;
  if found then
    if m.sender_id = auth.uid() and m.conversation_id = p_conversation then return public.msg_json(m); end if;
    raise exception 'duplicate_id';
  end if;
  if char_length(v_body) < 1 or char_length(v_body) > 1000 then raise exception 'invalid_body'; end if;
  if (select count(*) from public.messages where sender_id = auth.uid() and created_at > now() - interval '1 minute') >= 30 then raise exception 'too_many_requests'; end if;
  insert into public.messages(id, conversation_id, sender_id, body) values (p_id, p_conversation, auth.uid(), v_body) returning * into m;
  delete from public.chat_typing where conversation_id = p_conversation and user_id = auth.uid();
  insert into public.conversation_reads(conversation_id, user_id, last_read_at) values (p_conversation, auth.uid(), now())
    on conflict (conversation_id, user_id) do update set last_read_at = now();
  return public.msg_json(m);
end $function$
;

CREATE OR REPLACE FUNCTION public.submit_feedback(p_kind text, p_topic text, p_body text, p_token_hash text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid; v_today date := public.mess_today(); v_n int; r record;
begin
  if not public.setting_bool('feature_feedback', true) then raise exception 'feature_disabled'; end if;
  if public.app_role() is distinct from 'MEMBER' then raise exception 'forbidden'; end if;
  if p_token_hash is null or p_token_hash !~ '^[0-9a-f]{64}$' then raise exception 'invalid_value'; end if;
  select id into v_id from public.feedback where token_hash = p_token_hash;
  if found then return jsonb_build_object('id', v_id); end if;  -- a retry never uses up the daily limit
  if p_kind not in ('SUGGESTION','COMPLAINT') or p_topic not in ('FOOD','CLEANLINESS','BILLS','BEHAVIOR','OTHER') then raise exception 'invalid_value'; end if;
  if p_body is null or char_length(trim(p_body)) < 10 or char_length(trim(p_body)) > 1000 then raise exception 'invalid_body'; end if;
  insert into public.feedback_quota(user_id, day, n) values (auth.uid(), v_today, 0) on conflict do nothing;
  update public.feedback_quota set n = n + 1 where user_id = auth.uid() and day = v_today returning n into v_n;
  if v_n > 3 then raise exception 'too_many_requests'; end if;
  insert into public.feedback(kind, topic, body, token_hash) values (p_kind, p_topic, trim(p_body), p_token_hash) returning id into v_id;
  for r in select id from public.profiles where role in ('ADMIN','MAIN_ADMIN') and status = 'ACTIVE' loop
    perform public.notify(r.id, 'FEEDBACK', 'NORMAL', case when p_kind = 'COMPLAINT' then 'নতুন নামহীন অভিযোগ' else 'নতুন নামহীন পরামর্শ' end,
      'পরামর্শ ও অভিযোগ পাতায় একটি নতুন লেখা এসেছে।', v_id, null);
  end loop;
  return jsonb_build_object('id', v_id);
end $function$
;

CREATE OR REPLACE FUNCTION public.create_notice(p_title text, p_body text, p_level text, p_audience text, p_request_id uuid, p_type text DEFAULT 'NORMAL'::text, p_popup boolean DEFAULT false, p_department text DEFAULT 'GENERAL'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid; v_count int := 0; r record; v_level text; v_kind text; v_popup boolean; v_admin boolean := public.is_admin();
        v_dept text := coalesce(p_department, 'GENERAL');
begin
  if not public.setting_bool('feature_notices', true) and not public.is_developer() then raise exception 'feature_disabled'; end if;
  if not public.can_publish_notice() then raise exception 'forbidden'; end if;
  if p_request_id is null then raise exception 'request_id_required'; end if;
  select id into v_id from public.notices where client_request_id = p_request_id and created_by = auth.uid();
  if found then
    select count(*) into v_count from public.notifications where ref_id = v_id and kind in ('NOTICE','MEETING');
    return jsonb_build_object('notice_id', v_id, 'recipients', v_count);
  end if;
  if p_title is null or char_length(trim(p_title)) not between 1 and 120 then raise exception 'invalid_title'; end if;
  if p_body is null or char_length(trim(p_body)) not between 1 and 1000 then raise exception 'invalid_body'; end if;
  if p_level not in ('NORMAL','IMPORTANT','EMERGENCY') or p_audience not in ('MEMBERS','ADMINS','EVERYONE')
     or p_type not in ('NORMAL','EMERGENCY_MEETING') or v_dept not in ('GENERAL','MEAL','BILL') then raise exception 'invalid_value'; end if;
  if not v_admin then
    if p_audience <> 'MEMBERS' then raise exception 'forbidden'; end if;
    if p_type = 'EMERGENCY_MEETING' then
      if not exists (select 1 from public.manager_roles m where m.user_id = auth.uid() and m.active and m.can_meeting_notice) then
        raise exception 'forbidden'; end if;
    else
      if p_level = 'EMERGENCY' then raise exception 'forbidden'; end if;
      if v_dept = 'GENERAL' then
        if not exists (select 1 from public.manager_roles m where m.user_id = auth.uid() and m.active and m.can_general_notice) then
          raise exception 'forbidden'; end if;
      elsif not public.is_manager(v_dept) then
        raise exception 'forbidden';
      end if;
    end if;
  end if;
  if (select count(*) from public.notices where created_by = auth.uid() and created_at > now() - interval '1 day') >= 30 then
    raise exception 'too_many_requests';
  end if;
  v_kind := case when p_type = 'EMERGENCY_MEETING' then 'MEETING' else 'NOTICE' end;
  v_level := case when p_type = 'EMERGENCY_MEETING' then 'EMERGENCY' else p_level end;
  v_popup := coalesce(p_popup, false) or p_type = 'EMERGENCY_MEETING';
  insert into public.notices(title, body, level, audience, created_by, client_request_id, notice_type, show_popup, department)
    values (trim(p_title), trim(p_body), v_level, p_audience, auth.uid(), p_request_id, p_type, v_popup, v_dept)
    on conflict (client_request_id) do nothing
    returning id into v_id;
  if v_id is null then raise exception 'duplicate_request'; end if;
  for r in select id from public.profiles
           where status = 'ACTIVE' and id <> auth.uid()
             and ((p_audience = 'MEMBERS' and role = 'MEMBER')
               or (p_audience = 'ADMINS' and role in ('ADMIN','MAIN_ADMIN'))
               or p_audience = 'EVERYONE') loop
    if v_kind = 'NOTICE' and exists (select 1 from public.notification_prefs where user_id = r.id and 'NOTICE' = any(muted_kinds)) then continue; end if;
    insert into public.notifications(user_id, kind, level, title, body, ref_id, created_by, popup, department)
      values (r.id, v_kind, v_level, trim(p_title), trim(p_body), v_id, auth.uid(), v_popup, v_dept);
    v_count := v_count + 1;
  end loop;
  perform public.write_audit(auth.uid(), 'NOTICE_CREATE', 'notice', v_id::text, null,
    jsonb_build_object('level', v_level, 'type', p_type, 'popup', v_popup, 'audience', p_audience, 'department', v_dept, 'recipients', v_count), null);
  return jsonb_build_object('notice_id', v_id, 'recipients', v_count);
end $function$
;

CREATE OR REPLACE FUNCTION public.schedule_notice(p_title text, p_body text, p_level text, p_audience text, p_request_id uuid, p_type text, p_popup boolean, p_department text, p_scheduled_at timestamp with time zone)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid; v_level text; v_popup boolean; v_admin boolean := public.is_admin(); v_dept text := coalesce(p_department, 'GENERAL');
begin
  if not public.setting_bool('feature_notices', true) and not public.is_developer() then raise exception 'feature_disabled'; end if;
  if not public.can_publish_notice() then raise exception 'forbidden'; end if;
  if p_request_id is null then raise exception 'request_id_required'; end if;
  select id into v_id from public.scheduled_notices where client_request_id = p_request_id and created_by = auth.uid();
  if found then return v_id; end if;
  if p_title is null or char_length(trim(p_title)) not between 1 and 120 then raise exception 'invalid_title'; end if;
  if p_body is null or char_length(trim(p_body)) not between 1 and 1000 then raise exception 'invalid_body'; end if;
  if p_level not in ('NORMAL','IMPORTANT','EMERGENCY') or p_audience not in ('MEMBERS','ADMINS','EVERYONE')
     or p_type not in ('NORMAL','EMERGENCY_MEETING') or v_dept not in ('GENERAL','MEAL','BILL') then raise exception 'invalid_value'; end if;
  if p_scheduled_at is null or p_scheduled_at < now() + interval '2 minutes' or p_scheduled_at > now() + interval '90 days' then
    raise exception 'invalid_date';
  end if;
  if not v_admin then
    if p_audience <> 'MEMBERS' then raise exception 'forbidden'; end if;
    if p_type = 'EMERGENCY_MEETING' then
      if not exists (select 1 from public.manager_roles m where m.user_id = auth.uid() and m.active and m.can_meeting_notice) then raise exception 'forbidden'; end if;
    else
      if p_level = 'EMERGENCY' then raise exception 'forbidden'; end if;
      if v_dept = 'GENERAL' then
        if not exists (select 1 from public.manager_roles m where m.user_id = auth.uid() and m.active and m.can_general_notice) then raise exception 'forbidden'; end if;
      elsif not public.is_manager(v_dept) then raise exception 'forbidden';
      end if;
    end if;
  end if;
  if (select count(*) from public.scheduled_notices where created_by = auth.uid() and status = 'PENDING') >= 20 then raise exception 'too_many_requests'; end if;
  v_level := case when p_type = 'EMERGENCY_MEETING' then 'EMERGENCY' else p_level end;
  v_popup := coalesce(p_popup, false) or p_type = 'EMERGENCY_MEETING';
  insert into public.scheduled_notices(title, body, level, audience, notice_type, show_popup, department, scheduled_at, created_by, client_request_id)
    values (trim(p_title), trim(p_body), v_level, p_audience, p_type, v_popup, v_dept, p_scheduled_at, auth.uid(), p_request_id)
    on conflict (client_request_id) do nothing returning id into v_id;
  if v_id is null then raise exception 'duplicate_request'; end if;
  perform public.write_audit(auth.uid(), 'NOTICE_SCHEDULE', 'scheduled_notice', v_id::text, null,
    jsonb_build_object('scheduled_at', p_scheduled_at, 'type', p_type, 'department', v_dept, 'audience', p_audience), null);
  return v_id;
end $function$
;
