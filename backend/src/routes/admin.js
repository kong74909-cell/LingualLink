import { Router } from 'express';
import { z } from 'zod';

import { announcementSchema } from '../announcements.js';
import { contentList, problemsWith, reviewSchema, rowOf, sentenceSchema, wordSchema } from '../content.js';
import { HttpError } from '../errors.js';
import { PAUSED_MESSAGE } from '../matching.js';
import { statistics } from '../statistics.js';
import { MISSION_ID, missionSchema, missionStatusSchema } from '../missions.js';
import { silentNotifier } from '../notifications.js';
import { parseBody } from '../validation.js';
import { REPORT_REASONS } from './safety.js';

export const PAGE_SIZE = 20;
export const SUSPENSION_DURATIONS = ['24h', '7d', '30d', 'permanent'];

const page = z.coerce.number().int().min(1).max(1000).default(1);

/** The columns a list can be sorted by. Without `sort` it keeps its usual order. */
const sortedBy = (...columns) => ({
  sort: z.enum(columns).optional(),
  dir: z.enum(['asc', 'desc']).optional(),
});

const usersQuery = z.object({
  q: z.string().trim().max(100).default(''),
  filter: z.enum(['all', 'active', 'suspended', 'admins']).default('all'),
  ...sortedBy('name', 'role', 'status', 'reports', 'warnings', 'joined'),
  page,
});

const reportsQuery = z.object({
  status: z.enum(['open', 'resolved', 'dismissed', 'all']).default('open'),
  priority: z.enum(['high', 'medium', 'low']).optional(),
  ...sortedBy('reason', 'priority', 'received', 'status'),
  page,
});

const suspensionsQuery = z.object({
  filter: z.enum(['all', 'temporary', 'permanent', 'ended']).default('all'),
  ...sortedBy('name', 'reason', 'duration', 'suspended', 'ends', 'status'),
  page,
});

const note = z.string().trim().max(1000, 'Keep the note to 1000 characters.').optional();

const suspendBody = z.strictObject({
  reason: z.enum(REPORT_REASONS),
  duration: z.enum(SUSPENSION_DURATIONS),
  note,
  reportId: z.uuid().optional(),
});

const liftBody = z.strictObject({ note });

// Someone who seems under 18 is suspended, not warned.
const WARNING_REASONS = REPORT_REASONS.filter((r) => r !== 'underage');

// The panel makes the id when the form opens, so a warning is sent once.
const warnBody = z.strictObject({
  id: z.uuid(),
  reason: z.enum(WARNING_REASONS),
  message: z
    .string()
    .trim()
    .min(1, 'Write what the member did.')
    .max(1000, 'Keep the message to 1000 characters.'),
  reportId: z.uuid().optional(),
});

const reportBody = z.strictObject({
  status: z.enum(['open', 'reviewing', 'resolved', 'dismissed']),
  note,
});

// The last 7 or 30 days, or 12 weeks. `offset` is minutes ahead of UTC.
const statisticsQuery = z.object({
  days: z.enum(['7', '30', '84']).default('30').transform(Number),
  offset: z.coerce.number().int().min(-720).max(840).default(0),
});

const appealsQuery = z.object({
  filter: z.enum(['pending', 'approved', 'rejected', 'all']).default('pending'),
  ...sortedBy('name', 'reason', 'duration', 'suspended', 'sent', 'earlier', 'status'),
  page,
});

const appealBody = z.strictObject({
  decision: z.enum(['approved', 'rejected']),
  reply: z.string().trim().max(1000, 'Keep the reply to 1000 characters.').optional(),
});

const announcementsQuery = z.object({ page });

// The message only counts while paused; empty means the standard one.
const matchingBody = z.strictObject({
  paused: z.boolean(),
  message: z.string().trim().max(300, 'Keep the message to 300 characters.').default(''),
});

// "food:3" is the third word (or sentence) of the unit "food".
const COURSE_ITEM = /^([a-z][a-z0-9-]{1,30}):(\d{1,2})$/;

const contentChanged = () =>
  new HttpError(409, 'content_changed', 'Someone else has just changed this. Load it again to see the new text.');

function pageOf(n) {
  return { limit: PAGE_SIZE, offset: (n - 1) * PAGE_SIZE };
}

function missionIdOf(req) {
  if (!MISSION_ID.test(req.params.id)) throw new HttpError(404, 'not_found', 'Nothing was found here.');
  return req.params.id;
}

const CLOSED = ['resolved', 'dismissed'];

function idOf(req) {
  const result = z.uuid().safeParse(req.params.id);
  if (!result.success) throw new HttpError(404, 'not_found', 'Nothing was found here.');
  return result.data;
}

/**
 * The admin panel's API. Every route needs a signed-in account whose profile
 * role is 'admin'. Admins see accounts, reports and call metadata only:
 * audio and video are never stored, and chat is encrypted until delivered
 * and then deleted, so there is nothing more to see.
 * Every change is written to the audit log by the database function that
 * makes it. Members are notified of decisions about them, and reporters
 * when their report is closed, without the outcome.
 */
