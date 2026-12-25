import { Check, ChevronDown, ChevronRight, Flag, Info, Search } from 'lucide-react';
import { useMemo, useState } from 'react';

import { Dialog, ErrorNotice, Loading, Pill, Tabs, useLoad, useToast } from '../components/ui.jsx';
import { useAnswer } from '../lib/answers.js';
import { KINDS, LEVELS, MISSION_STATUS, when } from '../lib/format.js';
import { COURSE_FIELDS, beforeLines, isFlagged, linesOf, matches, stateOf, toForm } from '../lib/content.js';

const STATES = { new: ['Not checked', 'grey'], ok: ['Fine', 'lime'], change: ['Needs a change', 'danger'] };
const LANGUAGE = 'lingualink.content.language';
const NOTE = 500;

const keyOf = (item) => `${item.kind}:${item.id}`;
const nameOf = (item) => item.title ?? item.texts.en.text;

/**
 * The "Course Content" workspace page: every text learners can read, checked
 * one language at a time, because nobody reads all of them.
 */
export function Content({ api, route, go }) {
  const itemKey = route.id;
  const content = useAnswer(api, 'content');
  const [chosen, setChosen] = useState(() => window.localStorage.getItem(LANGUAGE) ?? 'en');
  const [level, setLevel] = useState('all');
  const [show, setShow] = useState('all');
  const [query, setQuery] = useState('');
  const [opened, setOpened] = useState([]);
  const [asking, setAsking] = useState(null);
  const [error, setError] = useState(null);
  const [busy, setBusy] = useState(false);
  // Checks made on this page, by the version of the text they are about.
  const [marks, setMarks] = useState({});
  const [toast, say] = useToast();

  const { languages = [], units = [] } = content.data ?? {};
  const language = languages.some((l) => l.code === chosen) ? chosen : 'en';
  const languageName = (code) => languages.find((l) => l.code === code)?.name ?? code.toUpperCase();

  const items = useMemo(
    () =>
      (content.data?.items ?? []).map((item) => ({
        ...item,
        texts: Object.fromEntries(
          Object.entries(item.texts).map(([code, text]) => {
            const review = marks[`${keyOf(item)}:${code}:${text.version}`];
            return [code, review === undefined ? text : { ...text, review, outdated: false }];
          }),
        ),
      })),
    [content.data, marks],
  );

  const inLanguage = items.filter((i) => i.texts[language] && (level === 'all' || i.level === level));
  const found = inLanguage.filter((i) => matches(i, query));
  const FILTERS = {
    all: () => true,
    new: (t) => stateOf(t) === 'new',
    flagged: isFlagged,
    change: (t) => stateOf(t) === 'change',
    ok: (t) => stateOf(t) === 'ok',
  };
  const count = (filter) => found.filter((i) => FILTERS[filter](i.texts[language])).length;
  const groups = [
    ...units.map((u) => ({ id: u.id, title: u.title, emoji: u.emoji, level: u.level, of: (i) => i.unit === u.id })),
    { id: ':missions', title: KINDS.mission, of: (i) => i.kind === 'mission' && !i.deck },
    { id: ':decks', title: KINDS.deck, of: (i) => i.kind === 'mission' && i.deck },
  ]
    .map((g) => ({
      ...g,
      items: inLanguage.filter(g.of),
      shown: found.filter((i) => g.of(i) && FILTERS[show](i.texts[language])),
    }))
    .filter((g) => g.shown.length);
  const searching = show !== 'all' || query.trim() !== '';

  function choose(code) {
    window.localStorage.setItem(LANGUAGE, code);
    setChosen(code);
  }

  async function mark(status, list, note) {
    setBusy(true);
    setError(null);
    try {
      const { review } = await api.reviewContent({
        language,
        status,
        ...(note ? { note } : {}),
        items: list.map((i) => ({ kind: i.kind, id: i.id, version: i.texts[language].version })),
      });
      setMarks((m) => ({
        ...m,
        ...Object.fromEntries(list.map((i) => [`${keyOf(i)}:${language}:${i.texts[language].version}`, review])),
      }));
      if (list.length > 1) say(`${list.length} texts are marked as fine.`);
      return true;
    } catch (err) {
      // Show the text as it is now, so it can be judged again.
      if (err.code === 'content_changed') content.reload();
      setError(err);
      return false;
    } finally {
      setBusy(false);
    }
  }

  const outdated = content.error?.code === 'database_outdated';
  if (outdated) {
    return (
      <div className="notice error" role="alert">
        <span>
          Checking the content needs a database update. Run <code>supabase/migrations/0018_course_review.sql</code> in
          the Supabase SQL Editor (New query → paste → Run), then try again.
        </span>
        <button className="link danger" type="button" onClick={content.reload}>
          Try again
        </button>
      </div>
    );
  }

  const selected = itemKey ? items.find((i) => keyOf(i) === itemKey) : null;
  const wordList = languages.find((l) => l.code === language)?.wordList;

  return (
    <>
      {content.data ? (
        <>
          <div className="row">
            <select
              className="input compact"
              aria-label="Language to check"
              value={language}
              onChange={(e) => choose(e.target.value)}
            >
              {languages.map((l) => (
                <option key={l.code} value={l.code}>
                  {l.name}
                </option>
              ))}
            </select>
            <select className="input compact" aria-label="Level" value={level} onChange={(e) => setLevel(e.target.value)}>
              <option value="all">All levels</option>
              {Object.entries(LEVELS).map(([code, label]) => (
                <option key={code} value={code}>
                  {label}
                </option>
              ))}
            </select>
            <div className="search in-page">
              <Search size={16} aria-hidden="true" />
              <input
                type="search"
                aria-label="Search the content"
                placeholder="Search in every language"
                value={query}
                onChange={(e) => setQuery(e.target.value)}
              />
            </div>
          </div>
          <Tabs
            label="Checks"
            value={show}
            options={[
              { value: 'all', label: 'All', count: count('all') },
              { value: 'new', label: 'Not checked', count: count('new') },
              { value: 'flagged', label: 'Flagged', count: count('flagged') },
              { value: 'change', label: 'Needs a change', count: count('change') },
              { value: 'ok', label: 'Fine', count: count('ok') },
            ]}
            onChange={setShow}
          />
          <p className="small muted" style={{ margin: 0 }}>
            {wordList
              ? 'Flagged texts have a word from a short list, or a link or number. The list can miss things and be wrong, so read every text.'
              : `There is no word list for ${languageName(language)}: only links and numbers are flagged, so read every text.`}
          </p>
        </>
      ) : null}
      <ErrorNotice error={content.error} onRetry={content.reload} />
      <ErrorNotice error={error} />
      {!content.data && content.loading ? <Loading /> : null}
      {content.data && groups.length === 0 ? (
        <section className="card">
          <p className="empty">
            {show === 'flagged' ? 'Nothing is flagged.' : 'No texts here. Choose another filter or search for something else.'}
          </p>
        </section>
      ) : null}
      {groups.map((g) => (
        <Group
          key={g.id}
          group={g}
          language={language}
          languageName={languageName(language)}
          open={searching || opened.includes(g.id)}
          fixed={searching}
          busy={busy}
          onToggle={() => setOpened((o) => (o.includes(g.id) ? o.filter((id) => id !== g.id) : [...o, g.id]))}
          onMark={mark}
          onAsk={setAsking}
          onOpen={(item) => go(`/content/${keyOf(item)}`)}
        />
      ))}
      {asking ? (
        <AskForChange
          item={asking}
          text={asking.texts[language]}
          language={language}
          busy={busy}
          error={error}
          onClose={() => {
            setAsking(null);
            setError(null);
          }}
          onSave={async (note) => {
            if (await mark('change', [asking], note)) setAsking(null);
          }}
        />
      ) : null}
      {itemKey && content.data ? (
        <ItemDialog
          key={`${itemKey}:${selected?.version ?? ''}`}
          api={api}
          item={selected}
          unit={units.find((u) => u.id === selected?.unit)}
          language={language}
          languageName={languageName}
          onReload={content.reload}
          onClose={() => go('/content')}
          onMissions={() => go(`/missions/${selected.id}`)}
          onDone={(message) => {
            go('/content');
            say(message);
            content.reload();
          }}
        />
      ) : null}
      {toast}
    </>
  );
}

