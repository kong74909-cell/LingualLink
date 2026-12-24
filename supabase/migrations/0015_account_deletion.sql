-- LinguaLink · 0015 account deletion: members can delete their own account
--
-- Run once in the Supabase dashboard after 0001–0014:
-- SQL Editor → New query → paste → Run. Safe to run again.
-- This file deletes nothing by itself.
--
-- How it works
--   * The API ends the member's call, takes them off their friends' lists,
--     deletes their files and then their sign-in (auth.users). Every table
--     since 0001 refers to that row with "on delete cascade" or "set null",
--     so the database removes the rest in the same step.
--   * Reports the member made are kept without their name. Someone who leaves
--     because of another member must not take the report about them along.
--   * Reports about the member, their warnings and suspensions go with them.
--   * Admin accounts cannot be deleted in the app, so the panel is never left
--     without its people by accident. Remove the admin role first.
--
-- Access model
--   * As in 0001–0014, only the Express API (service-role key) calls these.

-- Reports outlive the person who made them -----------------------------------------

alter table public.reports alter column reporter_id drop not null;
alter table public.reports drop constraint if exists reports_reporter_id_fkey;
alter table public.reports add constraint reports_reporter_id_fkey
  foreign key (reporter_id) references public.profiles (id) on delete set null;

comment on column public.reports.reporter_id is
  'Who made the report, or null after they deleted their account.';

-- Before deleting ------------------------------------------------------------------

-- Raises why this account cannot be deleted. Returns the ticket of the search
-- or call the member is in, which the API ends first, or null.
create or replace function public.member_deletion_start(p_user uuid)
returns uuid language plpgsql set search_path = '' as $$
declare
  v_role text;
begin
  select role into v_role from public.profiles where id = p_user;
  if v_role = 'admin' then
    raise exception 'cannot_delete_admin';
  end if;
  return (select ticket from public.match_tickets where user_id = p_user);
end;
$$;

-- Nothing is written for someone who is gone ----------------------------------------

-- As in 0007, but refuses a member whose account was deleted, so that a request
-- from another phone or server cannot bring their Learn file back.
create or replace function public.library_open(p_user uuid, p_holder uuid)
returns jsonb language plpgsql set search_path = '' as $$
begin
  if not exists (select 1 from public.profiles where id = p_user) then
    raise exception 'account_deleted';
  end if;
  insert into public.library_locks as l (user_id, holder, until)
  values (p_user, p_holder, clock_timestamp() + interval '20 seconds')
  on conflict (user_id) do update
    set holder = excluded.holder, until = excluded.until
    where l.until <= clock_timestamp() or l.holder = excluded.holder;
  if not found then
    return null;
  end if;
  return (
    select coalesce(jsonb_agg(jsonb_build_object(
             'sessionId', r.session_id, 'partner', r.partner_name, 'languages', r.languages,
             'offset', r.utc_offset, 'segments', r.segments) order by r.created_at), '[]'::jsonb)
      from public.practice_results r
     where r.user_id = p_user);
end;
$$;

-- Access ----------------------------------------------------------------------------

-- Only the API may call these (see the same block in 0004).
do $$
declare
  f text;
begin
  foreach f in array array[
    'public.member_deletion_start(uuid)',
    'public.library_open(uuid, uuid)'
  ] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end;
$$;

-- Let the API see the new function straight away.
notify pgrst, 'reload schema';
