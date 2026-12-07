-- MyMess.X migration 0017: developer toggle for contact sharing (2026-12-07)
-- The developer can temporarily turn the contacts feature off/on for the
-- user + admin panels. Off = no asks and syncs are refused server-side;
-- already-shared contacts stay visible in the developer panel.

insert into public.app_settings (key, value)
values ('feature_contacts', 'true'::jsonb)
on conflict (key) do nothing;

-- Whitelist the new boolean key in developer_update_settings.
do $do$
declare v_def text;
begin
  select pg_get_functiondef(oid) into v_def from pg_proc
   where pronamespace = 'public'::regnamespace and proname = 'developer_update_settings';
  v_def := replace(v_def,
    '''maintenance_enabled'',''feature_chat'',''feature_feedback'',''feature_reports'',''feature_notices'',''announcement_enabled''',
    '''maintenance_enabled'',''feature_chat'',''feature_feedback'',''feature_reports'',''feature_notices'',''feature_contacts'',''announcement_enabled''');
  execute v_def;
end $do$;

-- Refuse new syncs while the feature is off.
do $do$
declare v_def text;
begin
  select pg_get_functiondef(oid) into v_def from pg_proc
   where pronamespace = 'public'::regnamespace and proname = 'sync_my_contacts';
  v_def := replace(v_def,
    '  if public.app_role() not in (''MEMBER'',''ADMIN'',''MAIN_ADMIN'') then raise exception ''forbidden''; end if;',
    '  if public.app_role() not in (''MEMBER'',''ADMIN'',''MAIN_ADMIN'') then raise exception ''forbidden''; end if;' || chr(10) ||
    '  if not public.setting_bool(''feature_contacts'', true) then raise exception ''feature_disabled''; end if;');
  execute v_def;
end $do$;
