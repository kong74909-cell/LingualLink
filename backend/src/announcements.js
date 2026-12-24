import { z } from 'zod';

/**
 * An announcement from the admin panel, in English. The panel makes the id
 * when the form opens, so sending the same form again cannot send it twice.
 */
export const announcementSchema = z.strictObject({
  id: z.uuid(),
  title: z.string().trim().min(1, 'Write a title.').max(80, 'Keep the title to 80 characters.'),
  body: z.string().trim().min(1, 'Write the announcement.').max(1000, 'Keep the announcement to 1000 characters.'),
});
