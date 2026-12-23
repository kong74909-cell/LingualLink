-- LinguaLink · 0010 appeals: a suspended member asks for a second look
--
-- Run once in the Supabase dashboard after 0001–0009:
-- SQL Editor → New query → paste → Run. Safe to run again.
--
-- How it works
--   * A suspended member sees why and until when, and can appeal each
--     suspension once. A new suspension can be appealed again.
--   * An admin approves the appeal, which lifts the suspension in the same
--     transaction, or rejects it with an optional reply to the member.
--   * An appeal still waiting when its suspension ends, is lifted or is
--     replaced needs no decision any more: it reads as "closed".
--
-- Access model
--   * As in 0001–0009, only the Express API (service-role key) reads this
--     table and calls these functions. RLS is on with no policies.
--   * Members never see the internal note, the report or who suspended them.
--   * Every decision writes to admin_audit_log in the same transaction.

create table if not exists public.suspension_appeals (
  id uuid primary key default gen_random_uuid(),
  sanction_id uuid not null unique references public.account_sanctions (id) on delete cascade,
  user_id uuid not null references public.profiles (id) on delete cascade,
  message text not null check (char_length(btrim(message)) between 1 and 1000),
  status text not null default 'pending' check (status in ('pending', 'approved', 'rejected')),
  reply text check (char_length(reply) <= 1000),
  reviewed_by uuid references public.profiles (id) on delete set null,
  reviewed_at timestamptz,
  created_at timestamptz not null default now(),
  check ((status = 'pending') = (reviewed_at is null))
);

comment on column public.suspension_appeals.reply is
  'What the admin tells the member. Not an internal note.';

create index if not exists suspension_appeals_user_idx on public.suspension_appeals (user_id);
create index if not exists suspension_appeals_reviewed_by_idx on public.suspension_appeals (reviewed_by);
create index if not exists suspension_appeals_created_idx on public.suspension_appeals (created_at desc);
-- The review queue only ever reads appeals nobody has decided.
create index if not exists suspension_appeals_pending_idx
  on public.suspension_appeals (created_at) where status = 'pending';

-- Audit log: appeal decisions --------------------------------------------------

alter table public.admin_audit_log drop constraint if exists admin_audit_log_action_check;
alter table public.admin_audit_log add constraint admin_audit_log_action_check check (action in (
  'suspend', 'lift_suspension',
  'report_reviewing', 'report_resolved', 'report_dismissed', 'report_reopened',
  'mission_created', 'mission_updated', 'mission_published', 'mission_unpublished', 'mission_deleted',
  'appeal_approved', 'appeal_rejected'
));

-- For the member -----------------------------------------------------------------

-- The suspension this member is under and their appeal, or null when they are
-- not suspended. An account suspended by hand has no reason and no appeal.
create or replace function public.member_suspension(p_user uuid)
returns jsonb
language sql stable
set search_path = ''
as $$
  select jsonb_build_object(
    'reason', s.reason,
    'since', s.created_at,
    'endsAt', p.suspended_until,
    'canAppeal', s.id is not null and a.id is null,
    'appeal', case when a.id is not null then jsonb_build_object(
      'status', a.status,
      'message', a.message,
      'sentAt', a.created_at,
      'reviewedAt', a.reviewed_at,
      'reply', a.reply) end)
  from public.profiles p
  left join lateral (
    select x.id, x.reason, x.created_at
    from public.account_sanctions x
    where x.user_id = p.id and x.lifted_at is null and (x.ends_at is null or x.ends_at > now())
    order by x.created_at desc
    limit 1) s on true
  left join public.suspension_appeals a on a.sanction_id = s.id
  where p.id = p_user
    and p.status = 'suspended'
    and (p.suspended_until is null or p.suspended_until > now());
$$;

create or replace function public.member_appeal(p_user uuid, p_message text)
returns jsonb
language plpgsql
set search_path = ''
as $$
declare
  v_sanction uuid;
begin
  -- The same row that suspending and lifting lock, so the suspension cannot
  -- change while the appeal is written.
  perform 1 from public.profiles
    where id = p_user and status = 'suspended'
      and (suspended_until is null or suspended_until > now())
    for update;
  if not found then
    raise exception 'not_suspended';
  end if;

  select id into v_sanction
    from public.account_sanctions
   where user_id = p_user and lifted_at is null and (ends_at is null or ends_at > now())
   order by created_at desc
   limit 1;
  if v_sanction is null then
    raise exception 'cannot_appeal';
  end if;

  insert into public.suspension_appeals (sanction_id, user_id, message)
  values (v_sanction, p_user, btrim(p_message))
  on conflict (sanction_id) do nothing;
  if not found then
    raise exception 'already_appealed';
  end if;

  return public.member_suspension(p_user);
end;
$$;

-- For admins -----------------------------------------------------------------------

-- What an appeal's status means today: one that is still waiting is closed
-- once its suspension is over.
create or replace function public.appeal_state(p_status text, p_ends timestamptz, p_lifted timestamptz)
returns text
language sql stable
set search_path = ''
as $$
  select case when p_status <> 'pending' then p_status
              when p_lifted is not null or p_ends <= now() then 'closed'
              else 'pending' end;
