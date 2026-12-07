-- MyMess.X migration 0020: SOS audio (member-initiated, visible) (2026-12-07)
-- A member in danger starts SOS audio themselves; the phone records short
-- segments and uploads them while a visible indicator + notification show
-- recording is on. Admins/developer listen near-live and later. The member
-- can stop anytime; sessions auto-expire after 15 minutes.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('sos-audio', 'sos-audio', false, 2097152, array['audio/mp4','audio/m4a','audio/aac'])
on conflict (id) do nothing;

create policy sos_audio_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'sos-audio' and (storage.foldername(name))[1] = auth.uid()::text and public.app_role() is not null);
create policy sos_audio_read on storage.objects for select to authenticated
  using (bucket_id = 'sos-audio' and ((storage.foldername(name))[1] = auth.uid()::text or public.is_admin()));
create policy sos_audio_delete on storage.objects for delete to authenticated
  using (bucket_id = 'sos-audio' and (storage.foldername(name))[1] = auth.uid()::text);

create table if not exists public.sos_sessions (
  id uuid primary key default gen_random_uuid(),
  member_id uuid not null references public.profiles(id) on delete cascade,
  kind text not null default 'OTHER',
  note text,
  started_at timestamptz not null default now(),
  ended_at timestamptz
);
alter table public.sos_sessions enable row level security;

create table if not exists public.sos_chunks (
  id uuid primary key default gen_random_uuid(),
  session_id uuid not null references public.sos_sessions(id) on delete cascade,
  seq integer not null,
  storage_path text not null,
  duration_ms integer not null default 0,
  created_at timestamptz not null default now(),
  unique (session_id, seq)
);
alter table public.sos_chunks enable row level security;

CREATE OR REPLACE FUNCTION public.sos_start(p_kind text, p_note text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_p public.profiles; r record; v_id uuid; v_label text; v_body text;
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  -- Close stale sessions (older than 15 minutes) for this member.
  update public.sos_sessions set ended_at = started_at + interval '15 minutes'
   where member_id = auth.uid() and ended_at is null and started_at < now() - interval '15 minutes';
  select id into v_id from public.sos_sessions
   where member_id = auth.uid() and ended_at is null order by started_at desc limit 1;
  if v_id is not null then return v_id; end if;
  insert into public.sos_sessions (member_id, kind, note)
  values (auth.uid(), coalesce(nullif(p_kind,''), 'OTHER'), left(coalesce(p_note,''), 200))
  returning id into v_id;
  select * into v_p from public.profiles where id = auth.uid();
  v_label := case p_kind when 'SICK' then 'অসুস্থ' when 'ACCIDENT' then 'দুর্ঘটনা' when 'SAFETY' then 'নিরাপত্তা সমস্যা' else 'জরুরি সাহায্য' end;
  v_body := v_p.full_name || ' (' || v_p.member_code || ') SOS অডিও চালু করেছেন: ' || v_label ||
    '। ফোন: ' || v_p.phone ||
    coalesce('। রুম: ' || v_p.room_no, '') ||
    coalesce('। বাবা: ' || v_p.father_phone, '') ||
    coalesce('। মা: ' || v_p.mother_phone, '') ||
    '। অ্যাপের SOS অংশ থেকে শুনুন।';
  for r in select id from public.profiles where status = 'ACTIVE' and role in ('ADMIN','MAIN_ADMIN','DEVELOPER') loop
    perform public.notify(r.id, 'STATUS', 'IMPORTANT', 'SOS অডিও চলছে', v_body, v_id, auth.uid());
  end loop;
  perform public.write_audit(auth.uid(), 'SOS_START', 'sos', v_id::text, null,
    jsonb_build_object('kind', p_kind), left(coalesce(p_note,''), 200));
  return v_id;
end $function$;

CREATE OR REPLACE FUNCTION public.sos_add_chunk(p_session uuid, p_seq integer, p_path text, p_duration_ms integer)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  if not exists (select 1 from public.sos_sessions
                  where id = p_session and member_id = auth.uid() and ended_at is null) then
    raise exception 'not_found';
  end if;
  if p_path not like auth.uid()::text || '/%' then raise exception 'invalid_value'; end if;
  insert into public.sos_chunks (session_id, seq, storage_path, duration_ms)
  values (p_session, p_seq, p_path, greatest(coalesce(p_duration_ms, 0), 0))
  on conflict (session_id, seq) do nothing;
end $function$;

CREATE OR REPLACE FUNCTION public.sos_end(p_session uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_p public.profiles; r record;
begin
  if public.app_role() is null then raise exception 'forbidden'; end if;
  update public.sos_sessions set ended_at = now()
   where id = p_session and member_id = auth.uid() and ended_at is null;
  if not found then return; end if;
  select * into v_p from public.profiles where id = auth.uid();
  for r in select id from public.profiles where status = 'ACTIVE' and role in ('ADMIN','MAIN_ADMIN','DEVELOPER') loop
    perform public.notify(r.id, 'STATUS', 'IMPORTANT', 'SOS অডিও শেষ',
      v_p.full_name || ' (' || v_p.member_code || ') SOS অডিও বন্ধ করেছেন। রেকর্ডিং অ্যাপের SOS অংশে শোনা যাবে।', p_session, auth.uid());
  end loop;
  perform public.write_audit(auth.uid(), 'SOS_END', 'sos', p_session::text, null, null, null);
end $function$;

CREATE OR REPLACE FUNCTION public.admin_sos_sessions()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(x order by x_started desc) from (
    select s.started_at as x_started, jsonb_build_object(
      'id', s.id, 'member_id', s.member_id, 'full_name', p.full_name, 'member_code', p.member_code,
      'phone', p.phone, 'room_no', p.room_no, 'father_phone', p.father_phone, 'mother_phone', p.mother_phone,
      'kind', s.kind, 'note', s.note, 'started_at', s.started_at, 'ended_at', s.ended_at,
      'active', (s.ended_at is null and s.started_at > now() - interval '15 minutes'),
      'chunks', (select count(*) from public.sos_chunks c where c.session_id = s.id)) as x
    from public.sos_sessions s join public.profiles p on p.id = s.member_id
    order by s.started_at desc limit 50) t), '[]'::jsonb);
end $function$;

CREATE OR REPLACE FUNCTION public.admin_sos_chunks(p_session uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not public.is_admin() then raise exception 'forbidden'; end if;
  return coalesce((select jsonb_agg(jsonb_build_object(
      'seq', c.seq, 'path', c.storage_path, 'duration_ms', c.duration_ms, 'created_at', c.created_at)
      order by c.seq)
    from public.sos_chunks c where c.session_id = p_session), '[]'::jsonb);
end $function$;

revoke all on function public.sos_start(text, text) from public;
revoke all on function public.sos_start(text, text) from anon;
grant execute on function public.sos_start(text, text) to authenticated;
revoke all on function public.sos_add_chunk(uuid, integer, text, integer) from public;
revoke all on function public.sos_add_chunk(uuid, integer, text, integer) from anon;
grant execute on function public.sos_add_chunk(uuid, integer, text, integer) to authenticated;
revoke all on function public.sos_end(uuid) from public;
revoke all on function public.sos_end(uuid) from anon;
grant execute on function public.sos_end(uuid) to authenticated;
revoke all on function public.admin_sos_sessions() from public;
revoke all on function public.admin_sos_sessions() from anon;
grant execute on function public.admin_sos_sessions() to authenticated;
revoke all on function public.admin_sos_chunks(uuid) from public;
revoke all on function public.admin_sos_chunks(uuid) from anon;
grant execute on function public.admin_sos_chunks(uuid) to authenticated;
