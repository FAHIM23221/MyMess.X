-- MyMess.X migration 0012: full-system audit fixes (2026-12-07)
-- 1) Fines were broken for meal managers: the app shows fine management
--    to meal managers, but add_fine/pay_fine/void_fine/get_fines_admin
--    required is_admin -> 'forbidden'. Now has_meal_access (admin or
--    meal manager), with a fine-context allowance inside record_payment.
-- 2) Member directory "current manager" flag never worked (manual
--    set_current_manager had no UI); compute it from manager rotation.
-- 3) Advance refunds: departing members with advance money had no real
--    flow (the app told admins to give an "adjustment charge").
--    refund_advance records a proper refund with receipt + notification.
-- 4) Month close: closing a month auto-posts meal charges when needed
--    instead of failing with meal_charges_not_posted; batch seat-rent
--    posting for all members (post_seat_rent_month).
-- 5) Dead set_current_manager RPC removed.

CREATE OR REPLACE FUNCTION public.add_fine(p_member uuid, p_amount_minor bigint, p_reason text, p_date date, p_request_id uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid; v_led uuid; v_today date := public.mess_today();
begin
  if not public.has_meal_access() then raise exception 'forbidden'; end if;
  if p_request_id is null then raise exception 'request_id_required'; end if;
  select id into v_id from public.fines where client_request_id = p_request_id;
  if found then return v_id; end if;
  if p_member = auth.uid() then raise exception 'cannot_self'; end if;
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

CREATE OR REPLACE FUNCTION public.get_fines_admin()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.has_meal_access() then raise exception 'forbidden'; end if;
  return public.fine_rows(null);
end $function$;

CREATE OR REPLACE FUNCTION public.void_fine(p_fine uuid, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare f public.fines%rowtype; v_paid bigint;
begin
  if not public.has_meal_access() then raise exception 'forbidden'; end if;
  if p_reason is null or char_length(trim(p_reason)) < 3 then raise exception 'reason_required'; end if;
  select * into f from public.fines where id = p_fine for update;
  if not found then raise exception 'not_found'; end if;
  select coalesce(sum(fp.amount_minor), 0) into v_paid from public.fine_payments fp join public.payments pm on pm.id = fp.payment_id
    where fp.fine_id = f.id and pm.status = 'ACTIVE';
  if v_paid > 0 then raise exception 'fine_has_payments'; end if;
  perform public.reverse_charge(f.ledger_entry_id, p_reason);
  perform public.write_audit(auth.uid(), 'FINE_VOID', 'fine', f.id::text, null, null, trim(p_reason));
end $function$;

CREATE OR REPLACE FUNCTION public.pay_fine(p_fine uuid, p_amount_minor bigint, p_method text, p_date date, p_note text, p_txn_ref text, p_request_id uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare f public.fines%rowtype; v_paid bigint; r jsonb; v_pid uuid; v_voided boolean; v_prev public.payments%rowtype;
begin
  if not public.has_meal_access() then raise exception 'forbidden'; end if;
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
  perform set_config('app.fine_payment', 'on', true);
  r := public.record_payment(f.member_id, p_amount_minor, p_method, p_date, 'জরিমানা: ' || left(f.reason, 60), p_txn_ref, p_request_id, 'MESS');
  perform set_config('app.fine_payment', '', true);
  v_pid := (r->>'payment_id')::uuid;
  insert into public.fine_payments(fine_id, payment_id, amount_minor) values (f.id, v_pid, p_amount_minor) on conflict (payment_id) do nothing;
  perform public.write_audit(auth.uid(), 'FINE_PAY', 'fine', f.id::text, null, jsonb_build_object('amount_minor', p_amount_minor, 'receipt_no', r->>'receipt_no'), null);
  return r;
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
  if not public.can_manage_book(p_book)
     and not (p_book = 'MESS' and coalesce(current_setting('app.fine_payment', true), '') = 'on' and public.has_meal_access()) then
    raise exception 'forbidden';
  end if;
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
    when 'FINE' then public.has_meal_access()
    else public.is_admin() end
$function$;

CREATE OR REPLACE FUNCTION public.get_member_directory()
 RETURNS TABLE(id uuid, full_name text, member_code text, is_current_manager boolean, avatar_url text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select p.id, p.full_name, p.member_code,
    exists (select 1 from public.manager_rotation r
            where r.member_id = p.id and r.status = 'ACTIVE'
              and public.mess_today() between r.start_date and r.end_date) as is_current_manager,
    p.avatar_url
  from public.profiles p
  where public.app_role() is not null and p.status = 'ACTIVE'
  order by p.full_name
$function$;

CREATE OR REPLACE FUNCTION public.refund_advance(p_member uuid, p_amount_minor bigint, p_method text, p_date date, p_note text, p_request_id uuid, p_book text DEFAULT 'MESS'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_id uuid; v_no text; v_today date := public.mess_today(); v_bal bigint;
begin
  if p_book not in ('MESS','UTILITY') then raise exception 'invalid_value'; end if;
  if not public.can_manage_book(p_book) then raise exception 'forbidden'; end if;
  if p_request_id is null then raise exception 'request_id_required'; end if;
  select id, receipt_no into v_id, v_no from public.payments where client_request_id = p_request_id and received_by = auth.uid();
  if found then return jsonb_build_object('payment_id', v_id, 'receipt_no', v_no); end if;
  if p_member = auth.uid() then raise exception 'cannot_self'; end if;
  if not exists (select 1 from public.profiles where id = p_member and role = 'MEMBER') then raise exception 'not_found'; end if;
  if p_method not in ('CASH','BKASH','NAGAD','BANK','OTHER') then raise exception 'invalid_value'; end if;
  if p_date is null or p_date > v_today or p_date < v_today - 90 then raise exception 'invalid_date'; end if;
  select coalesce(sum(amount_minor), 0) into v_bal from public.ledger_entries where member_id = p_member and book = p_book;
  if p_amount_minor is null or p_amount_minor < 1 or p_amount_minor > -v_bal then raise exception 'invalid_amount'; end if;
  v_no := 'RFND-' || to_char(v_today, 'YYMM') || '-' ||
          lpad(nextval((case when p_book = 'UTILITY' then 'public.utility_receipt_seq' else 'public.receipt_seq' end)::regclass)::text, 5, '0');
  insert into public.payments(member_id, amount_minor, method, paid_date, note, txn_ref, receipt_no, received_by, client_request_id, book)
    values (p_member, p_amount_minor, p_method, p_date, coalesce(nullif(trim(coalesce(p_note,'')), ''), 'অগ্রিম ফেরত'), null, v_no, auth.uid(), p_request_id, p_book)
    on conflict (client_request_id) do nothing
    returning id into v_id;
  if v_id is null then raise exception 'duplicate_request'; end if;
  insert into public.ledger_entries(member_id, period_month, entry_date, kind, category, amount_minor, description, payment_id, request_id, created_by, book)
    values (p_member, date_trunc('month', p_date)::date, v_today, 'PAYMENT', 'REFUND', p_amount_minor, 'অগ্রিম ফেরত ' || v_no, v_id, p_request_id, auth.uid(), p_book);
  perform public.write_audit(auth.uid(), 'ADVANCE_REFUND', 'payment', v_id::text, null,
    jsonb_build_object('member', p_member, 'amount_minor', p_amount_minor, 'method', p_method, 'receipt_no', v_no, 'book', p_book), null);
  return jsonb_build_object('payment_id', v_id, 'receipt_no', v_no);
end $function$;

revoke all on function public.refund_advance(uuid, bigint, text, date, text, uuid, text) from public;
revoke all on function public.refund_advance(uuid, bigint, text, date, text, uuid, text) from anon;
grant execute on function public.refund_advance(uuid, bigint, text, date, text, uuid, text) to authenticated;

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
    if new.receipt_no like 'RFND-%' then
      perform public.notify(new.member_id, 'PAYMENT', 'NORMAL', 'অগ্রিম ফেরত দেওয়া হয়েছে',
        'আপনার ' || v_what || 'অগ্রিম জমা থেকে ৳ ' || public.fmt_minor(new.amount_minor) || ' ফেরত দেওয়া হয়েছে। রসিদ নং ' || new.receipt_no || '।', new.id, new.received_by, v_dept);
    else
      perform public.notify(new.member_id, 'PAYMENT', 'NORMAL', 'পেমেন্ট গ্রহণ করা হয়েছে',
        'আপনার ' || v_what || '৳ ' || public.fmt_minor(new.amount_minor) || ' পেমেন্ট গ্রহণ করা হয়েছে। রসিদ নং ' || new.receipt_no || '।', new.id, new.received_by, v_dept);
    end if;
  elsif old.status = 'ACTIVE' and new.status = 'REVERSED' then
    perform public.notify(new.member_id, 'PAYMENT_REVERSED', 'IMPORTANT', 'পেমেন্ট বাতিল করা হয়েছে',
      'রসিদ নং ' || new.receipt_no || ' এর ৳ ' || public.fmt_minor(new.amount_minor) || ' পেমেন্ট বাতিল করা হয়েছে। কারণ: ' || coalesce(new.reversal_reason, '—'), new.id, new.reversed_by, v_dept);
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.close_month(p_month date, p_note text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_m date := date_trunc('month', p_month)::date; v_end date := (date_trunc('month', p_month)::date + interval '1 month - 1 day')::date; v_block text; v_snap jsonb; r record;
begin
  if not public.is_main_admin() then raise exception 'forbidden'; end if;
  -- Meal charges post automatically as part of closing (no separate trip
  -- to the finance page); post_meal_charges writes its own audit row.
  if v_end < public.mess_today()
     and exists (select 1 from public.expenses where category = 'MARKET' and status = 'ACTIVE' and expense_date between v_m and v_end)
     and not exists (select 1 from public.ledger_entries where category = 'MEAL' and kind = 'CHARGE' and period_month = v_m) then
    perform public.post_meal_charges(v_m, false, null);
  end if;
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

CREATE OR REPLACE FUNCTION public.post_seat_rent_month(p_month date)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_m date := date_trunc('month', p_month)::date; v_daily bigint; v_cnt int := 0; rec record; v_days int; v_req uuid;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  v_daily := public.setting_int('seat_rent_daily_minor', 0);
  if v_daily <= 0 then raise exception 'rent_not_configured'; end if;
  for rec in select id from public.profiles where role = 'MEMBER' and status = 'ACTIVE' loop
    if exists (select 1 from public.ledger_entries where member_id = rec.id and period_month = v_m
               and kind = 'CHARGE' and category = 'SEAT_RENT' and reversed_by is null) then continue; end if;
    v_days := public.member_rent_days(rec.id, v_m);
    if v_days <= 0 then continue; end if;
    v_req := md5(rec.id::text || '|' || v_m::text || '|SEAT_RENT')::uuid;
    insert into public.ledger_entries(member_id, period_month, entry_date, kind, category, amount_minor, description, request_id, created_by, book)
      values (rec.id, v_m, public.mess_today(), 'CHARGE', 'SEAT_RENT', v_daily * v_days,
              v_days || ' দিনের আনুপাতিক ভাড়া (দৈনিক ' || public.fmt_minor(v_daily) || ')', v_req, auth.uid(), 'MESS')
      on conflict (request_id, member_id, kind) do nothing;
    if found then v_cnt := v_cnt + 1; end if;
  end loop;
  perform public.write_audit(auth.uid(), 'SEAT_RENT_POST', 'ledger', v_m::text, null,
    jsonb_build_object('month', v_m, 'posted', v_cnt, 'daily_minor', v_daily), null);
  return v_cnt;
end $function$;

revoke all on function public.post_seat_rent_month(date) from public;
revoke all on function public.post_seat_rent_month(date) from anon;
grant execute on function public.post_seat_rent_month(date) to authenticated;

drop function if exists public.set_current_manager(uuid, boolean);
