import { dayKey } from '../store/progress.js';
import { Router } from 'express';
import { z } from 'zod';
import { HttpError } from '../errors.js';
import { MISSION_ID, OBJECTIVES } from '../missions.js';
import { parseBody } from '../validation.js';

const code = z.string().regex(/^[a-z]{2}$/);
const term = z.string().trim().min(1).max(150);
// "<language>:<mission id>", for example "ja:food".
const mission = z.string().regex(new RegExp('^[a-z]{2}:' + MISSION_ID.source.slice(1)));
const action = z.discriminatedUnion('type', [
  z.strictObject({type:z.literal('checkin')}),
  z.strictObject({type:z.literal('objective'), mission, index:z.int().min(0).max(OBJECTIVES-1), done:z.boolean()}),
  z.strictObject({type:z.literal('note'), mission, text:z.string().trim().max(2000)}),
  z.strictObject({type:z.literal('remove'), code, term}),
  z.strictObject({type:z.literal('save'), code, term, meaning:z.string().trim().min(1).max(500),
    reading:z.string().trim().max(150), source:z.string().trim().max(120)}),
]);

function update(book, change, day) {
  if (change.type==='checkin' || change.done || change.type==='save') {
    book.days ??= {};
    book.days[day] ??= 0;
  }
  if (change.type==='checkin') return;
  const {type, ...value} = change;
  if (type === 'objective') {
    const key = change.mission + ':' + change.index;
    book.done = book.done.filter(item => item !== key);
    if (change.done) book.done.push(key);
  } else if (type === 'note') {
    if (change.text) book.notes[change.mission] = change.text;
    else delete book.notes[change.mission];
  } else {
    book.words = book.words.filter(w => w.code !== change.code || w.term !== change.term);
    if (type === 'save') book.words.unshift(value);
  }
  if (Buffer.byteLength(JSON.stringify(book)) > 2000000) {
    throw new HttpError(422,'library_full','Remove some cards before saving more.');
  }
}

export function learnRoutes(store,progress) {
  const router = Router();

  router.use(async (req,res,next) => {
    res.set('Cache-Control','private, no-store');
    if (await store.getAccountStatus(req.user.id) !== 'active') {
      throw new HttpError(403,'inactive','An active account is required.');
    }
    next();
  });

  // Published missions and decks. Drafts never leave the admin panel.
  router.get('/missions',async (_req,res) => {
    res.json(await store.listMissions());
  });

  router.get('/',async (req,res) => {
    res.json(await progress.read(req.user.id));
  });

  router.put('/',async (req,res) => {
    const change = parseBody(action,req.body);
    const offset = parseBody(z.coerce.number().int().min(-720).max(840),req.query.offset ?? 0);
    const day = dayKey(Date.now(),offset);
    res.json(await progress.change(req.user.id,book=>update(book,change,day)));
  });
  return router;
}