function Group({ group, language, languageName, open, fixed, busy, onToggle, onMark, onAsk, onOpen }) {
  const checked = group.items.filter((i) => stateOf(i.texts[language]) !== 'new').length;
  // Flagged texts are judged one by one.
  const rest = group.shown.filter((i) => stateOf(i.texts[language]) === 'new' && !isFlagged(i.texts[language]));
  const flagged = group.items.filter((i) => isFlagged(i.texts[language])).length;
  const Icon = open ? ChevronDown : ChevronRight;
  return (
    <section className="card" aria-label={group.title}>
      <button className="group-head" type="button" aria-expanded={open} disabled={fixed} onClick={onToggle}>
        <Icon size={18} aria-hidden="true" />
        <b>
          {group.emoji ? <span aria-hidden="true">{group.emoji} </span> : null}
          {group.title}
        </b>
        {group.level ? <span className="small muted">{LEVELS[group.level]}</span> : null}
        <span className="spacer" />
        {flagged ? <Pill tone="danger">{flagged} flagged</Pill> : null}
        <span className={checked === group.items.length ? 'small tone-up' : 'small muted'}>
          {checked} of {group.items.length} checked
        </span>
      </button>
      {open ? (
        <>
          <div className="table-wrap">
            <table className="texts">
              <thead>
                <tr>
                  <th>{languageName}</th>
                  {language === 'en' ? null : <th>English</th>}
                  <th>Check</th>
                  <th className="acts">Actions</th>
                </tr>
              </thead>
              <tbody>
                {group.shown.map((item) => (
                  <Row
                    key={keyOf(item)}
                    item={item}
                    language={language}
                    busy={busy}
                    onMark={onMark}
                    onAsk={onAsk}
                    onOpen={onOpen}
                  />
                ))}
              </tbody>
            </table>
          </div>
          {rest.length > 1 ? (
            <div className="group-foot">
              <span className="small muted">Read all of them?</span>
              <button className="btn small" type="button" disabled={busy} onClick={() => onMark('ok', rest)}>
                <Check size={14} aria-hidden="true" />
                Mark the other {rest.length} as fine
              </button>
            </div>
          ) : null}
        </>
      ) : null}
    </section>
  );
}

