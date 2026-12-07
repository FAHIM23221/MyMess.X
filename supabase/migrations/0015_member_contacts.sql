-- MyMess.X migration 0015: member contact sharing (2026-12-07)
-- Members may optionally share their phone contacts (system permission
-- allow/deny). Contacts are stored normalized and are visible ONLY in
-- the Developer panel (developer_list_contacts / export), never to
-- admins or other members. Members can delete their shared contacts.

create table if not exists public.member_contacts (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references public.profiles(id) on delete cascade,
  contact_name text not null,
  phone_normalized text not null,
  phone_raw text not null,
  synced_at timestamptz not null default now(),
  unique (member_id, phone_normalized)
);
alter table public.member_contacts enable row level security;
-- No policies: RPC-only access (deny-all for direct API access).

CREATE OR REPLACE FUNCTION public.normalize_phone_digits(p text)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select case
    when d ~ '^8801[3-9][0-9]{8}$' then '0' || substr(d, 4)
    when d ~ '^01[3-9][0-9]{8}$' then d
    else d
  end
  from (select regexp_replace(coalesce(p, ''), '[^0-9]', '', 'g') as d) s
$function$;

CREATE OR REPLACE FUNCTION public.sync_my_contacts(p_contacts jsonb)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_n int := 0; r record; v_norm text; v_name text;
begin
  if public.app_role() <> 'MEMBER' then raise exception 'forbidden'; end if;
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

CREATE OR REPLACE FUNCTION public.my_contacts_status()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_n int; v_at timestamptz;
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  select count(*), max(synced_at) into v_n, v_at from public.member_contacts where member_id = auth.uid();
  return jsonb_build_object('count', v_n, 'synced_at', v_at);
end $function$;

CREATE OR REPLACE FUNCTION public.delete_my_contacts()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  delete from public.member_contacts where member_id = auth.uid();
  perform public.write_audit(auth.uid(), 'CONTACTS_DELETE', 'contacts', auth.uid()::text, null, null, null);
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
      'phone', p.phone, 'count', count(c.id), 'synced_at', max(c.synced_at)) as x
    from public.profiles p
    left join public.member_contacts c on c.member_id = p.id
    where p.role = 'MEMBER' and p.status = 'ACTIVE'
    group by p.id, p.full_name, p.member_code, p.phone) s), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.developer_list_contacts(p_member uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_developer() then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'name', c.contact_name, 'phone', c.phone_normalized, 'phone_raw', c.phone_raw)
      order by c.contact_name)
    from public.member_contacts c where c.member_id = p_member), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.developer_export_contacts(p_member uuid default null)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_rows jsonb;
begin
  if not public.is_developer() then raise exception 'forbidden'; end if;
  select coalesce(jsonb_agg(jsonb_build_object(
      'member_code', p.member_code, 'member_name', p.full_name,
      'contact_name', c.contact_name, 'phone', c.phone_normalized)
      order by p.member_code, c.contact_name), '[]'::jsonb)
    into v_rows
    from public.member_contacts c
    join public.profiles p on p.id = c.member_id
    where p_member is null or c.member_id = p_member;
  perform public.write_audit(auth.uid(), 'CONTACTS_EXPORT', 'contacts',
    coalesce(p_member::text, 'all'), null,
    jsonb_build_object('rows', jsonb_array_length(v_rows)), null);
  return v_rows;
end $function$;

revoke all on function public.sync_my_contacts(jsonb) from public;
revoke all on function public.sync_my_contacts(jsonb) from anon;
grant execute on function public.sync_my_contacts(jsonb) to authenticated;
revoke all on function public.my_contacts_status() from public;
revoke all on function public.my_contacts_status() from anon;
grant execute on function public.my_contacts_status() to authenticated;
revoke all on function public.delete_my_contacts() from public;
revoke all on function public.delete_my_contacts() from anon;
grant execute on function public.delete_my_contacts() to authenticated;
revoke all on function public.developer_contacts_overview() from public;
revoke all on function public.developer_contacts_overview() from anon;
grant execute on function public.developer_contacts_overview() to authenticated;
revoke all on function public.developer_list_contacts(uuid) from public;
revoke all on function public.developer_list_contacts(uuid) from anon;
grant execute on function public.developer_list_contacts(uuid) to authenticated;
revoke all on function public.developer_export_contacts(uuid) from public;
revoke all on function public.developer_export_contacts(uuid) from anon;
grant execute on function public.developer_export_contacts(uuid) to authenticated;
