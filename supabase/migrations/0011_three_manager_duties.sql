-- MyMess.X migration 0011: three separable manager duties
-- User model (2026-12-06): manager duties split three ways — food
-- (MEAL), electricity (ELECTRICITY), cook & fuel (COOK). One person may
-- hold several duties, several people may share one duty (max 3 active
-- per duty, unchanged). The rotation manager holds all three.
-- GAS (fuel) moves from the MESS book to the UTILITY book so the cook
-- manager handles it with the chef bill (no GAS rows existed live).
-- Legacy type 'BILL' still works and means ELECTRICITY + COOK.

alter table public.manager_roles drop constraint manager_roles_manager_type_check;
alter table public.manager_roles add constraint manager_roles_manager_type_check
  check (manager_type in ('MEAL','ELECTRICITY','COOK','BILL'));

CREATE OR REPLACE FUNCTION public.is_manager(p_type text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.is_rotation_manager() or coalesce(exists (
    select 1 from public.manager_roles m join public.profiles p on p.id = m.user_id
    where m.user_id = auth.uid() and m.active
      and p.status = 'ACTIVE' and p.role = 'MEMBER'
      and (m.manager_type = p_type
           or (p_type = 'BILL' and m.manager_type in ('ELECTRICITY', 'COOK')))), false)
$function$;

CREATE OR REPLACE FUNCTION public.can_manage_category(p_category text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select case p_category
    when 'ELECTRICITY' then public.is_admin() or public.is_manager('ELECTRICITY')
    when 'CHEF' then public.is_admin() or public.is_manager('COOK')
    when 'GAS' then public.is_admin() or public.is_manager('COOK')
    else public.is_admin() end
$function$;

revoke all on function public.can_manage_category(text) from public;
revoke all on function public.can_manage_category(text) from anon;
grant execute on function public.can_manage_category(text) to authenticated;

CREATE OR REPLACE FUNCTION public.expense_book(p_cat text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select case when p_cat in ('ELECTRICITY','CHEF','GAS') then 'UTILITY' else 'MESS' end
$function$;

CREATE OR REPLACE FUNCTION public.add_charge(p_member uuid, p_month date, p_category text, p_amount_minor bigint, p_description text, p_request_id uuid, p_book text DEFAULT 'MESS'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_m date; v_cur date := date_trunc('month', public.mess_today())::date;
begin
  if p_book not in ('MESS','UTILITY') then raise exception 'invalid_value'; end if;
  if (p_book = 'MESS' and p_category not in ('SEAT_RENT','WIFI','WATER','FINE','OTHER'))
     or (p_book = 'UTILITY' and p_category not in ('ELECTRICITY','CHEF','GAS')) then raise exception 'invalid_category'; end if;
  if not public.can_manage_category(p_category) then raise exception 'forbidden'; end if;
  if p_request_id is null then raise exception 'request_id_required'; end if;
  if exists (select 1 from public.ledger_entries where request_id = p_request_id and member_id = p_member and kind = 'CHARGE') then return; end if;
  if p_member = auth.uid() then raise exception 'cannot_self'; end if;
  if not exists (select 1 from public.profiles where id = p_member and role = 'MEMBER') then raise exception 'not_found'; end if;
  if p_amount_minor is null or p_amount_minor < 1 or p_amount_minor > 100000000 then raise exception 'invalid_amount'; end if;
  v_m := date_trunc('month', p_month)::date;
  if v_m is null or v_m > v_cur + interval '1 month' or v_m < v_cur - interval '12 months' then raise exception 'invalid_date'; end if;
  insert into public.ledger_entries(member_id, period_month, entry_date, kind, category, amount_minor, description, request_id, created_by, book)
    values (p_member, v_m, public.mess_today(), 'CHARGE', p_category, p_amount_minor, nullif(trim(coalesce(p_description,'')), ''), p_request_id, auth.uid(), p_book)
    on conflict (request_id, member_id, kind) do nothing;
  perform public.write_audit(auth.uid(), 'CHARGE_ADD', 'ledger', p_member::text, null,
    jsonb_build_object('month', v_m, 'category', p_category, 'amount_minor', p_amount_minor, 'book', p_book), null);
end $function$;

CREATE OR REPLACE FUNCTION public.split_charge(p_month date, p_category text, p_total_minor bigint, p_description text, p_request_id uuid, p_book text DEFAULT 'MESS'::text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_m date; v_end date; v_n int; v_q bigint; v_r bigint; v_cur date := date_trunc('month', public.mess_today())::date; v_count int := 0; rec record; i int := 0;
begin
  if p_book not in ('MESS','UTILITY') then raise exception 'invalid_value'; end if;
  if (p_book = 'MESS' and p_category not in ('SEAT_RENT','WIFI','WATER','FINE','OTHER'))
     or (p_book = 'UTILITY' and p_category not in ('ELECTRICITY','CHEF','GAS')) then raise exception 'invalid_category'; end if;
  if not public.can_manage_category(p_category) then raise exception 'forbidden'; end if;
  if p_request_id is null then raise exception 'request_id_required'; end if;
  select count(*) into v_count from public.ledger_entries where request_id = p_request_id and kind = 'CHARGE';
  if v_count > 0 then return v_count; end if;
  if p_total_minor is null or p_total_minor < 1 or p_total_minor > 100000000 then raise exception 'invalid_amount'; end if;
  v_m := date_trunc('month', p_month)::date;
  if v_m is null or v_m > v_cur + interval '1 month' or v_m < v_cur - interval '12 months' then raise exception 'invalid_date'; end if;
  v_end := (v_m + interval '1 month - 1 day')::date;
  select count(*) into v_n from public.profiles where role = 'MEMBER' and status = 'ACTIVE' and join_date <= v_end;
  if v_n = 0 then raise exception 'not_found'; end if;
  if p_total_minor < v_n then raise exception 'amount_too_small'; end if;
  v_q := p_total_minor / v_n; v_r := p_total_minor % v_n;
  for rec in select id from public.profiles where role = 'MEMBER' and status = 'ACTIVE' and join_date <= v_end order by member_code loop
    i := i + 1;
    insert into public.ledger_entries(member_id, period_month, entry_date, kind, category, amount_minor, description, request_id, created_by, book)
      values (rec.id, v_m, public.mess_today(), 'CHARGE', p_category, v_q + case when i <= v_r then 1 else 0 end,
              nullif(trim(coalesce(p_description,'')), ''), p_request_id, auth.uid(), p_book);
  end loop;
  perform public.write_audit(auth.uid(), 'CHARGE_SPLIT', 'ledger', p_request_id::text, null,
    jsonb_build_object('month', v_m, 'category', p_category, 'total_minor', p_total_minor, 'members', v_n, 'book', p_book), null);
  return v_n;
end $function$;

CREATE OR REPLACE FUNCTION public.add_expense(p_date date, p_category text, p_amount_minor bigint, p_description text, p_request_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid; v_today date := public.mess_today();
begin
  if not (case when p_category in ('ELECTRICITY','CHEF','GAS') then public.can_manage_category(p_category) else public.has_meal_access() end) then
    raise exception 'forbidden';
  end if;
  if p_request_id is null then raise exception 'request_id_required'; end if;
  select id into v_id from public.expenses where client_request_id = p_request_id and added_by = auth.uid();
  if found then return v_id; end if;
  if p_date is null or p_date > v_today or p_date < v_today - 90 then raise exception 'invalid_date'; end if;
  if p_amount_minor is null or p_amount_minor < 1 or p_amount_minor > 100000000 then raise exception 'invalid_amount'; end if;
  if p_description is null or char_length(trim(p_description)) not between 1 and 200 then raise exception 'invalid_description'; end if;
  insert into public.expenses(expense_date, category, amount_minor, description, added_by, client_request_id)
    values (p_date, p_category, p_amount_minor, trim(p_description), auth.uid(), p_request_id)
    on conflict (client_request_id) do nothing
    returning id into v_id;
  if v_id is null then raise exception 'duplicate_request'; end if;
  perform public.write_audit(auth.uid(), 'EXPENSE_ADD', 'expense', v_id::text, null,
    jsonb_build_object('date', p_date, 'category', p_category, 'amount_minor', p_amount_minor), null);
  return v_id;
end $function$;

CREATE OR REPLACE FUNCTION public.void_expense(p_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_row public.expenses%rowtype;
begin
  if not (public.has_meal_access() or public.is_manager('BILL')) then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  select * into v_row from public.expenses where id = p_id for update;
  if not found or v_row.status <> 'ACTIVE' then raise exception 'not_found'; end if;
  if not (case when v_row.category in ('ELECTRICITY','CHEF','GAS') then public.can_manage_category(v_row.category) else public.has_meal_access() end) then
    raise exception 'forbidden';
  end if;
  update public.expenses set status = 'VOIDED', void_reason = trim(p_reason), voided_by = auth.uid(), voided_at = now() where id = p_id;
  perform public.write_audit(auth.uid(), 'EXPENSE_VOID', 'expense', p_id::text,
    jsonb_build_object('amount_minor', v_row.amount_minor, 'category', v_row.category), null, trim(p_reason));
end $function$;

CREATE OR REPLACE FUNCTION public.reverse_charge(p_entry_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_led public.ledger_entries%rowtype; v_rev uuid;
begin
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  select * into v_led from public.ledger_entries where id = p_entry_id and kind = 'CHARGE' and reversed_by is null for update;
  if not found then raise exception 'not_found'; end if;
  if not public.can_manage_category(v_led.category) then raise exception 'forbidden'; end if;
  if v_led.member_id = auth.uid() and not public.is_admin() then raise exception 'cannot_self'; end if;
  insert into public.ledger_entries(member_id, period_month, entry_date, kind, category, amount_minor, description, reverses_id, request_id, created_by, book)
    values (v_led.member_id, v_led.period_month, public.mess_today(), 'REVERSAL', v_led.category, -v_led.amount_minor,
            'চার্জ বাতিল', v_led.id, gen_random_uuid(), auth.uid(), v_led.book)
    returning id into v_rev;
  update public.ledger_entries set reversed_by = v_rev where id = v_led.id;
  perform public.write_audit(auth.uid(), 'CHARGE_REVERSE', 'ledger', p_entry_id::text,
    jsonb_build_object('amount_minor', v_led.amount_minor, 'category', v_led.category, 'book', v_led.book), null, trim(p_reason));
end $function$;

CREATE OR REPLACE FUNCTION public.set_manager_role(p_user uuid, p_type text, p_active boolean, p_general boolean, p_meeting boolean, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_old jsonb; v_type text; v_label text;
begin
  if not public.is_main_admin() then raise exception 'forbidden'; end if;
  if p_type not in ('MEAL','ELECTRICITY','COOK','BILL') then raise exception 'invalid_value'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  if not exists (select 1 from public.profiles where id = p_user and role = 'MEMBER' and status = 'ACTIVE') then raise exception 'not_found'; end if;
  foreach v_type in array (case when p_type = 'BILL' then array['ELECTRICITY','COOK'] else array[p_type] end) loop
    if coalesce(p_active, false) and (select count(*) from public.manager_roles
         where manager_type = v_type and active and user_id <> p_user) >= 3 then raise exception 'manager_limit'; end if;
    select to_jsonb(m) - 'assigned_by' into v_old from public.manager_roles m where user_id = p_user and manager_type = v_type;
    insert into public.manager_roles(user_id, manager_type, can_general_notice, can_meeting_notice, active, assigned_by, assigned_at)
      values (p_user, v_type, coalesce(p_general, false), coalesce(p_meeting, false), coalesce(p_active, false), auth.uid(), now())
      on conflict (user_id, manager_type) do update set can_general_notice = excluded.can_general_notice,
        can_meeting_notice = excluded.can_meeting_notice, active = excluded.active, assigned_by = excluded.assigned_by, assigned_at = now();
    perform public.write_audit(auth.uid(), 'MANAGER_ROLE_SET', 'profile', p_user::text, v_old,
      jsonb_build_object('type', v_type, 'active', coalesce(p_active, false), 'general_notice', coalesce(p_general, false),
                         'meeting_notice', coalesce(p_meeting, false)), trim(p_reason));
  end loop;
  v_label := case p_type
    when 'MEAL' then 'মিল ম্যানেজার'
    when 'ELECTRICITY' then 'বিদ্যুৎ ম্যানেজার'
    when 'COOK' then 'রাঁধুনি ও জ্বালানি ম্যানেজার'
    else 'বিদ্যুৎ ও রাঁধুনি বিল ম্যানেজার' end;
  if coalesce(p_active, false) then
    perform public.notify(p_user, 'ROLE', 'IMPORTANT', 'নতুন দায়িত্ব',
      'আপনাকে ' || v_label || ' হিসেবে দায়িত্ব দেওয়া হয়েছে।', p_user, auth.uid());
  else
    perform public.notify(p_user, 'ROLE', 'IMPORTANT', 'দায়িত্ব বাতিল',
      v_label || ' দায়িত্ব থেকে আপনাকে অব্যাহতি দেওয়া হয়েছে।', p_user, auth.uid());
  end if;
end $function$;

CREATE OR REPLACE FUNCTION public.get_my_manager_roles()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_rotation boolean := public.is_rotation_manager();
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('manager_type', t.manager_type,
             'can_general_notice', coalesce(m.can_general_notice, true),
             'can_meeting_notice', coalesce(m.can_meeting_notice, true))
           order by t.manager_type)
    from (values ('MEAL'), ('ELECTRICITY'), ('COOK')) as t(manager_type)
    left join public.manager_roles m
      on m.user_id = auth.uid() and m.manager_type = t.manager_type and m.active
    join public.profiles p on p.id = auth.uid()
    where p.status = 'ACTIVE' and p.role = 'MEMBER'
      and (m.user_id is not null or v_rotation)
  ), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.can_publish_notice_as(p_user uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from public.profiles where id = p_user and role in ('ADMIN','MAIN_ADMIN') and status = 'ACTIVE')
    or coalesce(exists (select 1 from public.manager_roles m join public.profiles p on p.id = m.user_id
      where m.user_id = p_user and m.active and p.status = 'ACTIVE' and p.role = 'MEMBER'), false)
    or coalesce(exists (select 1 from public.manager_rotation r join public.profiles p on p.id = r.member_id
      where r.member_id = p_user and r.status = 'ACTIVE'
        and public.mess_today() between r.start_date and r.end_date
        and p.status = 'ACTIVE' and p.role = 'MEMBER'), false)
$function$;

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
      if not (public.is_rotation_manager() or exists (select 1 from public.manager_roles m where m.user_id = auth.uid() and m.active and m.can_meeting_notice)) then
        raise exception 'forbidden'; end if;
    else
      if p_level = 'EMERGENCY' then raise exception 'forbidden'; end if;
      if v_dept = 'GENERAL' then
        if not (public.is_rotation_manager() or exists (select 1 from public.manager_roles m where m.user_id = auth.uid() and m.active and m.can_general_notice)) then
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
end $function$;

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
      if not (public.is_rotation_manager() or exists (select 1 from public.manager_roles m where m.user_id = auth.uid() and m.active and m.can_meeting_notice)) then raise exception 'forbidden'; end if;
    else
      if p_level = 'EMERGENCY' then raise exception 'forbidden'; end if;
      if v_dept = 'GENERAL' then
        if not (public.is_rotation_manager() or exists (select 1 from public.manager_roles m where m.user_id = auth.uid() and m.active and m.can_general_notice)) then raise exception 'forbidden'; end if;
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
end $function$;
