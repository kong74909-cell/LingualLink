import { z } from 'zod';

// How long the answer to a friend request stays, as in 0020_notifications.sql.
const DAYS_30 = 30 * 24 * 60 * 60 * 1000;

const at = z.iso.datetime({ offset: true });
const itemId = z
  .string()
  .regex(/^(announcement|mission|report|warning|appeal|restored|friend|chat):[A-Za-z0-9-]{1,60}$/, 'This is not a notification.');

/** The page was open and showed everything up to `at`. */
export const seenSchema = z.strictObject({ at });

/** `at` is the time the notification had on the screen: a newer one stays. */
export const dismissSchema = z.strictObject({
  items: z.array(z.strictObject({ id: itemId, at })).min(1).max(100),
});

/**
 * What the bell in the app shows one member. The database answers for what
 * the admins did; friend requests and unread chats are added here. They follow
 * the friendship itself, so a request that was answered or taken back, a chat
 * that was read and anyone who was blocked are gone from the bell as well.
 */
export function createInbox({ store, friends, chats, now = Date.now }) {
  function ofFriend(person, talk) {
    const who = { name: person.name ?? person.nickname };
    const found = [];
    if (person.state === 'received' && person.at) {
      found.push({ id: `friend:${person.id}`, type: 'friend_request', at: person.at, ...who });
    }
    if (person.state === 'friends' && person.asked && now() - Date.parse(person.at) < DAYS_30) {
      found.push({ id: `friend:${person.id}`, type: 'friend_accepted', at: person.at, ...who, read: !person.new });
    }
    if (talk?.unread && talk.last) {
      found.push({
        id: `chat:${person.id}`, type: 'friend_message', at: talk.last.at, ...who, chatId: person.id, count: talk.unread,
      });
    }
    return found;
  }

  return {
    async list(me) {
      const [{ seenAt, items, dismissed }, people, talks] = await Promise.all([
        store.listNotifications(me), friends.people(me), chats.overview(me),
      ]);
      const social = people
        .flatMap((p) => ofFriend(p, talks.get(p.id)))
        .filter((n) => !(Date.parse(dismissed[n.id]) >= Date.parse(n.at)));
      return {
        seenAt,
        notifications: [...items, ...social].sort((a, b) => Date.parse(b.at) - Date.parse(a.at)),
      };
    },
    seen: (me, { at: upTo }) => store.seeNotifications(me, upTo),
    dismiss: (me, { items }) => store.dismissNotifications(me, items),
  };
}
