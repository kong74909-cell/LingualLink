-- LinguaLink · 0007 shared matchmaking: searches and live calls in the database
--
-- Run once in the Supabase dashboard after 0001–0006:
-- SQL Editor → New query → paste → Run. Safe to run again.
--
-- What changes
--   * Searches, invitations and live calls used to live in the memory of one
--     API process. They now live here, so any number of API servers can work
--     side by side and a restart no longer loses them.
--   * match_tickets holds one row per member who is searching or in a match,
--     live_matches one row per pair, and match_events the messages waiting to
--     be picked up by each of them.
--   * A finished call waits in practice_results until an API server has added
--     it to each person's Progress, so a crash cannot lose it.
--   * library_locks lets one server at a time change a member's Learn and
--     Progress file.
--
-- Privacy
--   * Chat messages, call signals and relay passwords are encrypted by the API
--     before they get here, so they cannot be read in this database. They are
--     deleted once the app has received them, at the latest when the match
--     ends. Audio and video never pass through here.
--   * The live tables are UNLOGGED: Postgres keeps them out of its change log
--     and physical backups, and empties them after a crash.
--
-- Locking (keep this order, so servers never wait for each other in a circle)
--   1. match_queue_lock(): every change to who is searching or being paired.
--   2. the live_matches row: every change to a match and its two tickets.
--   3. ticket and event rows. A member's own poll locks only their own.
--
-- Access model (as in 0001–0006)
--   * Only the Express API (service-role key) uses these tables and functions.
--     RLS is on with no policies; the public key gets nothing.

-- Live state -----------------------------------------------------------------

create unlogged table if not exists public.live_matches (
  id uuid primary key default gen_random_uuid(),
  -- { exchange, languages, lesson }
  plan jsonb not null,
  -- Both must accept by then. Empty once they have.
  accept_by timestamptz,
  -- Set while the API prepares the call after both accepted.
  start_by timestamptz,
  session_id uuid,
  -- The person whose phone makes the WebRTC offer.
  host_id uuid,
  -- Encrypted: the relay passwords to cancel when the call ends.
  relay text,
  -- Time both were connected, as [[start, end], ...] in epoch milliseconds.
  talking_since timestamptz,
  segments jsonb not null default '[]'::jsonb,
  created_at timestamptz not null default now()
);

-- No foreign key to profiles: a row lasts seconds after its owner is gone.
create unlogged table if not exists public.match_tickets (
  user_id uuid primary key,
  ticket uuid not null,
  -- The last three are kept for a minute, so a partner whose app was between
  -- two requests still learns why the match ended.
  state text not null check (state in (
    'searching', 'found', 'waiting', 'confirmed', 'declined', 'left', 'timeout'
  )),
  match_id uuid references public.live_matches (id),
  -- What they search for, and the public profile a partner sees.
  entry jsonb not null,
  target_id int not null,
  speaks int[] not null,
  joined_at timestamptz not null default now(),
  -- Renewed by every poll. Nobody polling for 35 seconds means they are gone.
  expires_at timestamptz not null,
  -- Goes up with every change the member's app should hear about.
  rev int not null default 0,
  -- Number of the newest event sent to them.
  seq int not null default 0,
  -- Encrypted: their STUN and relay servers.
  servers text,
  ready boolean not null default false,
  described boolean not null default false,
  connected boolean not null default false,
  media_seq int not null default 0,
  utc_offset int
);

create index if not exists match_tickets_searching_idx
  on public.match_tickets (joined_at) where state = 'searching';
create index if not exists match_tickets_match_idx
  on public.match_tickets (match_id);

create unlogged table if not exists public.match_events (
  user_id uuid not null references public.match_tickets (user_id) on delete cascade,
  seq int not null,
  -- Encrypted.
  body text not null check (char_length(body) <= 200000),
  primary key (user_id, seq)
);

create unlogged table if not exists public.library_locks (
  user_id uuid primary key,
  holder uuid not null,
  until timestamptz not null
);

