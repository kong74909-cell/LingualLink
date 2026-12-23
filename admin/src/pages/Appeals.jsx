import { Info } from 'lucide-react';
import { useState } from 'react';

import { Dialog, ErrorNotice, Pager, Person, Pill, Tabs, useLoad, useToast } from '../components/ui.jsx';
import { APPEAL_STATE, SANCTION_STATE, date, durationLabel, reasonLabel, when } from '../lib/format.js';

const EMPTY = {
  pending: 'No appeals are waiting.',
  approved: 'No approved appeals.',
  rejected: 'No rejected appeals.',
  all: 'No appeals yet.',
};

export function Appeals({ api, appealId, go }) {
  const [filter, setFilter] = useState('pending');
  const [page, setPage] = useState(1);
  const [toast, say] = useToast();
  const list = useLoad(() => api.appeals({ filter, page }), [filter, page]);
  const data = list.data;
  const counts = data?.counts;

  return (
    <>
      <div className="row">
        <Tabs
          label="Appeal status"
          value={filter}
          options={[
            { value: 'pending', label: 'Pending review', count: counts?.pending },
            { value: 'approved', label: 'Approved', count: counts?.approved },
            { value: 'rejected', label: 'Rejected', count: counts?.rejected },
            { value: 'all', label: 'All' },
          ]}
          onChange={(v) => {
            setFilter(v);
            setPage(1);
          }}
        />
      </div>
      {list.error?.code === 'database_outdated' ? (
        <div className="notice error" role="alert">
          <span>
            Appeals need a database update. Run <code>supabase/migrations/0010_appeals.sql</code> in the Supabase SQL
            Editor (New query → paste → Run), then try again.
          </span>
          <button className="link danger" type="button" onClick={list.reload}>
            Try again
          </button>
        </div>
      ) : (
        <ErrorNotice error={list.error} onRetry={list.reload} />
      )}
      <section className="card">
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th>Member</th>
                <th>Suspended for</th>
                <th>Duration</th>
                <th>Suspended</th>
                <th>Appeal sent</th>
                <th>Earlier suspensions</th>
                <th>Status</th>
                <th>Actions</th>
              </tr>
            </thead>
            <tbody>
              {data?.appeals.map((a) => (
                <tr key={a.id} className="clickable" onClick={() => go(`/appeals/${a.id}`)}>
                  <td>
                    <Person name={a.user.displayName} url={a.user.avatarUrl} />
                  </td>
                  <td>{reasonLabel(a.reason)}</td>
                  <td>{durationLabel(a.duration)}</td>
                  <td>{date(a.suspendedAt)}</td>
                  <td>{when(a.sentAt)}</td>
                  <td className={a.earlier ? 'strong' : undefined}>{a.earlier}</td>
                  <td>
                    <Pill tone={APPEAL_STATE[a.state][1]}>{APPEAL_STATE[a.state][0]}</Pill>
                  </td>
                  <td className="nowrap" onClick={(e) => e.stopPropagation()}>
                    <button className="link" type="button" onClick={() => go(`/appeals/${a.id}`)}>
                      {a.state === 'pending' ? 'Review' : 'View'}
                    </button>
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        {data && data.appeals.length === 0 ? <p className="empty">{EMPTY[filter]}</p> : null}
        {data ? <Pager page={data.page} pageSize={data.pageSize} total={data.total} onPage={setPage} /> : null}
        {!data && list.loading ? <p className="empty">Loading…</p> : null}
      </section>
      {appealId ? (
        <AppealDialog
          key={appealId}
          api={api}
          id={appealId}
          go={go}
          onClose={() => go('/appeals')}
          onDecided={(message) => {
            go('/appeals');
            say(message);
            list.reload();
          }}
        />
      ) : null}
      {toast}
    </>
  );
}

function AppealDialog({ api, id, go, onClose, onDecided }) {
  const { data: appeal, error, reload } = useLoad(() => api.appeal(id), [id]);
  const [reply, setReply] = useState('');
  const [busy, setBusy] = useState(false);
  const [failure, setFailure] = useState(null);
  const name = appeal?.user.displayName || 'The member';

  async function decide(decision) {
    setBusy(true);
    setFailure(null);
    try {
      await api.decideAppeal(id, decision, reply.trim());
      onDecided(
        decision === 'approved'
          ? `Appeal approved. ${name} can use LinguaLink again.`
          : 'Appeal rejected. The suspension stays in place.',
      );
    } catch (err) {
      setFailure(err);
      setBusy(false);
      // Decided by someone else, or the suspension is over by now.
      if (err.status === 409) reload();
    }
  }

  const suspension = appeal?.suspension;
  return (
    <Dialog title="Appeal detail" wide onClose={onClose}>
      <ErrorNotice error={error} onRetry={reload} />
      {!appeal ? (
        error ? null : <p className="muted">Loading…</p>
      ) : (
        <>
          <div className="row">
            <Pill tone={APPEAL_STATE[appeal.state][1]}>{APPEAL_STATE[appeal.state][0]}</Pill>
            <span className="small muted">Sent {when(appeal.sentAt)}</span>
          </div>
          <div className="section">
            <h3>What {name} says</h3>
            <p style={{ margin: 0, whiteSpace: 'pre-wrap', overflowWrap: 'anywhere' }}>{appeal.message}</p>
          </div>
          <div className="two" style={{ gap: 12 }}>
            <div className="card pad section" style={{ background: 'var(--chrome)' }}>
              <span className="small muted">Suspension</span>
              <b>
                {reasonLabel(suspension.reason, false)} · {durationLabel(suspension.duration)}
              </b>
              <span className="small muted">
                {date(suspension.createdAt)} by {suspension.by ?? 'a former admin'}
                {suspension.liftedAt
                  ? ` · lifted ${date(suspension.liftedAt)}`
                  : suspension.endsAt
                    ? ` · ends ${when(suspension.endsAt)}`
                    : ' · no end date'}
              </span>
              <span className={suspension.note ? undefined : 'small muted'} style={{ overflowWrap: 'anywhere' }}>
                {suspension.note ? `“${suspension.note}”` : 'No internal note.'}
              </span>
              {suspension.reportId ? (
                <button className="link" type="button" style={{ justifySelf: 'start' }} onClick={() => go(`/reports/${suspension.reportId}`)}>
                  Open the report →
                </button>
              ) : null}
            </div>
            <div className="card pad section" style={{ background: 'var(--chrome)' }}>
              <span className="small muted">Member</span>
              <Person name={appeal.user.displayName} sub={appeal.user.country} url={appeal.user.avatarUrl} />
              <span className="small muted">
                {appeal.user.reportsAgainst} report{appeal.user.reportsAgainst === 1 ? '' : 's'} in total · blocked by{' '}
                {appeal.user.blockedBy}
              </span>
              <button className="link" type="button" style={{ justifySelf: 'start' }} onClick={() => go(`/users/${appeal.user.id}`)}>
                View member →
              </button>
            </div>
          </div>
          <div className="section">
            <h3>Earlier suspensions</h3>
            {appeal.earlier.length === 0 ? (
              <p className="muted" style={{ margin: 0 }}>
                None. This was the first one.
              </p>
            ) : (
              <ul className="list">
                {appeal.earlier.map((s) => (
                  <li key={s.id}>
                    <span>
                      {reasonLabel(s.reason)} · {durationLabel(s.duration)} ·{' '}
                      <span className="muted">
                        {date(s.createdAt)}
                        {s.appeal === 'approved' || s.appeal === 'rejected' ? ` · appeal ${s.appeal}` : ''}
                      </span>
                    </span>
                    <Pill tone={SANCTION_STATE[s.state][1]}>{SANCTION_STATE[s.state][0]}</Pill>
                  </li>
                ))}
              </ul>
            )}
          </div>
          {appeal.state === 'pending' ? (
            <>
              <label className="field">
                Reply to the member (optional)
                <textarea
                  className="input"
                  placeholder="Why did you decide this?"
                  maxLength={1000}
                  value={reply}
                  onChange={(e) => setReply(e.target.value)}
                />
              </label>
              <div className="notice">
                <Info size={18} aria-hidden="true" />
                <span>
                  Approving lifts the suspension straight away. If you reject, {name} sees your reply in the app and
                  cannot appeal this suspension again, so leave out who reported them.
                </span>
              </div>
            </>
          ) : (
            <div className="section">
              <h3>Decision</h3>
              {appeal.state === 'closed' ? (
                <p className="muted" style={{ margin: 0 }}>
                  None needed. The suspension ended, was lifted or was replaced before anyone decided.
                </p>
              ) : (
                <>
                  <p style={{ margin: 0 }}>
                    {APPEAL_STATE[appeal.state][0]} by {appeal.reviewer ?? 'a former admin'}, {when(appeal.reviewedAt)}
                  </p>
                  <p className={appeal.reply ? undefined : 'muted'} style={{ margin: 0, overflowWrap: 'anywhere' }}>
                    {appeal.reply ? `“${appeal.reply}”` : 'No reply was written.'}
                  </p>
                </>
              )}
            </div>
          )}
          <ErrorNotice error={failure} />
          {appeal.state === 'pending' ? (
            <div className="actions">
              <button className="btn danger" type="button" disabled={busy} onClick={() => decide('rejected')}>
                Reject appeal
              </button>
              <button className="btn primary" type="button" disabled={busy} onClick={() => decide('approved')}>
                Approve and lift suspension
              </button>
            </div>
          ) : null}
        </>
      )}
    </Dialog>
  );
}
