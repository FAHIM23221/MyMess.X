-- MyMess.X migration 0013: allow REFUND ledger entries (2026-12-07)
-- refund_advance (0012) inserts kind='PAYMENT', category='REFUND' with a
-- positive amount. The category CHECK did not list REFUND and the
-- kind/amount CHECK forced PAYMENT amounts negative. Also teach
-- cat_label and the cash book (cash_events) that an RFND receipt is
-- money going OUT, so transparency totals stay correct.

alter table public.ledger_entries drop constraint ledger_entries_category_check;
alter table public.ledger_entries add constraint ledger_entries_category_check
  check (category = any (array['SEAT_RENT','MEAL','ELECTRICITY','WIFI','GAS','WATER','FINE','OTHER','PAYMENT','CHEF','REFUND']));

alter table public.ledger_entries drop constraint ledger_entries_check;
alter table public.ledger_entries add constraint ledger_entries_check
  check (((kind = 'CHARGE') and (amount_minor > 0))
      or ((kind = 'PAYMENT') and (((category = 'REFUND') and (amount_minor > 0)) or ((category <> 'REFUND') and (amount_minor < 0))))
      or (kind = 'REVERSAL'));

CREATE OR REPLACE FUNCTION public.cat_label(p_cat text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select case p_cat when 'SEAT_RENT' then 'সিট ভাড়া' when 'MEAL' then 'মিল' when 'ELECTRICITY' then 'বিদ্যুৎ বিল'
    when 'CHEF' then 'রাঁধুনি বিল' when 'WIFI' then 'ওয়াই-ফাই' when 'GAS' then 'গ্যাস' when 'WATER' then 'পানি'
    when 'FINE' then 'জরিমানা' when 'REFUND' then 'অগ্রিম ফেরত' when 'PAYMENT' then 'পেমেন্ট' else 'অন্যান্য' end
$function$;

CREATE OR REPLACE FUNCTION public.cash_events(p_book text)
 RETURNS TABLE(ev_at timestamp with time zone, ev text, inc bigint, exp bigint, descr text, category text, ref text, actor_id uuid, holder_id uuid, member_id uuid, method text)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select p.created_at, 'PAYMENT',
         case when p.receipt_no like 'RFND-%' then -p.amount_minor else p.amount_minor end, 0::bigint,
         case when p.receipt_no like 'RFND-%' then 'অগ্রিম ফেরত' else 'পেমেন্ট গ্রহণ' end,
         case when p.receipt_no like 'RFND-%' then 'REFUND' else 'PAYMENT' end, p.receipt_no,
         p.received_by, p.received_by, p.member_id, p.method
    from public.payments p where p.book = p_book
  union all
  select p.reversed_at, 'PAYMENT_REVERSAL', 0::bigint,
         case when p.receipt_no like 'RFND-%' then -p.amount_minor else p.amount_minor end,
         case when p.receipt_no like 'RFND-%' then 'ফেরত বাতিল' else 'পেমেন্ট বাতিল' end, 'PAYMENT', p.receipt_no,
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
            (case when v_pay.receipt_no like 'RFND-%' then 'ফেরত বাতিল ' else 'পেমেন্ট বাতিল ' end) || v_pay.receipt_no, p_id, v_led.id, gen_random_uuid(), auth.uid(), v_led.book)
    returning id into v_rev;
  update public.ledger_entries set reversed_by = v_rev where id = v_led.id;
  perform public.write_audit(auth.uid(), 'PAYMENT_REVERSE', 'payment', p_id::text,
    jsonb_build_object('amount_minor', v_pay.amount_minor, 'receipt_no', v_pay.receipt_no), null, trim(p_reason));
end $function$;
