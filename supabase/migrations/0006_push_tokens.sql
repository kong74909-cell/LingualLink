-- LinguaLink · 0006 push notifications: which phones a member is signed in on
--
-- Run once in the Supabase dashboard after 0001–0005:
-- SQL Editor → New query → paste → Run. Safe to run again.
--
-- What changes
--   * public.push_tokens keeps the Firebase Cloud Messaging token of each
--     phone a member is signed in on, so the API can tell that phone when a
--     practice partner is found, when an admin suspends the account or lifts
--     a suspension, and when a report the member made has been reviewed.
--   * The app saves its token after signing in and removes it when it signs
--     out or the member turns notifications off. The API also removes tokens
--     that Firebase reports as no longer registered.
--   * A phone that changes hands moves to the member now signed in on it, and
--     each member keeps at most their 10 most recently used phones.
--   * New missions are announced through the Firebase topic "missions", which
--     the app joins itself, so they need nothing here.
--
-- Access model (as in 0001–0005)
--   * Only the Express API (service-role key) reads this table and calls this
--     function. RLS is on with no policies; the public key gets nothing.
--   * Notifications never contain chat text, partner names or report details,
--     because they can show on a locked screen.

create table if not exists public.push_tokens (
  token text primary key
    check (char_length(token) between 32 and 4096 and token ~ '^[A-Za-z0-9_:.-]+$'),
  user_id uuid not null references public.profiles (id) on delete cascade,
  platform text not null default 'android' check (platform in ('android', 'ios')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create index if not exists push_tokens_user_idx
  on public.push_tokens (user_id, updated_at desc);

alter table public.push_tokens enable row level security;
revoke all on public.push_tokens from anon, authenticated;
grant select, insert, update, delete on public.push_tokens to service_role;

-- Saves the token of the phone a member is signed in on.
create or replace function public.register_push_token(
  p_user uuid,
  p_token text,
  p_platform text
)
returns void
language plpgsql
set search_path = ''
as $$
begin
  insert into public.push_tokens (token, user_id, platform)
  values (p_token, p_user, p_platform)
  on conflict (token) do update
    set user_id = excluded.user_id,
        platform = excluded.platform,
        updated_at = now();

  delete from public.push_tokens
   where user_id = p_user
     and token not in (
       select token from public.push_tokens
        where user_id = p_user
        order by updated_at desc
        limit 10
     );
end;
$$;

-- Only the API may call this (see the same block in 0004).
revoke all on function public.register_push_token(uuid, text, text) from public, anon, authenticated;
grant execute on function public.register_push_token(uuid, text, text) to service_role;
