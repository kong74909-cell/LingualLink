import { Router } from 'express';
import multer from 'multer';

import { HttpError } from '../errors.js';
import { onboardingSchema, parseBody } from '../validation.js';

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

export function userRoutes(store) {
  const router = Router();

  // Suspended accounts can read their profile (to see why) but change nothing.
  async function requireActive(req, _res, next) {
    const status = await store.getAccountStatus(req.user.id);
    if (status === 'suspended') {
      return next(
        new HttpError(403, 'account_suspended', 'Your account is suspended. Contact support.'),
      );
    }
    return next();
  }

  router.get('/me', async (req, res) => {
    res.json(await store.getProfile(req.user.id, req.user.email));
  });

  router.put('/me/onboarding', requireActive, async (req, res) => {
    const input = parseBody(onboardingSchema, req.body);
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

  router.delete('/me/avatar', requireActive, async (req, res) => {
    await store.removeAvatar(req.user.id);
    res.status(204).end();
  });

  return router;
}
