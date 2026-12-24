-- LinguaLink · 0013 announcements: a message from the admins to every member
--
-- Run once in the Supabase dashboard after 0001–0012:
-- SQL Editor → New query → paste → Run. Safe to run again.
--
-- How it works
--   * An announcement is written in English, for members in every language.
--   * It is sent once and not edited afterwards, because members have read it.
--     A mistake is withdrawn, which hides it in the app, and sent again.
--   * The admin panel names each announcement before sending it, so pressing
--     Send twice, or again after a lost answer, sends it once.
--
-- Access model
--   * As in 0001–0012, only the Express API (service-role key) reads this
--     table and calls these functions. RLS is on with no policies.
--   * Members never see who wrote an announcement, nor withdrawn ones.
--   * Sending and withdrawing write to admin_audit_log in the same transaction.

create table if not exists public.announcements (
  id uuid primary key,
  title text not null check (char_length(btrim(title)) between 1 and 80),
  body text not null check (char_length(btrim(body)) between 1 and 1000),
  created_by uuid references public.profiles (id) on delete set null,
  sent_at timestamptz not null default now(),
  withdrawn_by uuid references public.profiles (id) on delete set null,
  withdrawn_at timestamptz,
  check (withdrawn_by is null or withdrawn_at is not null)
);

create index if not exists announcements_sent_idx on public.announcements (sent_at desc);
create index if not exists announcements_created_by_idx on public.announcements (created_by);
create index if not exists announcements_withdrawn_by_idx on public.announcements (withdrawn_by);

-- Audit log: announcements -----------------------------------------------------

alter table public.admin_audit_log drop constraint if exists admin_audit_log_action_check;
alter table public.admin_audit_log add constraint admin_audit_log_action_check check (action in (
  'suspend', 'lift_suspension',
  'report_reviewing', 'report_resolved', 'report_dismissed', 'report_reopened',
  'mission_created', 'mission_updated', 'mission_published', 'mission_unpublished', 'mission_deleted',
  'appeal_approved', 'appeal_rejected',
  'announcement_sent', 'announcement_withdrawn'
));

-- For members --------------------------------------------------------------------

-- The newest announcements that are not withdrawn.
create or replace function public.member_announcements()
returns jsonb
language sql stable
set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
      'id', a.id,
      'title', a.title,
      'body', a.body,
      'sentAt', a.sent_at) order by a.sent_at desc, a.id), '[]'::jsonb)
  from (
    select * from public.announcements
    where withdrawn_at is null
    order by sent_at desc, id
    limit 50) a;
$$;

-- For admins -----------------------------------------------------------------------

-- Newest first, with how many members an announcement reaches today.
create or replace function public.admin_list_announcements(p_limit int default 20, p_offset int default 0)
returns jsonb
language sql stable
set search_path = ''
as $$
  select jsonb_build_object(
    'total', (select count(*) from public.announcements),
    'members', (select count(*) from public.profiles where onboarding_completed_at is not null),
    'announcements', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', a.id,
        'title', a.title,
        'body', a.body,
        'sentAt', a.sent_at,
        'by', s.display_name,
        'withdrawnAt', a.withdrawn_at,
        'withdrawnBy', w.display_name) order by a.sent_at desc, a.id)
      from (
        select * from public.announcements
        order by sent_at desc, id
        limit least(greatest(p_limit, 1), 100) offset greatest(p_offset, 0)) a
      left join public.profiles s on s.id = a.created_by
      left join public.profiles w on w.id = a.withdrawn_by), '[]'::jsonb)
  );
$$;

-- True when it was sent now, false when this announcement was sent before.
-- The API checks that p_admin is a signed-in admin first.
create or replace function public.admin_send_announcement(
  p_admin uuid,
  p_id uuid,
  p_title text,
  p_body text
)
returns boolean
language plpgsql
set search_path = ''
as $$
begin
  insert into public.announcements (id, title, body, created_by)
  values (p_id, btrim(p_title), btrim(p_body), p_admin)
  on conflict (id) do nothing;
  if not found then
    return false;
  end if;

  insert into public.admin_audit_log (admin_id, action, details)
  values (p_admin, 'announcement_sent',
          jsonb_build_object('announcementId', p_id, 'title', btrim(p_title)));
  return true;
end;
$$;

create or replace function public.admin_withdraw_announcement(p_admin uuid, p_id uuid)
returns void
language plpgsql
set search_path = ''
as $$
declare
  v_title text;
begin
  update public.announcements
     set withdrawn_at = now(), withdrawn_by = p_admin
   where id = p_id and withdrawn_at is null
  returning title into v_title;
  if not found then
    if exists (select 1 from public.announcements where id = p_id) then
      raise exception 'announcement_withdrawn';
    end if;
    raise exception 'announcement_not_found';
  end if;

  insert into public.admin_audit_log (admin_id, action, details)
  values (p_admin, 'announcement_withdrawn',
          jsonb_build_object('announcementId', p_id, 'title', v_title));
end;
$$;

-- Access -----------------------------------------------------------------------------

alter table public.announcements enable row level security;
revoke all on public.announcements from anon, authenticated;
grant select, insert, update, delete on public.announcements to service_role;

-- Only the API may call these (see the same block in 0004).
do $$
declare
  f text;
begin
  foreach f in array array[
    'public.member_announcements()',
    'public.admin_list_announcements(int, int)',
    'public.admin_send_announcement(uuid, uuid, text, text)',
    'public.admin_withdraw_announcement(uuid, uuid)'
  ] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end;
$$;

-- Let the API see the new functions straight away.
notify pgrst, 'reload schema';
