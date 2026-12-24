import { Router } from 'express';
import multer from 'multer';

import { z } from 'zod';

import { requirePassword } from '../accounts.js';
import { COURSE_LANGUAGES } from '../course.js';
import { HttpError } from '../errors.js';
import { perMember } from '../limits.js';
import { locationSchema, onboardingSchema, parseBody } from '../validation.js';

export const AVATAR_MAX_BYTES = 2 * 1024 * 1024;

const upload = multer({
  storage: multer.memoryStorage(),
  limits: { fileSize: AVATAR_MAX_BYTES, files: 1 },
}).single('avatar');

function receiveAvatar(req, res, next) {
  upload(req, res, (err) => {
    if (!err) return next();
    if (err instanceof multer.MulterError && err.code === 'LIMIT_FILE_SIZE') {
      return next(new HttpError(413, 'file_too_large', 'The photo must be 2 MB or smaller.'));
    }
    if (err instanceof multer.MulterError) {
      return next(new HttpError(400, 'bad_upload', 'Send one photo in the "avatar" field.'));
    }
    return next(err);
  });
}

/** Decides the type from the file's first bytes, not from what the client claims. */
export function imageType(buffer) {
  const png = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
  if (buffer.length >= 8 && png.every((byte, i) => buffer[i] === byte)) return 'png';
  if (buffer.length >= 3 && buffer[0] === 0xff && buffer[1] === 0xd8 && buffer[2] === 0xff) {
    return 'jpeg';
  }
  return null;
}

// A Firebase Cloud Messaging registration token.
const pushToken = z
  .string()
  .min(32)
  .max(4096)
  .regex(/^[A-Za-z0-9_:.-]+$/, 'This is not a notification token.');

const pushTokenBody = z.strictObject({
  token: pushToken,
  platform: z.enum(['android', 'ios']).default('android'),
});

const appealBody = z.strictObject({
  message: z
    .string()
    .trim()
    .min(1, 'Write why you are appealing.')
    .max(1000, 'Keep your appeal to 1000 characters.'),
});

export function userRoutes(store, deleteAccount) {
  const router = Router();

  // Suspended accounts can read their profile and suspension, and appeal it,
  // but change nothing.
  async function requireActive(req, _res, next) {
    const status = await store.getAccountStatus(req.user.id);
    if (status === 'deleted') {
      return next(new HttpError(401, 'account_deleted', 'This account no longer exists.'));
    }
    if (status === 'suspended') {
      return next(
        new HttpError(403, 'account_suspended', 'Your account is suspended.'),
      );
    }
    return next();
  }

  // Only languages with practice lessons can be chosen to learn. Members who
  // chose another one earlier may keep it.
  async function requirePractice(user, learning) {
    const ids = learning.map((l) => l.languageId);
    const practised = await store.listLanguageIds(COURSE_LANGUAGES);
    const others = ids.filter((id) => !practised.includes(id));
    if (!others.length) return;
    const { learning: before = [] } = await store.getProfile(user.id, user.email);
    if (others.every((id) => before.some((l) => l.languageId === id))) return;
    const message = 'Choose a language that has practice in Learn.';
    throw new HttpError(422, 'invalid_input', message, [{ field: 'learning', message }]);
  }

  router.get('/me', async (req, res) => {
    res.json(await store.getProfile(req.user.id, req.user.email));
  });

  // Not while suspended: a new account would be a way around the suspension.
  router.delete(
    '/me',
    perMember({ identifier: 'account-deletion', minutes: 60, limit: 10 }),
    requirePassword,
    requireActive,
    async (req, res) => {
      await deleteAccount(req.user.id);
      res.status(204).end();
    },
  );

  // Never says who reported the member or what the admins noted.
  router.get('/me/suspension', async (req, res) => {
    res.set('Cache-Control', 'private, no-store');
    res.json({ suspension: await store.getSuspension(req.user.id) });
  });

  router.post(
    '/me/suspension/appeal',
    perMember({ identifier: 'appeals', minutes: 60, limit: 10 }),
    async (req, res) => {
      const { message } = parseBody(appealBody, req.body);
      res.status(201).json({ suspension: await store.appealSuspension(req.user.id, message) });
    },
  );

  // Warnings from the admins that the member has not confirmed yet. Like a
  // suspension, they never say who wrote them or who reported the member.
  router.get('/me/warnings', async (req, res) => {
    res.set('Cache-Control', 'private, no-store');
    res.json({ warnings: await store.listWarnings(req.user.id) });
  });

  // "I understand".
  router.post('/me/warnings/:id/acknowledgement', async (req, res) => {
    const id = z.uuid().safeParse(req.params.id);
    if (!id.success) throw new HttpError(404, 'not_found', 'Nothing was found here.');
    await store.acknowledgeWarning(req.user.id, id.data);
    res.status(204).end();
  });

  router.put('/me/onboarding', requireActive, async (req, res) => {
    const input = parseBody(onboardingSchema, req.body);
    await requirePractice(req.user, input.learning);
    await store.saveOnboarding(req.user.id, input);
    res.json(await store.getProfile(req.user.id, req.user.email));
  });

  router.post('/me/avatar', requireActive, receiveAvatar, async (req, res) => {
    if (!req.file) {
      throw new HttpError(400, 'bad_upload', 'Send one photo in the "avatar" field.');
    }
    const type = imageType(req.file.buffer);
    if (!type) {
      throw new HttpError(415, 'unsupported_image', 'Use a JPEG or PNG photo.');
    }
    const avatarUrl = await store.setAvatar(req.user.id, req.file.buffer, type);
    res.status(201).json({ avatarUrl });
  });

  // The city a member shows to partners. Only ever sent when they press the
  // button in Profile, and rounded to about 11 km.
  router.put('/me/location', requireActive, async (req, res) => {
    const location = parseBody(locationSchema, req.body);
    res.set('Cache-Control', 'private, no-store');
    res.json({ location: await store.saveLocation(req.user.id, location) });
  });

  // Suspended members may take it back too.
  router.delete('/me/location', async (req, res) => {
    await store.removeLocation(req.user.id);
    res.status(204).end();
  });

  // The phone the app runs on, for push notifications. Suspended accounts may
  // register too: they are told when the suspension is lifted.
  router.put('/me/push-token', async (req, res) => {
    const { token, platform } = parseBody(pushTokenBody, req.body);
    await store.registerPushToken(req.user.id, token, platform);
    res.status(204).end();
  });

  router.delete('/me/push-token', async (req, res) => {
    const { token } = parseBody(z.strictObject({ token: pushToken }), req.body);
    await store.removePushToken(req.user.id, token);
    res.status(204).end();
  });

  router.delete('/me/avatar', requireActive, async (req, res) => {
    await store.removeAvatar(req.user.id);
    res.status(204).end();
  });

  return router;
}