-- Finished calls not yet added to someone's Progress. This one is logged.
create table if not exists public.practice_results (
  user_id uuid not null references public.profiles (id) on delete cascade,
  session_id uuid not null,
  partner_name text not null,
  languages text[] not null,
  utc_offset int not null,
  segments jsonb not null,
  created_at timestamptz not null default now(),
  primary key (user_id, session_id)
);

-- Helpers --------------------------------------------------------------------

create or replace function public.match_queue_lock()
returns void language sql set search_path = '' as $$
  select pg_advisory_xact_lock(20260007);
$$;

create or replace function public.match_ms(p_at timestamptz)
returns bigint language sql immutable set search_path = '' as $$
  select (extract(epoch from p_at) * 1000)::bigint;
$$;

-- Has the time to accept run out, or has either person stopped polling?
create or replace function public.match_overdue(p_match uuid)
returns boolean language sql volatile set search_path = '' as $$
  select coalesce(m.accept_by <= clock_timestamp(), false)
      or coalesce(m.start_by <= clock_timestamp(), false)
      or coalesce((select min(t.expires_at) from public.match_tickets t where t.match_id = m.id)
                  <= clock_timestamp(), true)
    from public.live_matches m
   where m.id = p_match;
$$;

-- Locks the match a ticket belongs to. Null when it is not in one (any more).
create or replace function public.match_lock(p_user uuid, p_ticket uuid)
returns uuid language plpgsql set search_path = '' as $$
declare
  v_match uuid;
begin
  select match_id into v_match
    from public.match_tickets where user_id = p_user and ticket = p_ticket;
  if v_match is null then
    return null;
  end if;
  perform 1 from public.live_matches where id = v_match for update;
  if not found then
    return null;
  end if;
  return v_match;
end;
$$;

-- Stops counting speaking time. The caller holds the match lock.
create or replace function public.match_pause(p_match uuid, p_at timestamptz)
returns void language sql set search_path = '' as $$
  update public.live_matches
     set segments = case when p_at > talking_since
           then segments || jsonb_build_array(
                  jsonb_build_array(public.match_ms(talking_since), public.match_ms(p_at)))
           else segments end,
         talking_since = null
   where id = p_match and talking_since is not null;
$$;

-- Ends a match for both people. The caller holds the match lock. Tells the API
-- whose polls to wake, which relay passwords to cancel and whether there is
-- speaking time to add to Progress.
create or replace function public.match_end(p_match uuid, p_reason text, p_at timestamptz)
returns jsonb language plpgsql set search_path = '' as $$
declare
  m public.live_matches;
  v_users uuid[];
  v_practised boolean := false;
begin
  perform public.match_pause(p_match, p_at);
  select * into m from public.live_matches where id = p_match;
  select array_agg(user_id) into v_users
    from public.match_tickets where match_id = p_match;

  if m.session_id is not null then
    update public.practice_sessions
       set ended_at = greatest(p_at, started_at)
     where id = m.session_id and ended_at is null;

    if jsonb_array_length(m.segments) > 0 then
      insert into public.practice_results
             (user_id, session_id, partner_name, languages, utc_offset, segments)
      select me.user_id, m.session_id,
             coalesce(them.entry -> 'partner' ->> 'displayName', ''),
             array(select jsonb_array_elements_text(m.plan -> 'languages')),
             coalesce(me.utc_offset, 0), m.segments
        from public.match_tickets me
        join public.match_tickets them
          on them.match_id = me.match_id and them.user_id <> me.user_id
        join public.profiles p on p.id = me.user_id
       where me.match_id = p_match
      on conflict do nothing;
      v_practised := true;
    end if;
  end if;

  update public.match_tickets
     set state = p_reason, match_id = null, servers = null, entry = '{}'::jsonb,
         rev = rev + 1, expires_at = clock_timestamp() + interval '60 seconds'
   where match_id = p_match;
  delete from public.match_events where user_id = any (v_users);
  delete from public.live_matches where id = p_match;

  return jsonb_build_object(
    'users', to_jsonb(coalesce(v_users, '{}')),
    'relay', m.relay,
    'practised', v_practised);
