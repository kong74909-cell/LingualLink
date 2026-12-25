import { createApp } from '../src/app.js';

export const reference = {
  languages: [
    { id: 1, code: 'en', name: 'English', nativeName: 'English' },
    { id: 2, code: 'ms', name: 'Malay', nativeName: 'Bahasa Melayu' },
    { id: 5, code: 'ja', name: 'Japanese', nativeName: '日本語' },
    { id: 6, code: 'ko', name: 'Korean', nativeName: '한국어' },
  ],
  levels: [
    { code: 'beginner', label: 'Beginner', rank: 1, kind: 'learning' },
    { code: 'native', label: 'Native', rank: 5, kind: 'speaking' },
  ],
  interests: [
    { id: 1, slug: 'travel', label: 'Travel' },
    { id: 2, slug: 'food', label: 'Food' },
    { id: 3, slug: 'music', label: 'Music' },
  ],
  goals: [{ slug: 'travel', label: 'Travel' }],
};

export function validOnboarding(overrides = {}) {
  return {
    nickname: 'Mochi',displayName: 'Aina',
    dateOfBirth: '2000-05-17',
    country: 'Malaysia',
    bio: '',
    speaks: [{ languageId: 1, level: 'native' }],
    learning: [{ languageId: 5, level: 'beginner' }],
    goals: ['travel'],
    weeklyGoalMinutes: 60,
    exchangeType: 'mutual',
    interestIds: [1, 2, 3],
    ...overrides,
  };
}

/** Records every notification the API asks for. */
export function recordingNotifier() {
  const sent = [];
  const record = (name) => (...args) => sent.push([name, ...args]);
  return {
    sent,
    partnerFound: record('partnerFound'),
    accountSuspended: record('accountSuspended'),
    accountRestored: record('accountRestored'),
    appealReviewed: record('appealReviewed'),
    memberWarned: record('memberWarned'),
    reportReviewed: record('reportReviewed'),
    friendRequested: record('friendRequested'),
    friendAccepted: record('friendAccepted'),
    friendMessage: record('friendMessage'),
    missionPublished: record('missionPublished'),
    announcementSent: record('announcementSent'),
    settled: async () => [],
  };
}

/** An in-memory stand-in for the Supabase store, recording what was saved. */
export function fakeStore({ status = 'active' } = {}) {
  const saved = { onboarding: null, avatar: null, removed: false, pushTokens: new Map() };
  return {
    saved,
    async ping() {},
    async getReference() {
      return reference;
    },
    async listLanguageIds(codes) {
      return reference.languages.filter((l) => codes.includes(l.code)).map((l) => l.id);
    },
    async getAccountStatus() {
      return status;
    },
    async getProfile(userId, email) {
      return {
        id: userId,
        email,
        nickname: saved.onboarding?.nickname ?? '',displayName: saved.onboarding?.displayName ?? '',
        status,
        onboardingCompleted: saved.onboarding !== null,
        learning: saved.onboarding?.learning ?? [],
      };
    },
    async saveOnboarding(userId, input) {
      saved.onboarding = input;
    },
    async setAvatar(userId, buffer, type) {
      saved.avatar = { buffer, type };
      return `https://cdn.test/${userId}.${type}`;
    },
    async removeAvatar() {
      saved.removed = true;
    },
    async registerPushToken(userId, token, platform) {
      saved.pushTokens.set(token, { userId, platform });
    },
    async removePushToken(userId, token) {
      if (saved.pushTokens.get(token)?.userId === userId) saved.pushTokens.delete(token);
    },
  };
}

export const USER = { id: '6b1d6f9e-0000-4000-8000-000000000001', email: 'aina@example.com' };

export async function fakeVerify(token) {
  if (token === 'good-token') return USER;
  throw new Error('bad token');
}

export function testApp(options = {}) {
  const store = options.store ?? fakeStore();
  return { store, app: createApp({ store, verifyToken: fakeVerify }) };
}

export const PNG_BYTES = Buffer.from([
  0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0x00, 0x00, 0x00, 0x0d,
]);
