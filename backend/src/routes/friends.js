import { Router } from 'express';
import { randomUUID } from 'node:crypto';
import { z } from 'zod';
import { parseBody } from '../validation.js';
import { HttpError } from '../errors.js';
import { perMember } from '../limits.js';
import { silentNotifier } from '../notifications.js';

const HOUR = 3600000;

function conflict() {
  throw new HttpError(409, 'relation_changed', 'This request has changed. Refresh your friends list.');
}

async function inBatches(rows, use) {
  for (let i=0; i<rows.length; i+=6) await Promise.all(rows.slice(i,i+6).map(use));
}

/** The same record means something else to each of the two. */
const stateOf = (r,me) => r.accepted ? 'friends' : r.sender === me ? 'sent' : 'received';

// `news` stays until the one who asked has seen the answer.
function accept(r) {
  Object.assign(r,{accepted:true, at:Date.now(), news:true});
}

// One authoritative record per pair, serialized by the same cross-server
// lease as other private member data. The second index never grants access.
// `ended` runs when two people stop being friends, to delete their chat.
export function friendships(store, progress, ended = async () => {}, notify = silentNotifier) {
  // Who was told about whose request in the last hour, oldest first: sending
  // and cancelling again and again must not make a phone ring each time.
  const told = new Map();
  function tellAsked(me,peer) {
    const now = Date.now(), key = me+' '+peer;
    for (const [k,at] of told) {
      if (now-at < HOUR) break;
      told.delete(k);
    }
    if (told.has(key)) return;
    told.set(key,now);
    notify.friendRequested(peer);
  }

  async function check(a,b) {
    if (!b || a === b || !await store.canConnect(a,b)) {
      throw new HttpError(403,'not_available','This connection is unavailable.');
    }
  }

  async function partner(me, sessionId) {
    const session = await store.getSession(sessionId);
    if (!session?.users.includes(me)) throw new HttpError(404,'unknown_call','Call not found.');
    return session.users.find(id => id !== me);
  }

  // Asking someone who has asked already makes both friends at once.
  async function send(me, sessionId) {
    const peer = await partner(me,sessionId);
    await check(me,peer);
    const [owner,other] = [me,peer].sort();
    // Index first. Interrupted writes leave an inert pointer, never a friendship.
    await progress.change(other, book => {
      (book.contactIndex ??= {})[owner] = true;
    });
    let state;
    await progress.change(owner, book => {
      const contacts = book.contacts ??= {};
      const r = contacts[other];
      if (r?.accepted) throw new HttpError(409,'already_connected','You are already friends.');
      if (r?.sender === me) {
        throw new HttpError(409,'already_connected','You have already sent a request. It is waiting for an answer.');
      }
      if (r) accept(r);
      else contacts[other] = {id:randomUUID(), sender:me, accepted:false, at:Date.now()};
      state = r ? 'friends' : 'sent';
    });
    if (state === 'friends') notify.friendAccepted(peer);
    else tellAsked(me,peer);
    return state;
  }

  // What the summary of a call offers: to ask, to wait or to answer.
  async function after(me, sessionId) {
    const peer = await partner(me,sessionId);
    const [owner,other] = [me,peer].sort();
    const r = peer && (await progress.read(owner)).contacts?.[other];
    return r && await store.canConnect(me,peer) ? {id:r.id, state:stateOf(r,me)} : {state:'none'};
  }

  async function records(me) {
    const book = await progress.read(me);
    const rows = Object.entries(book.contacts ?? {});
    await inBatches(Object.keys(book.contactIndex ?? {}), async owner => {
      const record = (await progress.read(owner)).contacts?.[me];
      if (record) rows.push([owner,record]);
    });
    return rows;
  }

  // `asked` says who sent the request, which only the bell needs.
  async function people(me) {
    const result = [];
    await inBatches(await records(me), async ([peer,r]) => {
      // Both at once. An account that was deleted has no profile to read.
      const profile = store.getProfile(peer);
      profile.catch(()=>{});
      if (!await store.canConnect(me,peer)) return;
      const p = await profile;
      if (p.status !== 'active') return;
      result.push({id:r.id, state:stateOf(r,me), nickname:p.nickname || 'LinguaLink member',
        // Since when they are friends, or the request waits.
        ...(r.at ? {at:new Date(r.at).toISOString()} : {}),
        ...(r.accepted ? {name:p.displayName, avatarUrl:p.avatarUrl} : {}),
        ...(isNews(r,me) ? {new:true} : {}), asked:r.sender === me});
    });
    return result;
  }

  async function list(me) {
    const contacts = (await people(me)).map(({asked, ...contact}) => contact);
    return contacts.sort((a,b)=>a.nickname.localeCompare(b.nickname));
  }

  const isNews = (r,me) => Boolean(r.accepted && r.news && r.sender === me);

  // For the badges: requests to answer, and my own that were accepted since I
  // last looked.
  async function news(me) {
    const count = {requests:0, accepted:0};
    const rows = (await records(me)).filter(([,r]) => stateOf(r,me) === 'received' || isNews(r,me));
    await inBatches(rows, async ([peer,r]) => {
      if (await store.canConnect(me,peer)) count[r.accepted ? 'accepted' : 'requests']++;
    });
    return count;
  }

  // The other person in an accepted friendship that both may still use.
  async function peer(me,id) {
    const row = (await records(me)).find(([,r]) => r.id === id && r.accepted);
    return row && await store.canConnect(me,row[0]) ? row[0] : null;
  }

  async function change(me,id,action) {
    const row = (await records(me)).find(([,r]) => r.id === id);
    if (!row) conflict();
    const [peer] = row;
    if (action === 'accept') await check(me,peer);
    // Before, so a failure can be tried again, and after, in case the chat was
    // opened once more in between.
    if (action === 'remove') await ended(me,peer);
    const [owner,other] = [me,peer].sort();
    await progress.change(owner, book => {
      const r = book.contacts?.[other];
      if (!r || r.id !== id) conflict();
      const allowed = r.accepted ? ['remove','seen'] : r.sender === me ? ['cancel'] : ['accept','reject'];
      if (!allowed.includes(action)) conflict();
      if (action === 'accept') accept(r);
      else if (action === 'seen') { if (isNews(r,me)) delete r.news; }
      else delete book.contacts[other];
    });
    if (action === 'remove') await ended(me,peer);
    if (action === 'accept') notify.friendAccepted(peer);
  }

  async function disconnect(a,b) {
    const [owner,other] = [a,b].sort();
    await progress.change(owner, book => { if (book.contacts) delete book.contacts[other]; });
    await ended(a,b);
  }

  // An account is being deleted: takes them off everyone's list, with their
  // chats and requests. May run twice.
  async function leave(me) {
    const {contacts = {}, contactIndex = {}} = await progress.read(me);
    const peers = [...new Set([...Object.keys(contacts),...Object.keys(contactIndex)])];
    await inBatches(peers, async other => {
      await ended(me,other);
      try {
        await progress.change(other, book => {
          if (book.contacts) delete book.contacts[me];
          if (book.contactIndex) delete book.contactIndex[me];
        });
      } catch (error) {
        // They have deleted their account too.
        if (error.code !== 'account_deleted') throw error;
      }
    });
  }
  return {send,after,list,people,news,peer,change,disconnect,leave};
}

