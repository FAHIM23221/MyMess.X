-- MyMess.X live schema snapshot (part 2: functions, triggers, function grants)
-- Generated 2026-12-06 from the live Supabase project 'mymess' (ref jiiexmjczpzxikhmlgbh).
-- Run after 0000_live_schema_snapshot.sql.

set check_function_bodies = off;

CREATE OR REPLACE FUNCTION public.app_role()
 RETURNS user_role
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select role from public.profiles where id = auth.uid() and status = 'ACTIVE'
$function$;

CREATE OR REPLACE FUNCTION public.is_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(public.app_role() in ('ADMIN','MAIN_ADMIN'), false)
$function$;

CREATE OR REPLACE FUNCTION public.is_main_admin()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(public.app_role() = 'MAIN_ADMIN', false)
$function$;

CREATE OR REPLACE FUNCTION public.is_manager(p_type text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(exists (
    select 1 from public.manager_roles m join public.profiles p on p.id = m.user_id
    where m.user_id = auth.uid() and m.manager_type = p_type and m.active
      and p.status = 'ACTIVE' and p.role = 'MEMBER'), false)
$function$;

CREATE OR REPLACE FUNCTION public.has_meal_access()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.is_admin() or public.is_manager('MEAL')
$function$;

CREATE OR REPLACE FUNCTION public.can_publish_notice()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.is_admin() or coalesce(exists (
    select 1 from public.manager_roles m join public.profiles p on p.id = m.user_id
    where m.user_id = auth.uid() and m.active and p.status = 'ACTIVE' and p.role = 'MEMBER'), false)
$function$;

CREATE OR REPLACE FUNCTION public.write_audit(p_actor uuid, p_action text, p_target_type text, p_target_id text, p_old jsonb, p_new jsonb, p_reason text)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  insert into public.audit_logs(actor_id, action, target_type, target_id, old_value, new_value, reason)
  values (p_actor, p_action, p_target_type, p_target_id, p_old, p_new, p_reason)
$function$;

CREATE OR REPLACE FUNCTION public.evaluate_due(p_member uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_total bigint; v_new text; v_old text; v_row public.due_states%rowtype; v_name text; r record; v_today date := public.mess_today();
  rank_new int; rank_old int; v_susp public.meal_suspensions%rowtype;
begin
  select full_name into v_name from public.profiles where id = p_member and role = 'MEMBER';
  if not found then return; end if;
  v_total := public.member_total_due(p_member);
  v_new := public.due_level(v_total);
  select * into v_row from public.due_states where member_id = p_member for update;
  if not found then
    v_old := 'CLEAR';
    insert into public.due_states(member_id, status, total_due_minor) values (p_member, v_new, v_total);
    select * into v_row from public.due_states where member_id = p_member;
  else
    v_old := v_row.status;
    update public.due_states set status = v_new, total_due_minor = v_total,
      changed_at = case when v_new <> v_old then now() else changed_at end where member_id = p_member;
  end if;
  rank_new := case v_new when 'CRITICAL' then 2 when 'WARNING' then 1 else 0 end;
  rank_old := case v_old when 'CRITICAL' then 2 when 'WARNING' then 1 else 0 end;

  if rank_new > rank_old then
    perform public.write_audit(null, 'DUE_THRESHOLD', 'profile', p_member::text,
      jsonb_build_object('status', v_old), jsonb_build_object('status', v_new, 'total_due_minor', v_total), null);
    if public.setting_bool('due_notify_enabled', true) then
      perform public.notify(p_member, 'DUE', 'IMPORTANT',
        case v_new when 'CRITICAL' then 'বকেয়া জরুরি পর্যায়ে' else 'বকেয়ার সতর্কতা' end,
        'আপনার মোট বকেয়া ৳ ' || public.fmt_minor(v_total) || '। ' ||
        case v_new when 'CRITICAL' then 'অনুগ্রহ করে দ্রুত পরিশোধ করুন বা অ্যাডমিনের সঙ্গে কথা বলুন।' else 'অনুগ্রহ করে সময়মতো পরিশোধ করুন।' end,
        null, null);
      for r in select id from public.profiles where role in ('ADMIN','MAIN_ADMIN') and status = 'ACTIVE' loop
        perform public.notify(r.id, 'DUE', 'IMPORTANT',
          case v_new when 'CRITICAL' then 'সদস্যের বকেয়া জরুরি স্তরে' else 'সদস্যের বকেয়া সতর্ক স্তরে' end,
          v_name || ' এর মোট বকেয়া ৳ ' || public.fmt_minor(v_total) || '।', p_member, null);
      end loop;
    end if;
    if v_new = 'CRITICAL' and public.setting_bool('due_suspend_enabled', false)
       and (v_row.override_until is null or v_row.override_until < v_today)
       and not exists (select 1 from public.meal_suspensions where member_id = p_member and to_date is null) then
      insert into public.meal_suspensions(member_id, from_date, source, reason)
        values (p_member, v_today, 'POLICY', 'বকেয়া জরুরি সীমা অতিক্রম করেছে');
      perform public.write_audit(null, 'MEAL_SUSPEND', 'profile', p_member::text, null,
        jsonb_build_object('from', v_today, 'total_due_minor', v_total), 'নীতি অনুযায়ী স্বয়ংক্রিয়');
      perform public.notify(p_member, 'DUE', 'IMPORTANT', 'মিল স্থগিত',
        'বকেয়া জরুরি সীমা পার হওয়ায় নীতি অনুযায়ী আপনার মিল স্থগিত হয়েছে। বকেয়া কমলে বা অ্যাডমিন ছাড় দিলে আবার চালু হবে।', null, null);
      for r in select id from public.profiles where role in ('ADMIN','MAIN_ADMIN') and status = 'ACTIVE' loop
        perform public.notify(r.id, 'DUE', 'IMPORTANT', 'মিল স্থগিত হয়েছে', v_name || ' এর মিল বকেয়ার নীতিতে স্থগিত হয়েছে।', p_member, null);
      end loop;
    end if;
  elsif rank_new < rank_old then
    perform public.write_audit(null, 'DUE_IMPROVED', 'profile', p_member::text,
      jsonb_build_object('status', v_old), jsonb_build_object('status', v_new, 'total_due_minor', v_total), null);
  end if;

  if v_new <> 'CRITICAL' or not public.setting_bool('due_suspend_enabled', false) then
    select * into v_susp from public.meal_suspensions where member_id = p_member and to_date is null for update;
    if found then
      update public.meal_suspensions set to_date = greatest(v_today - 1, from_date - 1) where id = v_susp.id;
      perform public.write_audit(null, 'MEAL_RESUME', 'profile', p_member::text, null, jsonb_build_object('to', v_today - 1), 'বকেয়া কমেছে বা নীতি বন্ধ');
      perform public.notify(p_member, 'DUE', 'NORMAL', 'মিল আবার চালু', 'আপনার মিল আবার চালু করা হয়েছে।', null, null);
    end if;
  end if;
end $function$;

CREATE OR REPLACE FUNCTION public.add_charge(p_member uuid, p_month date, p_category text, p_amount_minor bigint, p_description text, p_request_id uuid, p_book text DEFAULT 'MESS'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_m date; v_cur date := date_trunc('month', public.mess_today())::date;
begin
  if p_book not in ('MESS','UTILITY') then raise exception 'invalid_value'; end if;
  if not public.can_manage_book(p_book) then raise exception 'forbidden'; end if;
  if p_request_id is null then raise exception 'request_id_required'; end if;
  if exists (select 1 from public.ledger_entries where request_id = p_request_id and member_id = p_member and kind = 'CHARGE') then return; end if;
  if (p_book = 'MESS' and p_category not in ('SEAT_RENT','WIFI','GAS','WATER','FINE','OTHER'))
     or (p_book = 'UTILITY' and p_category not in ('ELECTRICITY','CHEF')) then raise exception 'invalid_category'; end if;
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

CREATE OR REPLACE FUNCTION public.add_expense(p_date date, p_category text, p_amount_minor bigint, p_description text, p_request_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid; v_today date := public.mess_today();
begin
  if not (case when public.expense_book(p_category) = 'UTILITY' then public.can_manage_book('UTILITY') else public.has_meal_access() end) then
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

CREATE OR REPLACE FUNCTION public.add_fine(p_member uuid, p_amount_minor bigint, p_reason text, p_date date, p_request_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid; v_led uuid; v_today date := public.mess_today();
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  if p_request_id is null then raise exception 'request_id_required'; end if;
  select id into v_id from public.fines where client_request_id = p_request_id;
  if found then return v_id; end if;
  if not exists (select 1 from public.profiles where id = p_member and role = 'MEMBER') then raise exception 'not_found'; end if;
  if p_amount_minor is null or p_amount_minor < 1 or p_amount_minor > 100000000 then raise exception 'invalid_amount'; end if;
  if p_reason is null or char_length(trim(p_reason)) not between 3 and 200 then raise exception 'reason_required'; end if;
  if p_date is null or p_date > v_today or p_date < v_today - 60 then raise exception 'invalid_date'; end if;
  perform set_config('app.fine_ok', 'on', true);
  insert into public.ledger_entries(member_id, period_month, entry_date, kind, category, amount_minor, description, request_id, created_by, book)
    values (p_member, date_trunc('month', p_date)::date, v_today, 'CHARGE', 'FINE', p_amount_minor, left(trim(p_reason), 200), p_request_id, auth.uid(), 'MESS')
    returning id into v_led;
  perform set_config('app.fine_ok', '', true);
  insert into public.fines(member_id, amount_minor, reason, fine_date, ledger_entry_id, recorded_by, client_request_id)
    values (p_member, p_amount_minor, trim(p_reason), p_date, v_led, auth.uid(), p_request_id) returning id into v_id;
  perform public.write_audit(auth.uid(), 'FINE_ADD', 'fine', v_id::text, null,
    jsonb_build_object('member', p_member, 'amount_minor', p_amount_minor, 'date', p_date), trim(p_reason));
  return v_id;
end $function$;

CREATE OR REPLACE FUNCTION public.add_guest_meal(p_member uuid, p_date date, p_slot text, p_count integer, p_request_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid; v_today date := public.mess_today();
begin
  if not public.has_meal_access() then raise exception 'forbidden'; end if;
  if p_request_id is null then raise exception 'request_id_required'; end if;
  select id into v_id from public.guest_meals where client_request_id = p_request_id and added_by = auth.uid();
  if found then return v_id; end if;
  if not exists (select 1 from public.profiles where id = p_member and role = 'MEMBER') then raise exception 'not_found'; end if;
  if p_date is null or p_date > v_today or p_date < v_today - 30 then raise exception 'invalid_date'; end if;
  if p_slot not in ('breakfast','lunch','dinner') or p_count is null or p_count < 1 or p_count > 20 then raise exception 'invalid_value'; end if;
  insert into public.guest_meals(member_id, meal_date, slot, guests_count, added_by, client_request_id)
    values (p_member, p_date, p_slot, p_count, auth.uid(), p_request_id)
    on conflict (client_request_id) do nothing
    returning id into v_id;
  if v_id is null then raise exception 'duplicate_request'; end if;
  perform public.write_audit(auth.uid(), 'GUEST_MEAL_ADD', 'guest_meal', v_id::text, null,
    jsonb_build_object('member', p_member, 'date', p_date, 'slot', p_slot, 'count', p_count), null);
  return v_id;
end $function$;

CREATE OR REPLACE FUNCTION public.add_prorated_rent(p_member uuid, p_month date, p_request_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_m date := date_trunc('month', p_month)::date; v_days int; v_daily bigint; v_amount bigint; v_id uuid;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  if p_request_id is null then raise exception 'request_id_required'; end if;
  select id into v_id from public.ledger_entries where request_id = p_request_id and member_id = p_member and kind = 'CHARGE';
  if found then return v_id; end if;
  if p_member = auth.uid() then raise exception 'cannot_self'; end if;
  if not exists (select 1 from public.profiles where id = p_member and role = 'MEMBER') then raise exception 'not_found'; end if;
  v_daily := public.setting_int('seat_rent_daily_minor', 0);
  if v_daily <= 0 then raise exception 'rent_not_configured'; end if;
  v_days := public.member_rent_days(p_member, v_m);
  if v_days <= 0 then raise exception 'invalid_date'; end if;
  v_amount := v_daily * v_days;
  insert into public.ledger_entries(member_id, period_month, entry_date, kind, category, amount_minor, description, request_id, created_by, book)
    values (p_member, v_m, public.mess_today(), 'CHARGE', 'SEAT_RENT', v_amount,
            v_days || ' দিনের আনুপাতিক ভাড়া (দৈনিক ' || public.fmt_minor(v_daily) || ')', p_request_id, auth.uid(), 'MESS')
    returning id into v_id;
  perform public.write_audit(auth.uid(), 'CHARGE_ADD', 'ledger', p_member::text, null,
    jsonb_build_object('month', v_m, 'category', 'SEAT_RENT', 'amount_minor', v_amount, 'days', v_days, 'prorated', true), null);
  return v_id;
end $function$;

CREATE OR REPLACE FUNCTION public.adjust_rice(p_member uuid, p_month date, p_grams bigint, p_reason text, p_request_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  if p_request_id is null then raise exception 'request_id_required'; end if;
  select id into v_id from public.rice_entries where request_id = p_request_id and member_id = p_member and kind = 'ADJUSTMENT';
  if found then return v_id; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  if p_grams is null or p_grams = 0 or abs(p_grams) > 1000000 then raise exception 'invalid_amount'; end if;
  if not exists (select 1 from public.profiles where id = p_member and role = 'MEMBER') then raise exception 'not_found'; end if;
  insert into public.rice_entries(member_id, period_month, entry_date, kind, grams, note, recorded_by, request_id)
    values (p_member, date_trunc('month', p_month)::date, public.mess_today(), 'ADJUSTMENT', p_grams, trim(p_reason), auth.uid(), p_request_id)
    on conflict (request_id, member_id, kind) do nothing returning id into v_id;
  if v_id is null then raise exception 'duplicate_request'; end if;
  perform public.write_audit(auth.uid(), 'RICE_ADJUST', 'rice', v_id::text, null, jsonb_build_object('member', p_member, 'grams', p_grams), trim(p_reason));
  perform public.notify(p_member, 'RICE', 'NORMAL', 'চালের হিসাব সংশোধন', 'আপনার চালের হিসাবে সংশোধন হয়েছে। কারণ: ' || trim(p_reason), v_id, auth.uid(), 'MEAL');
  return v_id;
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
  if v_role <> 'MEMBER' and not public.is_main_admin() then raise exception 'forbidden'; end if;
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

CREATE OR REPLACE FUNCTION public.admin_update_member(p_target uuid, p_room text, p_seat text, p_join_date date)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_actor public.user_role := public.app_role(); v_old public.profiles%rowtype;
begin
  if v_actor is null or v_actor = 'MEMBER' then raise exception 'forbidden'; end if;
  select * into v_old from public.profiles where id = p_target for update;
  if not found then raise exception 'not_found'; end if;
  if v_old.role <> 'MEMBER' and v_actor <> 'MAIN_ADMIN' then raise exception 'forbidden'; end if;
  update public.profiles set room_no = nullif(trim(p_room), ''), seat_no = nullif(trim(p_seat), ''),
    join_date = coalesce(p_join_date, join_date) where id = p_target;
  perform public.write_audit(auth.uid(), 'MEMBER_UPDATE', 'profile', p_target::text,
    jsonb_build_object('room_no', v_old.room_no, 'seat_no', v_old.seat_no, 'join_date', v_old.join_date),
    jsonb_build_object('room_no', p_room, 'seat_no', p_seat, 'join_date', p_join_date), null);
end $function$;

CREATE OR REPLACE FUNCTION public.assert_month_open(p_month date)
 RETURNS void
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if p_month is not null and exists (select 1 from public.month_locks where month = date_trunc('month', p_month)::date) then
    raise exception 'month_closed';
  end if;
end $function$;

CREATE OR REPLACE FUNCTION public.assign_duty(p_member uuid, p_type text, p_date date, p_notes text, p_request_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid; v_today date := public.mess_today();
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  if p_request_id is null then raise exception 'request_id_required'; end if;
  select id into v_id from public.duties where client_request_id = p_request_id;
  if found then return v_id; end if;
  if p_type not in ('MARKET','TOILET','KITCHEN','OTHER') then raise exception 'invalid_value'; end if;
  if p_date is null or p_date < v_today - 1 or p_date > v_today + 60 then raise exception 'invalid_date'; end if;
  if not exists (select 1 from public.profiles where id = p_member and role = 'MEMBER' and status = 'ACTIVE') then raise exception 'not_found'; end if;
  if char_length(coalesce(p_notes, '')) > 200 then raise exception 'invalid_value'; end if;
  begin
    insert into public.duties(member_id, duty_type, duty_date, notes, assigned_by, client_request_id)
      values (p_member, p_type, p_date, nullif(trim(coalesce(p_notes, '')), ''), auth.uid(), p_request_id) returning id into v_id;
  exception when unique_violation then raise exception 'duplicate_duty';
  end;
  perform public.log_duty(v_id, 'ASSIGNED', null, 'PENDING', null);
  perform public.write_audit(auth.uid(), 'DUTY_ASSIGN', 'duty', v_id::text, null,
    jsonb_build_object('member', p_member, 'type', p_type, 'date', p_date), null);
  perform public.notify(p_member, 'DUTY', 'NORMAL', 'নতুন ডিউটি',
    public.duty_label(p_type) || ' ডিউটি: ' || to_char(p_date, 'YYYY-MM-DD') || coalesce(' (' || nullif(trim(coalesce(p_notes, '')), '') || ')', ''), v_id, auth.uid());
  return v_id;
end $function$;

CREATE OR REPLACE FUNCTION public.can_manage_book(p_book text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select case p_book when 'MESS' then public.is_admin()
                     when 'UTILITY' then public.is_admin() or public.is_manager('BILL')
                     else false end
$function$;

CREATE OR REPLACE FUNCTION public.can_publish_notice_as(p_user uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from public.profiles where id = p_user and role in ('ADMIN','MAIN_ADMIN') and status = 'ACTIVE')
    or coalesce(exists (select 1 from public.manager_roles m join public.profiles p on p.id = m.user_id
      where m.user_id = p_user and m.active and p.status = 'ACTIVE' and p.role = 'MEMBER'), false)
$function$;

CREATE OR REPLACE FUNCTION public.cancel_departure(p_member uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_main_admin() then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  update public.departures set status = 'CANCELLED' where member_id = p_member and status = 'PENDING';
  if not found then raise exception 'not_found'; end if;
  perform public.write_audit(auth.uid(), 'DEPARTURE_CANCEL', 'profile', p_member::text, null, null, trim(p_reason));
  perform public.notify(p_member, 'STATUS', 'NORMAL', 'মেস ছাড়ার প্রক্রিয়া বাতিল', 'আপনার মেস ছাড়ার প্রক্রিয়া বাতিল হয়েছে। সদস্যপদ স্বাভাবিকভাবে চলবে।', null, auth.uid());
end $function$;

CREATE OR REPLACE FUNCTION public.cancel_duty(p_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v public.duties%rowtype;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  select * into v from public.duties where id = p_id for update;
  if not found then raise exception 'not_found'; end if;
  if v.status not in ('PENDING','CANNOT_COMPLETE') then raise exception 'invalid_status'; end if;
  update public.duties set status = 'CANCELLED' where id = p_id;
  perform public.log_duty(p_id, 'CANCELLED', v.status, 'CANCELLED', trim(p_reason));
  perform public.write_audit(auth.uid(), 'DUTY_CANCEL', 'duty', p_id::text, null, null, trim(p_reason));
  perform public.notify(v.member_id, 'DUTY', 'NORMAL', 'ডিউটি বাতিল',
    to_char(v.duty_date, 'YYYY-MM-DD') || ' তারিখের ' || public.duty_label(v.duty_type) || ' ডিউটি বাতিল হয়েছে।', p_id, auth.uid());
end $function$;

CREATE OR REPLACE FUNCTION public.cancel_manager_rotation(p_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v public.manager_rotation%rowtype;
begin
  if not public.is_main_admin() then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  select * into v from public.manager_rotation where id = p_id and status = 'ACTIVE' for update;
  if not found then raise exception 'not_found'; end if;
  update public.manager_rotation set status = 'CANCELLED', cancel_reason = trim(p_reason) where id = p_id;
  perform public.write_audit(auth.uid(), 'ROTATION_CANCEL', 'profile', v.member_id::text, null, null, trim(p_reason));
  perform public.notify(v.member_id, 'ROLE', 'IMPORTANT', 'ম্যানেজারের দায়িত্ব বাতিল',
    to_char(v.start_date, 'YYYY-MM-DD') || ' থেকে ' || to_char(v.end_date, 'YYYY-MM-DD') || ' পর্যন্ত ম্যানেজারের দায়িত্ব বাতিল হয়েছে।', p_id, auth.uid());
end $function$;

CREATE OR REPLACE FUNCTION public.cancel_meal_off(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_row public.meal_off_periods%rowtype; v_today date := public.mess_today();
begin
  select * into v_row from public.meal_off_periods where id = p_id and member_id = auth.uid() and status = 'ACTIVE' for update;
  if not found then raise exception 'not_found'; end if;
  if v_row.from_date > v_today then
    update public.meal_off_periods set status = 'CANCELLED' where id = p_id;
  elsif v_row.to_date > v_today then
    update public.meal_off_periods set to_date = v_today where id = p_id;
  else
    raise exception 'already_past';
  end if;
  perform public.write_audit(auth.uid(), 'MEAL_OFF_CANCEL', 'meal_off', p_id::text,
    jsonb_build_object('from', v_row.from_date, 'to', v_row.to_date), null, null);
end $function$;

CREATE OR REPLACE FUNCTION public.cancel_scheduled_notice(p_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v public.scheduled_notices%rowtype;
begin
  select * into v from public.scheduled_notices where id = p_id and status = 'PENDING' for update;
  if not found then raise exception 'not_found'; end if;
  if v.created_by <> auth.uid() and not public.is_admin() then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  update public.scheduled_notices set status = 'CANCELLED', cancel_reason = trim(p_reason) where id = p_id;
  perform public.write_audit(auth.uid(), 'NOTICE_SCHEDULE_CANCEL', 'scheduled_notice', p_id::text, null, null, trim(p_reason));
end $function$;

CREATE OR REPLACE FUNCTION public.cannot_do_duty(p_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v public.duties%rowtype; v_name text; r record;
begin
  if public.app_role() is distinct from 'MEMBER' then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  select * into v from public.duties where id = p_id and member_id = auth.uid() for update;
  if not found then raise exception 'not_found'; end if;
  if v.status <> 'PENDING' then raise exception 'invalid_status'; end if;
  if v.duty_date < public.mess_today() then raise exception 'too_late'; end if;
  update public.duties set status = 'CANNOT_COMPLETE', cannot_reason = trim(p_reason) where id = p_id;
  perform public.log_duty(p_id, 'CANNOT_DO', 'PENDING', 'CANNOT_COMPLETE', trim(p_reason));
  select full_name into v_name from public.profiles where id = auth.uid();
  for r in select id from public.profiles where role in ('ADMIN','MAIN_ADMIN') and status = 'ACTIVE' loop
    perform public.notify(r.id, 'DUTY', 'IMPORTANT', 'ডিউটি করতে পারবেন না',
      v_name || ' ' || to_char(v.duty_date, 'YYYY-MM-DD') || ' তারিখের ' || public.duty_label(v.duty_type) || ' ডিউটি করতে পারবেন না। কারণ: ' || trim(p_reason), p_id, auth.uid());
  end loop;
end $function$;

CREATE OR REPLACE FUNCTION public.cash_events(p_book text)
 RETURNS TABLE(ev_at timestamp with time zone, ev text, inc bigint, exp bigint, descr text, category text, ref text, actor_id uuid, holder_id uuid, member_id uuid, method text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select p.created_at, 'PAYMENT', p.amount_minor, 0::bigint, 'পেমেন্ট গ্রহণ', 'PAYMENT', p.receipt_no,
         p.received_by, p.received_by, p.member_id, p.method
    from public.payments p where p.book = p_book
  union all
  select p.reversed_at, 'PAYMENT_REVERSAL', 0::bigint, p.amount_minor, 'পেমেন্ট বাতিল', 'PAYMENT', p.receipt_no,
         p.reversed_by, p.received_by, p.member_id, p.method
    from public.payments p where p.book = p_book and p.status = 'REVERSED'
  union all
  select e.created_at, 'EXPENSE', 0::bigint, e.amount_minor, e.description, e.category, null::text,
         e.added_by, e.added_by, null::uuid, null::text
    from public.expenses e where public.expense_book(e.category) = p_book
  union all
  select e.voided_at, 'EXPENSE_VOID', e.amount_minor, 0::bigint, 'খরচ বাতিল: ' || e.description, e.category, null::text,
         e.voided_by, e.added_by, null::uuid, null::text
    from public.expenses e where e.status = 'VOIDED' and public.expense_book(e.category) = p_book
$function$;

CREATE OR REPLACE FUNCTION public.cat_label(p_cat text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select case p_cat when 'SEAT_RENT' then 'সিট ভাড়া' when 'MEAL' then 'মিল' when 'ELECTRICITY' then 'বিদ্যুৎ বিল'
    when 'CHEF' then 'রাঁধুনি বিল' when 'WIFI' then 'ওয়াই-ফাই' when 'GAS' then 'গ্যাস' when 'WATER' then 'পানি'
    when 'FINE' then 'জরিমানা' else 'অন্যান্য' end
$function$;

CREATE OR REPLACE FUNCTION public.chat_can_access(p_conv uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select case when public.app_role() is null then false
    else exists (select 1 from public.conversations c where c.id = p_conv and
      (c.kind = 'GROUP' or (c.kind = 'PRIVATE' and (public.is_admin() or (c.member_id = auth.uid() and public.app_role() = 'MEMBER'))))) end
$function$;

CREATE OR REPLACE FUNCTION public.claim_undelivered_notifications(p_limit integer DEFAULT 20)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v jsonb;
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  perform public.generate_duty_reminders(auth.uid());
  perform public.process_scheduled_notices();
  perform public.process_duty_rotations();
  with c as (
    update public.notifications set delivered_at = now()
    where id in (select id from public.notifications
                 where user_id = auth.uid() and delivered_at is null and read_at is null
                 order by created_at limit greatest(1, least(p_limit, 50)) for update skip locked)
    returning id, kind, level, title, body, created_at, department
  )
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'kind', kind, 'level', level, 'title', title, 'body', body,
    'dept', department,
    'created_local', to_char(created_at at time zone 'Asia/Dhaka', 'YYYY-MM-DD HH24:MI'), 'read', false) order by created_at), '[]'::jsonb)
  into v from c;
  return v;
end $function$;

CREATE OR REPLACE FUNCTION public.close_month(p_month date, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_m date := date_trunc('month', p_month)::date; v_block text; v_snap jsonb; r record;
begin
  if not public.is_main_admin() then raise exception 'forbidden'; end if;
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

CREATE OR REPLACE FUNCTION public.complete_duty(p_id uuid, p_note text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v public.duties%rowtype; v_today date := public.mess_today();
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  select * into v from public.duties where id = p_id for update;
  if not found then raise exception 'not_found'; end if;
  if v.member_id <> auth.uid() and not public.is_admin() then raise exception 'forbidden'; end if;
  if v.status <> 'PENDING' then raise exception 'invalid_status'; end if;
  if v.duty_date > v_today then raise exception 'too_early'; end if;
  update public.duties set status = 'COMPLETED', completed_at = now(), completion_note = nullif(trim(coalesce(p_note, '')), '') where id = p_id;
  perform public.log_duty(p_id, 'COMPLETED', 'PENDING', 'COMPLETED', nullif(trim(coalesce(p_note, '')), ''));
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
  if p_role = 'MAIN_ADMIN' then raise exception 'forbidden'; end if;
  if p_role = 'ADMIN' and not public.is_main_admin() then raise exception 'forbidden'; end if;
  if coalesce(p_waive_guardian, false) and not public.is_main_admin() then raise exception 'forbidden'; end if;
  v_code := upper(substr(replace(gen_random_uuid()::text, '-', ''), 1, 10));
  insert into public.invite_codes(code, role, created_by, expires_at, guardian_waived)
    values (v_code, p_role, auth.uid(), now() + interval '7 days', coalesce(p_waive_guardian, false));
  perform public.write_audit(auth.uid(), 'INVITE_CREATE', 'invite_code', left(v_code, 3) || '***', null,
    jsonb_build_object('role', p_role, 'guardian_waived', coalesce(p_waive_guardian, false)), null);
  return v_code;
end $function$;

CREATE OR REPLACE FUNCTION public.create_meal_off(p_from date, p_to date, p_breakfast boolean, p_lunch boolean, p_dinner boolean, p_reason text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid; v_today date := public.mess_today();
begin
  if public.app_role() is distinct from 'MEMBER' then raise exception 'forbidden'; end if;
  if p_from is null or p_to is null or p_from < v_today then raise exception 'invalid_dates'; end if;
  if p_to < p_from or p_to - p_from > 90 then raise exception 'invalid_dates'; end if;
  if not (coalesce(p_breakfast,false) or coalesce(p_lunch,false) or coalesce(p_dinner,false)) then raise exception 'no_meal_selected'; end if;
  if (select count(*) from public.meal_off_periods where member_id = auth.uid() and status = 'ACTIVE' and to_date >= v_today) >= 30 then
    raise exception 'too_many_requests';
  end if;
  select id into v_id from public.meal_off_periods
    where member_id = auth.uid() and status = 'ACTIVE' and from_date = p_from and to_date = p_to
      and off_breakfast = p_breakfast and off_lunch = p_lunch and off_dinner = p_dinner;
  if found then return v_id; end if;
  insert into public.meal_off_periods(member_id, from_date, to_date, off_breakfast, off_lunch, off_dinner, reason)
    values (auth.uid(), p_from, p_to, p_breakfast, p_lunch, p_dinner, nullif(trim(coalesce(p_reason,'')), ''))
    returning id into v_id;
  perform public.write_audit(auth.uid(), 'MEAL_OFF_CREATE', 'meal_off', v_id::text, null,
    jsonb_build_object('from', p_from, 'to', p_to, 'b', p_breakfast, 'l', p_lunch, 'd', p_dinner), null);
  return v_id;
end $function$;

CREATE OR REPLACE FUNCTION public.create_notice(p_title text, p_body text, p_level text, p_audience text, p_request_id uuid, p_type text DEFAULT 'NORMAL'::text, p_popup boolean DEFAULT false, p_department text DEFAULT 'GENERAL'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid; v_count int := 0; r record; v_level text; v_kind text; v_popup boolean; v_admin boolean := public.is_admin();
        v_dept text := coalesce(p_department, 'GENERAL');
begin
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
end $function$;

CREATE OR REPLACE FUNCTION public.delete_message(p_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare m public.messages%rowtype;
begin
  select * into m from public.messages where id = p_id for update;
  if not found or not public.chat_can_access(m.conversation_id) then raise exception 'not_found'; end if;
  if m.deleted then return public.msg_json(m); end if;
  if m.sender_id is distinct from auth.uid() and not public.is_admin() then raise exception 'forbidden'; end if;
  update public.messages set deleted = true, deleted_by = auth.uid(), updated_at = now() where id = p_id returning * into m;
  if m.sender_id is distinct from auth.uid() then
    perform public.write_audit(auth.uid(), 'MESSAGE_DELETE_MOD', 'message', p_id::text, null, jsonb_build_object('conversation', m.conversation_id, 'sender', m.sender_id), null);
  end if;
  return public.msg_json(m);
end $function$;

CREATE OR REPLACE FUNCTION public.due_level(p_total bigint)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select case
    when public.setting_int('due_critical_minor', 0) > 0 and p_total >= public.setting_int('due_critical_minor', 0) then 'CRITICAL'
    when public.setting_int('due_warning_minor', 0) > 0 and p_total >= public.setting_int('due_warning_minor', 0) then 'WARNING'
    else 'CLEAR' end
$function$;

CREATE OR REPLACE FUNCTION public.duty_json(d duties, with_reason boolean)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select jsonb_build_object('id', d.id, 'member_id', d.member_id,
    'member_name', (select full_name from public.profiles where id = d.member_id),
    'duty_type', d.duty_type, 'duty_date', d.duty_date, 'status', d.status, 'notes', d.notes,
    'cannot_reason', case when with_reason then d.cannot_reason else null end,
    'completion_note', case when with_reason then d.completion_note else null end,
    'reassigned', d.reassigned_from is not null)
$function$;

CREATE OR REPLACE FUNCTION public.duty_label(p text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select case p when 'MARKET' then 'বাজার' when 'TOILET' then 'টয়লেট পরিষ্কার' when 'KITCHEN' then 'রান্নাঘর' else 'অন্যান্য' end
$function$;

CREATE OR REPLACE FUNCTION public.edit_message(p_id uuid, p_body text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare m public.messages%rowtype; v_body text := trim(coalesce(p_body, ''));
begin
  select * into m from public.messages where id = p_id for update;
  if not found or not public.chat_can_access(m.conversation_id) then raise exception 'not_found'; end if;
  if m.sender_id is distinct from auth.uid() or m.deleted then raise exception 'forbidden'; end if;
  if m.created_at < now() - interval '15 minutes' then raise exception 'too_late'; end if;
  if char_length(v_body) < 1 or char_length(v_body) > 1000 then raise exception 'invalid_body'; end if;
  update public.messages set body = v_body, edited_at = now(), updated_at = now() where id = p_id returning * into m;
  return public.msg_json(m);
end $function$;

CREATE OR REPLACE FUNCTION public.expense_book(p_cat text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select case when p_cat in ('ELECTRICITY','CHEF') then 'UTILITY' else 'MESS' end
$function$;

CREATE OR REPLACE FUNCTION public.finalize_departure(p_member uuid, p_note text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare d public.departures%rowtype; v_mess bigint; v_util bigint;
begin
  if not public.is_main_admin() then raise exception 'forbidden'; end if;
  select * into d from public.departures where member_id = p_member and status = 'PENDING' for update;
  if not found then raise exception 'not_found'; end if;
  if exists (select 1 from public.month_locks where month = date_trunc('month', d.leave_date)::date) then raise exception 'month_closed'; end if;
  select coalesce(sum(amount_minor) filter (where book = 'MESS'), 0), coalesce(sum(amount_minor) filter (where book = 'UTILITY'), 0)
    into v_mess, v_util from public.ledger_entries where member_id = p_member;
  if v_mess <> 0 or v_util <> 0 then raise exception 'not_settled'; end if;
  update public.departures set status = 'SETTLED', settled_by = auth.uid(), settled_at = now(),
    note = coalesce(nullif(trim(coalesce(p_note, '')), ''), note) where member_id = p_member;
  update public.profiles set status = 'DEPARTED' where id = p_member;
  perform public.write_audit(auth.uid(), 'DEPARTURE_FINALIZE', 'profile', p_member::text, null,
    jsonb_build_object('leave_date', d.leave_date), trim(coalesce(p_note, '')));
  perform public.notify(p_member, 'STATUS', 'IMPORTANT', 'মেস থেকে বিদায়', 'আপনার মেস সদস্যপদের হিসাব মিটিয়ে সদস্যপদ শেষ করা হয়েছে। মেসের সাথে যুক্ত থাকার জন্য ধন্যবাদ।', null, auth.uid());
end $function$;

CREATE OR REPLACE FUNCTION public.fine_rows(p_member uuid DEFAULT NULL::uuid)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(jsonb_agg(jsonb_build_object('id', f.id, 'member_id', f.member_id,
    'member_name', (select full_name from public.profiles where id = f.member_id),
    'amount_minor', f.amount_minor, 'reason', f.reason, 'fine_date', f.fine_date,
    'paid_minor', coalesce(p.paid, 0), 'remaining_minor', greatest(f.amount_minor - coalesce(p.paid, 0), 0),
    'recorded_by', (select full_name from public.profiles where id = f.recorded_by),
    'status', case when l.reversed_by is not null then 'VOIDED' when f.amount_minor - coalesce(p.paid, 0) <= 0 then 'PAID'
                   when coalesce(p.paid, 0) > 0 then 'PARTIAL' else 'UNPAID' end)
    order by f.fine_date desc, f.created_at desc), '[]'::jsonb)
  from public.fines f join public.ledger_entries l on l.id = f.ledger_entry_id
  left join lateral (select sum(fp.amount_minor) as paid from public.fine_payments fp join public.payments pm on pm.id = fp.payment_id
                     where fp.fine_id = f.id and pm.status = 'ACTIVE') p on true
  where p_member is null or f.member_id = p_member
$function$;

CREATE OR REPLACE FUNCTION public.fmt_minor(p_minor bigint)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select trim(to_char(p_minor / 100.0, 'FM999,999,990.00'))
$function$;

CREATE OR REPLACE FUNCTION public.generate_duty_reminders(p_user uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare d public.duties%rowtype; v_today date := public.mess_today();
begin
  for d in select * from public.duties where member_id = p_user and status = 'PENDING' and duty_date in (v_today, v_today + 1) for update loop
    if d.duty_date = v_today and not d.remind_today then
      update public.duties set remind_today = true where id = d.id;
      perform public.notify(p_user, 'DUTY', 'IMPORTANT', 'আজকের ডিউটি', 'আজ আপনার ' || public.duty_label(d.duty_type) || ' ডিউটি আছে।', d.id, null);
    elsif d.duty_date = v_today + 1 and not d.remind_tomorrow then
      update public.duties set remind_tomorrow = true where id = d.id;
      perform public.notify(p_user, 'DUTY', 'NORMAL', 'আগামীকালের ডিউটি', 'আগামীকাল আপনার ' || public.duty_label(d.duty_type) || ' ডিউটি আছে।', d.id, null);
    end if;
  end loop;
end $function$;

CREATE OR REPLACE FUNCTION public.get_audit_actions()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_main_admin() then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('action', action, 'count', c) order by c desc)
                   from (select action, count(*) as c from public.audit_logs group by action) x), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.get_audit_logs(p_limit integer DEFAULT 50, p_before bigint DEFAULT NULL::bigint, p_action text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_lim int := greatest(1, least(coalesce(p_limit, 50), 100));
begin
  if not public.is_main_admin() then raise exception 'forbidden'; end if;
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

CREATE OR REPLACE FUNCTION public.get_cash_book(p_book text DEFAULT 'MESS'::text, p_month date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_start date; v_end date; v_staff boolean; v_result jsonb;
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  if p_book not in ('MESS','UTILITY') then raise exception 'invalid_value'; end if;
  v_staff := public.can_manage_book(p_book);
  v_start := date_trunc('month', coalesce(p_month, public.mess_today()))::date;
  v_end := (v_start + interval '1 month - 1 day')::date;
  with ev as (
    select e.*, (e.ev_at at time zone 'Asia/Dhaka')::date as d,
           sum(e.inc - e.exp) over (order by e.ev_at, e.ev, coalesce(e.ref, ''), e.descr) as bal
    from public.cash_events(p_book) e
  )
  select jsonb_build_object(
    'book', p_book, 'month_start', v_start, 'month_end', v_end,
    'updated_local', to_char(now() at time zone 'Asia/Dhaka', 'YYYY-MM-DD HH24:MI'),
    'opening_minor', (select coalesce(sum(inc - exp), 0) from ev where d < v_start),
    'closing_minor', (select coalesce(sum(inc - exp), 0) from ev where d <= v_end),
    'entries', coalesce((
      select jsonb_agg(jsonb_build_object(
        'at_local', to_char(x.ev_at at time zone 'Asia/Dhaka', 'YYYY-MM-DD HH24:MI'), 'ev', x.ev, 'descr', x.descr,
        'category', x.category, 'ref', x.ref, 'income_minor', x.inc, 'expense_minor', x.exp, 'balance_minor', x.bal,
        'by_name', a.full_name, 'member_name', case when v_staff then mb.full_name else null end)
        order by x.ev_at, x.ev, coalesce(x.ref, ''), x.descr)
      from ev x left join public.profiles a on a.id = x.actor_id left join public.profiles mb on mb.id = x.member_id
      where x.d between v_start and v_end), '[]'::jsonb)
  ) into v_result;
  return v_result;
end $function$;

CREATE OR REPLACE FUNCTION public.get_conversations()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_role public.user_role := public.app_role();
begin
  if v_role is null then raise exception 'forbidden'; end if;
  if v_role = 'MEMBER' then perform public.get_or_create_private(null); end if;
  return coalesce((
    select jsonb_agg(x.j order by x.last_ts desc nulls last) from (
      select jsonb_build_object('id', c.id, 'kind', c.kind,
        'title', case when c.kind = 'GROUP' then c.title when v_role = 'MEMBER' then 'অ্যাডমিনের সঙ্গে' else (select full_name from public.profiles where id = c.member_id) end,
        'member_id', c.member_id,
        'last_body', case when lm.id is null then null when lm.deleted then 'বার্তা মুছে ফেলা হয়েছে' else left(lm.body, 80) end,
        'last_sender', (select full_name from public.profiles where id = lm.sender_id),
        'last_local', to_char(lm.created_at at time zone 'Asia/Dhaka', 'YYYY-MM-DD HH24:MI'),
        'unread', (select count(*) from public.messages m where m.conversation_id = c.id and not m.deleted and m.sender_id is distinct from auth.uid()
                   and m.created_at > coalesce((select last_read_at from public.conversation_reads where conversation_id = c.id and user_id = auth.uid()), '-infinity'::timestamptz))) as j,
        public.to_micros(coalesce(lm.created_at, c.created_at)) as last_ts
      from public.conversations c
      left join lateral (select * from public.messages m where m.conversation_id = c.id order by m.created_at desc limit 1) lm on true
      where c.kind = 'GROUP' or (c.kind = 'PRIVATE' and (v_role in ('ADMIN','MAIN_ADMIN') or c.member_id = auth.uid()))
    ) x), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.get_departure_quote(p_member uuid, p_leave_date date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_mess bigint; v_util bigint; v_rent_open boolean;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  if not exists (select 1 from public.profiles where id = p_member and role = 'MEMBER') then raise exception 'not_found'; end if;
  if p_leave_date is null or p_leave_date < (select join_date from public.profiles where id = p_member) or p_leave_date > public.mess_today() + 30 then
    raise exception 'invalid_date';
  end if;
  select coalesce(sum(amount_minor) filter (where book = 'MESS'), 0), coalesce(sum(amount_minor) filter (where book = 'UTILITY'), 0)
    into v_mess, v_util from public.ledger_entries where member_id = p_member;
  v_rent_open := not exists (select 1 from public.ledger_entries where member_id = p_member and category = 'SEAT_RENT'
                              and period_month = date_trunc('month', p_leave_date)::date);
  return jsonb_build_object('mess_balance_minor', v_mess, 'utility_balance_minor', v_util,
    'rent_days_this_month', public.member_rent_days(p_member, date_trunc('month', p_leave_date)::date),
    'rent_posted_this_month', not v_rent_open, 'daily_rent_minor', public.setting_int('seat_rent_daily_minor', 0));
end $function$;

CREATE OR REPLACE FUNCTION public.get_departures()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', d.id, 'member_id', d.member_id, 'full_name', p.full_name, 'member_code', p.member_code,
      'leave_date', d.leave_date, 'status', d.status, 'note', d.note,
      'mess_balance_minor', coalesce((select sum(amount_minor) from public.ledger_entries where member_id = d.member_id and book = 'MESS'), 0),
      'utility_balance_minor', coalesce((select sum(amount_minor) from public.ledger_entries where member_id = d.member_id and book = 'UTILITY'), 0))
      order by d.created_at desc)
    from public.departures d join public.profiles p on p.id = d.member_id where d.status = 'PENDING'), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.get_due_overview_admin()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r record;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  for r in select id from public.profiles where role = 'MEMBER' loop perform public.evaluate_due(r.id); end loop;
  return jsonb_build_object('policy', public.get_due_policy(),
    'members', coalesce((
      select jsonb_agg(jsonb_build_object('id', p.id, 'full_name', p.full_name, 'member_code', p.member_code,
        'total_due_minor', coalesce(d.total_due_minor, 0), 'status', coalesce(d.status, 'CLEAR'),
        'suspended', exists (select 1 from public.meal_suspensions s where s.member_id = p.id and s.to_date is null),
        'override_until', d.override_until)
        order by case coalesce(d.status, 'CLEAR') when 'CRITICAL' then 0 when 'WARNING' then 1 else 2 end, coalesce(d.total_due_minor, 0) desc, p.member_code)
      from public.profiles p left join public.due_states d on d.member_id = p.id where p.role = 'MEMBER'), '[]'::jsonb));
end $function$;

CREATE OR REPLACE FUNCTION public.get_due_policy()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  return jsonb_build_object('warning_minor', public.setting_int('due_warning_minor', 0), 'critical_minor', public.setting_int('due_critical_minor', 0),
    'suspend_enabled', public.setting_bool('due_suspend_enabled', false), 'notify_enabled', public.setting_bool('due_notify_enabled', true));
end $function$;

CREATE OR REPLACE FUNCTION public.get_dues_overview(p_book text DEFAULT 'MESS'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if p_book not in ('MESS','UTILITY') then raise exception 'invalid_value'; end if;
  if not public.can_manage_book(p_book) then raise exception 'forbidden'; end if;
  return (
    with b as (
      select p.id, p.full_name, p.member_code, coalesce(sum(l.amount_minor), 0) as bal
      from public.profiles p left join public.ledger_entries l on l.member_id = p.id and l.book = p_book
      where p.role = 'MEMBER'
      group by p.id, p.full_name, p.member_code
    )
    select jsonb_build_object(
      'total_due_minor', coalesce(sum(greatest(bal, 0)), 0),
      'total_advance_minor', coalesce(sum(greatest(-bal, 0)), 0),
      'members', coalesce(jsonb_agg(jsonb_build_object('id', id, 'full_name', full_name, 'member_code', member_code,
                 'balance_minor', bal) order by member_code), '[]'::jsonb))
    from b);
end $function$;

CREATE OR REPLACE FUNCTION public.get_duties_admin(p_from date DEFAULT NULL::date, p_to date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_from date := coalesce(p_from, public.mess_today() - 7); v_to date := coalesce(p_to, public.mess_today() + 21);
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(public.duty_json(d, true) order by d.duty_date, d.duty_type, d.created_at)
    from public.duties d where d.duty_date between v_from and v_to), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.get_duty_history(p_duty uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  if not (public.is_admin() or exists (select 1 from public.duties where id = p_duty and member_id = auth.uid())) then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('action', h.action, 'from_status', h.from_status, 'to_status', h.to_status,
    'note', h.note, 'actor', (select full_name from public.profiles where id = h.actor_id),
    'at_local', to_char(h.created_at at time zone 'Asia/Dhaka', 'YYYY-MM-DD HH24:MI')) order by h.id)
    from public.duty_history h where h.duty_id = p_duty), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.get_duty_roster(p_from date DEFAULT NULL::date, p_to date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_from date := coalesce(p_from, public.mess_today() - 3); v_to date := coalesce(p_to, public.mess_today() + 7);
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(public.duty_json(d, false) order by d.duty_date, d.duty_type, d.created_at)
    from public.duties d where d.duty_date between v_from and v_to and d.status in ('PENDING','COMPLETED','CANNOT_COMPLETE')), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.get_duty_rotations()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'duty_type', r.duty_type, 'interval_days', r.interval_days, 'active', r.active, 'start_date', r.start_date,
      'notes', r.notes, 'last_generated_date', r.last_generated_date,
      'next_due_date', case when not r.active then null
        when r.last_generated_date is null then r.start_date else r.last_generated_date + r.interval_days end,
      'members', (select jsonb_agg(jsonb_build_object('id', p.id, 'name', p.full_name, 'active', p.status = 'ACTIVE' and p.role = 'MEMBER')
                  order by ord.i) from unnest(r.member_ids) with ordinality as ord(mid, i)
                  join public.profiles p on p.id = ord.mid),
      'next_member_name', (select p.full_name from public.profiles p where p.id = r.member_ids[r.cursor_index + 1])
    ) order by r.duty_type) from public.duty_rotation_rules r), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.get_feedback_admin(p_status text DEFAULT NULL::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', f.id, 'kind', f.kind, 'topic', f.topic, 'body', f.body,
      'status', f.status, 'response', f.response, 'created_day', f.created_day, 'updated_day', f.updated_day)
      order by f.created_day desc, f.id)
    from public.feedback f where not f.hidden and (p_status is null or f.status = p_status)), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.get_fines_admin()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  return public.fine_rows(null);
end $function$;

CREATE OR REPLACE FUNCTION public.get_headline()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  return jsonb_build_object(
    'enabled', coalesce((select (value #>> '{}')::boolean from public.app_settings where key = 'headline_enabled'), false),
    'text', coalesce((select value #>> '{}' from public.app_settings where key = 'headline_text'), ''));
end $function$;

CREATE OR REPLACE FUNCTION public.get_leaderboard(p_month date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_start date := date_trunc('month', coalesce(p_month, public.mess_today()))::date; v_end date; v_enabled boolean;
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  v_enabled := public.setting_bool('leaderboard_enabled', false);
  if not v_enabled and not public.is_admin() then
    return jsonb_build_object('enabled', false, 'month_start', v_start, 'members', '[]'::jsonb);
  end if;
  v_end := (v_start + interval '1 month - 1 day')::date;
  return jsonb_build_object('enabled', v_enabled, 'month_start', v_start, 'members', coalesce((
    with duty as (
      select member_id,
        sum(case when status = 'COMPLETED' then (case when duty_type in ('MARKET','TOILET') then 2 else 1 end) else 0 end) as done_w,
        sum(case when status in ('COMPLETED','CANNOT_COMPLETE') then (case when duty_type in ('MARKET','TOILET') then 2 else 1 end) else 0 end) as elig_w
      from public.duties where duty_date between v_start and v_end group by member_id
    ),
    charge as (
      select member_id, sum(amount_minor) as charged
      from public.ledger_entries where kind = 'CHARGE' and reversed_by is null and period_month = v_start group by member_id
    ),
    paid as (
      select l.member_id, sum(-l.amount_minor) as paid
      from public.ledger_entries l join public.payments p on p.id = l.payment_id
      where l.kind = 'PAYMENT' and p.status = 'ACTIVE' and l.period_month = v_start group by l.member_id
    ),
    calc as (
      select pr.id, pr.full_name, pr.member_code,
        case when coalesce(d.elig_w, 0) = 0 then 1.0 else d.done_w::numeric / d.elig_w end as duty_rate,
        case when coalesce(c.charged, 0) <= 0 then 1.0 else least(1.0, coalesce(pa.paid, 0)::numeric / c.charged) end as pay_rate
      from public.profiles pr
      left join duty d on d.member_id = pr.id
      left join charge c on c.member_id = pr.id
      left join paid pa on pa.member_id = pr.id
      where pr.role = 'MEMBER' and pr.status = 'ACTIVE'
    )
    select jsonb_agg(jsonb_build_object('id', id, 'full_name', full_name, 'member_code', member_code,
        'score', round(60 * duty_rate + 40 * pay_rate), 'duty_percent', round(duty_rate * 100),
        'payment_percent', round(pay_rate * 100))
        order by round(60 * duty_rate + 40 * pay_rate) desc, full_name)
    from calc), '[]'::jsonb)
  );
end $function$;

CREATE OR REPLACE FUNCTION public.get_manager_rotation()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_today date := public.mess_today();
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  return jsonb_build_object('today', v_today,
    'rows', coalesce((select jsonb_agg(jsonb_build_object('id', r.id, 'member_id', r.member_id, 'member_name', p.full_name,
        'member_code', p.member_code, 'start_date', r.start_date, 'end_date', r.end_date, 'note', r.note,
        'allow_overlap', r.allow_overlap,
        'phase', case when v_today between r.start_date and r.end_date then 'CURRENT' when r.start_date > v_today then 'UPCOMING' else 'PAST' end)
        order by r.start_date)
      from public.manager_rotation r join public.profiles p on p.id = r.member_id
      where r.status = 'ACTIVE' and r.end_date >= v_today - 62), '[]'::jsonb));
end $function$;

CREATE OR REPLACE FUNCTION public.get_meal_summary(p_month date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_role public.user_role := public.app_role();
  v_all boolean := public.has_meal_access();
  v_start date; v_end date; v_through date; v_total bigint; v_result jsonb;
begin
  if v_role is null then raise exception 'forbidden'; end if;
  v_start := date_trunc('month', coalesce(p_month, public.mess_today()))::date;
  v_end := (v_start + interval '1 month - 1 day')::date;
  v_through := least(v_end, public.mess_today());
  select coalesce(sum(amount_minor), 0) into v_total from public.expenses
    where category = 'MARKET' and status = 'ACTIVE' and expense_date between v_start and v_end;

  with days as (
    select d::date as d from generate_series(v_start::timestamp, v_through::timestamp, interval '1 day') d
  ),
  slots as (select unnest(array['breakfast','lunch','dinner']) as s),
  own as (
    select p.id, count(*)::bigint as meals
    from public.profiles p
    join days on p.join_date <= days.d
    cross join slots
    where p.role = 'MEMBER'
      and not exists (select 1 from public.meal_suspensions su where su.member_id = p.id and days.d >= su.from_date and (su.to_date is null or days.d <= su.to_date))
      and not exists (
      select 1 from public.meal_off_periods o
      where o.member_id = p.id and o.status = 'ACTIVE' and days.d between o.from_date and o.to_date
        and ((slots.s = 'breakfast' and o.off_breakfast) or (slots.s = 'lunch' and o.off_lunch) or (slots.s = 'dinner' and o.off_dinner)))
    group by p.id
  ),
  guest as (
    select member_id as id, sum(guests_count)::bigint as g from public.guest_meals
    where status = 'ACTIVE' and meal_date between v_start and v_through group by member_id
  ),
  base as (
    select p.id, p.full_name, p.member_code,
           coalesce(o.meals, 0) + coalesce(g.g, 0) as meals, coalesce(g.g, 0) as guests
    from public.profiles p left join own o on o.id = p.id left join guest g on g.id = p.id
    where p.role = 'MEMBER'
  ),
  tot as (select coalesce(sum(meals), 0)::bigint as m from base),
  sh as (
    select b.*, t.m,
           case when t.m = 0 then 0 else (b.meals * v_total) / t.m end as q,
           case when t.m = 0 then 0 else (b.meals * v_total) % t.m end as r
    from base b cross join tot t
  ),
  rk as (
    select sh.*, row_number() over (order by r desc, member_code) as rn, sum(q) over () as sq from sh
  ),
  fin as (
    select id, full_name, member_code, meals, guests,
           q + case when m > 0 and rn <= (v_total - sq) then 1 else 0 end as cost
    from rk
  )
  select jsonb_build_object(
    'month_start', v_start, 'through', v_through,
    'total_expense_minor', v_total,
    'total_meals', (select m from tot),
    'rate_minor', case when (select m from tot) = 0 then null else round(v_total::numeric / (select m from tot), 4)::text end,
    'members', coalesce((
      select jsonb_agg(jsonb_build_object('id', id, 'full_name', full_name, 'member_code', member_code,
                                          'meals', meals, 'guest_meals', guests, 'cost_minor', cost) order by member_code)
      from fin where v_all or id = auth.uid()), '[]'::jsonb)
  ) into v_result;
  return v_result;
end $function$;

CREATE OR REPLACE FUNCTION public.get_member_directory()
 RETURNS TABLE(id uuid, full_name text, member_code text, is_current_manager boolean, avatar_url text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select p.id, p.full_name, p.member_code, p.is_current_manager, p.avatar_url
  from public.profiles p
  where public.app_role() is not null and p.status = 'ACTIVE'
  order by p.full_name
$function$;

CREATE OR REPLACE FUNCTION public.get_member_ledger(p_member uuid DEFAULT NULL::uuid, p_month date DEFAULT NULL::date, p_book text DEFAULT 'MESS'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_member uuid := coalesce(p_member, auth.uid());
  v_start date; v_open bigint; v_all bigint; v_month bigint; v_charges bigint; v_pays bigint; v_entries jsonb;
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  if p_book not in ('MESS','UTILITY') then raise exception 'invalid_value'; end if;
  if v_member is distinct from auth.uid() and not public.can_manage_book(p_book) then raise exception 'forbidden'; end if;
  if not exists (select 1 from public.profiles where id = v_member and role = 'MEMBER') then raise exception 'not_a_member'; end if;
  v_start := date_trunc('month', coalesce(p_month, public.mess_today()))::date;
  select coalesce(sum(amount_minor) filter (where period_month < v_start), 0), coalesce(sum(amount_minor), 0)
    into v_open, v_all from public.ledger_entries where member_id = v_member and book = p_book;
  select coalesce(sum(e.amount_minor), 0),
         coalesce(sum(e.amount_minor) filter (where e.kind = 'CHARGE' or (e.kind = 'REVERSAL' and o.kind = 'CHARGE')), 0),
         coalesce(-sum(e.amount_minor) filter (where e.kind = 'PAYMENT' or (e.kind = 'REVERSAL' and o.kind = 'PAYMENT')), 0),
         coalesce(jsonb_agg(jsonb_build_object('id', e.id, 'kind', e.kind, 'category', e.category, 'amount_minor', e.amount_minor,
           'description', e.description, 'entry_date', e.entry_date, 'payment_id', e.payment_id, 'receipt_no', p.receipt_no,
           'reversed', e.reversed_by is not null) order by e.entry_date, e.created_at), '[]'::jsonb)
    into v_month, v_charges, v_pays, v_entries
    from public.ledger_entries e
    left join public.ledger_entries o on o.id = e.reverses_id
    left join public.payments p on p.id = e.payment_id
    where e.member_id = v_member and e.book = p_book and e.period_month = v_start;
  return jsonb_build_object('month_start', v_start, 'opening_minor', v_open, 'charges_minor', v_charges,
    'payments_minor', v_pays, 'closing_minor', v_open + v_month, 'balance_now_minor', v_all,
    'due_minor', greatest(v_all, 0), 'advance_minor', greatest(-v_all, 0), 'entries', v_entries);
end $function$;

CREATE OR REPLACE FUNCTION public.get_member_rice(p_member uuid DEFAULT NULL::uuid, p_month date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_member uuid := coalesce(p_member, auth.uid()); v_start date := date_trunc('month', coalesce(p_month, public.mess_today()))::date; v_carry bigint;
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  if v_member is distinct from auth.uid() and not public.has_meal_access() then raise exception 'forbidden'; end if;
  v_carry := public.rice_carry_in(v_member, v_start);
  return jsonb_build_object('month_start', v_start, 'required_grams', public.rice_required(v_member, v_start),
    'submitted_grams', public.rice_submitted(v_member, v_start),
    'carry_due_grams', greatest(-v_carry, 0), 'carry_extra_grams', greatest(v_carry, 0),
    'entries', coalesce((select jsonb_agg(jsonb_build_object('id', e.id, 'kind', e.kind, 'grams', e.grams, 'entry_date', e.entry_date,
        'note', e.note, 'reversed', e.reversed_by is not null, 'by_name', (select full_name from public.profiles where id = e.recorded_by))
        order by e.entry_date, e.created_at) from public.rice_entries e where e.member_id = v_member and e.period_month = v_start), '[]'::jsonb));
end $function$;

CREATE OR REPLACE FUNCTION public.get_messages(p_conversation uuid, p_since bigint DEFAULT NULL::bigint, p_before bigint DEFAULT NULL::bigint, p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_msgs jsonb; v_lim int := greatest(1, least(coalesce(p_limit, 50), 100));
begin
  if not public.chat_can_access(p_conversation) then raise exception 'forbidden'; end if;
  if p_since is not null then
    select coalesce(jsonb_agg(public.msg_json(m) order by m.created_at), '[]'::jsonb) into v_msgs
      from (select * from public.messages where conversation_id = p_conversation and public.to_micros(updated_at) > p_since order by updated_at limit 200) m;
  elsif p_before is not null then
    select coalesce(jsonb_agg(public.msg_json(m) order by m.created_at), '[]'::jsonb) into v_msgs
      from (select * from public.messages where conversation_id = p_conversation and public.to_micros(created_at) < p_before order by created_at desc limit v_lim) m;
  else
    select coalesce(jsonb_agg(public.msg_json(m) order by m.created_at), '[]'::jsonb) into v_msgs
      from (select * from public.messages where conversation_id = p_conversation order by created_at desc limit v_lim) m;
  end if;
  return jsonb_build_object('server_ts', public.to_micros(now()), 'messages', v_msgs,
    'reads', coalesce((select jsonb_agg(jsonb_build_object('user_id', r.user_id, 'name', pr.full_name, 'ts', public.to_micros(r.last_read_at)))
                       from public.conversation_reads r join public.profiles pr on pr.id = r.user_id where r.conversation_id = p_conversation), '[]'::jsonb),
    'typing', coalesce((select jsonb_agg(pr.full_name) from public.chat_typing t join public.profiles pr on pr.id = t.user_id
                        where t.conversation_id = p_conversation and t.user_id <> auth.uid() and t.at > now() - interval '5 seconds'), '[]'::jsonb));
end $function$;

CREATE OR REPLACE FUNCTION public.get_month_close_overview()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_cur date := date_trunc('month', public.mess_today())::date; v_first date;
begin
  if not public.is_main_admin() then raise exception 'forbidden'; end if;
  select least(coalesce((select min(period_month) from public.ledger_entries), v_cur),
               coalesce((select date_trunc('month', min(expense_date))::date from public.expenses), v_cur)) into v_first;
  v_first := greatest(v_first, (v_cur - interval '12 months')::date);
  return coalesce((select jsonb_agg(jsonb_build_object('month', g::date,
      'state', case when exists (select 1 from public.month_locks l where l.month = g::date) then 'CLOSED' when g::date = v_cur then 'CURRENT' else 'OPEN' end,
      'blocker', public.month_close_blocker(g::date),
      'closed_local', (select to_char(l.closed_at at time zone 'Asia/Dhaka', 'YYYY-MM-DD HH24:MI') from public.month_locks l where l.month = g::date),
      'closed_by', (select p.full_name from public.month_locks l join public.profiles p on p.id = l.closed_by where l.month = g::date))
      order by g desc)
    from generate_series(v_first::timestamp, v_cur::timestamp, interval '1 month') g), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.get_month_locks()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('month', l.month,
      'closed_local', to_char(l.closed_at at time zone 'Asia/Dhaka', 'YYYY-MM-DD HH24:MI'),
      'closed_by', (select full_name from public.profiles where id = l.closed_by), 'note', l.note) order by l.month desc)
    from public.month_locks l), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.get_my_due_status()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_row public.due_states%rowtype; v_mess bigint; v_util bigint; v_susp date; v_total bigint; v_m date := date_trunc('month', public.mess_today())::date;
begin
  if public.app_role() is distinct from 'MEMBER' then raise exception 'forbidden'; end if;
  perform public.evaluate_due(auth.uid());
  select * into v_row from public.due_states where member_id = auth.uid();
  select greatest(coalesce(sum(amount_minor) filter (where book = 'MESS'), 0), 0), greatest(coalesce(sum(amount_minor) filter (where book = 'UTILITY'), 0), 0)
    into v_mess, v_util from public.ledger_entries where member_id = auth.uid();
  v_total := v_mess + v_util;
  select from_date into v_susp from public.meal_suspensions where member_id = auth.uid() and to_date is null;
  return jsonb_build_object('total_due_minor', v_total, 'mess_due_minor', v_mess, 'utility_due_minor', v_util,
    'status', coalesce(v_row.status, 'CLEAR'), 'suspended', v_susp is not null, 'suspended_since', v_susp,
    'override_until', v_row.override_until, 'policy', public.get_due_policy(),
    'rice_due_grams', greatest(public.rice_required(auth.uid(), v_m) - public.rice_submitted(auth.uid(), v_m), 0));
end $function$;

CREATE OR REPLACE FUNCTION public.get_my_duties()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if public.app_role() is distinct from 'MEMBER' then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(public.duty_json(d, true) order by d.duty_date, d.created_at)
    from public.duties d where d.member_id = auth.uid() and d.duty_date >= public.mess_today() - 14), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.get_my_feedback(p_hashes text[])
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  if p_hashes is null or array_length(p_hashes, 1) is null then return '[]'::jsonb; end if;
  if array_length(p_hashes, 1) > 50 then raise exception 'invalid_value'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('token_hash', f.token_hash, 'id', f.id, 'kind', f.kind, 'topic', f.topic,
      'body', case when f.hidden then null else f.body end, 'status', case when f.hidden then 'REMOVED' else f.status end,
      'response', case when f.hidden then null else f.response end, 'created_day', f.created_day, 'updated_day', f.updated_day)
      order by f.created_day desc, f.id)
    from public.feedback f where f.token_hash = any(p_hashes)), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.get_my_fines()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if public.app_role() is distinct from 'MEMBER' then raise exception 'forbidden'; end if;
  return public.fine_rows(auth.uid());
end $function$;

CREATE OR REPLACE FUNCTION public.get_my_manager_roles()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('manager_type', m.manager_type,
           'can_general_notice', m.can_general_notice, 'can_meeting_notice', m.can_meeting_notice))
         from public.manager_roles m join public.profiles p on p.id = m.user_id
         where m.user_id = auth.uid() and m.active and p.status = 'ACTIVE' and p.role = 'MEMBER'), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.get_my_meal_status()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_today date := public.mess_today(); v_b boolean; v_l boolean; v_d boolean; v_periods jsonb; v_susp boolean;
begin
  if public.app_role() is distinct from 'MEMBER' then raise exception 'forbidden'; end if;
  v_susp := exists (select 1 from public.meal_suspensions s where s.member_id = auth.uid() and v_today >= s.from_date and (s.to_date is null or v_today <= s.to_date));
  select not v_susp and not exists (select 1 from public.meal_off_periods o where o.member_id = auth.uid() and o.status = 'ACTIVE' and v_today between o.from_date and o.to_date and o.off_breakfast),
         not v_susp and not exists (select 1 from public.meal_off_periods o where o.member_id = auth.uid() and o.status = 'ACTIVE' and v_today between o.from_date and o.to_date and o.off_lunch),
         not v_susp and not exists (select 1 from public.meal_off_periods o where o.member_id = auth.uid() and o.status = 'ACTIVE' and v_today between o.from_date and o.to_date and o.off_dinner)
    into v_b, v_l, v_d;
  select coalesce(jsonb_agg(jsonb_build_object('id', id, 'from_date', from_date, 'to_date', to_date,
           'off_breakfast', off_breakfast, 'off_lunch', off_lunch, 'off_dinner', off_dinner, 'reason', reason)
           order by from_date), '[]'::jsonb)
    into v_periods
    from public.meal_off_periods where member_id = auth.uid() and status = 'ACTIVE' and to_date >= v_today;
  return jsonb_build_object('today', v_today, 'breakfast', v_b, 'lunch', v_l, 'dinner', v_d, 'suspended', v_susp, 'periods', v_periods);
end $function$;

CREATE OR REPLACE FUNCTION public.get_my_notifications(p_limit integer DEFAULT 50)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', x.id, 'kind', x.kind, 'level', x.level, 'title', x.title, 'body', x.body,
      'dept', x.department,
      'created_local', to_char(x.created_at at time zone 'Asia/Dhaka', 'YYYY-MM-DD HH24:MI'),
      'read', x.read_at is not null) order by x.created_at desc)
    from (select * from public.notifications where user_id = auth.uid() order by created_at desc limit greatest(1, least(p_limit, 100))) x
  ), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.get_my_popups()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', x.id, 'kind', x.kind, 'level', x.level, 'title', x.title, 'body', x.body,
      'dept', x.department,
      'created_local', to_char(x.created_at at time zone 'Asia/Dhaka', 'YYYY-MM-DD HH24:MI'), 'read', x.read_at is not null)
      order by x.created_at desc)
    from (select * from public.notifications
          where user_id = auth.uid() and popup and popup_seen_at is null and kind in ('NOTICE','MEETING')
          order by created_at desc limit 5) x
  ), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.get_notice_history()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_admin boolean := public.is_admin();
begin
  if not public.can_publish_notice() then raise exception 'forbidden'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', n.id, 'title', n.title, 'body', n.body, 'level', n.level, 'audience', n.audience,
      'notice_type', n.notice_type, 'show_popup', n.show_popup, 'department', n.department,
      'created_local', to_char(n.created_at at time zone 'Asia/Dhaka', 'YYYY-MM-DD HH24:MI'),
      'recipients', c.total, 'delivered', c.delivered, 'read_count', c.readn) order by n.created_at desc)
    from (select * from public.notices where v_admin or created_by = auth.uid() order by created_at desc limit 30) n
    left join lateral (select count(*) as total, count(delivered_at) as delivered, count(read_at) as readn
                       from public.notifications where ref_id = n.id and kind in ('NOTICE','MEETING')) c on true
  ), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.get_notification_prefs()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v text[];
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  select muted_kinds into v from public.notification_prefs where user_id = auth.uid();
  return jsonb_build_object('muted_kinds', coalesce(to_jsonb(v), '[]'::jsonb), 'mutable_kinds', to_jsonb(public.mutable_notification_kinds()));
end $function$;

CREATE OR REPLACE FUNCTION public.get_or_create_private(p_member uuid DEFAULT NULL::uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_member uuid; v_id uuid;
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  if public.app_role() = 'MEMBER' then v_member := auth.uid();
  elsif public.is_admin() then v_member := p_member;
  else raise exception 'forbidden'; end if;
  if v_member is null or not exists (select 1 from public.profiles where id = v_member and role = 'MEMBER' and status = 'ACTIVE') then raise exception 'not_found'; end if;
  select id into v_id from public.conversations where kind = 'PRIVATE' and member_id = v_member;
  if not found then
    insert into public.conversations(kind, member_id, title) values ('PRIVATE', v_member, 'ব্যক্তিগত') on conflict do nothing returning id into v_id;
    if v_id is null then select id into v_id from public.conversations where kind = 'PRIVATE' and member_id = v_member; end if;
  end if;
  return v_id;
end $function$;

CREATE OR REPLACE FUNCTION public.get_receipt(p_payment_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_pay public.payments%rowtype; v_member public.profiles%rowtype; v_by text; v_mess text;
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  select * into v_pay from public.payments where id = p_payment_id;
  if not found then raise exception 'not_found'; end if;
  if v_pay.member_id <> auth.uid() and not public.can_manage_book(v_pay.book) then raise exception 'forbidden'; end if;
  select * into v_member from public.profiles where id = v_pay.member_id;
  select full_name into v_by from public.profiles where id = v_pay.received_by;
  select value #>> '{}' into v_mess from public.app_settings where key = 'mess_name';
  return jsonb_build_object('receipt_no', v_pay.receipt_no, 'status', v_pay.status, 'amount_minor', v_pay.amount_minor,
    'method', v_pay.method, 'paid_date', v_pay.paid_date, 'note', v_pay.note, 'txn_ref', v_pay.txn_ref, 'book', v_pay.book,
    'created_at', v_pay.created_at,
    'created_local', to_char(v_pay.created_at at time zone 'Asia/Dhaka', 'YYYY-MM-DD HH24:MI'),
    'reversed_local', case when v_pay.reversed_at is null then null else to_char(v_pay.reversed_at at time zone 'Asia/Dhaka', 'YYYY-MM-DD HH24:MI') end,
    'member_name', v_member.full_name, 'member_code', v_member.member_code,
    'member_phone', v_member.phone, 'received_by', v_by, 'mess_name', coalesce(v_mess, 'Smart Mess'),
    'reversal_reason', v_pay.reversal_reason, 'reversed_at', v_pay.reversed_at);
end $function$;

CREATE OR REPLACE FUNCTION public.get_rice_summary(p_month date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_start date; v_end date; v_all boolean := public.has_meal_access();
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  v_start := date_trunc('month', coalesce(p_month, public.mess_today()))::date;
  v_end := (v_start + interval '1 month - 1 day')::date;
  return (
    with r as (
      select p.id, p.full_name, p.member_code,
             public.rice_required(p.id, v_start) as req, public.rice_submitted(p.id, v_start) as sub,
             greatest(-public.rice_carry_in(p.id, v_start), 0) as carry_due, greatest(public.rice_carry_in(p.id, v_start), 0) as carry_extra
      from public.profiles p where p.role = 'MEMBER' and p.join_date <= v_end
    )
    select jsonb_build_object('month_start', v_start, 'default_required_grams', public.setting_int('rice_required_grams', 0),
      'total_required_grams', coalesce(sum(req), 0), 'total_submitted_grams', coalesce(sum(sub), 0),
      'total_due_grams', coalesce(sum(greatest(req - sub, 0)), 0), 'total_extra_grams', coalesce(sum(greatest(sub - req, 0)), 0),
      'total_carry_due_grams', coalesce(sum(carry_due), 0), 'total_carry_extra_grams', coalesce(sum(carry_extra), 0),
      'members', coalesce(jsonb_agg(jsonb_build_object('id', id, 'full_name', full_name, 'member_code', member_code,
          'required_grams', req, 'submitted_grams', sub, 'due_grams', greatest(req - sub, 0), 'extra_grams', greatest(sub - req, 0),
          'carry_due_grams', carry_due, 'carry_extra_grams', carry_extra,
          'total_due_grams', greatest(req - sub, 0) + carry_due, 'total_extra_grams', greatest(sub - req, 0) + carry_extra)
          order by member_code) filter (where v_all or id = auth.uid()), '[]'::jsonb))
    from r);
end $function$;

CREATE OR REPLACE FUNCTION public.get_scheduled_notices()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.can_publish_notice() then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('id', s.id, 'title', s.title, 'body', s.body, 'level', s.level,
      'audience', s.audience, 'notice_type', s.notice_type, 'show_popup', s.show_popup, 'department', s.department,
      'scheduled_local', to_char(s.scheduled_at at time zone 'Asia/Dhaka', 'YYYY-MM-DD HH24:MI'),
      'created_by_name', (select full_name from public.profiles where id = s.created_by))
      order by s.scheduled_at)
    from public.scheduled_notices s
    where s.status = 'PENDING' and (public.is_admin() or s.created_by = auth.uid())), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.get_seat_rent_policy()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  return jsonb_build_object('daily_minor', public.setting_int('seat_rent_daily_minor', 0));
end $function$;

CREATE OR REPLACE FUNCTION public.get_transparency(p_book text DEFAULT 'MESS'::text, p_month date DEFAULT NULL::date)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_start date; v_end date; v_result jsonb;
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  if p_book not in ('MESS','UTILITY') then raise exception 'invalid_value'; end if;
  v_start := date_trunc('month', coalesce(p_month, public.mess_today()))::date;
  v_end := (v_start + interval '1 month - 1 day')::date;
  with ev as (
    select e.*, (e.ev_at at time zone 'Asia/Dhaka')::date as d,
           case when e.ev = 'PAYMENT' then e.inc when e.ev = 'PAYMENT_REVERSAL' then -e.exp else 0 end as coll,
           case when e.ev = 'EXPENSE' then e.exp when e.ev = 'EXPENSE_VOID' then -e.inc else 0 end as spent
    from public.cash_events(p_book) e
  ),
  m as (select * from ev where d between v_start and v_end),
  months as (select generate_series((v_start - interval '5 months')::date, v_start, interval '1 month')::date as ms),
  bal as (
    select member_id, sum(amount_minor) as b from public.ledger_entries where book = p_book group by member_id
  )
  select jsonb_build_object(
    'book', p_book, 'month_start', v_start, 'month_end', v_end, 'through', least(v_end, public.mess_today()),
    'updated_local', to_char(now() at time zone 'Asia/Dhaka', 'YYYY-MM-DD HH24:MI'),
    'opening_minor', (select coalesce(sum(inc - exp), 0) from ev where d < v_start),
    'collected_minor', (select coalesce(sum(coll), 0) from m),
    'expense_minor', (select coalesce(sum(spent), 0) from m),
    'closing_minor', (select coalesce(sum(inc - exp), 0) from ev where d <= v_end),
    'cash_minor', (select coalesce(sum(coll), 0) from m where method = 'CASH'),
    'digital_minor', (select coalesce(sum(coll), 0) from m where method is not null and method <> 'CASH'),
    'by_method', coalesce((select jsonb_agg(jsonb_build_object('method', method, 'amount_minor', s) order by method)
        from (select method, sum(coll) as s from m where method is not null group by method having sum(coll) <> 0) x), '[]'::jsonb),
    'by_category', coalesce((select jsonb_agg(jsonb_build_object('category', category, 'amount_minor', s) order by s desc)
        from (select category, sum(spent) as s from m where ev in ('EXPENSE','EXPENSE_VOID') group by category having sum(spent) <> 0) x), '[]'::jsonb),
    'total_due_minor', (select coalesce(sum(greatest(b, 0)), 0) from bal),
    'total_advance_minor', (select coalesce(sum(greatest(-b, 0)), 0) from bal),
    'fines_minor', case when p_book = 'MESS' then (select coalesce(sum(amount_minor), 0) from public.ledger_entries
                        where book = 'MESS' and category = 'FINE' and period_month between v_start and v_end) else 0 end,
    'held', coalesce((select jsonb_agg(jsonb_build_object('name', pr.full_name, 'received_minor', h.rec, 'spent_minor', h.sp, 'net_minor', h.rec - h.sp) order by pr.full_name)
        from (select holder_id, sum(coll) as rec, sum(spent) as sp from ev where d <= v_end and holder_id is not null group by holder_id) h
        join public.profiles pr on pr.id = h.holder_id where h.rec <> 0 or h.sp <> 0), '[]'::jsonb),
    'trend', (select jsonb_agg(jsonb_build_object('month', to_char(ms, 'YYYY-MM-DD'),
        'collected_minor', (select coalesce(sum(coll), 0) from ev where date_trunc('month', d)::date = ms),
        'expense_minor', (select coalesce(sum(spent), 0) from ev where date_trunc('month', d)::date = ms)) order by ms) from months),
    'recent_expenses', coalesce((select jsonb_agg(jsonb_build_object('date', x.expense_date, 'category', x.category,
        'description', x.description, 'amount_minor', x.amount_minor, 'by_name', pr.full_name) order by x.created_at desc)
        from (select * from public.expenses where status = 'ACTIVE' and public.expense_book(category) = p_book
              order by created_at desc limit 10) x left join public.profiles pr on pr.id = x.added_by), '[]'::jsonb)
  ) into v_result;
  return v_result;
end $function$;

CREATE OR REPLACE FUNCTION public.hide_feedback(p_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  update public.feedback set hidden = true, updated_day = public.mess_today() where id = p_id and not hidden;
  if not found then raise exception 'not_found'; end if;
  perform public.write_audit(auth.uid(), 'FEEDBACK_HIDE', 'feedback', p_id::text, null, null, trim(p_reason));
end $function$;

CREATE OR REPLACE FUNCTION public.is_manager_as(p_user uuid, p_type text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(exists (
    select 1 from public.manager_roles m join public.profiles p on p.id = m.user_id
    where m.user_id = p_user and m.manager_type = p_type and m.active and p.status = 'ACTIVE' and p.role = 'MEMBER'), false)
$function$;

CREATE OR REPLACE FUNCTION public.list_managers()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object('user_id', m.user_id, 'full_name', p.full_name, 'member_code', p.member_code,
           'manager_type', m.manager_type, 'active', m.active, 'can_general_notice', m.can_general_notice,
           'can_meeting_notice', m.can_meeting_notice) order by m.manager_type, p.full_name)
         from public.manager_roles m join public.profiles p on p.id = m.user_id), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.log_duty(p_duty uuid, p_action text, p_from text, p_to text, p_note text)
 RETURNS void
 LANGUAGE sql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  insert into public.duty_history(duty_id, actor_id, action, from_status, to_status, note) values (p_duty, auth.uid(), p_action, p_from, p_to, p_note)
$function$;

CREATE OR REPLACE FUNCTION public.log_report_export(p_kind text, p_month date)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  if p_kind is null or p_kind not in ('MEMBERS','CASH_MESS','CASH_UTILITY','FINES') then raise exception 'invalid_value'; end if;
  perform public.write_audit(auth.uid(), 'REPORT_EXPORT', 'report', p_kind, null, jsonb_build_object('month', p_month), null);
end $function$;

CREATE OR REPLACE FUNCTION public.mark_all_notifications_read()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  update public.notifications set read_at = now() where user_id = auth.uid() and read_at is null;
end $function$;

CREATE OR REPLACE FUNCTION public.mark_conversation_read(p_conversation uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.chat_can_access(p_conversation) then raise exception 'forbidden'; end if;
  insert into public.conversation_reads(conversation_id, user_id, last_read_at) values (p_conversation, auth.uid(), now())
    on conflict (conversation_id, user_id) do update set last_read_at = now();
  update public.notifications set read_at = now() where user_id = auth.uid() and kind = 'MESSAGE' and ref_id = p_conversation and read_at is null;
end $function$;

CREATE OR REPLACE FUNCTION public.mark_notifications_read(p_ids uuid[])
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  update public.notifications set read_at = now() where user_id = auth.uid() and id = any(p_ids) and read_at is null;
end $function$;

CREATE OR REPLACE FUNCTION public.mark_popup_seen(p_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  update public.notifications set popup_seen_at = now(), read_at = coalesce(read_at, now())
    where id = p_id and user_id = auth.uid();
end $function$;

CREATE OR REPLACE FUNCTION public.member_rent_days(p_member uuid, p_month date)
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select greatest(0, (least((p_month + interval '1 month - 1 day')::date,
                            coalesce((select leave_date from public.departures where member_id = p_member and status in ('PENDING','SETTLED')), 'infinity'::date))
                 - greatest(p_month, (select join_date from public.profiles where id = p_member)) + 1)::int)
  from public.profiles where id = p_member
$function$;

CREATE OR REPLACE FUNCTION public.member_total_due(p_member uuid)
 RETURNS bigint
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  -- Dues of each book are added; an advance in one book never cancels a due in the other.
  select coalesce(sum(greatest(b, 0)), 0)::bigint
  from (select sum(amount_minor) as b from public.ledger_entries where member_id = p_member group by book) x
$function$;

CREATE OR REPLACE FUNCTION public.mess_today()
 RETURNS date
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  select (now() at time zone 'Asia/Dhaka')::date
$function$;

CREATE OR REPLACE FUNCTION public.month_close_blocker(p_month date)
 RETURNS text
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_m date := date_trunc('month', p_month)::date; v_end date := (date_trunc('month', p_month)::date + interval '1 month - 1 day')::date; v_first date;
begin
  if exists (select 1 from public.month_locks where month = v_m) then return 'already_closed'; end if;
  if v_end >= public.mess_today() then return 'month_not_ended'; end if;
  select least(coalesce((select min(period_month) from public.ledger_entries), v_m),
               coalesce((select date_trunc('month', min(expense_date))::date from public.expenses), v_m)) into v_first;
  if exists (select 1 from generate_series(v_first::timestamp, (v_m - interval '1 month')::timestamp, interval '1 month') g
             where not exists (select 1 from public.month_locks l where l.month = g::date)) then return 'earlier_month_open'; end if;
  if exists (select 1 from public.expenses where category = 'MARKET' and status = 'ACTIVE' and expense_date between v_m and v_end)
     and not exists (select 1 from public.ledger_entries where category = 'MEAL' and kind = 'CHARGE' and period_month = v_m) then
    return 'meal_charges_not_posted';
  end if;
  return null;
end $function$;

CREATE OR REPLACE FUNCTION public.msg_json(m messages)
 RETURNS jsonb
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select jsonb_build_object('id', m.id, 'conversation_id', m.conversation_id, 'sender_id', m.sender_id,
    'sender_name', (select full_name from public.profiles where id = m.sender_id),
    'body', case when m.deleted then null else m.body end,
    'ts', public.to_micros(m.created_at), 'updated_ts', public.to_micros(m.updated_at),
    'at_local', to_char(m.created_at at time zone 'Asia/Dhaka', 'YYYY-MM-DD HH24:MI'),
    'edited', m.edited_at is not null, 'deleted', m.deleted)
$function$;

CREATE OR REPLACE FUNCTION public.mutable_notification_kinds()
 RETURNS text[]
 LANGUAGE sql
 IMMUTABLE
AS $function$ select array['MEAL_OFF','GUEST_MEAL','RICE','MESSAGE','NOTICE'] $function$;

CREATE OR REPLACE FUNCTION public.notify(p_user uuid, p_kind text, p_level text, p_title text, p_body text, p_ref uuid, p_by uuid DEFAULT NULL::uuid, p_dept text DEFAULT 'GENERAL'::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if p_user is null or not exists (select 1 from public.profiles where id = p_user) then return; end if;
  if p_kind = any(public.mutable_notification_kinds()) and exists (
    select 1 from public.notification_prefs where user_id = p_user and p_kind = any(muted_kinds)) then
    return;
  end if;
  insert into public.notifications(user_id, kind, level, title, body, ref_id, created_by, department)
  values (p_user, p_kind, p_level, left(p_title, 120), left(p_body, 1000), p_ref, p_by, p_dept);
end $function$;

CREATE OR REPLACE FUNCTION public.override_meal_suspension(p_member uuid, p_days integer, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_today date := public.mess_today(); v_susp public.meal_suspensions%rowtype;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  if p_days is null or p_days < 1 or p_days > 30 then raise exception 'invalid_value'; end if;
  if not exists (select 1 from public.profiles where id = p_member and role = 'MEMBER') then raise exception 'not_found'; end if;
  insert into public.due_states(member_id) values (p_member) on conflict (member_id) do nothing;
  update public.due_states set override_until = v_today + p_days, override_by = auth.uid(), override_reason = trim(p_reason) where member_id = p_member;
  select * into v_susp from public.meal_suspensions where member_id = p_member and to_date is null for update;
  if found then
    update public.meal_suspensions set to_date = greatest(v_today - 1, from_date - 1) where id = v_susp.id;
  end if;
  perform public.write_audit(auth.uid(), 'MEAL_SUSPEND_OVERRIDE', 'profile', p_member::text, null,
    jsonb_build_object('days', p_days, 'until', v_today + p_days), trim(p_reason));
  perform public.notify(p_member, 'DUE', 'IMPORTANT', 'মিলের সাময়িক ছাড়',
    'অ্যাডমিন আপনাকে ' || p_days || ' দিনের জন্য মিল স্থগিত না করার ছাড় দিয়েছেন। এর মধ্যে বকেয়া পরিশোধ করুন।', null, auth.uid());
end $function$;

CREATE OR REPLACE FUNCTION public.password_changed()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  update public.profiles set must_change_password = false where id = auth.uid();
end $function$;

CREATE OR REPLACE FUNCTION public.pause_duty_rotation(p_type text, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_main_admin() then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  update public.duty_rotation_rules set active = false, updated_at = now() where duty_type = p_type and active;
  if not found then raise exception 'not_found'; end if;
  perform public.write_audit(auth.uid(), 'DUTY_ROTATION_PAUSE', 'duty_rotation', p_type, null, null, trim(p_reason));
end $function$;

CREATE OR REPLACE FUNCTION public.pay_fine(p_fine uuid, p_amount_minor bigint, p_method text, p_date date, p_note text, p_txn_ref text, p_request_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare f public.fines%rowtype; v_paid bigint; r jsonb; v_pid uuid; v_voided boolean; v_prev public.payments%rowtype;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  if p_request_id is null then raise exception 'request_id_required'; end if;
  select * into v_prev from public.payments where client_request_id = p_request_id and received_by = auth.uid();
  if found then return jsonb_build_object('payment_id', v_prev.id, 'receipt_no', v_prev.receipt_no); end if;
  select * into f from public.fines where id = p_fine for update;
  if not found then raise exception 'not_found'; end if;
  select (l.reversed_by is not null) into v_voided from public.ledger_entries l where l.id = f.ledger_entry_id;
  if v_voided then raise exception 'fine_voided'; end if;
  select coalesce(sum(fp.amount_minor), 0) into v_paid from public.fine_payments fp join public.payments pm on pm.id = fp.payment_id
    where fp.fine_id = f.id and pm.status = 'ACTIVE';
  if p_amount_minor is null or p_amount_minor < 1 or p_amount_minor > f.amount_minor - v_paid then raise exception 'invalid_amount'; end if;
  r := public.record_payment(f.member_id, p_amount_minor, p_method, p_date, 'জরিমানা: ' || left(f.reason, 60), p_txn_ref, p_request_id, 'MESS');
  v_pid := (r->>'payment_id')::uuid;
  insert into public.fine_payments(fine_id, payment_id, amount_minor) values (f.id, v_pid, p_amount_minor) on conflict (payment_id) do nothing;
  perform public.write_audit(auth.uid(), 'FINE_PAY', 'fine', f.id::text, null, jsonb_build_object('amount_minor', p_amount_minor, 'receipt_no', r->>'receipt_no'), null);
  return r;
end $function$;

CREATE OR REPLACE FUNCTION public.post_meal_charges(p_month date, p_force boolean, p_reason text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_start date; v_end date; v_sum jsonb; e jsonb; v_cnt int := 0; v_ins int;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  v_start := date_trunc('month', p_month)::date;
  v_end := (v_start + interval '1 month - 1 day')::date;
  if v_end >= public.mess_today() then
    if not (coalesce(p_force, false) and public.is_main_admin()) then raise exception 'month_not_ended'; end if;
    if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  end if;
  v_sum := public.get_meal_summary(v_start);
  for e in select * from jsonb_array_elements(v_sum->'members') loop
    if (e->>'cost_minor')::bigint > 0 then
      insert into public.ledger_entries(member_id, period_month, entry_date, kind, category, amount_minor, description, request_id, created_by)
        values ((e->>'id')::uuid, v_start, public.mess_today(), 'CHARGE', 'MEAL', (e->>'cost_minor')::bigint,
                'মিল খরচ (' || to_char(v_start, 'YYYY-MM') || ')', gen_random_uuid(), auth.uid())
        on conflict (member_id, period_month) where category = 'MEAL' and kind = 'CHARGE' and reversed_by is null do nothing;
      get diagnostics v_ins = row_count;
      v_cnt := v_cnt + v_ins;
    end if;
  end loop;
  perform public.write_audit(auth.uid(), 'MEAL_CHARGES_POST', 'ledger', v_start::text, null,
    jsonb_build_object('month', v_start, 'posted', v_cnt, 'forced', coalesce(p_force, false)), nullif(trim(coalesce(p_reason,'')), ''));
  return v_cnt;
end $function$;

CREATE OR REPLACE FUNCTION public.process_duty_rotations()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r public.duty_rotation_rules%rowtype; v_today date := public.mess_today(); v_due date; v_member uuid; v_tries int; v_new_cursor int; v_did uuid;
begin
  for r in select * from public.duty_rotation_rules where active = true for update loop
    v_due := coalesce(r.last_generated_date + r.interval_days, r.start_date);
    if v_due > v_today then continue; end if;
    v_due := greatest(v_due, v_today - 1);
    v_member := null; v_tries := 0; v_new_cursor := r.cursor_index;
    while v_tries < array_length(r.member_ids, 1) loop
      if exists (select 1 from public.profiles where id = r.member_ids[v_new_cursor + 1] and role = 'MEMBER' and status = 'ACTIVE') then
        v_member := r.member_ids[v_new_cursor + 1];
        exit;
      end if;
      v_new_cursor := (v_new_cursor + 1) % array_length(r.member_ids, 1);
      v_tries := v_tries + 1;
    end loop;
    if v_member is null then
      update public.duty_rotation_rules set last_generated_date = v_today, updated_at = now() where duty_type = r.duty_type;
      perform public.notify(x.id, 'DUTY', 'IMPORTANT', 'ডিউটি রোটেশন আটকে আছে',
        public.duty_label(r.duty_type) || ' রোটেশনের কোনো সদস্য এখন সক্রিয় নেই। নিয়ম ঠিক করুন।', null, null)
        from (select id from public.profiles where role in ('ADMIN','MAIN_ADMIN') and status = 'ACTIVE') x;
      continue;
    end if;
    if not exists (select 1 from public.duties where member_id = v_member and duty_type = r.duty_type and duty_date = v_due
                   and status in ('PENDING','COMPLETED','CANNOT_COMPLETE')) then
      insert into public.duties(member_id, duty_type, duty_date, notes, assigned_by, client_request_id)
        values (v_member, r.duty_type, v_due, 'স্বয়ংক্রিয় রোটেশন', r.created_by, gen_random_uuid())
        returning id into v_did;
      perform public.log_duty(v_did, 'ASSIGNED', null, 'PENDING', 'স্বয়ংক্রিয় রোটেশন');
      perform public.notify(v_member, 'DUTY', 'NORMAL', 'নতুন ডিউটি (স্বয়ংক্রিয়)',
        public.duty_label(r.duty_type) || ' ডিউটি: ' || to_char(v_due, 'YYYY-MM-DD'), v_did, r.created_by);
    end if;
    update public.duty_rotation_rules set cursor_index = (v_new_cursor + 1) % array_length(r.member_ids, 1),
      last_generated_date = v_due, updated_at = now() where duty_type = r.duty_type;
  end loop;
end $function$;

CREATE OR REPLACE FUNCTION public.process_scheduled_notices()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare s record; v_id uuid; v_count int; v_kind text; r record;
begin
  for s in select * from public.scheduled_notices
           where status = 'PENDING' and scheduled_at <= now()
           order by scheduled_at limit 5 for update skip locked
  loop
    if not public.can_publish_notice_as(s.created_by) then
      update public.scheduled_notices set status = 'CANCELLED', cancel_reason = 'পাঠানোর আগে অনুমতি বাতিল হয়েছিল, তাই পাঠানো হয়নি' where id = s.id;
      continue;
    end if;
    if s.notice_type <> 'EMERGENCY_MEETING' and s.department <> 'GENERAL' and not public.is_manager_as(s.created_by, s.department)
       and not (select role in ('ADMIN','MAIN_ADMIN') from public.profiles where id = s.created_by) then
      update public.scheduled_notices set status = 'CANCELLED', cancel_reason = 'পাঠানোর আগে বিভাগের অনুমতি বাতিল হয়েছিল' where id = s.id;
      continue;
    end if;
    v_kind := case when s.notice_type = 'EMERGENCY_MEETING' then 'MEETING' else 'NOTICE' end;
    insert into public.notices(title, body, level, audience, created_by, client_request_id, notice_type, show_popup, department)
      values (s.title, s.body, s.level, s.audience, s.created_by, gen_random_uuid(), s.notice_type, s.show_popup, s.department)
      returning id into v_id;
    v_count := 0;
    for r in select id from public.profiles
             where status = 'ACTIVE' and id <> s.created_by
               and ((s.audience = 'MEMBERS' and role = 'MEMBER') or (s.audience = 'ADMINS' and role in ('ADMIN','MAIN_ADMIN')) or s.audience = 'EVERYONE') loop
      if v_kind = 'NOTICE' and exists (select 1 from public.notification_prefs where user_id = r.id and 'NOTICE' = any(muted_kinds)) then continue; end if;
      insert into public.notifications(user_id, kind, level, title, body, ref_id, created_by, popup, department)
        values (r.id, v_kind, s.level, s.title, s.body, v_id, s.created_by, s.show_popup, s.department);
      v_count := v_count + 1;
    end loop;
    update public.scheduled_notices set status = 'SENT', sent_notice_id = v_id where id = s.id;
    perform public.write_audit(s.created_by, 'NOTICE_CREATE', 'notice', v_id::text, null,
      jsonb_build_object('level', s.level, 'type', s.notice_type, 'popup', s.show_popup, 'audience', s.audience,
                         'department', s.department, 'recipients', v_count, 'scheduled', true), null);
  end loop;
end $function$;

CREATE OR REPLACE FUNCTION public.reassign_duty(p_id uuid, p_new_member uuid, p_reason text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v public.duties%rowtype; v_new uuid;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  select * into v from public.duties where id = p_id for update;
  if not found then raise exception 'not_found'; end if;
  if v.status not in ('PENDING','CANNOT_COMPLETE') then raise exception 'invalid_status'; end if;
  if p_new_member = v.member_id then raise exception 'invalid_value'; end if;
  if not exists (select 1 from public.profiles where id = p_new_member and role = 'MEMBER' and status = 'ACTIVE') then raise exception 'not_found'; end if;
  begin
    insert into public.duties(member_id, duty_type, duty_date, notes, assigned_by, reassigned_from)
      values (p_new_member, v.duty_type, v.duty_date, v.notes, auth.uid(), p_id) returning id into v_new;
  exception when unique_violation then raise exception 'duplicate_duty';
  end;
  update public.duties set status = 'REASSIGNED', reassigned_to = v_new where id = p_id;
  perform public.log_duty(p_id, 'REASSIGNED', v.status, 'REASSIGNED', trim(p_reason));
  perform public.log_duty(v_new, 'ASSIGNED_FROM_REASSIGN', null, 'PENDING', trim(p_reason));
  perform public.write_audit(auth.uid(), 'DUTY_REASSIGN', 'duty', p_id::text,
    jsonb_build_object('member', v.member_id), jsonb_build_object('member', p_new_member, 'new_duty', v_new), trim(p_reason));
  perform public.notify(v.member_id, 'DUTY', 'NORMAL', 'ডিউটি অন্যজনকে দেওয়া হয়েছে',
    to_char(v.duty_date, 'YYYY-MM-DD') || ' তারিখের ' || public.duty_label(v.duty_type) || ' ডিউটি আর আপনার নয়।', p_id, auth.uid());
  perform public.notify(p_new_member, 'DUTY', 'IMPORTANT', 'আপনাকে ডিউটি দেওয়া হয়েছে',
    public.duty_label(v.duty_type) || ' ডিউটি: ' || to_char(v.duty_date, 'YYYY-MM-DD'), v_new, auth.uid());
  return v_new;
end $function$;

CREATE OR REPLACE FUNCTION public.record_payment(p_member uuid, p_amount_minor bigint, p_method text, p_date date, p_note text, p_txn_ref text, p_request_id uuid, p_book text DEFAULT 'MESS'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid; v_no text; v_today date := public.mess_today();
begin
  if p_book not in ('MESS','UTILITY') then raise exception 'invalid_value'; end if;
  if not public.can_manage_book(p_book) then raise exception 'forbidden'; end if;
  if p_request_id is null then raise exception 'request_id_required'; end if;
  select id, receipt_no into v_id, v_no from public.payments where client_request_id = p_request_id and received_by = auth.uid();
  if found then return jsonb_build_object('payment_id', v_id, 'receipt_no', v_no); end if;
  if p_member = auth.uid() then raise exception 'cannot_self'; end if;
  if not exists (select 1 from public.profiles where id = p_member and role = 'MEMBER') then raise exception 'not_found'; end if;
  if p_amount_minor is null or p_amount_minor < 1 or p_amount_minor > 100000000 then raise exception 'invalid_amount'; end if;
  if p_method not in ('CASH','BKASH','NAGAD','BANK','OTHER') then raise exception 'invalid_value'; end if;
  if p_date is null or p_date > v_today or p_date < v_today - 90 then raise exception 'invalid_date'; end if;
  v_no := case when p_book = 'UTILITY' then 'UTL-' else 'RCPT-' end || to_char(v_today, 'YYMM') || '-' ||
          lpad(nextval((case when p_book = 'UTILITY' then 'public.utility_receipt_seq' else 'public.receipt_seq' end)::regclass)::text, 5, '0');
  insert into public.payments(member_id, amount_minor, method, paid_date, note, txn_ref, receipt_no, received_by, client_request_id, book)
    values (p_member, p_amount_minor, p_method, p_date, nullif(trim(coalesce(p_note,'')), ''), nullif(trim(coalesce(p_txn_ref,'')), ''), v_no, auth.uid(), p_request_id, p_book)
    on conflict (client_request_id) do nothing
    returning id into v_id;
  if v_id is null then raise exception 'duplicate_request'; end if;
  insert into public.ledger_entries(member_id, period_month, entry_date, kind, category, amount_minor, description, payment_id, request_id, created_by, book)
    values (p_member, date_trunc('month', p_date)::date, v_today, 'PAYMENT', 'PAYMENT', -p_amount_minor, 'পেমেন্ট ' || v_no, v_id, p_request_id, auth.uid(), p_book);
  perform public.write_audit(auth.uid(), 'PAYMENT_RECORD', 'payment', v_id::text, null,
    jsonb_build_object('member', p_member, 'amount_minor', p_amount_minor, 'method', p_method, 'receipt_no', v_no, 'book', p_book), null);
  return jsonb_build_object('payment_id', v_id, 'receipt_no', v_no);
end $function$;

CREATE OR REPLACE FUNCTION public.record_rice(p_member uuid, p_grams bigint, p_date date, p_note text, p_request_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid; v_today date := public.mess_today();
begin
  if not public.has_meal_access() then raise exception 'forbidden'; end if;
  if p_request_id is null then raise exception 'request_id_required'; end if;
  select id into v_id from public.rice_entries where request_id = p_request_id and member_id = p_member and kind = 'SUBMITTED';
  if found then return v_id; end if;
  if p_member = auth.uid() and not public.is_admin() then raise exception 'cannot_self'; end if;
  if not exists (select 1 from public.profiles where id = p_member and role = 'MEMBER') then raise exception 'not_found'; end if;
  if p_grams is null or p_grams < 1 or p_grams > 1000000 then raise exception 'invalid_amount'; end if;
  if p_date is null or p_date > v_today or p_date < v_today - 60 then raise exception 'invalid_date'; end if;
  insert into public.rice_entries(member_id, period_month, entry_date, kind, grams, note, recorded_by, request_id)
    values (p_member, date_trunc('month', p_date)::date, p_date, 'SUBMITTED', p_grams, nullif(trim(coalesce(p_note, '')), ''), auth.uid(), p_request_id)
    on conflict (request_id, member_id, kind) do nothing returning id into v_id;
  if v_id is null then raise exception 'duplicate_request'; end if;
  perform public.write_audit(auth.uid(), 'RICE_RECORD', 'rice', v_id::text, null, jsonb_build_object('member', p_member, 'grams', p_grams), null);
  perform public.notify(p_member, 'RICE', 'NORMAL', 'চাল জমা নেওয়া হয়েছে',
    'আপনার ' || trim(to_char(p_grams / 1000.0, 'FM999990.000'), '0') || ' কেজি চাল জমা নেওয়া হয়েছে।', v_id, auth.uid(), 'MEAL');
  return v_id;
end $function$;

CREATE OR REPLACE FUNCTION public.register_device_token(p_token text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  insert into public.device_tokens(token, user_id, updated_at) values (p_token, auth.uid(), now())
    on conflict (token) do update set user_id = auth.uid(), updated_at = now();
  delete from public.device_tokens where user_id = auth.uid() and token not in (
    select token from public.device_tokens where user_id = auth.uid() order by updated_at desc limit 5);
end $function$;

CREATE OR REPLACE FUNCTION public.reopen_month(p_month date, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_m date := date_trunc('month', p_month)::date; r record;
begin
  if not public.is_main_admin() then raise exception 'forbidden'; end if;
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

CREATE OR REPLACE FUNCTION public.respond_feedback(p_id uuid, p_status text, p_response text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_resp text := nullif(trim(coalesce(p_response, '')), '');
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  if p_status not in ('NEW','SEEN','RESOLVED','REJECTED') then raise exception 'invalid_value'; end if;
  if v_resp is not null and char_length(v_resp) > 500 then raise exception 'invalid_body'; end if;
  if p_status = 'REJECTED' and v_resp is null then raise exception 'reason_required'; end if;
  update public.feedback set status = p_status, response = coalesce(v_resp, response), updated_day = public.mess_today() where id = p_id and not hidden;
  if not found then raise exception 'not_found'; end if;
  perform public.write_audit(auth.uid(), 'FEEDBACK_RESPOND', 'feedback', p_id::text, null, jsonb_build_object('status', p_status), v_resp);
end $function$;

CREATE OR REPLACE FUNCTION public.reverse_charge(p_entry_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_led public.ledger_entries%rowtype; v_rev uuid;
begin
  if not (public.is_admin() or public.is_manager('BILL')) then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  select * into v_led from public.ledger_entries where id = p_entry_id and kind = 'CHARGE' and reversed_by is null for update;
  if not found then raise exception 'not_found'; end if;
  if not public.can_manage_book(v_led.book) then raise exception 'forbidden'; end if;
  if v_led.member_id = auth.uid() and not public.is_admin() then raise exception 'cannot_self'; end if;
  insert into public.ledger_entries(member_id, period_month, entry_date, kind, category, amount_minor, description, reverses_id, request_id, created_by, book)
    values (v_led.member_id, v_led.period_month, public.mess_today(), 'REVERSAL', v_led.category, -v_led.amount_minor,
            'চার্জ বাতিল', v_led.id, gen_random_uuid(), auth.uid(), v_led.book)
    returning id into v_rev;
  update public.ledger_entries set reversed_by = v_rev where id = v_led.id;
  perform public.write_audit(auth.uid(), 'CHARGE_REVERSE', 'ledger', p_entry_id::text,
    jsonb_build_object('amount_minor', v_led.amount_minor, 'category', v_led.category, 'book', v_led.book), null, trim(p_reason));
end $function$;

CREATE OR REPLACE FUNCTION public.reverse_payment(p_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_pay public.payments%rowtype; v_led public.ledger_entries%rowtype; v_rev uuid;
begin
  if not (public.is_admin() or public.is_manager('BILL')) then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  select * into v_pay from public.payments where id = p_id for update;
  if not found or v_pay.status <> 'ACTIVE' then raise exception 'not_found'; end if;
  if not public.can_manage_book(v_pay.book) then raise exception 'forbidden'; end if;
  if v_pay.member_id = auth.uid() and not public.is_admin() then raise exception 'cannot_self'; end if;
  select * into v_led from public.ledger_entries where payment_id = p_id and kind = 'PAYMENT' for update;
  update public.payments set status = 'REVERSED', reversal_reason = trim(p_reason), reversed_by = auth.uid(), reversed_at = now() where id = p_id;
  insert into public.ledger_entries(member_id, period_month, entry_date, kind, category, amount_minor, description, payment_id, reverses_id, request_id, created_by, book)
    values (v_led.member_id, v_led.period_month, public.mess_today(), 'REVERSAL', 'PAYMENT', -v_led.amount_minor,
            'পেমেন্ট বাতিল ' || v_pay.receipt_no, p_id, v_led.id, gen_random_uuid(), auth.uid(), v_led.book)
    returning id into v_rev;
  update public.ledger_entries set reversed_by = v_rev where id = v_led.id;
  perform public.write_audit(auth.uid(), 'PAYMENT_REVERSE', 'payment', p_id::text,
    jsonb_build_object('amount_minor', v_pay.amount_minor, 'receipt_no', v_pay.receipt_no), null, trim(p_reason));
end $function$;

CREATE OR REPLACE FUNCTION public.reverse_rice_entry(p_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v public.rice_entries%rowtype; v_rev uuid;
begin
  if not public.has_meal_access() then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  select * into v from public.rice_entries where id = p_id and kind in ('SUBMITTED','ADJUSTMENT') and reversed_by is null for update;
  if not found then raise exception 'not_found'; end if;
  if v.member_id = auth.uid() and not public.is_admin() then raise exception 'cannot_self'; end if;
  insert into public.rice_entries(member_id, period_month, entry_date, kind, grams, note, reverses_id, recorded_by, request_id)
    values (v.member_id, v.period_month, public.mess_today(), 'REVERSAL', -v.grams, 'বাতিল: ' || trim(p_reason), v.id, auth.uid(), gen_random_uuid())
    returning id into v_rev;
  update public.rice_entries set reversed_by = v_rev where id = v.id;
  perform public.write_audit(auth.uid(), 'RICE_REVERSE', 'rice', p_id::text, jsonb_build_object('grams', v.grams), null, trim(p_reason));
  perform public.notify(v.member_id, 'RICE', 'NORMAL', 'চালের এন্ট্রি বাতিল', 'আপনার একটি চালের এন্ট্রি বাতিল হয়েছে। কারণ: ' || trim(p_reason), p_id, auth.uid(), 'MEAL');
end $function$;

CREATE OR REPLACE FUNCTION public.rice_carry_in(p_member uuid, p_month date)
 RETURNS bigint
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(sum(public.rice_submitted(p_member, g::date) - public.rice_required(p_member, g::date)), 0)::bigint
  from generate_series(
    greatest(date_trunc('month', (select join_date from public.profiles where id = p_member))::date, (p_month - interval '24 months')::date)::timestamp,
    (p_month - interval '1 month')::timestamp, interval '1 month'
  ) g
$function$;

CREATE OR REPLACE FUNCTION public.rice_required(p_member uuid, p_month date)
 RETURNS bigint
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((select required_grams from public.rice_requirements where member_id = p_member and period_month = p_month),
                  public.setting_int('rice_required_grams', 0))::bigint
$function$;

CREATE OR REPLACE FUNCTION public.rice_submitted(p_member uuid, p_month date)
 RETURNS bigint
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(sum(grams), 0)::bigint from public.rice_entries where member_id = p_member and period_month = p_month
$function$;

CREATE OR REPLACE FUNCTION public.schedule_notice(p_title text, p_body text, p_level text, p_audience text, p_request_id uuid, p_type text, p_popup boolean, p_department text, p_scheduled_at timestamp with time zone)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid; v_level text; v_popup boolean; v_admin boolean := public.is_admin(); v_dept text := coalesce(p_department, 'GENERAL');
begin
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
end $function$;

CREATE OR REPLACE FUNCTION public.send_due_reminders(p_book text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r record; v_n int := 0;
begin
  if p_book not in ('MESS','UTILITY') then raise exception 'invalid_value'; end if;
  if not public.can_manage_book(p_book) then raise exception 'forbidden'; end if;
  if exists (select 1 from public.audit_logs where actor_id = auth.uid() and action = 'DUE_REMINDER'
             and target_id = p_book and created_at > now() - interval '12 hours') then raise exception 'too_soon'; end if;
  for r in select p.id, sum(l.amount_minor)::bigint as bal from public.profiles p
           join public.ledger_entries l on l.member_id = p.id and l.book = p_book
           where p.role = 'MEMBER' and p.status = 'ACTIVE' and p.id <> auth.uid()
           group by p.id having sum(l.amount_minor) > 0 loop
    perform public.notify(r.id, 'DUE', 'IMPORTANT', 'বকেয়ার স্মরণ',
      'আপনার ' || case when p_book = 'UTILITY' then 'বিদ্যুৎ ও রাঁধুনি বিলের' else 'মেসের' end || ' ৳ ' || public.fmt_minor(r.bal) || ' বাকি আছে। অনুগ্রহ করে পরিশোধ করুন।',
      null, auth.uid(), case when p_book = 'UTILITY' then 'BILL' else 'GENERAL' end);
    v_n := v_n + 1;
  end loop;
  perform public.write_audit(auth.uid(), 'DUE_REMINDER', 'book', p_book, null, jsonb_build_object('sent', v_n), null);
  return v_n;
end $function$;

CREATE OR REPLACE FUNCTION public.send_message(p_conversation uuid, p_id uuid, p_body text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_body text := trim(coalesce(p_body, '')); m public.messages%rowtype;
begin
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
end $function$;

CREATE OR REPLACE FUNCTION public.set_app_setting(p_key text, p_value jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_old jsonb;
begin
  if not public.is_main_admin() then raise exception 'forbidden'; end if;
  if p_key not in ('mess_name','max_members','max_admins','leaderboard_enabled') then raise exception 'unknown_setting'; end if;
  if p_key = 'leaderboard_enabled' and jsonb_typeof(p_value) <> 'boolean' then raise exception 'invalid_value'; end if;
  if p_key in ('max_members','max_admins') and (jsonb_typeof(p_value) <> 'number' or (p_value #>> '{}')::numeric not between 1 and 100) then raise exception 'invalid_value'; end if;
  if p_key = 'mess_name' and (jsonb_typeof(p_value) <> 'string' or char_length(trim(p_value #>> '{}')) not between 1 and 60) then raise exception 'invalid_value'; end if;
  select value into v_old from public.app_settings where key = p_key;
  insert into public.app_settings(key, value, updated_by, updated_at) values (p_key, p_value, auth.uid(), now())
    on conflict (key) do update set value = excluded.value, updated_by = excluded.updated_by, updated_at = now();
  perform public.write_audit(auth.uid(), 'SETTING_CHANGE', 'app_setting', p_key, to_jsonb(v_old), p_value, null);
end $function$;

CREATE OR REPLACE FUNCTION public.set_current_manager(p_target uuid, p_value boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_main_admin() then raise exception 'forbidden'; end if;
  if not exists (select 1 from public.profiles where id = p_target and status = 'ACTIVE') then raise exception 'not_found'; end if;
  if p_value then update public.profiles set is_current_manager = false where is_current_manager; end if;
  update public.profiles set is_current_manager = p_value where id = p_target;
  perform public.write_audit(auth.uid(), 'MANAGER_SET', 'profile', p_target::text, null, jsonb_build_object('is_current_manager', p_value), null);
end $function$;

CREATE OR REPLACE FUNCTION public.set_due_policy(p_warning bigint, p_critical bigint, p_suspend boolean, p_notify boolean, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_old jsonb; r record;
begin
  if not public.is_main_admin() then raise exception 'forbidden'; end if;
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

CREATE OR REPLACE FUNCTION public.set_duty_rotation(p_type text, p_interval_days integer, p_member_ids uuid[], p_start_date date, p_notes text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_bad int;
begin
  if not public.is_main_admin() then raise exception 'forbidden'; end if;
  if p_type not in ('MARKET','TOILET','KITCHEN','OTHER') then raise exception 'invalid_value'; end if;
  if p_interval_days is null or p_interval_days < 1 or p_interval_days > 90 then raise exception 'invalid_value'; end if;
  if p_member_ids is null or array_length(p_member_ids, 1) is null or array_length(p_member_ids, 1) > 20 then raise exception 'invalid_value'; end if;
  if array_length(p_member_ids, 1) <> (select count(distinct x) from unnest(p_member_ids) x) then raise exception 'invalid_value'; end if;
  select count(*) into v_bad from unnest(p_member_ids) x
    where not exists (select 1 from public.profiles where id = x and role = 'MEMBER' and status = 'ACTIVE');
  if v_bad > 0 then raise exception 'not_found'; end if;
  if p_start_date is null or p_start_date < public.mess_today() - 1 then raise exception 'invalid_date'; end if;
  insert into public.duty_rotation_rules(duty_type, interval_days, member_ids, start_date, notes, created_by, cursor_index, last_generated_date, active)
    values (p_type, p_interval_days, p_member_ids, p_start_date, nullif(trim(coalesce(p_notes, '')), ''), auth.uid(), 0, null, true)
    on conflict (duty_type) do update set interval_days = excluded.interval_days, member_ids = excluded.member_ids,
      start_date = excluded.start_date, notes = excluded.notes, created_by = excluded.created_by,
      cursor_index = 0, last_generated_date = null, active = true, updated_at = now();
  perform public.write_audit(auth.uid(), 'DUTY_ROTATION_SET', 'duty_rotation', p_type, null,
    jsonb_build_object('interval_days', p_interval_days, 'members', array_length(p_member_ids, 1), 'start_date', p_start_date), null);
end $function$;

CREATE OR REPLACE FUNCTION public.set_headline(p_text text, p_enabled boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_old jsonb;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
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

CREATE OR REPLACE FUNCTION public.set_manager_role(p_user uuid, p_type text, p_active boolean, p_general boolean, p_meeting boolean, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_old jsonb;
begin
  if not public.is_main_admin() then raise exception 'forbidden'; end if;
  if p_type not in ('MEAL','BILL') then raise exception 'invalid_value'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  if not exists (select 1 from public.profiles where id = p_user and role = 'MEMBER' and status = 'ACTIVE') then raise exception 'not_found'; end if;
  if coalesce(p_active, false) and (select count(*) from public.manager_roles
       where manager_type = p_type and active and user_id <> p_user) >= 3 then raise exception 'manager_limit'; end if;
  select to_jsonb(m) - 'assigned_by' into v_old from public.manager_roles m where user_id = p_user and manager_type = p_type;
  insert into public.manager_roles(user_id, manager_type, can_general_notice, can_meeting_notice, active, assigned_by, assigned_at)
    values (p_user, p_type, coalesce(p_general, false), coalesce(p_meeting, false), coalesce(p_active, false), auth.uid(), now())
    on conflict (user_id, manager_type) do update set can_general_notice = excluded.can_general_notice,
      can_meeting_notice = excluded.can_meeting_notice, active = excluded.active, assigned_by = excluded.assigned_by, assigned_at = now();
  perform public.write_audit(auth.uid(), 'MANAGER_ROLE_SET', 'profile', p_user::text, v_old,
    jsonb_build_object('type', p_type, 'active', coalesce(p_active, false), 'general_notice', coalesce(p_general, false),
                       'meeting_notice', coalesce(p_meeting, false)), trim(p_reason));
  if coalesce(p_active, false) then
    perform public.notify(p_user, 'ROLE', 'IMPORTANT', 'নতুন দায়িত্ব',
      'আপনাকে ' || case p_type when 'MEAL' then 'মিল ম্যানেজার' else 'বিদ্যুৎ ও রাঁধুনি বিল ম্যানেজার' end || ' হিসেবে দায়িত্ব দেওয়া হয়েছে।', p_user, auth.uid());
  else
    perform public.notify(p_user, 'ROLE', 'IMPORTANT', 'দায়িত্ব বাতিল',
      case p_type when 'MEAL' then 'মিল ম্যানেজার' else 'বিদ্যুৎ ও রাঁধুনি বিল ম্যানেজার' end || ' দায়িত্ব থেকে আপনাকে অব্যাহতি দেওয়া হয়েছে।', p_user, auth.uid());
  end if;
end $function$;

CREATE OR REPLACE FUNCTION public.set_manager_rotation(p_member uuid, p_start date, p_end date, p_note text, p_allow_overlap boolean)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid;
begin
  if not public.is_main_admin() then raise exception 'forbidden'; end if;
  if p_start is null or p_end is null or p_end < p_start or p_end < public.mess_today() then raise exception 'invalid_dates'; end if;
  if not exists (select 1 from public.profiles where id = p_member and role = 'MEMBER' and status = 'ACTIVE') then raise exception 'not_found'; end if;
  begin
    insert into public.manager_rotation(member_id, start_date, end_date, note, allow_overlap, created_by)
      values (p_member, p_start, p_end, nullif(trim(coalesce(p_note, '')), ''), coalesce(p_allow_overlap, false), auth.uid()) returning id into v_id;
  exception when exclusion_violation then raise exception 'rotation_conflict';
  end;
  perform public.write_audit(auth.uid(), 'ROTATION_SET', 'profile', p_member::text, null,
    jsonb_build_object('start', p_start, 'end', p_end, 'overlap', coalesce(p_allow_overlap, false)), null);
  perform public.notify(p_member, 'ROLE', 'IMPORTANT', 'ম্যানেজারের দায়িত্ব',
    'আপনি ' || to_char(p_start, 'YYYY-MM-DD') || ' থেকে ' || to_char(p_end, 'YYYY-MM-DD') || ' পর্যন্ত মেসের ম্যানেজার।', v_id, auth.uid());
  return v_id;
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
  if v_old.role = 'MAIN_ADMIN' then raise exception 'forbidden'; end if;
  if v_old.role = 'ADMIN' and v_actor <> 'MAIN_ADMIN' then raise exception 'forbidden'; end if;
  update public.profiles set status = p_status where id = p_target;
  perform public.write_audit(auth.uid(), 'STATUS_CHANGE', 'profile', p_target::text,
    jsonb_build_object('status', v_old.status), jsonb_build_object('status', p_status), trim(p_reason));
end $function$;

CREATE OR REPLACE FUNCTION public.set_notification_prefs(p_muted_kinds text[])
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_clean text[];
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  select coalesce(array_agg(distinct k), '{}') into v_clean from unnest(coalesce(p_muted_kinds, '{}')) k where k = any(public.mutable_notification_kinds());
  insert into public.notification_prefs(user_id, muted_kinds) values (auth.uid(), v_clean)
    on conflict (user_id) do update set muted_kinds = excluded.muted_kinds;
end $function$;

CREATE OR REPLACE FUNCTION public.set_rice_policy(p_grams bigint, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_old text;
begin
  if not public.is_main_admin() then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  if p_grams is null or p_grams < 0 or p_grams > 1000000 then raise exception 'invalid_value'; end if;
  select value #>> '{}' into v_old from public.app_settings where key = 'rice_required_grams';
  insert into public.app_settings(key, value, updated_by, updated_at) values ('rice_required_grams', to_jsonb(p_grams), auth.uid(), now())
    on conflict (key) do update set value = excluded.value, updated_by = excluded.updated_by, updated_at = now();
  perform public.write_audit(auth.uid(), 'RICE_POLICY_SET', 'app_setting', 'rice_required_grams',
    jsonb_build_object('grams', v_old), jsonb_build_object('grams', p_grams), trim(p_reason));
end $function$;

CREATE OR REPLACE FUNCTION public.set_rice_requirement(p_member uuid, p_month date, p_grams bigint, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_m date := date_trunc('month', p_month)::date;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  if p_grams is null or p_grams < 0 or p_grams > 1000000 then raise exception 'invalid_value'; end if;
  if not exists (select 1 from public.profiles where id = p_member and role = 'MEMBER') then raise exception 'not_found'; end if;
  insert into public.rice_requirements(member_id, period_month, required_grams, set_by, reason)
    values (p_member, v_m, p_grams, auth.uid(), trim(p_reason))
    on conflict (member_id, period_month) do update set required_grams = excluded.required_grams, set_by = excluded.set_by, reason = excluded.reason, set_at = now();
  perform public.write_audit(auth.uid(), 'RICE_REQUIREMENT_SET', 'profile', p_member::text, null,
    jsonb_build_object('month', v_m, 'grams', p_grams), trim(p_reason));
end $function$;

CREATE OR REPLACE FUNCTION public.set_seat_rent_policy(p_daily_minor bigint, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_old text;
begin
  if not public.is_main_admin() then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  if p_daily_minor is null or p_daily_minor < 0 or p_daily_minor > 1000000 then raise exception 'invalid_value'; end if;
  select value #>> '{}' into v_old from public.app_settings where key = 'seat_rent_daily_minor';
  insert into public.app_settings(key, value, updated_by, updated_at) values ('seat_rent_daily_minor', to_jsonb(p_daily_minor), auth.uid(), now())
    on conflict (key) do update set value = excluded.value, updated_by = excluded.updated_by, updated_at = now();
  perform public.write_audit(auth.uid(), 'RENT_POLICY_SET', 'app_setting', 'seat_rent_daily_minor', jsonb_build_object('daily_minor', v_old),
    jsonb_build_object('daily_minor', p_daily_minor), trim(p_reason));
end $function$;

CREATE OR REPLACE FUNCTION public.set_typing(p_conversation uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.chat_can_access(p_conversation) then raise exception 'forbidden'; end if;
  insert into public.chat_typing(conversation_id, user_id, at) values (p_conversation, auth.uid(), now())
    on conflict (conversation_id, user_id) do update set at = now();
end $function$;

CREATE OR REPLACE FUNCTION public.setting_bool(p_key text, p_default boolean)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((select (value #>> '{}')::boolean from public.app_settings where key = p_key), p_default)
$function$;

CREATE OR REPLACE FUNCTION public.setting_int(p_key text, p_default integer)
 RETURNS integer
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((select (value #>> '{}')::int from public.app_settings where key = p_key), p_default)
$function$;

CREATE OR REPLACE FUNCTION public.split_charge(p_month date, p_category text, p_total_minor bigint, p_description text, p_request_id uuid, p_book text DEFAULT 'MESS'::text)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_m date; v_end date; v_n int; v_q bigint; v_r bigint; v_cur date := date_trunc('month', public.mess_today())::date; v_count int := 0; rec record; i int := 0;
begin
  if p_book not in ('MESS','UTILITY') then raise exception 'invalid_value'; end if;
  if not public.can_manage_book(p_book) then raise exception 'forbidden'; end if;
  if p_request_id is null then raise exception 'request_id_required'; end if;
  select count(*) into v_count from public.ledger_entries where request_id = p_request_id and kind = 'CHARGE';
  if v_count > 0 then return v_count; end if;
  if (p_book = 'MESS' and p_category not in ('SEAT_RENT','WIFI','GAS','WATER','FINE','OTHER'))
     or (p_book = 'UTILITY' and p_category not in ('ELECTRICITY','CHEF')) then raise exception 'invalid_category'; end if;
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

CREATE OR REPLACE FUNCTION public.start_departure(p_member uuid, p_leave_date date, p_note text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid;
begin
  if not public.is_main_admin() then raise exception 'forbidden'; end if;
  if not exists (select 1 from public.profiles where id = p_member and role = 'MEMBER' and status = 'ACTIVE') then raise exception 'not_found'; end if;
  if p_leave_date is null or p_leave_date < (select join_date from public.profiles where id = p_member) or p_leave_date > public.mess_today() + 30 then
    raise exception 'invalid_date';
  end if;
  if exists (select 1 from public.month_locks where month = date_trunc('month', p_leave_date)::date) then raise exception 'month_closed'; end if;
  insert into public.departures(member_id, leave_date, initiated_by, note) values (p_member, p_leave_date, auth.uid(), nullif(trim(coalesce(p_note, '')), ''))
    on conflict (member_id) do update set leave_date = excluded.leave_date, note = excluded.note, status = 'PENDING',
      settled_by = null, settled_at = null where public.departures.status = 'CANCELLED'
    returning id into v_id;
  if v_id is null then raise exception 'already_in_progress'; end if;
  perform public.write_audit(auth.uid(), 'DEPARTURE_START', 'profile', p_member::text, null, jsonb_build_object('leave_date', p_leave_date), trim(coalesce(p_note, '')));
  perform public.notify(p_member, 'STATUS', 'IMPORTANT', 'মেস ছাড়ার প্রক্রিয়া শুরু',
    to_char(p_leave_date, 'YYYY-MM-DD') || ' তারিখে আপনার মেস ছাড়ার হিসাব প্রস্তুত করা হচ্ছে। চূড়ান্ত হিসাব না মেলা পর্যন্ত অ্যাকাউন্ট সক্রিয় থাকবে।', v_id, auth.uid());
  return v_id;
end $function$;

CREATE OR REPLACE FUNCTION public.submit_feedback(p_kind text, p_topic text, p_body text, p_token_hash text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid; v_today date := public.mess_today(); v_n int; r record;
begin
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
end $function$;

CREATE OR REPLACE FUNCTION public.tg_auth_after_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_code text; v_inv public.invite_codes%rowtype; v_name text; m jsonb := new.raw_user_meta_data;
begin
  v_code := upper(trim(coalesce(m->>'invite_code', '')));
  select * into v_inv from public.invite_codes where code = v_code for update;
  v_name := trim(coalesce(m->>'full_name', ''));
  if char_length(v_name) < 2 then v_name := m->>'phone'; end if;
  insert into public.profiles(id, phone, full_name, member_code, role, room_no, seat_no,
                              father_name, father_phone, mother_name, mother_phone, guardian_waived)
  values (new.id, m->>'phone', left(v_name, 60), 'M-' || lpad(nextval('public.member_code_seq')::text, 3, '0'), v_inv.role,
          nullif(trim(coalesce(m->>'room_no', '')), ''), nullif(trim(coalesce(m->>'seat_no', '')), ''),
          nullif(trim(coalesce(m->>'father_name', '')), ''), nullif(trim(coalesce(m->>'father_phone', '')), ''),
          nullif(trim(coalesce(m->>'mother_name', '')), ''), nullif(trim(coalesce(m->>'mother_phone', '')), ''),
          v_inv.guardian_waived);
  update public.invite_codes set used_by = new.id, used_at = now() where code = v_inv.code;
  perform public.write_audit(new.id, 'REGISTER', 'profile', new.id::text, null,
    jsonb_build_object('role', v_inv.role, 'guardian_waived', v_inv.guardian_waived), null);
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.tg_auth_before_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_phone text; v_code text; v_inv public.invite_codes%rowtype;
  v_room text; v_seat text; v_fn text; v_fp text; v_mn text; v_mp text;
begin
  v_phone := coalesce(new.raw_user_meta_data->>'phone', '');
  v_code := upper(trim(coalesce(new.raw_user_meta_data->>'invite_code', '')));
  if v_phone !~ '^01[3-9][0-9]{8}$' or new.email is distinct from v_phone || '@mess.app' then
    raise exception 'invalid_registration';
  end if;
  select * into v_inv from public.invite_codes
    where code = v_code and used_by is null and (expires_at is null or expires_at > now()) for update;
  if not found then raise exception 'invalid_registration'; end if;

  v_room := nullif(trim(coalesce(new.raw_user_meta_data->>'room_no', '')), '');
  v_seat := nullif(trim(coalesce(new.raw_user_meta_data->>'seat_no', '')), '');
  if v_room is null or v_seat is null or char_length(v_room) > 20 or char_length(v_seat) > 20 then
    raise exception 'invalid_registration';
  end if;
  v_fn := nullif(trim(coalesce(new.raw_user_meta_data->>'father_name', '')), '');
  v_fp := nullif(trim(coalesce(new.raw_user_meta_data->>'father_phone', '')), '');
  v_mn := nullif(trim(coalesce(new.raw_user_meta_data->>'mother_name', '')), '');
  v_mp := nullif(trim(coalesce(new.raw_user_meta_data->>'mother_phone', '')), '');
  if (v_fn is null) <> (v_fp is null) or (v_mn is null) <> (v_mp is null) then raise exception 'invalid_registration'; end if;
  if v_fp is not null and (v_fp !~ '^01[3-9][0-9]{8}$' or char_length(v_fn) not between 2 and 60) then raise exception 'invalid_registration'; end if;
  if v_mp is not null and (v_mp !~ '^01[3-9][0-9]{8}$' or char_length(v_mn) not between 2 and 60) then raise exception 'invalid_registration'; end if;
  if not v_inv.guardian_waived and v_fn is null and v_mn is null then raise exception 'guardian_required'; end if;

  if v_inv.role = 'MEMBER' and (select count(*) from public.profiles where role = 'MEMBER') >= public.setting_int('max_members', 20) then
    raise exception 'mess_full';
  end if;
  if v_inv.role = 'ADMIN' and (select count(*) from public.profiles where role = 'ADMIN') >= public.setting_int('max_admins', 5) then
    raise exception 'admin_limit';
  end if;
  if v_inv.role = 'MAIN_ADMIN' and exists (select 1 from public.profiles where role = 'MAIN_ADMIN') then
    raise exception 'invalid_registration';
  end if;
  new.email_confirmed_at := coalesce(new.email_confirmed_at, now());
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.tg_evaluate_due()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform public.evaluate_due(new.member_id);
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.tg_fine_guard()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  if new.kind = 'CHARGE' and new.category = 'FINE' and coalesce(current_setting('app.fine_ok', true), '') <> 'on' then
    raise exception 'use_fines';
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.tg_ledger_immutable()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  if tg_op = 'DELETE' then raise exception 'ledger_immutable'; end if;
  if (new.id, new.member_id, new.period_month, new.entry_date, new.kind, new.category, new.amount_minor,
      new.description, new.payment_id, new.reverses_id, new.request_id, new.created_by, new.created_at, new.book)
     is distinct from
     (old.id, old.member_id, old.period_month, old.entry_date, old.kind, old.category, old.amount_minor,
      old.description, old.payment_id, old.reverses_id, old.request_id, old.created_by, old.created_at, old.book)
     or old.reversed_by is not null then
    raise exception 'ledger_immutable';
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.tg_lock_expenses()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if tg_op = 'INSERT' then perform public.assert_month_open(new.expense_date);
  elsif old.status is distinct from new.status then perform public.assert_month_open(old.expense_date);
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.tg_lock_guests()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if tg_op = 'INSERT' then perform public.assert_month_open(new.meal_date);
  elsif old.status is distinct from new.status then perform public.assert_month_open(old.meal_date);
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.tg_lock_ledger()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin perform public.assert_month_open(new.period_month); return new; end $function$;

CREATE OR REPLACE FUNCTION public.tg_lock_rice()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin perform public.assert_month_open(new.period_month); return new; end $function$;

CREATE OR REPLACE FUNCTION public.tg_notify_guest()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  perform public.notify(new.member_id, 'GUEST_MEAL', 'NORMAL', 'গেস্ট মিল যোগ হয়েছে',
    new.guests_count || ' জন গেস্ট (' || case new.slot when 'breakfast' then 'সকাল' when 'lunch' then 'দুপুর' else 'রাত' end
    || ', ' || new.meal_date || ') আপনার নামে যোগ হয়েছে।', new.id, new.added_by);
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.tg_notify_ledger()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_dept text := case when new.book = 'UTILITY' then 'BILL' else 'GENERAL' end;
begin
  if new.kind = 'CHARGE' then
    if new.category = 'MEAL' then
      perform public.notify(new.member_id, 'MEAL_CHARGE', 'NORMAL', 'মিলের খরচ যোগ হয়েছে',
        to_char(new.period_month, 'YYYY-MM') || ' মাসের মিল খরচ ৳ ' || public.fmt_minor(new.amount_minor) || ' আপনার খাতায় যোগ হয়েছে।', new.id, new.created_by, 'MEAL');
    else
      perform public.notify(new.member_id, 'CHARGE', 'NORMAL', 'নতুন চার্জ যোগ হয়েছে',
        public.cat_label(new.category) || ' বাবদ ৳ ' || public.fmt_minor(new.amount_minor) || ' চার্জ যোগ হয়েছে (' || to_char(new.period_month, 'YYYY-MM') || ')।', new.id, new.created_by, v_dept);
    end if;
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.tg_notify_meal_off()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_name text; r record;
begin
  select full_name into v_name from public.profiles where id = new.member_id;
  for r in select id from public.profiles where status = 'ACTIVE' and id <> new.member_id
           and (role in ('ADMIN','MAIN_ADMIN') or id in (select user_id from public.manager_roles where manager_type = 'MEAL' and active)) loop
    perform public.notify(r.id, 'MEAL_OFF', 'NORMAL', 'মিল বন্ধের অনুরোধ',
      coalesce(v_name, 'একজন সদস্য') || ' ' || new.from_date || ' থেকে ' || new.to_date || ' পর্যন্ত মিল বন্ধ রেখেছেন।', new.id, new.member_id, 'MEAL');
  end loop;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.tg_notify_message()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare c public.conversations%rowtype; r record; v_name text; v_title text;
begin
  select * into c from public.conversations where id = new.conversation_id;
  select full_name into v_name from public.profiles where id = new.sender_id;
  for r in select p.id, p.full_name from public.profiles p
           where p.status = 'ACTIVE' and p.id <> coalesce(new.sender_id, '00000000-0000-0000-0000-000000000000'::uuid)
             and (c.kind = 'GROUP'
                  or (c.kind = 'PRIVATE' and ((new.sender_id = c.member_id and p.role in ('ADMIN','MAIN_ADMIN'))
                                              or (new.sender_id is distinct from c.member_id and p.id = c.member_id)))) loop
    -- skip people who are looking at this chat right now, and skip when an unread alert already exists
    if exists (select 1 from public.conversation_reads cr where cr.conversation_id = c.id and cr.user_id = r.id and cr.last_read_at > now() - interval '20 seconds') then continue; end if;
    if exists (select 1 from public.notifications n where n.user_id = r.id and n.kind = 'MESSAGE' and n.ref_id = c.id and n.read_at is null) then continue; end if;
    v_title := case when c.kind = 'GROUP' then c.title when r.id = c.member_id then 'অ্যাডমিনের সঙ্গে' else coalesce(v_name, 'সদস্য') || ' (ব্যক্তিগত)' end;
    insert into public.notifications(user_id, kind, level, title, body, ref_id, created_by)
      values (r.id, 'MESSAGE', 'NORMAL', 'নতুন বার্তা: ' || left(v_title, 80), left(coalesce(v_name, 'কেউ') || ': ' || new.body, 200), c.id, new.sender_id);
  end loop;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.tg_notify_payment()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_what text := case when new.book = 'UTILITY' then 'বিদ্যুৎ ও রাঁধুনি বিলের ' else '' end;
        v_dept text := case when new.book = 'UTILITY' then 'BILL' else 'GENERAL' end;
begin
  if tg_op = 'INSERT' then
    perform public.notify(new.member_id, 'PAYMENT', 'NORMAL', 'পেমেন্ট গ্রহণ করা হয়েছে',
      'আপনার ' || v_what || '৳ ' || public.fmt_minor(new.amount_minor) || ' পেমেন্ট গ্রহণ করা হয়েছে। রসিদ নং ' || new.receipt_no || '।', new.id, new.received_by, v_dept);
  elsif old.status = 'ACTIVE' and new.status = 'REVERSED' then
    perform public.notify(new.member_id, 'PAYMENT_REVERSED', 'IMPORTANT', 'পেমেন্ট বাতিল করা হয়েছে',
      'রসিদ নং ' || new.receipt_no || ' এর ৳ ' || public.fmt_minor(new.amount_minor) || ' পেমেন্ট বাতিল হয়েছে। কারণ: ' || coalesce(new.reversal_reason, '—'), new.id, new.reversed_by, v_dept);
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.tg_notify_profile()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r record;
begin
  if tg_op = 'INSERT' then
    for r in select id from public.profiles where role in ('ADMIN','MAIN_ADMIN') and status = 'ACTIVE' and id <> new.id loop
      perform public.notify(r.id, 'NEW_MEMBER', 'NORMAL', 'নতুন সদস্য যোগ দিয়েছেন', new.full_name || ' (' || new.member_code || ') রেজিস্ট্রেশন করেছেন।', new.id, new.id);
    end loop;
  else
    if old.role <> new.role then
      perform public.notify(new.id, 'ROLE', 'IMPORTANT', 'আপনার রোল বদলেছে',
        'আপনার নতুন রোল: ' || case new.role when 'ADMIN' then 'অ্যাডমিন' when 'MAIN_ADMIN' then 'মূল অ্যাডমিন' else 'সদস্য' end, new.id, null);
    end if;
    if old.status <> new.status then
      perform public.notify(new.id, 'STATUS', 'IMPORTANT', 'অ্যাকাউন্টের অবস্থা বদলেছে',
        case new.status when 'ACTIVE' then 'আপনার অ্যাকাউন্ট আবার সক্রিয় করা হয়েছে।' else 'আপনার অ্যাকাউন্ট স্থগিত করা হয়েছে। অ্যাডমিনের সঙ্গে যোগাযোগ করুন।' end, new.id, null);
    end if;
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.tg_protect_main_admin()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  if tg_op = 'DELETE' then
    if old.role = 'MAIN_ADMIN' then raise exception 'main_admin_protected'; end if;
    return old;
  end if;
  if old.role = 'MAIN_ADMIN' and (new.role <> 'MAIN_ADMIN' or new.status <> 'ACTIVE') then
    raise exception 'main_admin_protected';
  end if;
  if new.role = 'MAIN_ADMIN' and old.role <> 'MAIN_ADMIN' then
    raise exception 'main_admin_protected';
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.tg_rice_immutable()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  if tg_op = 'DELETE' then raise exception 'rice_immutable'; end if;
  if (new.id, new.member_id, new.period_month, new.entry_date, new.kind, new.grams, new.note, new.reverses_id, new.recorded_by, new.request_id, new.created_at)
     is distinct from
     (old.id, old.member_id, old.period_month, old.entry_date, old.kind, old.grams, old.note, old.reverses_id, old.recorded_by, old.request_id, old.created_at)
     or old.reversed_by is not null then
    raise exception 'rice_immutable';
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.tg_touch_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin new.updated_at := now(); return new; end $function$;

CREATE OR REPLACE FUNCTION public.to_micros(p timestamp with time zone)
 RETURNS bigint
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$ select (extract(epoch from p) * 1000000)::bigint $function$;

CREATE OR REPLACE FUNCTION public.unregister_device_token(p_token text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  delete from public.device_tokens where token = p_token and user_id = auth.uid();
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
  if not (case when public.expense_book(v_row.category) = 'UTILITY' then public.can_manage_book('UTILITY') else public.has_meal_access() end) then
    raise exception 'forbidden';
  end if;
  update public.expenses set status = 'VOIDED', void_reason = trim(p_reason), voided_by = auth.uid(), voided_at = now() where id = p_id;
  perform public.write_audit(auth.uid(), 'EXPENSE_VOID', 'expense', p_id::text,
    jsonb_build_object('amount_minor', v_row.amount_minor, 'category', v_row.category), null, trim(p_reason));
end $function$;

CREATE OR REPLACE FUNCTION public.void_fine(p_fine uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare f public.fines%rowtype; v_paid bigint;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  select * into f from public.fines where id = p_fine for update;
  if not found then raise exception 'not_found'; end if;
  select coalesce(sum(fp.amount_minor), 0) into v_paid from public.fine_payments fp join public.payments pm on pm.id = fp.payment_id
    where fp.fine_id = f.id and pm.status = 'ACTIVE';
  if v_paid > 0 then raise exception 'fine_has_payments'; end if;
  perform public.reverse_charge(f.ledger_entry_id, p_reason);
  perform public.write_audit(auth.uid(), 'FINE_VOID', 'fine', f.id::text, null, null, trim(p_reason));
end $function$;

CREATE OR REPLACE FUNCTION public.void_guest_meal(p_id uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_row public.guest_meals%rowtype;
begin
  if not public.has_meal_access() then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  select * into v_row from public.guest_meals where id = p_id for update;
  if not found or v_row.status <> 'ACTIVE' then raise exception 'not_found'; end if;
  update public.guest_meals set status = 'VOIDED', void_reason = trim(p_reason), voided_by = auth.uid(), voided_at = now() where id = p_id;
  perform public.write_audit(auth.uid(), 'GUEST_MEAL_VOID', 'guest_meal', p_id::text,
    jsonb_build_object('count', v_row.guests_count, 'date', v_row.meal_date), null, trim(p_reason));
end $function$;

set check_function_bodies = on;

-- Triggers
drop trigger if exists on_auth_after_insert on auth.users;
CREATE TRIGGER on_auth_after_insert AFTER INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION tg_auth_after_insert();
drop trigger if exists on_auth_before_insert on auth.users;
CREATE TRIGGER on_auth_before_insert BEFORE INSERT ON auth.users FOR EACH ROW EXECUTE FUNCTION tg_auth_before_insert();
drop trigger if exists month_lock_expenses on public.expenses;
CREATE TRIGGER month_lock_expenses BEFORE INSERT OR UPDATE ON public.expenses FOR EACH ROW EXECUTE FUNCTION tg_lock_expenses();
drop trigger if exists month_lock_guests on public.guest_meals;
CREATE TRIGGER month_lock_guests BEFORE INSERT OR UPDATE ON public.guest_meals FOR EACH ROW EXECUTE FUNCTION tg_lock_guests();
drop trigger if exists notify_guest on public.guest_meals;
CREATE TRIGGER notify_guest AFTER INSERT ON public.guest_meals FOR EACH ROW EXECUTE FUNCTION tg_notify_guest();
drop trigger if exists evaluate_due_after_ledger on public.ledger_entries;
CREATE TRIGGER evaluate_due_after_ledger AFTER INSERT ON public.ledger_entries FOR EACH ROW EXECUTE FUNCTION tg_evaluate_due();
drop trigger if exists fine_guard on public.ledger_entries;
CREATE TRIGGER fine_guard BEFORE INSERT ON public.ledger_entries FOR EACH ROW EXECUTE FUNCTION tg_fine_guard();
drop trigger if exists ledger_immutable on public.ledger_entries;
CREATE TRIGGER ledger_immutable BEFORE DELETE OR UPDATE ON public.ledger_entries FOR EACH ROW EXECUTE FUNCTION tg_ledger_immutable();
drop trigger if exists month_lock_ledger on public.ledger_entries;
CREATE TRIGGER month_lock_ledger BEFORE INSERT ON public.ledger_entries FOR EACH ROW EXECUTE FUNCTION tg_lock_ledger();
drop trigger if exists notify_ledger on public.ledger_entries;
CREATE TRIGGER notify_ledger AFTER INSERT ON public.ledger_entries FOR EACH ROW EXECUTE FUNCTION tg_notify_ledger();
drop trigger if exists notify_meal_off on public.meal_off_periods;
CREATE TRIGGER notify_meal_off AFTER INSERT ON public.meal_off_periods FOR EACH ROW EXECUTE FUNCTION tg_notify_meal_off();
drop trigger if exists notify_message on public.messages;
CREATE TRIGGER notify_message AFTER INSERT ON public.messages FOR EACH ROW EXECUTE FUNCTION tg_notify_message();
drop trigger if exists notify_payment on public.payments;
CREATE TRIGGER notify_payment AFTER INSERT OR UPDATE ON public.payments FOR EACH ROW EXECUTE FUNCTION tg_notify_payment();
drop trigger if exists notify_profile on public.profiles;
CREATE TRIGGER notify_profile AFTER INSERT OR UPDATE OF role, status ON public.profiles FOR EACH ROW EXECUTE FUNCTION tg_notify_profile();
drop trigger if exists protect_main_admin on public.profiles;
CREATE TRIGGER protect_main_admin BEFORE DELETE OR UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION tg_protect_main_admin();
drop trigger if exists touch_updated_at on public.profiles;
CREATE TRIGGER touch_updated_at BEFORE UPDATE ON public.profiles FOR EACH ROW EXECUTE FUNCTION tg_touch_updated_at();
drop trigger if exists month_lock_rice_entries on public.rice_entries;
CREATE TRIGGER month_lock_rice_entries BEFORE INSERT ON public.rice_entries FOR EACH ROW EXECUTE FUNCTION tg_lock_rice();
drop trigger if exists rice_immutable on public.rice_entries;
CREATE TRIGGER rice_immutable BEFORE DELETE OR UPDATE ON public.rice_entries FOR EACH ROW EXECUTE FUNCTION tg_rice_immutable();
drop trigger if exists month_lock_rice_req on public.rice_requirements;
CREATE TRIGGER month_lock_rice_req BEFORE INSERT OR UPDATE ON public.rice_requirements FOR EACH ROW EXECUTE FUNCTION tg_lock_rice();

-- Function execute grants: nothing for public/anon; authenticated only where listed
revoke execute on function public.app_role() from public, anon;
grant execute on function public.app_role() to authenticated;
revoke execute on function public.is_admin() from public, anon;
grant execute on function public.is_admin() to authenticated;
revoke execute on function public.is_main_admin() from public, anon;
grant execute on function public.is_main_admin() to authenticated;
revoke execute on function public.is_manager(p_type text) from public, anon;
grant execute on function public.is_manager(p_type text) to authenticated;
revoke execute on function public.has_meal_access() from public, anon;
grant execute on function public.has_meal_access() to authenticated;
revoke execute on function public.can_publish_notice() from public, anon;
grant execute on function public.can_publish_notice() to authenticated;
revoke execute on function public.write_audit(p_actor uuid, p_action text, p_target_type text, p_target_id text, p_old jsonb, p_new jsonb, p_reason text) from public, anon;
revoke execute on function public.evaluate_due(p_member uuid) from public, anon;
revoke execute on function public.add_charge(p_member uuid, p_month date, p_category text, p_amount_minor bigint, p_description text, p_request_id uuid, p_book text) from public, anon;
grant execute on function public.add_charge(p_member uuid, p_month date, p_category text, p_amount_minor bigint, p_description text, p_request_id uuid, p_book text) to authenticated;
revoke execute on function public.add_expense(p_date date, p_category text, p_amount_minor bigint, p_description text, p_request_id uuid) from public, anon;
grant execute on function public.add_expense(p_date date, p_category text, p_amount_minor bigint, p_description text, p_request_id uuid) to authenticated;
revoke execute on function public.add_fine(p_member uuid, p_amount_minor bigint, p_reason text, p_date date, p_request_id uuid) from public, anon;
grant execute on function public.add_fine(p_member uuid, p_amount_minor bigint, p_reason text, p_date date, p_request_id uuid) to authenticated;
revoke execute on function public.add_guest_meal(p_member uuid, p_date date, p_slot text, p_count integer, p_request_id uuid) from public, anon;
grant execute on function public.add_guest_meal(p_member uuid, p_date date, p_slot text, p_count integer, p_request_id uuid) to authenticated;
revoke execute on function public.add_prorated_rent(p_member uuid, p_month date, p_request_id uuid) from public, anon;
grant execute on function public.add_prorated_rent(p_member uuid, p_month date, p_request_id uuid) to authenticated;
revoke execute on function public.adjust_rice(p_member uuid, p_month date, p_grams bigint, p_reason text, p_request_id uuid) from public, anon;
grant execute on function public.adjust_rice(p_member uuid, p_month date, p_grams bigint, p_reason text, p_request_id uuid) to authenticated;
revoke execute on function public.admin_reset_password(p_target uuid, p_new_password text, p_reason text) from public, anon;
grant execute on function public.admin_reset_password(p_target uuid, p_new_password text, p_reason text) to authenticated;
revoke execute on function public.admin_update_member(p_target uuid, p_room text, p_seat text, p_join_date date) from public, anon;
grant execute on function public.admin_update_member(p_target uuid, p_room text, p_seat text, p_join_date date) to authenticated;
revoke execute on function public.assert_month_open(p_month date) from public, anon;
revoke execute on function public.assign_duty(p_member uuid, p_type text, p_date date, p_notes text, p_request_id uuid) from public, anon;
grant execute on function public.assign_duty(p_member uuid, p_type text, p_date date, p_notes text, p_request_id uuid) to authenticated;
revoke execute on function public.can_manage_book(p_book text) from public, anon;
grant execute on function public.can_manage_book(p_book text) to authenticated;
revoke execute on function public.can_publish_notice_as(p_user uuid) from public, anon;
revoke execute on function public.cancel_departure(p_member uuid, p_reason text) from public, anon;
grant execute on function public.cancel_departure(p_member uuid, p_reason text) to authenticated;
revoke execute on function public.cancel_duty(p_id uuid, p_reason text) from public, anon;
grant execute on function public.cancel_duty(p_id uuid, p_reason text) to authenticated;
revoke execute on function public.cancel_manager_rotation(p_id uuid, p_reason text) from public, anon;
grant execute on function public.cancel_manager_rotation(p_id uuid, p_reason text) to authenticated;
revoke execute on function public.cancel_meal_off(p_id uuid) from public, anon;
grant execute on function public.cancel_meal_off(p_id uuid) to authenticated;
revoke execute on function public.cancel_scheduled_notice(p_id uuid, p_reason text) from public, anon;
grant execute on function public.cancel_scheduled_notice(p_id uuid, p_reason text) to authenticated;
revoke execute on function public.cannot_do_duty(p_id uuid, p_reason text) from public, anon;
grant execute on function public.cannot_do_duty(p_id uuid, p_reason text) to authenticated;
revoke execute on function public.cash_events(p_book text) from public, anon;
revoke execute on function public.cat_label(p_cat text) from public, anon;
revoke execute on function public.chat_can_access(p_conv uuid) from public, anon;
revoke execute on function public.claim_undelivered_notifications(p_limit integer) from public, anon;
grant execute on function public.claim_undelivered_notifications(p_limit integer) to authenticated;
revoke execute on function public.close_month(p_month date, p_note text) from public, anon;
grant execute on function public.close_month(p_month date, p_note text) to authenticated;
revoke execute on function public.complete_duty(p_id uuid, p_note text) from public, anon;
grant execute on function public.complete_duty(p_id uuid, p_note text) to authenticated;
revoke execute on function public.create_invite_code(p_role user_role, p_waive_guardian boolean) from public, anon;
grant execute on function public.create_invite_code(p_role user_role, p_waive_guardian boolean) to authenticated;
revoke execute on function public.create_meal_off(p_from date, p_to date, p_breakfast boolean, p_lunch boolean, p_dinner boolean, p_reason text) from public, anon;
grant execute on function public.create_meal_off(p_from date, p_to date, p_breakfast boolean, p_lunch boolean, p_dinner boolean, p_reason text) to authenticated;
revoke execute on function public.create_notice(p_title text, p_body text, p_level text, p_audience text, p_request_id uuid, p_type text, p_popup boolean, p_department text) from public, anon;
grant execute on function public.create_notice(p_title text, p_body text, p_level text, p_audience text, p_request_id uuid, p_type text, p_popup boolean, p_department text) to authenticated;
revoke execute on function public.delete_message(p_id uuid) from public, anon;
grant execute on function public.delete_message(p_id uuid) to authenticated;
revoke execute on function public.due_level(p_total bigint) from public, anon;
revoke execute on function public.duty_json(d duties, with_reason boolean) from public, anon;
revoke execute on function public.duty_label(p text) from public, anon;
revoke execute on function public.edit_message(p_id uuid, p_body text) from public, anon;
grant execute on function public.edit_message(p_id uuid, p_body text) to authenticated;
revoke execute on function public.expense_book(p_cat text) from public, anon;
revoke execute on function public.finalize_departure(p_member uuid, p_note text) from public, anon;
grant execute on function public.finalize_departure(p_member uuid, p_note text) to authenticated;
revoke execute on function public.fine_rows(p_member uuid) from public, anon;
revoke execute on function public.fmt_minor(p_minor bigint) from public, anon;
revoke execute on function public.generate_duty_reminders(p_user uuid) from public, anon;
revoke execute on function public.get_audit_actions() from public, anon;
grant execute on function public.get_audit_actions() to authenticated;
revoke execute on function public.get_audit_logs(p_limit integer, p_before bigint, p_action text) from public, anon;
grant execute on function public.get_audit_logs(p_limit integer, p_before bigint, p_action text) to authenticated;
revoke execute on function public.get_cash_book(p_book text, p_month date) from public, anon;
grant execute on function public.get_cash_book(p_book text, p_month date) to authenticated;
revoke execute on function public.get_conversations() from public, anon;
grant execute on function public.get_conversations() to authenticated;
revoke execute on function public.get_departure_quote(p_member uuid, p_leave_date date) from public, anon;
grant execute on function public.get_departure_quote(p_member uuid, p_leave_date date) to authenticated;
revoke execute on function public.get_departures() from public, anon;
grant execute on function public.get_departures() to authenticated;
revoke execute on function public.get_due_overview_admin() from public, anon;
grant execute on function public.get_due_overview_admin() to authenticated;
revoke execute on function public.get_due_policy() from public, anon;
grant execute on function public.get_due_policy() to authenticated;
revoke execute on function public.get_dues_overview(p_book text) from public, anon;
grant execute on function public.get_dues_overview(p_book text) to authenticated;
revoke execute on function public.get_duties_admin(p_from date, p_to date) from public, anon;
grant execute on function public.get_duties_admin(p_from date, p_to date) to authenticated;
revoke execute on function public.get_duty_history(p_duty uuid) from public, anon;
grant execute on function public.get_duty_history(p_duty uuid) to authenticated;
revoke execute on function public.get_duty_roster(p_from date, p_to date) from public, anon;
grant execute on function public.get_duty_roster(p_from date, p_to date) to authenticated;
revoke execute on function public.get_duty_rotations() from public, anon;
grant execute on function public.get_duty_rotations() to authenticated;
revoke execute on function public.get_feedback_admin(p_status text) from public, anon;
grant execute on function public.get_feedback_admin(p_status text) to authenticated;
revoke execute on function public.get_fines_admin() from public, anon;
grant execute on function public.get_fines_admin() to authenticated;
revoke execute on function public.get_headline() from public, anon;
grant execute on function public.get_headline() to authenticated;
revoke execute on function public.get_leaderboard(p_month date) from public, anon;
grant execute on function public.get_leaderboard(p_month date) to authenticated;
revoke execute on function public.get_manager_rotation() from public, anon;
grant execute on function public.get_manager_rotation() to authenticated;
revoke execute on function public.get_meal_summary(p_month date) from public, anon;
grant execute on function public.get_meal_summary(p_month date) to authenticated;
revoke execute on function public.get_member_directory() from public, anon;
grant execute on function public.get_member_directory() to authenticated;
revoke execute on function public.get_member_ledger(p_member uuid, p_month date, p_book text) from public, anon;
grant execute on function public.get_member_ledger(p_member uuid, p_month date, p_book text) to authenticated;
revoke execute on function public.get_member_rice(p_member uuid, p_month date) from public, anon;
grant execute on function public.get_member_rice(p_member uuid, p_month date) to authenticated;
revoke execute on function public.get_messages(p_conversation uuid, p_since bigint, p_before bigint, p_limit integer) from public, anon;
grant execute on function public.get_messages(p_conversation uuid, p_since bigint, p_before bigint, p_limit integer) to authenticated;
revoke execute on function public.get_month_close_overview() from public, anon;
grant execute on function public.get_month_close_overview() to authenticated;
revoke execute on function public.get_month_locks() from public, anon;
grant execute on function public.get_month_locks() to authenticated;
revoke execute on function public.get_my_due_status() from public, anon;
grant execute on function public.get_my_due_status() to authenticated;
revoke execute on function public.get_my_duties() from public, anon;
grant execute on function public.get_my_duties() to authenticated;
revoke execute on function public.get_my_feedback(p_hashes text[]) from public, anon;
grant execute on function public.get_my_feedback(p_hashes text[]) to authenticated;
revoke execute on function public.get_my_fines() from public, anon;
grant execute on function public.get_my_fines() to authenticated;
revoke execute on function public.get_my_manager_roles() from public, anon;
grant execute on function public.get_my_manager_roles() to authenticated;
revoke execute on function public.get_my_meal_status() from public, anon;
grant execute on function public.get_my_meal_status() to authenticated;
revoke execute on function public.get_my_notifications(p_limit integer) from public, anon;
grant execute on function public.get_my_notifications(p_limit integer) to authenticated;
revoke execute on function public.get_my_popups() from public, anon;
grant execute on function public.get_my_popups() to authenticated;
revoke execute on function public.get_notice_history() from public, anon;
grant execute on function public.get_notice_history() to authenticated;
revoke execute on function public.get_notification_prefs() from public, anon;
grant execute on function public.get_notification_prefs() to authenticated;
revoke execute on function public.get_or_create_private(p_member uuid) from public, anon;
grant execute on function public.get_or_create_private(p_member uuid) to authenticated;
revoke execute on function public.get_receipt(p_payment_id uuid) from public, anon;
grant execute on function public.get_receipt(p_payment_id uuid) to authenticated;
revoke execute on function public.get_rice_summary(p_month date) from public, anon;
grant execute on function public.get_rice_summary(p_month date) to authenticated;
revoke execute on function public.get_scheduled_notices() from public, anon;
grant execute on function public.get_scheduled_notices() to authenticated;
revoke execute on function public.get_seat_rent_policy() from public, anon;
grant execute on function public.get_seat_rent_policy() to authenticated;
revoke execute on function public.get_transparency(p_book text, p_month date) from public, anon;
grant execute on function public.get_transparency(p_book text, p_month date) to authenticated;
revoke execute on function public.hide_feedback(p_id uuid, p_reason text) from public, anon;
grant execute on function public.hide_feedback(p_id uuid, p_reason text) to authenticated;
revoke execute on function public.is_manager_as(p_user uuid, p_type text) from public, anon;
revoke execute on function public.list_managers() from public, anon;
grant execute on function public.list_managers() to authenticated;
revoke execute on function public.log_duty(p_duty uuid, p_action text, p_from text, p_to text, p_note text) from public, anon;
revoke execute on function public.log_report_export(p_kind text, p_month date) from public, anon;
grant execute on function public.log_report_export(p_kind text, p_month date) to authenticated;
revoke execute on function public.mark_all_notifications_read() from public, anon;
grant execute on function public.mark_all_notifications_read() to authenticated;
revoke execute on function public.mark_conversation_read(p_conversation uuid) from public, anon;
grant execute on function public.mark_conversation_read(p_conversation uuid) to authenticated;
revoke execute on function public.mark_notifications_read(p_ids uuid[]) from public, anon;
grant execute on function public.mark_notifications_read(p_ids uuid[]) to authenticated;
revoke execute on function public.mark_popup_seen(p_id uuid) from public, anon;
grant execute on function public.mark_popup_seen(p_id uuid) to authenticated;
revoke execute on function public.member_rent_days(p_member uuid, p_month date) from public, anon;
revoke execute on function public.member_total_due(p_member uuid) from public, anon;
revoke execute on function public.mess_today() from public, anon;
grant execute on function public.mess_today() to authenticated;
revoke execute on function public.month_close_blocker(p_month date) from public, anon;
revoke execute on function public.msg_json(m messages) from public, anon;
revoke execute on function public.mutable_notification_kinds() from public, anon;
revoke execute on function public.notify(p_user uuid, p_kind text, p_level text, p_title text, p_body text, p_ref uuid, p_by uuid, p_dept text) from public, anon;
revoke execute on function public.override_meal_suspension(p_member uuid, p_days integer, p_reason text) from public, anon;
grant execute on function public.override_meal_suspension(p_member uuid, p_days integer, p_reason text) to authenticated;
revoke execute on function public.password_changed() from public, anon;
grant execute on function public.password_changed() to authenticated;
revoke execute on function public.pause_duty_rotation(p_type text, p_reason text) from public, anon;
grant execute on function public.pause_duty_rotation(p_type text, p_reason text) to authenticated;
revoke execute on function public.pay_fine(p_fine uuid, p_amount_minor bigint, p_method text, p_date date, p_note text, p_txn_ref text, p_request_id uuid) from public, anon;
grant execute on function public.pay_fine(p_fine uuid, p_amount_minor bigint, p_method text, p_date date, p_note text, p_txn_ref text, p_request_id uuid) to authenticated;
revoke execute on function public.post_meal_charges(p_month date, p_force boolean, p_reason text) from public, anon;
grant execute on function public.post_meal_charges(p_month date, p_force boolean, p_reason text) to authenticated;
revoke execute on function public.process_duty_rotations() from public, anon;
revoke execute on function public.process_scheduled_notices() from public, anon;
grant execute on function public.process_scheduled_notices() to authenticated;
revoke execute on function public.reassign_duty(p_id uuid, p_new_member uuid, p_reason text) from public, anon;
grant execute on function public.reassign_duty(p_id uuid, p_new_member uuid, p_reason text) to authenticated;
revoke execute on function public.record_payment(p_member uuid, p_amount_minor bigint, p_method text, p_date date, p_note text, p_txn_ref text, p_request_id uuid, p_book text) from public, anon;
grant execute on function public.record_payment(p_member uuid, p_amount_minor bigint, p_method text, p_date date, p_note text, p_txn_ref text, p_request_id uuid, p_book text) to authenticated;
revoke execute on function public.record_rice(p_member uuid, p_grams bigint, p_date date, p_note text, p_request_id uuid) from public, anon;
grant execute on function public.record_rice(p_member uuid, p_grams bigint, p_date date, p_note text, p_request_id uuid) to authenticated;
revoke execute on function public.register_device_token(p_token text) from public, anon;
grant execute on function public.register_device_token(p_token text) to authenticated;
revoke execute on function public.reopen_month(p_month date, p_reason text) from public, anon;
grant execute on function public.reopen_month(p_month date, p_reason text) to authenticated;
revoke execute on function public.respond_feedback(p_id uuid, p_status text, p_response text) from public, anon;
grant execute on function public.respond_feedback(p_id uuid, p_status text, p_response text) to authenticated;
revoke execute on function public.reverse_charge(p_entry_id uuid, p_reason text) from public, anon;
grant execute on function public.reverse_charge(p_entry_id uuid, p_reason text) to authenticated;
revoke execute on function public.reverse_payment(p_id uuid, p_reason text) from public, anon;
grant execute on function public.reverse_payment(p_id uuid, p_reason text) to authenticated;
revoke execute on function public.reverse_rice_entry(p_id uuid, p_reason text) from public, anon;
grant execute on function public.reverse_rice_entry(p_id uuid, p_reason text) to authenticated;
revoke execute on function public.rice_carry_in(p_member uuid, p_month date) from public, anon;
revoke execute on function public.rice_required(p_member uuid, p_month date) from public, anon;
revoke execute on function public.rice_submitted(p_member uuid, p_month date) from public, anon;
revoke execute on function public.schedule_notice(p_title text, p_body text, p_level text, p_audience text, p_request_id uuid, p_type text, p_popup boolean, p_department text, p_scheduled_at timestamp with time zone) from public, anon;
grant execute on function public.schedule_notice(p_title text, p_body text, p_level text, p_audience text, p_request_id uuid, p_type text, p_popup boolean, p_department text, p_scheduled_at timestamp with time zone) to authenticated;
revoke execute on function public.send_due_reminders(p_book text) from public, anon;
grant execute on function public.send_due_reminders(p_book text) to authenticated;
revoke execute on function public.send_message(p_conversation uuid, p_id uuid, p_body text) from public, anon;
grant execute on function public.send_message(p_conversation uuid, p_id uuid, p_body text) to authenticated;
revoke execute on function public.set_app_setting(p_key text, p_value jsonb) from public, anon;
grant execute on function public.set_app_setting(p_key text, p_value jsonb) to authenticated;
revoke execute on function public.set_current_manager(p_target uuid, p_value boolean) from public, anon;
grant execute on function public.set_current_manager(p_target uuid, p_value boolean) to authenticated;
revoke execute on function public.set_due_policy(p_warning bigint, p_critical bigint, p_suspend boolean, p_notify boolean, p_reason text) from public, anon;
grant execute on function public.set_due_policy(p_warning bigint, p_critical bigint, p_suspend boolean, p_notify boolean, p_reason text) to authenticated;
revoke execute on function public.set_duty_rotation(p_type text, p_interval_days integer, p_member_ids uuid[], p_start_date date, p_notes text) from public, anon;
grant execute on function public.set_duty_rotation(p_type text, p_interval_days integer, p_member_ids uuid[], p_start_date date, p_notes text) to authenticated;
revoke execute on function public.set_headline(p_text text, p_enabled boolean) from public, anon;
grant execute on function public.set_headline(p_text text, p_enabled boolean) to authenticated;
revoke execute on function public.set_manager_role(p_user uuid, p_type text, p_active boolean, p_general boolean, p_meeting boolean, p_reason text) from public, anon;
grant execute on function public.set_manager_role(p_user uuid, p_type text, p_active boolean, p_general boolean, p_meeting boolean, p_reason text) to authenticated;
revoke execute on function public.set_manager_rotation(p_member uuid, p_start date, p_end date, p_note text, p_allow_overlap boolean) from public, anon;
grant execute on function public.set_manager_rotation(p_member uuid, p_start date, p_end date, p_note text, p_allow_overlap boolean) to authenticated;
revoke execute on function public.set_member_role(p_target uuid, p_role user_role, p_reason text) from public, anon;
grant execute on function public.set_member_role(p_target uuid, p_role user_role, p_reason text) to authenticated;
revoke execute on function public.set_member_status(p_target uuid, p_status account_status, p_reason text) from public, anon;
grant execute on function public.set_member_status(p_target uuid, p_status account_status, p_reason text) to authenticated;
revoke execute on function public.set_notification_prefs(p_muted_kinds text[]) from public, anon;
grant execute on function public.set_notification_prefs(p_muted_kinds text[]) to authenticated;
revoke execute on function public.set_rice_policy(p_grams bigint, p_reason text) from public, anon;
grant execute on function public.set_rice_policy(p_grams bigint, p_reason text) to authenticated;
revoke execute on function public.set_rice_requirement(p_member uuid, p_month date, p_grams bigint, p_reason text) from public, anon;
grant execute on function public.set_rice_requirement(p_member uuid, p_month date, p_grams bigint, p_reason text) to authenticated;
revoke execute on function public.set_seat_rent_policy(p_daily_minor bigint, p_reason text) from public, anon;
grant execute on function public.set_seat_rent_policy(p_daily_minor bigint, p_reason text) to authenticated;
revoke execute on function public.set_typing(p_conversation uuid) from public, anon;
grant execute on function public.set_typing(p_conversation uuid) to authenticated;
revoke execute on function public.setting_bool(p_key text, p_default boolean) from public, anon;
revoke execute on function public.setting_int(p_key text, p_default integer) from public, anon;
revoke execute on function public.split_charge(p_month date, p_category text, p_total_minor bigint, p_description text, p_request_id uuid, p_book text) from public, anon;
grant execute on function public.split_charge(p_month date, p_category text, p_total_minor bigint, p_description text, p_request_id uuid, p_book text) to authenticated;
revoke execute on function public.start_departure(p_member uuid, p_leave_date date, p_note text) from public, anon;
grant execute on function public.start_departure(p_member uuid, p_leave_date date, p_note text) to authenticated;
revoke execute on function public.submit_feedback(p_kind text, p_topic text, p_body text, p_token_hash text) from public, anon;
grant execute on function public.submit_feedback(p_kind text, p_topic text, p_body text, p_token_hash text) to authenticated;
revoke execute on function public.tg_auth_after_insert() from public, anon;
revoke execute on function public.tg_auth_before_insert() from public, anon;
revoke execute on function public.tg_evaluate_due() from public, anon;
revoke execute on function public.tg_fine_guard() from public, anon;
revoke execute on function public.tg_ledger_immutable() from public, anon;
revoke execute on function public.tg_lock_expenses() from public, anon;
revoke execute on function public.tg_lock_guests() from public, anon;
revoke execute on function public.tg_lock_ledger() from public, anon;
revoke execute on function public.tg_lock_rice() from public, anon;
revoke execute on function public.tg_notify_guest() from public, anon;
revoke execute on function public.tg_notify_ledger() from public, anon;
revoke execute on function public.tg_notify_meal_off() from public, anon;
revoke execute on function public.tg_notify_message() from public, anon;
revoke execute on function public.tg_notify_payment() from public, anon;
revoke execute on function public.tg_notify_profile() from public, anon;
revoke execute on function public.tg_protect_main_admin() from public, anon;
revoke execute on function public.tg_rice_immutable() from public, anon;
revoke execute on function public.tg_touch_updated_at() from public, anon;
revoke execute on function public.to_micros(p timestamp with time zone) from public, anon;
revoke execute on function public.unregister_device_token(p_token text) from public, anon;
grant execute on function public.unregister_device_token(p_token text) to authenticated;
revoke execute on function public.void_expense(p_id uuid, p_reason text) from public, anon;
grant execute on function public.void_expense(p_id uuid, p_reason text) to authenticated;
revoke execute on function public.void_fine(p_fine uuid, p_reason text) from public, anon;
grant execute on function public.void_fine(p_fine uuid, p_reason text) to authenticated;
revoke execute on function public.void_guest_meal(p_id uuid, p_reason text) from public, anon;
grant execute on function public.void_guest_meal(p_id uuid, p_reason text) to authenticated;