end;
$$;

-- Ends a match that has run out of time, and returns what match_end returns;
-- null when it has not. The caller holds the match lock.
create or replace function public.match_expire(p_match uuid)
returns jsonb language plpgsql set search_path = '' as $$
declare
  v_now timestamptz := clock_timestamp();
  v_late boolean;
  v_first timestamptz;
begin
  select coalesce(accept_by <= v_now, false) or coalesce(start_by <= v_now, false)
    into v_late from public.live_matches where id = p_match;
  if not found then
    return null;
  end if;
  if v_late then
    return public.match_end(p_match, 'timeout', v_now);
  end if;
  select min(expires_at) into v_first
    from public.match_tickets where match_id = p_match;
  if v_first is null or v_first <= v_now then
    -- The call was over when they were last heard of, not now.
    return public.match_end(p_match, 'left', coalesce(v_first - interval '35 seconds', v_now));
  end if;
  return null;
end;
$$;

-- Adds an event to someone's inbox. The caller holds the match lock.
create or replace function public.match_append(p_user uuid, p_body text)
returns void language plpgsql set search_path = '' as $$
declare
  v_seq int;
begin
  update public.match_tickets
     set seq = seq + 1, rev = rev + 1
   where user_id = p_user
  returning seq into v_seq;
  insert into public.match_events (user_id, seq, body) values (p_user, v_seq, p_body);
  -- Bound each inbox, in case its owner has gone offline.
  delete from public.match_events where user_id = p_user and seq <= v_seq - 200;
end;
$$;

-- Searching and pairing ------------------------------------------------------

-- Starts a search and lists who could be a partner, longest waiting first. The
-- API picks one by the full matching rules and calls match_pair. Being listed
-- before looking means two people who search at the same moment on different
-- servers cannot miss each other.
create or replace function public.match_join(
  p_user uuid,
  p_ticket uuid,
  p_entry jsonb,
  p_target int,
  p_speaks int[]
)
returns jsonb language plpgsql set search_path = '' as $$
declare
  t public.match_tickets;
  v_ended jsonb;
  v_candidates jsonb;
begin
  perform public.match_queue_lock();
  select * into t from public.match_tickets where user_id = p_user;
  if found then
    if t.match_id is not null and public.match_lock(p_user, t.ticket) is not null then
      v_ended := public.match_expire(t.match_id);
      if v_ended is null then
        raise exception 'match_busy';
      end if;
    elsif t.state = 'searching' and t.expires_at > clock_timestamp() then
      raise exception 'match_busy';
    end if;
    delete from public.match_tickets where user_id = p_user;
  end if;

  insert into public.match_tickets (user_id, ticket, state, entry, target_id, speaks, joined_at, expires_at)
  values (p_user, p_ticket, 'searching', p_entry, p_target, p_speaks,
          clock_timestamp(), clock_timestamp() + interval '35 seconds');

  select coalesce(jsonb_agg(c.item order by c.joined_at), '[]'::jsonb) into v_candidates
    from (
      select o.joined_at,
             jsonb_build_object('userId', o.user_id, 'ticket', o.ticket, 'entry', o.entry) as item
        from public.match_tickets o
       where o.state = 'searching'
         and o.user_id <> p_user
         and o.expires_at > clock_timestamp()
         -- Every kind of match needs at least one of these.
         and (o.target_id = p_target or p_target = any (o.speaks) or o.target_id = any (p_speaks))
         -- Anyone either person blocked is never offered as a partner.
         and not exists (
           select 1 from public.user_blocks b
            where (b.blocker_id = p_user and b.blocked_id = o.user_id)
               or (b.blocker_id = o.user_id and b.blocked_id = p_user))
       order by o.joined_at
       limit 200
    ) c;

  return jsonb_build_object('candidates', v_candidates, 'ended', v_ended);
end;
$$;

-- An earlier version took one partner at a time.
drop function if exists public.match_pair(uuid, uuid, uuid, uuid, jsonb);

