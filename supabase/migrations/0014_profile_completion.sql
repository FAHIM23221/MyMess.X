-- MyMess.X migration 0014: mandatory profile completion (2026-12-07)
-- New members must complete their profile (clear photo + mandatory info).
-- The app gives a 2-minute grace period after account creation, then a
-- blocking completion screen appears until the profile is complete.
-- Admins see every member's full profile as a digital card (PDF download)
-- and can flag an unclear photo, which makes the profile incomplete again.

alter table public.profiles
  add column if not exists date_of_birth date,
  add column if not exists blood_group text,
  add column if not exists permanent_address text,
  add column if not exists emergency_name text,
  add column if not exists emergency_phone text,
  add column if not exists emergency_relation text,
  add column if not exists occupation text,
  add column if not exists photo_ok boolean not null default true,
  add column if not exists profile_completed_at timestamptz;

-- Members may read their own new columns through the API (writes go
-- through update_my_profile_details so validation stays server-side).
grant select (date_of_birth, blood_group, permanent_address, emergency_name,
              emergency_phone, emergency_relation, occupation, photo_ok,
              profile_completed_at) on public.profiles to authenticated;

CREATE OR REPLACE FUNCTION public.profile_missing(p public.profiles)
 RETURNS text[]
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  select array_remove(array[
    case when p.avatar_url is null then 'photo' end,
    case when p.avatar_url is not null and not p.photo_ok then 'photo_clear' end,
    case when nullif(trim(coalesce(p.room_no,'')),'') is null then 'room' end,
    case when nullif(trim(coalesce(p.seat_no,'')),'') is null then 'seat' end,
    case when not p.guardian_waived and (nullif(trim(coalesce(p.father_name,'')),'') is null
        or nullif(trim(coalesce(p.father_phone,'')),'') is null
        or nullif(trim(coalesce(p.mother_name,'')),'') is null
        or nullif(trim(coalesce(p.mother_phone,'')),'') is null) then 'guardian' end,
    case when p.date_of_birth is null then 'date_of_birth' end,
    case when nullif(trim(coalesce(p.blood_group,'')),'') is null then 'blood_group' end,
    case when nullif(trim(coalesce(p.permanent_address,'')),'') is null then 'permanent_address' end,
    case when nullif(trim(coalesce(p.emergency_name,'')),'') is null
        or nullif(trim(coalesce(p.emergency_phone,'')),'') is null
        or nullif(trim(coalesce(p.emergency_relation,'')),'') is null then 'emergency_contact' end
  ], null)
$function$;

CREATE OR REPLACE FUNCTION public.profile_json(p public.profiles)
 RETURNS jsonb
 LANGUAGE sql
 STABLE
 SET search_path TO 'public'
AS $function$
  select jsonb_build_object(
    'id', p.id, 'full_name', p.full_name, 'member_code', p.member_code,
    'phone', p.phone, 'role', p.role, 'status', p.status,
    'room_no', p.room_no, 'seat_no', p.seat_no, 'join_date', p.join_date,
    'avatar_url', p.avatar_url, 'photo_ok', p.photo_ok,
    'father_name', p.father_name, 'father_phone', p.father_phone,
    'mother_name', p.mother_name, 'mother_phone', p.mother_phone,
    'guardian_waived', p.guardian_waived,
    'date_of_birth', p.date_of_birth, 'blood_group', p.blood_group,
    'permanent_address', p.permanent_address,
    'emergency_name', p.emergency_name, 'emergency_phone', p.emergency_phone,
    'emergency_relation', p.emergency_relation, 'occupation', p.occupation,
    'profile_completed_at', p.profile_completed_at,
    'complete', coalesce(array_length(public.profile_missing(p), 1), 0) = 0,
    'missing', to_jsonb(public.profile_missing(p)))
$function$;

CREATE OR REPLACE FUNCTION public.get_my_profile_status()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p public.profiles%rowtype;
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  select * into p from public.profiles where id = auth.uid();
  return public.profile_json(p);
end $function$;

