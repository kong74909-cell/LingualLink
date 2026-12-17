-- LinguaLink · 0004 admin panel: timed suspensions and the audit log
--
-- Run once in the Supabase dashboard after 0001–0003:
-- SQL Editor → New query → paste → Run. Safe to run again.
--
-- Access model
--   * As in 0001–0003, only the Express API (service-role key) reads these
--     tables and calls these functions. RLS is on with no policies, and the
--     functions cannot be called with the public key.
--   * The API serves /admin only to accounts whose profiles.role is 'admin'.
--     Make an account an admin in the SQL editor (README, "Admin panel").
--   * Admins see account details, reports and call metadata (who, when and
--     which languages). Chat, audio and video are never stored, so no admin
--     can read or replay a private conversation.
--   * Every admin action writes to admin_audit_log in the same transaction.
--     The API key can add to the log but cannot change or delete it.

-- Timed suspensions ----------------------------------------------------------

alter table public.profiles
  add column if not exists suspended_until timestamptz;

comment on column public.profiles.suspended_until is
  'While status is suspended: when the suspension ends, or null if permanent.';

create table if not exists public.account_sanctions (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null references public.profiles (id) on delete cascade,
  reason text not null check (reason in (
    'harassment', 'unwanted_messages', 'inappropriate', 'spam',
    'promotion', 'underage', 'other'
  )),
  duration text not null check (duration in ('24h', '7d', '30d', 'permanent')),
  note text check (char_length(note) <= 1000),
  report_id uuid references public.reports (id) on delete set null,
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  ends_at timestamptz,
  lifted_at timestamptz,
  lifted_by uuid references public.profiles (id) on delete set null,
  check ((duration = 'permanent') = (ends_at is null))
);

create index if not exists account_sanctions_user_idx
  on public.account_sanctions (user_id, created_at desc);
create index if not exists account_sanctions_created_idx
  on public.account_sanctions (created_at desc);
create index if not exists account_sanctions_report_idx on public.account_sanctions (report_id);
create index if not exists account_sanctions_created_by_idx on public.account_sanctions (created_by);
create index if not exists account_sanctions_lifted_by_idx on public.account_sanctions (lifted_by);

-- Audit log --------------------------------------------------------------------

