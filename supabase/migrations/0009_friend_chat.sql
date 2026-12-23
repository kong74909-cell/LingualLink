-- LinguaLink · 0009 friend chat: messages between two friends
--
-- Run once in the Supabase dashboard after 0001–0008:
-- SQL Editor → New query → paste → Run. Safe to run again.
--
-- What changes
--   * friend_chats holds one row per pair of friends who opened their chat,
--     with how far each of them has read. Its id is the id of the friendship.
--   * friend_messages holds what they wrote, at most the newest 1000 per chat.
--   * Ending the friendship or blocking deletes the chat for both people, and
--     so does deleting either account.
--
-- Privacy
--   * The API encrypts every message before it gets here, so the text cannot
--     be read in this database, and no admin page or endpoint shows it.
--   * While either person is suspended, or one has blocked the other, the chat
--     cannot be read or written by anyone.
--
-- Access model (as in 0001–0008)
--   * Only the Express API (service-role key) uses these tables and functions.
--     RLS is on with no policies; the public key gets nothing.

create table if not exists public.friend_chats (
  id uuid primary key,
  user_a uuid not null references public.profiles (id) on delete cascade,
  user_b uuid not null references public.profiles (id) on delete cascade,
  -- The last message each of them has seen.
  read_a bigint not null default 0,
  read_b bigint not null default 0,
  created_at timestamptz not null default now(),
  check (user_a < user_b),
  unique (user_a, user_b)
);

create index if not exists friend_chats_user_b_idx on public.friend_chats (user_b);

create table if not exists public.friend_messages (
  id bigint generated always as identity primary key,
  chat_id uuid not null references public.friend_chats (id) on delete cascade,
  -- Written by user_a of the chat, otherwise by user_b.
  from_a boolean not null,
  -- Made up by the sender's app, so a message sent again is saved once.
  client_id uuid not null,
  -- Encrypted by the API.
  body text not null check (char_length(body) between 1 and 16000),
  created_at timestamptz not null default now(),
  unique (chat_id, client_id)
);

create index if not exists friend_messages_chat_idx
  on public.friend_messages (chat_id, id desc);

-- Both accounts are active and neither blocked the other.
create or replace function public.chat_allowed(p_a uuid, p_b uuid)
returns boolean language sql stable set search_path = '' as $$
  select (
    select count(*) from public.profiles
     where id in (p_a, p_b)
       and (status = 'active' or (status = 'suspended' and suspended_until <= now()))
  ) = 2
  and not exists (
    select 1 from public.user_blocks
     where (blocker_id = p_a and blocked_id = p_b)
        or (blocker_id = p_b and blocked_id = p_a)
  );
$$;

-- Starts the chat of a friendship. The API has checked that it is accepted.
create or replace function public.chat_open(p_chat uuid, p_a uuid, p_b uuid)
returns void language plpgsql set search_path = '' as $$
begin
  -- A chat left over from an earlier friendship of the same two people.
  delete from public.friend_chats
   where user_a = least(p_a, p_b) and user_b = greatest(p_a, p_b) and id <> p_chat;
  insert into public.friend_chats (id, user_a, user_b)
  values (p_chat, least(p_a, p_b), greatest(p_a, p_b))
  on conflict do nothing;
end;
$$;

-- Deletes the chat of two people with every message. Returns its id, if any.
create or replace function public.chat_close(p_a uuid, p_b uuid)
returns uuid language sql set search_path = '' as $$
  delete from public.friend_chats
   where user_a = least(p_a, p_b) and user_b = greatest(p_a, p_b)
  returning id;
$$;

-- Messages of a chat, oldest first: the ones after p_after, the ones before
-- p_before, or else the newest with who the friend is and the last call they
-- shared, which reports refer to. Null when p_user has no such chat.
create or replace function public.chat_read(
  p_user uuid,
  p_chat uuid,
  p_after bigint default null,
  p_before bigint default null,
  p_limit int default 50
)
returns jsonb language plpgsql stable set search_path = '' as $$
declare
  c public.friend_chats;
  v_a boolean;
  v_messages jsonb;
  v_more boolean;
begin
  select * into c from public.friend_chats
   where id = p_chat and (user_a = p_user or user_b = p_user);
  if not found or not public.chat_allowed(c.user_a, c.user_b) then
    return null;
  end if;
  v_a := c.user_a = p_user;

  if p_after is not null then
    -- From the oldest on, so an app that was away for long misses nothing.
    select jsonb_agg(jsonb_build_object(
             'id', m.id, 'mine', m.from_a = v_a, 'body', m.body, 'at', m.created_at,
             'clientId', case when m.from_a = v_a then m.client_id end) order by m.id)
      into v_messages
      from (select * from public.friend_messages
             where chat_id = p_chat and id > p_after
             order by id limit p_limit) m;
    return jsonb_build_object('messages', coalesce(v_messages, '[]'::jsonb));
  end if;

  select jsonb_agg(jsonb_build_object(
           'id', m.id, 'mine', m.from_a = v_a, 'body', m.body, 'at', m.created_at,
           'clientId', case when m.from_a = v_a then m.client_id end) order by m.id)
           filter (where m.place <= p_limit),
         count(*) > p_limit
    into v_messages, v_more
    from (select *, row_number() over (order by id desc) as place
            from (select * from public.friend_messages
                   where chat_id = p_chat and (p_before is null or id < p_before)
                   order by id desc limit p_limit + 1) newest) m;

  return jsonb_build_object('messages', coalesce(v_messages, '[]'::jsonb), 'more', v_more)
    || case when p_before is not null then '{}'::jsonb else jsonb_build_object(
         'peer', case when v_a then c.user_b else c.user_a end,
         'session', (
           select s.id from public.practice_sessions s
            where (s.user_a = c.user_a and s.user_b = c.user_b)
               or (s.user_a = c.user_b and s.user_b = c.user_a)
            order by s.started_at desc limit 1)) end;
