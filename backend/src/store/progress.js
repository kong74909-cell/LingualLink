import { HttpError } from '../errors.js';

const DAY = 86400000;
export function dayKey(ms, offset) {
  return new Date(ms + offset * 60000).toISOString().slice(0,10);
}

// One writer per account for both Learn changes and finished calls.
export function progressStore(store) {
  const pending = new Map();
  function change(id, apply) {
    const task = (pending.get(id) ?? Promise.resolve()).catch(()=>{}).then(async () => {
      const book = await store.readLibrary(id);
      apply(book);
      if (Buffer.byteLength(JSON.stringify(book)) > 2097152) {
        throw new HttpError(422,'library_full','Remove some cards before saving more.');
      }
      await store.writeLibrary(id,book);
      return book;
    });
    pending.set(id,task);
    const release = () => { if (pending.get(id) === task) pending.delete(id); };
    task.then(release,release);
    return task;
  }
  return {
    change,
    read: id => pending.get(id) ?? store.readLibrary(id),
    async finish(x) {
      const {segments, sessionId, languages} = x.plan;
      if (!segments?.length) return;
      const offset = x.call.offset;
      const apply = book => {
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
        history.unshift({id:sessionId, partner:x.peer.partner.displayName,
          languages, day:dayKey(segments[0][0],offset), ms});
        history.length = Math.min(100,history.length);
      };
      for (let attempt=0; attempt<3; attempt++) {
        try { await change(x.id,apply); return; }
        catch { if (attempt === 2) console.error('Could not persist completed practice.'); }
      }
    },
  };
}

// Only overlapping WebRTC connectivity counts, never time in the lobby.
export function connection(x, event) {
  if (!x.call.description || !x.peer.call.description) {
    throw new HttpError(409,'not_negotiated','Both partners must join first.');
  }
  if ((x.call.sequence ?? 0) >= event.sequence) return;
  x.call.sequence = event.sequence;
  x.call.offset ??= event.offset;
  x.call.connected = event.connected;
  if (x.call.connected && x.peer.call.connected) x.plan.started ??= Date.now();
  else pause(x.plan,Date.now());
}

export function pause(plan, now) {
  if (plan?.started == null) return;
  if (now>plan.started) (plan.segments ??= []).push([plan.started,now]);
  delete plan.started;
}
