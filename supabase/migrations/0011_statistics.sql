-- LinguaLink · 0011 statistics: the numbers behind the admin Statistics page
--
-- Run once in the Supabase dashboard after 0001–0010:
-- SQL Editor → New query → paste → Run. Safe to run again.
--
-- What changes
--   * Members' lessons live in their private learning files, which Postgres
--     cannot count. learning_stats keeps two sets of numbers from each file:
--     lessons finished per language, and lessons finished per day. No words,
--     notes, partners or answers.
--   * The API writes a member's row when they finish a lesson, and adds the
--     rows of earlier members the first time an admin opens the page.
--   * admin_statistics counts members, calls and lessons per day, who is in a
--     call right now, and how far learners are in each course.
--
-- Access model
--   * As in 0001–0010, only the Express API (service-role key) reads this
--     table and calls these functions. RLS is on with no policies.
--   * Admins only ever get totals from it, never one member's numbers.

create table if not exists public.learning_stats (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  -- { "ja": 12, "ms": 3 }: different lessons finished in each course.
  lessons jsonb not null default '{}'::jsonb check (jsonb_typeof(lessons) = 'object'),
  -- { "2026-12-23": 2 }: lessons finished on each of the member's own days.
  days jsonb not null default '{}'::jsonb check (jsonb_typeof(days) = 'object'),
  updated_at timestamptz not null default now()
);

-- Both are read by date range here, and on the Overview page.
create index if not exists practice_sessions_started_idx on public.practice_sessions (started_at);
create index if not exists profiles_created_idx on public.profiles (created_at);

-- p_only_new is for catching up with an older file: a row the member's own
-- lesson has written meanwhile is newer, so it stays.
create or replace function public.learning_stats_save(
  p_user uuid,
  p_lessons jsonb,
  p_days jsonb,
  p_only_new boolean default false
)
returns void
language sql
set search_path = ''
as $$
  insert into public.learning_stats as s (user_id, lessons, days)
  values (p_user, p_lessons, p_days)
  on conflict (user_id) do update
    set lessons = excluded.lessons, days = excluded.days, updated_at = now()
    where not p_only_new;
$$;

-- Members whose learning file has not been counted yet, and how many there are.
create or replace function public.learning_stats_missing(p_limit int default 50)
returns jsonb
language sql stable
set search_path = ''
as $$
  with missing as (
    select p.id, p.created_at
    from public.profiles p
    where p.onboarding_completed_at is not null
      and not exists (select 1 from public.learning_stats s where s.user_id = p.id)
  )
  select jsonb_build_object(
    'total', (select count(*) from missing),
    'members', coalesce((
      select jsonb_agg(m.id)
      from (select id from missing order by created_at, id limit greatest(p_limit, 0)) m), '[]'::jsonb));
$$;

-- p_days days up to today, and the same number before them to compare with.
-- p_offset is the admin's time zone in minutes from UTC. p_codes are the
-- languages with a course, and p_per_unit how many lessons a unit has.
create or replace function public.admin_statistics(
  p_days int,
  p_offset int,
  p_codes text[],
  p_per_unit int
)
returns jsonb
language sql stable
set search_path = ''
as $$
  with bounds as (
    select b.today, b.today - (p_days - 1) as first_day, b.today - (2 * p_days - 1) as before_day,
           ((b.today - (2 * p_days - 1))::timestamp - make_interval(mins => p_offset)) at time zone 'UTC' as since
    from (select (now() at time zone 'UTC' + make_interval(mins => p_offset))::date as today) b
  ),
  days as (
    select b.first_day + g.n as day from bounds b, generate_series(0, p_days - 1) as g (n)
  ),
  calls as (
    select s.user_a, s.user_b,
           (s.started_at at time zone 'UTC' + make_interval(mins => p_offset))::date as day
    from public.practice_sessions s, bounds b
    where s.started_at >= b.since
  ),
  lessons as (
    select s.user_id, e.key::date as day, e.value::int as n
    from public.learning_stats s
    cross join lateral jsonb_each_text(s.days) as e (key, value), bounds b
    where e.key::date between b.before_day and b.today
  ),
  counted as (
    select 'members' as what, c.day, count(*) as n
    from (
      select (p.created_at at time zone 'UTC' + make_interval(mins => p_offset))::date as day
      from public.profiles p, bounds b
      where p.created_at >= b.since) c
    group by c.day
    union all
    select 'calls', day, count(*) from calls group by day
    union all
    select 'lessons', day, sum(n) from lessons group by day
  ),
  measures as (
    select w.what, jsonb_build_object(
      'series', (
        select jsonb_agg(coalesce(c.n, 0) order by d.day)
        from days d left join counted c on c.what = w.what and c.day = d.day),
      'previous', (
        select coalesce(sum(c.n), 0)
        from counted c, bounds b
        where c.what = w.what and c.day >= b.before_day and c.day < b.first_day)) as numbers
    from (values ('members'), ('calls'), ('lessons')) as w (what)
  ),
  active as (
    select a.user_id, bool_or(a.day >= b.first_day) as recent, bool_or(a.day < b.first_day) as earlier
    from (
      select user_a as user_id, day from calls
      union all select user_b, day from calls
      union all select user_id, day from lessons) a, bounds b
    group by a.user_id
  ),
  course as (
    select (count(*) * p_per_unit)::int as lessons from public.course_units
  ),
  learners as (
    select l.code, l.name, count(*) as n,
           sum(least(coalesce((s.lessons ->> l.code)::int, 0), c.lessons)) as finished
    from public.user_languages ul
    join public.languages l on l.id = ul.language_id
    left join public.learning_stats s on s.user_id = ul.user_id
    cross join course c
    where ul.kind = 'learning'
    group by l.code, l.name
  )
  select jsonb_build_object(
    'days', (select jsonb_agg(day order by day) from days),
    'members', (select numbers from measures where what = 'members')
      || jsonb_build_object('total', (select count(*) from public.profiles)),
    'calls', (select numbers from measures where what = 'calls')
      || jsonb_build_object(
        'live', (
          select count(distinct t.match_id) from public.match_tickets t
          where t.state = 'confirmed' and t.expires_at > now()),
        'searching', (
          select count(*) from public.match_tickets t
          where t.state = 'searching' and t.expires_at > now())),
    'lessons', (select numbers from measures where what = 'lessons'),
    'active', jsonb_build_object(
      'count', (select count(*) from active where recent),
      'previous', (select count(*) from active where earlier)),
    'languages', coalesce((
      select jsonb_agg(jsonb_build_object('name', t.name, 'learners', t.n) order by t.n desc, t.name)
      from (select * from learners order by n desc, name limit 8) t), '[]'::jsonb),
    'completion', jsonb_build_object(
      'lessons', (select lessons from course),
      'courses', coalesce((
        select jsonb_agg(jsonb_build_object('name', t.name, 'learners', t.n, 'finished', t.finished)
                         order by t.n desc, t.name)
        from learners t
        where t.code = any (p_codes)), '[]'::jsonb))
  );
$$;

-- Access -----------------------------------------------------------------------------

alter table public.learning_stats enable row level security;
revoke all on public.learning_stats from anon, authenticated;
grant select, insert, update, delete on public.learning_stats to service_role;

-- Only the API may call these (see the same block in 0004).
do $$
declare
  f text;
begin
  foreach f in array array[
    'public.learning_stats_save(uuid, jsonb, jsonb, boolean)',
    'public.learning_stats_missing(int)',
    'public.admin_statistics(int, int, text[], int)'
  ] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end;
$$;

-- Let the API see the new functions straight away.
notify pgrst, 'reload schema';