end;
$$;

-- Saves an encrypted message. `new` is false when it had arrived before. Null
-- when p_user has no such chat.
create or replace function public.chat_send(p_user uuid, p_chat uuid, p_client uuid, p_body text)
returns jsonb language plpgsql set search_path = '' as $$
declare
  c public.friend_chats;
  m public.friend_messages;
  v_new boolean;
begin
  -- One message at a time per chat, so ids become visible in order and an app
  -- that asks for everything after the last one it has misses nothing.
  select * into c from public.friend_chats
   where id = p_chat and (user_a = p_user or user_b = p_user)
     for update;
  if not found or not public.chat_allowed(c.user_a, c.user_b) then
    return null;
  end if;

  insert into public.friend_messages (chat_id, from_a, client_id, body)
  values (p_chat, c.user_a = p_user, p_client, p_body)
  on conflict (chat_id, client_id) do nothing
  returning * into m;
  v_new := found;

  if v_new then
    delete from public.friend_messages
     where chat_id = p_chat
       and id <= (select id from public.friend_messages
                   where chat_id = p_chat order by id desc offset 1000 limit 1);
  else
    select * into m from public.friend_messages
     where chat_id = p_chat and client_id = p_client and from_a = (c.user_a = p_user);
    if not found then return null; end if;
  end if;

  return jsonb_build_object(
    'id', m.id, 'at', m.created_at, 'new', v_new,
    'peer', case when c.user_a = p_user then c.user_b else c.user_a end);
end;
$$;

-- p_user has seen everything up to p_upto.
create or replace function public.chat_seen(p_user uuid, p_chat uuid, p_upto bigint)
returns void language sql set search_path = '' as $$
  update public.friend_chats c
     set read_a = case when c.user_a = p_user then s.seen else c.read_a end,
         read_b = case when c.user_b = p_user then s.seen else c.read_b end
    from (select least(p_upto, coalesce(max(id), 0)) as seen
            from public.friend_messages where chat_id = p_chat) s
   where c.id = p_chat
     and ((c.user_a = p_user and c.read_a < s.seen) or (c.user_b = p_user and c.read_b < s.seen));
$$;

-- For the friends list: the last message of each chat and how many are unread
-- (counted up to 100).
create or replace function public.chat_overview(p_user uuid)
returns jsonb language sql stable set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'id', c.id,
           'unread', u.n,
           'last', case when l.id is not null then jsonb_build_object(
             'mine', l.from_a = (c.user_a = p_user), 'body', l.body, 'at', l.created_at) end)),
         '[]'::jsonb)
    from public.friend_chats c
    left join lateral (
      select * from public.friend_messages m
       where m.chat_id = c.id order by m.id desc limit 1) l on true
    cross join lateral (
      select count(*) as n from (
        select 1 from public.friend_messages m
         where m.chat_id = c.id
           and m.id > case when c.user_a = p_user then c.read_a else c.read_b end
           and m.from_a <> (c.user_a = p_user)
         limit 100) unseen) u
   where c.user_a = p_user or c.user_b = p_user;
$$;

-- Unread messages in every chat p_user can open, for the badge in the app.
create or replace function public.chat_unread(p_user uuid)
returns int language sql stable set search_path = '' as $$
  select coalesce(sum((o ->> 'unread')::int), 0)::int
    from jsonb_array_elements(public.chat_overview(p_user)) o
    join public.friend_chats c on c.id = (o ->> 'id')::uuid
   where (o ->> 'unread')::int > 0 and public.chat_allowed(c.user_a, c.user_b);
$$;

-- The last message of chats whose apps are waiting for news. One call covers
-- everyone waiting on an API server. A deleted chat is left out.
create or replace function public.chat_watch(p_chats uuid[])
returns jsonb language sql stable set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object('id', c.id, 'last', coalesce(
           (select m.id from public.friend_messages m
             where m.chat_id = c.id order by m.id desc limit 1), 0))),
         '[]'::jsonb)
    from public.friend_chats c
   where c.id = any (p_chats);
$$;

-- Access ---------------------------------------------------------------------

alter table public.friend_chats enable row level security;
alter table public.friend_messages enable row level security;

revoke all on public.friend_chats, public.friend_messages from anon, authenticated;
grant select, insert, update, delete
  on public.friend_chats, public.friend_messages to service_role;

-- Only the API may call these (see the same block in 0004).
do $$
declare
  f text;
begin
  foreach f in array array[
    'public.chat_allowed(uuid, uuid)',
    'public.chat_open(uuid, uuid, uuid)',
    'public.chat_close(uuid, uuid)',
    'public.chat_read(uuid, uuid, bigint, bigint, int)',
    'public.chat_send(uuid, uuid, uuid, text)',
    'public.chat_seen(uuid, uuid, bigint)',
    'public.chat_overview(uuid)',
    'public.chat_unread(uuid)',
    'public.chat_watch(uuid[])'
  ] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end;
$$;

-- Let the API see the new functions straight away.
notify pgrst, 'reload schema';