-- Pairs the caller with the first of p_choices who is still searching, and
-- returns that person's id. Choices are [{ userId, ticket, plan }, ...], best
-- first; taking them all at once saves a round trip for everyone who was
-- matched meanwhile. Null when none is left, or when the caller is no longer
-- searching, usually because another server has just paired them.
create or replace function public.match_pair(p_user uuid, p_ticket uuid, p_choices jsonb)
returns uuid language plpgsql set search_path = '' as $$
declare
  c jsonb;
  v_match uuid;
  v_other uuid;
begin
  perform public.match_queue_lock();
  perform 1 from public.match_tickets
    where user_id = p_user and ticket = p_ticket and state = 'searching'
      and expires_at > clock_timestamp();
  if not found then
    return null;
  end if;

  for c in
    select e.value from jsonb_array_elements(p_choices) with ordinality as e (value, place)
     order by e.place
  loop
    select user_id into v_other
      from public.match_tickets
     where user_id = (c ->> 'userId')::uuid and ticket = (c ->> 'ticket')::uuid
       and user_id <> p_user and state = 'searching' and expires_at > clock_timestamp();
    if found then
      insert into public.live_matches (plan, accept_by)
      values (c -> 'plan', clock_timestamp() + interval '24 seconds')
      returning id into v_match;
      update public.match_tickets
         set state = 'found', match_id = v_match, rev = rev + 1
       where user_id in (p_user, v_other);
      return v_other;
    end if;
  end loop;
  return null;
end;
$$;

-- Following a match ----------------------------------------------------------

-- What a member's app should show now. Also renews their ticket and deletes
-- the events their app has already received.
create or replace function public.match_read(
  p_user uuid,
  p_ticket uuid,
  p_after int default 0
)
returns jsonb language plpgsql set search_path = '' as $$
declare
  t public.match_tickets;
  m public.live_matches;
  v_partner jsonb;
  v_ended jsonb;
begin
  -- Ends as soon as it has read a state nobody changed halfway.
  for i in 1..5 loop
    select * into t from public.match_tickets where user_id = p_user and ticket = p_ticket;
    if not found then
      return jsonb_build_object('state', 'ended');
    end if;
    if t.state in ('declined', 'left', 'timeout') then
      return jsonb_build_object('state', t.state, 'ended', v_ended);
    end if;

    if t.match_id is null then
      if t.expires_at <= clock_timestamp() then
        return jsonb_build_object('state', 'ended');
      end if;
    elsif coalesce(public.match_overdue(t.match_id), true) then
      if public.match_lock(p_user, p_ticket) is not null then
        v_ended := public.match_expire(t.match_id);
      end if;
      continue;
    end if;

    update public.match_tickets
       set expires_at = clock_timestamp() + interval '35 seconds'
     where user_id = p_user and ticket = p_ticket
       and state in ('searching', 'found', 'waiting', 'confirmed')
    returning * into t;
    if not found then
      continue;
    end if;
    if t.state = 'searching' then
      return jsonb_build_object('state', t.state, 'rev', t.rev);
    end if;

    select * into m from public.live_matches where id = t.match_id;
    if not found then
      continue;
    end if;
    select o.entry -> 'partner' into v_partner
      from public.match_tickets o
     where o.match_id = t.match_id and o.user_id <> p_user;
    delete from public.match_events where user_id = p_user and seq <= p_after;

    return jsonb_build_object(
      'state', t.state,
      'rev', t.rev,
      'plan', m.plan,
      'partner', v_partner,
      'remainingMs', case when m.accept_by is not null then
        greatest(0, public.match_ms(m.accept_by) - public.match_ms(clock_timestamp())) end,
      'sessionId', m.session_id,
      'host', m.host_id = p_user,
      'servers', t.servers,
      'version', t.seq,
      'events', (
        select coalesce(jsonb_agg(jsonb_build_object('seq', e.seq, 'body', e.body) order by e.seq), '[]'::jsonb)
          from public.match_events e
         where e.user_id = p_user and e.seq > p_after and e.seq <= t.seq));
  end loop;
  raise exception 'match_unstable';
