-- LinguaLink · 0017 matching pause: admins can stop new matches for a while
--
-- Run once in the Supabase dashboard after 0001–0016:
-- SQL Editor → New query → paste → Run. Safe to run again.
--
-- How it works
--   * app_settings has one row, with the settings of the whole app.
--   * While matching is paused nobody can start a search, and whoever was
--     searching is taken out of the queue. Calls in progress are not touched,
--     and an invitation already sent can still be accepted.
--   * The database refuses the search itself, so it does not matter which API
--     server a phone asks, or that someone searches at the very moment an
--     admin pauses.
--   * Members see the admin's message, or a standard one from the API.
--
-- Access model
--   * As in 0001–0016, only the Express API (service-role key) reads this
--     table and calls these functions. RLS is on with no policies.
--   * Members never see who paused matching.
--   * Every change is written to admin_audit_log in the same transaction.

create table if not exists public.app_settings (
  only_row boolean primary key default true check (only_row),
  matching_paused boolean not null default false,
  -- Only while paused. Empty means the standard message.
  matching_message text check (char_length(btrim(matching_message)) between 1 and 300),
  matching_changed_by uuid references public.profiles (id) on delete set null,
  matching_changed_at timestamptz
);

insert into public.app_settings default values on conflict do nothing;

create index if not exists app_settings_matching_changed_by_idx
  on public.app_settings (matching_changed_by);

-- Audit log: matching ----------------------------------------------------------

alter table public.admin_audit_log drop constraint if exists admin_audit_log_action_check;
alter table public.admin_audit_log add constraint admin_audit_log_action_check check (action in (
  'suspend', 'lift_suspension',
  'report_reviewing', 'report_resolved', 'report_dismissed', 'report_reopened',
  'mission_created', 'mission_updated', 'mission_published', 'mission_unpublished', 'mission_deleted',
  'appeal_approved', 'appeal_rejected',
  'announcement_sent', 'announcement_withdrawn',
  'warn',
  'matching_paused', 'matching_message_changed', 'matching_resumed'
));

-- For members --------------------------------------------------------------------

create or replace function public.matching_status()
returns jsonb
language sql stable
set search_path = ''
as $$
  select jsonb_build_object('paused', matching_paused, 'message', matching_message)
  from public.app_settings;
$$;

-- match_join (0007) adds a ticket for every search, after taking the queue
-- lock. admin_set_matching holds the same lock, so a search either comes first
-- and is stopped, or comes later and is refused here.
create or replace function public.match_refuse_paused()
returns trigger
language plpgsql
set search_path = ''
as $$
begin
  if (select matching_paused from public.app_settings) then
    raise exception 'matching_paused';
  end if;
  return new;
end;
$$;

drop trigger if exists match_tickets_paused on public.match_tickets;
create trigger match_tickets_paused
  before insert on public.match_tickets
  for each row execute function public.match_refuse_paused();

-- For admins -----------------------------------------------------------------------

-- `searching` and `calls` count the same as on the Statistics page (0011).
create or replace function public.admin_matching()
returns jsonb
language sql stable
set search_path = ''
as $$
  select jsonb_build_object(
    'paused', s.matching_paused,
    'message', s.matching_message,
    'changedAt', s.matching_changed_at,
    'changedBy', p.display_name,
    'searching', (
      select count(*) from public.match_tickets t
      where t.state = 'searching' and t.expires_at > now()),
    'calls', (
      select count(distinct t.match_id) from public.match_tickets t
      where t.state = 'confirmed' and t.expires_at > now()))
  from public.app_settings s
  left join public.profiles p on p.id = s.matching_changed_by;
$$;

-- Saving what is already saved changes nothing and is not logged. The API
-- checks that p_admin is a signed-in admin first.
create or replace function public.admin_set_matching(p_admin uuid, p_paused boolean, p_message text)
returns void
language plpgsql
set search_path = ''
as $$
declare
  s public.app_settings;
  v_message text := case when p_paused then nullif(btrim(p_message), '') end;
  v_stopped int := 0;
begin
  perform public.match_queue_lock();
  select * into s from public.app_settings for update;
  if s.matching_paused = p_paused and s.matching_message is not distinct from v_message then
    return;
  end if;

  update public.app_settings
     set matching_paused = p_paused, matching_message = v_message,
         matching_changed_by = p_admin, matching_changed_at = now()
   -- Supabase refuses an update without a where.
   where only_row;

  if p_paused and not s.matching_paused then
    -- Their apps ask for news, find no ticket, and are told why by the API.
    delete from public.match_tickets where state = 'searching';
    get diagnostics v_stopped = row_count;
  end if;

  insert into public.admin_audit_log (admin_id, action, details)
  values (
    p_admin,
    case when not p_paused then 'matching_resumed'
         when s.matching_paused then 'matching_message_changed'
         else 'matching_paused' end,
    jsonb_strip_nulls(jsonb_build_object(
      'message', v_message,
      'stoppedSearches', nullif(v_stopped, 0))));
end;
$$;

-- Access -----------------------------------------------------------------------------

alter table public.app_settings enable row level security;
revoke all on public.app_settings from anon, authenticated;
grant select, insert, update, delete on public.app_settings to service_role;

-- Only the API may call these (see the same block in 0004).
do $$
declare
  f text;
begin
  foreach f in array array[
    'public.matching_status()',
    'public.match_refuse_paused()',
    'public.admin_matching()',
    'public.admin_set_matching(uuid, boolean, text)'
  ] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end;
$$;

-- Let the API see the new functions straight away.
notify pgrst, 'reload schema';
