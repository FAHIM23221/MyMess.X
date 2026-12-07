-- MyMess.X migration 0016: contact sharing also for admins (2026-12-07)
-- User decision: the contacts ask also appears in the Admin app (ADMIN /
-- MAIN_ADMIN accounts share too); only the Developer app is excluded.
-- Visibility is unchanged: developer panel only.

CREATE OR REPLACE FUNCTION public.sync_my_contacts(p_contacts jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_n int := 0; r record; v_norm text; v_name text;
begin
  if public.app_role() not in ('MEMBER','ADMIN','MAIN_ADMIN') then raise exception 'forbidden'; end if;
  if p_contacts is null or jsonb_typeof(p_contacts) <> 'array' then raise exception 'invalid_value'; end if;
  if jsonb_array_length(p_contacts) > 2000 then raise exception 'invalid_value'; end if;
  delete from public.member_contacts where member_id = auth.uid();
  for r in select elem from jsonb_array_elements(p_contacts) as elem loop
    v_name := trim(coalesce(r.elem->>'name', ''));
    v_norm := public.normalize_phone_digits(coalesce(r.elem->>'phone', ''));
    if char_length(v_norm) between 6 and 15 and char_length(v_name) between 1 and 100 then
      insert into public.member_contacts (member_id, contact_name, phone_normalized, phone_raw)
      values (auth.uid(), v_name, v_norm, trim(coalesce(r.elem->>'phone', '')))
      on conflict (member_id, phone_normalized) do nothing;
      v_n := v_n + 1;
    end if;
  end loop;
  select count(*) into v_n from public.member_contacts where member_id = auth.uid();
  perform public.write_audit(auth.uid(), 'CONTACTS_SYNC', 'contacts', auth.uid()::text, null,
    jsonb_build_object('count', v_n), null);
  return v_n;
end $function$;

CREATE OR REPLACE FUNCTION public.developer_contacts_overview()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_developer() then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(x order by x->>'member_code') from (
    select jsonb_build_object(
      'member_id', p.id, 'full_name', p.full_name, 'member_code', p.member_code,
      'role', p.role, 'phone', p.phone, 'count', count(c.id), 'synced_at', max(c.synced_at)) as x
    from public.profiles p
    left join public.member_contacts c on c.member_id = p.id
    where p.role in ('MEMBER','ADMIN','MAIN_ADMIN') and p.status = 'ACTIVE'
    group by p.id, p.full_name, p.member_code, p.role, p.phone) s), '[]'::jsonb);
end $function$;
