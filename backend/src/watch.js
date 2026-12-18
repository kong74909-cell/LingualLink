/**
 * Lets requests wait until something changes in their member's match. Changes
 * made by this server wake them at once through `nudge`; changes made by
 * another server are noticed by asking the database every `everyMs`, in one
 * query for everyone waiting here, and only while someone is.
 */
export function createWatch(check, { everyMs = 500, maxMs = 10000, log = console } = {}) {
  const waiting = new Map();
  let timer;

  function schedule() {
    if (timer || !waiting.size) return;
    timer = setTimeout(async () => {
      const asked = [...waiting.values()].filter((w) => w.wake);
      try {
        if (asked.length) {
          const rows = new Map((await check(asked.map((w) => w.userId))).map((r) => [r.userId, r]));
          for (const w of asked) {
            const row = rows.get(w.userId);
            if (!row || row.ticket !== w.ticket || row.rev !== w.rev || row.due) w.wake?.();
          }
        }
      } catch (error) {
        // Requests still end after maxMs and then report the problem.
        log.error(`Could not check for match updates: ${error.message}`);
      }
      timer = undefined;
      schedule();
    }, everyMs);
    timer.unref();
  }

  return {
    nudge(userIds) {
      for (const id of userIds ?? []) {
        const w = waiting.get(id);
        if (!w) continue;
        w.missed = true;
        w.wake?.();
      }
    },

    /**
     * Call before reading the match, so a change during the read is not
     * missed. One request per member waits: a newer one sends the older one
     * back, because the app has stopped listening to it.
     */
    begin(userId, ticket) {
      waiting.get(userId)?.wake?.();
      const w = { userId, ticket };
      waiting.set(userId, w);
      return {
        /** Resolves on a change after `rev`, after maxMs or when the app hangs up. */
        async change(rev, res) {
          if (w.missed || waiting.get(userId) !== w || res.destroyed) return;
          w.rev = rev;
          await new Promise((resolve) => {
            const limit = setTimeout(done, maxMs);
            function done() {
              clearTimeout(limit);
              res.off('close', done);
              w.wake = undefined;
              resolve();
            }
            w.wake = done;
            res.once('close', done);
            schedule();
          });
        },
        end() {
          if (waiting.get(userId) === w) waiting.delete(userId);
        },
      };
    },
  };
}
