import { Router } from 'express';

/** What the admins told every member, newest first. */
export function announcementRoutes(store) {
  const router = Router();
  router.get('/', async (_req, res) => {
    res.set('Cache-Control', 'private, no-store');
    res.json({ announcements: await store.listAnnouncements() });
  });
  return router;
}
