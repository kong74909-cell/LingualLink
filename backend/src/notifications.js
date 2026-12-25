import { SendResult } from './push.js';

/** The Firebase topic every signed-in phone joins to hear about new missions. */
export const MISSIONS_TOPIC = 'missions';

/** The topic for announcements to every member. */
export const ANNOUNCEMENTS_TOPIC = 'announcements';

// Firebase accepts 4 KB in all, and a phone shows only a few lines.
const PREVIEW = 200;
const DAY_SECONDS = 24 * 60 * 60;

function preview(text) {
  const letters = [...text];
  return letters.length > PREVIEW ? `${letters.slice(0, PREVIEW - 1).join('').trimEnd()}\u2026` : text;
}

// What each notification says. They can show on a locked screen, so they
// never name a partner, quote a chat or say what happened to a report.
export const MESSAGES = {
  partnerFound: (language) => ({
    type: 'match_found',
    title: 'Partner found',
    body: `Someone is ready to practise ${language} with you. Open LinguaLink to accept.`,
    tag: 'match',
  }),
  accountSuspended: () => ({
    type: 'account',
    title: 'Account suspended',
    body: 'An admin has suspended your LinguaLink account. Open the app for details.',
    tag: 'account',
  }),
  accountRestored: () => ({
    type: 'account',
    title: 'Welcome back',
    body: 'Your suspension has been lifted. You can practise again.',
    tag: 'account',
  }),
  appealReviewed: () => ({
    type: 'account',
    title: 'Appeal reviewed',
    body: 'Our team has reviewed your appeal. Open the app to see the decision.',
    tag: 'account',
  }),
  memberWarned: () => ({
    type: 'warning',
    title: 'A message about your account',
    body: 'Our team has sent you a message. Open LinguaLink to read it.',
    tag: 'warning',
  }),
  reportReviewed: () => ({
    type: 'report',
    title: 'Report reviewed',
    body: 'Thanks for your report. Our team has reviewed it.',
    tag: 'report',
  }),
  friendRequested: () => ({
    type: 'friend_request',
    title: 'New friend request',
    body: 'Someone you practised with wants to be friends.',
    tag: 'friend-request',
  }),
  friendAccepted: () => ({
    type: 'friend_accepted',
    title: 'Friend request accepted',
    body: 'You have a new friend. Say hello!',
    tag: 'friend-accepted',
  }),
  friendMessage: (chatId) => ({
    type: 'friend_message',
    title: 'New message',
    body: 'A friend sent you a message.',
    tag: 'chat',
    data: { chatId },
  }),
  missionPublished: ({ id, kind, title }) => ({
    type: 'mission',
    title: kind === 'deck' ? 'New vocabulary deck' : 'New mission',
    body: title,
    tag: 'mission',
    data: { missionId: id },
  }),
  announcement: ({ id, title, body }) => ({
    type: 'announcement',
    title,
    body: preview(body),
    // One each, so a second announcement does not replace the first.
    tag: `announcement-${id}`,
    data: { announcementId: id },
  }),
};

/** Turns a message above into the shape Firebase's HTTP v1 API expects. */
export function fcmMessage(target, { type, title, body, tag, data = {} }, { ttlSeconds } = {}) {
  return {
    ...target,
    notification: { title, body },
    data: { type, ...data },
    android: {
      priority: 'HIGH',
      ...(ttlSeconds ? { ttl: `${ttlSeconds}s` } : {}),
      // The channel, icon and colour the app sets up (MainActivity.kt).
      notification: { tag, channel_id: 'lingualink_updates', icon: 'ic_notification', color: '#A3E635' },
    },
  };
}

/**
 * Sends the app's notifications. Every method returns at once and never
 * throws: a notification that cannot be sent is logged, and the request that
 * caused it carries on. Tokens that Firebase no longer knows are removed.
 */
export function createNotifier({ store, sender, log = console }) {
  const pending = new Set();

  function background(work) {
    const job = work()
      .catch((error) => log.error(`Notification not sent: ${error.message}`))
      .finally(() => pending.delete(job));
    pending.add(job);
  }

  function toUser(userId, message, options) {
    background(async () => {
      const tokens = await store.listPushTokens(userId);
      await Promise.all(
        tokens.map(async (token) => {
          const result = await sender.send(fcmMessage({ token }, message, options));
          if (result === SendResult.unregistered) await store.forgetPushToken(token);
        }),
      );
    });
  }

  return {
    /** The member who was already waiting when a partner joined. */
    partnerFound(userId, language, acceptWithinMs) {
      toUser(userId, MESSAGES.partnerFound(language), {
        ttlSeconds: Math.max(1, Math.floor(acceptWithinMs / 1000)),
      });
    },
    accountSuspended(userId) {
      toUser(userId, MESSAGES.accountSuspended());
    },
    accountRestored(userId) {
      toUser(userId, MESSAGES.accountRestored());
    },
    /** A rejected appeal; an approved one restores the account instead. */
    appealReviewed(userId) {
      toUser(userId, MESSAGES.appealReviewed());
    },
    /** Never says on a locked screen that it is a warning, or why. */
    memberWarned(userId) {
      toUser(userId, MESSAGES.memberWarned());
    },
    reportReviewed(reporterId) {
      toUser(reporterId, MESSAGES.reportReviewed());
    },
    /** The one who was asked. */
    friendRequested(userId) {
      toUser(userId, MESSAGES.friendRequested());
    },
    /** The one who had asked. A rejected request is not announced. */
    friendAccepted(userId) {
      toUser(userId, MESSAGES.friendAccepted());
    },
    friendMessage(userId, chatId) {
      toUser(userId, MESSAGES.friendMessage(chatId));
    },
    missionPublished(mission) {
      background(() => sender.send(fcmMessage({ topic: MISSIONS_TOPIC }, MESSAGES.missionPublished(mission))));
    },
    /** A phone that was off for more than three days finds it in the app. */
    announcementSent(announcement) {
      background(() =>
        sender.send(
          fcmMessage({ topic: ANNOUNCEMENTS_TOPIC }, MESSAGES.announcement(announcement), {
            ttlSeconds: 3 * DAY_SECONDS,
          }),
        ),
      );
    },
    /** Resolves once every notification started so far has been handled. */
    settled() {
      return Promise.all([...pending]);
    },
  };
}

/** Used when push notifications are not set up: does nothing. */
export const silentNotifier = Object.freeze({
  partnerFound() {},
  accountSuspended() {},
  accountRestored() {},
  appealReviewed() {},
  memberWarned() {},
  reportReviewed() {},
  friendRequested() {},
  friendAccepted() {},
  friendMessage() {},
  missionPublished() {},
  announcementSent() {},
  settled: async () => [],
});