CREATE OR REPLACE FUNCTION public.update_my_profile_details(
  p_date_of_birth date, p_blood_group text, p_permanent_address text,
  p_emergency_name text, p_emergency_phone text, p_emergency_relation text,
  p_occupation text, p_room_no text, p_seat_no text,
  p_father_name text, p_father_phone text, p_mother_name text, p_mother_phone text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p public.profiles%rowtype; v_missing text[];
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  select * into p from public.profiles where id = auth.uid() for update;
  if p_date_of_birth is not null and (p_date_of_birth > public.mess_today() - interval '10 years'
      or p_date_of_birth < public.mess_today() - interval '100 years') then
    raise exception 'invalid_date';
  end if;
  if nullif(trim(coalesce(p_blood_group,'')),'') is not null
     and trim(p_blood_group) not in ('A+','A-','B+','B-','AB+','AB-','O+','O-') then
    raise exception 'invalid_value';
  end if;
  if nullif(trim(coalesce(p_emergency_phone,'')),'') is not null
     and trim(p_emergency_phone) !~ '^01[3-9][0-9]{8}$' then
    raise exception 'invalid_phone';
  end if;
  if not p.guardian_waived then
    if (nullif(trim(coalesce(p_father_phone,'')),'') is not null and trim(p_father_phone) !~ '^01[3-9][0-9]{8}$')
       or (nullif(trim(coalesce(p_mother_phone,'')),'') is not null and trim(p_mother_phone) !~ '^01[3-9][0-9]{8}$') then
      raise exception 'invalid_phone';
    end if;
  end if;
  if char_length(coalesce(p_permanent_address,'')) > 300
     or char_length(coalesce(p_emergency_name,'')) > 60
     or char_length(coalesce(p_emergency_relation,'')) > 40
     or char_length(coalesce(p_occupation,'')) > 80
     or char_length(coalesce(p_room_no,'')) > 20
     or char_length(coalesce(p_seat_no,'')) > 20 then
    raise exception 'invalid_value';
  end if;
  update public.profiles set
    date_of_birth = coalesce(p_date_of_birth, date_of_birth),
    blood_group = coalesce(nullif(trim(coalesce(p_blood_group,'')),''), blood_group),
    permanent_address = coalesce(nullif(trim(coalesce(p_permanent_address,'')),''), permanent_address),
    emergency_name = coalesce(nullif(trim(coalesce(p_emergency_name,'')),''), emergency_name),
    emergency_phone = coalesce(nullif(trim(coalesce(p_emergency_phone,'')),''), emergency_phone),
    emergency_relation = coalesce(nullif(trim(coalesce(p_emergency_relation,'')),''), emergency_relation),
    occupation = coalesce(nullif(trim(coalesce(p_occupation,'')),''), occupation),
    room_no = coalesce(nullif(trim(coalesce(p_room_no,'')),''), room_no),
    seat_no = coalesce(nullif(trim(coalesce(p_seat_no,'')),''), seat_no),
    father_name = case when p.guardian_waived then father_name else coalesce(nullif(trim(coalesce(p_father_name,'')),''), father_name) end,
    father_phone = case when p.guardian_waived then father_phone else coalesce(nullif(trim(coalesce(p_father_phone,'')),''), father_phone) end,
    mother_name = case when p.guardian_waived then mother_name else coalesce(nullif(trim(coalesce(p_mother_name,'')),''), mother_name) end,
    mother_phone = case when p.guardian_waived then mother_phone else coalesce(nullif(trim(coalesce(p_mother_phone,'')),''), mother_phone) end
  where id = auth.uid()
  returning * into p;
  v_missing := public.profile_missing(p);
  if coalesce(array_length(v_missing, 1), 0) = 0 and p.profile_completed_at is null then
    update public.profiles set profile_completed_at = now() where id = auth.uid() returning * into p;
  end if;
  return public.profile_json(p);
end $function$;

-- A fresh photo upload clears a previous "unclear photo" flag.
CREATE OR REPLACE FUNCTION public.tg_photo_uploaded()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if new.avatar_url is distinct from old.avatar_url and new.avatar_url is not null then
    new.photo_ok := true;
  end if;
  if new.profile_completed_at is null and coalesce(array_length(public.profile_missing(new), 1), 0) = 0 then
    new.profile_completed_at := now();
  end if;
  return new;
end $function$;

drop trigger if exists photo_uploaded on public.profiles;
create trigger photo_uploaded before update of avatar_url on public.profiles
  for each row execute function public.tg_photo_uploaded();

CREATE OR REPLACE FUNCTION public.admin_get_member_profile(p_member uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare p public.profiles%rowtype;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  select * into p from public.profiles where id = p_member;
  if not found then raise exception 'not_found'; end if;
  return public.profile_json(p);
end $function$;

CREATE OR REPLACE FUNCTION public.admin_profile_overview()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'id', p.id, 'complete', coalesce(array_length(public.profile_missing(p), 1), 0) = 0,
      'missing', to_jsonb(public.profile_missing(p))) order by p.member_code)
    from public.profiles p where p.role = 'MEMBER' and p.status = 'ACTIVE'), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.admin_set_photo_ok(p_member uuid, p_ok boolean, p_reason text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  if p_member = auth.uid() then raise exception 'cannot_self'; end if;
  if not p_ok and (p_reason is null or char_length(trim(p_reason)) < 3) then raise exception 'reason_required'; end if;
  update public.profiles set photo_ok = p_ok,
    profile_completed_at = case when p_ok then profile_completed_at else null end
  where id = p_member and role = 'MEMBER';
  if not found then raise exception 'not_found'; end if;
  perform public.write_audit(auth.uid(), case when p_ok then 'PHOTO_OK' else 'PHOTO_REJECT' end,
    'profile', p_member::text, null, null, nullif(trim(coalesce(p_reason,'')), ''));
  if not p_ok then
    perform public.notify(p_member, 'STATUS', 'IMPORTANT', 'প্রোফাইলের ছবি ঠিক নেই',
      'আপনার প্রোফাইলের ছবিটি স্পষ্ট নয়। মুখ স্পষ্ট দেখা যায় এমন নতুন ছবি দিন। কারণ: ' || trim(p_reason), null, auth.uid());
  end if;
end $function$;

CREATE OR REPLACE FUNCTION public.remind_incomplete_profiles()
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare r record; v_n int := 0;
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  for r in select p.id from public.profiles p
           where p.role = 'MEMBER' and p.status = 'ACTIVE'
             and coalesce(array_length(public.profile_missing(p), 1), 0) > 0 loop
    perform public.notify(r.id, 'STATUS', 'IMPORTANT', 'প্রোফাইল সম্পূর্ণ করুন',
      'আপনার প্রোফাইলের কিছু তথ্য বাকি আছে। অ্যাপ খুলে প্রোফাইল সম্পূর্ণ করুন।', null, auth.uid());
    v_n := v_n + 1;
  end loop;
  perform public.write_audit(auth.uid(), 'PROFILE_REMIND', 'profile', null, null,
    jsonb_build_object('reminded', v_n), null);
  return v_n;
end $function$;

revoke all on function public.get_my_profile_status() from public;
revoke all on function public.get_my_profile_status() from anon;
grant execute on function public.get_my_profile_status() to authenticated;
revoke all on function public.update_my_profile_details(date, text, text, text, text, text, text, text, text, text, text, text, text) from public;
revoke all on function public.update_my_profile_details(date, text, text, text, text, text, text, text, text, text, text, text, text) from anon;
grant execute on function public.update_my_profile_details(date, text, text, text, text, text, text, text, text, text, text, text, text) to authenticated;
revoke all on function public.admin_get_member_profile(uuid) from public;
revoke all on function public.admin_get_member_profile(uuid) from anon;
grant execute on function public.admin_get_member_profile(uuid) to authenticated;
revoke all on function public.admin_profile_overview() from public;
revoke all on function public.admin_profile_overview() from anon;
grant execute on function public.admin_profile_overview() to authenticated;
revoke all on function public.admin_set_photo_ok(uuid, boolean, text) from public;
revoke all on function public.admin_set_photo_ok(uuid, boolean, text) from anon;
grant execute on function public.admin_set_photo_ok(uuid, boolean, text) to authenticated;
revoke all on function public.remind_incomplete_profiles() from public;
revoke all on function public.remind_incomplete_profiles() from anon;
grant execute on function public.remind_incomplete_profiles() to authenticated;
