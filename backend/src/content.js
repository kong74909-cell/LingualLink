import { createHash } from 'node:crypto';
import { z } from 'zod';

import { CHECKED_LANGUAGES, flagsIn } from './content-words.js';
import { COURSE_LANGUAGES } from './course.js';

/** Languages written with a reading beside them: pinyin and romaji. */
export const READINGS = ['zh', 'ja'];
const NAMES = { en: 'English', zh: 'Mandarin', ms: 'Malay', ja: 'Japanese' };

/** Changes with the text, so a check counts for exactly what was checked. */
const versionOf = (value) => createHash('sha256').update(JSON.stringify(value)).digest('hex').slice(0, 16);

// What an admin may save ---------------------------------------------------------

/** One line, with single spaces, and é always written as one character. */
const line = (what, min, max) =>
  z.string().transform((s) => s.normalize('NFC').replace(/\s+/g, ' ').trim())
    .pipe(z.string()
      .min(1, `${what} is missing.`)
      .min(min, `${what} is too short.`)
      .max(max, `${what} can have up to ${max} characters.`));

const texts = (what, min, max) => Object.fromEntries(COURSE_LANGUAGES.flatMap((code) => [
  [code, line(`The ${NAMES[code]} ${what}`, min, max)],
  ...(READINGS.includes(code)
    ? [[`${code}_reading`, line(`The ${NAMES[code]} reading`, min, max)]]
    : []),
]));

// Which version the admin was looking at.
const version = z.string().regex(/^[0-9a-f]{16}$/);

export const wordSchema = z.strictObject({
  version,
  emoji: z.string().trim().max(12, 'Use one emoji.').default(''),
  ...texts('word', 1, 60),
});

export const sentenceSchema = z.strictObject({
  version,
  question: z.boolean(),
  ...texts('sentence', 3, 300),
});

export const reviewSchema = z.strictObject({
  language: z.string().regex(/^[a-z]{2,3}$/),
  status: z.enum(['ok', 'change', 'none']),
  note: z.string().trim().max(500, 'Keep the note to 500 characters.').default(''),
  items: z.array(z.strictObject({
    kind: z.enum(['word', 'sentence', 'mission']),
    id: z.string().min(1).max(60),
    version,
  })).min(1).max(100),
}).refine((r) => r.status !== 'change' || r.note, { path: ['note'], message: 'Say what needs to change.' });

// The rules in "Course content" in README.md --------------------------------------

/** What is wrong with the words of a unit, as sentences for the admin. */
export function wordProblems(words) {
  const problems = [];
  for (const code of COURSE_LANGUAGES) {
    // Two words that look or sound the same would give a question two right answers.
    for (const column of READINGS.includes(code) ? [code, `${code}_reading`] : [code]) {
      const seen = new Set();
      for (const word of words) {
        const text = word[column].toLowerCase();
        if (seen.has(text)) {
          problems.push(`“${word[column]}” is in this unit twice (${NAMES[code]}). A question would have two right answers.`);
        }
        seen.add(text);
      }
    }
    for (const word of words) {
      if (word[code].includes('/')) {
        problems.push(`Write one ${NAMES[code]} word, without “/”: learners say and type exactly this word.`);
      }
    }
  }
  // Mandarin and Japanese may share a word: the app then asks for its reading.
  const plain = COURSE_LANGUAGES.filter((code) => !READINGS.includes(code));
  for (const word of words) {
    const same = plain.filter((code) => word[code].toLowerCase() === word[plain[0]].toLowerCase());
    if (same.length > 1) {
      problems.push(`“${word[plain[0]]}” is the same in ${same.map((c) => NAMES[c]).join(' and ')}, so the question would show its answer.`);
    }
  }
  return problems;
}

const tilesOf = (order) => order.split(' ').map((tile) => tile.replace(/[,，、]/g, ''));

/** What is wrong with a sentence, as sentences for the admin. */
export function sentenceProblems(sentence) {
  const problems = [];
  for (const code of COURSE_LANGUAGES) {
    const where = `The ${NAMES[code]} sentence`;
    const [first, ...others] = sentence[code].split(' / ').map(tilesOf);
    if (first.length < 3) problems.push(`${where} needs at least 3 parts, with a space between them.`);
    if ([first, ...others].some((order) => order.some((tile) => !tile || tile === '/'))) {
      problems.push(`${where} has an empty part. Check the commas and the “ / ” between orders.`);
    }
    if (/[.?!。？！]/.test(sentence[code])) {
      problems.push(`${where} must not have a full stop or question mark. The app adds it.`);
    }
    if (READINGS.includes(code)) {
      const readings = sentence[`${code}_reading`].split(' ').length;
      if (readings !== first.length) {
        problems.push(`${where} has ${first.length} parts but ${readings} readings. Give one reading per part.`);
      }
    }
    // Another order may leave a part out, but never needs one that is missing.
    for (const other of others) {
      const bank = [...first];
      for (const tile of other) {
        const at = bank.indexOf(tile);
        if (at < 0) problems.push(`${where} uses “${tile}” only in the second order. Every order uses the parts of the first.`);
        else bank.splice(at, 1);
      }
    }
  }
  return problems;
}

