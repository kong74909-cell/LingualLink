import { ChevronDown, ChevronRight, Info, Pencil, Search } from 'lucide-react';
import { useMemo, useState } from 'react';

import { Dialog, ErrorNotice, Loading, Pill, useLoad, useToast } from '../components/ui.jsx';
import { useAnswer } from '../lib/answers.js';
import { KINDS, LEVELS, MISSION_STATUS, when } from '../lib/format.js';
import { COURSE_FIELDS, beforeLines, linesOf, matches, toForm } from '../lib/content.js';
import { MissionDialog } from './Missions.jsx';

const LANGUAGE = 'lingualink.content.language';

const keyOf = (item) => `${item.kind}:${item.id}`;
const nameOf = (item) => item.title ?? item.texts.en.text;

export function Content({ api, route, go }) {
  const itemKey = route.id;
  const content = useAnswer(api, 'content');
  const [chosen, setChosen] = useState(() => window.localStorage.getItem(LANGUAGE) ?? 'en');
  const [level, setLevel] = useState('all');
  const [query, setQuery] = useState('');
  const [opened, setOpened] = useState(null);
  const [toast, say] = useToast();

  const { languages = [], units = [], items = [] } = content.data ?? {};
  const language = languages.some((l) => l.code === chosen) ? chosen : 'en';
  const languageName = (code) => languages.find((l) => l.code === code)?.name ?? code.toUpperCase();

  const found = items.filter((item) =>
    item.texts[language] && (level === 'all' || item.level === level) && matches(item, query),
  );
  const groups = [
    ...units.map((u) => ({ id: u.id, title: u.title, emoji: u.emoji, level: u.level, of: (i) => i.unit === u.id })),
    { id: ':missions', title: KINDS.mission, of: (i) => i.kind === 'mission' && !i.deck },
    { id: ':decks', title: KINDS.deck, of: (i) => i.kind === 'mission' && i.deck },
  ]
    .map((g) => ({ ...g, items: found.filter(g.of) }))
    .filter((g) => g.items.length);
  const expanded = opened ?? (query.trim() ? groups.map((g) => g.id) : [groups[0]?.id]);

  function choose(code) {
    window.localStorage.setItem(LANGUAGE, code);
    setChosen(code);
    setOpened(null);
  }

  const outdated = content.error?.code === 'database_outdated';
  if (outdated) {
    return (
      <div className="notice error" role="alert">
        <span>
          Editing course content needs a database update. Run <code>supabase/migrations/0018_course_review.sql</code> in
          the Supabase SQL Editor (New query → paste → Run), then try again.
        </span>
        <button className="link danger" type="button" onClick={content.reload}>
          Try again
        </button>
      </div>
    );
  }

  const selected = itemKey ? items.find((i) => keyOf(i) === itemKey) : null;

  return (
    <>
      {content.data ? (
        <div className="row course-tools">
          <select
            className="input compact"
            aria-label="Display language"
            value={language}
            onChange={(e) => choose(e.target.value)}
          >
            {languages.map((l) => (
              <option key={l.code} value={l.code}>
                {l.name}
              </option>
            ))}
          </select>
          <select className="input compact" aria-label="Level" value={level} onChange={(e) => { setLevel(e.target.value); setOpened(null); }}>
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
              onChange={(e) => { setQuery(e.target.value); setOpened(null); }}
            />
          </div>
        </div>
      ) : null}
      <ErrorNotice error={content.error} onRetry={content.reload} />
      {!content.data && content.loading ? <Loading /> : null}
      {content.data && groups.length === 0 ? (
        <section className="card">
          <p className="empty">
            No items match these filters.{' '}
            <button className="link" type="button" onClick={() => { setQuery(''); setLevel('all'); setOpened(null); }}>
              Show all items
            </button>
          </p>
        </section>
      ) : null}
      {groups.map((g) => (
        <Group
          key={g.id}
          group={g}
          language={language}
          languageName={languageName(language)}
          open={expanded.includes(g.id)}
          onToggle={() => setOpened(expanded.includes(g.id) ? expanded.filter((id) => id !== g.id) : [...expanded, g.id])}
          onOpen={(item) => go(`/content/${keyOf(item)}`)}
        />
      ))}
      {itemKey && content.data ? (
        <ItemDialog
          key={`${itemKey}:${selected?.version ?? ''}`}
          api={api}
          item={selected}
          unit={units.find((u) => u.id === selected?.unit)}
          language={language}
          languages={languages}
          languageName={languageName}
          onReload={content.reload}
          onClose={() => go('/content')}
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

function Group({ group, language, languageName, open, onToggle, onOpen }) {
  const Icon = open ? ChevronDown : ChevronRight;
  return (
    <section className="card" aria-label={group.title}>
      <button className="group-head" type="button" aria-expanded={open} onClick={onToggle}>
        <Icon size={18} aria-hidden="true" />
        <b>
          {group.emoji ? <span aria-hidden="true">{group.emoji} </span> : null}
          {group.title}
        </b>
        {group.level ? <span className="small muted">{LEVELS[group.level]}</span> : null}
        <span className="spacer" />
        <span className="small muted">{group.items.length} {group.items.length === 1 ? 'item' : 'items'}</span>
      </button>
      {open && (
        <div className="table-wrap">
          <table className="texts">
            <thead>
              <tr>
                <th>{languageName}</th>
                {language !== 'en' && <th>English</th>}
                <th className="acts">Action</th>
              </tr>
            </thead>
            <tbody>
              {group.items.map((item) => (
                <Row key={keyOf(item)} item={item} language={language} onOpen={onOpen} />
              ))}
            </tbody>
          </table>
        </div>
      )}
    </section>
  );
}

function Row({ item, language, onOpen }) {
  const text = item.texts[language];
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
      </td>
      {language === 'en' ? null : <td>{nameOf(item)}</td>}
      <td className="acts">
        <button className="link" type="button" aria-label={`Edit ${name}`} onClick={() => onOpen(item)}>
          <Pencil size={14} aria-hidden="true" /> Edit
        </button>
      </td>
    </tr>
  );
}

function ItemDialog({ api, item, unit, language, languages, languageName, onReload, onClose, onDone }) {
  if (!item) {
    return (
      <Dialog title="Course content" onClose={onClose}>
        <p className="muted">This text no longer exists.</p>
      </Dialog>
    );
  }
  if (item.kind === 'mission') {
    return (
      <MissionDialog api={api} id={item.id} languages={languages} courseLanguage={language} onClose={onClose} onDone={onDone}>
        <Earlier api={api} item={item} languageName={languageName} />
      </MissionDialog>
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
          Learners see your edits the next time Learn loads. Their progress stays the same.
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