create table if not exists public.admin_audit_log (
  id bigint generated always as identity primary key,
  admin_id uuid references public.profiles (id) on delete set null,
  action text not null check (action in (
    'suspend', 'lift_suspension',
    'report_reviewing', 'report_resolved', 'report_dismissed', 'report_reopened'
  )),
  target_user_id uuid references public.profiles (id) on delete set null,
  report_id uuid references public.reports (id) on delete set null,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

create index if not exists admin_audit_log_created_idx on public.admin_audit_log (created_at desc);
create index if not exists admin_audit_log_admin_idx on public.admin_audit_log (admin_id);
create index if not exists admin_audit_log_target_idx on public.admin_audit_log (target_user_id);
create index if not exists admin_audit_log_report_idx on public.admin_audit_log (report_id);

-- Access -----------------------------------------------------------------------

alter table public.account_sanctions enable row level security;
alter table public.admin_audit_log enable row level security;

revoke all on public.account_sanctions, public.admin_audit_log from anon, authenticated;
grant select, insert, update, delete on public.account_sanctions to service_role;
-- Append only: the server can add entries but never edit or remove them.
revoke update, delete, truncate on public.admin_audit_log from service_role;
grant select, insert on public.admin_audit_log to service_role;

-- Read functions -----------------------------------------------------------------

-- Numbers and lists for the Overview page.
create or replace function public.admin_overview()
returns jsonb
language sql stable
set search_path = ''
as $$
  select jsonb_build_object(
    'users', (
      select jsonb_build_object(
        'total', count(*),
        'newThisWeek', count(*) filter (where created_at >= now() - interval '7 days'),
        'newLastWeek', count(*) filter (
          where created_at >= now() - interval '14 days' and created_at < now() - interval '7 days'))
      from public.profiles),
    'active', (
      select jsonb_build_object(
        'today', count(distinct v.u) filter (where s.started_at >= now() - interval '1 day'),
        'yesterday', count(distinct v.u) filter (where s.started_at < now() - interval '1 day'))
      from public.practice_sessions s
      cross join lateral (values (s.user_a), (s.user_b)) as v (u)
      where s.started_at >= now() - interval '2 days'),
    'reports', (
      select jsonb_build_object(
        'open', count(*) filter (where status in ('open', 'reviewing')),
        'urgent', count(*) filter (where status in ('open', 'reviewing') and priority = 'high'),
        'thisWeek', count(*) filter (where created_at >= now() - interval '7 days'),
        'lastWeek', count(*) filter (
          where created_at >= now() - interval '14 days' and created_at < now() - interval '7 days'))
      from public.reports),
    'suspended', (
      select jsonb_build_object(
        'now', (
          select count(*) from public.profiles
          where status = 'suspended' and (suspended_until is null or suspended_until > now())),
        'thisWeek', count(*) filter (where created_at >= now() - interval '7 days'),
        'lastWeek', count(*) filter (
          where created_at >= now() - interval '14 days' and created_at < now() - interval '7 days'))
      from public.account_sanctions),
    'sessionsThisWeek', (
      select count(*) from public.practice_sessions
      where started_at >= now() - interval '7 days'),
    'pairs', coalesce((
      select jsonb_agg(jsonb_build_object('pair', t.pair, 'count', t.n) order by t.n desc, t.pair)
      from (
        -- Sort each call's languages so "Malay ↔ English" and "English ↔ Malay" count together.
        select c.pair, count(*) as n
        from (
          select array_to_string(array(select x from unnest(s.languages) as l (x) order by x), ' ↔ ') as pair
          from public.practice_sessions s
          where s.started_at >= now() - interval '7 days') c
        group by c.pair
        order by n desc, c.pair
        limit 5) t), '[]'::jsonb),
    'categories', coalesce((
      select jsonb_agg(jsonb_build_object('reason', t.reason, 'count', t.n) order by t.n desc, t.reason)
      from (
        select reason, count(*) as n
        from public.reports
        where created_at >= now() - interval '7 days'
        group by reason) t), '[]'::jsonb),
    'activity', coalesce((
      select jsonb_agg(t.entry order by t.created_at desc)
      from (
        select l.created_at, jsonb_build_object(
          'id', l.id,
          'at', l.created_at,
          'action', l.action,
          'admin', a.display_name,
          'targetId', l.target_user_id,
          'target', u.display_name,
          'reportId', l.report_id,
          'details', l.details) as entry
        from public.admin_audit_log l
        left join public.profiles a on a.id = l.admin_id
        left join public.profiles u on u.id = l.target_user_id
        order by l.created_at desc
        limit 6) t), '[]'::jsonb)
  );
$$;

-- Users, searched by name or email. Reads auth.users for the email, so it runs
-- with its owner's rights; only the service role may call it.
create or replace function public.admin_list_users(
  p_query text default '',
  p_filter text default 'all',
  p_limit int default 20,
  p_offset int default 0
)
returns jsonb
language sql stable security definer
set search_path = ''
as $$
  with matched as (
    select p.id, p.display_name, p.country, p.avatar_path, p.role, p.created_at,
           p.onboarding_completed_at, p.suspended_until, u.email,
           (p.status = 'suspended' and (p.suspended_until is null or p.suspended_until > now())) as suspended
    from public.profiles p
    left join auth.users u on u.id = p.id
    where coalesce(btrim(p_query), '') = ''
       or p.display_name ilike '%' || replace(replace(replace(btrim(p_query), '\', '\\'), '%', '\%'), '_', '\_') || '%'
       or u.email ilike '%' || replace(replace(replace(btrim(p_query), '\', '\\'), '%', '\%'), '_', '\_') || '%'
  ),
  filtered as (
    select * from matched m
    where case p_filter
      when 'active' then not m.suspended
      when 'suspended' then m.suspended
      when 'admins' then m.role = 'admin'
      else true
    end
  ),
  page as (
    select f.*
    from filtered f
    order by f.created_at desc, f.id
    limit least(greatest(p_limit, 1), 100) offset greatest(p_offset, 0)
  )
  select jsonb_build_object(
    'total', (select count(*) from filtered),
    'users', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', g.id,
        'displayName', g.display_name,
        'email', g.email,
        'country', g.country,
        'avatarPath', g.avatar_path,
        'role', g.role,
        'status', case when g.suspended then 'suspended' else 'active' end,
        'suspendedUntil', case when g.suspended then g.suspended_until end,
        'onboarded', g.onboarding_completed_at is not null,
        'joinedAt', g.created_at,
        'learning', coalesce((
          select jsonb_agg(l.name order by l.name)
          from public.user_languages ul
          join public.languages l on l.id = ul.language_id
          where ul.user_id = g.id and ul.kind = 'learning'), '[]'::jsonb),
        'openReports', (
          select count(*) from public.reports r
          where r.reported_id = g.id and r.status in ('open', 'reviewing'))
      ) order by g.created_at desc, g.id)
      from page g), '[]'::jsonb)
  );
$$;

-- One account with its moderation history.
create or replace function public.admin_get_user(p_user uuid)
returns jsonb
language sql stable security definer
set search_path = ''
as $$
  select jsonb_build_object(
    'id', p.id,
    'displayName', p.display_name,
    'email', u.email,
    'country', p.country,
    'bio', p.bio,
    'avatarPath', p.avatar_path,
    'age', extract(year from age(p.date_of_birth))::int,
    'role', p.role,
    'status', case when p.status = 'suspended' and (p.suspended_until is null or p.suspended_until > now())
                   then 'suspended' else 'active' end,
    'suspendedUntil', case when p.status = 'suspended' and (p.suspended_until is null or p.suspended_until > now())
                           then p.suspended_until end,
    'onboarded', p.onboarding_completed_at is not null,
    'joinedAt', p.created_at,
    'lastSignInAt', u.last_sign_in_at,
    'speaks', coalesce((
      select jsonb_agg(jsonb_build_object('name', l.name, 'level', ul.level_code) order by l.name)
      from public.user_languages ul join public.languages l on l.id = ul.language_id
      where ul.user_id = p.id and ul.kind = 'speaks'), '[]'::jsonb),
    'learning', coalesce((
      select jsonb_agg(jsonb_build_object('name', l.name, 'level', ul.level_code) order by l.name)
      from public.user_languages ul join public.languages l on l.id = ul.language_id
      where ul.user_id = p.id and ul.kind = 'learning'), '[]'::jsonb),
    'stats', jsonb_build_object(
      'sessions', (select count(*) from public.practice_sessions s where s.user_a = p.id or s.user_b = p.id),
      'reportsAgainst', (select count(*) from public.reports r where r.reported_id = p.id),
      'reportsMade', (select count(*) from public.reports r where r.reporter_id = p.id),
      'blockedBy', (select count(*) from public.user_blocks b where b.blocked_id = p.id)),
    'sanctions', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', s.id,
        'reason', s.reason,
        'duration', s.duration,
        'note', s.note,
        'reportId', s.report_id,
        'createdAt', s.created_at,
        'endsAt', s.ends_at,
        'liftedAt', s.lifted_at,
        'by', a.display_name,
        'state', case when s.lifted_at is not null then 'lifted'
                      when s.ends_at is not null and s.ends_at <= now() then 'expired'
                      else 'active' end
      ) order by s.created_at desc)
      from public.account_sanctions s
      left join public.profiles a on a.id = s.created_by
      where s.user_id = p.id), '[]'::jsonb),
    'reports', coalesce((
      select jsonb_agg(t.entry order by t.created_at desc)
      from (
        select r.created_at, jsonb_build_object(
          'id', r.id, 'reason', r.reason, 'priority', r.priority, 'status', r.status,
          'createdAt', r.created_at, 'reporter', rp.display_name) as entry
        from public.reports r
        left join public.profiles rp on rp.id = r.reporter_id
        where r.reported_id = p.id
        order by r.created_at desc
        limit 10) t), '[]'::jsonb)
  )
  from public.profiles p
  left join auth.users u on u.id = p.id
  where p.id = p_user;