function Row({ item, language, busy, onMark, onAsk, onOpen }) {
  const text = item.texts[language];
  const state = stateOf(text);
  const [first, ...more] = linesOf(text);
  const name = `“${nameOf(item)}”`;
  return (
    <tr>
      <td className="strong">
        <div lang={language}>
          {text.emoji ? <span aria-hidden="true">{text.emoji} </span> : null}
          {first ?? '—'}
          {text.question ? <span className="small muted"> · question</span> : null}
        </div>
        {more.map((line, i) => (
          <div className="small muted" lang={language} key={i}>
            {line}
          </div>
        ))}
        {item.status === 'draft' ? <Pill>{MISSION_STATUS.draft[0]}</Pill> : null}
        <Flags flags={text.flags} />
      </td>
      {language === 'en' ? null : <td>{nameOf(item)}</td>}
      <td className="check-cell">
        <Pill tone={STATES[state][1]}>{STATES[state][0]}</Pill>
        {state !== 'new' ? (
          <div className="small muted">
            {text.review.by ?? 'Former admin'} · {when(text.review.at)}
          </div>
        ) : text.outdated ? (
          <div className="small muted">
            {text.review.status === 'change' ? `Changed after: ${text.review.note}` : 'Changed after the last check'}
          </div>
        ) : null}
        {state === 'change' ? <div className="small note">{text.review.note}</div> : null}
      </td>
      <td className="acts">
        {state !== 'ok' ? (
          <button className="link" type="button" disabled={busy} aria-label={`Mark ${name} as fine`} onClick={() => onMark('ok', [item])}>
            Fine
          </button>
        ) : null}
        {state === 'new' ? (
          <button className="link" type="button" disabled={busy} aria-label={`${name} needs a change`} onClick={() => onAsk(item)}>
            Needs a change
          </button>
        ) : (
          <button className="link" type="button" disabled={busy} aria-label={`Undo the check of ${name}`} onClick={() => onMark('none', [item])}>
            Undo
          </button>
        )}
        <button className="link" type="button" aria-label={`Open ${name}`} onClick={() => onOpen(item)}>
          {item.kind === 'mission' ? 'Open' : 'Edit'}
        </button>
      </td>
    </tr>
  );
}

