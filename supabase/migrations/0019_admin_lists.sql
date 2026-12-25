-- LinguaLink · 0019 admin lists: sort by column, and log entries in order
--
-- Run once in the Supabase dashboard after 0001–0018:
-- SQL Editor → New query → paste → Run. Safe to run again.
--
-- How it works
--   * The lists of members, reports, suspensions and appeals come in pages of
--     20, so they are sorted here: the panel only has the rows on screen.
--   * Each list gets a second function of the same name, with p_sort and
--     p_desc. The API calls it when a column is chosen. Its parameters have no
--     defaults, so a call always fits one of the two. The first functions stay
--     as they are, and their files can still be run again.
--   * One admin action can write two log entries, for example a suspension
--     that also resolves the report. They have the same time, so their id
--     decides which came first.
--   * Only functions change; no table and no row does.
--
-- Access model
--   * As in 0001–0018, only the Express API (service-role key) calls these
--     functions.

-- Sorted lists -----------------------------------------------------------------------
--
-- "num" and "txt" hold what the chosen column is sorted by; the other one is
-- empty. Rows that are equal stay in the list's usual order, which is also what
-- an unknown column gives.

-- As in 0004: members, searched by name or email. Reads auth.users for the
-- email, so it runs with its owner's rights; only the service role may call it.
create or replace function public.admin_list_users(
  p_query text,
  p_filter text,
  p_limit int,
  p_offset int,
  p_sort text,
  p_desc boolean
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
    select m.*,
      case p_sort
        when 'status' then case when m.suspended then 1 else 0 end
        when 'reports' then (
          select count(*) from public.reports r
          where r.reported_id = m.id and r.status in ('open', 'reviewing'))
        when 'warnings' then (select count(*) from public.account_warnings w where w.user_id = m.id)
        when 'joined' then extract(epoch from m.created_at)
      end::double precision as num,
      case p_sort
        when 'name' then nullif(lower(btrim(m.display_name)), '')
        when 'role' then m.role
      end as txt
    from matched m
    where case p_filter
      when 'active' then not m.suspended
      when 'suspended' then m.suspended
      when 'admins' then m.role = 'admin'
      else true
    end
  ),
  page as (
    select f.*, row_number() over (order by
        f.num * case when p_desc then -1 else 1 end,
        case when not p_desc then f.txt end,
        case when p_desc then f.txt end desc nulls last,
        f.created_at desc,
        f.id) as rn
    from filtered f
    order by rn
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
      ) order by g.rn)
      from page g), '[]'::jsonb)
  );
$$;

-- As in 0004: "open" lists open and in-review reports, most urgent first, then
-- oldest first. Reasons are sorted by the names the panel shows.
create or replace function public.admin_list_reports(
  p_status text,
  p_priority text,
  p_limit int,
  p_offset int,
  p_sort text,
  p_desc boolean
)
returns jsonb
language sql stable
set search_path = ''
as $$
  with filtered as (
    select r.*,
      case p_sort
        when 'priority' then case r.priority when 'low' then 1 when 'medium' then 2 else 3 end
        when 'received' then extract(epoch from r.created_at)
        when 'status' then case r.status when 'open' then 1 when 'reviewing' then 2 when 'resolved' then 3 else 4 end
      end::double precision as num,
      case when p_sort = 'reason' then case r.reason when 'promotion' then 'off-topic promotion' else r.reason end end as txt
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
        f.num * case when p_desc then -1 else 1 end,
        case when not p_desc then f.txt end,
        case when p_desc then f.txt end desc nulls last,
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

-- As in 0004: suspensions, newest first. One without an end comes after all
-- the others when it is sorted by its end.
create or replace function public.admin_list_sanctions(
  p_filter text,
  p_limit int,
  p_offset int,
  p_sort text,
  p_desc boolean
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
    select t.*,
      case p_sort
        when 'duration' then case t.duration when '24h' then 1 when '7d' then 7 when '30d' then 30 else 999 end
        when 'suspended' then extract(epoch from t.created_at)
        when 'ends' then extract(epoch from coalesce(t.lifted_at, t.ends_at, 'infinity'))
        when 'status' then case t.state when 'active' then 1 when 'expired' then 2 else 3 end
      end::double precision as num,
      case p_sort
        when 'name' then (select nullif(lower(btrim(u.display_name)), '') from public.profiles u where u.id = t.user_id)
        when 'reason' then case t.reason when 'promotion' then 'off-topic promotion' else t.reason end
      end as txt
    from tagged t
    where case p_filter
      when 'temporary' then t.state = 'active' and t.ends_at is not null
      when 'permanent' then t.state = 'active' and t.ends_at is null
      when 'ended' then t.state <> 'active'
      else true
    end
  ),
  page as (
    select f.*, row_number() over (order by
        f.num * case when p_desc then -1 else 1 end,
        case when not p_desc then f.txt end,
        case when p_desc then f.txt end desc nulls last,
        f.created_at desc,
        f.id) as rn
    from filtered f
    order by rn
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
      ) order by g.rn)
      from page g
      left join public.profiles u on u.id = g.user_id
      left join public.profiles a on a.id = g.created_by), '[]'::jsonb)
  );
$$;

