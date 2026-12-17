import { act, render, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { describe, expect, it, vi } from 'vitest';

import { App } from '../App.jsx';
import { ApiError } from '../lib/api.js';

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

function fakeApi(overrides = {}) {
  return {
    me: vi.fn(async () => ({ id: 'admin-1', displayName: 'Nadia', avatarUrl: null, email: 'nadia@example.com' })),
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
    user: vi.fn(),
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
