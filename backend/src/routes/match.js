import { pause } from '../store/progress.js';
import { startConversation, publish, conversationSnapshot } from './conversation.js';
import { randomUUID } from 'node:crypto';
import { Router } from 'express';
import { z } from 'zod';
import { HttpError } from '../errors.js';
import { MISSION_ID } from '../missions.js';
import { parseBody } from '../validation.js';
import { silentNotifier } from '../notifications.js';
import { createRelay } from '../relay.js';

const request = z.discriminatedUnion('mode', [
  z.strictObject({ mode: z.literal('quick'), lesson:z.string().regex(MISSION_ID).optional(), languageId: z.int().positive().optional() }),
  z.strictObject({
    mode: z.literal('preference'),
    languageId: z.int().positive(),
    exchange: z.enum(['mutual', 'one_way', 'fellow']),
    level: z.enum(['any', 'fluent', 'beginner', 'intermediate', 'advanced']),
    topics: z.array(z.int().positive()).max(50),
  }),
]);

function entry(id, profile, input) {
  if (profile.status !== 'active' || !profile.onboardingCompleted) {
    throw new HttpError(403, 'inactive', 'An active, complete profile is required.');
  }
  const { displayName, country, avatarUrl, learning, speaks, interests } = profile;
  const target = input.languageId === undefined ? learning[0] :
    learning.find(s => s.languageId === input.languageId);
  const topics = input.topics ?? [];
  if (!target || topics.some(t => !interests.some(i => i.id === t)) ||
      (input.level && input.level !== 'any' &&
        (input.exchange === 'fellow') === (input.level === 'fluent'))) {
    throw new HttpError(422, 'invalid_filters', 'Check your language, level and topics.');
  }
  return {
    id, ticket: randomUUID(), target, topics, lesson:input.lesson, exchange: input.exchange, level: input.level,
    partner: { displayName, country, avatarUrl, learning, speaks, interests },
    state: 'searching', expiry: Date.now() + 35000,
  };
}

function accepts(a, b) {
  const choices = b.topics.length ? b.topics : b.partner.interests.map(i => i.id);
  return !a.topics.length || a.topics.some(t => choices.includes(t));
}

function speaks(a, b) {
  return a.partner.speaks.some(s => s.languageId === b.target.languageId);
}

// Only an open Quick Match can volunteer as the fluent side of one-way practice.
function plan(a, b) {
  if (!accepts(a, b) || !accepts(b, a)) return;
  const allows = mode => (!a.exchange || a.exchange === mode) && (!b.exchange || b.exchange === mode);
  if (allows('mutual') && speaks(a,b) && speaks(b,a)) {
    return { exchange: 'mutual', languages: [a.target.name, b.target.name] };
  }
  const levelFits = (x,y) => !x.level || x.level === 'any' || x.level === y.target.level;
  if (allows('fellow') && a.target.languageId === b.target.languageId &&
      levelFits(a,b) && levelFits(b,a)) {
    return { exchange: 'fellow', languages: [a.target.name] };
  }
  for (const [student, helper] of [[a,b],[b,a]]) {
    if (student.exchange === 'one_way' && !helper.exchange && !helper.lesson && speaks(helper,student)) {
      return { exchange: 'one_way', languages: [student.target.name] };
    }
  }
}

