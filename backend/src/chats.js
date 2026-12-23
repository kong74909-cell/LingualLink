import { HttpError } from './errors.js';

/** Messages the app gets at a time. */
export const PAGE = 50;

/**
 * Lets requests wait for a message newer than the one their app has. Messages
 * sent through this server wake them at once; those sent through another one
 * are noticed by asking the database every `everyMs`, in one query for
 * everyone waiting here, and only while someone is.
 */
function createChatWatch(check, { everyMs = 1000, maxMs = 20000, log = console } = {}) {
  const waiting = new Set();
  let timer;

  function schedule() {
    if (timer || !waiting.size) return;
    timer = setTimeout(async () => {
      const asked = [...waiting];
      try {
        const rows = await check([...new Set(asked.map((w) => w.chatId))]);
        const last = new Map(rows.map((r) => [r.id, r.last]));
        // A chat that is gone wakes its people too, so their apps hear of it.
        for (const w of asked) if (!last.has(w.chatId) || last.get(w.chatId) > w.after) w.wake();
      } catch (error) {
        // Requests still end after maxMs and then report the problem.
        log.error(`Could not check for new messages: ${error.message}`);
      }
      timer = undefined;
      schedule();
    }, everyMs);
    timer.unref();
  }

  return {
    nudge(chatId) {
      for (const w of [...waiting]) if (w.chatId === chatId) w.wake();
    },
    /** Resolves on news, after maxMs or when the app hangs up. */
    wait: (chatId, after, res) =>
      new Promise((resolve) => {
        const w = { chatId, after, wake: done };
        const limit = setTimeout(done, maxMs);
        function done() {
          clearTimeout(limit);
          res.off('close', done);
          waiting.delete(w);
          resolve();
        }
        res.once('close', done);
        waiting.add(w);
        schedule();
      }),
  };
}

const unavailable = () =>
  new HttpError(403, 'chat_unavailable', 'This chat is no longer available. You can only message your friends.');

/**
 * Chats between friends. The friendship decides who may talk: a chat is made
 * when one of them first opens it, and deleted when the friendship ends.
 * `sealer` encrypts the messages, so the database never holds readable text.
 */
export function friendChats({ store, friends, sealer, notify, watch }) {
  const news = createChatWatch((ids) => store.watchChats(ids), watch);

  /** Null when the server's secret changed since the message was written. */
  function text(body) {
    try { return sealer.open(body).text; }
    catch { return null; }
  }
  const message = ({ body, ...m }) => ({ ...m, text: text(body) });

  /** Runs `use`, after making the chat of a friendship that has none yet. */
  async function inChat(me, id, use) {
    const found = await use();
    if (found) return found;
    const peer = await friends.peer(me, id);
    if (!peer) throw unavailable();
    await store.openChat(id, me, peer);
    // The friendship may have ended while the chat was being made.
    if (!await friends.peer(me, id)) {
      await store.closeChat(me, peer);
      throw unavailable();
    }
    const result = await use();
    if (!result) throw unavailable();
    return result;
  }

  return {
    /** The newest messages, with who the friend is; or the ones before `before`. */
    async page(me, id, before) {
      const { messages, more, peer, session } = await inChat(me, id, () =>
        store.readChat(me, id, { before, limit: PAGE }));
      const page = { messages: messages.map(message), more };
      if (before !== undefined) return page;
      const p = await store.getProfile(peer);
      return {
        ...page,
        friend: { name: p.displayName, nickname: p.nickname || 'LinguaLink member', avatarUrl: p.avatarUrl ?? null },
        // Reports and blocks name a call, not a person.
        sessionId: session,
      };
    },

    /**
     * Messages after the last one on the member's screen, waiting for one if
     * need be. Asking for them says that everything up to `after` was seen.
     * Without `wait` the answer comes at once, for a phone that was offline.
     */
    async follow(me, id, after, res, { wait = true } = {}) {
      if (after) await store.seenChat(me, id, after);
      const read = () => inChat(me, id, () => store.readChat(me, id, { after, limit: PAGE }));
      let { messages } = await read();
      if (!messages.length && wait) {
        await news.wait(id, after, res);
        if (!res.destroyed) ({ messages } = await read());
      }
      return { messages: messages.map(message) };
    },

    async send(me, id, { text: words, clientId }) {
      const body = sealer.seal({ text: words });
      const sent = await inChat(me, id, () => store.sendChat(me, id, clientId, body));
      if (sent.new) {
        news.nudge(id);
        notify.friendMessage(sent.peer, id);
      }
      return { id: sent.id, mine: true, text: words, at: sent.at, clientId };
    },

    unread: (me) => store.countUnread(me),

    /** By friendship: how many messages are unread, and the last one. */
    async overview(me) {
      let chats;
      try {
        chats = await store.listChats(me);
      } catch (error) {
        // Friends stay visible while the chat migration has not been run.
        if (error.code !== 'database_outdated') throw error;
        chats = [];
      }
      return new Map(chats.map(({ id, unread, last }) => [id, { unread, last: last && message(last) }]));
    },

    /** Two people are not friends any more: their messages go too. */
    async forget(a, b) {
      try {
        const id = await store.closeChat(a, b);
        if (id) news.nudge(id);
      } catch (error) {
        // Without the migration there is no chat to delete.
        if (error.code !== 'database_outdated') throw error;
      }
    },
  };
}
