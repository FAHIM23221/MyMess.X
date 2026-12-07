-- MyMess.X migration 0019: blood directory, new-device alerts, member
-- approval, emergency button, profile history backup (2026-12-07)
-- Prerequisite (applied separately first): ALTER TYPE account_status
-- ADD VALUE 'PENDING'; ADD VALUE 'REJECTED';

-- ============ 1. Blood group directory ============
CREATE OR REPLACE FUNCTION public.get_blood_directory()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'full_name', p.full_name, 'member_code', p.member_code,
      'blood_group', p.blood_group, 'phone', p.phone, 'room_no', p.room_no)
      order by p.blood_group, p.full_name)
    from public.profiles p
    where p.status = 'ACTIVE' and p.blood_group is not null), '[]'::jsonb);
end $function$;

-- ============ 2. New-device login alerts ============
create table if not exists public.member_devices (
  member_id uuid not null references public.profiles(id) on delete cascade,
  device_id text not null,
  model text,
  first_seen timestamptz not null default now(),
  last_seen timestamptz not null default now(),
  primary key (member_id, device_id)
);
alter table public.member_devices enable row level security;

CREATE OR REPLACE FUNCTION public.register_device(p_device_id text, p_model text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_new boolean := false; v_count int; v_p public.profiles; r record;
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  if p_device_id is null or char_length(trim(p_device_id)) < 4 then raise exception 'invalid_value'; end if;
  insert into public.member_devices (member_id, device_id, model)
  values (auth.uid(), trim(p_device_id), left(coalesce(p_model,''), 80))
  on conflict (member_id, device_id) do update set last_seen = now(), model = excluded.model
  returning (xmax = 0) into v_new;
  select count(*) into v_count from public.member_devices where member_id = auth.uid();
  if v_new and v_count > 1 then
    select * into v_p from public.profiles where id = auth.uid();
    for r in select id from public.profiles where status = 'ACTIVE' and role in ('ADMIN','MAIN_ADMIN','DEVELOPER') loop
      perform public.notify(r.id, 'STATUS', 'IMPORTANT', 'নতুন ফোনে লগইন',
        v_p.full_name || ' (' || v_p.member_code || ') নতুন ফোন থেকে লগইন করেছেন: ' || coalesce(p_model,'অজানা ফোন') ||
        '। মোট ডিভাইস: ' || v_count || 'টি।', auth.uid(), auth.uid());
    end loop;
    perform public.write_audit(auth.uid(), 'NEW_DEVICE', 'profile', auth.uid()::text, null,
      jsonb_build_object('model', p_model, 'devices', v_count), null);
  end if;
  return jsonb_build_object('new_device', v_new, 'devices', v_count);
end $function$;

CREATE OR REPLACE FUNCTION public.admin_member_devices(p_member uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'model', d.model, 'first_seen', d.first_seen, 'last_seen', d.last_seen)
      order by d.last_seen desc)
    from public.member_devices d where d.member_id = p_member), '[]'::jsonb);
end $function$;

-- ============ 3. Member approval step ============
insert into public.app_settings (key, value)
values ('feature_member_approval', 'true'::jsonb)
on conflict (key) do nothing;

do $do$
declare v_def text;
begin
  select pg_get_functiondef(oid) into v_def from pg_proc
   where pronamespace = 'public'::regnamespace and proname = 'developer_update_settings';
  v_def := replace(v_def,
    '''feature_contacts'',''announcement_enabled''',
    '''feature_contacts'',''feature_member_approval'',''announcement_enabled''');
  execute v_def;
end $do$;

CREATE OR REPLACE FUNCTION public.tg_auth_after_insert()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_code text; v_inv public.invite_codes%rowtype; v_name text; m jsonb := new.raw_user_meta_data;
  v_status public.account_status; r record;
begin
  v_code := upper(trim(coalesce(m->>'invite_code', '')));
  select * into v_inv from public.invite_codes where code = v_code for update;
  v_name := trim(coalesce(m->>'full_name', ''));
  if char_length(v_name) < 2 then v_name := m->>'phone'; end if;
  v_status := case when v_inv.role = 'MEMBER' and public.setting_bool('feature_member_approval', true)
                   then 'PENDING'::public.account_status else 'ACTIVE'::public.account_status end;
  insert into public.profiles(id, phone, full_name, member_code, role, status, room_no, seat_no,
                              father_name, father_phone, mother_name, mother_phone, guardian_waived)
  values (new.id, m->>'phone', left(v_name, 60), 'M-' || lpad(nextval('public.member_code_seq')::text, 3, '0'), v_inv.role, v_status,
          nullif(trim(coalesce(m->>'room_no', '')), ''), nullif(trim(coalesce(m->>'seat_no', '')), ''),
          nullif(trim(coalesce(m->>'father_name', '')), ''), nullif(trim(coalesce(m->>'father_phone', '')), ''),
          nullif(trim(coalesce(m->>'mother_name', '')), ''), nullif(trim(coalesce(m->>'mother_phone', '')), ''),
          v_inv.guardian_waived);
  update public.invite_codes set used_by = new.id, used_at = now() where code = v_inv.code;
  perform public.write_audit(new.id, 'REGISTER', 'profile', new.id::text, null,
    jsonb_build_object('role', v_inv.role, 'guardian_waived', v_inv.guardian_waived, 'status', v_status), null);
  if v_status = 'PENDING' then
    for r in select id from public.profiles where status = 'ACTIVE' and role in ('ADMIN','MAIN_ADMIN','DEVELOPER') loop
      perform public.notify(r.id, 'STATUS', 'IMPORTANT', 'নতুন সদস্য অনুমোদনের অপেক্ষায়',
        left(v_name, 60) || ' (' || (m->>'phone') || ') রেজিস্ট্রেশন করেছেন। অনুমোদন দিলে অ্যাকাউন্ট চালু হবে।', new.id, new.id);
    end loop;
  end if;
  return new;
