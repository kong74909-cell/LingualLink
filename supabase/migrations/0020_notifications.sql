-- LinguaLink · 0020 notifications: everything for a member under one bell
--
-- Run once in the Supabase dashboard after 0001–0019:
-- SQL Editor → New query → paste → Run. Safe to run again.
--
-- How it works
--   * The bell shows announcements, new missions, reviewed reports, warnings,
--     appeals and lifted suspensions. Each is read from the table it already
--     has, so nothing is stored twice and a withdrawn announcement is gone at
--     once. The API adds friend requests and unread chats, which it keeps.
--   * What is about one member stays for 30 days, and announcements as long as
--     they are among the newest 50.
--   * notification_state remembers up to when a member has read, and
--     notification_dismissals what they removed. The rest of the row is not
--     touched: dismissing a warning does not delete the warning.
--   * A dismissal says how new the notification was. When something newer
--     happens to the same thing, such as another message, it shows again.
--
-- Access model
--   * As in 0001–0019, only the Express API (service-role key) reads these
--     tables and calls these functions. RLS is on with no policies.
--   * Members never see who reviewed a report, warned them or lifted a
--     suspension, nor what was decided about someone they reported.

create table if not exists public.notification_state (
  user_id uuid primary key references public.profiles (id) on delete cascade,
  seen_at timestamptz not null
);

create table if not exists public.notification_dismissals (
  user_id uuid not null references public.profiles (id) on delete cascade,
  -- What it was about, such as "mission:food" or "chat:<friendship>".
  item_id text not null check (item_id ~ '^[a-z]+:[A-Za-z0-9-]{1,60}$'),
  item_at timestamptz not null,
  primary key (user_id, item_id)
);

-- The newest first. "seenAt" is null until the member has opened the page.
-- "dismissed" holds the friend requests and chats, which the API filters.
create or replace function public.member_notifications(p_user uuid)
returns jsonb
language sql stable
set search_path = ''
as $$
  with me as (
    select p.id, coalesce(p.onboarding_completed_at, p.created_at) as joined,
           now() - interval '30 days' as since
    from public.profiles p where p.id = p_user
  ),
  items as (
    (select 'announcement:' || a.id as id, a.sent_at as at,
            jsonb_build_object('type', 'announcement', 'title', a.title, 'body', a.body) as data
       from public.announcements a
      where a.withdrawn_at is null
      order by a.sent_at desc, a.id
      limit 50)
    union all
    select 'mission:' || m.id, m.first_published_at,
           jsonb_build_object('type', 'mission', 'title', m.title, 'kind', m.kind)
      from public.missions m, me
     where m.status = 'published' and m.first_published_at > greatest(me.joined, me.since)
    union all
    select 'report:' || r.id, r.reviewed_at, jsonb_build_object('type', 'report')
      from public.reports r, me
     where r.reporter_id = me.id and r.status in ('resolved', 'dismissed') and r.reviewed_at > me.since
    union all
    select 'warning:' || w.id, w.created_at,
           jsonb_build_object('type', 'warning', 'body', w.message, 'read', w.acknowledged_at is not null)
      from public.account_warnings w, me
     where w.user_id = me.id and w.created_at > me.since
    union all
    -- An approved appeal lifts the suspension, which is the next one.
    select 'appeal:' || a.id, a.reviewed_at, jsonb_build_object('type', 'appeal', 'body', a.reply)
      from public.suspension_appeals a, me
     where a.user_id = me.id and a.status = 'rejected' and a.reviewed_at > me.since
    union all
    select 'restored:' || s.id, s.lifted_at, jsonb_build_object('type', 'restored')
      from public.account_sanctions s, me
     where s.user_id = me.id and s.lifted_at > me.since
       -- Not one that another suspension replaced at the same moment.
       and not exists (
         select 1 from public.account_sanctions n
          where n.user_id = s.user_id and n.id <> s.id and n.created_at = s.lifted_at)
  )
  select jsonb_build_object(
    'seenAt', (select t.seen_at from public.notification_state t where t.user_id = p_user),
    'items', coalesce((
      select jsonb_agg(i.data || jsonb_build_object('id', i.id, 'at', i.at) order by i.at desc, i.id)
        from items i
       where not exists (
         select 1 from public.notification_dismissals d
          where d.user_id = p_user and d.item_id = i.id and d.item_at >= i.at)), '[]'::jsonb),
    'dismissed', coalesce((
      select jsonb_object_agg(d.item_id, d.item_at)
        from public.notification_dismissals d
       where d.user_id = p_user and (d.item_id like 'friend:%' or d.item_id like 'chat:%')), '{}'::jsonb)
  );
$$;

-- Never goes back, whichever phone answers last, and never into the future.
create or replace function public.member_notifications_seen(p_user uuid, p_at timestamptz)
returns void
language sql
set search_path = ''
as $$
  insert into public.notification_state as t (user_id, seen_at)
  select p.id, least(p_at, now()) from public.profiles p where p.id = p_user
  on conflict (user_id) do update set seen_at = greatest(t.seen_at, excluded.seen_at);
$$;

-- p_items: [{"id": "mission:food", "at": "2026-12-31T08:00:00Z"}, ...]
create or replace function public.member_notifications_dismiss(p_user uuid, p_items jsonb)
returns void
language plpgsql
set search_path = ''
as $$
begin
  insert into public.notification_dismissals as d (user_id, item_id, item_at)
  select p.id, x.id, max(x.at)
    from public.profiles p, jsonb_to_recordset(p_items) as x(id text, at timestamptz)
   where p.id = p_user
   group by p.id, x.id
  on conflict (user_id, item_id) do update set item_at = greatest(d.item_at, excluded.item_at);

  -- Far more than the bell can show, so only what it no longer shows goes.
  delete from public.notification_dismissals
   where user_id = p_user
     and item_id not in (
       select item_id from public.notification_dismissals
        where user_id = p_user
        order by item_at desc, item_id
        limit 500);
end;
$$;

-- Access -----------------------------------------------------------------------------

alter table public.notification_state enable row level security;
alter table public.notification_dismissals enable row level security;
revoke all on public.notification_state, public.notification_dismissals from anon, authenticated;
grant select, insert, update, delete
  on public.notification_state, public.notification_dismissals to service_role;

-- Only the API may call these (see the same block in 0004).
do $$
declare
  f text;
begin
  foreach f in array array[
    'public.member_notifications(uuid)',
    'public.member_notifications_seen(uuid, timestamptz)',
    'public.member_notifications_dismiss(uuid, jsonb)'
  ] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end;
$$;

-- Let the API see the new functions straight away.
notify pgrst, 'reload schema';