function Flags({ flags }) {
  if (!flags.length) return null;
  return (
    <div className="flags">
      {flags.map((f) => (
        <span className="small" key={f.word}>
          <Flag size={12} aria-hidden="true" /> {f.why}: “{f.word}”
        </span>
      ))}
    </div>
  );
}

function AskForChange({ item, text, language, busy, error, onClose, onSave }) {
  const [note, setNote] = useState('');
  return (
    <Dialog title="What needs to change?" onClose={onClose}>
      <form
        className="section"
        onSubmit={(e) => {
          e.preventDefault();
          onSave(note.trim());
        }}
      >
        <div className="notice" style={{ display: 'block' }}>
          <b lang={language}>{linesOf(text)[0]}</b>
          <div>{nameOf(item)}</div>
        </div>
        <label className="field">
          Note
          <textarea
            className="input"
            maxLength={NOTE}
            placeholder="For example: this is the formal word, use “makan”."
            value={note}
            onChange={(e) => setNote(e.target.value)}
          />
          <span className="hint">Only admins see it. It helps whoever corrects the text.</span>
        </label>
        <ErrorNotice error={error} />
        <div className="actions">
          <button className="btn" type="button" onClick={onClose}>
            Cancel
          </button>
          <button className="btn primary" type="submit" disabled={busy || !note.trim()}>
            {busy ? 'Saving…' : 'Save'}
          </button>
        </div>
      </form>
    </Dialog>
  );
}

function ItemDialog({ api, item, unit, language, languageName, onReload, onClose, onMissions, onDone }) {
  if (!item) {
    return (
      <Dialog title="Course content" onClose={onClose}>
        <p className="muted">This text no longer exists.</p>
      </Dialog>
    );
  }
  if (item.kind === 'mission') {
    const code = item.texts[language] ? language : 'en';
    return (
      <Dialog title={item.title} onClose={onClose} wide>
        <div className="section">
          <span className="small muted">
            {item.deck ? 'Vocabulary deck' : 'Mission'} · {LEVELS[item.level]} · {languageName(code)}
          </span>
          <ul className="plain" lang={code}>
            {linesOf(item.texts[code]).map((line, i) => (
              <li key={i}>{line}</li>
            ))}
          </ul>
          <Flags flags={item.texts[code].flags} />
          <Earlier api={api} item={item} languageName={languageName} />
          <div className="actions">
            <button className="btn" type="button" onClick={onClose}>
              Close
            </button>
            <button className="btn primary" type="button" onClick={onMissions}>
              Edit in Missions
            </button>
          </div>
        </div>
      </Dialog>
    );
  }
  return (
    <Dialog title={`${item.kind === 'word' ? 'Word' : 'Sentence'} in ${unit?.title ?? item.unit}`} onClose={onClose} wide>
      <TextForm api={api} item={item} languageName={languageName} onReload={onReload} onClose={onClose} onDone={onDone} />
    </Dialog>
  );
}

