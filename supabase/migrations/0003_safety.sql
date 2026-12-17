-- LinguaLink · 0003 practice sessions, blocking and reports
--
-- Run once in the Supabase dashboard: SQL Editor → New query → paste → Run.
-- Safe to run again: it only creates what is missing.
--
-- Access model (same as 0001)
--   * Only the Express API reads and writes these tables, with the
--     service-role key. Row Level Security is on and there are no policies,
--     so the public (anon) key and signed-in app users cannot read them.
--   * No chat messages, audio or video are stored anywhere. A practice
--     session records only who talked, when, and the language plan, so a
--     report can point at a real call and an admin can review it without
--     access to the private conversation.

-- One row per confirmed match -------------------------------------------------

create table if not exists public.practice_sessions (
  id uuid primary key,
  user_a uuid not null references public.profiles (id) on delete cascade,
  user_b uuid not null references public.profiles (id) on delete cascade,
  exchange_type text not null check (exchange_type in ('mutual', 'one_way', 'fellow')),
  languages text[] not null default '{}',
  lesson text,
  started_at timestamptz not null default now(),
  ended_at timestamptz,
  check (user_a <> user_b)
);

create index if not exists practice_sessions_user_a_idx
  on public.practice_sessions (user_a, started_at desc);
create index if not exists practice_sessions_user_b_idx
  on public.practice_sessions (user_b, started_at desc);

-- A person someone never wants to be matched with again ---------------------
-- Blocking works both ways in matching: neither person sees the other.

create table if not exists public.user_blocks (
  blocker_id uuid not null references public.profiles (id) on delete cascade,
  blocked_id uuid not null references public.profiles (id) on delete cascade,
  -- Given to the app instead of the blocked person's account id.
  id uuid not null default gen_random_uuid() unique,
  session_id uuid references public.practice_sessions (id) on delete set null,
  created_at timestamptz not null default now(),
  primary key (blocker_id, blocked_id),
  check (blocker_id <> blocked_id)
);

create index if not exists user_blocks_blocked_idx on public.user_blocks (blocked_id);
create index if not exists user_blocks_session_idx on public.user_blocks (session_id);

-- Reports for the admin team -------------------------------------------------
-- Reasons and statuses follow the admin "Feedback & Reports" design.

create table if not exists public.reports (
  id uuid primary key default gen_random_uuid(),
  reporter_id uuid not null references public.profiles (id) on delete cascade,
  reported_id uuid not null references public.profiles (id) on delete cascade,
  session_id uuid references public.practice_sessions (id) on delete set null,
  reason text not null check (reason in (
    'harassment', 'unwanted_messages', 'inappropriate', 'spam',
    'promotion', 'underage', 'other'
  )),
  details text check (char_length(details) <= 1000),
  priority text not null default 'medium' check (priority in ('high', 'medium', 'low')),
  status text not null default 'open' check (status in ('open', 'reviewing', 'resolved', 'dismissed')),
  reviewed_by uuid references public.profiles (id) on delete set null,
  reviewed_at timestamptz,
  resolution_note text check (char_length(resolution_note) <= 1000),
  created_at timestamptz not null default now(),
  check (reporter_id <> reported_id),
  -- One report per person per call.
  unique (reporter_id, session_id)
);

create index if not exists reports_reported_idx on public.reports (reported_id);
create index if not exists reports_session_idx on public.reports (session_id);
create index if not exists reports_reviewed_by_idx on public.reports (reviewed_by);
-- The admin queue lists unfinished reports, newest first.
create index if not exists reports_queue_idx
  on public.reports (priority, created_at desc)
  where status in ('open', 'reviewing');

-- Access ---------------------------------------------------------------------

alter table public.practice_sessions enable row level security;
alter table public.user_blocks enable row level security;
alter table public.reports enable row level security;

grant select, insert, update, delete
  on public.practice_sessions, public.user_blocks, public.reports
  to service_role;

revoke all
  on public.practice_sessions, public.user_blocks, public.reports
  from anon, authenticated;