end;
$$;

-- Whether anything changed for members whose apps are waiting for news. One
-- call covers everyone waiting on an API server.
create or replace function public.match_watch(p_users uuid[])
returns jsonb language sql volatile set search_path = '' as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'userId', t.user_id, 'ticket', t.ticket, 'rev', t.rev,
           'due', t.expires_at <= clock_timestamp()
                  or (t.match_id is not null and coalesce(public.match_overdue(t.match_id), true))
         )), '[]'::jsonb)
    from public.match_tickets t
   where t.user_id = any (p_users);
$$;

-- Says yes. `both` is true for exactly one caller, once both people have: that
-- server then prepares the call and has 15 seconds to call match_start.
create or replace function public.match_accept(p_user uuid, p_ticket uuid)
returns jsonb language plpgsql set search_path = '' as $$
declare
  v_match uuid := public.match_lock(p_user, p_ticket);
  v_ended jsonb;
  v_both boolean;
begin
  if v_match is null then
    return jsonb_build_object('both', false);
  end if;
  v_ended := public.match_expire(v_match);
  if v_ended is not null then
    return jsonb_build_object('both', false, 'ended', v_ended);
  end if;

  update public.match_tickets
     set state = 'waiting', rev = rev + 1,
         expires_at = clock_timestamp() + interval '35 seconds'
   where user_id = p_user and ticket = p_ticket and state = 'found';
  if not found then
    return jsonb_build_object('both', false);
  end if;

  select bool_and(state = 'waiting') into v_both
    from public.match_tickets where match_id = v_match;
  if v_both then
    -- Both said yes in time, so the accept window no longer applies.
    update public.live_matches
       set accept_by = null, start_by = clock_timestamp() + interval '15 seconds'
     where id = v_match;
  end if;
  return jsonb_build_object('both', v_both);
end;
$$;

-- Opens the call both people accepted, and records who talked and when (never
-- what was said), because reports refer to it.
create or replace function public.match_start(
  p_user uuid,
  p_ticket uuid,
  p_session uuid,
  p_servers text,
  p_partner_servers text,
  p_relay text
)
returns jsonb language plpgsql set search_path = '' as $$
declare
  v_match uuid := public.match_lock(p_user, p_ticket);
  v_ended jsonb;
  v_partner uuid;
  m public.live_matches;
begin
  if v_match is null then
    return jsonb_build_object('started', false);
  end if;
  v_ended := public.match_expire(v_match);
  if v_ended is not null then
    return jsonb_build_object('started', false, 'ended', v_ended);
  end if;
  select * into m from public.live_matches where id = v_match;
  if m.start_by is null or m.session_id is not null then
    return jsonb_build_object('started', false);
  end if;

  select user_id into v_partner
    from public.match_tickets where match_id = v_match and user_id <> p_user;
  insert into public.practice_sessions (id, user_a, user_b, exchange_type, languages, lesson)
  values (p_session, v_partner, p_user, m.plan ->> 'exchange',
          array(select jsonb_array_elements_text(m.plan -> 'languages')), m.plan ->> 'lesson');
  update public.live_matches
     set start_by = null, session_id = p_session, host_id = p_user, relay = p_relay
   where id = v_match;
  update public.match_tickets
     set state = 'confirmed', rev = rev + 1,
         servers = case when user_id = p_user then p_servers else p_partner_servers end,
         expires_at = clock_timestamp() + interval '35 seconds'
   where match_id = v_match;
  return jsonb_build_object('started', true, 'users', jsonb_build_array(p_user, v_partner));
end;
$$;

-- Stops searching, declines an invitation or hangs up.
create or replace function public.match_leave(p_user uuid, p_ticket uuid)
returns jsonb language plpgsql set search_path = '' as $$
declare
  t public.match_tickets;
  v_match uuid;
  v_ended jsonb;
