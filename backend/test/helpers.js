import { randomUUID } from 'node:crypto';

import { createApp } from '../src/app.js';
import { HttpError } from '../src/errors.js';

export const reference = {
  languages: [
    { id: 1, code: 'en', name: 'English', nativeName: 'English' },
    { id: 2, code: 'ms', name: 'Malay', nativeName: 'Bahasa Melayu' },
    { id: 5, code: 'ja', name: 'Japanese', nativeName: '日本語' },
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
    displayName: 'Aina',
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

/** In-memory practice sessions, blocks and reports, like 0003_safety.sql. */
export function memorySafety() {
  const sessions = new Map();
  const blocks = [];
  const reports = [];
  return {
    safety: { sessions, blocks, reports },
    async recordSession(s) {
      sessions.set(s.id, { ...s, users: [s.userA, s.userB], endedAt: null });
    },
    async endSession(id) {
      const s = sessions.get(id);
      if (s) s.endedAt ??= Date.now();
    },
    async getSession(id) {
      const s = sessions.get(id);
      return s && { id, users: s.users };
    },
    async blockedWith(userId) {
      return new Set(
        blocks
          .filter((b) => b.blockerId === userId || b.blockedId === userId)
          .map((b) => (b.blockerId === userId ? b.blockedId : b.blockerId)),
      );
    },
    async addBlock(blockerId, blockedId, sessionId) {
      const found = blocks.find((b) => b.blockerId === blockerId && b.blockedId === blockedId);
      if (found) return found.id;
      const block = { id: randomUUID(), blockerId, blockedId, sessionId, createdAt: new Date().toISOString() };
      blocks.push(block);
      return block.id;
    },
    async listBlocks(userId) {
      return blocks
        .filter((b) => b.blockerId === userId)
        .map((b) => ({ id: b.id, displayName: b.blockedId, avatarUrl: null, blockedAt: b.createdAt }));
    },
    async removeBlock(userId, id) {
      const i = blocks.findIndex((b) => b.id === id && b.blockerId === userId);
      if (i >= 0) blocks.splice(i, 1);
    },
    async addReport(report) {
      if (reports.some((r) => r.reporterId === report.reporterId && r.sessionId === report.sessionId)) {
        throw new HttpError(409, 'already_reported', 'You have already reported this call.');
      }
      const id = randomUUID();
      reports.push({ id, ...report });
      return id;
    },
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
    reportReviewed: record('reportReviewed'),
    missionPublished: record('missionPublished'),
    settled: async () => [],
  };
}

/** An in-memory stand-in for the Supabase store, recording what was saved. */
export function fakeStore({ status = 'active' } = {}) {
  const saved = { onboarding: null, avatar: null, removed: false, pushTokens: new Map() };
  return {
    ...memorySafety(),
    saved,
    async ping() {},
    async getReference() {
      return reference;
    },
    async getAccountStatus() {
      return status;
    },
    async getProfile(userId, email) {
      return {
        id: userId,
        email,
        displayName: saved.onboarding?.displayName ?? '',
        status,
        onboardingCompleted: saved.onboarding !== null,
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
