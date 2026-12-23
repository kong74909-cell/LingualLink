import { z } from 'zod';

import { HttpError } from './errors.js';

/** Whole years between a YYYY-MM-DD birth date and today (UTC). */
export function ageOn(isoDate, today = new Date()) {
  const [y, m, d] = isoDate.split('-').map(Number);
  let age = today.getUTCFullYear() - y;
  const month = today.getUTCMonth() + 1;
  if (month < m || (month === m && today.getUTCDate() < d)) age -= 1;
  return age;
}

function isRealDate(isoDate) {
  const [y, m, d] = isoDate.split('-').map(Number);
  const date = new Date(Date.UTC(y, m - 1, d));
  return date.getUTCFullYear() === y && date.getUTCMonth() === m - 1 && date.getUTCDate() === d;
}

const id = z.number().int().positive();

export const SPEAKING_LEVELS = ['native', 'fluent'];
export const LEARNING_LEVELS = ['beginner', 'intermediate', 'advanced'];
export const EXCHANGE_TYPES = ['one_way', 'mutual', 'fellow', 'any'];

const birthDate = z
  .string()
  .regex(/^\d{4}-\d{2}-\d{2}$/, 'Use the format YYYY-MM-DD.')
  .refine(isRealDate, 'This is not a real date.')
  .refine((d) => ageOn(d) >= 18, 'You must be 18 or older to use LinguaLink.')
  .refine((d) => ageOn(d) <= 120, 'Check the date of birth.');

function hasDuplicates(values) {
  return new Set(values).size !== values.length;
}

export const nicknameSchema = z.string().trim().max(24).regex(/[\p{L}\p{N}\p{S}]/u, 'Enter a nickname.');

// A name on a map, such as "Kuala Lumpur" or "St. John's". No digits and no web
// addresses: strangers see it.
const placeName = z.string().trim().min(2).max(60)
  .regex(/^\p{L}[\p{L}\p{M} .,'’()/-]*$/u, 'This is not the name of a place.')
  .refine((name) => !/\.\p{L}{2}/u.test(name) && !name.includes('//'), 'This is not the name of a place.');

// One decimal is about 11 km. The database cannot hold more either.
const degrees = (limit) => z.number().min(-limit).max(limit).transform((n) => Math.round(n * 10) / 10);

export const locationSchema = z.strictObject({
  // An unusual name is left out, so the country still shows.
  city: placeName.nullish().transform((name) => name ?? null).catch(null),
  country: placeName,
  lat: degrees(90),
  lon: degrees(180),
});

export const onboardingSchema = z
  .object({
    nickname: nicknameSchema,
    displayName: z
      .string()
      .trim()
      .min(2, 'Your name needs at least 2 characters.')
      .max(40, 'Keep your name to 40 characters.'),
    dateOfBirth: birthDate,
    country: z.string().trim().min(2, 'Choose your country.').max(60),
    bio: z.string().trim().max(160, 'Keep your bio to 160 characters.').default(''),
    speaks: z
      .array(z.object({ languageId: id, level: z.enum(SPEAKING_LEVELS) }))
      .min(1, 'Add at least one language you speak.')
      .max(5, 'Add up to 5 languages you speak.'),
    learning: z
      .array(z.object({ languageId: id, level: z.enum(LEARNING_LEVELS) }))
      .min(1, 'Choose a language to learn.')
      .max(3, 'Choose up to 3 languages to learn.'),
    goals: z
      .array(z.string().min(1).max(40))
      .min(1, 'Choose at least one goal.')
      .max(6),
    weeklyGoalMinutes: z.number().int().min(15).max(600),
    exchangeType: z.enum(EXCHANGE_TYPES),
    interestIds: z
      .array(id)
      .min(3, 'Choose at least 3 interests.')
      .max(10, 'Choose up to 10 interests.'),
  })
  .superRefine((v, ctx) => {
    const spoken = v.speaks.map((s) => s.languageId);
    const learning = v.learning.map((l) => l.languageId);
    if (hasDuplicates(spoken)) {
      ctx.addIssue({ code: 'custom', path: ['speaks'], message: 'A language is listed twice.' });
    }
    if (hasDuplicates(learning)) {
      ctx.addIssue({ code: 'custom', path: ['learning'], message: 'A language is listed twice.' });
    }
    if (learning.some((l) => spoken.includes(l))) {
      ctx.addIssue({
        code: 'custom',
        path: ['learning'],
        message: 'A language cannot be both spoken and learned.',
      });
    }
    if (hasDuplicates(v.goals) || hasDuplicates(v.interestIds)) {
      ctx.addIssue({ code: 'custom', path: ['interestIds'], message: 'Remove duplicates.' });
    }
  });

/** Parses a body or throws 422 with one message per field. */
export function parseBody(schema, body) {
  const result = schema.safeParse(body ?? {});
  if (result.success) return result.data;
  const details = result.error.issues.map((issue) => ({
    field: issue.path.join('.'),
    message: issue.message,
  }));
  throw new HttpError(422, 'invalid_input', details[0].message, details);
}
