-- MyMess.X migration 0003: admin meal-off list for CSV reports
-- meal_off_periods is RPC-only (no direct SELECT policy) and no admin list
-- function existed, so meal-off periods could not be exported. This adds an
-- admin-only list function returning the periods that overlap a month.

create or replace function public.get_meal_offs_admin(p_month date default null)
 returns jsonb
 language plpgsql
 stable security definer
 set search_path to 'public'
as $function$
declare
  v_from date := coalesce(date_trunc('month', p_month)::date, date_trunc('month', public.mess_today())::date);
  v_to date := (v_from + interval '1 month' - interval '1 day')::date;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
      'member_name', pr.full_name,
      'member_code', pr.member_code,
      'from_date', o.from_date,
      'to_date', o.to_date,
      'off_breakfast', o.off_breakfast,
      'off_lunch', o.off_lunch,
      'off_dinner', o.off_dinner,
      'reason', o.reason,
      'status', o.status
    ) order by o.from_date, pr.full_name)
    from public.meal_off_periods o
    join public.profiles pr on pr.id = o.member_id
    where o.from_date <= v_to and o.to_date >= v_from
  ), '[]'::jsonb);
end $function$;

revoke execute on function public.get_meal_offs_admin(date) from public, anon;
grant execute on function public.get_meal_offs_admin(date) to authenticated;