$$;

-- Reports for the review queue. "open" lists open and in-review reports,
-- most urgent first, then oldest first.
create or replace function public.admin_list_reports(
  p_status text default 'open',
  p_priority text default null,
  p_limit int default 20,
  p_offset int default 0
)
returns jsonb
language sql stable
set search_path = ''
as $$
  with filtered as (
    select r.*
    from public.reports r
    where case p_status
        when 'open' then r.status in ('open', 'reviewing')
        when 'resolved' then r.status = 'resolved'
        when 'dismissed' then r.status = 'dismissed'
        else true
      end
      and (coalesce(p_priority, '') = '' or r.priority = p_priority)
  ),
  page as (
    select f.*, row_number() over (order by
        case when p_status = 'open'
             then case f.priority when 'high' then 0 when 'medium' then 1 else 2 end end,
        case when p_status = 'open' then f.created_at end asc,
        case when p_status in ('resolved', 'dismissed') then f.reviewed_at end desc nulls last,
        f.created_at desc,
        f.id) as rn
    from filtered f
    order by rn
    limit least(greatest(p_limit, 1), 100) offset greatest(p_offset, 0)
  )
  select jsonb_build_object(
    'total', (select count(*) from filtered),
    'counts', (
      select jsonb_build_object(
        'open', count(*) filter (where status in ('open', 'reviewing')),
        'urgent', count(*) filter (where status in ('open', 'reviewing') and priority = 'high'),
        'resolved', count(*) filter (where status = 'resolved'),
        'dismissed', count(*) filter (where status = 'dismissed'))
      from public.reports),
    'reports', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', g.id,
        'reason', g.reason,
        'details', g.details,
        'priority', g.priority,
        'status', g.status,
        'createdAt', g.created_at,
        'reviewedAt', g.reviewed_at,
        'reviewer', rv.display_name,
        'resolutionNote', g.resolution_note,
        'sessionId', g.session_id,
        'reporter', jsonb_build_object('id', rp.id, 'displayName', rp.display_name, 'avatarPath', rp.avatar_path),
        'reported', jsonb_build_object('id', rd.id, 'displayName', rd.display_name, 'avatarPath', rd.avatar_path)
      ) order by g.rn)
      from page g
      left join public.profiles rp on rp.id = g.reporter_id
      left join public.profiles rd on rd.id = g.reported_id
      left join public.profiles rv on rv.id = g.reviewed_by), '[]'::jsonb)
  );
