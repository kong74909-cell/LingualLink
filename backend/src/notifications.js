import { SendResult } from './push.js';

/** The Firebase topic every signed-in phone joins to hear about new missions. */
export const MISSIONS_TOPIC = 'missions';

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
  reportReviewed: () => ({
    type: 'report',
    title: 'Report reviewed',
    body: 'Thanks for your report. Our team has reviewed it.',
    tag: 'report',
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
    reportReviewed(reporterId) {
      toUser(reporterId, MESSAGES.reportReviewed());
    },
    friendMessage(userId, chatId) {
      toUser(userId, MESSAGES.friendMessage(chatId));
    },
    missionPublished(mission) {
      background(() => sender.send(fcmMessage({ topic: MISSIONS_TOPIC }, MESSAGES.missionPublished(mission))));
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
  reportReviewed() {},
  friendMessage() {},
  missionPublished() {},
  settled: async () => [],
});