-- As in 0010: waiting appeals oldest first, the others newest first.
create or replace function public.admin_list_appeals(
  p_filter text,
  p_limit int,
  p_offset int,
  p_sort text,
  p_desc boolean
)
returns jsonb
language sql stable
set search_path = ''
as $$
  with tagged as (
    select a.*, s.reason, s.duration, s.created_at as suspended_at, s.ends_at,
           public.appeal_state(a.status, s.ends_at, s.lifted_at) as state
    from public.suspension_appeals a
    join public.account_sanctions s on s.id = a.sanction_id
  ),
  filtered as (
    select t.*,
      case p_sort
        when 'duration' then case t.duration when '24h' then 1 when '7d' then 7 when '30d' then 30 else 999 end
        when 'suspended' then extract(epoch from t.suspended_at)
        when 'sent' then extract(epoch from t.created_at)
        when 'earlier' then (
          select count(*) from public.account_sanctions x
          where x.user_id = t.user_id and x.created_at < t.suspended_at)
        when 'status' then case t.state when 'pending' then 1 when 'approved' then 2 when 'rejected' then 3 else 4 end
      end::double precision as num,
      case p_sort
        when 'name' then (select nullif(lower(btrim(u.display_name)), '') from public.profiles u where u.id = t.user_id)
        when 'reason' then case t.reason when 'promotion' then 'off-topic promotion' else t.reason end
      end as txt
    from tagged t
    where p_filter = 'all' or t.state = p_filter
  ),
  page as (
    select f.*, row_number() over (order by
        f.num * case when p_desc then -1 else 1 end,
        case when not p_desc then f.txt end,
        case when p_desc then f.txt end desc nulls last,
        case when p_filter = 'pending' then f.created_at end asc,
        coalesce(f.reviewed_at, f.created_at) desc,
        f.id) as rn
    from filtered f
    order by rn
    limit least(greatest(p_limit, 1), 100) offset greatest(p_offset, 0)
  )
  select jsonb_build_object(
    'total', (select count(*) from filtered),
    'counts', (
      select jsonb_build_object(
        'pending', count(*) filter (where state = 'pending'),
        'approved', count(*) filter (where state = 'approved'),
        'rejected', count(*) filter (where state = 'rejected'))
      from tagged),
    'appeals', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', g.id,
        'user', jsonb_build_object('id', u.id, 'displayName', u.display_name, 'avatarPath', u.avatar_path),
        'reason', g.reason,
        'duration', g.duration,
        'suspendedAt', g.suspended_at,
        'endsAt', g.ends_at,
        'sentAt', g.created_at,
        'reviewedAt', g.reviewed_at,
        'state', g.state,
        'earlier', (
          select count(*) from public.account_sanctions x
          where x.user_id = g.user_id and x.created_at < g.suspended_at)
      ) order by g.rn)
      from page g
      left join public.profiles u on u.id = g.user_id), '[]'::jsonb)
  );
$$;

-- Log entries in order ----------------------------------------------------------------

-- As in 0004: numbers and lists for the Overview page.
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
      select jsonb_agg(t.entry order by t.created_at desc, t.id desc)
      from (
        select l.created_at, l.id, jsonb_build_object(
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
        order by l.created_at desc, l.id desc
        limit 6) t), '[]'::jsonb)
  );
$$;

-- As in 0004: one report with the call it names and what admins have done about it.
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
        order by l.created_at, l.id)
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

-- As in 0005: one mission or deck with its history.
create or replace function public.admin_get_mission(p_id text)
returns jsonb
language sql stable
set search_path = ''
as $$
  select jsonb_build_object(
    'id', m.id,
    'kind', m.kind,
    'title', m.title,
    'level', m.level,
    'minutes', m.minutes,
    'objectives', to_jsonb(m.objectives),
    'questions', to_jsonb(m.questions),
    'vocabulary', m.vocabulary,
    'status', m.status,
    'publishedAt', m.published_at,
    'canDelete', m.first_published_at is null,
    'createdAt', m.created_at,
    'updatedAt', m.updated_at,
    'updatedBy', u.display_name,
    'history', coalesce((
      select jsonb_agg(jsonb_build_object(
        'at', l.created_at, 'action', l.action, 'admin', a.display_name)
        order by l.created_at desc, l.id desc)
      from public.admin_audit_log l
      left join public.profiles a on a.id = l.admin_id
      where l.action like 'mission\_%' and l.details ->> 'missionId' = m.id), '[]'::jsonb)
  )
  from public.missions m
  left join public.profiles u on u.id = m.updated_by
  where m.id = p_id;
$$;

-- Access -----------------------------------------------------------------------------

-- Only the API may call these (see the same block in 0004).
do $$
declare
  f text;
begin
  foreach f in array array[
    'public.admin_list_users(text, text, int, int, text, boolean)',
    'public.admin_list_reports(text, text, int, int, text, boolean)',
    'public.admin_list_sanctions(text, int, int, text, boolean)',
    'public.admin_list_appeals(text, int, int, text, boolean)',
    'public.admin_overview()',
    'public.admin_get_report(uuid)',
    'public.admin_get_mission(text)'
  ] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end;
$$;

-- Let the API see the new functions straight away.
notify pgrst, 'reload schema';
