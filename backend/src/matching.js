import { randomUUID } from 'node:crypto';

import { HttpError } from './errors.js';
import { createWatch } from './watch.js';

// As in match_pair (0007_match_queue.sql).
const ACCEPT_MS = 24000;

/** What members read while matching is paused and the admins wrote nothing. */
export const PAUSED_MESSAGE = 'LinguaLink is under maintenance. Please try again later.';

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
    // Quick Match asks nothing, so it goes by "Who do you want to practise
    // with?" in the profile.
    wish: input.exchange ?? profile.exchangeType,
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
const wantsFellow = entry => entry.exchange === 'fellow';

/** Whether the level someone asked for is that of a partner who learns `skill`. */
function levelFits({ level = 'any' }, partner, skill) {
  if (level === 'any') return true;
  // A fluent speaker can be learning the language too.
  return level === 'fluent' ? speaks(partner, skill) : level === skill.level;
}

// Whether a practising x and b practising y work together, and the languages
// they would use. Someone who asked for a fellow learner only gets one, and
// someone who asked for a fluent partner always does (levelFits).
const EXCHANGES = {
  // Two languages: people who both speak and learn the same one are fellows.
  mutual: (a, x, b, y) => x.languageId !== y.languageId && !wantsFellow(a) && !wantsFellow(b) &&
    speaks(a, y) && speaks(b, x) && [[x.name, y.name]],
  fellow: (a, x, b, y) => x.languageId === y.languageId &&
    levelFits(a, b, y) && levelFits(b, a, x) && [[x.name]],
  // Only an open Quick Match volunteers as the fluent side.
  one_way: (a, x, b, y) => [
    ...(b.open && !wantsFellow(a) && speaks(b, x) ? [[x.name]] : []),
    ...(a.open && !wantsFellow(b) && speaks(a, y) ? [[y.name]] : []),
  ],
};

/** Every way two people could practise together, the usual choice first. */
function* plansFor(a, b) {
  for (const exchange of ['mutual', 'fellow', 'one_way']) {
    for (const x of wanted(a)) {
      for (const y of wanted(b)) {
        for (const languages of EXCHANGES[exchange](a, x, b, y) || []) yield { exchange, languages };
      }
    }
  }
}

/**
 * How far a plan is from what someone wants: 0 is exactly that, 1 is another
 * way to practise and 2 is only helping the other person. What they chose for
 * this search counts more than the wish in their profile.
 */
function distance(entry, { exchange, languages }) {
  if (!entry.wish || entry.wish === 'any') return 0;
  const practises = exchange !== 'one_way' || wanted(entry).some(s => s.name === languages[0]);
  return (practises ? Number(exchange !== entry.wish) : 2) * (entry.exchange ? 3 : 1);
}

/**
 * How two people would practise together, and how far that is from what they
 * want, or undefined if they do not fit. A wish decides between the ways that
 * are possible, but is no reason to keep apart two people who can practise
 * together: both still decide whether to accept, and see how they would
 * practise.
 */
export function planFor(a, b) {
  if (a.lesson && b.lesson && a.lesson !== b.lesson) return;
  if (!accepts(a, b) || !accepts(b, a)) return;
  let best;
  for (const plan of plansFor(a, b)) {
    const off = distance(a, plan) + distance(b, plan);
    if (!best || off < best.off) best = { plan, off };
  }
  const lesson = a.lesson || b.lesson;
  if (best && lesson) best.plan.lesson = lesson;
  return best;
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

  /** Whether members can match now, and if not, what to tell them. */
  async function status() {
    const { paused, message } = await store.matchingStatus();
    return { paused, message: paused ? message ?? PAUSED_MESSAGE : null };
  }

  /** The match as the app sees it. */
  async function view(ticket, x) {
    if (x.state === 'ended') {
      // Pausing takes everyone who is searching out of the queue.
      const { paused, message } = await status();
      return paused ? { state: 'paused', message } : { state: 'ended' };
    }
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

  /** Starts a search, or says why nobody can at the moment. */
  async function enter(userId, ticket, entry) {
    try {
      return await store.joinMatch(userId, ticket, entry);
    } catch (error) {
      if (error.code !== 'matching_paused') throw error;
      const { message } = await status();
      throw new HttpError(409, 'matching_paused', message ?? PAUSED_MESSAGE);
    }
  }

  return {
    status,

    async join(userId, entry) {
      const ticket = randomUUID();
      const { candidates, ended } = await enter(userId, ticket, entry);
      wrapUp(ended);
      const choices = candidates.flatMap((c) => {
        const fit = planFor(entry, c.entry);
        return fit ? [{ ...c, ...fit }] : [];
      });
      // Whoever is closest to what both want, then whoever has waited longest.
      choices.sort((a, b) => a.off - b.off);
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
      // Someone on another server may have paired this member meanwhile, or an
      // admin paused matching. The app expects its ticket in any case.
      return { ticket, ...await view(ticket, await read(userId, ticket)) };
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