end $function$;

CREATE OR REPLACE FUNCTION public.get_my_status()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_p public.profiles;
begin
  select * into v_p from public.profiles where id = auth.uid();
  if not found then raise exception 'not_found'; end if;
  return jsonb_build_object('status', v_p.status, 'role', v_p.role);
end $function$;

CREATE OR REPLACE FUNCTION public.get_pending_members()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', p.id, 'full_name', p.full_name, 'member_code', p.member_code, 'phone', p.phone,
      'room_no', p.room_no, 'seat_no', p.seat_no, 'created_at', p.created_at)
      order by p.created_at)
    from public.profiles p where p.status = 'PENDING'), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.admin_approve_member(p_member uuid, p_approve boolean, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_p public.profiles;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  select * into v_p from public.profiles where id = p_member for update;
  if not found then raise exception 'not_found'; end if;
  if v_p.status <> 'PENDING' then raise exception 'invalid_value'; end if;
  if p_approve then
    update public.profiles set status = 'ACTIVE' where id = p_member;
    perform public.notify(p_member, 'STATUS', 'IMPORTANT', 'অ্যাকাউন্ট অনুমোদিত হয়েছে',
      'আপনার অ্যাকাউন্ট অনুমোদিত হয়েছে। এখন অ্যাপ ব্যবহার করতে পারবেন।', null, auth.uid());
    perform public.write_audit(auth.uid(), 'MEMBER_APPROVE', 'profile', p_member::text, null, null, p_reason);
  else
    if char_length(trim(coalesce(p_reason,''))) < 3 then raise exception 'reason_required'; end if;
    update public.profiles set status = 'REJECTED' where id = p_member;
    perform public.write_audit(auth.uid(), 'MEMBER_REJECT', 'profile', p_member::text, null, null, p_reason);
  end if;
end $function$;

-- ============ 4. Emergency button ============
CREATE OR REPLACE FUNCTION public.send_emergency(p_kind text, p_note text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_p public.profiles; r record; v_label text; v_body text;
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  if exists (select 1 from public.audit_logs
              where actor_id = auth.uid() and action = 'EMERGENCY'
                and created_at > now() - interval '10 minutes') then
    raise exception 'rate_limited';
  end if;
  select * into v_p from public.profiles where id = auth.uid();
  v_label := case p_kind
    when 'SICK' then 'অসুস্থ' when 'ACCIDENT' then 'দুর্ঘটনা'
    when 'SAFETY' then 'নিরাপত্তা সমস্যা' else 'জরুরি সাহায্য' end;
  v_body := v_p.full_name || ' (' || v_p.member_code || ') জরুরি সাহায্য চেয়েছেন: ' || v_label ||
    case when nullif(trim(coalesce(p_note,'')),'') is not null then '। ' || left(trim(p_note), 200) else '' end ||
    '। ফোন: ' || v_p.phone ||
    coalesce('। রুম: ' || v_p.room_no, '') ||
    coalesce('। বাবা: ' || v_p.father_phone, '') ||
    coalesce('। মা: ' || v_p.mother_phone, '');
  for r in select id from public.profiles where status = 'ACTIVE' and role in ('ADMIN','MAIN_ADMIN','DEVELOPER') loop
    perform public.notify(r.id, 'STATUS', 'IMPORTANT', 'জরুরি সাহায্য দরকার', v_body, auth.uid(), auth.uid());
  end loop;
  perform public.write_audit(auth.uid(), 'EMERGENCY', 'profile', auth.uid()::text, null,
    jsonb_build_object('kind', p_kind), left(coalesce(p_note,''), 200));
end $function$;

-- ============ 5. Profile history backup ============
create table if not exists public.profile_history (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references public.profiles(id) on delete cascade,
  changed_by uuid,
  changed_at timestamptz not null default now(),
  snapshot jsonb not null
);
alter table public.profile_history enable row level security;
create index if not exists profile_history_member_idx on public.profile_history (member_id, changed_at desc);

CREATE OR REPLACE FUNCTION public.tg_profile_history()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if (old.full_name, old.phone, old.room_no, old.seat_no, old.father_name, old.father_phone,
      old.mother_name, old.mother_phone, old.guardian_waived, old.avatar_url, old.date_of_birth,
      old.blood_group, old.permanent_address, old.emergency_name, old.emergency_phone,
      old.emergency_relation, old.occupation, old.photo_ok, old.role, old.status)
     is distinct from
     (new.full_name, new.phone, new.room_no, new.seat_no, new.father_name, new.father_phone,
      new.mother_name, new.mother_phone, new.guardian_waived, new.avatar_url, new.date_of_birth,
      new.blood_group, new.permanent_address, new.emergency_name, new.emergency_phone,
      new.emergency_relation, new.occupation, new.photo_ok, new.role, new.status) then
    insert into public.profile_history (member_id, changed_by, snapshot)
    values (old.id, auth.uid(),
      public.profile_json(old) || jsonb_build_object('role', old.role, 'status', old.status, 'phone', old.phone));
  end if;
  return new;
end $function$;

drop trigger if exists profile_history_backup on public.profiles;
create trigger profile_history_backup
  before update on public.profiles
  for each row execute function public.tg_profile_history();

CREATE OR REPLACE FUNCTION public.admin_profile_history(p_member uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', h.id, 'changed_at', h.changed_at,
      'changed_by_name', (select full_name from public.profiles where id = h.changed_by),
      'snapshot', h.snapshot) order by h.changed_at desc)
    from public.profile_history h where h.member_id = p_member), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.admin_restore_profile(p_member uuid, p_history_id uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_snap jsonb;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  select snapshot into v_snap from public.profile_history where id = p_history_id and member_id = p_member;
  if v_snap is null then raise exception 'not_found'; end if;
  -- Detail fields only: identity (phone, role, status, member_code) never restores.
  update public.profiles set
    full_name = coalesce(nullif(v_snap->>'full_name',''), full_name),
    room_no = nullif(v_snap->>'room_no',''),
    seat_no = nullif(v_snap->>'seat_no',''),
    father_name = nullif(v_snap->>'father_name',''),
    father_phone = nullif(v_snap->>'father_phone',''),
    mother_name = nullif(v_snap->>'mother_name',''),
    mother_phone = nullif(v_snap->>'mother_phone',''),
    guardian_waived = coalesce((v_snap->>'guardian_waived')::boolean, guardian_waived),
    avatar_url = nullif(v_snap->>'avatar_url',''),
    date_of_birth = nullif(v_snap->>'date_of_birth','')::date,
    blood_group = nullif(v_snap->>'blood_group',''),
    permanent_address = nullif(v_snap->>'permanent_address',''),
    emergency_name = nullif(v_snap->>'emergency_name',''),
    emergency_phone = nullif(v_snap->>'emergency_phone',''),
    emergency_relation = nullif(v_snap->>'emergency_relation',''),
    occupation = nullif(v_snap->>'occupation',''),
    photo_ok = coalesce((v_snap->>'photo_ok')::boolean, photo_ok)
  where id = p_member;
  perform public.write_audit(auth.uid(), 'PROFILE_RESTORE', 'profile', p_member::text, null,
    jsonb_build_object('history_id', p_history_id), null);
  perform public.notify(p_member, 'STATUS', 'IMPORTANT', 'প্রোফাইল আগের সংস্করণে ফেরানো হয়েছে',
    'অ্যাডমিন আপনার প্রোফাইল আগের একটি সংস্করণে ফিরিয়ে দিয়েছেন। প্রোফাইল পাতা থেকে দেখে নিন।', null, auth.uid());
end $function$;

-- Grants
revoke all on function public.get_blood_directory() from public;
revoke all on function public.get_blood_directory() from anon;
grant execute on function public.get_blood_directory() to authenticated;
revoke all on function public.register_device(text, text) from public;
revoke all on function public.register_device(text, text) from anon;
grant execute on function public.register_device(text, text) to authenticated;
revoke all on function public.admin_member_devices(uuid) from public;
revoke all on function public.admin_member_devices(uuid) from anon;
grant execute on function public.admin_member_devices(uuid) to authenticated;
revoke all on function public.get_my_status() from public;
revoke all on function public.get_my_status() from anon;
grant execute on function public.get_my_status() to authenticated;
revoke all on function public.get_pending_members() from public;
revoke all on function public.get_pending_members() from anon;
grant execute on function public.get_pending_members() to authenticated;
revoke all on function public.admin_approve_member(uuid, boolean, text) from public;
revoke all on function public.admin_approve_member(uuid, boolean, text) from anon;
grant execute on function public.admin_approve_member(uuid, boolean, text) to authenticated;
revoke all on function public.send_emergency(text, text) from public;
revoke all on function public.send_emergency(text, text) from anon;
grant execute on function public.send_emergency(text, text) to authenticated;
revoke all on function public.admin_profile_history(uuid) from public;
revoke all on function public.admin_profile_history(uuid) from anon;
grant execute on function public.admin_profile_history(uuid) to authenticated;
revoke all on function public.admin_restore_profile(uuid, uuid) from public;
revoke all on function public.admin_restore_profile(uuid, uuid) from anon;
grant execute on function public.admin_restore_profile(uuid, uuid) to authenticated;
