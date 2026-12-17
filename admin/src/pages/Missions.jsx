import { ArrowDown, ArrowUp, ArrowUpDown, Info, Plus } from 'lucide-react';
import { useId, useMemo, useState } from 'react';

import { Dialog, ErrorNotice, Pager, Pill, Tabs, useLoad, useToast } from '../components/ui.jsx';
import { KINDS, LEVELS, MISSION_STATUS, when } from '../lib/format.js';
import { OBJECTIVES, fromForm, lines, toForm } from '../lib/missions.js';

const PAGE_SIZE = 20;
const LEVEL_RANK = { beginner: 1, intermediate: 2, advanced: 3 };

const COLUMNS = [
  { key: 'title', label: 'Title', value: (m) => m.title.toLowerCase() },
  { key: 'kind', label: 'Content type', value: (m) => KINDS[m.kind] },
  { key: 'level', label: 'Level', value: (m) => LEVEL_RANK[m.level] },
  { key: 'minutes', label: 'Minutes', value: (m) => m.minutes },
  { key: 'status', label: 'Status', value: (m) => m.status },
];

const quoted = (m) => `“${m.title}”`;

/** A labelled text area with a hint that screen readers read after the label. */
function TextField({ label, hint, ...props }) {
  const id = useId();
  return (
    <div className="field">
      <label htmlFor={id}>{label}</label>
      <textarea id={id} className="input" aria-describedby={`${id}-hint`} {...props} />
      <span className="hint" id={`${id}-hint`}>
        {hint}
      </span>
    </div>
  );
}

function SortHeader({ column, sort, onSort }) {
  const active = sort.key === column.key;
  const Icon = !active ? ArrowUpDown : sort.dir === 1 ? ArrowUp : ArrowDown;
  return (
    <th aria-sort={active ? (sort.dir === 1 ? 'ascending' : 'descending') : undefined}>
      <button className="sort" type="button" onClick={() => onSort(column.key)}>
        {column.label}
        <Icon size={14} aria-hidden="true" />
      </button>
    </th>
  );
}

