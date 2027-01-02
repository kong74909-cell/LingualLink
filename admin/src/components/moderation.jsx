import { Info } from 'lucide-react';
import { useState } from 'react';

import { DURATIONS, REASONS, WARNING_REASONS, date, durationLabel } from '../lib/format.js';
import { Dialog, ErrorNotice, Person } from './ui.jsx';

/**
 * The "Sanctions" dialog from the design. Suspending from a report passes
 * `reportId`, which also resolves that report.
 */
export function SuspendDialog({ api, user, reportId, defaultReason = 'harassment', onClose, onDone }) {
  const [reason, setReason] = useState(defaultReason);
  const [duration, setDuration] = useState('7d');
  const [note, setNote] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);

  async function submit(e) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const body = { reason, duration, ...(note.trim() ? { note: note.trim() } : {}), ...(reportId ? { reportId } : {}) };
      const result = await api.suspend(user.id, body);
      onDone(
        duration === 'permanent'
          ? `${user.displayName || 'The account'} is suspended permanently.`
          : `${user.displayName || 'The account'} is suspended until ${date(result?.endsAt)}.`,
      );
    } catch (err) {
      setError(err);
      setBusy(false);
    }
  }

  return (
    <Dialog title="Suspend account" onClose={onClose}>
      <form className="section" onSubmit={submit}>
        <Person name={user.displayName} sub={user.email} url={user.avatarUrl} />
        <label className="field">
          Reason
          <select className="input" value={reason} onChange={(e) => setReason(e.target.value)}>
            {Object.entries(REASONS).map(([code, r]) => (
              <option key={code} value={code}>
                {r.label}
              </option>
            ))}
          </select>
        </label>
        <fieldset className="field" style={{ border: 0, margin: 0, padding: 0 }}>
          <legend style={{ marginBottom: 8 }}>Duration</legend>
          <div className="segments">
            {DURATIONS.map((d) => (
              <button key={d.code} type="button" aria-pressed={duration === d.code} onClick={() => setDuration(d.code)}>
                {d.label}
              </button>
            ))}
          </div>
        </fieldset>
        <label className="field">
          Internal admin note
          <textarea
            className="input"
            placeholder="Add context for the moderation team"
            maxLength={1000}
            value={note}
            onChange={(e) => setNote(e.target.value)}
          />
        </label>
        <div className="notice">
          <Info size={18} aria-hidden="true" />
          <span>
            {duration === 'permanent'
              ? 'They will not be able to use LinguaLink until an admin lifts the suspension.'
              : `They can't match, call or change their profile for ${durationLabel(duration).toLowerCase()}.`}{' '}
            {reportId ? 'The report will be marked resolved.' : ''} The note is only seen by admins.
          </span>
        </div>
        <ErrorNotice error={error} />
        <div className="actions">
          <button className="btn" type="button" onClick={onClose}>
            Cancel
          </button>
          <button className="btn danger" type="submit" disabled={busy}>
            {busy ? 'Suspending…' : 'Confirm suspension'}
          </button>
        </div>
      </form>
    </Dialog>
  );
}

/**
 * Tells a member what they did wrong. Warning from a report passes `reportId`,
 * which also resolves that report.
 */
export function WarnDialog({ api, user, reportId, defaultReason = 'harassment', onClose, onDone }) {
  // Named once per form, so the API sends it once however often it is asked.
  const [id] = useState(() => crypto.randomUUID());
  const [reason, setReason] = useState(WARNING_REASONS.includes(defaultReason) ? defaultReason : 'other');
  const [message, setMessage] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);

  async function submit(e) {
    e.preventDefault();
    if (!message.trim()) {
      setError(new Error('Write what the member did.'));
      return;
    }
    setBusy(true);
    setError(null);
    try {
      await api.warn(user.id, { id, reason, message: message.trim(), ...(reportId ? { reportId } : {}) });
      onDone(`${user.displayName || 'The member'} has been warned.`);
    } catch (err) {
      setError(err);
      setBusy(false);
    }
  }

  return (
    <Dialog title="Issue warning" onClose={onClose}>
      <form className="section" onSubmit={submit}>
        <Person name={user.displayName} sub={user.email} url={user.avatarUrl} />
        <label className="field">
          Reason
          <select className="input" value={reason} onChange={(e) => setReason(e.target.value)}>
            {WARNING_REASONS.map((code) => (
              <option key={code} value={code}>
                {REASONS[code].label}
              </option>
            ))}
          </select>
        </label>
        <label className="field">
          Message to the member
          <textarea
            className="input"
            rows={5}
            placeholder="What they did, and what they need to do differently."
            maxLength={1000}
            value={message}
            onChange={(e) => setMessage(e.target.value)}
          />
          <span className="hint">The member reads this. Do not say who reported them.</span>
        </label>
        <div className="notice">
          <Info size={18} aria-hidden="true" />
          <span>
            It stays on their screen until they press “I understand”. The notification does not give the reason. A
            warning cannot be changed or taken back.{reportId ? ' The report will be marked resolved.' : ''}
          </span>
        </div>
        <ErrorNotice error={error} />
        <div className="actions">
          <button className="btn" type="button" onClick={onClose}>
            Cancel
          </button>
          <button className="btn primary" type="submit" disabled={busy}>
            {busy ? 'Sending…' : 'Send warning'}
          </button>
        </div>
      </form>
    </Dialog>
  );
}

export function LiftDialog({ api, user, onClose, onDone }) {
  const [note, setNote] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);

  async function submit(e) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      await api.lift(user.id, note.trim());
      onDone(`${user.displayName || 'The account'} can use LinguaLink again.`);
    } catch (err) {
      setError(err);
      setBusy(false);
    }
  }

  return (
    <Dialog title="Lift suspension" onClose={onClose}>
      <form className="section" onSubmit={submit}>
        <Person name={user.displayName} sub={user.email} url={user.avatarUrl} />
        <p className="muted" style={{ margin: 0 }}>
          They can match, call and edit their profile again straight away.
        </p>
        <label className="field">
          Note (optional)
          <textarea
            className="input"
            placeholder="Why is the suspension being lifted?"
            maxLength={1000}
            value={note}
            onChange={(e) => setNote(e.target.value)}
          />
        </label>
        <ErrorNotice error={error} />
        <div className="actions">
          <button className="btn" type="button" onClick={onClose}>
            Cancel
          </button>
          <button className="btn primary" type="submit" disabled={busy}>
            {busy ? 'Lifting…' : 'Lift suspension'}
          </button>
        </div>
      </form>
    </Dialog>
  );
}