/** The row to save, without the version that came with it. */
export const rowOf = ({ version: _, ...row }) => row;

/** The rules for `row` in place of the item at `position` of its unit. */
export function problemsWith(kind, row, unitRows, position) {
  if (kind === 'sentence') return sentenceProblems(row);
  const before = new Set(wordProblems(unitRows));
  const after = wordProblems(unitRows.map((w) => (w.position === position ? row : w)));
  // Something else in the unit that is already wrong must not stop a correction.
  return after.filter((problem) => !before.has(problem));
}

// What the panel shows --------------------------------------------------------------

/**
 * Everything learners can read, one entry per word, sentence, mission or deck,
 * with its text, flags and check in each language. `content` is what the
 * database function admin_content() returns.
 */
export function contentList({ languages, units, missions, reviews }) {
  const checks = new Map(reviews.map((r) => [`${r.kind}:${r.id}:${r.language}`, r]));

  /** `value` is all an admin judges in that language; `text` is searched for flags. */
  function language(kind, id, code, value, text) {
    const entry = { ...value, version: versionOf(value), flags: flagsIn(code, text) };
    const check = checks.get(`${kind}:${id}:${code}`);
    if (check) {
      const { status, note, by, at } = check;
      entry.review = { status, note, by, at };
      entry.outdated = check.version !== entry.version;
    }
    return entry;
  }

  const items = [];
  for (const { words, sentences, ...unit } of units) {
    const add = (kind, { position, ...row }) => {
      const id = `${unit.id}:${position}`;
      items.push({
        kind, id, unit: unit.id, level: unit.level, version: versionOf(row),
        ...(kind === 'word' ? { emoji: row.emoji } : { question: row.question }),
        texts: Object.fromEntries(COURSE_LANGUAGES.map((code) => [code, language(kind, id, code, {
          text: row[code],
          ...(READINGS.includes(code) ? { reading: row[`${code}_reading`] } : {}),
          // The picture is judged with the English word.
          ...(code === 'en' && row.emoji ? { emoji: row.emoji } : {}),
          ...(kind === 'sentence' ? { question: row.question } : {}),
        }, row[code])])),
      });
    };
    for (const word of words) add('word', word);
    for (const sentence of sentences) add('sentence', sentence);
  }

  for (const m of missions) {
    // The mission itself is written in English; every language has its words.
    const codes = [...new Set(['en', ...Object.keys(m.vocabulary)])];
    items.push({
      kind: 'mission', id: m.id, deck: m.kind === 'deck', title: m.title, level: m.level, status: m.status,
      texts: Object.fromEntries(codes.map((code) => {
        const words = m.vocabulary[code] ?? [];
        const own = code === 'en' ? { title: m.title, objectives: m.objectives, questions: m.questions } : {};
        const english = code === 'en' ? [m.title, ...m.objectives, ...m.questions] : [];
        const value = { ...own, words };
        const entry = language('mission', m.id, code, value, [...english, ...words.map((w) => w.term)].join('\n'));
        // The meanings of every language are in English.
        const known = new Set(entry.flags.map((f) => f.word.toLowerCase()));
        entry.flags.push(...flagsIn('en', words.map((w) => w.meaning).join('\n'))
          .filter((f) => !known.has(f.word.toLowerCase())));
        return [code, entry];
      })),
    });
  }

  const used = new Set(items.flatMap((item) => Object.keys(item.texts)));
  const named = new Map(languages.map((l) => [l.code, l.name]));
  return {
    // The languages of the course first, then those only missions use.
    languages: [...COURSE_LANGUAGES, ...languages.map((l) => l.code), ...used]
      .filter((code, i, all) => used.has(code) && all.indexOf(code) === i)
      .map((code) => ({
        code,
        name: named.get(code) ?? NAMES[code] ?? code.toUpperCase(),
        wordList: CHECKED_LANGUAGES.includes(code),
      })),
    units: units.map(({ id, level, title, emoji }) => ({ id, level, title, emoji })),
    items,
  };
}
