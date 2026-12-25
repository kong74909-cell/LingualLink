import { act, render, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { afterEach, beforeEach, describe, expect, it, vi } from 'vitest';

import { App } from '../App.jsx';
import { ticks } from '../components/charts.jsx';
import { createAnswers, forgetful } from '../lib/answers.js';
import { ApiError, CHANGES, createApi } from '../lib/api.js';
import { contentPolicy } from '../lib/content-policy.js';
import { framed } from '../lib/framed.js';
import { supabaseAuth } from '../lib/supabase.js';
import { points } from '../pages/Statistics.jsx';

const MEMBER = {
  id: 'member-1',
  displayName: 'Sofia',
  email: 'sofia@example.com',
  avatarUrl: null,
  role: 'user',
  status: 'active',
  suspendedUntil: null,
  onboarded: true,
  joinedAt: '2026-12-01T10:00:00Z',
  learning: ['French'],
  openReports: 1,
  warnings: 2,
};

const MEMBER_DETAIL = {
  ...MEMBER,
  country: 'Spain',
  bio: null,
  age: 27,
  lastSignInAt: null,
  speaks: [],
  learning: [],
  stats: { sessions: 4, reportsAgainst: 1, reportsMade: 0, blockedBy: 1 },
  sanctions: [],
  reports: [],
  warnings: [
    {
      id: 'warning-2', reason: 'harassment', message: 'Stop insulting your partners.', reportId: 'report-1',
      sentAt: '2026-12-22T09:00:00Z', by: 'Nadia', acknowledgedAt: null,
    },
    {
      id: 'warning-1', reason: 'spam', message: 'No links, please.', reportId: null,
      sentAt: '2026-12-10T09:00:00Z', by: null, acknowledgedAt: '2026-12-11T09:00:00Z',
    },
  ],
};

const REPORT = {
  id: 'report-1',
  reason: 'harassment',
  details: 'Kept insulting me after I asked them to stop.',
  priority: 'high',
  status: 'open',
  createdAt: '2026-12-16T09:00:00Z',
  reviewedAt: null,
  reviewer: null,
  resolutionNote: null,
  sessionId: 'session-1',
  reporter: { id: 'member-2', displayName: 'Aina', avatarUrl: null },
  reported: { id: MEMBER.id, displayName: 'Sofia', avatarUrl: null },
};

// As the API sends it after the reporter deleted their account.
const NOBODY = { id: null, displayName: null, avatarUrl: null, country: null, reportsMade: 0, blockedReported: false };

const APPEAL = {
  id: 'appeal-1',
  user: { id: MEMBER.id, displayName: 'Sofia', avatarUrl: null },
  reason: 'spam',
  duration: '7d',
  suspendedAt: '2026-12-20T09:00:00Z',
  endsAt: '2026-12-27T09:00:00Z',
  sentAt: '2026-12-21T09:00:00Z',
  reviewedAt: null,
  state: 'pending',
  earlier: 1,
};

const APPEAL_DETAIL = {
  id: APPEAL.id,
  state: 'pending',
  message: 'Someone else used my phone.',
  sentAt: APPEAL.sentAt,
  reply: null,
  reviewedAt: null,
  reviewer: null,
  user: { ...APPEAL.user, country: 'Spain', reportsAgainst: 2, blockedBy: 1 },
  suspension: {
    reason: 'spam',
    duration: '7d',
    note: 'Sent the same link to five people',
    reportId: REPORT.id,
    createdAt: APPEAL.suspendedAt,
    endsAt: APPEAL.endsAt,
    liftedAt: null,
    by: 'Nadia',
  },
  earlier: [
    { id: 's-0', reason: 'other', duration: '24h', createdAt: '2026-11-02T09:00:00Z', state: 'expired', appeal: 'rejected' },
  ],
};

const ANNOUNCEMENTS = [
  {
    id: 'note-2', title: 'New Japanese lessons', body: 'Twelve new units.', sentAt: '2026-12-23T09:00:00Z',
    by: 'Nadia', withdrawnAt: null, withdrawnBy: null,
  },
  {
    id: 'note-1', title: 'Maintenance on Sunday', body: 'Matching is off at noon.', sentAt: '2026-12-20T09:00:00Z',
    by: null, withdrawnAt: '2026-12-20T10:00:00Z', withdrawnBy: 'Nadia',
  },
];

function fakeAuth({ signedIn = true } = {}) {
  let listener = () => {};
  const session = { user: { id: 'admin-1' }, access_token: 'token' };
  return {
    session: vi.fn(async () => (signedIn ? session : null)),
    onChange: (cb) => {
      listener = cb;
      return () => {};
    },
    signIn: vi.fn(async (email, password) => {
      if (password !== 'right') throw new Error('Invalid login credentials');
      listener(session);
    }),
    signOut: vi.fn(async () => listener(null)),
    token: async () => 'token',
  };
}

const LANGUAGES = [
  { code: 'en', name: 'English' },
  { code: 'ja', name: 'Japanese' },
];

const MISSIONS = [
  {
    id: 'food',
    kind: 'mission',
    title: 'Ordering Food at a Restaurant',
    level: 'beginner',
    minutes: 10,
    status: 'published',
    canDelete: false,
    languages: 1,
    words: 1,
    updatedAt: '2026-12-16T10:00:00Z',
    updatedBy: null,
    objectives: ['Ask for a recommendation', 'Order one dish and one drink', 'Ask for the bill'],
    questions: ['What would you like to order?'],
    vocabulary: { ja: [{ term: '注文', reading: 'chūmon', meaning: 'order' }] },
  },
  {
    id: 'getting-around',
    kind: 'deck',
    title: 'Getting around',
    level: 'intermediate',
    minutes: 5,
    status: 'draft',
    canDelete: true,
    languages: 1,
    words: 1,
    updatedAt: '2026-12-16T10:00:00Z',
    updatedBy: 'Nadia',
    objectives: [],
    questions: [],
    vocabulary: { ja: [{ term: '駅', reading: 'eki', meaning: 'station' }] },
  },
];

/** Ends on 23 December 2026: 2 new users that day and 3 a week earlier. */
function statisticsFor(days, overrides = {}) {
  const at = (values) => Array.from({ length: days }, (_, i) => values[days - 1 - i] ?? 0);
  return {
    days: at([]).map((_, i) => new Date(Date.UTC(2026, 11, 23 - (days - 1 - i))).toISOString().slice(0, 10)),
    members: { total: 2486, series: at([2, 0, 0, 0, 0, 0, 0, 3]), previous: 4 },
    calls: { live: 1, searching: 2, series: at([0, 1]), previous: 1 },
    lessons: { series: at([]), previous: 0 },
    active: { count: 9, previous: 12 },
    languages: [{ name: 'Japanese', learners: 30 }, { name: 'Korean', learners: 1 }],
    completion: {
      lessons: 72,
      courses: [{ name: 'Japanese', learners: 30, finished: 540 }, { name: 'Malay', learners: 10, finished: 2 }],
    },
    uncounted: 0,
    ...overrides,
  };
}

const STANDARD = 'LinguaLink is under maintenance. Please try again later.';

/** Keeps the matching setting as the API does. */
function fakeMatching(before = {}) {
  let now = {
    paused: false, message: null, changedAt: null, changedBy: null, searching: 2, calls: 1,
    standardMessage: STANDARD, ...before,
  };
  let changes = 0;
  return {
    matching: vi.fn(async () => now),
    setMatching: vi.fn(async ({ paused, message }) => {
      changes += 1;
      now = {
        ...now, paused, message: (paused && message) || null, searching: paused ? 0 : 2,
        changedAt: `2026-12-24T10:0${changes}:00Z`, changedBy: 'Nadia',
      };
      return now;
    }),
  };
}

/** Two words, a sentence and a mission, as the API lists them. */
function fakeContent() {
  const text = (value, extra = {}) => ({ version: `v-${value.text ?? 'mission'}`, flags: [], ...value, ...extra });
  const word = (position, emoji, en, zh, ms, ja, flags = []) => ({
    kind: 'word', id: `food:${position}`, unit: 'food', level: 'beginner', emoji, version: `w${position}`,
    texts: {
      en: text({ text: en, emoji }),
      zh: text({ text: zh[0], reading: zh[1] }),
      ms: text({ text: ms }, { flags }),
      ja: text({ text: ja[0], reading: ja[1] }),
    },
  });
  let content = {
    languages: [
      { code: 'en', name: 'English', wordList: true },
      { code: 'zh', name: 'Mandarin', wordList: true },
      { code: 'ms', name: 'Malay', wordList: true },
      { code: 'ja', name: 'Japanese', wordList: true },
      { code: 'ko', name: 'Korean', wordList: false },
    ],
    units: [{ id: 'food', level: 'beginner', title: 'Food and drink', emoji: '🍜' }],
    items: [
      word(1, '💧', 'water', ['水', 'shuǐ'], 'air', ['水', 'mizu']),
      word(2, '🍵', 'tea', ['茶', 'chá'], 'bir', ['お茶', 'ocha'], [{ word: 'bir', why: 'Drugs, alcohol or gambling' }]),
      {
        kind: 'sentence', id: 'food:1', unit: 'food', level: 'beginner', question: false, version: 's1',
        texts: {
          en: text({ text: 'I drink water', question: false }),
          zh: text({ text: '我 喝 水', reading: 'wǒ hē shuǐ', question: false }),
          ms: text({ text: 'saya minum air', question: false }),
          ja: text({ text: '私 は 水 を 飲みます', reading: 'watashi wa mizu o nomimasu', question: false }),
        },
      },
      {
        kind: 'mission', id: 'food', deck: false, title: 'Ordering Food at a Restaurant', level: 'beginner', status: 'published',
        texts: {
          en: text({
            title: 'Ordering Food at a Restaurant', objectives: ['Order one dish'], questions: ['What would you like?'],
            words: [{ term: 'order', reading: '', meaning: 'order' }],
          }),
          ko: text({ words: [{ term: '주문', reading: 'jumun', meaning: 'order' }] }),
        },
      },
    ],
  };
  return {
    content: vi.fn(async () => content),
    reviewContent: vi.fn(async ({ status, note }) => ({
      review: status === 'none' ? null : { status, note: note ?? null, by: 'Nadia', at: new Date().toISOString() },
    })),
    contentHistory: vi.fn(async (kind, id) => ({
      changes: id === 'food:2' && kind === 'word'
        ? [{ id: 7, at: '2026-12-24T09:00:00Z', by: 'Nadia', before: { ms: 'teh', emoji: '☕' } }]
        : [],
    })),
    saveContent: vi.fn(async (kind, id, { ms }) => {
      content = structuredClone(content);
      const item = content.items.find((i) => i.kind === kind && i.id === id);
      item.version += '+';
      item.texts.ms = { text: ms.trim(), version: `v-${ms.trim()}`, flags: [] };
      return { changed: true };
    }),
  };
}

function fakeApi(overrides = {}) {
  return {
    me: vi.fn(async () => ({ id: 'admin-1', displayName: 'Nadia', avatarUrl: null, email: 'nadia@example.com' })),
    statistics: vi.fn(async ({ days }) => statisticsFor(days)),
    overview: vi.fn(async () => ({
      users: { total: 2486, newThisWeek: 12, newLastWeek: 9 },
      active: { today: 42, yesterday: 40 },
      reports: { open: 3, urgent: 1, thisWeek: 3, lastWeek: 4 },
      suspended: { now: 2, thisWeek: 1, lastWeek: 0 },
      sessionsThisWeek: 10,
      pairs: [{ pair: 'English ↔ Japanese', count: 4 }],
      categories: [{ reason: 'spam', count: 2 }],
      activity: [
        {
          id: 1,
          at: '2026-12-16T10:42:00Z',
          action: 'suspend',
          admin: 'Nadia',
          target: 'Sofia',
          targetId: MEMBER.id,
          reportId: null,
          details: {},
        },
      ],
    })),
    users: vi.fn(async () => ({ total: 1, page: 1, pageSize: 20, users: [MEMBER] })),
    user: vi.fn(async () => MEMBER_DETAIL),
    warn: vi.fn(async () => ({ sent: true })),
    suspend: vi.fn(async () => ({ id: 'sanction-1', endsAt: '2026-12-24T10:00:00Z' })),
    lift: vi.fn(async () => null),
    reports: vi.fn(async () => ({
      total: 1,
      page: 1,
      pageSize: 20,
      counts: { open: 1, urgent: 1, resolved: 0, dismissed: 0 },
      reports: [REPORT],
    })),
    report: vi.fn(async () => ({
      ...REPORT,
      reporter: { ...REPORT.reporter, country: 'Malaysia', reportsMade: 1, blockedReported: true },
      reported: {
        ...REPORT.reported,
        country: 'Spain',
        role: 'user',
        status: 'active',
        suspendedUntil: null,
        reportsAgainst: 1,
        warnings: 1,
        sanctions: 0,
        blockedBy: 1,
      },
      session: {
        id: 'session-1',
        startedAt: '2026-12-16T08:40:00Z',
        endedAt: '2026-12-16T08:52:00Z',
        exchangeType: 'mutual',
        languages: ['English', 'French'],
        lesson: null,
      },
      otherReports: [],
      history: [],
    })),
    setReportStatus: vi.fn(async () => null),
    suspensions: vi.fn(async () => ({ total: 0, page: 1, pageSize: 20, sanctions: [] })),
    appeals: vi.fn(async () => ({
      total: 1,
      page: 1,
      pageSize: 20,
      counts: { pending: 2, approved: 0, rejected: 4 },
      appeals: [APPEAL],
    })),
    appeal: vi.fn(async () => APPEAL_DETAIL),
    decideAppeal: vi.fn(async () => null),
    announcements: vi.fn(async () => ({
      total: 2, page: 1, pageSize: 20, members: 2486, announcements: ANNOUNCEMENTS,
    })),
    sendAnnouncement: vi.fn(async () => ({ sent: true })),
    withdrawAnnouncement: vi.fn(async () => null),
    ...fakeMatching(),
    ...fakeContent(),
    missions: vi.fn(async () => ({ items: MISSIONS.map(({ objectives, questions, vocabulary, ...row }) => row), languages: LANGUAGES })),
    mission: vi.fn(async (id) => MISSIONS.find((m) => m.id === id)),
    createMission: vi.fn(async () => ({ id: 'small-talk-at-work' })),
    saveMission: vi.fn(async () => null),
    setMissionStatus: vi.fn(async () => null),
    deleteMission: vi.fn(async () => null),
    ...overrides,
  };
}

function start({ auth = fakeAuth(), api = fakeApi(), hash = '' } = {}) {
  window.location.hash = hash;
  render(<App auth={auth} makeApi={() => api} />);
  return { auth, api, user: userEvent.setup() };
}

describe('Admin panel', () => {
  it('asks signed-out visitors to sign in and explains a wrong password', async () => {
    const { auth, user } = start({ auth: fakeAuth({ signedIn: false }) });

    await user.type(await screen.findByLabelText('Email'), 'nadia@example.com');
    await user.type(screen.getByLabelText('Password'), 'wrong');
    await user.click(screen.getByRole('button', { name: 'Sign in' }));
    expect(await screen.findByRole('alert')).toHaveProperty('textContent', 'The email or password is wrong.');

    await user.clear(screen.getByLabelText('Password'));
    await user.type(screen.getByLabelText('Password'), 'right');
    await user.click(screen.getByRole('button', { name: 'Sign in' }));
    expect(auth.signIn).toHaveBeenLastCalledWith('nadia@example.com', 'right');
    expect(await screen.findByText('Platform activity')).toBeTruthy();
    expect(within(screen.getByRole('complementary')).getByText('Nadia')).toBeTruthy();
  });

  it('turns away accounts without the admin role', async () => {
    const api = fakeApi({
      me: vi.fn(async () => {
        throw new ApiError(403, 'not_admin', 'This account does not have admin access.');
      }),
    });
    const { auth, user } = start({ api });

    expect(await screen.findByText('No admin access')).toBeTruthy();
    expect(api.overview).not.toHaveBeenCalled();
    await user.click(screen.getByRole('button', { name: 'Sign out' }));
    expect(auth.signOut).toHaveBeenCalled();
    expect(await screen.findByRole('button', { name: 'Sign in' })).toBeTruthy();
  });

  it('explains a database that is missing the admin migration', async () => {
    const outdated = () => {
      throw new ApiError(503, 'database_outdated', 'The LinguaLink database needs an update.');
    };
    const api = fakeApi({ me: vi.fn(async () => outdated()) });
    const { user } = start({ api });

    expect(await screen.findByText('The database needs an update')).toBeTruthy();
    expect(screen.getByText('supabase/migrations/0004_admin.sql')).toBeTruthy();
    expect(api.reports).not.toHaveBeenCalled();

    api.me.mockImplementation(async () => ({ id: 'admin-1', displayName: 'Nadia', email: 'n@example.com' }));
    await user.click(screen.getByRole('button', { name: 'Try again' }));
    expect(await screen.findByText('Platform activity')).toBeTruthy();
  });

  it('shows the overview numbers from the API', async () => {
    start();
    expect(await screen.findByText('2,486')).toBeTruthy();
    expect(screen.getByText('1 urgent')).toBeTruthy();
    expect(screen.getByText('English ↔ Japanese')).toBeTruthy();
    expect(screen.getByText('40%')).toBeTruthy();
    expect(screen.getByText('Spam / Scam')).toBeTruthy();
    const table = screen.getByRole('table');
    expect(within(table).getByText('Account suspended')).toBeTruthy();
    expect(within(table).getByText('Suspended')).toBeTruthy();
    // The open-report count shows in the sidebar.
    expect(await screen.findByLabelText('1 open')).toBeTruthy();
  });

  it('suspends a member for a chosen reason and duration', async () => {
    const { api, user } = start({ hash: '#/users' });

    const row = (await screen.findByText('sofia@example.com')).closest('tr');
    await user.click(within(row).getByRole('button', { name: 'Suspend' }));
    const dialog = screen.getByRole('dialog', { name: 'Suspend account' });
    await user.selectOptions(within(dialog).getByLabelText('Reason'), 'spam');
    await user.click(within(dialog).getByRole('button', { name: '30 Days' }));
    await user.type(within(dialog).getByLabelText('Internal admin note'), 'Sent links in three calls');
    await user.click(within(dialog).getByRole('button', { name: 'Confirm suspension' }));

    expect(api.suspend).toHaveBeenCalledWith(MEMBER.id, {
      reason: 'spam',
      duration: '30d',
      note: 'Sent links in three calls',
    });
    expect(await screen.findByRole('status')).toHaveProperty('textContent', 'Sofia is suspended until 24 Dec 2026.');
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(api.users).toHaveBeenCalledTimes(2);
  });

  it('searches members from the header', async () => {
    const { api, user } = start();
    await screen.findByText('Platform activity');
    await user.type(screen.getByLabelText('Search members'), 'sofia{Enter}');
    await waitFor(() => expect(api.users).toHaveBeenLastCalledWith({ q: 'sofia', filter: 'all', page: 1 }));
  });

  it('resolves a report with a note', async () => {
    const { api, user } = start({ hash: '#/reports' });

    await user.click(await screen.findByRole('button', { name: 'View details' }));
    const dialog = await screen.findByRole('dialog', { name: 'Report detail' });
    expect(await within(dialog).findByText('Kept insulting me after I asked them to stop.')).toBeTruthy();
    expect(within(dialog).getByText('12 min')).toBeTruthy();
    expect(within(dialog).getByText(/never recorded/)).toBeTruthy();

    await user.type(within(dialog).getByLabelText('Decision note (optional)'), 'Warned by email');
    await user.click(within(dialog).getByRole('button', { name: 'Resolve' }));
    expect(api.setReportStatus).toHaveBeenCalledWith(REPORT.id, 'resolved', 'Warned by email');
    expect(await screen.findByRole('status')).toHaveProperty('textContent', 'Report resolved.');
  });

  it('keeps a report whose reporter deleted their account', async () => {
    const { api, user } = start({ hash: '#/overview' });
    const { report, reports } = { report: await api.report(), reports: await api.reports() };
    api.report.mockResolvedValue({ ...report, reporter: NOBODY });
    api.reports.mockResolvedValue({ ...reports, reports: [{ ...REPORT, reporter: NOBODY }] });
    window.location.hash = '#/reports';

    expect(await screen.findByText('Deleted account → Sofia')).toBeTruthy();
    await user.click(screen.getByRole('button', { name: 'View details' }));
    const dialog = await screen.findByRole('dialog', { name: 'Report detail' });
    expect(await within(dialog).findByText('Deleted account')).toBeTruthy();
    // Only the reported member can still be opened, warned and suspended.
    expect(within(dialog).getAllByRole('button', { name: 'View member →' })).toHaveLength(1);
    expect(within(dialog).getByRole('button', { name: 'Suspend member' })).toBeTruthy();
  });

  it('suspends the reported member from the report, which resolves it', async () => {
    const { api, user } = start({ hash: `#/reports/${REPORT.id}` });

    const dialog = await screen.findByRole('dialog', { name: 'Report detail' });
    await user.click(await within(dialog).findByRole('button', { name: 'Suspend member' }));
    const suspend = screen.getByRole('dialog', { name: 'Suspend account' });
    expect(within(suspend).getByLabelText('Reason')).toHaveProperty('value', 'harassment');
    expect(within(suspend).getByText(/The report will be marked resolved/)).toBeTruthy();
    await user.click(within(suspend).getByRole('button', { name: 'Permanent' }));
    await user.click(within(suspend).getByRole('button', { name: 'Confirm suspension' }));

    expect(api.suspend).toHaveBeenCalledWith(MEMBER.id, {
      reason: 'harassment',
      duration: 'permanent',
      reportId: REPORT.id,
    });
    expect(await screen.findByRole('status')).toHaveProperty('textContent', 'Sofia is suspended permanently.');
  });

  it('shows API errors where the action happened', async () => {
    const api = fakeApi({
      suspend: vi.fn(async () => {
        throw new ApiError(409, 'cannot_suspend_admin', 'Admin accounts cannot be suspended.');
      }),
    });
    const { user } = start({ api, hash: '#/users' });
    const row = (await screen.findByText('sofia@example.com')).closest('tr');
    await user.click(within(row).getByRole('button', { name: 'Suspend' }));
    await user.click(screen.getByRole('button', { name: 'Confirm suspension' }));
    expect(await screen.findByText('Admin accounts cannot be suspended.')).toBeTruthy();
    expect(screen.getByRole('dialog', { name: 'Suspend account' })).toBeTruthy();
    await act(async () => {});
  });
});

describe('Statistics', () => {
  const card = (name) => screen.getByRole('heading', { name }).closest('section');

  it('shows totals, columns and how they compare with the period before', async () => {
    const { api, user } = start({ hash: '#/statistics' });
    await user.click(await screen.findByRole('link', { name: 'Statistics' }));
    await screen.findByRole('heading', { name: 'New users per day' });
    expect(api.statistics).toHaveBeenCalledWith({ days: 30, offset: -new Date().getTimezoneOffset() });

    expect(screen.getByText('2,486')).toBeTruthy();
    expect(screen.getByText('↓ 3 vs the 30 days before')).toBeTruthy();
    expect(screen.getByText('2 searching for a partner')).toBeTruthy();
    // 542 of 72 lessons for each of 40 learners.
    expect(screen.getByText('18%')).toBeTruthy();

    const users = card('New users per day');
    expect(within(users).getByText('5')).toBeTruthy();
    expect(within(users).getByText('↑ 1 vs the 30 days before')).toBeTruthy();
    const slots = users.querySelectorAll('.slot');
    expect(slots.length).toBe(30);
    expect([...slots].map((s) => s.dataset.value).slice(-8)).toEqual(['3', '0', '0', '0', '0', '0', '0', '2']);
    expect(within(card('Calls per day')).getByText('Same as the 30 days before')).toBeTruthy();
    expect(within(card('Lessons finished per day')).getByText('No lessons were finished in this period.')).toBeTruthy();

    const completion = card('Course completion');
    expect(within(completion).getByText('25%')).toBeTruthy();
    expect(within(completion).getByText('<1%')).toBeTruthy();
  });

  it('reads each column with the keyboard or the pointer', async () => {
    const { user } = start({ hash: '#/statistics' });
    const chart = await screen.findByRole('group', { name: /^New users per day: 5 new users from Tue, 24 Nov 2026 to/ });
    const said = () => within(chart).getByRole('status').textContent;
    act(() => chart.focus());
    await user.keyboard('{End}');
    expect(said()).toBe('Wed, 23 Dec 2026: 2 new users');
    await user.keyboard('{ArrowLeft}');
    expect(said()).toBe('Tue, 22 Dec 2026: 0 new users');
    await user.keyboard('{Home}{ArrowLeft}');
    expect(said()).toBe('Tue, 24 Nov 2026: 0 new users');
    await user.hover(chart.querySelectorAll('.slot')[22]);
    expect(said()).toBe('Wed, 16 Dec 2026: 3 new users');
    act(() => chart.blur());
    expect(said()).toBe('');
  });

  it('changes the period, keeps the old numbers meanwhile, and puts 12 weeks in weeks', async () => {
    let finish;
    const api = fakeApi({
      statistics: vi.fn(({ days }) =>
        days === 84
          ? new Promise((resolve) => { finish = () => resolve(statisticsFor(84)); })
          : Promise.resolve(statisticsFor(days))),
    });
    const { user } = start({ api, hash: '#/statistics' });
    await screen.findByRole('heading', { name: 'New users per day' });
    await user.click(screen.getByRole('button', { name: '12 weeks' }));
    expect(screen.getByRole('heading', { name: 'New users per day' })).toBeTruthy();
    await act(async () => finish());

    const weekly = card('New users per week');
    expect([...weekly.querySelectorAll('.slot')].map((s) => s.dataset.value).slice(-3)).toEqual(['0', '3', '2']);
    expect(within(weekly).getByText('↑ 1 vs the 12 weeks before')).toBeTruthy();
    await user.click(screen.getByRole('button', { name: '7 days' }));
    await waitFor(() => expect(card('New users per day').querySelectorAll('.slot').length).toBe(7));
  });

  it('shows the same numbers as tables', async () => {
    const { user } = start({ hash: '#/statistics' });
    await user.click(await screen.findByRole('button', { name: 'Show tables' }));
    const users = await screen.findByRole('table', { name: 'New users per day' });
    // The newest day comes first.
    expect(within(users).getAllByRole('row').slice(1, 3).map((r) => r.textContent)).toEqual([
      'Wed, 23 Dec 20262', 'Tue, 22 Dec 20260',
    ]);
    const course = screen.getByRole('table', { name: 'Course completion' });
    expect(within(course).getByRole('row', { name: 'Japanese 30 540 25%' })).toBeTruthy();
    await user.click(screen.getByRole('button', { name: 'Show charts' }));
    expect(screen.queryByRole('table')).toBeNull();
  });

  it('says when lessons are still being counted, and names the migration to run', async () => {
    const api = fakeApi({ statistics: vi.fn(async ({ days }) => statisticsFor(days, { uncounted: 1200 })) });
    const { user } = start({ api, hash: '#/statistics' });
    expect(await screen.findByText('The lessons of 1,200 members are not counted yet.')).toBeTruthy();
    api.statistics.mockRejectedValueOnce(new ApiError(503, 'database_outdated', 'Needs an update.'));
    await user.click(screen.getByRole('button', { name: 'Count more' }));
    expect((await screen.findByRole('alert')).textContent).toMatch(/0011_statistics\.sql/);
    await user.click(screen.getByRole('button', { name: 'Try again' }));
    await waitFor(() => expect(screen.queryByRole('alert')).toBeNull());
  });

  it('puts whole, round numbers beside the columns', () => {
    expect([0, 1, 4, 7, 11, 50, 380].map((max) => ticks(max))).toEqual([
      [0, 1], [0, 1], [0, 1, 2, 3, 4], [0, 2, 4, 6, 8], [0, 5, 10, 15], [0, 20, 40, 60], [0, 100, 200, 300, 400],
    ]);
    const days = Array.from({ length: 84 }, (_, i) => new Date(Date.UTC(2026, 9, 1 + i)).toISOString().slice(0, 10));
    expect(points(days, days.map(() => 1))[0]).toEqual({ label: '1 Oct', name: '1 Oct – 7 Oct 2026', value: 7 });
    expect(points(days, days.map(() => 1)).at(-1)).toMatchObject({ name: '17 Dec – 23 Dec 2026', value: 7 });
  });
});

describe('Appeals', () => {
  const nav = () => screen.getByRole('link', { name: /Appeals/ });

  it('lists what is waiting and counts it in the menu', async () => {
    const { api, user } = start({ hash: '#/appeals' });
    const row = (await screen.findByRole('button', { name: 'Review' })).closest('tr');
    expect(within(row).getByText('Sofia')).toBeTruthy();
    expect(within(row).getByText('Spam / Scam')).toBeTruthy();
    expect(within(row).getByText('7 Days')).toBeTruthy();
    expect(within(row).getByText('Pending')).toBeTruthy();
    expect(within(nav()).getByLabelText('2 pending')).toBeTruthy();
    expect(screen.getByRole('button', { name: /Rejected/ }).textContent).toBe('Rejected4');

    await user.click(screen.getByRole('button', { name: /Rejected/ }));
    expect(api.appeals).toHaveBeenLastCalledWith({ filter: 'rejected', page: 1 });
  });

  it('approves an appeal, which lifts the suspension', async () => {
    const { api, user } = start({ hash: '#/appeals' });
    await user.click(await screen.findByRole('button', { name: 'Review' }));
    const dialog = await screen.findByRole('dialog', { name: 'Appeal detail' });
    expect(await within(dialog).findByText('Someone else used my phone.')).toBeTruthy();
    expect(within(dialog).getByText(/Sent the same link to five people/)).toBeTruthy();
    expect(within(dialog).getByText(/appeal rejected/)).toBeTruthy();
    expect(within(dialog).getByText(/2 reports in total · blocked by 1/)).toBeTruthy();

    await user.click(within(dialog).getByRole('button', { name: 'Approve and lift suspension' }));
    expect(api.decideAppeal).toHaveBeenCalledWith(APPEAL.id, 'approved', '');
    expect(await screen.findByRole('status')).toHaveProperty(
      'textContent',
      'Appeal approved. Sofia can use LinguaLink again.',
    );
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(window.location.hash).toBe('#/appeals');
  });

  it('rejects an appeal with a reply', async () => {
    const { api, user } = start({ hash: `#/appeals/${APPEAL.id}` });
    await user.type(await screen.findByLabelText('Reply to the member (optional)'), '  It was your account. ');
    await user.click(screen.getByRole('button', { name: 'Reject appeal' }));
    expect(api.decideAppeal).toHaveBeenCalledWith(APPEAL.id, 'rejected', 'It was your account.');
    expect((await screen.findByRole('status')).textContent).toMatch(/stays in place/);
  });

  it('shows the decision when someone else was faster', async () => {
    const decided = {
      ...APPEAL_DETAIL, state: 'rejected', reviewer: 'Kong', reviewedAt: '2026-12-22T09:00:00Z', reply: 'No.',
    };
    const api = fakeApi({
      decideAppeal: vi.fn(async () => {
        api.appeal.mockResolvedValue(decided);
        throw new ApiError(409, 'appeal_decided', 'This appeal has already been decided.');
      }),
    });
    const { user } = start({ api, hash: `#/appeals/${APPEAL.id}` });
    await user.click(await screen.findByRole('button', { name: 'Approve and lift suspension' }));
    expect(await screen.findByText('This appeal has already been decided.')).toBeTruthy();
    expect(await screen.findByText(/Rejected by Kong/)).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Reject appeal' })).toBeNull();
  });

  it('explains a closed appeal and offers no decision', async () => {
    const api = fakeApi({ appeal: vi.fn(async () => ({ ...APPEAL_DETAIL, state: 'closed' })) });
    start({ api, hash: `#/appeals/${APPEAL.id}` });
    expect(await screen.findByText(/before anyone decided/)).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Approve and lift suspension' })).toBeNull();
  });

  it('names the migration to run, and the other pages keep working without it', async () => {
    const outdated = vi.fn(async () => {
      throw new ApiError(503, 'database_outdated', 'The LinguaLink database needs an update.');
    });
    const { user } = start({ api: fakeApi({ appeals: outdated }), hash: '#/appeals' });
    expect(await screen.findByText('supabase/migrations/0010_appeals.sql')).toBeTruthy();
    expect(within(nav()).queryByLabelText(/pending/)).toBeNull();

    await user.click(screen.getByRole('link', { name: /Feedback & Reports/ }));
    expect(await screen.findByText('Kept insulting me after I asked them to stop.')).toBeTruthy();
    expect(screen.getByLabelText('1 open')).toBeTruthy();
  });
});

describe('Sorting', () => {
  const heading = (name) => screen.getByRole('columnheader', { name });

  it('sorts members one way, the other way and back to the usual order', async () => {
    const users = vi.fn(async ({ page }) => ({ total: 45, page, pageSize: 20, users: [MEMBER] }));
    const { user } = start({ api: fakeApi({ users }), hash: '#/users' });
    await screen.findByText('sofia@example.com');
    expect(users).toHaveBeenLastCalledWith({ q: '', filter: 'all', page: 1 });

    await user.click(screen.getByRole('button', { name: /Next/ }));
    expect(users).toHaveBeenLastCalledWith({ q: '', filter: 'all', page: 2 });

    // The most reports first, from the first page.
    await user.click(screen.getByRole('button', { name: 'Open reports' }));
    expect(users).toHaveBeenLastCalledWith({ q: '', filter: 'all', page: 1, sort: 'reports', dir: 'desc' });
    expect(heading('Open reports').getAttribute('aria-sort')).toBe('descending');

    await user.click(screen.getByRole('button', { name: 'Open reports' }));
    expect(users).toHaveBeenLastCalledWith({ q: '', filter: 'all', page: 1, sort: 'reports', dir: 'asc' });
    expect(heading('Open reports').getAttribute('aria-sort')).toBe('ascending');

    await user.click(screen.getByRole('button', { name: 'Open reports' }));
    expect(users).toHaveBeenLastCalledWith({ q: '', filter: 'all', page: 1 });
    expect(heading('Open reports').hasAttribute('aria-sort')).toBe(false);

    // Names start at A, and the order stays when the filter changes.
    await user.click(screen.getByRole('button', { name: 'Member' }));
    await user.click(screen.getByRole('button', { name: 'Suspended' }));
    expect(users).toHaveBeenLastCalledWith({ q: '', filter: 'suspended', page: 1, sort: 'name', dir: 'asc' });
  });

  it.each([
    ['reports', 'Received', { sort: 'received', dir: 'desc' }],
    ['suspensions', 'Ends', { sort: 'ends', dir: 'asc' }],
    ['appeals', 'Earlier suspensions', { sort: 'earlier', dir: 'desc' }],
  ])('sorts %s by a column', async (name, column, params) => {
    const { api, user } = start({ hash: `#/${name}` });
    await user.click(await screen.findByRole('button', { name: column }));
    expect(api[name]).toHaveBeenLastCalledWith(expect.objectContaining({ page: 1, ...params }));
  });

  it('names the migration when the database cannot sort yet, and goes back to the usual order', async () => {
    const reports = vi.fn(async ({ sort }) => {
      if (sort) throw new ApiError(503, 'database_outdated', 'The LinguaLink database needs an update.');
      return fakeApi().reports();
    });
    const { user } = start({ api: fakeApi({ reports }), hash: '#/reports' });
    expect(await screen.findByText('Kept insulting me after I asked them to stop.')).toBeTruthy();

    await user.click(screen.getByRole('button', { name: 'Priority' }));
    expect(await screen.findByText('supabase/migrations/0019_admin_lists.sql')).toBeTruthy();
    await user.click(screen.getByRole('button', { name: 'Usual order' }));
    await waitFor(() => expect(screen.queryByRole('alert')).toBeNull());
    expect(await screen.findByText('Kept insulting me after I asked them to stop.')).toBeTruthy();
  });

  it('keeps what can be done with a row in the last column of every table', async () => {
    const pages = ['overview', 'users', 'reports', 'appeals', 'missions', 'announcements'];
    const { container } = render(<App auth={fakeAuth()} makeApi={() => fakeApi()} />);
    for (const page of pages) {
      act(() => {
        window.location.hash = `#/${page}`;
        window.dispatchEvent(new HashChangeEvent('hashchange'));
      });
      await waitFor(() => expect(container.querySelector('td.acts button'), page).toBeTruthy());
      for (const row of container.querySelectorAll('tr')) expect(row.lastElementChild.className, page).toBe('acts');
    }
  });
});

/** An answer that arrives when the test says so. */
function later() {
  let settle;
  const promise = new Promise((resolve, reject) => {
    settle = { resolve, reject };
  });
  return { promise, ...settle };
}

const visit = (path) =>
  act(async () => {
    window.location.hash = `#${path}`;
    window.dispatchEvent(new HashChangeEvent('hashchange'));
  });

describe('Moving around', () => {
  const TEXT = 'Kept insulting me after I asked them to stop.';

  it('shows a page that was open before at once, and brings it up to date', async () => {
    const answers = [Promise.resolve({ total: 1, page: 1, pageSize: 20, users: [MEMBER] })];
    const again = later();
    answers.push(again.promise);
    const { api } = start({ api: fakeApi({ users: vi.fn(() => answers.shift()) }), hash: '#/users' });
    await screen.findByText('sofia@example.com');

    await visit('/settings');
    expect(screen.queryByText('sofia@example.com')).toBeNull();
    await visit('/users');
    expect(screen.getByText('sofia@example.com')).toBeTruthy();
    expect(api.users).toHaveBeenCalledTimes(2);

    const renamed = { ...MEMBER, email: 'new@example.com' };
    await act(async () => again.resolve({ total: 1, page: 1, pageSize: 20, users: [renamed] }));
    expect(screen.getByText('new@example.com')).toBeTruthy();
  });

  it('asks once for what the menu and the page both show', async () => {
    const { api } = start({ hash: '#/reports' });
    await screen.findByText(TEXT);
    expect(api.reports).toHaveBeenCalledTimes(1);
    await visit('/appeals');
    await screen.findByText('Sofia');
    expect(api.reports).toHaveBeenCalledTimes(1);
    // Once for the menu when the panel opened, once for the page now.
    expect(api.appeals).toHaveBeenCalledTimes(2);
  });

  it('never shows an answer from before a change', async () => {
    const { api, user } = start({ hash: '#/users' });
    await screen.findByText('sofia@example.com');
    await visit('/reports');
    await user.click(await screen.findByRole('button', { name: 'Resolve' }));
    expect(await screen.findByText('Report resolved.')).toBeTruthy();
    // For the menu, for the page, and again after the change.
    expect(api.reports).toHaveBeenCalledTimes(3);

    // The member's open reports are different now, so the old rows are not shown.
    const answer = later();
    api.users.mockImplementationOnce(() => answer.promise);
    await visit('/users');
    expect(screen.queryByText('sofia@example.com')).toBeNull();
    await act(async () => answer.resolve({ total: 1, page: 1, pageSize: 20, users: [{ ...MEMBER, openReports: 0 }] }));
    expect(screen.getByText('sofia@example.com')).toBeTruthy();
  });

  it('forgets an answer that was still on its way during a change', async () => {
    const slow = later();
    const answers = createAnswers();
    const api = forgetful({ setReportStatus: async () => null }, answers);
    const loading = answers.load('users', () => slow.promise);
    await api.setReportStatus('report-1', 'resolved');
    slow.resolve('from before');
    await loading;
    expect(answers.get('users')).toBeUndefined();
  });

  it('knows for every call whether it changes something', () => {
    const api = createApi({ baseUrl: '', token: async () => 'token' });
    const reads = [
      'me', 'overview', 'statistics', 'users', 'user', 'reports', 'report', 'suspensions', 'appeals', 'appeal',
      'announcements', 'matching', 'content', 'contentHistory', 'missions', 'mission',
    ];
    expect([...reads, ...Object.keys(CHANGES)].sort()).toEqual(Object.keys(api).sort());
  });

  it('comes back to the same filter, order and page', async () => {
    const users = vi.fn(async ({ page }) => ({ total: 45, page, pageSize: 20, users: [MEMBER] }));
    const { user } = start({ api: fakeApi({ users }), hash: '#/users' });
    await user.click(await screen.findByRole('button', { name: 'Active' }));
    await user.click(screen.getByRole('button', { name: 'Joined' }));
    await user.click(await screen.findByRole('button', { name: /Next/ }));
    const list = '#/users?filter=active&page=2&sort=joined&dir=desc';
    expect(window.location.hash).toBe(list);

    await user.click(await screen.findByRole('button', { name: 'View' }));
    const dialog = await screen.findByRole('dialog', { name: 'Member details' });
    await user.click(within(dialog).getByRole('button', { name: 'Close' }));
    expect(window.location.hash).toBe(list);
    expect(users).toHaveBeenLastCalledWith({ q: '', filter: 'active', page: 2, sort: 'joined', dir: 'desc' });

    // The menu starts afresh, and nonsense in the address does no harm.
    await visit('/users');
    expect(users).toHaveBeenLastCalledWith({ q: '', filter: 'all', page: 1 });
    await visit('/users?filter=nobody&page=-3&sort=password&dir=desc');
    expect(users).toHaveBeenLastCalledWith({ q: '', filter: 'all', page: 1 });
  });

  it('goes to the last page when the page it is on is gone', async () => {
    const users = vi.fn(async ({ page }) => ({
      total: 20, page, pageSize: 20, users: page === 1 ? [MEMBER] : [],
    }));
    start({ api: fakeApi({ users }), hash: '#/users?page=2' });
    expect(await screen.findByText('sofia@example.com')).toBeTruthy();
    expect(window.location.hash).toBe('#/users');
  });

  it('clears a search with the box, which keeps the focus', async () => {
    const { api, user } = start({ hash: '#/users?q=sof' });
    const box = await screen.findByRole('searchbox', { name: 'Search by name or email' });
    expect(box.value).toBe('sof');
    await user.clear(box);
    expect(api.users).toHaveBeenLastCalledWith({ q: '', filter: 'all', page: 1 });
    expect(document.activeElement).toBe(screen.getByRole('searchbox', { name: 'Search by name or email' }));
  });

  it('loads again when the admin comes back after a while', async () => {
    const { api } = start({ hash: '#/reports' });
    await screen.findByText(TEXT);
    const now = vi.spyOn(Date, 'now');
    const hidden = vi.spyOn(document, 'hidden', 'get');
    const turn = (away, ms) =>
      act(async () => {
        now.mockReturnValue(ms);
        hidden.mockReturnValue(away);
        document.dispatchEvent(new Event('visibilitychange'));
      });
    try {
      await turn(true, 1_000_000);
      await turn(false, 1_030_000);
      expect(api.reports).toHaveBeenCalledTimes(1);
      await turn(true, 1_040_000);
      await turn(false, 1_110_000);
      expect(api.reports).toHaveBeenCalledTimes(2);
    } finally {
      now.mockRestore();
      hidden.mockRestore();
    }
  });

  it('names the page in the tab, and opens a page from its number', async () => {
    const { user } = start();
    await user.click(await screen.findByRole('link', { name: /Suspended accounts/ }));
    await waitFor(() => expect(document.title).toBe('Suspensions · LinguaLink Admin'));
  });

  it('says why the first answer takes long', async () => {
    vi.useFakeTimers();
    try {
      start({ api: fakeApi({ overview: vi.fn(() => new Promise(() => {})) }) });
      // Signing in and asking who this is come first.
      for (let i = 0; i < 3; i++) await act(() => vi.advanceTimersByTimeAsync(1));
      await act(() => vi.advanceTimersByTimeAsync(4000));
      expect(screen.getByRole('status').textContent).toBe('Loading…');
      await act(() => vi.advanceTimersByTimeAsync(2000));
      expect(screen.getByRole('status').textContent).toContain('may need a minute to start');
    } finally {
      vi.useRealTimers();
    }
  });

  it('keeps the menu when a page breaks', async () => {
    const quiet = vi.spyOn(console, 'error').mockImplementation(() => {});
    try {
      start({ api: fakeApi({ overview: vi.fn(async () => ({})) }) });
      expect(await screen.findByText(/This page could not be shown/)).toBeTruthy();
      await visit('/users');
      expect(await screen.findByText('sofia@example.com')).toBeTruthy();
    } finally {
      quiet.mockRestore();
    }
  });
});

describe('Windows', () => {
  async function suspending() {
    const started = start({ hash: '#/users' });
    const button = await screen.findByRole('button', { name: 'Suspend' });
    await started.user.click(button);
    const dialog = screen.getByRole('dialog', { name: 'Suspend account' });
    return { ...started, button, dialog, note: within(dialog).getByRole('textbox') };
  }

  it('asks before throwing away what was typed', async () => {
    const { user, dialog, note } = await suspending();
    await user.type(note, 'Sent links');
    await user.keyboard('{Escape}');
    await user.click(within(dialog).getByRole('button', { name: 'Keep writing' }));
    expect(note.value).toBe('Sent links');
    expect(document.activeElement).toBe(note);

    await user.click(within(dialog).getByRole('button', { name: 'Close' }));
    await user.click(within(dialog).getByRole('button', { name: 'Discard' }));
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  it('closes at once when nothing was typed, and goes back to the button', async () => {
    const { user, button } = await suspending();
    await user.keyboard('{Escape}');
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(document.activeElement).toBe(button);
  });

  it('keeps Tab inside', async () => {
    const { user, dialog } = await suspending();
    for (let i = 0; i < 14; i++) {
      await user.tab({ shift: i > 9 });
      expect(dialog.contains(document.activeElement)).toBe(true);
    }
  });

  it('leaves the cursor where it is when the page behind loads again', async () => {
    const { user, note } = await suspending();
    await user.type(note, 'Sent');
    await visit('/users?filter=active');
    expect(document.activeElement).toBe(note);
  });

  it('keeps an announcement that is only being checked', async () => {
    const { user } = start({ hash: '#/announcements' });
    const open = await screen.findByRole('button', { name: 'New announcement' });
    await waitFor(() => expect(open.disabled).toBe(false));
    await user.click(open);
    await user.type(screen.getByLabelText('Title'), 'Hello');
    await user.type(screen.getByLabelText(/^Announcement/), 'New lessons.');
    await user.click(screen.getByRole('button', { name: 'Preview' }));
    expect(await screen.findByRole('dialog', { name: 'Check before sending' })).toBeTruthy();
    await user.keyboard('{Escape}');
    expect(screen.getByRole('button', { name: 'Keep writing' })).toBeTruthy();
  });
});

describe('Missions', () => {
  it('lists missions and decks, filtered by status and sorted by a column', async () => {
    const { user } = start({ hash: '#/missions' });
    const table = (await screen.findByText('Ordering Food at a Restaurant')).closest('table');
    expect(within(table).getByText('Vocabulary decks')).toBeTruthy();

    await user.click(screen.getByRole('button', { name: /^Draft/ }));
    expect(within(table).queryByText('Ordering Food at a Restaurant')).toBeNull();
    expect(within(table).getByText('Getting around')).toBeTruthy();

    await user.click(screen.getByRole('button', { name: /^All/ }));
    await user.click(screen.getByRole('button', { name: 'Minutes' }));
    const titles = () => within(table).getAllByRole('row').slice(1).map((r) => r.querySelector('b').textContent);
    expect(titles()).toEqual(['Getting around', 'Ordering Food at a Restaurant']);
    await user.click(screen.getByRole('button', { name: 'Minutes' }));
    expect(titles()).toEqual(['Ordering Food at a Restaurant', 'Getting around']);
  });

  it('creates a draft, and names a vocabulary line it cannot read', async () => {
    const { api, user } = start({ hash: '#/missions' });
    await user.click(await screen.findByRole('button', { name: 'Create New Mission' }));
    const dialog = screen.getByRole('dialog', { name: 'Create New Mission' });

    await user.type(within(dialog).getByLabelText('Title'), 'Small talk at work');
    await user.selectOptions(within(dialog).getByLabelText('Level'), 'intermediate');
    await user.type(
      within(dialog).getByLabelText('Objectives'),
      'Greet a colleague{Enter}Ask about their weekend{Enter}{Enter}Close the chat politely',
    );
    expect(within(dialog).getByText(/^3 of 3\./)).toBeTruthy();
    await user.type(within(dialog).getByLabelText('Suggested questions'), 'How was your weekend?');
    await user.selectOptions(within(dialog).getByLabelText('Vocabulary language'), 'ja');
    await user.type(within(dialog).getByLabelText('Japanese words'), '同僚 / dōryō / colleague{Enter}週末');
    await user.click(within(dialog).getByRole('button', { name: 'Create draft' }));
    expect(await within(dialog).findByText(/Japanese vocabulary, line 2/)).toBeTruthy();
    expect(api.createMission).not.toHaveBeenCalled();

    await user.type(within(dialog).getByLabelText('Japanese words'), ' / weekend');
    await user.click(within(dialog).getByRole('button', { name: 'Create draft' }));
    expect(api.createMission).toHaveBeenCalledWith({
      kind: 'mission',
      title: 'Small talk at work',
      level: 'intermediate',
      minutes: 10,
      objectives: ['Greet a colleague', 'Ask about their weekend', 'Close the chat politely'],
      questions: ['How was your weekend?'],
      vocabulary: {
        ja: [
          { term: '同僚', reading: 'dōryō', meaning: 'colleague' },
          { term: '週末', reading: '', meaning: 'weekend' },
        ],
      },
    });
    expect((await screen.findByRole('status')).textContent).toMatch(/is saved as a draft/);
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  it('saves and publishes a draft deck', async () => {
    const { api, user } = start({ hash: '#/missions/getting-around' });
    const dialog = await screen.findByRole('dialog', { name: 'Edit vocabulary deck' });
    expect(within(dialog).getByLabelText('Content type')).toHaveProperty('disabled', true);
    expect(within(dialog).queryByLabelText('Objectives')).toBeNull();
    expect(within(dialog).getByLabelText('Japanese words')).toHaveProperty('value', '駅 / eki / station');

    await user.clear(within(dialog).getByLabelText('Minutes'));
    await user.type(within(dialog).getByLabelText('Minutes'), '6');
    await user.click(within(dialog).getByRole('button', { name: 'Publish' }));
    expect(api.saveMission).toHaveBeenCalledWith('getting-around', {
      kind: 'deck',
      title: 'Getting around',
      level: 'intermediate',
      minutes: 6,
      vocabulary: { ja: [{ term: '駅', reading: 'eki', meaning: 'station' }] },
    });
    expect(api.setMissionStatus).toHaveBeenCalledWith('getting-around', 'published');
    expect((await screen.findByRole('status')).textContent).toMatch(/is published/);
  });

  it('publishes an unchanged draft without logging an edit', async () => {
    const { api, user } = start({ hash: '#/missions/getting-around' });
    const dialog = await screen.findByRole('dialog', { name: 'Edit vocabulary deck' });
    await user.click(await within(dialog).findByRole('button', { name: 'Publish' }));
    await waitFor(() => expect(api.setMissionStatus).toHaveBeenCalledWith('getting-around', 'published'));
    expect(api.saveMission).not.toHaveBeenCalled();
  });

  it('asks twice before deleting a draft, and never offers it for published missions', async () => {
    const { api, user } = start({ hash: '#/missions/getting-around' });
    const dialog = await screen.findByRole('dialog', { name: 'Edit vocabulary deck' });
    await user.click(within(dialog).getByRole('button', { name: 'Delete draft' }));
    expect(api.deleteMission).not.toHaveBeenCalled();
    expect(within(dialog).getByRole('alert').textContent).toMatch(/Delete “Getting around”\?/);
    await user.click(within(dialog).getByRole('button', { name: 'Keep it' }));
    expect(within(dialog).queryByRole('alert')).toBeNull();
    await user.click(within(dialog).getByRole('button', { name: 'Delete draft' }));
    await user.click(within(dialog).getByRole('button', { name: 'Delete for good' }));
    expect(api.deleteMission).toHaveBeenCalledWith('getting-around');

    window.location.hash = '#/missions/food';
    const live = await screen.findByRole('dialog', { name: 'Edit mission' });
    expect(await within(live).findByText(/This is live/)).toBeTruthy();
    expect(within(live).queryByRole('button', { name: 'Delete draft' })).toBeNull();
  });

  it('explains why the last published mission stays published', async () => {
    const api = fakeApi({
      setMissionStatus: vi.fn(async () => {
        throw new ApiError(409, 'last_mission', 'Keep at least one mission published, so learners always have one to practise.');
      }),
    });
    const { user } = start({ api, hash: '#/missions/food' });
    const dialog = await screen.findByRole('dialog', { name: 'Edit mission' });
    await user.click(await within(dialog).findByRole('button', { name: 'Unpublish' }));
    expect(await within(dialog).findByText(/Keep at least one mission published/)).toBeTruthy();
    expect(within(dialog).getByRole('button', { name: 'Unpublish' })).toHaveProperty('disabled', false);
  });
});

describe('Announcements', () => {
  it('lists what was sent and what was withdrawn', async () => {
    start({ hash: '#/announcements' });
    const sent = (await screen.findByText('New Japanese lessons')).closest('tr');
    expect(within(sent).getByText('Sent')).toBeTruthy();
    expect(within(sent).getByText('Nadia')).toBeTruthy();
    const withdrawn = screen.getByText('Maintenance on Sunday').closest('tr');
    expect(within(withdrawn).getByText('Withdrawn')).toBeTruthy();
    expect(within(withdrawn).getByText('Former admin')).toBeTruthy();
  });

  it('shows a preview before anything is sent', async () => {
    const { api, user } = start({ hash: '#/announcements' });
    await screen.findByText('New Japanese lessons');
    await user.click(screen.getByRole('button', { name: 'New announcement' }));
    await user.click(screen.getByRole('button', { name: 'Preview' }));
    expect((await screen.findByRole('alert')).textContent).toBe('Write a title.');
    await user.type(screen.getByLabelText('Title'), '  Holiday hours ');
    await user.click(screen.getByRole('button', { name: 'Preview' }));
    expect(screen.getByRole('alert').textContent).toBe('Write the announcement.');
    await user.type(screen.getByLabelText(/^Announcement/), 'Support answers again on 2 January.');
    await user.click(screen.getByRole('button', { name: 'Preview' }));

    const dialog = screen.getByRole('dialog', { name: 'Check before sending' });
    expect(within(dialog).getAllByText('Holiday hours')).toHaveLength(2);
    expect(within(dialog).getByText(/goes to 2,486 members and cannot be edited/)).toBeTruthy();
    expect(api.sendAnnouncement).not.toHaveBeenCalled();

    // Going back keeps the text.
    await user.click(within(dialog).getByRole('button', { name: 'Back to editing' }));
    expect(screen.getByLabelText(/^Announcement/).value).toBe('Support answers again on 2 January.');
    await user.click(screen.getByRole('button', { name: 'Preview' }));
    await user.click(screen.getByRole('button', { name: 'Send to 2,486 members' }));
    const [[body]] = api.sendAnnouncement.mock.calls;
    expect(body).toEqual({
      id: expect.stringMatching(/^[0-9a-f-]{36}$/), title: 'Holiday hours', body: 'Support answers again on 2 January.',
    });
    expect((await screen.findByRole('status')).textContent).toBe('“Holiday hours” is sent.');
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(api.announcements).toHaveBeenCalledTimes(2);
  });

  it('sends the same announcement again after a lost answer', async () => {
    const api = fakeApi();
    api.sendAnnouncement.mockRejectedValueOnce(new ApiError(0, 'offline', "Can't reach the LinguaLink API."));
    const { user } = start({ api, hash: '#/announcements' });
    await screen.findByText('New Japanese lessons');
    await user.click(screen.getByRole('button', { name: 'New announcement' }));
    await user.type(screen.getByLabelText('Title'), 'Hello');
    await user.type(screen.getByLabelText(/^Announcement/), 'Hi all.');
    await user.click(screen.getByRole('button', { name: 'Preview' }));
    await user.click(screen.getByRole('button', { name: /^Send to/ }));
    expect((await screen.findByRole('alert')).textContent).toMatch(/Can't reach/);
    await user.click(screen.getByRole('button', { name: /^Send to/ }));
    await screen.findByRole('status');
    const [first, second] = api.sendAnnouncement.mock.calls;
    expect(second[0].id).toBe(first[0].id);
  });

  it('asks before withdrawing, and offers it once', async () => {
    const { api, user } = start({ hash: '#/announcements' });
    await user.click(await screen.findByRole('button', { name: 'View New Japanese lessons' }));
    await user.click(screen.getByRole('button', { name: 'Withdraw' }));
    expect(api.withdrawAnnouncement).not.toHaveBeenCalled();
    await user.click(screen.getByRole('button', { name: 'Yes, withdraw' }));
    expect(api.withdrawAnnouncement).toHaveBeenCalledWith('note-2');
    expect((await screen.findByRole('status')).textContent).toMatch(/Members no longer see it/);

    await user.click(screen.getByRole('button', { name: 'View Maintenance on Sunday' }));
    expect(await screen.findByText(/Withdrawn by Nadia · /)).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Withdraw' })).toBeNull();
  });

  it('names the migration to run', async () => {
    const outdated = vi.fn(async () => {
      throw new ApiError(503, 'database_outdated', 'The LinguaLink database needs an update.');
    });
    start({ api: fakeApi({ announcements: outdated }), hash: '#/announcements' });
    expect(await screen.findByText('supabase/migrations/0013_announcements.sql')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'New announcement' }).disabled).toBe(true);
  });
});

describe('Settings', () => {
  it('pauses matching only after saying what will happen', async () => {
    const { api, user } = start({ hash: '#/settings' });
    const card = await screen.findByRole('region', { name: 'Matching' });
    expect(within(card).getByText('On')).toBeTruthy();
    await user.type(within(card).getByLabelText(/^Message for members/), ' Back at 3 pm. ');
    await user.click(within(card).getByRole('button', { name: 'Pause matching' }));

    const dialog = screen.getByRole('dialog', { name: 'Pause matching?' });
    expect(within(dialog).getByText('Back at 3 pm.')).toBeTruthy();
    expect(within(dialog).getByText(/^2 members who are searching are stopped and told why\. 1 call goes on/)).toBeTruthy();
    expect(api.setMatching).not.toHaveBeenCalled();
    await user.click(within(dialog).getByRole('button', { name: 'Cancel' }));
    expect(api.setMatching).not.toHaveBeenCalled();
    expect(screen.getByLabelText(/^Message for members/).value).toBe(' Back at 3 pm. ');

    await user.click(screen.getByRole('button', { name: 'Pause matching' }));
    await user.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'Pause matching' }));
    expect(api.setMatching).toHaveBeenCalledWith({ paused: true, message: 'Back at 3 pm.' });
    expect((await screen.findByRole('status')).textContent).toBe('Matching is paused.');
    expect(await screen.findByText('Paused')).toBeTruthy();
    expect(screen.queryByRole('dialog')).toBeNull();
    expect(screen.getByText(/^Changed by Nadia · /)).toBeTruthy();
  });

  it('changes the message and resumes', async () => {
    const api = fakeApi(fakeMatching({
      paused: true, message: 'Back at 3 pm.', changedAt: '2026-12-24T09:00:00Z', changedBy: null, searching: 0,
    }));
    const { user } = start({ api, hash: '#/settings' });
    const box = await screen.findByLabelText(/^Message for members/);
    expect(screen.getByText(/^Changed by a former admin/)).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Change message' }).disabled).toBe(true);
    await user.clear(box);
    await user.click(screen.getByRole('button', { name: 'Change message' }));
    // Empty is the standard message, and the admin sees which one that is.
    expect(within(screen.getByRole('dialog')).getByText(STANDARD)).toBeTruthy();
    await user.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'Change message' }));
    expect(api.setMatching).toHaveBeenLastCalledWith({ paused: true, message: '' });

    await screen.findByText('The message is changed.');
    await user.click(screen.getByRole('button', { name: 'Resume matching' }));
    await user.click(within(screen.getByRole('dialog')).getByRole('button', { name: 'Resume matching' }));
    expect(api.setMatching).toHaveBeenLastCalledWith({ paused: false });
    expect(await screen.findByText('On')).toBeTruthy();
  });

  it('keeps the question open when it could not be saved', async () => {
    const api = fakeApi();
    api.setMatching.mockRejectedValueOnce(new ApiError(0, 'offline', "Can't reach the LinguaLink API."));
    const { user } = start({ api, hash: '#/settings' });
    await user.click(await screen.findByRole('button', { name: 'Pause matching' }));
    const save = within(screen.getByRole('dialog')).getByRole('button', { name: 'Pause matching' });
    await user.click(save);
    expect((await screen.findByRole('alert')).textContent).toMatch(/Can't reach/);
    await user.click(save);
    expect(await screen.findByText('Paused')).toBeTruthy();
  });

  it('names the migration to run', async () => {
    const outdated = vi.fn(async () => {
      throw new ApiError(503, 'database_outdated', 'The LinguaLink database needs an update.');
    });
    start({ api: fakeApi({ matching: outdated }), hash: '#/settings' });
    expect(await screen.findByText('supabase/migrations/0017_matching_pause.sql')).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Pause matching' })).toBeNull();
  });

  it('shows changes in the recent admin activity', async () => {
    const api = fakeApi();
    const overview = await api.overview();
    api.overview.mockResolvedValue({
      ...overview,
      activity: [{
        id: 9, at: '2026-12-24T10:00:00Z', action: 'matching_paused', admin: 'Nadia', target: null, targetId: null,
        reportId: null, details: { message: 'Back at 3 pm.' },
      }],
    });
    const { user } = start({ api });
    const row = (await screen.findByText('Matching paused')).closest('tr');
    expect(within(row).getByText('Back at 3 pm.')).toBeTruthy();
    await user.click(within(row).getByRole('button', { name: 'Settings →' }));
    expect(await screen.findByRole('region', { name: 'Matching' })).toBeTruthy();
  });
});

