import { COURSE_LANGUAGES, learningStats, LESSONS_PER_UNIT } from './course.js';

// Storage requests at the same time, members per question to the database,
// and how long an admin waits for older members to be counted.
const AT_ONCE = 5;
const BATCH = 50;
const CATCH_UP_MS = 8000;

/**
 * The numbers of the admin Statistics page. Members who learned before their
 * lessons were counted (0011_statistics.sql) are added here, once each, from
 * their learning file. `uncounted` says how many are still left.
 */
export function statistics(store, { catchUpMs = CATCH_UP_MS, now = Date.now } = {}) {
  let running = null;

  async function countMember(id) {
    try {
      await store.saveLearningStats(id, learningStats(await store.readLibrary(id)), { onlyNew: true });
      return true;
    } catch (error) {
      console.error(`Could not count a member's lessons: ${error.message}`);
      return false;
    }
  }

  async function catchUp() {
    const deadline = now() + catchUpMs;
    for (;;) {
      const { total, members } = await store.listMissingStats(BATCH);
      if (!members.length || now() >= deadline) return total;
      let counted = 0;
      for (let i = 0; i < members.length && now() < deadline; i += AT_ONCE) {
        const done = await Promise.all(members.slice(i, i + AT_ONCE).map(countMember));
        counted += done.filter(Boolean).length;
      }
      // Files that cannot be read now would come back forever.
      if (!counted) return total;
    }
  }

  return async function count({ days, offset }) {
    // Admins who open the page together share the work.
    running ??= catchUp().finally(() => { running = null; });
    const uncounted = await running;
    const numbers = await store.adminStatistics({
      days, offset, codes: COURSE_LANGUAGES, lessonsPerUnit: LESSONS_PER_UNIT,
    });
    return { ...numbers, uncounted };
  };
}
