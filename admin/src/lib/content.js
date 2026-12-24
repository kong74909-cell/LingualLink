/** What an admin sees of the course texts (backend/src/content.js). */

export const COURSE_FIELDS = [
  { key: 'en', label: 'English' },
  { key: 'ms', label: 'Malay' },
  { key: 'zh', label: 'Mandarin' },
  { key: 'zh_reading', label: 'Mandarin reading (pinyin)', of: 'zh' },
  { key: 'ja', label: 'Japanese' },
  { key: 'ja_reading', label: 'Japanese reading (romaji)', of: 'ja' },
];

const LABELS = {
  ...Object.fromEntries(COURSE_FIELDS.map((f) => [f.key, f.label])),
  emoji: 'Emoji',
  question: 'Is a question',
  title: 'Title',
  level: 'Level',
  minutes: 'Minutes',
  objectives: 'Objectives',
  questions: 'Suggested questions',
};

/** 'new', 'ok' or 'change'. A check of an older text does not count. */
export const stateOf = (text) => (text.review && !text.outdated ? text.review.status : 'new');

/** Something to look at that nobody has called fine yet. */
export const isFlagged = (text) => text.flags.length > 0 && stateOf(text) !== 'ok';

/** "注文 / chūmon / order"; an English word is its own meaning. */
export const wordLine = (w) =>
  [w.term, w.reading, w.meaning === w.term ? '' : w.meaning].filter(Boolean).join(' / ');

/** All of an item's text in one language, line by line. */
export function linesOf(text) {
  if (text.words) {
    return [text.title, ...(text.objectives ?? []), ...(text.questions ?? []), ...text.words.map(wordLine)].filter(Boolean);
  }
  return [text.text, text.reading].filter(Boolean);
}

// "shui" also finds "shuǐ".
const plain = (s) => s.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase();

export function matches(item, query) {
  const wanted = plain(query.trim());
  return !wanted || Object.values(item.texts).some((t) => plain(linesOf(t).join('\n')).includes(wanted));
}

/** The form of a word or sentence, as the API wants it back. */
export function toForm(item) {
  const form = item.kind === 'word' ? { emoji: item.emoji } : { question: item.question };
  for (const { key, of } of COURSE_FIELDS) form[key] = of ? item.texts[of].reading : item.texts[key].text;
  return form;
}

/** What a text was before a change, one line per field: ["Malay", "air"]. */
export function beforeLines(before, languageName) {
  const { vocabulary = {}, ...fields } = before;
  const say = (value) => (Array.isArray(value) ? value.join(' · ') : value === true ? 'Yes' : value === false ? 'No' : String(value));
  return [
    ...Object.keys(LABELS).filter((key) => key in fields).map((key) => [LABELS[key], say(fields[key]) || 'None']),
    ...Object.entries(vocabulary).map(([code, words]) => [`${languageName(code)} words`, words.map(wordLine).join(' · ')]),
  ];
}