begin
  select * into t from public.match_tickets where user_id = p_user and ticket = p_ticket;
  if not found then
    return null;
  end if;
  if t.state = 'searching' then
    perform public.match_queue_lock();
    delete from public.match_tickets
     where user_id = p_user and ticket = p_ticket and state = 'searching';
    if found then
      return null;
    end if;
    -- Paired a moment ago: carry on and leave that match.
  end if;

  v_match := public.match_lock(p_user, p_ticket);
  if v_match is null then
    return null;
  end if;
  v_ended := public.match_expire(v_match);
  if v_ended is not null then
    return v_ended;
  end if;
  select * into t from public.match_tickets where user_id = p_user;
  return public.match_end(
    v_match, case when t.state = 'found' then 'declined' else 'left' end, clock_timestamp());
end;
$$;

-- During a call --------------------------------------------------------------

-- Passes on a chat message or a WebRTC signal, already encrypted. Returns the
-- members it was sent to. p_own is the sender's copy of a chat message.
create or replace function public.match_publish(
  p_user uuid,
  p_ticket uuid,
  p_type text,
  p_body text,
  p_own text default null
)
returns jsonb language plpgsql set search_path = '' as $$
declare
  v_match uuid := public.match_lock(p_user, p_ticket);
  m public.live_matches;
  me public.match_tickets;
  them public.match_tickets;
begin
  if v_match is null or public.match_overdue(v_match) then
    raise exception 'no_session';
  end if;
  select * into m from public.live_matches where id = v_match;
  select * into me from public.match_tickets where user_id = p_user;
  select * into them from public.match_tickets where match_id = v_match and user_id <> p_user;
  if me.state <> 'confirmed' then
    raise exception 'no_session';
  end if;

  if p_type = 'chat' then
    perform public.match_append(p_user, p_own);
    perform public.match_append(them.user_id, p_body);
    return jsonb_build_array(p_user, them.user_id);
  end if;

  if p_type = 'ready' then
    if me.ready then
      return '[]'::jsonb;
    end if;
    update public.match_tickets set ready = true where user_id = p_user;
  elsif p_type in ('offer', 'answer', 'ice') then
    if not me.ready or not them.ready
       or (p_type = 'offer' and m.host_id <> p_user)
       or (p_type = 'answer' and (m.host_id = p_user or not them.described)) then
      raise exception 'invalid_signal';
    end if;
    if p_type <> 'ice' then
      if me.described then
        raise exception 'duplicate';
      end if;
      update public.match_tickets set described = true where user_id = p_user;
    end if;
  else
    raise exception 'invalid_signal';
  end if;
  perform public.match_append(them.user_id, p_body);
  return jsonb_build_array(them.user_id);
end;
$$;

-- A phone's video connected or dropped. Only time when both are connected
-- counts as speaking time, never time in the lobby.
create or replace function public.match_media(
  p_user uuid,
  p_ticket uuid,
  p_connected boolean,
  p_sequence int,
  p_offset int
)
returns void language plpgsql set search_path = '' as $$
declare
  v_match uuid := public.match_lock(p_user, p_ticket);
  v_both boolean;
begin
  if v_match is null or public.match_overdue(v_match) then
    raise exception 'no_session';
  end if;
  perform 1 from public.match_tickets where user_id = p_user and state = 'confirmed';
  if not found then
    raise exception 'no_session';
  end if;
  if not (select bool_and(described) from public.match_tickets where match_id = v_match) then
    raise exception 'not_negotiated';
  end if;

  -- Reports can arrive out of order: an older one changes nothing.
  update public.match_tickets
     set media_seq = p_sequence, connected = p_connected,
         utc_offset = coalesce(utc_offset, p_offset)
   where user_id = p_user and media_seq < p_sequence;
  if not found then
    return;
  end if;
  select bool_and(connected) into v_both from public.match_tickets where match_id = v_match;
  if v_both then
    update public.live_matches
       set talking_since = coalesce(talking_since, clock_timestamp())
     where id = v_match;
  else
    perform public.match_pause(v_match, clock_timestamp());
  end if;
end;
$$;

-- Tidying up -----------------------------------------------------------------

