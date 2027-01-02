import { Bell, ChevronDown, CirclePause, Info, RotateCcw, Type } from 'lucide-react';
import { useState } from 'react';

import { Avatar, Dialog, ErrorNotice, Loading, Pill, Tabs, useToast } from '../components/ui.jsx';
import { useAnswer } from '../lib/answers.js';
import { number, when } from '../lib/format.js';

const MESSAGE = 300;

const count = (n, one, many) => (n === 1 ? `1 ${one}` : `${number(n)} ${many}`);

export function Settings({ api, admin, preferences }) {
  const { values, update, temporary, reset } = preferences;
  const name = admin.displayName || admin.email;
  return (
    <div className="settings">
      <section className="card pad profile-card" aria-label="My profile">
        <Avatar name={name} url={admin.avatarUrl} big />
        <div className="profile-details">
          <div className="row"><h2>{name}</h2><Pill tone="lime">Administrator</Pill></div>
          {admin.displayName && <span className="muted">{admin.email}</span>}
        </div>
        <label className="field">
          Sidebar name
          <input className="input" placeholder={name} maxLength={40} value={values.nickname}
            onChange={(e) => update({ nickname: e.target.value })} />
        </label>
      </section>
      <div className="preferences-grid">
        <section className="card pad preferences-card">
          <h2><Type aria-hidden="true" size={20} /> Appearance</h2>
          <label className="setting-row">
            Font
            <select className="input compact" value={values.font} onChange={(e) => update({ font: e.target.value })}>
              <option value="inter">Inter</option>
              <option value="system">System default</option>
            </select>
          </label>
          <div className="setting-row">
            Text size
            <Tabs label="Text size" value={values.size} onChange={(size) => update({ size })}
              options={[
                { value: 'small', label: 'Small' },
                { value: 'standard', label: 'Default' },
                { value: 'large', label: 'Large' },
              ]} />
          </div>
        </section>
        <section className="card pad preferences-card">
          <h2><Bell aria-hidden="true" size={20} /> Notifications</h2>
          {['reports', 'appeals'].map((key) => (
            <label key={key} className="setting-row">
              {key === 'reports' ? 'Open reports' : 'Pending appeals'}
              <input type="checkbox" role="switch" checked={values[key]}
                onChange={(e) => update({ [key]: e.target.checked })} />
            </label>
          ))}
          <span className="small muted">Selected counts add up in the Feedback &amp; Reports badge. It refreshes every minute while the panel is visible.</span>
        </section>
      </div>
      <div className="row settings-footer">
        {temporary
          ? <span role="alert" className="tone-bad">Browser storage is unavailable. Changes last until you reload.</span>
          : <span className="small muted">Personal preferences save automatically for your account in this browser.</span>}
        <button className="link" type="button" onClick={reset}>
          <RotateCcw size={14} aria-hidden="true" /> Reset preferences
        </button>
      </div>
      <PlatformSettings api={api} />
    </div>
  );
}

function PlatformSettings({ api }) {
  const matching = useAnswer(api, 'matching');
  const [toast, say] = useToast();
  const outdated = matching.error?.code === 'database_outdated';

  return (
    <details className="card platform-settings">
      <summary>
        <CirclePause size={20} aria-hidden="true" />
        <div>
          <h2>Partner matching</h2>
          <span className="small muted">Changes here affect all members immediately.</span>
        </div>
        {matching.data && <Pill tone={matching.data.paused ? 'danger' : 'lime'}>
          {matching.data.paused ? 'Paused' : 'On'}
        </Pill>}
        <ChevronDown size={18} aria-hidden="true" />
      </summary>
      {outdated ? (
        <div className="notice error" role="alert">
          <span>
            Pausing needs a database update. Run <code>supabase/migrations/0017_matching_pause.sql</code> in the
            Supabase SQL Editor (New query → paste → Run), then try again.
          </span>
          <button className="link danger" type="button" onClick={matching.reload}>
            Try again
          </button>
        </div>
      ) : (
        <ErrorNotice error={matching.error} onRetry={matching.reload} />
      )}
      {matching.data ? (
        // A change starts the form afresh, also one that another admin made.
        <Matching
          key={matching.data.changedAt}
          api={api}
          now={matching.data}
          onRefresh={matching.reload}
          onDone={(message) => {
            say(message);
            matching.reload();
          }}
        />
      ) : matching.loading ? (
        <Loading />
      ) : null}
      {toast}
    </details>
  );
}

