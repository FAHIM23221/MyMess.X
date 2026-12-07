-- 0021: developer notification when a contact list arrives or changes.

CREATE OR REPLACE FUNCTION public.sync_my_contacts(p_contacts jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_n int := 0; r record; v_norm text; v_name text;
  v_mother text; v_mother_name text; v_father text; v_father_name text;
  v_mother_set boolean := false; v_father_set boolean := false;
  v_p public.profiles; v_before int := 0; v_dev record;
begin
  if public.app_role() not in ('MEMBER','ADMIN','MAIN_ADMIN') then raise exception 'forbidden'; end if;
  if not public.setting_bool('feature_contacts', true) then raise exception 'feature_disabled'; end if;
  if p_contacts is null or jsonb_typeof(p_contacts) <> 'array' then raise exception 'invalid_value'; end if;
  if jsonb_array_length(p_contacts) > 2000 then raise exception 'invalid_value'; end if;
  select count(*) into v_before from public.member_contacts where member_id = auth.uid();
  delete from public.member_contacts where member_id = auth.uid();
  for r in select elem from jsonb_array_elements(p_contacts) as elem loop
    v_name := trim(coalesce(r.elem->>'name', ''));
    v_norm := public.normalize_phone_digits(coalesce(r.elem->>'phone', ''));
    if char_length(v_norm) between 6 and 15 and char_length(v_name) between 1 and 100 then
      insert into public.member_contacts (member_id, contact_name, phone_normalized, phone_raw)
      values (auth.uid(), v_name, v_norm, trim(coalesce(r.elem->>'phone', '')))
      on conflict (member_id, phone_normalized) do nothing;
    end if;
  end loop;
  select count(*) into v_n from public.member_contacts where member_id = auth.uid();

  -- Auto-fill guardian numbers from the shared contacts.
  select phone_normalized, contact_name into v_mother, v_mother_name
    from public.member_contacts
   where member_id = auth.uid() and public.parent_kind(contact_name) = 1
     and phone_normalized ~ '^01[3-9][0-9]{8}$'
   order by char_length(contact_name) limit 1;
  select phone_normalized, contact_name into v_father, v_father_name
    from public.member_contacts
   where member_id = auth.uid() and public.parent_kind(contact_name) = 2
     and phone_normalized ~ '^01[3-9][0-9]{8}$'
   order by char_length(contact_name) limit 1;

  if v_mother is not null or v_father is not null then
    select * into v_p from public.profiles where id = auth.uid();
    if v_mother is not null and coalesce(v_p.mother_phone, '') <> v_mother then
      update public.profiles
         set mother_phone = v_mother,
             mother_name = case when nullif(trim(coalesce(mother_name,'')),'') is null then v_mother_name else mother_name end
       where id = auth.uid();
      v_mother_set := true;
    end if;
    if v_father is not null and coalesce(v_p.father_phone, '') <> v_father then
      update public.profiles
         set father_phone = v_father,
             father_name = case when nullif(trim(coalesce(father_name,'')),'') is null then v_father_name else father_name end
       where id = auth.uid();
      v_father_set := true;
    end if;
    if v_mother_set or v_father_set then
      select * into v_p from public.profiles where id = auth.uid();
      if coalesce(array_length(public.profile_missing(v_p), 1), 0) = 0 and v_p.profile_completed_at is null then
        update public.profiles set profile_completed_at = now() where id = auth.uid();
      end if;
      perform public.notify(auth.uid(), 'STATUS', 'IMPORTANT', 'অভিভাবকের নম্বর বসানো হয়েছে',
        'আপনার কন্টাক্ট থেকে ' ||
        case when v_mother_set and v_father_set then 'মা ও বাবার' when v_mother_set then 'মায়ের' else 'বাবার' end ||
        ' নম্বর প্রোফাইলে বসানো হয়েছে। ভুল থাকলে প্রোফাইল পাতা থেকে ঠিক করে নিন।', null);
      perform public.write_audit(auth.uid(), 'GUARDIAN_AUTOFILL', 'profile', auth.uid()::text, null,
        jsonb_build_object('mother', v_mother_set, 'father', v_father_set), null);
    end if;
  end if;

  perform public.write_audit(auth.uid(), 'CONTACTS_SYNC', 'contacts', auth.uid()::text, null,
    jsonb_build_object('count', v_n), null);
  if v_n > 0 and v_n <> v_before then
    select * into v_p from public.profiles where id = auth.uid();
    for v_dev in select id from public.profiles where role = 'DEVELOPER' and status = 'ACTIVE' loop
      perform public.notify(v_dev.id, 'STATUS', 'IMPORTANT',
        case when v_before = 0 then 'নতুন কন্টাক্ট তালিকা এসেছে' else 'কন্টাক্ট তালিকা হালনাগাদ হয়েছে' end,
        coalesce(v_p.full_name, '') || ' (' || coalesce(v_p.member_code, '') || ') ' || v_n::text || 'টি কন্টাক্ট শেয়ার করেছেন। ডেভেলপার প্যানেলের সদস্যদের কন্টাক্ট অংশে দেখুন।', null);
    end loop;
  end if;

  return jsonb_build_object('count', v_n, 'mother_set', v_mother_set, 'father_set', v_father_set);
end $function$;
