/** Every mission has three objectives (backend/src/missions.js). */
export const OBJECTIVES = 3;

/** Non-empty, trimmed lines. */
export function lines(text) {
  return text
    .split('\n')
    .map((l) => l.trim())
    .filter(Boolean);
}

/** One word per line, shown as "word / reading / meaning" or "word / meaning". */
export function wordsToText(words = []) {
  return words.map((w) => [w.term, w.reading, w.meaning].filter(Boolean).join(' / ')).join('\n');
}

/**
 * Reads "word / reading / meaning" lines. Returns { words } or { error }
 * naming the first line that does not fit.
 */
export function parseWords(text) {
  const words = [];
  const all = text.split('\n');
  for (let i = 0; i < all.length; i++) {
    if (!all[i].trim()) continue;
    const parts = all[i].split('/').map((p) => p.trim());
    if (parts.length < 2 || parts.length > 3 || parts.some((p, n) => !p && n !== 1)) {
      return { error: `Line ${i + 1}: write word / reading / meaning, or word / meaning.` };
    }
    const [term, reading, meaning] = parts.length === 2 ? [parts[0], '', parts[1]] : parts;
    words.push({ term, reading, meaning });
  }
  return { words };
}

/** The editor's text fields, from a saved mission (or a blank one). */
export function toForm(mission) {
  return {
    kind: mission?.kind ?? 'mission',
    title: mission?.title ?? '',
    level: mission?.level ?? 'beginner',
    minutes: String(mission?.minutes ?? 10),
    objectives: (mission?.objectives ?? []).join('\n'),
    questions: (mission?.questions ?? []).join('\n'),
    vocabulary: Object.fromEntries(
      Object.entries(mission?.vocabulary ?? {}).map(([code, words]) => [code, wordsToText(words)]),
    ),
  };
}

/**
 * The API body for a form. Returns { body } or { error } when a vocabulary
 * line can't be read; everything else is checked by the API.
 */
export function fromForm(form, languageName = (code) => code) {
  const vocabulary = {};
  for (const [code, text] of Object.entries(form.vocabulary)) {
    const { words, error } = parseWords(text);
    if (error) return { error: `${languageName(code)} vocabulary, ${error[0].toLowerCase()}${error.slice(1)}` };
    if (words.length) vocabulary[code] = words;
  }
  const minutes = Number(form.minutes);
  const body = {
    kind: form.kind,
    title: form.title.trim(),
    level: form.level,
    minutes: Number.isInteger(minutes) ? minutes : form.minutes,
    vocabulary,
  };
  if (form.kind === 'mission') {
    body.objectives = lines(form.objectives);
    body.questions = lines(form.questions);
  }
  return { body };
}
