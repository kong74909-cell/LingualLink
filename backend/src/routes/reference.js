import { Router } from 'express';

/** Languages, levels, interests and goals for the onboarding and profile forms. */
export function referenceRoutes(store) {
  const router = Router();
  router.get('/', async (_req, res) => {
    res.set('Cache-Control', 'public, max-age=300');
    res.json(await store.getReference());
  });
  return router;
}
