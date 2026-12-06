-- MyMess.X live schema snapshot (part 1: tables, constraints, indexes, RLS, grants, storage)
-- Generated 2026-12-06 from the live Supabase project 'mymess' (ref jiiexmjczpzxikhmlgbh, ap-south-1)
-- by reading Postgres catalogs through the Management API. No data rows and no secrets are included,
-- except app_settings defaults at the end (configuration, not secrets).
-- Restore order: run this file first, then 0001_live_functions_snapshot.sql.
-- Safe to re-run: statements are idempotent where Postgres allows it.

create extension if not exists pgcrypto;
create extension if not exists "uuid-ossp";
-- Platform-managed on Supabase (present in live project): pg_stat_statements, supabase_vault, plpgsql.

do $$ begin create type public.account_status as enum ('ACTIVE', 'SUSPENDED', 'DEPARTED'); exception when duplicate_object then null; end $$;
do $$ begin create type public.user_role as enum ('MEMBER', 'ADMIN', 'MAIN_ADMIN'); exception when duplicate_object then null; end $$;

create sequence if not exists public.member_code_seq;
create sequence if not exists public.receipt_seq;
create sequence if not exists public.utility_receipt_seq;

create table if not exists public.app_settings (
  key text not null,
  value jsonb not null,
  updated_by uuid,
  updated_at timestamp with time zone default now() not null
);