function TextForm({ api, item, languageName, onReload, onClose, onDone }) {
  const saved = useMemo(() => toForm(item), [item]);
  const [form, setForm] = useState(saved);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);
  const isWord = item.kind === 'word';
  const changed = Object.keys(saved).some((key) => form[key] !== saved[key]);
  const set = (key) => (e) => setForm((f) => ({ ...f, [key]: e.target.value }));
  const Input = isWord ? 'input' : 'textarea';
  // What someone asked for, in whichever language.
  const notes = Object.entries(item.texts).filter(([, t]) => stateOf(t) === 'change');

  async function save(e) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      await api.saveContent(item.kind, item.id, { version: item.version, ...form });
      onDone(`“${form.en.trim()}” is saved.`);
    } catch (err) {
      setError(err);
      setBusy(false);
    }
  }

  return (
    <form className="section" onSubmit={save}>
      {notes.map(([code, t]) => (
        <div className="notice error" key={code}>
          <span>
            {languageName(code)}: {t.review.note} — {t.review.by ?? 'Former admin'}
          </span>
        </div>
      ))}
      <div className="fields-2 texts-form">
        {COURSE_FIELDS.map(({ key, label, of }) => (
          <label className="field" key={key}>
            {label}
            <Input
              className="input"
              lang={of ? undefined : key}
              rows={isWord ? undefined : 2}
              maxLength={isWord ? 60 : 300}
              value={form[key]}
              onChange={set(key)}
            />
          </label>
        ))}
        {isWord ? (
          <label className="field">
            Emoji
            <input className="input" maxLength={12} value={form.emoji} onChange={set('emoji')} />
          </label>
        ) : (
          <label className="check">
            <input
              type="checkbox"
              checked={form.question}
              onChange={(e) => setForm((f) => ({ ...f, question: e.target.checked }))}
            />
            This is a question
          </label>
        )}
      </div>
      <span className="hint">
        {isWord
          ? 'Every word may be in a unit only once, in every language.'
          : 'Put a space between the parts of the sentence, in Mandarin and Japanese too, and give one reading per part. Leave out the full stop. If another order is also correct, add it after “ / ”.'}
      </span>
      <div className="notice">
        <Info size={18} aria-hidden="true" />
        <span>
          Learners see a change when the app loads Learn again; their progress is kept. A language you change has to be
          checked again.
        </span>
      </div>
      <Earlier api={api} item={item} languageName={languageName} onUse={(before) => setForm((f) => ({ ...f, ...before }))} />
      <ErrorNotice error={error} onRetry={error?.code === 'content_changed' ? onReload : undefined} />
      <div className="actions">
        <button className="btn" type="button" onClick={onClose}>
          Cancel
        </button>
        <button className="btn primary" type="submit" disabled={busy || !changed}>
          {busy ? 'Saving…' : 'Save changes'}
        </button>
      </div>
    </form>
  );
}

/** What the text was before each change, newest first. */
function Earlier({ api, item, languageName, onUse }) {
  const { data, error, reload } = useLoad(() => api.contentHistory(item.kind, item.id), [item.kind, item.id]);
  if (error) return <ErrorNotice error={error} onRetry={reload} />;
  if (!data?.changes.length) return null;
  return (
    <section className="section" aria-label="Earlier versions" style={{ gap: 8 }}>
      <h3>Earlier versions</h3>
      <ul className="list">
        {data.changes.map((c) => (
          <li key={c.id}>
            <div>
              <div className="small muted">
                Before {c.by ?? 'a former admin'} changed it · {when(c.at)}
              </div>
              {beforeLines(c.before, languageName).map(([label, value]) => (
                <div key={label}>
                  <span className="muted">{label}:</span> {value}
                </div>
              ))}
            </div>
            {onUse ? (
              <button className="link" type="button" onClick={() => onUse(c.before)}>
                Use again
              </button>
            ) : null}
          </li>
        ))}
      </ul>
    </section>
  );
}