const messagesQuery = z.strictObject({
  after: z.coerce.number().int().min(0).optional(),
  before: z.coerce.number().int().positive().optional(),
  wait: z.literal('0').optional(),
});
const newMessage = z.strictObject({ text: z.string().trim().min(1).max(1000), clientId: z.uuid() });

export function friendRoutes(service, chats) {
  const router = Router();
  router.use((_req,res,next)=>{res.set('Cache-Control','private, no-store');next();});
  router.get('/',async (req,res)=>{
    const [contacts,talks] = await Promise.all([service.list(req.user.id),chats.overview(req.user.id)]);
    res.json({contacts:contacts.map(c=>c.state === 'friends' ? {...c,...talks.get(c.id)} : c)});
  });
  router.get('/unread',async (req,res)=>{
    const [unread,news] = await Promise.all([chats.unread(req.user.id),service.news(req.user.id)]);
    res.json({unread,...news});
  });
  router.get('/call/:sessionId',async (req,res)=>
    res.json(await service.after(req.user.id,parseBody(z.uuid(),req.params.sessionId))));
  router.get('/:id/messages',async (req,res)=>{
    const id = parseBody(z.uuid(),req.params.id);
    const {after,before,wait} = parseBody(messagesQuery,req.query);
    const page = after === undefined
      ? await chats.page(req.user.id,id,before)
      : await chats.follow(req.user.id,id,after,res,{wait:wait !== '0'});
    if (!res.destroyed) res.json(page);
  });
  router.post('/:id/messages',
    perMember({identifier:'messages',minutes:1,limit:60,
      error:{code:'too_many_messages',message:'You are sending messages too fast. Wait a moment.'}}),
    async (req,res)=>{
      const id = parseBody(z.uuid(),req.params.id);
      res.status(201).json(await chats.send(req.user.id,id,parseBody(newMessage,req.body)));
    });
  router.post('/',perMember({identifier:'friend-requests',minutes:60,limit:30}),async (req,res)=>{
    const {sessionId} = parseBody(z.strictObject({sessionId:z.uuid()}),req.body);
    res.status(201).json({sent:true, state:await service.send(req.user.id,sessionId)});
  });
  router.put('/:id',async (req,res)=>{
    const id = parseBody(z.uuid(),req.params.id);
    const {action} = parseBody(z.strictObject({action:z.enum(['accept','reject','cancel','remove','seen'])}),req.body);
    await service.change(req.user.id,id,action);
    res.status(204).end();
  });
  return router;
}
