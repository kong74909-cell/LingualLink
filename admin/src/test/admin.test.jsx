import { render, screen, waitFor, within } from '@testing-library/react';
import userEvent from '@testing-library/user-event';
import { expect, test, vi } from 'vitest';

import { App } from '../App.jsx';

function openPanel(hash, id = 'admin1', extra = {}) {
  window.history.replaceState(null, '', hash);
  const auth = { session: async () => ({ user: { id } }), onChange: () => () => {} };
  const api = {
    me: async () => ({ id, displayName: 'Taylor', email: 'admin@example.org' }),
    reports: async () => ({ counts: { open: 2 } }),
    appeals: async () => ({ counts: { pending: 3 } }),
    matching: async () => ({ paused: false, calls: 0, searching: 1 }),
    setMatching: vi.fn(),
    users: vi.fn(async () => ({ users: [], page: 1, total: 0, pageSize: 20 })),
    ...extra,
  };
  const view = render(<App auth={auth} makeApi={() => api} />);
  return { ...view, api, user: userEvent.setup() };
}

test('old suspension bookmarks open Manage Users with the right filter', async () => {
  const { api } = openPanel('#/suspensions?filter=temporary');
  await screen.findByText('No members here.');
  expect(screen.queryByRole('link', { name: 'Suspensions' })).toBeNull();
  expect(window.location.hash).toBe('#/users?filter=suspended');
  expect(screen.getByRole('button', { name: 'Suspended' }).getAttribute('aria-pressed')).toBe('true');
  expect(api.users).toHaveBeenCalledWith(expect.objectContaining({ filter: 'suspended' }));
});

function openMembers() {
  const member = {
    id: 'sam', displayName: 'Sam', email: 'sam@example.org', role: 'learner', status: 'active',
    learning: ['Malay'], joinedAt: '2026-01-01', warnings: 0, openReports: 0,
  };
  const users = [
    member,
    { ...member, id: 'lee', displayName: 'Lee', status: 'suspended' },
    { ...member, id: 'pat', displayName: 'Pat', role: 'admin' },
  ];
  return openPanel('#/users', 'admin1', {
    users: async () => ({ users, page: 1, pageSize: 20, total: users.length }),
    warn: vi.fn().mockResolvedValue({}),
    suspend: vi.fn().mockResolvedValue({ endsAt: '2027-01-09' }),
  });
}

test('only active learners have the moderation triangle and warnings require a message', async () => {
  const { user, api } = openMembers();
  const trigger = await screen.findByRole('button', { name: 'Moderation actions for Sam' });
  expect(screen.getAllByRole('button', { name: /Moderation actions for/ })).toHaveLength(1);
  expect(screen.getByRole('button', { name: 'Lift' })).toBeTruthy();
  expect(screen.queryByRole('button', { name: 'Suspend' })).toBeNull();
  await user.click(trigger);
  const choices = within(screen.getByRole('dialog', { name: 'Moderation actions' }));
  expect(choices.getByText('Sam')).toBeTruthy();
  await user.click(choices.getByRole('button', { name: 'Issue warning' }));
  expect(window.location.hash).toBe('#/users');
  await user.click(screen.getByRole('button', { name: 'Send warning' }));
  expect(api.warn).not.toHaveBeenCalled();
  await user.type(screen.getByRole('textbox', { name: /Message to the member/ }), 'Please follow the rules.');
  await user.click(screen.getByRole('button', { name: 'Send warning' }));
  await screen.findByText('Sam has been warned.');
  expect(api.warn).toHaveBeenCalledExactlyOnceWith('sam', expect.objectContaining({ message: 'Please follow the rules.' }));
  expect(api.suspend).not.toHaveBeenCalled();
});

test('the triangle opens the existing suspension form and respects cancel and confirmation', async () => {
  const { user, api } = openMembers();
  const trigger = await screen.findByRole('button', { name: 'Moderation actions for Sam' });
  await user.click(trigger);
  await user.keyboard('{Escape}');
  expect(document.activeElement).toBe(trigger);
  await user.keyboard('{Enter}');
  await user.click(screen.getByRole('button', { name: 'Suspend account' }));
  await user.click(screen.getByRole('button', { name: 'Cancel' }));
  expect(api.suspend).not.toHaveBeenCalled();
  await user.click(trigger);
  await user.click(screen.getByRole('button', { name: 'Suspend account' }));
  await user.click(screen.getByRole('button', { name: 'Confirm suspension' }));
  expect(api.suspend).toHaveBeenCalledExactlyOnceWith('sam', expect.objectContaining({ duration: '7d' }));
  expect(api.warn).not.toHaveBeenCalled();
});