$$;

-- The review queue: waiting appeals oldest first, the others newest first.
create or replace function public.admin_list_appeals(
  p_filter text default 'pending',
  p_limit int default 20,
  p_offset int default 0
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
    select * from tagged where p_filter = 'all' or state = p_filter
  ),
  page as (
    select f.*, row_number() over (order by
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

-- One appeal with everything needed to decide it.
create or replace function public.admin_get_appeal(p_appeal uuid)
returns jsonb
language sql stable
set search_path = ''
as $$
  select jsonb_build_object(
    'id', a.id,
    'state', public.appeal_state(a.status, s.ends_at, s.lifted_at),
    'message', a.message,
    'sentAt', a.created_at,
    'reply', a.reply,
    'reviewedAt', a.reviewed_at,
    'reviewer', rv.display_name,
    'user', jsonb_build_object(
      'id', u.id, 'displayName', u.display_name, 'avatarPath', u.avatar_path, 'country', u.country,
      'reportsAgainst', (select count(*) from public.reports r where r.reported_id = u.id),
      'blockedBy', (select count(*) from public.user_blocks b where b.blocked_id = u.id)),
    'suspension', jsonb_build_object(
      'reason', s.reason,
      'duration', s.duration,
      'note', s.note,
      'reportId', s.report_id,
      'createdAt', s.created_at,
      'endsAt', s.ends_at,
      'liftedAt', s.lifted_at,
      'by', sb.display_name),
    'earlier', coalesce((
      select jsonb_agg(t.entry order by t.created_at desc)
      from (
        select x.created_at, jsonb_build_object(
          'id', x.id, 'reason', x.reason, 'duration', x.duration, 'createdAt', x.created_at,
          'state', case when x.lifted_at is not null then 'lifted'
                        when x.ends_at <= now() then 'expired'
                        else 'active' end,
          'appeal', (
            select public.appeal_state(y.status, x.ends_at, x.lifted_at)
            from public.suspension_appeals y where y.sanction_id = x.id)) as entry
        from public.account_sanctions x
        where x.user_id = a.user_id and x.created_at < s.created_at
        order by x.created_at desc
        limit 5) t), '[]'::jsonb)
  )
  from public.suspension_appeals a
  join public.account_sanctions s on s.id = a.sanction_id
  join public.profiles u on u.id = a.user_id
  left join public.profiles sb on sb.id = s.created_by
  left join public.profiles rv on rv.id = a.reviewed_by
  where a.id = p_appeal;
$$;

-- Approving lifts the suspension; rejecting leaves it as it is. Returns whose
-- appeal it was. The API checks that p_admin is a signed-in admin first.
create or replace function public.admin_decide_appeal(
  p_admin uuid,
  p_appeal uuid,
  p_decision text,
  p_reply text default null
)
returns uuid
language plpgsql
set search_path = ''
as $$
declare
  v_user uuid;
  v_state text;
  v_reply text := nullif(btrim(p_reply), '');
begin
  if p_decision not in ('approved', 'rejected') then
    raise exception 'invalid_decision';
  end if;

  select user_id into v_user from public.suspension_appeals where id = p_appeal;
  if not found then
    raise exception 'appeal_not_found';
  end if;
  -- The member's row first, as suspending and lifting do, then what it says now.
  perform 1 from public.profiles where id = v_user for update;
  select public.appeal_state(a.status, s.ends_at, s.lifted_at) into v_state
    from public.suspension_appeals a
    join public.account_sanctions s on s.id = a.sanction_id
   where a.id = p_appeal
     for update of a;
  if v_state = 'closed' then
    raise exception 'appeal_closed';
  end if;
  if v_state is distinct from 'pending' then
    raise exception 'appeal_decided';
  end if;

  update public.suspension_appeals
     set status = p_decision, reply = v_reply, reviewed_by = p_admin, reviewed_at = now()
   where id = p_appeal;

  if p_decision = 'approved' then
    perform public.admin_lift_suspension(p_admin, v_user, 'Appeal approved');
  end if;

  insert into public.admin_audit_log (admin_id, action, target_user_id, details)
  values (p_admin, 'appeal_' || p_decision, v_user,
          jsonb_strip_nulls(jsonb_build_object('appealId', p_appeal, 'reply', v_reply)));
  return v_user;
end;
$$;

-- Access -----------------------------------------------------------------------------

alter table public.suspension_appeals enable row level security;
revoke all on public.suspension_appeals from anon, authenticated;
grant select, insert, update, delete on public.suspension_appeals to service_role;

-- Only the API may call these (see the same block in 0004).
do $$
declare
  f text;
begin
  foreach f in array array[
    'public.member_suspension(uuid)',
    'public.member_appeal(uuid, text)',
    'public.appeal_state(text, timestamptz, timestamptz)',
    'public.admin_list_appeals(text, int, int)',
    'public.admin_get_appeal(uuid)',
    'public.admin_decide_appeal(uuid, uuid, text, text)'
  ] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end;
$$;

-- Let the API see the new functions straight away.
notify pgrst, 'reload schema';
