import { z } from 'zod';

import { LEARNING_LEVELS } from './validation.js';

/** Mission ids are made from the title once and never change (0005_missions.sql). */
export const MISSION_ID = /^[a-z0-9][a-z0-9-]{1,39}$/;

/** Every mission has three objectives, so progress stays comparable. */
export const OBJECTIVES = 3;

const line = (what, max) =>
  z
    .string()
    .trim()
    .min(3, `Each ${what} needs at least 3 characters.`)
    .max(max, `Keep each ${what} to ${max} characters.`);

const word = z.strictObject({
  term: z.string().trim().min(1, 'Every word needs the word itself.').max(60, 'Keep each word to 60 characters.'),
  reading: z.string().trim().max(60, 'Keep each reading to 60 characters.').default(''),
  meaning: z
    .string()
    .trim()
    .min(1, 'Every word needs a meaning.')
    .max(80, 'Keep each meaning to 80 characters.'),
});

const vocabulary = z
  .record(
    z.string().regex(/^[a-z]{2,3}$/, 'Use a language code such as ja.'),
    z.array(word).min(1, 'Remove a language with no words.').max(12, 'Add up to 12 words per language.'),
  )
  .default({})
  .superRefine((value, ctx) => {
    if (Object.keys(value).length > 30) {
      ctx.addIssue({ code: 'custom', message: 'Add words for up to 30 languages.' });
    }
    for (const [code, words] of Object.entries(value)) {
      const terms = words.map((w) => w.term.toLowerCase());
      if (new Set(terms).size !== terms.length) {
        ctx.addIssue({ code: 'custom', path: [code], message: `A word is listed twice for ${code}.` });
      }
    }
  });

const common = {
  title: z
    .string()
    .trim()
    .min(3, 'The title needs at least 3 characters.')
    .max(80, 'Keep the title to 80 characters.'),
  level: z.enum(LEARNING_LEVELS),
  minutes: z.int('Minutes must be a whole number.').min(1, 'Use at least 1 minute.').max(60, 'Keep it to 60 minutes or less.'),
  vocabulary,
};

/** What an admin may save. The database checks the same shape again. */
export const missionSchema = z.discriminatedUnion('kind', [
  z.strictObject({
    kind: z.literal('mission'),
    ...common,
    objectives: z.array(line('objective', 120)).length(OBJECTIVES, `A mission has exactly ${OBJECTIVES} objectives.`),
    questions: z
      .array(line('question', 160))
      .min(1, 'Add at least one suggested question.')
      .max(5, 'Add up to 5 suggested questions.'),
  }),
  z.strictObject({
    kind: z.literal('deck'),
    ...common,
    vocabulary: vocabulary.refine(
      (v) => Object.keys(v).length > 0,
      'A vocabulary deck needs words in at least one language.',
    ),
  }),
]);

export const missionStatusSchema = z.strictObject({ status: z.enum(['draft', 'published']) });
