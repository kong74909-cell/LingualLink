-- LinguaLink · 0014 warnings: telling a member off before suspending them
--
-- Run once in the Supabase dashboard after 0001–0013:
-- SQL Editor → New query → paste → Run. Safe to run again.
--
-- How it works
--   * An admin picks a reason and writes what the member did. The app shows it
--     over everything else until the member presses "I understand", and the
--     admin panel shows when that was.
--   * A warning changes nothing else: the member can keep using LinguaLink.
--   * A warning sent from a report settles that report, as a suspension does.
--   * The admin panel names each warning before sending it, so pressing Send
--     twice, or again after a lost answer, sends it once.
--   * "underage" is no reason for a warning: those accounts are suspended.
--
-- Access model
--   * As in 0001–0013, only the Express API (service-role key) reads this
--     table and calls these functions. RLS is on with no policies.
--   * Members never see who warned them, the report or who reported them.
--   * Every warning writes to admin_audit_log in the same transaction.

create table if not exists public.account_warnings (
  id uuid primary key,
  user_id uuid not null references public.profiles (id) on delete cascade,
  reason text not null check (reason in (
    'harassment', 'unwanted_messages', 'inappropriate', 'spam', 'promotion', 'other'
  )),
  message text not null check (char_length(btrim(message)) between 1 and 1000),
  report_id uuid references public.reports (id) on delete set null,
  created_by uuid references public.profiles (id) on delete set null,
  created_at timestamptz not null default now(),
  acknowledged_at timestamptz
);

comment on column public.account_warnings.message is
  'What the member reads. Not an internal note.';
comment on column public.account_warnings.acknowledged_at is
  'When the member pressed "I understand", or null.';

create index if not exists account_warnings_user_idx on public.account_warnings (user_id, created_at desc);
create index if not exists account_warnings_report_idx on public.account_warnings (report_id);
create index if not exists account_warnings_created_by_idx on public.account_warnings (created_by);

-- Audit log: warnings -------------------------------------------------------------

alter table public.admin_audit_log drop constraint if exists admin_audit_log_action_check;
alter table public.admin_audit_log add constraint admin_audit_log_action_check check (action in (
  'suspend', 'lift_suspension',
  'report_reviewing', 'report_resolved', 'report_dismissed', 'report_reopened',
  'mission_created', 'mission_updated', 'mission_published', 'mission_unpublished', 'mission_deleted',
  'appeal_approved', 'appeal_rejected',
  'announcement_sent', 'announcement_withdrawn',
  'warn'
));

-- For the member -----------------------------------------------------------------

-- The warnings this member has not confirmed yet, the oldest first.
create or replace function public.member_warnings(p_user uuid)
returns jsonb
language sql stable
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', w.id,
      'reason', w.reason,
      'message', w.message,
      'sentAt', w.created_at) order by w.created_at, w.id), '[]'::jsonb)
  from public.account_warnings w
  where w.user_id = p_user and w.acknowledged_at is null;
$$;

-- Pressing "I understand" again keeps the first time.
create or replace function public.member_acknowledge_warning(p_user uuid, p_id uuid)
returns void
language plpgsql
set search_path = ''
as $$
begin
  update public.account_warnings
     set acknowledged_at = coalesce(acknowledged_at, now())
   where id = p_id and user_id = p_user;
  if not found then
    raise exception 'warning_not_found';
  end if;
end;
$$;

-- For admins -----------------------------------------------------------------------

-- One member's warnings, newest first.
create or replace function public.admin_member_warnings(p_user uuid)
returns jsonb
language sql stable
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', w.id,
      'reason', w.reason,
      'message', w.message,
      'reportId', w.report_id,
      'sentAt', w.created_at,
      'by', a.display_name,
      'acknowledgedAt', w.acknowledged_at) order by w.created_at desc, w.id), '[]'::jsonb)
  from public.account_warnings w
  left join public.profiles a on a.id = w.created_by
  where w.user_id = p_user;
$$;

-- How many warnings each of these members has had: {"<id>": 2}. Members
-- without any are left out.
create or replace function public.admin_warning_counts(p_users uuid[])
returns jsonb
language sql stable
set search_path = ''
as $$
  select coalesce(jsonb_object_agg(t.user_id, t.n), '{}'::jsonb)
  from (
    select w.user_id, count(*) as n
    from public.account_warnings w
    where w.user_id = any (p_users)
    group by w.user_id) t;
$$;

-- True when it was sent now, false when this warning was sent before.
-- The API checks that p_admin is a signed-in admin first.
create or replace function public.admin_warn(
  p_admin uuid,
  p_user uuid,
  p_id uuid,
  p_reason text,
  p_message text,
  p_report uuid default null
)
returns boolean
language plpgsql
set search_path = ''
as $$
declare
  v_role text;
  v_status text;
  v_until timestamptz;
begin
  if p_admin = p_user then
    raise exception 'cannot_warn_self';
  end if;
  -- The same row that suspending locks, so the two cannot cross.
  select role, status, suspended_until into v_role, v_status, v_until
    from public.profiles where id = p_user for update;
  if not found then
    raise exception 'user_not_found';
  end if;
  if exists (select 1 from public.account_warnings where id = p_id) then
    return false;
  end if;
  if v_role = 'admin' then
    raise exception 'cannot_warn_admin';
  end if;
  if v_status = 'suspended' and (v_until is null or v_until > now()) then
    raise exception 'cannot_warn_suspended';
  end if;
  if p_report is not null and not exists (
    select 1 from public.reports where id = p_report and reported_id = p_user
  ) then
    raise exception 'report_not_found';
  end if;

  insert into public.account_warnings (id, user_id, reason, message, report_id, created_by)
  values (p_id, p_user, p_reason, btrim(p_message), p_report, p_admin);

  insert into public.admin_audit_log (admin_id, action, target_user_id, report_id, details)
  values (p_admin, 'warn', p_user, p_report,
          jsonb_build_object('warningId', p_id, 'reason', p_reason));

  -- Warning from a report settles that report, as suspending does.
  if p_report is not null then
    update public.reports
       set status = 'resolved', reviewed_by = p_admin, reviewed_at = now(),
           resolution_note = 'Member warned.'
     where id = p_report and status in ('open', 'reviewing');
    if found then
      insert into public.admin_audit_log (admin_id, action, target_user_id, report_id, details)
      values (p_admin, 'report_resolved', p_user, p_report, jsonb_build_object('warned', true));
    end if;
  end if;
  return true;
end;
$$;

-- Access -----------------------------------------------------------------------------

alter table public.account_warnings enable row level security;
revoke all on public.account_warnings from anon, authenticated;
grant select, insert, update, delete on public.account_warnings to service_role;

-- Only the API may call these (see the same block in 0004).
do $$
declare
  f text;
begin
  foreach f in array array[
    'public.member_warnings(uuid)',
    'public.member_acknowledge_warning(uuid, uuid)',
    'public.admin_member_warnings(uuid)',
    'public.admin_warning_counts(uuid[])',
    'public.admin_warn(uuid, uuid, uuid, text, text, uuid)'
  ] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end;
$$;

-- Let the API see the new functions straight away.
notify pgrst, 'reload schema';
