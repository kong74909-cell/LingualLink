import { dayKey } from '../store/progress.js';
import { Router } from 'express';
import { z } from 'zod';
import { addSpoken, finishLesson, LESSON_KEY, UNIT_KEY } from '../course.js';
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
  // A finished practice lesson. The id of the attempt makes a repeated request harmless.
  z.strictObject({type:z.literal('lesson'), lesson:z.string().regex(LESSON_KEY), mistakes:z.int().min(0).max(200),
    attempt:z.string().regex(/^[a-z0-9]{8,40}$/)}),
  // Course words said correctly in pronunciation practice. Only the words are sent, never a recording.
  z.strictObject({type:z.literal('spoken'), unit:z.string().regex(UNIT_KEY), words:z.array(term).min(1).max(20)}),
]);

// What was done offline keeps its own day if it is sent within this many days.
const LATE_DAYS = 7;

/**
 * The day a change counts for: today on the phone, or the day it was done when
 * the phone was offline then. A day out of range counts as today, so a wrong
 * clock loses nothing. A check-in is always for today.
 */
function dayOf(change, claimed, offset, now = Date.now()) {
  const today = dayKey(now,offset);
  if (!claimed || change.type === 'checkin') return today;
  return claimed >= dayKey(now - LATE_DAYS*86400000,offset) && claimed <= today ? claimed : today;
}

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

  // Units, words and sentences of the practice lessons, in every course language.
  router.get('/course',async (_req,res) => {
    res.json({units:await store.getCourse()});
  });

  router.get('/',async (req,res) => {
    res.json(await progress.read(req.user.id));
  });

  router.put('/',async (req,res) => {
    const change = parseBody(action,req.body);
    const offset = parseBody(z.coerce.number().int().min(-720).max(840),req.query.offset ?? 0);
    const day = dayOf(change,req.query.day && parseBody(z.iso.date(),req.query.day),offset);
    if (change.type === 'lesson') {
      const [units,ownLevel] = await Promise.all([
        store.listCourseUnits(),
        store.getLearningLevel(req.user.id,change.lesson.slice(0,2)),
      ]);
      if (!ownLevel) throw new HttpError(409,'not_learning','Add this language to your learning languages first.');
      res.json(await progress.change(req.user.id,book=>finishLesson(book,change,{units,ownLevel,day})));
      return;
    }
    if (change.type === 'spoken') {
      const [,code,unit] = UNIT_KEY.exec(change.unit);
      const [course,ownLevel] = await Promise.all([
        store.listUnitWords(unit,code),
        store.getLearningLevel(req.user.id,code),
      ]);
      if (!ownLevel) throw new HttpError(409,'not_learning','Add this language to your learning languages first.');
      if (!change.words.some(word=>course.includes(word))) {
        throw new HttpError(409,'words_changed','These words have changed. Pull down to refresh, then try again.');
      }
      res.json(await progress.change(req.user.id,book=>addSpoken(book,change,{course,day})));
      return;
    }
    res.json(await progress.change(req.user.id,book=>update(book,change,day)));
  });
  return router;
}