export function adminRoutes(store, notify = silentNotifier) {
  const router = Router();

  /** The reporter, if this report is still open; read before it is closed. */
  async function openReporter(reportId) {
    const report = reportId ? await store.getReportParties(reportId) : null;
    return report && !CLOSED.includes(report.status) ? report.reporterId : null;
  }

  router.use(async (req, res, next) => {
    res.set('Cache-Control', 'private, no-store');
    const admin = await store.getAdmin(req.user.id);
    if (!admin) {
      throw new HttpError(403, 'not_admin', 'This account does not have admin access.');
    }
    req.admin = { ...admin, email: req.user.email };
    next();
  });

  router.get('/me', (req, res) => {
    res.json(req.admin);
  });

  router.get('/overview', async (_req, res) => {
    res.json(await store.adminOverview());
  });

  const count = statistics(store);
  router.get('/statistics', async (req, res) => {
    res.json(await count(parseBody(statisticsQuery, req.query)));
  });

  router.get('/users', async (req, res) => {
    const { q, page: n, ...rest } = parseBody(usersQuery, req.query);
    const result = await store.adminListUsers({ query: q, ...rest, ...pageOf(n) });
    res.json({ ...result, page: n, pageSize: PAGE_SIZE });
  });

  router.get('/users/:id', async (req, res) => {
    const user = await store.adminGetUser(idOf(req));
    if (!user) throw new HttpError(404, 'user_not_found', 'This account no longer exists.');
    res.json(user);
  });

  router.post('/users/:id/suspension', async (req, res) => {
    const userId = idOf(req);
    const input = parseBody(suspendBody, req.body);
    const reporter = await openReporter(input.reportId);
    const result = await store.adminSuspend({ adminId: req.admin.id, userId, ...input });
    notify.accountSuspended(userId);
    // Suspending from a report closes that report.
    if (reporter) notify.reportReviewed(reporter);
    res.status(201).json(result);
  });

  router.delete('/users/:id/suspension', async (req, res) => {
    const userId = idOf(req);
    const { note: text } = parseBody(liftBody, req.body);
    await store.adminLiftSuspension({ adminId: req.admin.id, userId, note: text });
    notify.accountRestored(userId);
    res.status(204).end();
  });

  router.post('/users/:id/warnings', async (req, res) => {
    const userId = idOf(req);
    const input = parseBody(warnBody, req.body);
    const reporter = await openReporter(input.reportId);
    const sent = await store.adminWarn({ adminId: req.admin.id, userId, ...input });
    if (sent) {
      notify.memberWarned(userId);
      // Warning from a report closes that report.
      if (reporter) notify.reportReviewed(reporter);
    }
    res.status(sent ? 201 : 200).json({ sent });
  });

  router.get('/reports', async (req, res) => {
    const { page: n, ...rest } = parseBody(reportsQuery, req.query);
    const result = await store.adminListReports({ ...rest, ...pageOf(n) });
    res.json({ ...result, page: n, pageSize: PAGE_SIZE });
  });

  router.get('/reports/:id', async (req, res) => {
    const report = await store.adminGetReport(idOf(req));
    if (!report) throw new HttpError(404, 'report_not_found', 'This report no longer exists.');
    res.json(report);
  });

  router.patch('/reports/:id', async (req, res) => {
    const reportId = idOf(req);
    const { status, note: text } = parseBody(reportBody, req.body);
    const reporter = CLOSED.includes(status) ? await openReporter(reportId) : null;
    await store.adminSetReportStatus({ adminId: req.admin.id, reportId, status, note: text });
    if (reporter) notify.reportReviewed(reporter);
    res.status(204).end();
  });

  router.get('/suspensions', async (req, res) => {
    const { page: n, ...rest } = parseBody(suspensionsQuery, req.query);
    const result = await store.adminListSanctions({ ...rest, ...pageOf(n) });
    res.json({ ...result, page: n, pageSize: PAGE_SIZE });
  });

  router.get('/appeals', async (req, res) => {
    const { page: n, ...rest } = parseBody(appealsQuery, req.query);
    const result = await store.adminListAppeals({ ...rest, ...pageOf(n) });
    res.json({ ...result, page: n, pageSize: PAGE_SIZE });
  });

  router.get('/appeals/:id', async (req, res) => {
    const appeal = await store.adminGetAppeal(idOf(req));
    if (!appeal) throw new HttpError(404, 'appeal_not_found', 'This appeal no longer exists.');
    res.json(appeal);
  });

  router.patch('/appeals/:id', async (req, res) => {
    const appealId = idOf(req);
    const { decision, reply } = parseBody(appealBody, req.body);
    const userId = await store.adminDecideAppeal({ adminId: req.admin.id, appealId, decision, reply });
    if (decision === 'approved') notify.accountRestored(userId);
    else notify.appealReviewed(userId);
    res.status(204).end();
  });

  // Announcements to every member. They are never edited, only withdrawn.
  router.get('/announcements', async (req, res) => {
    const { page: n } = parseBody(announcementsQuery, req.query);
    const result = await store.adminListAnnouncements(pageOf(n));
    res.json({ ...result, page: n, pageSize: PAGE_SIZE });
  });

  router.post('/announcements', async (req, res) => {
    const announcement = parseBody(announcementSchema, req.body);
    const sent = await store.adminSendAnnouncement({ adminId: req.admin.id, ...announcement });
    // Sent before, and only the answer got lost: nobody is told twice.
    if (sent) notify.announcementSent(announcement);
    res.status(sent ? 201 : 200).json({ sent });
  });

  router.post('/announcements/:id/withdrawal', async (req, res) => {
    await store.adminWithdrawAnnouncement({ adminId: req.admin.id, id: idOf(req) });
    res.status(204).end();
  });

  // Settings. Pausing stops searches, never a call.
  async function matchingSettings() {
    return { ...await store.adminMatching(), standardMessage: PAUSED_MESSAGE };
  }

  router.get('/settings/matching', async (_req, res) => {
    res.json(await matchingSettings());
  });

  router.put('/settings/matching', async (req, res) => {
    const input = parseBody(matchingBody, req.body);
    await store.adminSetMatching({ adminId: req.admin.id, ...input });
    res.json(await matchingSettings());
  });

  // Course content: checked per language, and words and sentences corrected.
  router.get('/content', async (_req, res) => {
    res.json(contentList(await store.adminContent()));
  });

  // A check counts for the version it names, so a text that changed at the
  // same moment is simply not checked.
  router.put('/content/reviews', async (req, res) => {
    const { language, status, note: text, items } = parseBody(reviewSchema, req.body);
    const now = new Map(contentList(await store.adminContent()).items.map((i) => [`${i.kind}:${i.id}`, i.texts[language]]));
    for (const { kind, id, version } of items) {
      if (now.get(`${kind}:${id}`)?.version !== version) throw contentChanged();
    }
    const review = await store.adminReviewContent({
      adminId: req.admin.id, language, items,
      status: status === 'none' ? null : status,
      note: status === 'change' ? text : '',
    });
    res.json({ review });
  });

  router.get('/content/:kind/:id/history', async (req, res) => {
    const { kind, id } = req.params;
    const valid = kind === 'mission' ? MISSION_ID : COURSE_ITEM;
    if (!['word', 'sentence', 'mission'].includes(kind) || !valid.test(id)) {
      throw new HttpError(404, 'not_found', 'Nothing was found here.');
    }
    res.json({ changes: await store.adminContentHistory({ kind, id }) });
  });

  // Learners see the change the next time the app loads the course.
  router.put('/content/:kind/:id', async (req, res) => {
    const { kind } = req.params;
    const [, unit, position] = COURSE_ITEM.exec(req.params.id) ?? [];
    if (!['word', 'sentence'].includes(kind) || !unit) {
      throw new HttpError(404, 'not_found', 'Nothing was found here.');
    }
    const input = parseBody(kind === 'word' ? wordSchema : sentenceSchema, req.body);
    const content = await store.adminContent();
    const seen = contentList(content).items.find((i) => i.kind === kind && i.id === req.params.id);
    if (!seen) throw new HttpError(404, 'content_not_found', 'This text no longer exists.');
    if (seen.version !== input.version) throw contentChanged();

    const before = content.units.find((u) => u.id === unit)[kind === 'word' ? 'words' : 'sentences'];
    const after = rowOf(input);
    const [problem] = problemsWith(kind, after, before, Number(position));
    if (problem) throw new HttpError(422, 'content_rule', problem);
    const changed = await store.adminSaveCourseText({
      adminId: req.admin.id, kind, unit, position: Number(position), before, after,
    });
    res.json({ changed });
  });

  // Missions and vocabulary decks. Learners only ever see published ones.
  router.get('/missions', async (_req, res) => {
    res.json(await store.adminListMissions());
  });

  router.get('/missions/:id', async (req, res) => {
    const mission = await store.adminGetMission(missionIdOf(req));
    if (!mission) throw new HttpError(404, 'mission_not_found', 'This mission no longer exists.');
    res.json(mission);
  });

  router.post('/missions', async (req, res) => {
    const mission = parseBody(missionSchema, req.body);
    const id = await store.adminSaveMission({ adminId: req.admin.id, id: null, mission });
    res.status(201).json({ id });
  });

  router.put('/missions/:id', async (req, res) => {
    const id = missionIdOf(req);
    const mission = parseBody(missionSchema, req.body);
    await store.adminSaveMission({ adminId: req.admin.id, id, mission });
    res.status(204).end();
  });

  router.patch('/missions/:id', async (req, res) => {
    const id = missionIdOf(req);
    const { status } = parseBody(missionStatusSchema, req.body);
    const before = status === 'published' ? await store.getMissionPublication(id) : null;
    await store.adminSetMissionStatus({ adminId: req.admin.id, id, status });
    // Announced once: unpublishing and publishing again stays quiet.
    if (before && !before.firstPublishedAt) {
      notify.missionPublished({ id, kind: before.kind, title: before.title });
    }
    res.status(204).end();
  });

  router.delete('/missions/:id', async (req, res) => {
    await store.adminDeleteMission({ adminId: req.admin.id, id: missionIdOf(req) });
    res.status(204).end();
  });

  return router;
}
