import { Bell, Info, Megaphone } from 'lucide-react';
import { useState } from 'react';

import { Dialog, ErrorNotice, ListCard, Pill, useToast } from '../components/ui.jsx';
import { useAnswer } from '../lib/answers.js';
import { ANNOUNCEMENT_STATE, number, when } from '../lib/format.js';
import { useView } from '../lib/route.js';

const COLUMNS = [{ label: 'Announcement' }, { label: 'Sent' }, { label: 'By' }, { label: 'Status' }];
const TITLE = 80;
const BODY = 1000;

const stateOf = (a) => (a.withdrawnAt ? 'withdrawn' : 'sent');
const membersText = (n) => (n === 1 ? '1 member' : `${number(n)} members`);

/** The "Announcements" workspace page: messages to every member. */
export function Announcements({ api, route, go }) {
  const view = useView(route, go);
  const [writing, setWriting] = useState(false);
  const [toast, say] = useToast();
  const list = useAnswer(api, 'announcements', { page: view.page }, { live: true });
  const data = list.data;
  const outdated = list.error?.code === 'database_outdated';
  const open = data?.announcements.find((a) => a.id === route.id);

  function done(message) {
    setWriting(false);
    go('/announcements');
    say(message);
  }

  return (
    <>
      <div className="row">
        <p className="muted" style={{ margin: 0 }}>
          Members get a notification and find it under the bell on Home.
        </p>
        <div className="spacer" />
        <button className="btn primary" type="button" disabled={!data} onClick={() => setWriting(true)}>
          <Megaphone size={16} aria-hidden="true" />
          New announcement
        </button>
      </div>
      {outdated ? (
        <div className="notice error" role="alert">
          <span>
            Announcements need a database update. Run <code>supabase/migrations/0013_announcements.sql</code> in the
            Supabase SQL Editor (New query → paste → Run), then try again.
          </span>
          <button className="link danger" type="button" onClick={list.reload}>
            Try again
          </button>
        </div>
      ) : (
        <ErrorNotice error={list.error} onRetry={list.reload} />
      )}
      <ListCard
        columns={COLUMNS}
        list={list}
        empty="Nothing has been announced yet."
        onPage={view.turn}
        rows={(data?.announcements ?? []).map((a) => (
          <tr key={a.id} className="clickable" onClick={() => go(view.path(a.id))}>
            <td>
              <div className="who">
                <div>
                  <b>{a.title}</b>
                  <small className="snippet">{a.body}</small>
                </div>
              </div>
            </td>
            <td className="nowrap">{when(a.sentAt)}</td>
            <td className="nowrap">{a.by ?? 'Former admin'}</td>
            <td>
              <Pill tone={ANNOUNCEMENT_STATE[stateOf(a)][1]}>{ANNOUNCEMENT_STATE[stateOf(a)][0]}</Pill>
            </td>
            <td className="acts">
              <button
                className="link"
                type="button"
                aria-label={`View ${a.title}`}
                onClick={(e) => {
                  e.stopPropagation();
                  go(view.path(a.id));
                }}
              >
                View
              </button>
            </td>
          </tr>
        ))}
      />
      {writing ? (
        <WriteDialog api={api} members={data?.members ?? 0} onClose={() => setWriting(false)} onDone={done} />
      ) : open ? (
        <ViewDialog key={open.id} api={api} announcement={open} onClose={() => go(view.path())} onDone={done} />
      ) : null}
      {toast}
    </>
  );
}

