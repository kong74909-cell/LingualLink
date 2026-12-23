import { HttpError } from './errors.js';
import { LEARNING_LEVELS } from './validation.js';

/** Languages with practice lessons (supabase/migrations/0008_courses.sql). */
export const COURSE_LANGUAGES = ['en', 'zh', 'ms', 'ja'];

/** Every unit is two word lessons, a sentence lesson and a checkpoint. */
export const LESSONS_PER_UNIT = 4;

/** "<language>:<unit id>:<lesson 1-4>", for example "ja:food:2". */
export const LESSON_KEY = new RegExp(`^(${COURSE_LANGUAGES.join('|')}):([a-z][a-z0-9-]{1,30}):([1-${LESSONS_PER_UNIT}])$`);

/** "<language>:<unit id>", for example "ja:food". */
export const UNIT_KEY = new RegExp(`^(${COURSE_LANGUAGES.join('|')}):([a-z][a-z0-9-]{1,30})$`);

export const XP = { lesson: 10, checkpoint: 20, perfect: 5, again: 5, word: 1 };

/**
 * Whether a lesson may be taken. Levels below the member's own are open for
 * review and their own level starts open. Everything else opens when the
 * lesson before it is done, so the next level needs the whole level before it.
 */
export function lessonOpen(units, done, ownLevel, code, unitId, number) {
  const index = units.findIndex((u) => u.id === unitId);
  if (index < 0) return false;
  const rank = (level) => LEARNING_LEVELS.indexOf(level);
  const level = units[index].level;
  if (rank(level) < rank(ownLevel)) return true;
  if (level === ownLevel && number === 1 && units[index - 1]?.level !== level) return true;
  if (number > 1) return `${code}:${unitId}:${number - 1}` in done;
  return index === 0 || `${code}:${units[index - 1].id}:${LESSONS_PER_UNIT}` in done;
}

/** 3 stars without a mistake, 2 with one or two, otherwise 1. */
export const starsFor = (mistakes) => (mistakes === 0 ? 3 : mistakes <= 2 ? 2 : 1);

// How many finished lessons to recognise when the app sends them again. A
// phone that was offline can send many at once.
const ATTEMPTS_KEPT = 200;

/** Records a finished lesson in a member's learning file. */
export function finishLesson(book, { lesson, mistakes, attempt }, { units, ownLevel, day }) {
  // The app sends the same attempt again when it missed the first answer.
  // Older files have only the last one, in `attempt`.
  const attempts = book.attempts ?? (book.attempt ? [book.attempt] : []);
  if (attempts.includes(attempt)) return;
  const [, code, unitId, number] = LESSON_KEY.exec(lesson);
  const lessons = (book.lessons ??= {});
  if (!lessonOpen(units, lessons, ownLevel, code, unitId, Number(number))) {
    throw new HttpError(409, 'lesson_locked', 'Finish the lesson before this one first.');
  }
  const base = Number(number) === LESSONS_PER_UNIT ? XP.checkpoint : XP.lesson;
  const xp = lesson in lessons ? XP.again : base + (mistakes === 0 ? XP.perfect : 0);
  lessons[lesson] = Math.max(lessons[lesson] ?? 0, starsFor(mistakes));
  const today = earn(book, code, xp, day);
  today.lessons += 1;
  if (mistakes === 0) today.perfect += 1;
  book.attempts = [...attempts, attempt].slice(-ATTEMPTS_KEPT);
  delete book.attempt;
}

/**
 * Records words of a unit that were said correctly in pronunciation practice.
 * Each word counts once, so sending the same words again changes nothing.
 * `course` is the unit's words in that language as they are now.
 */
export function addSpoken(book, { unit, words }, { course, day }) {
  const before = new Set(book.spoken?.[unit]);
  const said = new Set([...before, ...words]);
  // Also forgets words that have since been changed in the course.
  const kept = course.filter((word) => said.has(word));
  const fresh = kept.filter((word) => !before.has(word)).length;
  (book.spoken ??= {})[unit] = kept;
  earn(book, unit.slice(0, 2), fresh * XP.word, day);
}

// Enough for the Statistics page to compare its longest range with the one before.
const STATS_DAYS = 200;

/**
 * What the admin Statistics page counts from a member's learning file: how
 * many lessons, per language and per day. Never words, notes or partners.
 */
export function learningStats(book) {
  const lessons = {};
  for (const key of Object.keys(book.lessons ?? {})) {
    const code = LESSON_KEY.exec(key)?.[1];
    if (code) lessons[code] = (lessons[code] ?? 0) + 1;
  }
  const days = Object.entries(book.study ?? {})
    .filter(([, day]) => day.lessons > 0)
    .map(([day, { lessons: n }]) => [day, n])
    .sort(([a], [b]) => (a < b ? -1 : 1));
  return { lessons, days: Object.fromEntries(days.slice(-STATS_DAYS)) };
}

/** Adds XP, and returns the totals of that day (the daily quests use them). */
function earn(book, code, xp, day) {
  book.xp ??= {};
  book.xp[code] = (book.xp[code] ?? 0) + xp;
  // A day with practice counts towards the streak.
  book.days ??= {};
  book.days[day] ??= 0;
  const today = ((book.study ??= {})[day] ??= { xp: 0, lessons: 0, perfect: 0 });
  today.xp += xp;
  return today;
}