$$;

-- One report with the call it names and what admins have done about it.
create or replace function public.admin_get_report(p_report uuid)
returns jsonb
language sql stable
set search_path = ''
as $$
  select jsonb_build_object(
    'id', r.id,
    'reason', r.reason,
    'details', r.details,
    'priority', r.priority,
    'status', r.status,
    'createdAt', r.created_at,
    'reviewedAt', r.reviewed_at,
    'reviewer', rv.display_name,
    'resolutionNote', r.resolution_note,
    'reporter', jsonb_build_object(
      'id', rp.id, 'displayName', rp.display_name, 'avatarPath', rp.avatar_path, 'country', rp.country,
      'reportsMade', (select count(*) from public.reports x where x.reporter_id = rp.id),
      'blockedReported', exists (
        select 1 from public.user_blocks b where b.blocker_id = rp.id and b.blocked_id = rd.id)),
    'reported', jsonb_build_object(
      'id', rd.id, 'displayName', rd.display_name, 'avatarPath', rd.avatar_path, 'country', rd.country,
      'role', rd.role,
      'status', case when rd.status = 'suspended' and (rd.suspended_until is null or rd.suspended_until > now())
                     then 'suspended' else 'active' end,
      'suspendedUntil', case when rd.status = 'suspended' and (rd.suspended_until is null or rd.suspended_until > now())
                             then rd.suspended_until end,
      'reportsAgainst', (select count(*) from public.reports x where x.reported_id = rd.id),
      'sanctions', (select count(*) from public.account_sanctions s where s.user_id = rd.id),
      'blockedBy', (select count(*) from public.user_blocks b where b.blocked_id = rd.id)),
    'session', (
      select jsonb_build_object(
        'id', s.id, 'startedAt', s.started_at, 'endedAt', s.ended_at,
        'exchangeType', s.exchange_type, 'languages', to_jsonb(s.languages), 'lesson', s.lesson)
      from public.practice_sessions s where s.id = r.session_id),
    'otherReports', coalesce((
      select jsonb_agg(t.entry order by t.created_at desc)
      from (
        select x.created_at, jsonb_build_object(
          'id', x.id, 'reason', x.reason, 'status', x.status, 'createdAt', x.created_at) as entry
        from public.reports x
        where x.reported_id = r.reported_id and x.id <> r.id
        order by x.created_at desc
        limit 5) t), '[]'::jsonb),
    'history', coalesce((
      select jsonb_agg(jsonb_build_object(
        'at', l.created_at, 'action', l.action, 'admin', a.display_name, 'details', l.details)
        order by l.created_at)
      from public.admin_audit_log l
      left join public.profiles a on a.id = l.admin_id
      where l.report_id = r.id), '[]'::jsonb)
  )
  from public.reports r
  left join public.profiles rp on rp.id = r.reporter_id
  left join public.profiles rd on rd.id = r.reported_id
  left join public.profiles rv on rv.id = r.reviewed_by
  where r.id = p_report;