/** The "Missions" workspace page: every mission and deck, drafts included. */
export function Missions({ api, missionId, go }) {
  const [status, setStatus] = useState('all');
  const [sort, setSort] = useState({ key: null, dir: 1 });
  const [page, setPage] = useState(1);
  const [creating, setCreating] = useState(false);
  const [toast, say] = useToast();
  const list = useLoad(() => api.missions(), []);
  const items = useMemo(() => list.data?.items ?? [], [list.data]);
  // null while the list loads, so the editor can wait for it.
  const languages = list.data?.languages ?? (list.error ? [] : null);

  const shown = useMemo(() => {
    const kept = items.filter((m) => status === 'all' || m.status === status);
    const column = COLUMNS.find((c) => c.key === sort.key);
    if (!column) return kept;
    return [...kept].sort((a, b) => {
      const [x, y] = [column.value(a), column.value(b)];
      return (x < y ? -1 : x > y ? 1 : 0) * sort.dir;
    });
  }, [items, status, sort]);
  const pageItems = shown.slice((page - 1) * PAGE_SIZE, page * PAGE_SIZE);
  const count = (s) => items.filter((m) => s === 'all' || m.status === s).length;

  function onSort(key) {
    setSort((s) => (s.key === key ? { key, dir: -s.dir } : { key, dir: 1 }));
  }

  function done(message) {
    setCreating(false);
    go('/missions');
    say(message);
    list.reload();
  }

  return (
    <>
      <div className="row">
        <Tabs
          label="Mission status"
          value={status}
          options={[
            { value: 'all', label: 'All', count: count('all') },
            { value: 'published', label: 'Published', count: count('published') },
            { value: 'draft', label: 'Draft', count: count('draft') },
          ]}
          onChange={(v) => {
            setStatus(v);
            setPage(1);
          }}
        />
        <div className="spacer" />
        <button className="btn primary" type="button" onClick={() => setCreating(true)}>
          <Plus size={16} aria-hidden="true" />
          Create New Mission
        </button>
      </div>
      <ErrorNotice error={list.error} onRetry={list.reload} />
      <section className="card">
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                {COLUMNS.map((c) => (
                  <SortHeader key={c.key} column={c} sort={sort} onSort={onSort} />
                ))}
                <th>Actions</th>
              </tr>
            </thead>
            <tbody>
              {pageItems.map((m) => (
                <tr key={m.id} className="clickable" onClick={() => go(`/missions/${m.id}`)}>
                  <td>
                    <div className="who">
                      <div>
                        <b>{m.title}</b>
                        <small>
                          {m.words
                            ? `${m.words} words in ${m.languages} language${m.languages === 1 ? '' : 's'}`
                            : 'No vocabulary yet'}
                        </small>
                      </div>
                    </div>
                  </td>
                  <td>{KINDS[m.kind]}</td>
                  <td>{LEVELS[m.level]}</td>
                  <td>{m.minutes} min</td>
                  <td>
                    <Pill tone={MISSION_STATUS[m.status][1]}>{MISSION_STATUS[m.status][0]}</Pill>
                  </td>
                  <td className="nowrap">
                    <button
                      className="link"
                      type="button"
                      aria-label={`Edit ${m.title}`}
                      onClick={(e) => {
                        e.stopPropagation();
                        go(`/missions/${m.id}`);
                      }}
                    >
                      Edit
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        {list.data && shown.length === 0 ? (
          <p className="empty">{status === 'all' ? 'No missions yet.' : `No ${status} missions.`}</p>
        ) : null}
        {list.data ? <Pager page={page} pageSize={PAGE_SIZE} total={shown.length} onPage={setPage} /> : null}
        {!list.data && list.loading ? <p className="empty">Loading…</p> : null}
      </section>
      {creating || missionId ? (
        <MissionDialog
          api={api}
          id={creating ? null : missionId}
          languages={languages}
          onClose={() => (creating ? setCreating(false) : go('/missions'))}
          onDone={done}
        />
      ) : null}
      {toast}
    </>
  );
}

function MissionDialog({ api, id, languages, onClose, onDone }) {
  const saved = useLoad(() => (id ? api.mission(id) : Promise.resolve(null)), [id]);
  const title = id ? 'Edit mission' : 'Create New Mission';
  if ((id && !saved.data) || !languages) {
    return (
      <Dialog title={title} onClose={onClose} wide>
        {saved.error ? <ErrorNotice error={saved.error} onRetry={saved.reload} /> : <p className="muted">Loading…</p>}
      </Dialog>
    );
  }
  return (
    <Dialog title={saved.data?.kind === 'deck' ? 'Edit vocabulary deck' : title} onClose={onClose} wide>
      <MissionForm api={api} saved={saved.data} languages={languages} onClose={onClose} onDone={onDone} />
    </Dialog>
  );
}

function MissionForm({ api, saved, languages, onClose, onDone }) {
  const [form, setForm] = useState(() => toForm(saved));
  // The first language in the panel's order that has words, else the first.
  const [language, setLanguage] = useState(
    () =>
      languages.find((l) => saved?.vocabulary?.[l.code])?.code ??
      Object.keys(saved?.vocabulary ?? {})[0] ??
      languages[0]?.code ??
      'en',
  );
  const [busy, setBusy] = useState(null);
  const [error, setError] = useState(null);
  const [confirmDelete, setConfirmDelete] = useState(false);

  const names = useMemo(() => Object.fromEntries(languages.map((l) => [l.code, l.name])), [languages]);
  const languageName = (code) => names[code] ?? code.toUpperCase();
  const options = useMemo(() => {
    const codes = new Set([...languages.map((l) => l.code), ...Object.keys(form.vocabulary)]);
    return [...codes];
  }, [languages, form.vocabulary]);
  const set = (key) => (e) => setForm((f) => ({ ...f, [key]: e.target.value }));
  const wordCount = (code) => lines(form.vocabulary[code] ?? '').length;
  const isMission = form.kind === 'mission';
  const published = saved?.status === 'published';

  async function run(kind, action) {
    setBusy(kind);
    setError(null);
    try {
      await action();
    } catch (err) {
      setError(err);
      setBusy(null);
    }
  }

  function body() {
    const result = fromForm(form, languageName);
    if (result.error) throw new Error(result.error);
    return result.body;
  }

  const save = (thenPublish) =>
    run(thenPublish ? 'publish' : 'save', async () => {
      const data = body();
      if (!saved) {
        await api.createMission(data);
        return onDone(`“${data.title}” is saved as a draft. Learners can't see it until you publish it.`);
      }
      // Publishing an unchanged draft should not log an edit as well.
      const changed = JSON.stringify(data) !== JSON.stringify(fromForm(toForm(saved), languageName).body);
      if (changed || !thenPublish) await api.saveMission(saved.id, data);
      if (thenPublish) {
        await api.setMissionStatus(saved.id, 'published');
        return onDone(`“${data.title}” is published. Learners see it the next time they open Learn.`);
      }
      return onDone(published ? `“${data.title}” is updated for learners.` : `“${data.title}” is saved.`);
    });

  const unpublish = () =>
    run('unpublish', async () => {
      await api.setMissionStatus(saved.id, 'draft');
      onDone(`${quoted(saved)} is back in drafts and hidden from learners.`);
    });

  const remove = () =>
    run('delete', async () => {
      await api.deleteMission(saved.id);
      onDone(`${quoted(saved)} is deleted.`);
    });

  return (
    <form
      className="section"
      onSubmit={(e) => {
        e.preventDefault();
        save(false);
      }}
    >
      {saved ? (
        <div className="row small muted" style={{ gap: 10 }}>
          <Pill tone={MISSION_STATUS[saved.status][1]}>{MISSION_STATUS[saved.status][0]}</Pill>
          <span>
            Last changed {when(saved.updatedAt)}
            {saved.updatedBy ? ` by ${saved.updatedBy}` : ''}
          </span>
        </div>
      ) : null}
      <label className="field">
        Content type
        <select className="input" value={form.kind} onChange={set('kind')} disabled={Boolean(saved)}>
          <option value="mission">Mission</option>
          <option value="deck">Vocabulary deck</option>
        </select>
      </label>
      <label className="field">
        Title
        <input
          className="input"
          placeholder={isMission ? 'Enter mission title' : 'Enter deck title'}
          maxLength={80}
          value={form.title}
          onChange={set('title')}
        />
      </label>
      <div className="fields-2">
        <label className="field">
          Level
          <select className="input" value={form.level} onChange={set('level')}>
            {Object.entries(LEVELS).map(([code, label]) => (
              <option key={code} value={code}>
                {label}
              </option>
            ))}
          </select>
        </label>
        <label className="field">
          Minutes
          <input className="input" type="number" min={1} max={60} value={form.minutes} onChange={set('minutes')} />
        </label>
      </div>
      {isMission ? (
        <>
          <TextField
            label="Objectives"
            placeholder="What should learners accomplish? One per line."
            value={form.objectives}
            onChange={set('objectives')}
            hint={`${lines(form.objectives).length} of ${OBJECTIVES}. Every mission has exactly ${OBJECTIVES}, so progress stays comparable.`}
          />
          <TextField
            label="Suggested questions"
            placeholder="Enter a conversation starter. One per line."
            value={form.questions}
            onChange={set('questions')}
            hint="Up to 5. Learners see them during the mission and the call."
          />
        </>
      ) : null}
      <div className="field">
        <div className="row" style={{ justifyContent: 'space-between' }}>
          <label htmlFor="vocab-language">Vocabulary</label>
          <select
            id="vocab-language"
            className="input compact"
            aria-label="Vocabulary language"
            value={language}
            onChange={(e) => setLanguage(e.target.value)}
          >
            {options.map((code) => (
              <option key={code} value={code}>
                {languageName(code)}
                {wordCount(code) ? ` · ${wordCount(code)} words` : ''}
              </option>
            ))}
          </select>
        </div>
        <textarea
          className="input"
          aria-label={`${languageName(language)} words`}
          aria-describedby="vocab-hint"
          placeholder={'Word / reading / meaning\n駅 / eki / station'}
          value={form.vocabulary[language] ?? ''}
          onChange={(e) => setForm((f) => ({ ...f, vocabulary: { ...f.vocabulary, [language]: e.target.value } }))}
        />
        <span className="hint" id="vocab-hint">
          Use a new line for each entry. Leave out the reading when there isn't one (word / meaning). Write meanings in
          English: learners who speak another language see that language's word with the same meaning.
        </span>
      </div>
      {published ? (
        <div className="notice">
          <Info size={18} aria-hidden="true" />
          <span>
            This is live. Saving changes it for learners straight away
            {isMission ? '; their ticked objectives are kept.' : '.'}
          </span>
        </div>
      ) : null}
      <ErrorNotice error={error} />
      {confirmDelete ? (
        // Shown above the buttons, away from "Delete draft", so a double
        // click cannot answer the question by accident.
        <div className="notice error confirm" role="alert">
          <span>Delete {quoted(saved)}? It can't be brought back.</span>
          <div className="spacer" />
          <button className="btn small" type="button" onClick={() => setConfirmDelete(false)}>
            Keep it
          </button>
          <button className="btn small danger" type="button" disabled={Boolean(busy)} onClick={remove}>
            {busy === 'delete' ? 'Deleting…' : 'Delete for good'}
          </button>
        </div>
      ) : null}
      <div className="actions">
        {saved?.canDelete && !confirmDelete ? (
          <button className="link danger" type="button" onClick={() => setConfirmDelete(true)}>
            Delete draft
          </button>
        ) : null}
        <div className="spacer" />
        <button className="btn" type="button" onClick={onClose}>
          Cancel
        </button>
        {published ? (
          <button className="btn" type="button" disabled={Boolean(busy)} onClick={unpublish}>
            {busy === 'unpublish' ? 'Unpublishing…' : 'Unpublish'}
          </button>
        ) : null}
        <button className={saved && !published ? 'btn' : 'btn primary'} type="submit" disabled={Boolean(busy)}>
          {busy === 'save' ? 'Saving…' : !saved ? 'Create draft' : published ? 'Save changes' : 'Save draft'}
        </button>
        {saved && !published ? (
          <button className="btn primary" type="button" disabled={Boolean(busy)} onClick={() => save(true)}>
            {busy === 'publish' ? 'Publishing…' : 'Publish'}
          </button>
        ) : null}
      </div>
    </form>
  );
}