describe('Course Content', () => {
  beforeEach(() => window.localStorage.clear());

  const unit = () => screen.getByRole('region', { name: 'Food and drink' });
  const row = (name) => screen.getByRole('button', { name: `Open “${name}”` }).closest('tr');
  const tab = (name) => within(screen.getByRole('group', { name: 'Checks' })).getByRole('button', { name });

  async function openUnit(language) {
    const page = start({ hash: '#/content' });
    if (language) await page.user.selectOptions(await screen.findByLabelText('Language to check'), language);
    await page.user.click(await screen.findByRole('button', { name: /Food and drink/ }));
    return page;
  }

  it('checks one language at a time, and leaves flagged texts for a closer look', async () => {
    const { api, user } = await openUnit('Malay');
    expect(within(unit()).getByText('0 of 3 checked')).toBeTruthy();
    expect(within(row('tea')).getByText(/Drugs, alcohol or gambling: “bir”/)).toBeTruthy();

    // "tea" is flagged, so it is not among the others.
    await user.click(screen.getByRole('button', { name: 'Mark the other 2 as fine' }));
    expect(api.reviewContent).toHaveBeenCalledWith({
      language: 'ms', status: 'ok',
      items: [
        { kind: 'word', id: 'food:1', version: 'v-air' },
        { kind: 'sentence', id: 'food:1', version: 'v-saya minum air' },
      ],
    });
    expect(await within(unit()).findByText('2 of 3 checked')).toBeTruthy();
    expect(within(row('water')).getByText('Fine')).toBeTruthy();
    expect(within(row('water')).getByText(/^Nadia · Today/)).toBeTruthy();
    expect(within(row('tea')).getByText('Not checked')).toBeTruthy();

    // The Japanese still has to be checked, and a check can be taken back.
    await user.selectOptions(screen.getByLabelText('Language to check'), 'Japanese');
    expect(within(unit()).getByText('0 of 3 checked')).toBeTruthy();
    expect(within(row('water')).getByText('mizu')).toBeTruthy();
    await user.selectOptions(screen.getByLabelText('Language to check'), 'Malay');
    await user.click(screen.getByRole('button', { name: 'Undo the check of “water”' }));
    expect(api.reviewContent.mock.lastCall[0].status).toBe('none');
    expect(await within(unit()).findByText('1 of 3 checked')).toBeTruthy();
  });

  it('asks what is wrong, and shows it to whoever corrects the word', async () => {
    const { api, user } = await openUnit('Malay');
    await user.click(screen.getByRole('button', { name: '“tea” needs a change' }));
    const ask = screen.getByRole('dialog', { name: 'What needs to change?' });
    expect(within(ask).getByRole('button', { name: 'Save' }).disabled).toBe(true);
    await user.type(within(ask).getByLabelText(/^Note/), 'Tea is teh.');
    await user.click(within(ask).getByRole('button', { name: 'Save' }));
    expect(api.reviewContent).toHaveBeenCalledWith({
      language: 'ms', status: 'change', note: 'Tea is teh.', items: [{ kind: 'word', id: 'food:2', version: 'v-bir' }],
    });
    expect(await within(row('tea')).findByText('Needs a change')).toBeTruthy();

    await user.click(screen.getByRole('button', { name: 'Open “tea”' }));
    const form = await screen.findByRole('dialog', { name: 'Word in Food and drink' });
    expect(within(form).getByText(/Malay: Tea is teh\. — Nadia/)).toBeTruthy();
    const save = within(form).getByRole('button', { name: 'Save changes' });
    expect(save.disabled).toBe(true);
    // An earlier version fills the form and is saved like any other change.
    await user.click(await within(form).findByRole('button', { name: 'Use again' }));
    expect(within(form).getByLabelText('Malay').value).toBe('teh');
    expect(within(form).getByLabelText('Emoji').value).toBe('☕');
    await user.click(save);
    expect(api.saveContent).toHaveBeenCalledWith('word', 'food:2', {
      version: 'w2', emoji: '☕', en: 'tea', ms: 'teh', zh: '茶', zh_reading: 'chá', ja: 'お茶', ja_reading: 'ocha',
    });
    expect((await screen.findByRole('status')).textContent).toBe('“tea” is saved.');
    expect(await within(unit()).findByText('teh')).toBeTruthy();
    // The new text has not been checked by anyone.
    expect(within(row('tea')).getByText('Not checked')).toBeTruthy();
    expect(screen.queryByRole('dialog')).toBeNull();
  });

  it('keeps what was typed when a rule refuses it', async () => {
    const { api, user } = await openUnit();
    api.saveContent.mockRejectedValueOnce(new ApiError(422, 'content_rule', '“air” is in this unit twice (Malay).'));
    await user.click(screen.getByRole('button', { name: 'Open “tea”' }));
    const form = await screen.findByRole('dialog');
    await user.clear(within(form).getByLabelText('Malay'));
    await user.type(within(form).getByLabelText('Malay'), 'air');
    await user.click(within(form).getByRole('button', { name: 'Save changes' }));
    expect((await within(form).findByRole('alert')).textContent).toBe('“air” is in this unit twice (Malay).');
    expect(within(form).getByLabelText('Malay').value).toBe('air');
  });

  it('shows the new text when someone else changed it during the check', async () => {
    const { api, user } = await openUnit('Malay');
    api.reviewContent.mockRejectedValueOnce(new ApiError(409, 'content_changed', 'Someone else has just changed this.'));
    await user.click(screen.getByRole('button', { name: 'Mark “water” as fine' }));
    expect((await screen.findByRole('alert')).textContent).toMatch(/Someone else/);
    expect(api.content).toHaveBeenCalledTimes(2);
    expect(within(row('water')).getByText('Not checked')).toBeTruthy();
  });

  it('finds texts in any language and by what is left to do', async () => {
    const { user } = await openUnit('Malay');
    await user.type(screen.getByLabelText('Search the content'), 'shui');
    expect(within(unit()).getAllByRole('button', { name: /^Open/ }).length).toBe(2);
    await user.clear(screen.getByLabelText('Search the content'));
    await user.click(tab(/^Flagged/));
    expect(within(unit()).getAllByRole('button', { name: /^Open/ }).length).toBe(1);
    await user.click(screen.getByRole('button', { name: 'Mark “tea” as fine' }));
    // Someone looked at it, so it is not flagged any more.
    expect(await screen.findByText('Nothing is flagged.')).toBeTruthy();
    expect(tab(/^Fine/).textContent).toBe('Fine1');
    // The language is remembered for the next visit.
    expect(window.localStorage.getItem('lingualink.content.language')).toBe('ms');
  });

  it('checks missions here and edits them on their own page', async () => {
    const { user } = start({ hash: '#/content' });
    await user.selectOptions(await screen.findByLabelText('Language to check'), 'Korean');
    expect(screen.getByText(/^There is no word list for Korean/)).toBeTruthy();
    expect(screen.queryByRole('region', { name: 'Food and drink' })).toBeNull();
    await user.click(screen.getByRole('button', { name: /Guided missions/ }));
    expect(screen.getByText('주문 / jumun / order')).toBeTruthy();
    await user.click(screen.getByRole('button', { name: /^Open/ }));
    await user.click(await screen.findByRole('button', { name: 'Edit in Missions' }));
    expect(await screen.findByRole('dialog', { name: 'Edit mission' })).toBeTruthy();
  });

  it('opens a changed text from the recent admin activity', async () => {
    const api = fakeApi();
    const overview = await api.overview();
    api.overview.mockResolvedValue({
      ...overview,
      activity: [{
        id: 9, at: '2026-12-24T10:00:00Z', action: 'content_updated', admin: 'Nadia', target: null, targetId: null,
        reportId: null, details: { item: 'sentence:food:1', title: 'I drink water', before: { ms: 'saya minum' } },
      }],
    });
    const { user } = start({ api });
    const entry = (await screen.findByText('Course text changed')).closest('tr');
    expect(within(entry).getByText('I drink water')).toBeTruthy();
    await user.click(within(entry).getByRole('button', { name: 'View text →' }));
    const form = await screen.findByRole('dialog', { name: 'Sentence in Food and drink' });
    expect(within(form).getByLabelText('This is a question').checked).toBe(false);
  });

  it('names the migration to run', async () => {
    const outdated = vi.fn(async () => {
      throw new ApiError(503, 'database_outdated', 'The LinguaLink database needs an update.');
    });
    start({ api: fakeApi({ content: outdated }), hash: '#/content' });
    expect(await screen.findByText('supabase/migrations/0018_course_review.sql')).toBeTruthy();
  });
});

