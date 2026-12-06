-- MyMess.X migration 0002: main-admin transfer
-- The live schema protects the MAIN_ADMIN role completely (tg_protect_main_admin)
-- and set_member_role answers 'use_transfer' for MAIN_ADMIN, but no transfer
-- function existed. This migration adds it: the current main admin hands the
-- role to another active member and becomes ADMIN, atomically, with audit rows.
-- Role-change notifications come from the existing notify_profile trigger.

-- Allow role transitions to/from MAIN_ADMIN only inside a transfer transaction
-- (flag set by transfer_main_admin). Deleting a main admin and suspending or
-- departing one stay blocked at all times.
create or replace function public.tg_protect_main_admin()
 returns trigger
 language plpgsql
 set search_path to 'public'
as $function$
begin
  if tg_op = 'DELETE' then
    if old.role = 'MAIN_ADMIN' then raise exception 'main_admin_protected'; end if;
    return old;
  end if;
  if old.role = 'MAIN_ADMIN' and new.status <> 'ACTIVE' then
    raise exception 'main_admin_protected';
  end if;
  if coalesce(current_setting('app.main_admin_transfer', true), '') <> 'on' then
    if old.role = 'MAIN_ADMIN' and new.role <> 'MAIN_ADMIN' then
      raise exception 'main_admin_protected';
    end if;
    if new.role = 'MAIN_ADMIN' and old.role <> 'MAIN_ADMIN' then
      raise exception 'main_admin_protected';
    end if;
  end if;
  return new;
end $function$;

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

revoke execute on function public.transfer_main_admin(uuid, text) from public, anon;
grant execute on function public.transfer_main_admin(uuid, text) to authenticated;
