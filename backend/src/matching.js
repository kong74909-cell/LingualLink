import { randomUUID } from 'node:crypto';

import { HttpError } from './errors.js';
import { createWatch } from './watch.js';

// As in match_pair (0007_match_queue.sql).
const ACCEPT_MS = 24000;

/** What a member is looking for, and the public profile a partner sees. */
export function searchEntry(profile, input) {
  if (profile.status !== 'active' || !profile.onboardingCompleted) {
    throw new HttpError(403, 'inactive', 'An active, complete profile is required.');
  }
  const { nickname, learning, speaks, interests, country, location } = profile;
  const target = input.languageId === undefined ? learning[0] :
    learning.find(s => s.languageId === input.languageId);
  const topics = input.topics ?? [];
  if (!target || topics.some(t => !interests.some(i => i.id === t)) ||
      (input.level && input.level !== 'any' &&
        (input.exchange === 'fellow') === (input.level === 'fluent'))) {
    throw new HttpError(422, 'invalid_filters', 'Check your language, level and topics.');
  }
  return {
    target, topics, lesson: input.lesson, exchange: input.exchange, level: input.level,
    // Quick Match without a mission: any language they learn, or helping
    // someone in one they speak.
    open: input.mode === 'quick' && !input.lesson,
    partner: publicPartner({ nickname, learning, speaks, interests, country, location }),
  };
}

// Allowlist both new and previously queued partners. Never trust legacy displayName.
function publicPartner({nickname, learning, speaks, interests, country, location}) {
  const alias = nickname?.trim() || 'LinguaLink member';
  return {
    nickname: alias, displayName: alias, learning, speaks, interests,
    country: country || undefined,
    // Only what a member chose to show. The point is about 11 km wide.
    location: location ? { city: location.city, country: location.country, lat: location.lat, lon: location.lon } : undefined,
  };
}

function accepts(a, b) {
  const choices = b.topics.length ? b.topics : b.partner.interests.map(i => i.id);
  return !a.topics.length || a.topics.some(t => choices.includes(t));
}

/** The languages someone would practise, the one they would rather have first. */
function wanted({ open, target, partner }) {
  return open ? [target, ...partner.learning.filter(s => s.languageId !== target.languageId)] : [target];
}

const speaks = (entry, skill) => entry.partner.speaks.some(s => s.languageId === skill.languageId);
const levelFits = (entry, skill) => !entry.level || entry.level === 'any' || entry.level === skill.level;
const wantsFellow = entry => entry.exchange === 'fellow';

// Whether a practising x and b practising y work together, and the languages
// they would use. Someone who asked for a fellow learner only gets one, and
// someone who asked for a fluent partner never does (levelFits).
const EXCHANGES = {
  mutual: (a, x, b, y) => !wantsFellow(a) && !wantsFellow(b) &&
    speaks(a, y) && speaks(b, x) && [x.name, y.name],
  fellow: (a, x, b, y) => x.languageId === y.languageId &&
    levelFits(a, y) && levelFits(b, x) && [x.name],
  // Only an open Quick Match volunteers as the fluent side.
  one_way: (a, x, b, y) =>
    (b.open && !wantsFellow(a) && speaks(b, x) && [x.name]) ||
    (a.open && !wantsFellow(b) && speaks(a, y) && [y.name]),
};

/**
 * The exchange type they asked for comes first, but is no reason to keep
 * apart two people who can practise together: both still decide whether to
 * accept, and see how they would practise.
 */
function exchangeFor(a, b) {
  if (!accepts(a, b) || !accepts(b, a)) return;
  const asked = [a.exchange, b.exchange].filter(Boolean);
  for (const exchange of new Set([...asked, 'mutual', 'fellow', 'one_way'])) {
    for (const x of wanted(a)) {
      for (const y of wanted(b)) {
        const languages = EXCHANGES[exchange](a, x, b, y);
        if (languages) return { exchange, languages };
      }
    }
  }
}

/** Whether a plan is what someone asked for, not only something that fits. */
const suits = (entry, plan) => !entry.exchange || entry.exchange === plan.exchange;

/** How two people would practise together, or undefined if they do not fit. */
export function planFor(a, b) {
  if (a.lesson && b.lesson && a.lesson !== b.lesson) return;
  const plan = exchangeFor(a, b);
  const lesson = a.lesson || b.lesson;
  return plan && lesson ? { ...plan, lesson } : plan;
}

/**
 * Searches, invitations and live calls. Everything that matters is in the
 * database, so any API server can handle any request of a match; this keeps
 * only the requests waiting on this server.
 */
