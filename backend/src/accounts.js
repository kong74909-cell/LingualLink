import { HttpError } from './errors.js';

// Long enough for a slow connection, short enough that a phone left unlocked
// on a table cannot be used to delete someone's account.
const PASSWORD_MS = 10 * 60 * 1000;

/** Refuses a member who has not entered their password just now. */
export function requirePassword(req, _res, next) {
  const at = req.user.passwordAt;
  if (at && Date.now() - at <= PASSWORD_MS) return next();
  // Not a 401: a new access token would not help, only the password does.
  throw new HttpError(403, 'password_needed', 'Enter your password again to delete your account.');
}

/**
 * Deletes a member for good. The sign-in goes last, so if anything before it
 * fails they can log in and try again: every step may run twice.
 */
export function accountDeletion({ store, progress, friends, matching }) {
  return async function deleteAccount(userId) {
    const ticket = await store.startDeletion(userId);
    if (ticket) await matching.leave(userId, ticket);
    await friends.leave(userId);
    let deleted = false;
    try {
      // Nobody else writes their files meanwhile, for example to add the call
      // that ended above.
      await progress.hold(userId, async () => {
        await store.removeFiles(userId);
        await store.deleteUser(userId);
        deleted = true;
      });
    } catch (error) {
      // Only giving the files back failed, and nobody needs them any more.
      if (!deleted) throw error;
    }
  };
}
