import { HttpError } from './errors.js';
import { LEARNING_LEVELS } from './validation.js';

/** Languages with practice lessons (supabase/migrations/0008_courses.sql). */
export const COURSE_LANGUAGES = ['en', 'zh', 'ms', 'ja'];

/** Every unit is two word lessons, a sentence lesson and a checkpoint. */
export const LESSONS_PER_UNIT = 4;

/** "<language>:<unit id>:<lesson 1-4>", for example "ja:food:2". */
export const LESSON_KEY = new RegExp(`^(${COURSE_LANGUAGES.join('|')}):([a-z][a-z0-9-]{1,30}):([1-${LESSONS_PER_UNIT}])$`);

export const XP = { lesson: 10, checkpoint: 20, perfect: 5, again: 5 };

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

/** Records a finished lesson in a member's learning file. */
export function finishLesson(book, { lesson, mistakes, attempt }, { units, ownLevel, day }) {
  // The app sends the same attempt again when it missed the first answer.
  if (book.attempt === attempt) return;
  const [, code, unitId, number] = LESSON_KEY.exec(lesson);
  const lessons = (book.lessons ??= {});
  if (!lessonOpen(units, lessons, ownLevel, code, unitId, Number(number))) {
    throw new HttpError(409, 'lesson_locked', 'Finish the lesson before this one first.');
  }
  const base = Number(number) === LESSONS_PER_UNIT ? XP.checkpoint : XP.lesson;
  const xp = lesson in lessons ? XP.again : base + (mistakes === 0 ? XP.perfect : 0);
  lessons[lesson] = Math.max(lessons[lesson] ?? 0, starsFor(mistakes));
  book.xp ??= {};
  book.xp[code] = (book.xp[code] ?? 0) + xp;
  // Today's totals, for the daily quests.
  const today = ((book.study ??= {})[day] ??= { xp: 0, lessons: 0, perfect: 0 });
  today.xp += xp;
  today.lessons += 1;
  if (mistakes === 0) today.perfect += 1;
  // A day with a lesson counts towards the streak.
  book.days ??= {};
  book.days[day] ??= 0;
  book.attempt = attempt;
}