// One queue per API process. All mutations between awaits are synchronous.
export function matchRoutes(store,progress,notify=silentNotifier,relay=createRelay()) {
  const router = Router();
  const live = new Map();
  router.use((_req,res,next) => { res.set('Cache-Control','no-store'); next(); });

  function end(a, reason, now=Date.now()) {
    pause(a.plan,now);
    const plan = a.plan;
    if (plan?.sessionId && !plan.closed) {
      plan.closed = true;
      // After the insert, so the end time never arrives first.
      Promise.resolve(plan.recorded)
        .then(() => store.endSession(plan.sessionId))
        .catch(() => console.error('Could not record the end of a practice session.'));
      void plan.relay?.release();
    }
    for (const x of [a, a.peer].filter(Boolean)) {
      if (x.call) void progress.finish(x);
      live.delete(x.id);
      clearTimeout(x.timer);
      x.state = reason;
      x.wake?.();
    }
  }

  function expire(x) {
    if (x.deadline <= Date.now()) end(x,'timeout');
    else if (x.expiry <= Date.now() || x.peer?.expiry <= Date.now()) end(x,'left',Math.min(x.expiry,x.peer?.expiry??Infinity)-35000);
  }

  function touch(x) {
    clearTimeout(x.timer);
    x.expiry = Date.now() + 35000;
    x.timer = setTimeout(() => expire(x), Math.min(x.expiry,x.deadline ?? Infinity) - Date.now()+1);
    x.timer.unref();
  }

  function current(req) {
    const x = live.get(req.user.id);
    if (!x || x.ticket !== req.params.ticket) return;
    expire(x);
    return live.get(x.id);
  }

  function snapshot(x, after = 0) {
    if (!x) return {state:'ended'};
    const {ticket,state} = x;
    if (!x.peer || !live.has(x.id)) return {ticket,state};
    const {exchange,languages,lesson,sessionId} = x.plan;
    return {ticket,state, partner:x.peer.partner, exchange,languages,lesson,sessionId,
      ...(x.call ? conversationSnapshot(x, after) : {}),
      remainingMs: x.deadline ? Math.max(0,x.deadline-Date.now()) : null};
  }

  router.put('/', async (req,res) => {
    const input = parseBody(request,req.body);
    const {id,email} = req.user;
    // Anyone either person blocked is never offered as a partner.
    const [profile, blocked] = await Promise.all([store.getProfile(id,email), store.blockedWith(id)]);
    const x = entry(id,profile,input);
    const existing = live.get(id);
    if (existing) expire(existing);
    if (live.has(id)) throw new HttpError(409,'busy','Already matching. Close the other search or retry in 35 seconds.');
    for (const y of live.values()) {
      expire(y);
      if (!live.has(y.id) || y.state !== 'searching' || blocked.has(y.id)) continue;
      const agreed = plan(x,y);
      if (!agreed || (x.lesson && y.lesson && x.lesson !== y.lesson)) continue;
      if (x.lesson || y.lesson) agreed.lesson = x.lesson || y.lesson;
      x.peer = y;
      y.peer = x;
      x.plan = y.plan = agreed;
      x.state = y.state = 'found';
      x.deadline = y.deadline = Date.now()+24000;
      y.wake?.();
      // The newcomer sees the partner in this response; the one who was
      // waiting may have put the app aside, so their phone is told too.
      notify.partnerFound(y.id, y.target.name, y.deadline-Date.now());
      break;
    }
    live.set(id,x);
    touch(x);
    res.json(snapshot(x));
  });

  router.get('/:ticket', async (req,res) => {
    const x = current(req);
    if (x) touch(x);
    const after = Number(req.query.after || 0);
    if (!Number.isSafeInteger(after) || after < 0) {
      throw new HttpError(422, 'invalid_cursor', 'Invalid event cursor.');
    }
    if (x && req.query.since === x.state && (!x.call || after === x.call.version)) {
      if (x.wake) throw new HttpError(409,'busy','Another request is already waiting.');
      await new Promise(resolve => {
        const timer = setTimeout(wake,10000);
        function wake() {
          clearTimeout(timer);
          res.off('close',wake);
          delete x.wake;
          resolve();
        }
        x.wake = wake;
        res.once('close',wake);
      });
      if (live.get(x.id) === x) expire(x);
    }
    if (!res.destroyed) res.json(snapshot(x, after));
  });

  router.put('/:ticket/accept', async (req,res) => {
    const x = current(req);
    if (!x || x.state !== 'found') return res.json(snapshot(x));
    const status = await store.getAccountStatus(x.id);
    if (current(req) !== x) return res.json({state:'ended'});
    if (status !== 'active') {
      end(x,'left');
      throw new HttpError(403,'inactive','An active account is required.');
    }
    if (x.state === 'found') {
      x.state = 'waiting';
      if (x.peer.state === 'waiting') {
        // Both said yes in time, so the accept window no longer applies while
        // relay passwords are fetched: one per person, only for calls that start.
        x.deadline = x.peer.deadline = undefined;
        const sessionId = randomUUID();
        const relayed = await relay.forCall(sessionId);
        if (current(req) !== x || x.state !== 'waiting' || x.peer.state !== 'waiting') {
          void relayed.release();
          return res.json(snapshot(current(req)));
        }
        x.state = x.peer.state = 'confirmed';
        x.plan.sessionId = sessionId;
        x.plan.relay = relayed;
        // Who talked and when, never what was said: reports refer to it.
        x.plan.recorded = store.recordSession({
          id: x.plan.sessionId, userA: x.peer.id, userB: x.id,
          exchange: x.plan.exchange, languages: x.plan.languages, lesson: x.plan.lesson,
        }).catch(() => console.error('Could not record a practice session.'));
        startConversation(x, x.peer, relayed.servers);
        touch(x.peer);
        x.peer.wake?.();
      }
      touch(x);
      x.wake?.();
    }
    res.json(snapshot(x));
  });

  router.put('/:ticket/events', (req,res) => {
    publish(current(req), req.body);
    res.status(204).end();
  });

  router.delete('/:ticket', (req,res) => {
    const x = current(req);
    if (x) end(x,x.state === 'found' ? 'declined' : 'left');
    res.status(204).end();
  });
  return router;
}