test('personal preferences apply immediately, survive reload and stay separate per admin', async () => {
  const { api, user, unmount, container } = openPanel('#/settings');
  await screen.findByText('admin@example.org');
  await screen.findByLabelText('2 open');
  await user.click(screen.getByRole('switch', { name: 'Open reports' }));
  expect(screen.queryByLabelText('2 open')).toBeNull();
  expect(screen.getByLabelText('3 pending')).toBeTruthy();
  await user.type(screen.getByLabelText('Sidebar name'), 'Tay');
  await user.click(screen.getByRole('button', { name: 'Large' }));
  await user.selectOptions(screen.getByLabelText('Font'), 'system');
  expect(container.querySelector('.shell').dataset.size).toBe('large');
  expect(container.querySelector('.shell').dataset.font).toBe('system');
  expect(screen.getByText('Tay')).toBeTruthy();
  expect(api.setMatching).not.toHaveBeenCalled();
  unmount();
  const next = openPanel('#/settings');
  expect((await screen.findByLabelText('Sidebar name')).value).toBe('Tay');
  expect(screen.getByRole('switch', { name: 'Open reports' }).checked).toBe(false);
  await next.user.click(screen.getByText('Partner matching'));
  await next.user.click(screen.getByRole('button', { name: 'Pause matching' }));
  expect(await screen.findByText('Pause matching?')).toBeTruthy();
  expect(next.api.setMatching).not.toHaveBeenCalled();
  next.unmount();
  openPanel('#/settings', 'admin2');
  expect((await screen.findByLabelText('Sidebar name')).value).toBe('');
  expect(screen.getByRole('switch', { name: 'Open reports' }).checked).toBe(true);
});

test('course words save directly, including previously reviewed translations', async () => {
  const item = {
    id: 'greetings:1', kind: 'word', unit: 'greetings', level: 'beginner', version: 'v1', emoji: '👋',
    texts: {
      en: { text: 'Hello', review: { status: 'change', note: 'Old review' } },
      ms: { text: 'Helo' },
      zh: { text: '你好', reading: 'nǐ hǎo' },
      ja: { text: 'こんにちは', reading: 'konnichiwa' },
    },
  };
  const { user, api } = openPanel('#/content', 'admin1', {
    content: async () => ({
      languages: [{ code: 'en', name: 'English' }, { code: 'ms', name: 'Malay' }],
      units: [{ id: 'greetings', title: 'Greetings' }],
      items: [item],
    }),
    contentHistory: async () => ({ changes: [] }),
    saveContent: vi.fn(async (_, __, body) => { item.texts.en.text = body.en; }),
  });
  await user.type(await screen.findByLabelText('Search the content'), 'Helo');
  expect(screen.queryByText(/approve|request edits|undo|review/i)).toBeNull();
  await user.click(screen.getByRole('button', { name: /Edit .*Hello/ }));
  expect(screen.queryByText('Old review')).toBeNull();
  const field = await screen.findByRole('textbox', { name: 'English' });
  await user.clear(field);
  await user.type(field, 'Hi');
  await user.click(screen.getByRole('button', { name: 'Save changes' }));
  await screen.findByRole('button', { name: /Edit .*Hi/ });
  expect(api.saveContent).toHaveBeenCalledTimes(1);
  expect(api.saveContent).toHaveBeenCalledWith('word', 'greetings:1', {
    version: 'v1', emoji: '👋', en: 'Hi', ms: 'Helo', zh: '你好', zh_reading: 'nǐ hǎo',
    ja: 'こんにちは', ja_reading: 'konnichiwa',
  });
  expect(window.location.hash).toBe('#/content');
});

test('a deck opens in its editor directly and saves without leaving Course Content', async () => {
  const { user, api } = openPanel('#/content', 'admin1', {
    content: async () => ({
      languages: [{ code: 'en', name: 'English' }],
      items: [{ kind: 'mission', id: 'a1', deck: true, title: 'Fruit', texts: { en: { title: 'Fruit', words: [] } } }],
    }),
    mission: async () => ({
      id: 'a1', kind: 'deck', title: 'Fruit', status: 'published', updatedAt: '2026-12-22T12:00:00Z',
      vocabulary: { en: [{ term: 'Apple', meaning: 'Apple' }] },
    }),
    contentHistory: async () => ({ changes: [] }),
    saveMission: vi.fn(),
  });
  await user.click(await screen.findByRole('button', { name: /Edit .*Fruit/ }));
  await user.type(await screen.findByLabelText('Title'), ' names');
  expect(screen.queryByRole('button', { name: 'Unpublish' })).toBeNull();
  await user.click(screen.getByRole('button', { name: 'Save changes' }));
  await waitFor(() => expect(window.location.hash).toBe('#/content'));
  expect(api.saveMission).toHaveBeenCalledWith('a1', expect.objectContaining({ title: 'Fruit names' }));
});
