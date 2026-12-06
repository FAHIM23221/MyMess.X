-- MyMess.X migration 0005: developer may suspend/reactivate admins
-- (set_member_status previously required the actor to be exactly MAIN_ADMIN).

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
  if v_old.role = 'ADMIN' and v_actor not in ('MAIN_ADMIN','DEVELOPER') then raise exception 'forbidden'; end if;
  update public.profiles set status = p_status where id = p_target;
  perform public.write_audit(auth.uid(), 'STATUS_CHANGE', 'profile', p_target::text,
    jsonb_build_object('status', v_old.status), jsonb_build_object('status', p_status), trim(p_reason));
end $function$
;