describe('Warnings', () => {
  it('shows how often a member was warned, and when they read it', async () => {
    const { user } = start({ hash: '#/users' });
    const row = (await screen.findByText('sofia@example.com')).closest('tr');
    expect(within(row).getByText('2')).toBeTruthy();
    await user.click(within(row).getByRole('button', { name: 'View' }));
    const dialog = await screen.findByRole('dialog', { name: 'Member details' });
    expect(await within(dialog).findByText('Warnings (2)')).toBeTruthy();
    const [newest, oldest] = ['Stop insulting your partners.', 'No links, please.'].map((text) =>
      within(within(dialog).getByText(text).closest('li')),
    );
    expect(newest.getByText('Not read yet')).toBeTruthy();
    expect(newest.getByText(/by Nadia/)).toBeTruthy();
    expect(newest.getByRole('button', { name: 'Report →' })).toBeTruthy();
    expect(oldest.getByText('Read 11 Dec 2026')).toBeTruthy();
    expect(oldest.queryByRole('button')).toBeNull();
  });

  it('warns from the profile, once, also after a lost answer', async () => {
    const api = fakeApi();
    api.warn.mockRejectedValueOnce(new ApiError(0, 'offline', "Can't reach the LinguaLink API."));
    const { user } = start({ api, hash: `#/users/${MEMBER.id}` });
    await user.click(await screen.findByRole('button', { name: 'Warn member' }));
    const dialog = screen.getByRole('dialog', { name: 'Warn member' });
    const reasons = within(within(dialog).getByLabelText('Reason')).getAllByRole('option');
    expect(reasons.map((o) => o.value)).not.toContain('underage');

    await user.click(within(dialog).getByRole('button', { name: 'Send warning' }));
    expect(within(dialog).getByRole('alert').textContent).toBe('Write what the member did.');
    expect(api.warn).not.toHaveBeenCalled();
    await user.selectOptions(within(dialog).getByLabelText('Reason'), 'spam');
    await user.type(within(dialog).getByLabelText(/^Message to the member/), ' No links, please. ');
    await user.click(within(dialog).getByRole('button', { name: 'Send warning' }));
    expect((await within(dialog).findByRole('alert')).textContent).toMatch(/Can't reach/);
    await user.click(within(dialog).getByRole('button', { name: 'Send warning' }));

    expect((await screen.findByRole('status')).textContent).toBe('Sofia has been warned.');
    const [first, second] = api.warn.mock.calls;
    expect(second).toEqual([
      MEMBER.id,
      { id: expect.stringMatching(/^[0-9a-f-]{36}$/), reason: 'spam', message: 'No links, please.' },
    ]);
    expect(first).toEqual(second);
    // Back on the member, read again.
    expect(await screen.findByRole('dialog', { name: 'Member details' })).toBeTruthy();
    expect(api.user).toHaveBeenCalledTimes(2);
  });

  it('warns the reported member from the report', async () => {
    const { api, user } = start({ hash: `#/reports/${REPORT.id}` });
    expect(await screen.findByText(/blocked by 1 · 1 warning · 0 past suspensions/)).toBeTruthy();
    await user.click(screen.getByRole('button', { name: 'Warn member' }));
    const dialog = screen.getByRole('dialog', { name: 'Warn member' });
    expect(within(dialog).getByLabelText('Reason').value).toBe('harassment');
    expect(within(dialog).getByText(/The report will be marked resolved/)).toBeTruthy();
    await user.type(within(dialog).getByLabelText(/^Message to the member/), 'Be kind.');
    await user.click(within(dialog).getByRole('button', { name: 'Send warning' }));
    expect(api.warn).toHaveBeenCalledWith(
      MEMBER.id, { id: expect.any(String), reason: 'harassment', message: 'Be kind.', reportId: REPORT.id },
    );
    expect((await screen.findByRole('status')).textContent).toBe('Sofia has been warned.');
  });

  it('does not offer it for admins and suspended members', async () => {
    const api = fakeApi({ user: vi.fn(async () => ({ ...MEMBER_DETAIL, status: 'suspended' })) });
    start({ api, hash: `#/users/${MEMBER.id}` });
    expect(await screen.findByRole('button', { name: 'Lift suspension' })).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Warn member' })).toBeNull();
  });

  it('names the migration to run, and the rest keeps working', async () => {
    const api = fakeApi({
      users: vi.fn(async () => ({ total: 1, page: 1, pageSize: 20, users: [{ ...MEMBER, warnings: null }] })),
      user: vi.fn(async () => ({ ...MEMBER_DETAIL, warnings: null })),
    });
    start({ api, hash: `#/users/${MEMBER.id}` });
    expect(await screen.findByText('supabase/migrations/0014_warnings.sql')).toBeTruthy();
    expect(screen.getByRole('button', { name: 'Suspend account' })).toBeTruthy();
    expect(screen.queryByRole('button', { name: 'Warn member' })).toBeNull();
  });
});

describe('Supabase', () => {
  afterEach(() => {
    vi.unstubAllGlobals();
    window.localStorage.clear();
  });

  it('signs in with the public key, remembers it, and signs out', async () => {
    const user = { id: 'admin-1', email: 'nadia@example.com' };
    const fetch = vi.fn(async () =>
      Response.json({ access_token: 'token-1', refresh_token: 'r-1', token_type: 'bearer', expires_in: 3600, user }),
    );
    vi.stubGlobal('fetch', fetch);
    const auth = supabaseAuth({ url: 'https://example.supabase.co/', key: 'sb_publishable_example' });
    const seen = [];
    const stop = auth.onChange((session) => seen.push(session?.user.id ?? null));
    expect(await auth.token()).toBeNull();

    await auth.signIn(user.email, 'right');
    const [address, { method, headers, body }] = fetch.mock.calls[0];
    expect(String(address)).toBe('https://example.supabase.co/auth/v1/token?grant_type=password');
    expect(method).toBe('POST');
    expect(new Headers(headers).get('apikey')).toBe('sb_publishable_example');
    expect(JSON.parse(body)).toMatchObject({ email: user.email, password: 'right' });
    expect(await auth.token()).toBe('token-1');
    // Under the name it always had, so nobody has to sign in again.
    expect(window.localStorage.getItem('lingualink-admin')).toContain('token-1');

    fetch.mockImplementation(async () => new Response(null, { status: 204 }));
    await auth.signOut();
    expect(await auth.token()).toBeNull();
    expect(seen.at(-1)).toBeNull();
    stop();
  });

  it('says what is missing when it is not set up', () => {
    expect(() => supabaseAuth({ url: '', key: '' })).toThrow('Supabase is not configured');
  });
});

describe('The built website', () => {
  it('knows when another page shows it in a frame', () => {
    expect(framed()).toBe(false);
    expect(framed({ self: {}, top: {} })).toBe(true);
  });

  it('may only talk to its own API and Supabase', () => {
    const rules = Object.fromEntries(
      contentPolicy({ supabaseUrl: 'https://project.supabase.co', apiUrl: 'https://api.example/api/v1' })
        .split('; ')
        .map((rule) => [rule.split(' ')[0], rule.split(' ').slice(1).join(' ')]),
    );
    expect(rules['connect-src']).toBe("'self' https://api.example https://project.supabase.co");
    expect(rules['img-src']).toBe("'self' data: https://project.supabase.co");
    expect(rules['script-src']).toBe("'self'");
    expect(rules['default-src']).toBe("'none'");
  });

  it('keeps to its own address when the API is there and Supabase is not set up', () => {
    expect(contentPolicy({ supabaseUrl: '', apiUrl: undefined })).toContain("connect-src 'self';");
    expect(contentPolicy({ supabaseUrl: '', apiUrl: '/api/v1' })).toContain("connect-src 'self';");
  });
});