/** Write, then look at it as members will, then send. */
function WriteDialog({ api, members, onClose, onDone }) {
  // Named once per form, so the API sends it once however often it is asked.
  const [id] = useState(() => crypto.randomUUID());
  const [title, setTitle] = useState('');
  const [body, setBody] = useState('');
  const [checking, setChecking] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);
  const announcement = { id, title: title.trim(), body: body.trim() };

  function check(e) {
    e.preventDefault();
    if (!announcement.title) return setError(new Error('Write a title.'));
    if (!announcement.body) return setError(new Error('Write the announcement.'));
    setError(null);
    return setChecking(true);
  }

  async function send() {
    setBusy(true);
    setError(null);
    try {
      await api.sendAnnouncement(announcement);
      onDone(`“${announcement.title}” is sent.`);
    } catch (err) {
      setError(err);
      setBusy(false);
    }
  }

  if (checking) {
    return (
      <Dialog title="Check before sending" unsaved onClose={onClose}>
        <div className="section">
          <Preview {...announcement} />
          <div className="notice">
            <Info size={18} aria-hidden="true" />
            <span>
              This goes to {membersText(members)} and cannot be edited afterwards. You can withdraw it from the app, but
              a notification that has arrived stays on the phone.
            </span>
          </div>
          <ErrorNotice error={error} />
          <div className="actions">
            <button
              className="btn"
              type="button"
              disabled={busy}
              onClick={() => {
                setError(null);
                setChecking(false);
              }}
            >
              Back to editing
            </button>
            <button className="btn primary" type="button" disabled={busy} onClick={send}>
              {busy ? 'Sending…' : `Send to ${membersText(members)}`}
            </button>
          </div>
        </div>
      </Dialog>
    );
  }

  return (
    <Dialog title="New announcement" unsaved={Boolean(title || body)} onClose={onClose}>
      <form className="section" onSubmit={check}>
        <label className="field">
          Title
          <input
            className="input"
            placeholder="Maintenance on Saturday"
            maxLength={TITLE}
            value={title}
            onChange={(e) => setTitle(e.target.value)}
          />
        </label>
        <label className="field">
          Announcement
          <textarea
            className="input"
            rows={7}
            placeholder="What changes, when, and what members need to do."
            maxLength={BODY}
            value={body}
            onChange={(e) => setBody(e.target.value)}
          />
          <span className="hint">
            {number(body.length)} of {number(BODY)} characters. Write in English: every member sees the same text.
          </span>
        </label>
        <ErrorNotice error={error} />
        <div className="actions">
          <button className="btn" type="button" onClick={onClose}>
            Cancel
          </button>
          <button className="btn primary" type="submit">
            Preview
          </button>
        </div>
      </form>
    </Dialog>
  );
}

/** The notification and the page in the app, close to how phones show them. */
function Preview({ title, body }) {
  return (
    <>
      <div className="section" style={{ gap: 8 }}>
        <span className="small muted">Notification</span>
        <div className="phone-note">
          <span className="phone-icon" aria-hidden="true">
            <Bell size={14} />
          </span>
          <div>
            <b>{title}</b>
            <p className="snippet two-lines">{body}</p>
          </div>
        </div>
      </div>
      <div className="section" style={{ gap: 8 }}>
        <span className="small muted">In the app</span>
        <div className="card pad" style={{ background: 'var(--chrome)' }}>
          <b>{title}</b>
          <p className="written">{body}</p>
        </div>
      </div>
    </>
  );
}

function ViewDialog({ api, announcement: a, onClose, onDone }) {
  const [asking, setAsking] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);

  async function withdraw() {
    setBusy(true);
    setError(null);
    try {
      await api.withdrawAnnouncement(a.id);
      onDone(`“${a.title}” is withdrawn. Members no longer see it.`);
    } catch (err) {
      setError(err);
      setBusy(false);
      setAsking(false);
    }
  }

  return (
    <Dialog title="Announcement" onClose={onClose}>
      <div className="section">
        <div className="row small muted" style={{ gap: 10 }}>
          <Pill tone={ANNOUNCEMENT_STATE[stateOf(a)][1]}>{ANNOUNCEMENT_STATE[stateOf(a)][0]}</Pill>
          <span>
            Sent by {a.by ?? 'a former admin'} · {when(a.sentAt)}
            {a.withdrawnAt ? (
              <>
                <br />
                Withdrawn by {a.withdrawnBy ?? 'a former admin'} · {when(a.withdrawnAt)}
              </>
            ) : null}
          </span>
        </div>
        <div className="card pad" style={{ background: 'var(--chrome)' }}>
          <b>{a.title}</b>
          <p className="written">{a.body}</p>
        </div>
        <ErrorNotice error={error} />
        {asking ? (
          // Above the buttons, so a double click cannot answer it by accident.
          <div className="notice error confirm" role="alert">
            <span>Withdraw this? Members stop seeing it, and it can't be shown again.</span>
            <div className="spacer" />
            <button className="btn small" type="button" onClick={() => setAsking(false)}>
              Keep it
            </button>
            <button className="btn small danger" type="button" disabled={busy} onClick={withdraw}>
              {busy ? 'Withdrawing…' : 'Yes, withdraw'}
            </button>
          </div>
        ) : null}
        <div className="actions">
          {!a.withdrawnAt && !asking ? (
            <button className="link danger" type="button" onClick={() => setAsking(true)}>
              Withdraw
            </button>
          ) : null}
          <div className="spacer" />
          <button className="btn" type="button" onClick={onClose}>
            Close
          </button>
        </div>
      </div>
    </Dialog>
  );
}
