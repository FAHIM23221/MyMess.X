-- MyMess.X migration 0010: rotation manager gets manager powers
-- Bug found 2026-12-06: giving a member manager duty through manager
-- rotation granted no powers anywhere — is_manager, get_my_manager_roles
-- and can_publish_notice only read manager_roles, so the member's app
-- never showed the manager panel. The current rotation manager (active
-- period covering today) now counts as MEAL + BILL manager with notice
-- rights, merged with any explicit manager_roles rows.

CREATE OR REPLACE FUNCTION public.is_rotation_manager()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(exists (
    select 1 from public.manager_rotation r join public.profiles p on p.id = r.member_id
    where r.member_id = auth.uid() and r.status = 'ACTIVE'
      and public.mess_today() between r.start_date and r.end_date
      and p.status = 'ACTIVE' and p.role = 'MEMBER'), false)
$function$;

CREATE OR REPLACE FUNCTION public.is_manager(p_type text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.is_rotation_manager() or coalesce(exists (
    select 1 from public.manager_roles m join public.profiles p on p.id = m.user_id
    where m.user_id = auth.uid() and m.manager_type = p_type and m.active
      and p.status = 'ACTIVE' and p.role = 'MEMBER'), false)
$function$;

CREATE OR REPLACE FUNCTION public.can_publish_notice()
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select public.is_admin() or public.is_rotation_manager() or coalesce(exists (
    select 1 from public.manager_roles m join public.profiles p on p.id = m.user_id
    where m.user_id = auth.uid() and m.active and p.status = 'ACTIVE' and p.role = 'MEMBER'), false)
$function$;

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
    from (values ('MEAL'), ('BILL')) as t(manager_type)
    left join public.manager_roles m
      on m.user_id = auth.uid() and m.manager_type = t.manager_type and m.active
    join public.profiles p on p.id = auth.uid()
    where p.status = 'ACTIVE' and p.role = 'MEMBER'
      and (m.user_id is not null or v_rotation)
  ), '[]'::jsonb);
end $function$;

revoke all on function public.is_rotation_manager() from public;
revoke all on function public.is_rotation_manager() from anon;
grant execute on function public.is_rotation_manager() to authenticated;
