-- MyMess.X migration 0008: mess operations stay with admin
-- Owner clarification 2026-12-06: developer looks after the app side only;
-- admin handles the mess and its members. So mess-side settings and month
-- closing return to main admin (developer keeps access via is_main_admin):
-- due limits, seat rent, rice policy, month close/reopen, headline.
-- App-side controls from 0007 stay developer-only: role changes, admin
-- invites, admin suspend/reset, audit, app settings, leaderboard toggle.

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