$$;

-- Suspensions, newest first. Filters follow the "Blocked Users" design.
create or replace function public.admin_list_sanctions(
  p_filter text default 'all',
  p_limit int default 20,
  p_offset int default 0
)
returns jsonb
language sql stable
set search_path = ''
as $$
  with tagged as (
    select s.*,
           case when s.lifted_at is not null then 'lifted'
                when s.ends_at is not null and s.ends_at <= now() then 'expired'
                else 'active' end as state
    from public.account_sanctions s
  ),
  filtered as (
    select * from tagged t
    where case p_filter
      when 'temporary' then t.state = 'active' and t.ends_at is not null
      when 'permanent' then t.state = 'active' and t.ends_at is null
      when 'ended' then t.state <> 'active'
      else true
    end
  ),
  page as (
    select * from filtered
    order by created_at desc, id
    limit least(greatest(p_limit, 1), 100) offset greatest(p_offset, 0)
  )
  select jsonb_build_object(
    'total', (select count(*) from filtered),
    'sanctions', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', g.id,
        'user', jsonb_build_object('id', u.id, 'displayName', u.display_name, 'avatarPath', u.avatar_path),
        'reason', g.reason,
        'duration', g.duration,
        'note', g.note,
        'reportId', g.report_id,
        'createdAt', g.created_at,
        'endsAt', g.ends_at,
        'liftedAt', g.lifted_at,
        'by', a.display_name,
        'state', g.state
      ) order by g.created_at desc, g.id)
      from page g
      left join public.profiles u on u.id = g.user_id
      left join public.profiles a on a.id = g.created_by), '[]'::jsonb)
  );
$$;

-- Write functions ------------------------------------------------------------------
-- Each runs as one transaction and records itself in the audit log. The API
-- checks that p_admin is a signed-in admin before calling them.

create or replace function public.admin_suspend(
  p_admin uuid,
  p_user uuid,
  p_reason text,
  p_duration text,
  p_note text default null,
  p_report uuid default null
)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_role text;
  v_ends timestamptz;
  v_note text := nullif(btrim(p_note), '');
  v_id uuid;