-- Ends matches nobody is polling any more and clears old tickets. Every API
-- server runs this now and then; one that finds another at work skips ahead.
create or replace function public.match_sweep()
returns jsonb language plpgsql set search_path = '' as $$
declare
  v_match uuid;
  v_one jsonb;
  v_ended jsonb := '[]'::jsonb;
begin
  perform public.match_queue_lock();
  for v_match in
    select m.id from public.live_matches m
     where public.match_overdue(m.id)
       for update of m skip locked
  loop
    v_one := public.match_expire(v_match);
    if v_one is not null then
      v_ended := v_ended || jsonb_build_array(v_one);
    end if;
  end loop;
  delete from public.match_tickets
   where match_id is null and expires_at <= clock_timestamp();
  delete from public.library_locks where until <= clock_timestamp();

  return jsonb_build_object(
    'ended', v_ended,
    -- Calls the server that ended them should have added to Progress by now.
    'unsaved', (
      select coalesce(jsonb_agg(distinct r.user_id), '[]'::jsonb)
        from public.practice_results r
       where r.created_at < clock_timestamp() - interval '30 seconds'));
end;
$$;

-- Learn and Progress ---------------------------------------------------------

-- Takes the lock on a member's Learn and Progress file and returns the finished
-- calls still to be added to it. Null while another server holds it. A server
-- that dies holding it loses it after 20 seconds.
create or replace function public.library_open(p_user uuid, p_holder uuid)
returns jsonb language plpgsql set search_path = '' as $$
begin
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

-- Releases it. p_saved lists the calls now in the file. They stay on the list
-- if the lock was lost meanwhile, because another server may have overwritten
-- the file; adding a call twice changes nothing.
create or replace function public.library_close(p_user uuid, p_holder uuid, p_saved uuid[])
returns void language plpgsql set search_path = '' as $$
begin
  delete from public.library_locks where user_id = p_user and holder = p_holder;
  if found then
    delete from public.practice_results
     where user_id = p_user and session_id = any (p_saved);
  end if;
end;
$$;

create or replace function public.library_unsaved(p_user uuid)
returns boolean language sql stable set search_path = '' as $$
  select exists (select 1 from public.practice_results where user_id = p_user);
$$;

-- Access ---------------------------------------------------------------------

alter table public.live_matches enable row level security;
alter table public.match_tickets enable row level security;
alter table public.match_events enable row level security;
alter table public.library_locks enable row level security;
alter table public.practice_results enable row level security;

revoke all
  on public.live_matches, public.match_tickets, public.match_events,
     public.library_locks, public.practice_results
  from anon, authenticated;
grant select, insert, update, delete
  on public.live_matches, public.match_tickets, public.match_events,
     public.library_locks, public.practice_results
  to service_role;

-- Only the API may call these (see the same block in 0004).
do $$
declare
  f text;
begin
  foreach f in array array[
    'public.match_queue_lock()',
    'public.match_ms(timestamptz)',
    'public.match_overdue(uuid)',
    'public.match_lock(uuid, uuid)',
    'public.match_pause(uuid, timestamptz)',
    'public.match_end(uuid, text, timestamptz)',
    'public.match_expire(uuid)',
    'public.match_append(uuid, text)',
    'public.match_join(uuid, uuid, jsonb, int, int[])',
    'public.match_pair(uuid, uuid, jsonb)',
    'public.match_read(uuid, uuid, int)',
    'public.match_watch(uuid[])',
    'public.match_accept(uuid, uuid)',
    'public.match_start(uuid, uuid, uuid, text, text, text)',
    'public.match_leave(uuid, uuid)',
    'public.match_publish(uuid, uuid, text, text, text)',
    'public.match_media(uuid, uuid, boolean, int, int)',
    'public.match_sweep()',
    'public.library_open(uuid, uuid)',
    'public.library_close(uuid, uuid, uuid[])',
    'public.library_unsaved(uuid)'
  ] loop
    execute format('revoke all on function %s from public, anon, authenticated', f);
    execute format('grant execute on function %s to service_role', f);
  end loop;
end;
$$;

-- Let the API see the new functions straight away.
notify pgrst, 'reload schema';