function Matching({ api, now, onRefresh, onDone }) {
  const saved = now.message ?? '';
  const [message, setMessage] = useState(saved);
  const [asking, setAsking] = useState(null); // 'pause', 'message' or 'resume'
  const text = message.trim();

  function ask(what) {
    setAsking(what);
    // The numbers in the question should be the ones of this moment.
    onRefresh();
  }

  return (
    <section className="section matching-form" aria-label="Matching">
      {now.changedAt ? (
        <span className="small muted">
          {now.paused ? 'Changed' : 'Resumed'} by {now.changedBy ?? 'a former admin'} · {when(now.changedAt)}
        </span>
      ) : null}
      <p className="muted" style={{ margin: 0 }}>
        {now.paused
          ? 'Nobody can start a new match. Calls that were going on continue.'
          : 'Pausing stops new matches. Calls already in progress continue.'}
      </p>
      <dl className="facts">
        <dt>Calls going on</dt>
        <dd>{number(now.calls)}</dd>
        <dt>Searching</dt>
        <dd>{number(now.searching)}</dd>
      </dl>
      <label className="field">
        Message for members
        <textarea
          className="input"
          rows={3}
          maxLength={MESSAGE}
          placeholder={now.standardMessage}
          value={message}
          onChange={(e) => setMessage(e.target.value)}
        />
        <span className="hint">
          {number(message.length)} of {number(MESSAGE)} characters. Shown on Match while matching is paused. Write in
          English: every member sees the same text. Leave it empty for the standard message.
        </span>
      </label>
      <div className="actions">
        {now.paused ? (
          <>
            <button className="btn" type="button" disabled={text === saved} onClick={() => ask('message')}>
              Change message
            </button>
            <button className="btn primary" type="button" onClick={() => ask('resume')}>
              Resume matching
            </button>
          </>
        ) : (
          <button className="btn danger" type="button" onClick={() => ask('pause')}>
            Pause matching
          </button>
        )}
      </div>
      {asking ? (
        <Confirm api={api} now={now} what={asking} text={text} onClose={() => setAsking(null)} onDone={onDone} />
      ) : null}
    </section>
  );
}

const QUESTIONS = {
  pause: { title: 'Pause matching?', button: 'Pause matching', busy: 'Pausing…', done: 'Matching is paused.' },
  message: { title: 'Change the message?', button: 'Change message', busy: 'Saving…', done: 'The message is changed.' },
  resume: { title: 'Resume matching?', button: 'Resume matching', busy: 'Resuming…', done: 'Members can match again.' },
};

/** Says what will happen, and shows what members will read, before saving. */
function Confirm({ api, now, what, text, onClose, onDone }) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);
  const question = QUESTIONS[what];

  async function save() {
    setBusy(true);
    setError(null);
    try {
      await api.setMatching(what === 'resume' ? { paused: false } : { paused: true, message: text });
      onClose();
      onDone(question.done);
    } catch (err) {
      setError(err);
      setBusy(false);
    }
  }

  return (
    <Dialog title={question.title} onClose={onClose}>
      <div className="section">
        {what === 'resume' ? (
          <p style={{ margin: 0 }}>Members can start new matches straight away, and the message disappears.</p>
        ) : (
          <div className="section" style={{ gap: 8 }}>
            <span className="small muted">On Match in the app</span>
            <div className="phone-note">
              <span className="phone-icon" aria-hidden="true">
                <CirclePause size={14} />
              </span>
              <div>
                <b>Matching is paused</b>
                <p className="written">{text || now.standardMessage}</p>
              </div>
            </div>
          </div>
        )}
        {what === 'pause' ? (
          <div className="notice">
            <Info size={18} aria-hidden="true" />
            <span>
              {now.searching
                ? `${count(now.searching, 'member who is searching is', 'members who are searching are')} stopped and told why. `
                : 'Nobody is searching right now. '}
              {now.calls
                ? `${count(now.calls, 'call goes', 'calls go')} on until the members hang up.`
                : 'No call is going on.'}
            </span>
          </div>
        ) : null}
        <ErrorNotice error={error} />
        <div className="actions">
          <button className="btn" type="button" disabled={busy} onClick={onClose}>
            Cancel
          </button>
          <button className={what === 'pause' ? 'btn danger' : 'btn primary'} type="button" disabled={busy} onClick={save}>
            {busy ? question.busy : question.button}
          </button>
        </div>
      </div>
    </Dialog>
  );
}
