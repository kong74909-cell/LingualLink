import { connection } from '../store/progress.js';
import { createHmac } from 'node:crypto';
import { z } from 'zod';
import { HttpError } from '../errors.js';
import { parseBody } from '../validation.js';

const eventSchema = z.discriminatedUnion('type', [
  z.strictObject({ type: z.literal('chat'), text: z.string().trim().min(1).max(1000) }),
  z.strictObject({ type: z.literal('ready') }),
  z.strictObject({ type: z.literal('media'), connected:z.boolean(), sequence:z.int().positive(),
    offset:z.int().min(-720).max(840) }),
  z.strictObject({ type: z.literal('offer'), sdp: z.string().min(1).max(64000) }),
  z.strictObject({ type: z.literal('answer'), sdp: z.string().min(1).max(64000) }),
  z.strictObject({
    type: z.literal('ice'),
    candidate: z.string().min(1).max(2048),
    mid: z.string().max(64).nullable(),
    index: z.int().nonnegative().nullable(),
  }),
]);

// Optional coturn REST credentials. Only the expiring password leaves the API.
function iceServers(sessionId) {
  const servers = [{ urls: process.env.STUN_URL || 'stun:stun.l.google.com:19302' }];
  const { TURN_URLS, TURN_SECRET } = process.env;
  if (TURN_URLS && TURN_SECRET) {
    const username = Math.floor(Date.now()/1000 + 7200) + ':' + sessionId;
    servers.push({
      urls: TURN_URLS.split(',').map(url => url.trim()),
      username,
      credential: createHmac('sha1', TURN_SECRET).update(username).digest('base64'),
    });
  }
  return servers;
}

export function startConversation(first, second) {
  const servers = iceServers(first.plan.sessionId);
  for (const x of [first, second]) {
    x.call = { host: x === first, servers, version: 0, events: [], ready: false };
  }
}

function send(x, event) {
  const call = x.call;
  call.events.push({ ...event, seq: ++call.version });
  // Bound each inbox, including when the recipient has gone offline.
  if (call.events.length > 200) call.events.shift();
  x.wake?.();
}

export function conversationSnapshot(x, after) {
  const {host, servers, events, version} = x.call;
  return { host, iceServers: servers, events: events.filter(e => e.seq > after), version };
}

export function publish(x, body) {
  if (!x?.call || x.state !== 'confirmed') {
    throw new HttpError(409, 'no_session', 'This conversation is not active.');
  }
  const event = parseBody(eventSchema, body);
  const {peer, call} = x;
  if (event.type === 'media') return connection(x,event);
  if (event.type === 'chat') {
    send(x, {...event, mine:true});
    send(peer, {...event, mine:false});
    return;
  }
  if (event.type === 'ready') {
    if (!call.ready) {
      call.ready = true;
      send(peer, event);
    }
    return;
  }
  if (!call.ready || !peer.call.ready ||
      (event.type === 'offer' && !call.host) ||
      (event.type === 'answer' && (call.host || !peer.call.description))) {
    throw new HttpError(409, 'invalid_signal', 'Both partners must join video first.');
  }
  if (event.type !== 'ice') {
    if (call.description) throw new HttpError(409, 'duplicate', 'Already negotiated.');
    call.description = true;
  }
  send(peer, event);
}