create table if not exists public.audit_logs (
  id bigint generated always as identity not null,
  actor_id uuid,
  action text not null,
  target_type text,
  target_id text,
  old_value jsonb,
  new_value jsonb,
  reason text,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.chat_typing (
  conversation_id uuid not null,
  user_id uuid not null,
  at timestamp with time zone default now() not null
);

create table if not exists public.conversation_reads (
  conversation_id uuid not null,
  user_id uuid not null,
  last_read_at timestamp with time zone default now() not null
);

create table if not exists public.conversations (
  id uuid default gen_random_uuid() not null,
  kind text not null,
  title text,
  member_id uuid,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.departures (
  id uuid default gen_random_uuid() not null,
  member_id uuid not null,
  leave_date date not null,
  status text default 'PENDING'::text not null,
  initiated_by uuid,
  settled_by uuid,
  settled_at timestamp with time zone,
  note text,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.device_tokens (
  token text not null,
  user_id uuid not null,
  platform text default 'android'::text not null,
  updated_at timestamp with time zone default now() not null
);

create table if not exists public.due_states (
  member_id uuid not null,
  status text default 'CLEAR'::text not null,
  total_due_minor bigint default 0 not null,
  changed_at timestamp with time zone default now() not null,
  override_until date,
  override_by uuid,
  override_reason text
);

create table if not exists public.duties (
  id uuid default gen_random_uuid() not null,
  member_id uuid not null,
  duty_type text not null,
  duty_date date not null,
  status text default 'PENDING'::text not null,
  notes text,
  cannot_reason text,
  completion_note text,
  completed_at timestamp with time zone,
  reassigned_from uuid,
  reassigned_to uuid,
  assigned_by uuid,
  client_request_id uuid,
  remind_tomorrow boolean default false not null,
  remind_today boolean default false not null,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.duty_history (
  id bigint generated always as identity not null,
  duty_id uuid not null,
  actor_id uuid,
  action text not null,
  from_status text,
  to_status text,
  note text,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.duty_rotation_rules (
  duty_type text not null,
  interval_days integer not null,
  member_ids uuid[] not null,
  cursor_index integer default 0 not null,
  start_date date not null,
  last_generated_date date,
  active boolean default true not null,
  notes text,
  created_by uuid,
  updated_at timestamp with time zone default now() not null
);

create table if not exists public.expenses (
  id uuid default gen_random_uuid() not null,
  expense_date date not null,
  category text not null,
  amount_minor bigint not null,
  description text not null,
  added_by uuid,
  client_request_id uuid not null,
  status text default 'ACTIVE'::text not null,
  void_reason text,
  voided_by uuid,
  voided_at timestamp with time zone,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.feedback (
  id uuid default gen_random_uuid() not null,
  kind text not null,
  topic text not null,
  body text not null,
  token_hash text not null,
  status text default 'NEW'::text not null,
  response text,
  hidden boolean default false not null,
  created_day date default mess_today() not null,
  updated_day date default mess_today() not null
);

create table if not exists public.feedback_quota (
  user_id uuid not null,
  day date not null,
  n integer default 0 not null
);

create table if not exists public.fine_payments (
  id uuid default gen_random_uuid() not null,
  fine_id uuid not null,
  payment_id uuid not null,
  amount_minor bigint not null,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.fines (
  id uuid default gen_random_uuid() not null,
  member_id uuid not null,
  amount_minor bigint not null,
  reason text not null,
  fine_date date not null,
  ledger_entry_id uuid not null,
  recorded_by uuid,
  client_request_id uuid not null,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.guest_meals (
  id uuid default gen_random_uuid() not null,
  member_id uuid not null,
  meal_date date not null,
  slot text not null,
  guests_count integer not null,
  added_by uuid,
  client_request_id uuid not null,
  status text default 'ACTIVE'::text not null,
  void_reason text,
  voided_by uuid,
  voided_at timestamp with time zone,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.invite_codes (
  code text not null,
  role public.user_role default 'MEMBER'::user_role not null,
  created_by uuid,
  created_at timestamp with time zone default now() not null,
  expires_at timestamp with time zone,
  used_by uuid,
  used_at timestamp with time zone,
  guardian_waived boolean default false not null
);

create table if not exists public.ledger_entries (
  id uuid default gen_random_uuid() not null,
  member_id uuid not null,
  period_month date not null,
  entry_date date not null,
  kind text not null,
  category text not null,
  amount_minor bigint not null,
  description text,
  payment_id uuid,
  reverses_id uuid,
  reversed_by uuid,
  request_id uuid not null,
  created_by uuid,
  created_at timestamp with time zone default now() not null,
  book text default 'MESS'::text not null
);

create table if not exists public.manager_roles (
  user_id uuid not null,
  manager_type text not null,
  can_general_notice boolean default false not null,
  can_meeting_notice boolean default false not null,
  active boolean default true not null,
  assigned_by uuid,
  assigned_at timestamp with time zone default now() not null
);

create table if not exists public.manager_rotation (
  id uuid default gen_random_uuid() not null,
  member_id uuid not null,
  start_date date not null,
  end_date date not null,
  note text,
  allow_overlap boolean default false not null,
  status text default 'ACTIVE'::text not null,
  cancel_reason text,
  created_by uuid,
  created_at timestamp with time zone default now() not null,
  period daterange
);

create table if not exists public.meal_off_periods (
  id uuid default gen_random_uuid() not null,
  member_id uuid not null,
  from_date date not null,
  to_date date not null,
  off_breakfast boolean default true not null,
  off_lunch boolean default true not null,
  off_dinner boolean default true not null,
  reason text,
  status text default 'ACTIVE'::text not null,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.meal_suspensions (
  id uuid default gen_random_uuid() not null,
  member_id uuid not null,
  from_date date not null,
  to_date date,
  source text default 'POLICY'::text not null,
  reason text,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.messages (
  id uuid not null,
  conversation_id uuid not null,
  sender_id uuid,
  body text not null,
  created_at timestamp with time zone default now() not null,
  updated_at timestamp with time zone default now() not null,
  edited_at timestamp with time zone,
  deleted boolean default false not null,
  deleted_by uuid
);

create table if not exists public.month_lock_events (
  id bigint generated always as identity not null,
  month date not null,
  action text not null,
  actor_id uuid,
  reason text,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.month_locks (
  month date not null,
  closed_by uuid,
  closed_at timestamp with time zone default now() not null,
  note text,
  snapshot jsonb not null
);

create table if not exists public.notices (
  id uuid default gen_random_uuid() not null,
  title text not null,
  body text not null,
  level text default 'NORMAL'::text not null,
  audience text not null,
  created_by uuid,
  client_request_id uuid not null,
  created_at timestamp with time zone default now() not null,
  notice_type text default 'NORMAL'::text not null,
  show_popup boolean default false not null,
  department text default 'GENERAL'::text not null
);

create table if not exists public.notification_prefs (
  user_id uuid not null,
  muted_kinds text[] default '{}'::text[] not null
);

create table if not exists public.notifications (
  id uuid default gen_random_uuid() not null,
  user_id uuid not null,
  kind text not null,
  level text default 'NORMAL'::text not null,
  title text not null,
  body text not null,
  ref_id uuid,
  created_by uuid,
  created_at timestamp with time zone default now() not null,
  delivered_at timestamp with time zone,
  read_at timestamp with time zone,
  popup boolean default false not null,
  popup_seen_at timestamp with time zone,
  department text default 'GENERAL'::text not null
);

create table if not exists public.payments (
  id uuid default gen_random_uuid() not null,
  member_id uuid not null,
  amount_minor bigint not null,
  method text not null,
  paid_date date not null,
  note text,
  txn_ref text,
  receipt_no text not null,
  received_by uuid,
  client_request_id uuid not null,
  status text default 'ACTIVE'::text not null,
  reversal_reason text,
  reversed_by uuid,
  reversed_at timestamp with time zone,
  created_at timestamp with time zone default now() not null,
  book text default 'MESS'::text not null
);

create table if not exists public.profiles (
  id uuid not null,
  phone text not null,
  full_name text not null,
  member_code text not null,
  room_no text,
  seat_no text,
  join_date date default mess_today() not null,
  status public.account_status default 'ACTIVE'::account_status not null,
  role public.user_role default 'MEMBER'::user_role not null,
  is_current_manager boolean default false not null,
  avatar_url text,
  created_at timestamp with time zone default now() not null,
  updated_at timestamp with time zone default now() not null,
  father_name text,
  father_phone text,
  mother_name text,
  mother_phone text,
  guardian_waived boolean default false not null,
  must_change_password boolean default false not null
);

create table if not exists public.rice_entries (
  id uuid default gen_random_uuid() not null,
  member_id uuid not null,
  period_month date not null,
  entry_date date not null,
  kind text not null,
  grams bigint not null,
  note text,
  reverses_id uuid,
  reversed_by uuid,
  recorded_by uuid,
  request_id uuid not null,
  created_at timestamp with time zone default now() not null
);

create table if not exists public.rice_requirements (
  member_id uuid not null,
  period_month date not null,
  required_grams bigint not null,
  set_by uuid,
  reason text,
  set_at timestamp with time zone default now() not null
);

create table if not exists public.scheduled_notices (
  id uuid default gen_random_uuid() not null,
  title text not null,
  body text not null,
  level text not null,
  audience text not null,
  notice_type text not null,
  show_popup boolean default false not null,
  department text default 'GENERAL'::text not null,
  scheduled_at timestamp with time zone not null,
  status text default 'PENDING'::text not null,
  created_by uuid not null,
  client_request_id uuid not null,
  sent_notice_id uuid,
  cancel_reason text,
  created_at timestamp with time zone default now() not null
);

-- Constraints (primary keys, uniques, checks, foreign keys)
do $$ begin alter table public.app_settings add constraint app_settings_pkey PRIMARY KEY (key); exception when duplicate_object then null; end $$;
do $$ begin alter table public.app_settings add constraint app_settings_updated_by_fkey FOREIGN KEY (updated_by) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.audit_logs add constraint audit_logs_pkey PRIMARY KEY (id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.chat_typing add constraint chat_typing_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE; exception when duplicate_object then null; end $$;
do $$ begin alter table public.chat_typing add constraint chat_typing_pkey PRIMARY KEY (conversation_id, user_id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.chat_typing add constraint chat_typing_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE; exception when duplicate_object then null; end $$;
do $$ begin alter table public.conversation_reads add constraint conversation_reads_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE; exception when duplicate_object then null; end $$;
do $$ begin alter table public.conversation_reads add constraint conversation_reads_pkey PRIMARY KEY (conversation_id, user_id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.conversation_reads add constraint conversation_reads_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE; exception when duplicate_object then null; end $$;
do $$ begin alter table public.conversations add constraint conversations_check CHECK ((((kind = 'GROUP'::text) AND (member_id IS NULL)) OR ((kind = 'PRIVATE'::text) AND (member_id IS NOT NULL)))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.conversations add constraint conversations_kind_check CHECK ((kind = ANY (ARRAY['GROUP'::text, 'PRIVATE'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.conversations add constraint conversations_member_id_fkey FOREIGN KEY (member_id) REFERENCES profiles(id) ON DELETE CASCADE; exception when duplicate_object then null; end $$;
do $$ begin alter table public.conversations add constraint conversations_pkey PRIMARY KEY (id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.departures add constraint departures_initiated_by_fkey FOREIGN KEY (initiated_by) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.departures add constraint departures_member_id_fkey FOREIGN KEY (member_id) REFERENCES profiles(id) ON DELETE RESTRICT; exception when duplicate_object then null; end $$;
do $$ begin alter table public.departures add constraint departures_member_id_key UNIQUE (member_id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.departures add constraint departures_pkey PRIMARY KEY (id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.departures add constraint departures_settled_by_fkey FOREIGN KEY (settled_by) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.departures add constraint departures_status_check CHECK ((status = ANY (ARRAY['PENDING'::text, 'SETTLED'::text, 'CANCELLED'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.device_tokens add constraint device_tokens_pkey PRIMARY KEY (token); exception when duplicate_object then null; end $$;
do $$ begin alter table public.device_tokens add constraint device_tokens_token_check CHECK (((char_length(token) >= 20) AND (char_length(token) <= 4096))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.device_tokens add constraint device_tokens_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE; exception when duplicate_object then null; end $$;
do $$ begin alter table public.due_states add constraint due_states_member_id_fkey FOREIGN KEY (member_id) REFERENCES profiles(id) ON DELETE CASCADE; exception when duplicate_object then null; end $$;
do $$ begin alter table public.due_states add constraint due_states_override_by_fkey FOREIGN KEY (override_by) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.due_states add constraint due_states_pkey PRIMARY KEY (member_id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.due_states add constraint due_states_status_check CHECK ((status = ANY (ARRAY['CLEAR'::text, 'WARNING'::text, 'CRITICAL'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.duties add constraint duties_assigned_by_fkey FOREIGN KEY (assigned_by) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.duties add constraint duties_client_request_id_key UNIQUE (client_request_id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.duties add constraint duties_duty_type_check CHECK ((duty_type = ANY (ARRAY['MARKET'::text, 'TOILET'::text, 'KITCHEN'::text, 'OTHER'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.duties add constraint duties_member_id_fkey FOREIGN KEY (member_id) REFERENCES profiles(id) ON DELETE CASCADE; exception when duplicate_object then null; end $$;
do $$ begin alter table public.duties add constraint duties_notes_check CHECK (((notes IS NULL) OR (char_length(notes) <= 200))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.duties add constraint duties_pkey PRIMARY KEY (id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.duties add constraint duties_reassigned_from_fkey FOREIGN KEY (reassigned_from) REFERENCES duties(id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.duties add constraint duties_reassigned_to_fkey FOREIGN KEY (reassigned_to) REFERENCES duties(id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.duties add constraint duties_status_check CHECK ((status = ANY (ARRAY['PENDING'::text, 'COMPLETED'::text, 'CANNOT_COMPLETE'::text, 'REASSIGNED'::text, 'CANCELLED'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.duty_history add constraint duty_history_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.duty_history add constraint duty_history_duty_id_fkey FOREIGN KEY (duty_id) REFERENCES duties(id) ON DELETE CASCADE; exception when duplicate_object then null; end $$;
do $$ begin alter table public.duty_history add constraint duty_history_pkey PRIMARY KEY (id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.duty_rotation_rules add constraint duty_rotation_rules_created_by_fkey FOREIGN KEY (created_by) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.duty_rotation_rules add constraint duty_rotation_rules_duty_type_check CHECK ((duty_type = ANY (ARRAY['MARKET'::text, 'TOILET'::text, 'KITCHEN'::text, 'OTHER'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.duty_rotation_rules add constraint duty_rotation_rules_interval_days_check CHECK (((interval_days >= 1) AND (interval_days <= 90))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.duty_rotation_rules add constraint duty_rotation_rules_member_ids_check CHECK (((array_length(member_ids, 1) >= 1) AND (array_length(member_ids, 1) <= 20))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.duty_rotation_rules add constraint duty_rotation_rules_notes_check CHECK (((notes IS NULL) OR (char_length(notes) <= 200))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.duty_rotation_rules add constraint duty_rotation_rules_pkey PRIMARY KEY (duty_type); exception when duplicate_object then null; end $$;
do $$ begin alter table public.expenses add constraint expenses_added_by_fkey FOREIGN KEY (added_by) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.expenses add constraint expenses_amount_minor_check CHECK (((amount_minor > 0) AND (amount_minor <= 100000000))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.expenses add constraint expenses_category_check CHECK ((category = ANY (ARRAY['MARKET'::text, 'RICE'::text, 'GAS'::text, 'ELECTRICITY'::text, 'WIFI'::text, 'WATER'::text, 'REPAIR'::text, 'CLEANING'::text, 'OTHER'::text, 'CHEF'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.expenses add constraint expenses_client_request_id_key UNIQUE (client_request_id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.expenses add constraint expenses_description_check CHECK (((char_length(TRIM(BOTH FROM description)) >= 1) AND (char_length(TRIM(BOTH FROM description)) <= 200))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.expenses add constraint expenses_pkey PRIMARY KEY (id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.expenses add constraint expenses_status_check CHECK ((status = ANY (ARRAY['ACTIVE'::text, 'VOIDED'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.expenses add constraint expenses_voided_by_fkey FOREIGN KEY (voided_by) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.feedback add constraint feedback_body_check CHECK (((char_length(body) >= 10) AND (char_length(body) <= 1000))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.feedback add constraint feedback_kind_check CHECK ((kind = ANY (ARRAY['SUGGESTION'::text, 'COMPLAINT'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.feedback add constraint feedback_pkey PRIMARY KEY (id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.feedback add constraint feedback_response_check CHECK (((response IS NULL) OR (char_length(response) <= 500))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.feedback add constraint feedback_status_check CHECK ((status = ANY (ARRAY['NEW'::text, 'SEEN'::text, 'RESOLVED'::text, 'REJECTED'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.feedback add constraint feedback_token_hash_check CHECK ((token_hash ~ '^[0-9a-f]{64}$'::text)); exception when duplicate_object then null; end $$;
do $$ begin alter table public.feedback add constraint feedback_token_hash_key UNIQUE (token_hash); exception when duplicate_object then null; end $$;
do $$ begin alter table public.feedback add constraint feedback_topic_check CHECK ((topic = ANY (ARRAY['FOOD'::text, 'CLEANLINESS'::text, 'BILLS'::text, 'BEHAVIOR'::text, 'OTHER'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.feedback_quota add constraint feedback_quota_pkey PRIMARY KEY (user_id, day); exception when duplicate_object then null; end $$;
do $$ begin alter table public.feedback_quota add constraint feedback_quota_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE; exception when duplicate_object then null; end $$;
do $$ begin alter table public.fine_payments add constraint fine_payments_amount_minor_check CHECK ((amount_minor > 0)); exception when duplicate_object then null; end $$;
do $$ begin alter table public.fine_payments add constraint fine_payments_fine_id_fkey FOREIGN KEY (fine_id) REFERENCES fines(id) ON DELETE RESTRICT; exception when duplicate_object then null; end $$;
do $$ begin alter table public.fine_payments add constraint fine_payments_payment_id_fkey FOREIGN KEY (payment_id) REFERENCES payments(id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.fine_payments add constraint fine_payments_payment_id_key UNIQUE (payment_id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.fine_payments add constraint fine_payments_pkey PRIMARY KEY (id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.fines add constraint fines_amount_minor_check CHECK (((amount_minor > 0) AND (amount_minor <= 100000000))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.fines add constraint fines_client_request_id_key UNIQUE (client_request_id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.fines add constraint fines_ledger_entry_id_fkey FOREIGN KEY (ledger_entry_id) REFERENCES ledger_entries(id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.fines add constraint fines_ledger_entry_id_key UNIQUE (ledger_entry_id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.fines add constraint fines_member_id_fkey FOREIGN KEY (member_id) REFERENCES profiles(id) ON DELETE RESTRICT; exception when duplicate_object then null; end $$;
do $$ begin alter table public.fines add constraint fines_pkey PRIMARY KEY (id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.fines add constraint fines_reason_check CHECK (((char_length(TRIM(BOTH FROM reason)) >= 1) AND (char_length(TRIM(BOTH FROM reason)) <= 200))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.fines add constraint fines_recorded_by_fkey FOREIGN KEY (recorded_by) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.guest_meals add constraint guest_meals_added_by_fkey FOREIGN KEY (added_by) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.guest_meals add constraint guest_meals_client_request_id_key UNIQUE (client_request_id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.guest_meals add constraint guest_meals_guests_count_check CHECK (((guests_count >= 1) AND (guests_count <= 20))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.guest_meals add constraint guest_meals_member_id_fkey FOREIGN KEY (member_id) REFERENCES profiles(id) ON DELETE CASCADE; exception when duplicate_object then null; end $$;
do $$ begin alter table public.guest_meals add constraint guest_meals_pkey PRIMARY KEY (id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.guest_meals add constraint guest_meals_slot_check CHECK ((slot = ANY (ARRAY['breakfast'::text, 'lunch'::text, 'dinner'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.guest_meals add constraint guest_meals_status_check CHECK ((status = ANY (ARRAY['ACTIVE'::text, 'VOIDED'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.guest_meals add constraint guest_meals_voided_by_fkey FOREIGN KEY (voided_by) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.invite_codes add constraint invite_codes_code_check CHECK ((code = upper(code))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.invite_codes add constraint invite_codes_created_by_fkey FOREIGN KEY (created_by) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.invite_codes add constraint invite_codes_pkey PRIMARY KEY (code); exception when duplicate_object then null; end $$;
do $$ begin alter table public.invite_codes add constraint invite_codes_used_by_fkey FOREIGN KEY (used_by) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.ledger_entries add constraint ledger_entries_amount_minor_check CHECK (((amount_minor <> 0) AND (abs(amount_minor) <= 100000000))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.ledger_entries add constraint ledger_entries_book_check CHECK ((book = ANY (ARRAY['MESS'::text, 'UTILITY'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.ledger_entries add constraint ledger_entries_category_check CHECK ((category = ANY (ARRAY['SEAT_RENT'::text, 'MEAL'::text, 'ELECTRICITY'::text, 'WIFI'::text, 'GAS'::text, 'WATER'::text, 'FINE'::text, 'OTHER'::text, 'PAYMENT'::text, 'CHEF'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.ledger_entries add constraint ledger_entries_check CHECK ((((kind = 'CHARGE'::text) AND (amount_minor > 0)) OR ((kind = 'PAYMENT'::text) AND (amount_minor < 0)) OR (kind = 'REVERSAL'::text))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.ledger_entries add constraint ledger_entries_created_by_fkey FOREIGN KEY (created_by) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.ledger_entries add constraint ledger_entries_description_check CHECK (((description IS NULL) OR (char_length(description) <= 200))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.ledger_entries add constraint ledger_entries_kind_check CHECK ((kind = ANY (ARRAY['CHARGE'::text, 'PAYMENT'::text, 'REVERSAL'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.ledger_entries add constraint ledger_entries_member_id_fkey FOREIGN KEY (member_id) REFERENCES profiles(id) ON DELETE RESTRICT; exception when duplicate_object then null; end $$;
do $$ begin alter table public.ledger_entries add constraint ledger_entries_payment_id_fkey FOREIGN KEY (payment_id) REFERENCES payments(id) ON DELETE RESTRICT; exception when duplicate_object then null; end $$;
do $$ begin alter table public.ledger_entries add constraint ledger_entries_period_month_check CHECK ((period_month = (date_trunc('month'::text, (period_month)::timestamp with time zone))::date)); exception when duplicate_object then null; end $$;
do $$ begin alter table public.ledger_entries add constraint ledger_entries_pkey PRIMARY KEY (id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.ledger_entries add constraint ledger_entries_request_id_member_id_kind_key UNIQUE (request_id, member_id, kind); exception when duplicate_object then null; end $$;
do $$ begin alter table public.ledger_entries add constraint ledger_entries_reversed_by_fkey FOREIGN KEY (reversed_by) REFERENCES ledger_entries(id) ON DELETE RESTRICT; exception when duplicate_object then null; end $$;
do $$ begin alter table public.ledger_entries add constraint ledger_entries_reverses_id_fkey FOREIGN KEY (reverses_id) REFERENCES ledger_entries(id) ON DELETE RESTRICT; exception when duplicate_object then null; end $$;
do $$ begin alter table public.manager_roles add constraint manager_roles_assigned_by_fkey FOREIGN KEY (assigned_by) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.manager_roles add constraint manager_roles_manager_type_check CHECK ((manager_type = ANY (ARRAY['MEAL'::text, 'BILL'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.manager_roles add constraint manager_roles_pkey PRIMARY KEY (user_id, manager_type); exception when duplicate_object then null; end $$;
do $$ begin alter table public.manager_roles add constraint manager_roles_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE; exception when duplicate_object then null; end $$;
do $$ begin alter table public.manager_rotation add constraint manager_rotation_check CHECK (((end_date >= start_date) AND ((end_date - start_date) <= 366))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.manager_rotation add constraint manager_rotation_created_by_fkey FOREIGN KEY (created_by) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.manager_rotation add constraint manager_rotation_member_id_fkey FOREIGN KEY (member_id) REFERENCES profiles(id) ON DELETE CASCADE; exception when duplicate_object then null; end $$;
do $$ begin alter table public.manager_rotation add constraint manager_rotation_note_check CHECK (((note IS NULL) OR (char_length(note) <= 200))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.manager_rotation add constraint manager_rotation_pkey PRIMARY KEY (id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.manager_rotation add constraint manager_rotation_status_check CHECK ((status = ANY (ARRAY['ACTIVE'::text, 'CANCELLED'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.manager_rotation add constraint rotation_no_overlap EXCLUDE USING gist (period WITH &&) WHERE (((status = 'ACTIVE'::text) AND (NOT allow_overlap))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.meal_off_periods add constraint meal_off_periods_check CHECK ((to_date >= from_date)); exception when duplicate_object then null; end $$;
do $$ begin alter table public.meal_off_periods add constraint meal_off_periods_check1 CHECK (((to_date - from_date) <= 90)); exception when duplicate_object then null; end $$;
do $$ begin alter table public.meal_off_periods add constraint meal_off_periods_check2 CHECK ((off_breakfast OR off_lunch OR off_dinner)); exception when duplicate_object then null; end $$;
do $$ begin alter table public.meal_off_periods add constraint meal_off_periods_member_id_fkey FOREIGN KEY (member_id) REFERENCES profiles(id) ON DELETE CASCADE; exception when duplicate_object then null; end $$;
do $$ begin alter table public.meal_off_periods add constraint meal_off_periods_pkey PRIMARY KEY (id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.meal_off_periods add constraint meal_off_periods_reason_check CHECK (((reason IS NULL) OR (char_length(reason) <= 200))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.meal_off_periods add constraint meal_off_periods_status_check CHECK ((status = ANY (ARRAY['ACTIVE'::text, 'CANCELLED'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.meal_suspensions add constraint meal_suspensions_check CHECK (((to_date IS NULL) OR (to_date >= (from_date - 1)))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.meal_suspensions add constraint meal_suspensions_member_id_fkey FOREIGN KEY (member_id) REFERENCES profiles(id) ON DELETE CASCADE; exception when duplicate_object then null; end $$;
do $$ begin alter table public.meal_suspensions add constraint meal_suspensions_pkey PRIMARY KEY (id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.meal_suspensions add constraint meal_suspensions_source_check CHECK ((source = 'POLICY'::text)); exception when duplicate_object then null; end $$;
do $$ begin alter table public.messages add constraint messages_body_check CHECK (((char_length(body) >= 1) AND (char_length(body) <= 1000))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.messages add constraint messages_conversation_id_fkey FOREIGN KEY (conversation_id) REFERENCES conversations(id) ON DELETE CASCADE; exception when duplicate_object then null; end $$;
do $$ begin alter table public.messages add constraint messages_deleted_by_fkey FOREIGN KEY (deleted_by) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.messages add constraint messages_pkey PRIMARY KEY (id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.messages add constraint messages_sender_id_fkey FOREIGN KEY (sender_id) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.month_lock_events add constraint month_lock_events_action_check CHECK ((action = ANY (ARRAY['CLOSE'::text, 'REOPEN'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.month_lock_events add constraint month_lock_events_actor_id_fkey FOREIGN KEY (actor_id) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.month_lock_events add constraint month_lock_events_pkey PRIMARY KEY (id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.month_locks add constraint month_locks_closed_by_fkey FOREIGN KEY (closed_by) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.month_locks add constraint month_locks_month_check CHECK ((month = (date_trunc('month'::text, (month)::timestamp with time zone))::date)); exception when duplicate_object then null; end $$;
do $$ begin alter table public.month_locks add constraint month_locks_pkey PRIMARY KEY (month); exception when duplicate_object then null; end $$;
do $$ begin alter table public.notices add constraint notices_audience_check CHECK ((audience = ANY (ARRAY['MEMBERS'::text, 'ADMINS'::text, 'EVERYONE'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.notices add constraint notices_body_check CHECK (((char_length(TRIM(BOTH FROM body)) >= 1) AND (char_length(TRIM(BOTH FROM body)) <= 1000))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.notices add constraint notices_client_request_id_key UNIQUE (client_request_id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.notices add constraint notices_created_by_fkey FOREIGN KEY (created_by) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.notices add constraint notices_department_check CHECK ((department = ANY (ARRAY['GENERAL'::text, 'MEAL'::text, 'BILL'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.notices add constraint notices_level_check CHECK ((level = ANY (ARRAY['NORMAL'::text, 'IMPORTANT'::text, 'EMERGENCY'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.notices add constraint notices_notice_type_check CHECK ((notice_type = ANY (ARRAY['NORMAL'::text, 'EMERGENCY_MEETING'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.notices add constraint notices_pkey PRIMARY KEY (id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.notices add constraint notices_title_check CHECK (((char_length(TRIM(BOTH FROM title)) >= 1) AND (char_length(TRIM(BOTH FROM title)) <= 120))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.notification_prefs add constraint notification_prefs_pkey PRIMARY KEY (user_id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.notification_prefs add constraint notification_prefs_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE; exception when duplicate_object then null; end $$;
do $$ begin alter table public.notifications add constraint notifications_body_check CHECK (((char_length(body) >= 1) AND (char_length(body) <= 1000))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.notifications add constraint notifications_created_by_fkey FOREIGN KEY (created_by) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.notifications add constraint notifications_department_check CHECK ((department = ANY (ARRAY['GENERAL'::text, 'MEAL'::text, 'BILL'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.notifications add constraint notifications_kind_check CHECK ((kind = ANY (ARRAY['NOTICE'::text, 'MEETING'::text, 'PAYMENT'::text, 'PAYMENT_REVERSED'::text, 'CHARGE'::text, 'MEAL_CHARGE'::text, 'MEAL_OFF'::text, 'GUEST_MEAL'::text, 'ROLE'::text, 'STATUS'::text, 'NEW_MEMBER'::text, 'DUE'::text, 'DUTY'::text, 'RICE'::text, 'FINE'::text, 'MESSAGE'::text, 'FEEDBACK'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.notifications add constraint notifications_level_check CHECK ((level = ANY (ARRAY['NORMAL'::text, 'IMPORTANT'::text, 'EMERGENCY'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.notifications add constraint notifications_pkey PRIMARY KEY (id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.notifications add constraint notifications_title_check CHECK (((char_length(title) >= 1) AND (char_length(title) <= 120))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.notifications add constraint notifications_user_id_fkey FOREIGN KEY (user_id) REFERENCES profiles(id) ON DELETE CASCADE; exception when duplicate_object then null; end $$;
do $$ begin alter table public.payments add constraint payments_amount_minor_check CHECK (((amount_minor > 0) AND (amount_minor <= 100000000))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.payments add constraint payments_book_check CHECK ((book = ANY (ARRAY['MESS'::text, 'UTILITY'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.payments add constraint payments_client_request_id_key UNIQUE (client_request_id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.payments add constraint payments_member_id_fkey FOREIGN KEY (member_id) REFERENCES profiles(id) ON DELETE RESTRICT; exception when duplicate_object then null; end $$;
do $$ begin alter table public.payments add constraint payments_method_check CHECK ((method = ANY (ARRAY['CASH'::text, 'BKASH'::text, 'NAGAD'::text, 'BANK'::text, 'OTHER'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.payments add constraint payments_note_check CHECK (((note IS NULL) OR (char_length(note) <= 200))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.payments add constraint payments_pkey PRIMARY KEY (id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.payments add constraint payments_receipt_no_key UNIQUE (receipt_no); exception when duplicate_object then null; end $$;
do $$ begin alter table public.payments add constraint payments_received_by_fkey FOREIGN KEY (received_by) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.payments add constraint payments_reversed_by_fkey FOREIGN KEY (reversed_by) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.payments add constraint payments_status_check CHECK ((status = ANY (ARRAY['ACTIVE'::text, 'REVERSED'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.payments add constraint payments_txn_ref_check CHECK (((txn_ref IS NULL) OR (char_length(txn_ref) <= 60))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.profiles add constraint avatar_own_path CHECK (((avatar_url IS NULL) OR (avatar_url ~~ ((id)::text || '/%'::text)))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.profiles add constraint guardian_pairs CHECK ((((father_name IS NULL) = (father_phone IS NULL)) AND ((mother_name IS NULL) = (mother_phone IS NULL)))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.profiles add constraint guardian_required CHECK ((guardian_waived OR (father_name IS NOT NULL) OR (mother_name IS NOT NULL))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.profiles add constraint profiles_avatar_url_check CHECK (((avatar_url IS NULL) OR (char_length(avatar_url) <= 500))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.profiles add constraint profiles_father_name_check CHECK (((father_name IS NULL) OR ((char_length(TRIM(BOTH FROM father_name)) >= 2) AND (char_length(TRIM(BOTH FROM father_name)) <= 60)))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.profiles add constraint profiles_father_phone_check CHECK (((father_phone IS NULL) OR (father_phone ~ '^01[3-9][0-9]{8}$'::text))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.profiles add constraint profiles_full_name_check CHECK (((char_length(TRIM(BOTH FROM full_name)) >= 2) AND (char_length(TRIM(BOTH FROM full_name)) <= 60))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.profiles add constraint profiles_id_fkey FOREIGN KEY (id) REFERENCES auth.users(id) ON DELETE CASCADE; exception when duplicate_object then null; end $$;
do $$ begin alter table public.profiles add constraint profiles_member_code_key UNIQUE (member_code); exception when duplicate_object then null; end $$;
do $$ begin alter table public.profiles add constraint profiles_mother_name_check CHECK (((mother_name IS NULL) OR ((char_length(TRIM(BOTH FROM mother_name)) >= 2) AND (char_length(TRIM(BOTH FROM mother_name)) <= 60)))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.profiles add constraint profiles_mother_phone_check CHECK (((mother_phone IS NULL) OR (mother_phone ~ '^01[3-9][0-9]{8}$'::text))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.profiles add constraint profiles_phone_check CHECK ((phone ~ '^01[3-9][0-9]{8}$'::text)); exception when duplicate_object then null; end $$;
do $$ begin alter table public.profiles add constraint profiles_phone_key UNIQUE (phone); exception when duplicate_object then null; end $$;
do $$ begin alter table public.profiles add constraint profiles_pkey PRIMARY KEY (id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.profiles add constraint profiles_room_no_check CHECK (((room_no IS NULL) OR (char_length(room_no) <= 20))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.profiles add constraint profiles_seat_no_check CHECK (((seat_no IS NULL) OR (char_length(seat_no) <= 20))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.rice_entries add constraint rice_entries_check CHECK (((kind <> 'SUBMITTED'::text) OR (grams > 0))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.rice_entries add constraint rice_entries_grams_check CHECK (((grams <> 0) AND (abs(grams) <= 1000000))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.rice_entries add constraint rice_entries_kind_check CHECK ((kind = ANY (ARRAY['SUBMITTED'::text, 'ADJUSTMENT'::text, 'REVERSAL'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.rice_entries add constraint rice_entries_member_id_fkey FOREIGN KEY (member_id) REFERENCES profiles(id) ON DELETE RESTRICT; exception when duplicate_object then null; end $$;
do $$ begin alter table public.rice_entries add constraint rice_entries_note_check CHECK (((note IS NULL) OR (char_length(note) <= 200))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.rice_entries add constraint rice_entries_period_month_check CHECK ((period_month = (date_trunc('month'::text, (period_month)::timestamp with time zone))::date)); exception when duplicate_object then null; end $$;
do $$ begin alter table public.rice_entries add constraint rice_entries_pkey PRIMARY KEY (id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.rice_entries add constraint rice_entries_recorded_by_fkey FOREIGN KEY (recorded_by) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.rice_entries add constraint rice_entries_request_id_member_id_kind_key UNIQUE (request_id, member_id, kind); exception when duplicate_object then null; end $$;
do $$ begin alter table public.rice_entries add constraint rice_entries_reversed_by_fkey FOREIGN KEY (reversed_by) REFERENCES rice_entries(id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.rice_entries add constraint rice_entries_reverses_id_fkey FOREIGN KEY (reverses_id) REFERENCES rice_entries(id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.rice_requirements add constraint rice_requirements_member_id_fkey FOREIGN KEY (member_id) REFERENCES profiles(id) ON DELETE CASCADE; exception when duplicate_object then null; end $$;
do $$ begin alter table public.rice_requirements add constraint rice_requirements_period_month_check CHECK ((period_month = (date_trunc('month'::text, (period_month)::timestamp with time zone))::date)); exception when duplicate_object then null; end $$;
do $$ begin alter table public.rice_requirements add constraint rice_requirements_pkey PRIMARY KEY (member_id, period_month); exception when duplicate_object then null; end $$;
do $$ begin alter table public.rice_requirements add constraint rice_requirements_required_grams_check CHECK (((required_grams >= 0) AND (required_grams <= 1000000))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.rice_requirements add constraint rice_requirements_set_by_fkey FOREIGN KEY (set_by) REFERENCES profiles(id) ON DELETE SET NULL; exception when duplicate_object then null; end $$;
do $$ begin alter table public.scheduled_notices add constraint scheduled_notices_body_check CHECK (((char_length(body) >= 1) AND (char_length(body) <= 1000))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.scheduled_notices add constraint scheduled_notices_client_request_id_key UNIQUE (client_request_id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.scheduled_notices add constraint scheduled_notices_created_by_fkey FOREIGN KEY (created_by) REFERENCES profiles(id) ON DELETE CASCADE; exception when duplicate_object then null; end $$;
do $$ begin alter table public.scheduled_notices add constraint scheduled_notices_pkey PRIMARY KEY (id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.scheduled_notices add constraint scheduled_notices_sent_notice_id_fkey FOREIGN KEY (sent_notice_id) REFERENCES notices(id); exception when duplicate_object then null; end $$;
do $$ begin alter table public.scheduled_notices add constraint scheduled_notices_status_check CHECK ((status = ANY (ARRAY['PENDING'::text, 'SENT'::text, 'CANCELLED'::text]))); exception when duplicate_object then null; end $$;
do $$ begin alter table public.scheduled_notices add constraint scheduled_notices_title_check CHECK (((char_length(title) >= 1) AND (char_length(title) <= 120))); exception when duplicate_object then null; end $$;

-- Indexes (constraint-backed indexes are created with their constraints above)
CREATE UNIQUE INDEX IF NOT EXISTS one_group_conversation ON public.conversations USING btree (kind) WHERE (kind = 'GROUP'::text);
CREATE UNIQUE INDEX IF NOT EXISTS one_private_per_member ON public.conversations USING btree (member_id) WHERE (kind = 'PRIVATE'::text);
CREATE INDEX IF NOT EXISTS device_tokens_user ON public.device_tokens USING btree (user_id);
CREATE INDEX IF NOT EXISTS duties_date ON public.duties USING btree (duty_date);
CREATE UNIQUE INDEX IF NOT EXISTS duties_no_duplicate ON public.duties USING btree (member_id, duty_type, duty_date) WHERE (status = ANY (ARRAY['PENDING'::text, 'COMPLETED'::text, 'CANNOT_COMPLETE'::text]));
CREATE INDEX IF NOT EXISTS duty_history_duty ON public.duty_history USING btree (duty_id);
CREATE INDEX IF NOT EXISTS expenses_date ON public.expenses USING btree (expense_date);
CREATE INDEX IF NOT EXISTS guest_meals_date ON public.guest_meals USING btree (meal_date);
CREATE INDEX IF NOT EXISTS ledger_book_idx ON public.ledger_entries USING btree (member_id, book, period_month);
CREATE INDEX IF NOT EXISTS ledger_member_month ON public.ledger_entries USING btree (member_id, period_month);
CREATE UNIQUE INDEX IF NOT EXISTS ledger_one_meal_charge ON public.ledger_entries USING btree (member_id, period_month) WHERE ((category = 'MEAL'::text) AND (kind = 'CHARGE'::text) AND (reversed_by IS NULL));
CREATE INDEX IF NOT EXISTS meal_off_member_dates ON public.meal_off_periods USING btree (member_id, from_date, to_date);
CREATE UNIQUE INDEX IF NOT EXISTS meal_off_unique_active ON public.meal_off_periods USING btree (member_id, from_date, to_date, off_breakfast, off_lunch, off_dinner) WHERE (status = 'ACTIVE'::text);
CREATE UNIQUE INDEX IF NOT EXISTS one_open_suspension ON public.meal_suspensions USING btree (member_id) WHERE (to_date IS NULL);
CREATE INDEX IF NOT EXISTS messages_conv_created ON public.messages USING btree (conversation_id, created_at);
CREATE INDEX IF NOT EXISTS messages_conv_updated ON public.messages USING btree (conversation_id, updated_at);
CREATE INDEX IF NOT EXISTS notifications_pending ON public.notifications USING btree (user_id) WHERE ((delivered_at IS NULL) AND (read_at IS NULL));
CREATE INDEX IF NOT EXISTS notifications_ref ON public.notifications USING btree (ref_id);
CREATE INDEX IF NOT EXISTS notifications_user_time ON public.notifications USING btree (user_id, created_at DESC);
CREATE INDEX IF NOT EXISTS payments_member ON public.payments USING btree (member_id, paid_date);
CREATE UNIQUE INDEX IF NOT EXISTS one_main_admin ON public.profiles USING btree ((true)) WHERE (role = 'MAIN_ADMIN'::user_role);
CREATE INDEX IF NOT EXISTS rice_entries_member ON public.rice_entries USING btree (member_id, period_month);
CREATE INDEX IF NOT EXISTS scheduled_notices_due ON public.scheduled_notices USING btree (scheduled_at) WHERE (status = 'PENDING'::text);

-- Row Level Security
alter table public.app_settings enable row level security;
alter table public.audit_logs enable row level security;
alter table public.chat_typing enable row level security;
alter table public.conversation_reads enable row level security;
alter table public.conversations enable row level security;
alter table public.departures enable row level security;
alter table public.device_tokens enable row level security;
alter table public.due_states enable row level security;
alter table public.duties enable row level security;
alter table public.duty_history enable row level security;
alter table public.duty_rotation_rules enable row level security;
alter table public.expenses enable row level security;
alter table public.feedback enable row level security;
alter table public.feedback_quota enable row level security;
alter table public.fine_payments enable row level security;
alter table public.fines enable row level security;
alter table public.guest_meals enable row level security;
alter table public.invite_codes enable row level security;
alter table public.ledger_entries enable row level security;
alter table public.manager_roles enable row level security;
alter table public.manager_rotation enable row level security;
alter table public.meal_off_periods enable row level security;
alter table public.meal_suspensions enable row level security;
alter table public.messages enable row level security;
alter table public.month_lock_events enable row level security;
alter table public.month_locks enable row level security;
alter table public.notices enable row level security;
alter table public.notification_prefs enable row level security;
alter table public.notifications enable row level security;
alter table public.payments enable row level security;
alter table public.profiles enable row level security;
alter table public.rice_entries enable row level security;
alter table public.rice_requirements enable row level security;
alter table public.scheduled_notices enable row level security;

drop policy if exists settings_select on public.app_settings;
create policy settings_select on public.app_settings for select to authenticated using ((app_role() IS NOT NULL));
drop policy if exists audit_select on public.audit_logs;
create policy audit_select on public.audit_logs for select to authenticated using (is_main_admin());
drop policy if exists departures_select on public.departures;
create policy departures_select on public.departures for select to authenticated using (((member_id = auth.uid()) OR is_admin()));
drop policy if exists due_states_select on public.due_states;
create policy due_states_select on public.due_states for select to authenticated using (((member_id = auth.uid()) OR is_admin()));
drop policy if exists duties_select on public.duties;
create policy duties_select on public.duties for select to authenticated using (((member_id = auth.uid()) OR is_admin()));
drop policy if exists duty_history_select on public.duty_history;
create policy duty_history_select on public.duty_history for select to authenticated using ((is_admin() OR (EXISTS ( SELECT 1
   FROM duties d
  WHERE ((d.id = duty_history.duty_id) AND (d.member_id = auth.uid()))))));
drop policy if exists duty_rotation_rules_select on public.duty_rotation_rules;
create policy duty_rotation_rules_select on public.duty_rotation_rules for select to authenticated using ((app_role() IS NOT NULL));
drop policy if exists expenses_select on public.expenses;
create policy expenses_select on public.expenses for select to authenticated using ((app_role() IS NOT NULL));
drop policy if exists fine_payments_select on public.fine_payments;
create policy fine_payments_select on public.fine_payments for select to authenticated using ((is_admin() OR (EXISTS ( SELECT 1
   FROM fines f
  WHERE ((f.id = fine_payments.fine_id) AND (f.member_id = auth.uid()))))));
drop policy if exists fines_select on public.fines;
create policy fines_select on public.fines for select to authenticated using (((member_id = auth.uid()) OR is_admin()));
drop policy if exists guests_select on public.guest_meals;
create policy guests_select on public.guest_meals for select to authenticated using (((member_id = auth.uid()) OR has_meal_access()));
drop policy if exists invites_select on public.invite_codes;
create policy invites_select on public.invite_codes for select to authenticated using ((is_main_admin() OR (is_admin() AND (created_by = auth.uid()))));
drop policy if exists ledger_select on public.ledger_entries;
create policy ledger_select on public.ledger_entries for select to authenticated using (((member_id = auth.uid()) OR is_admin()));
drop policy if exists manager_roles_select on public.manager_roles;
create policy manager_roles_select on public.manager_roles for select to authenticated using (((user_id = auth.uid()) OR is_admin()));
drop policy if exists rotation_select on public.manager_rotation;
create policy rotation_select on public.manager_rotation for select to authenticated using ((app_role() IS NOT NULL));
drop policy if exists off_select on public.meal_off_periods;
create policy off_select on public.meal_off_periods for select to authenticated using (((member_id = auth.uid()) OR is_admin()));
drop policy if exists suspensions_select on public.meal_suspensions;
create policy suspensions_select on public.meal_suspensions for select to authenticated using (((member_id = auth.uid()) OR has_meal_access()));
drop policy if exists notices_select on public.notices;
create policy notices_select on public.notices for select to authenticated using (is_admin());
drop policy if exists notification_prefs_select on public.notification_prefs;
create policy notification_prefs_select on public.notification_prefs for select to authenticated using ((user_id = auth.uid()));
drop policy if exists notifications_select on public.notifications;
create policy notifications_select on public.notifications for select to authenticated using ((user_id = auth.uid()));
drop policy if exists payments_select on public.payments;
create policy payments_select on public.payments for select to authenticated using (((member_id = auth.uid()) OR is_admin()));
drop policy if exists profiles_select on public.profiles;
create policy profiles_select on public.profiles for select to authenticated using (((id = auth.uid()) OR is_admin()));
drop policy if exists profiles_update_own on public.profiles;
create policy profiles_update_own on public.profiles for update to authenticated using (((id = auth.uid()) AND (status = 'ACTIVE'::account_status))) with check (((id = auth.uid()) AND (status = 'ACTIVE'::account_status)));
drop policy if exists rice_entries_select on public.rice_entries;
create policy rice_entries_select on public.rice_entries for select to authenticated using (((member_id = auth.uid()) OR has_meal_access()));
drop policy if exists rice_req_select on public.rice_requirements;
create policy rice_req_select on public.rice_requirements for select to authenticated using (((member_id = auth.uid()) OR has_meal_access()));
drop policy if exists scheduled_notices_select on public.scheduled_notices;
create policy scheduled_notices_select on public.scheduled_notices for select to authenticated using (((created_by = auth.uid()) OR is_admin()));

-- Table grants (anon intentionally has none; all writes go through RPCs)
grant select on public.app_settings to authenticated;
grant delete, insert, references, select, trigger, truncate, update on public.app_settings to service_role;
grant select on public.audit_logs to authenticated;
grant delete, insert, references, select, trigger, truncate, update on public.audit_logs to service_role;
grant delete, insert, references, select, trigger, truncate, update on public.chat_typing to service_role;
grant delete, insert, references, select, trigger, truncate, update on public.conversation_reads to service_role;
grant delete, insert, references, select, trigger, truncate, update on public.conversations to service_role;
grant select on public.departures to authenticated;
grant delete, insert, references, select, trigger, truncate, update on public.departures to service_role;
grant delete, insert, references, select, trigger, truncate, update on public.device_tokens to service_role;
grant select on public.due_states to authenticated;
grant delete, insert, references, select, trigger, truncate, update on public.due_states to service_role;
grant select on public.duties to authenticated;
grant delete, insert, references, select, trigger, truncate, update on public.duties to service_role;
grant select on public.duty_history to authenticated;
grant delete, insert, references, select, trigger, truncate, update on public.duty_history to service_role;
grant select on public.duty_rotation_rules to authenticated;
grant delete, insert, references, select, trigger, truncate, update on public.duty_rotation_rules to service_role;
grant select on public.expenses to authenticated;
grant delete, insert, references, select, trigger, truncate, update on public.expenses to service_role;
grant delete, insert, references, select, trigger, truncate, update on public.feedback to service_role;
grant delete, insert, references, select, trigger, truncate, update on public.feedback_quota to service_role;
grant select on public.fine_payments to authenticated;
grant delete, insert, references, select, trigger, truncate, update on public.fine_payments to service_role;
grant select on public.fines to authenticated;
grant delete, insert, references, select, trigger, truncate, update on public.fines to service_role;
grant select on public.guest_meals to authenticated;
grant delete, insert, references, select, trigger, truncate, update on public.guest_meals to service_role;
grant select on public.invite_codes to authenticated;
grant delete, insert, references, select, trigger, truncate, update on public.invite_codes to service_role;
grant select on public.ledger_entries to authenticated;
grant delete, insert, references, select, trigger, truncate, update on public.ledger_entries to service_role;
grant select on public.manager_roles to authenticated;
grant delete, insert, references, select, trigger, truncate, update on public.manager_roles to service_role;
grant select on public.manager_rotation to authenticated;
grant delete, insert, references, select, trigger, truncate, update on public.manager_rotation to service_role;
grant select on public.meal_off_periods to authenticated;
grant delete, insert, references, select, trigger, truncate, update on public.meal_off_periods to service_role;
grant select on public.meal_suspensions to authenticated;
grant delete, insert, references, select, trigger, truncate, update on public.meal_suspensions to service_role;
grant delete, insert, references, select, trigger, truncate, update on public.messages to service_role;
grant delete, insert, references, select, trigger, truncate, update on public.month_lock_events to service_role;
grant delete, insert, references, select, trigger, truncate, update on public.month_locks to service_role;
grant select on public.notices to authenticated;
grant delete, insert, references, select, trigger, truncate, update on public.notices to service_role;
grant select on public.notification_prefs to authenticated;
grant delete, insert, references, select, trigger, truncate, update on public.notification_prefs to service_role;
grant select on public.notifications to authenticated;
grant delete, insert, references, select, trigger, truncate, update on public.notifications to service_role;
grant select on public.payments to authenticated;
grant delete, insert, references, select, trigger, truncate, update on public.payments to service_role;
grant select on public.profiles to authenticated;
grant delete, insert, references, select, trigger, truncate, update on public.profiles to service_role;
grant select on public.rice_entries to authenticated;
grant delete, insert, references, select, trigger, truncate, update on public.rice_entries to service_role;
grant select on public.rice_requirements to authenticated;
grant delete, insert, references, select, trigger, truncate, update on public.rice_requirements to service_role;
grant select on public.scheduled_notices to authenticated;
grant delete, insert, references, select, trigger, truncate, update on public.scheduled_notices to service_role;
revoke all on all tables in schema public from anon;

-- profiles: members may update only these columns (column-level grants)
grant update (avatar_url, father_name, father_phone, full_name, mother_name, mother_phone) on public.profiles to authenticated;

-- Storage: avatars bucket (private, 1 MB, JPEG only) + policies
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatars', 'avatars', false, 1048576, array['image/jpeg']) on conflict (id) do nothing;
drop policy if exists avatars_delete on storage.objects;
create policy avatars_delete on storage.objects for delete to authenticated using (((bucket_id = 'avatars'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));
drop policy if exists avatars_insert on storage.objects;
create policy avatars_insert on storage.objects for insert to authenticated with check (((bucket_id = 'avatars'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text) AND (app_role() IS NOT NULL)));
drop policy if exists avatars_read on storage.objects;
create policy avatars_read on storage.objects for select to authenticated using (((bucket_id = 'avatars'::text) AND (app_role() IS NOT NULL)));
drop policy if exists avatars_update on storage.objects;
create policy avatars_update on storage.objects for update to authenticated using (((bucket_id = 'avatars'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text))) with check (((bucket_id = 'avatars'::text) AND ((storage.foldername(name))[1] = (auth.uid())::text)));

-- app_settings defaults (configuration values from the live project)
insert into public.app_settings (key, value) values ('due_critical_minor', '0'::jsonb) on conflict (key) do nothing;
insert into public.app_settings (key, value) values ('due_notify_enabled', 'true'::jsonb) on conflict (key) do nothing;
insert into public.app_settings (key, value) values ('due_suspend_enabled', 'false'::jsonb) on conflict (key) do nothing;
insert into public.app_settings (key, value) values ('due_warning_minor', '0'::jsonb) on conflict (key) do nothing;
insert into public.app_settings (key, value) values ('headline_enabled', 'true'::jsonb) on conflict (key) do nothing;
-- headline_text: live value omitted on purpose (token-shaped string); set it from the admin app after restore.
insert into public.app_settings (key, value) values ('headline_text', '""'::jsonb) on conflict (key) do nothing;
insert into public.app_settings (key, value) values ('leaderboard_enabled', 'false'::jsonb) on conflict (key) do nothing;
insert into public.app_settings (key, value) values ('max_admins', '5'::jsonb) on conflict (key) do nothing;
insert into public.app_settings (key, value) values ('max_members', '20'::jsonb) on conflict (key) do nothing;
insert into public.app_settings (key, value) values ('mess_name', '"Smart Mess"'::jsonb) on conflict (key) do nothing;
insert into public.app_settings (key, value) values ('rice_required_grams', '0'::jsonb) on conflict (key) do nothing;
insert into public.app_settings (key, value) values ('seat_rent_daily_minor', '0'::jsonb) on conflict (key) do nothing;
