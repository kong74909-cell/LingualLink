import { randomUUID } from 'node:crypto';
import { setTimeout as sleep } from 'node:timers/promises';

import { learningStats } from '../course.js';
import { HttpError } from '../errors.js';

const DAY = 86400000;
export function dayKey(ms, offset) {
  return new Date(ms + offset * 60000).toISOString().slice(0,10);
}

/** Adds a finished call to a member's history and daily speaking time, once. */
export function addCall(book, {sessionId, partner, languages, offset, segments}) {
  const history = book.history ??= [];
  if (history.some(h=>h.id === sessionId)) return;
  const days = book.days ??= {};
  let ms = 0;
  for (const [start,end] of segments) {
    ms += end-start;
    // Allocate exactly the connected portion on either side of midnight.
    for (let t=start; t<end;) {
      const local = t + offset*60000;
      const stop = Math.min(end,t + DAY - local%DAY);
      const key = dayKey(t,offset);
      days[key] = (days[key] ?? 0) + stop - t;
      t=stop;
    }
  }
  history.unshift({id:sessionId, partner, languages, day:dayKey(segments[0][0],offset), ms});
  history.length = Math.min(100,history.length);
}

/**
 * Keeps the numbers of the admin Statistics page in step with a member's file.
 * Learning never fails because of them: the next lesson writes them again.
 */
async function countLessons(store, id, stats) {
  try { await store.saveLearningStats?.(id, stats); }
  catch (error) { console.error(`Could not count a finished lesson: ${error.message}`); }
}

/**
 * One writer per account for both Learn changes and finished calls: a queue
 * inside this process, and a lock in the database between API servers.
 */
export function progressStore(store, {retryMs = 150, giveUpMs = 25000} = {}) {
  const pending = new Map();

  async function open(id, holder) {
    const deadline = Date.now() + giveUpMs;
    for (;;) {
      const calls = await store.openLibrary(id, holder);
      if (calls) return calls;
      if (Date.now() > deadline) throw new HttpError(503,'library_busy','Your progress is being saved. Try again in a moment.');
      await sleep(retryMs);
    }
  }

  async function write(id, apply) {
    const holder = randomUUID();
    const calls = await open(id, holder);
    let saved = [];
    try {
      const book = await store.readLibrary(id);
      for (const call of calls) addCall(book, call);
      const before = JSON.stringify(learningStats(book));
      apply(book);
      if (Buffer.byteLength(JSON.stringify(book)) > 2097152) {
        throw new HttpError(422,'library_full','Remove some cards before saving more.');
      }
      await store.writeLibrary(id,book);
      saved = calls.map(c=>c.sessionId);
      const stats = learningStats(book);
      // Before the lock is released, so an older file never overwrites a newer one.
      if (JSON.stringify(stats) !== before) await countLessons(store,id,stats);
      return book;
    } finally {
      // If this fails the lock runs out by itself, and a call added twice counts once.
      await store.closeLibrary(id, holder, saved)
        .catch(() => console.error('Could not release a progress file.'));
    }
  }

  function change(id, apply) {
    const task = (pending.get(id) ?? Promise.resolve()).catch(()=>{}).then(() => write(id, apply));
    pending.set(id,task);
    const release = () => { if (pending.get(id) === task) pending.delete(id); };
    task.then(release,release);
    return task;
  }

  /** Adds finished calls to someone's Progress. Never rejects. */
  async function settle(id) {
    try { return await change(id, ()=>{}); }
    catch { console.error('Could not add a finished call to Progress yet. It will be retried.'); }
  }

  /** Runs `use` while nobody else can write this member's files. */
  async function hold(id, use) {
    const holder = randomUUID();
    await open(id, holder);
    try { return await use(); }
    finally { await store.closeLibrary(id, holder, []); }
  }

  return {
    change,
    hold,
    // Contacts use their own private file. Share the member lease, but never
    // acknowledge pending calls when updating a different file.
    contacts: {
      read: id => store.readLibrary(id,'contacts.json'),
      change: (id, apply) => hold(id, async () => {
        const data = await store.readLibrary(id,'contacts.json');
        apply(data);
        await store.writeLibrary(id,data,'contacts.json');
      }),
    },
    settle,
    /** The member's file, including a call that ended a moment ago on any server. */
    async read(id) {
      if (pending.has(id)) return pending.get(id);
      let unsaved = false;
      try { unsaved = await store.hasUnsavedCalls(id); }
      // Learn stays readable; the call is added later.
      catch (error) { console.error(`Could not look for finished calls: ${error.message}`); }
      return (unsaved && await settle(id)) || store.readLibrary(id);
    },
  };
}