begin
  if p_duration not in ('24h', '7d', '30d', 'permanent') then
    raise exception 'invalid_duration';
  end if;
  if p_admin = p_user then
    raise exception 'cannot_suspend_self';
  end if;

  select role into v_role from public.profiles where id = p_user for update;
  if not found then
    raise exception 'user_not_found';
  end if;
  if v_role = 'admin' then
    raise exception 'cannot_suspend_admin';
  end if;
  if p_report is not null and not exists (
    select 1 from public.reports where id = p_report and reported_id = p_user
  ) then
    raise exception 'report_not_found';
  end if;

  v_ends := case p_duration
    when '24h' then now() + interval '24 hours'
    when '7d' then now() + interval '7 days'
    when '30d' then now() + interval '30 days'
  end;

  -- A new suspension replaces one that is still running.
  update public.account_sanctions
     set lifted_at = now(), lifted_by = p_admin
   where user_id = p_user and lifted_at is null and (ends_at is null or ends_at > now());

  insert into public.account_sanctions (user_id, reason, duration, note, report_id, created_by, ends_at)
  values (p_user, p_reason, p_duration, v_note, p_report, p_admin, v_ends)
  returning id into v_id;

  update public.profiles set status = 'suspended', suspended_until = v_ends where id = p_user;

  insert into public.admin_audit_log (admin_id, action, target_user_id, report_id, details)
  values (p_admin, 'suspend', p_user, p_report,
          jsonb_build_object('reason', p_reason, 'duration', p_duration, 'endsAt', v_ends));

  -- Suspending from a report settles that report.
  if p_report is not null then
    update public.reports
       set status = 'resolved', reviewed_by = p_admin, reviewed_at = now(),
           resolution_note = coalesce(v_note, 'Account suspended.')
     where id = p_report and status in ('open', 'reviewing');
    if found then
      insert into public.admin_audit_log (admin_id, action, target_user_id, report_id, details)
      values (p_admin, 'report_resolved', p_user, p_report, jsonb_build_object('suspended', true));
    end if;
  end if;

  return jsonb_build_object('id', v_id, 'endsAt', v_ends);
end;
$$;

create or replace function public.admin_lift_suspension(
  p_admin uuid,
  p_user uuid,
  p_note text default null
)
returns void
language plpgsql
set search_path = ''
as $$
declare
  v_status text;
  v_until timestamptz;
begin
  select status, suspended_until into v_status, v_until
    from public.profiles where id = p_user for update;
  if not found then
    raise exception 'user_not_found';
  end if;
  if v_status <> 'suspended' or (v_until is not null and v_until <= now()) then
    raise exception 'not_suspended';
  end if;

  update public.account_sanctions
     set lifted_at = now(), lifted_by = p_admin
   where user_id = p_user and lifted_at is null and (ends_at is null or ends_at > now());

  update public.profiles set status = 'active', suspended_until = null where id = p_user;

  insert into public.admin_audit_log (admin_id, action, target_user_id, details)
  values (p_admin, 'lift_suspension', p_user,
          jsonb_strip_nulls(jsonb_build_object('note', nullif(btrim(p_note), ''))));
end;
$$;

create or replace function public.admin_set_report_status(
  p_admin uuid,
  p_report uuid,
  p_status text,
  p_note text default null
)
returns void
language plpgsql
set search_path = ''
as $$
declare
  v_from text;
  v_reported uuid;
  v_note text := nullif(btrim(p_note), '');
begin
  if p_status not in ('open', 'reviewing', 'resolved', 'dismissed') then
    raise exception 'invalid_status';
  end if;

  select status, reported_id into v_from, v_reported
    from public.reports where id = p_report for update;
  if not found then
    raise exception 'report_not_found';
  end if;
  if v_from = p_status then
    return;
  end if;

  update public.reports
     set status = p_status,
         reviewed_by = case when p_status = 'open' then null else p_admin end,
         reviewed_at = case when p_status = 'open' then null else now() end,
         resolution_note = case when p_status in ('resolved', 'dismissed') then v_note end
   where id = p_report;

  insert into public.admin_audit_log (admin_id, action, target_user_id, report_id, details)
  values (p_admin,
          case p_status when 'open' then 'report_reopened' else 'report_' || p_status end,
          v_reported, p_report,
          jsonb_strip_nulls(jsonb_build_object('from', v_from, 'note', v_note)));
end;
$$;

-- Only the API may call these. Postgres lets everyone run new functions by
-- default, and Supabase also grants them to anon and authenticated.
do $$
declare
  f text;
begin
  foreach f in array array[
    'public.admin_overview()',
    'public.admin_list_users(text, text, int, int)',
    'public.admin_get_user(uuid)',
    'public.admin_list_reports(text, text, int, int)',
    'public.admin_get_report(uuid)',
    'public.admin_list_sanctions(text, int, int)',
    'public.admin_suspend(uuid, uuid, text, text, text, uuid)',
    'public.admin_lift_suspension(uuid, uuid, text)',
    'public.admin_set_report_status(uuid, uuid, text, text)'
  ] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end;
$$;