export function createMatching({ store, progress, notify, relay, sealer, watch: watchOptions }) {
  const watch = createWatch(ids => store.watchMatches(ids), watchOptions);

  function open(text, what) {
    try { return sealer.open(text); }
    catch { console.error(`Could not read ${what}. Do all API servers use the same Supabase secret key?`); }
  }

  /** Finishes what a match that ended leaves to do outside the database. */
  function wrapUp(ended) {
    if (!ended) return;
    watch.nudge(ended.users);
    if (ended.relay) void relay.release(open(ended.relay, 'the relay passwords') ?? []);
    if (ended.practised) for (const id of ended.users) void progress.settle(id);
  }

  /** The match as the app sees it. */
  function view(ticket, x) {
    if (x.state === 'ended') return { state: 'ended' };
    if (!x.plan) return { ticket, state: x.state };
    const call = x.state === 'confirmed' && {
      host: x.host,
      iceServers: open(x.servers, 'the call servers') ?? [],
      version: x.version,
      events: x.events.flatMap(({ seq, body }) => {
        const event = open(body, 'a call event');
        return event ? [{ ...event, seq }] : [];
      }),
    };
    return { ticket, state: x.state, partner: x.partner && publicPartner(x.partner), ...x.plan, sessionId: x.sessionId ?? undefined,
      ...call, remainingMs: x.remainingMs };
  }

  async function read(userId, ticket, after) {
    const x = await store.readMatch(userId, ticket, after);
    wrapUp(x.ended);
    return x;
  }

  return {
    async join(userId, entry) {
      const ticket = randomUUID();
      const { candidates, ended } = await store.joinMatch(userId, ticket, entry);
      wrapUp(ended);
      const choices = candidates.flatMap((c) => {
        const plan = planFor(entry, c.entry);
        return plan ? [{ ...c, plan, exact: suits(entry, plan) && suits(c.entry, plan) }] : [];
      });
      // Whoever has waited longest, after anyone who is exactly what both asked for.
      choices.sort((a, b) => b.exact - a.exact);
      if (!choices.length) return { ticket, state: 'searching' };
      const partnerId = await store.pairMatch(userId, ticket, choices);
      if (partnerId) {
        watch.nudge([partnerId]);
        // The newcomer sees the partner in this response; the one who was
        // waiting may have put the app aside, so their phone is told too.
        // A mutual plan has the newcomer's language first, then theirs.
        const { plan } = choices.find((c) => c.userId === partnerId);
        notify.partnerFound(partnerId, plan.languages.at(-1), ACCEPT_MS);
      }
      // Someone on another server may have paired this member meanwhile.
      return view(ticket, await read(userId, ticket));
    },

    /** Answers at once if the app is behind, otherwise when something changes. */
    async poll(userId, ticket, { since, after, res }) {
      const waiting = watch.begin(userId, ticket);
      try {
        let x = await read(userId, ticket, after);
        const upToDate = x.rev !== undefined && x.state === since &&
          (x.state !== 'confirmed' || x.version === after);
        if (upToDate) {
          await waiting.change(x.rev, res);
          // Nobody is there any more: do not renew their ticket.
          if (res.destroyed) return;
          x = await read(userId, ticket, after);
        }
        return view(ticket, x);
      } finally {
        waiting.end();
      }
    },

    async accept(userId, ticket) {
      const { both, ended } = await store.acceptMatch(userId, ticket);
      wrapUp(ended);
      if (both) {
        // Relay passwords are only for calls that start: one per person.
        const sessionId = randomUUID();
        const { servers: [mine, theirs], passwords } = await relay.forCall(sessionId);
        let call = {};
        try {
          call = await store.startMatch(userId, ticket, {
            sessionId,
            servers: sealer.seal(mine),
            partnerServers: sealer.seal(theirs),
            relay: passwords.length ? sealer.seal(passwords) : null,
          });
        } finally {
          if (!call.started) void relay.release(passwords);
        }
        watch.nudge(call.users);
        wrapUp(call.ended);
      }
      watch.nudge([userId]);
      return view(ticket, await read(userId, ticket));
    },

    async publish(userId, ticket, event) {
      if (event.type === 'media') return store.matchMedia(userId, ticket, event);
      const chat = event.type === 'chat';
      const users = await store.publishMatch(userId, ticket, {
        type: event.type,
        body: sealer.seal(chat ? { ...event, mine: false } : event),
        own: chat ? sealer.seal({ ...event, mine: true }) : null,
      });
      watch.nudge(users);
    },

    async leave(userId, ticket) {
      wrapUp(await store.leaveMatch(userId, ticket));
    },

    /** Ends matches nobody is polling, whichever server they were on. */
    async sweep() {
      const { ended, unsaved } = await store.sweepMatches();
      ended.forEach(wrapUp);
      for (const id of unsaved) void progress.settle(id);
    },
  };
}
