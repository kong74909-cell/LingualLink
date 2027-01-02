import { Lock } from 'lucide-react';
import { useState } from 'react';

import { AppealList } from '../components/AppealList.jsx';
import { SuspendDialog, WarnDialog } from '../components/moderation.jsx';
import {
  Dialog, ErrorNotice, ListCard, Loading, Person, Pill, SortedListError, Tabs, useLoad, useToast,
} from '../components/ui.jsx';
import { useAnswer } from '../lib/answers.js';
import { ACTIONS, EXCHANGES, PRIORITY, REPORT_STATUS, date, duration, reasonLabel, when } from '../lib/format.js';
import { useView } from '../lib/route.js';

const DONE = {
  reviewing: 'Report marked in review.',
  resolved: 'Report resolved.',
  dismissed: 'Report dismissed.',
  open: 'Report reopened.',
};

const COLUMNS = [
  { key: 'reason', label: 'Report' },
  { key: 'priority', label: 'Priority', desc: true },
  { label: 'Description' },
  { key: 'received', label: 'Received', desc: true },
  { key: 'status', label: 'Status' },
];

// The usual choice first.
const FILTERS = { status: ['open', 'resolved', 'dismissed', 'all'], priority: ['', 'high', 'medium', 'low'] };

export function Reports({ api, route, go, openReports, pendingAppeals }) {
  const isAppeal = route.params.type === 'appeals';
  const List = isAppeal ? AppealList : ReportList;
  return (
    <List api={api} route={route} go={go}>
      <Tabs
        label="Feedback type"
        value={isAppeal ? 'appeals' : 'reports'}
        options={[
          { value: 'reports', label: 'Reports', count: openReports === undefined ? undefined : `${openReports} open` },
          { value: 'appeals', label: 'Appeals', count: pendingAppeals === undefined ? undefined : `${pendingAppeals} pending` },
        ]}
        onChange={(type) => go(type === 'appeals' ? '/reports?type=appeals' : '/reports')}
      />
    </List>
  );
}

function ReportList({ api, route, go, children }) {
  const view = useView(route, go, { filters: FILTERS, columns: COLUMNS });
  const [toast, say] = useToast();
  const list = useAnswer(
    api,
    'reports',
    { status: view.status, priority: view.priority, page: view.page, ...view.sort.params },
    { live: true },
  );
  const [busy, setBusy] = useState(null);
  const [error, setError] = useState(null);

  async function quick(report, next) {
    setBusy(report.id);
    setError(null);
    try {
      await api.setReportStatus(report.id, next);
      say(DONE[next]);
    } catch (err) {
      setError(err);
    } finally {
      setBusy(null);
    }
  }

  const data = list.data;
  const counts = data?.counts;
  return (
    <>
      <div className="row">
        {children}
        <div className="spacer" />
        <select
          className="input compact"
          aria-label="Report status"
          value={view.status}
          onChange={(e) => view.choose({ status: e.target.value })}
        >
          <option value="open">Open reports{counts ? ` (${counts.open})` : ''}</option>
          <option value="resolved">Resolved{counts ? ` (${counts.resolved})` : ''}</option>
          <option value="dismissed">Dismissed{counts ? ` (${counts.dismissed})` : ''}</option>
          <option value="all">All reports</option>
        </select>
        <select
          className="input compact"
          aria-label="Priority"
          value={view.priority}
          onChange={(e) => view.choose({ priority: e.target.value })}
        >
          <option value="">All priorities</option>
          <option value="high">High</option>
          <option value="medium">Medium</option>
          <option value="low">Low</option>
        </select>
      </div>
      <SortedListError list={list} sort={view.sort} />
      <ErrorNotice error={error} />
      <ListCard
        columns={COLUMNS}
        sort={view.sort}
        list={list}
        empty={view.status === 'open' && !view.priority ? 'No open reports. Nice and quiet.' : 'No reports here.'}
        onPage={view.turn}
        rows={(data?.reports ?? []).map((r) => {
          const closed = r.status === 'resolved' || r.status === 'dismissed';
          return (
            <tr key={r.id} className="clickable" onClick={() => go(view.path(r.id))}>
              <td>
                <div className="strong">{reasonLabel(r.reason)}</div>
                <div className="small">
                  {r.reporter.id ? r.reporter.displayName || 'Member' : 'Deleted account'} → {r.reported.displayName || 'Member'}
                </div>
              </td>
              <td>
                <Pill tone={PRIORITY[r.priority][1]}>{PRIORITY[r.priority][0]}</Pill>
              </td>
              <td>
                <span className="clip">{r.details || 'No details given.'}</span>
              </td>
              <td>{when(r.createdAt)}</td>
              <td>
                <Pill tone={REPORT_STATUS[r.status][1]}>{REPORT_STATUS[r.status][0]}</Pill>
              </td>
              <td className="acts" onClick={(e) => e.stopPropagation()}>
                <button className="link" type="button" onClick={() => go(view.path(r.id))}>
                  View details
                </button>
                {closed ? null : (
                  <>
                    <button className="link" type="button" disabled={busy === r.id} onClick={() => quick(r, 'resolved')}>
                      Resolve
                    </button>
                    <button className="link danger" type="button" disabled={busy === r.id} onClick={() => quick(r, 'dismissed')}>
                      Dismiss
                    </button>
                  </>
                )}
              </td>
            </tr>
          );
        })}
      />
      {route.id ? (
        // A window for each report, so one can never be decided while another is on screen.
        <ReportDialog
          key={route.id}
          api={api}
          id={route.id}
          go={go}
          onClose={() => go(view.path())}
          onChanged={say}
        />
      ) : null}
      {toast}
    </>
  );
}

function ReportDialog({ api, id, go, onClose, onChanged }) {
  const { data: report, error, reload } = useLoad(() => api.report(id), [id]);
  const [note, setNote] = useState('');
  const [busy, setBusy] = useState(false);
  const [failure, setFailure] = useState(null);
  const [action, setAction] = useState(null);

  async function setStatus(next) {
    setBusy(true);
    setFailure(null);
    try {
      await api.setReportStatus(id, next, next === 'resolved' || next === 'dismissed' ? note.trim() : '');
      setNote('');
      reload();
      onChanged(DONE[next]);
    } catch (err) {
      setFailure(err);
    } finally {
      setBusy(false);
    }
  }

  if (action && report) {
    const ActionDialog = action === 'warn' ? WarnDialog : SuspendDialog;
    return (
      <ActionDialog
        api={api}
        user={report.reported}
        reportId={report.id}
        defaultReason={report.reason}
        onClose={() => setAction(null)}
        onDone={(message) => {
          setAction(null);
          reload();
          onChanged(message);
        }}
      />
    );
  }

  const closed = report && (report.status === 'resolved' || report.status === 'dismissed');
  const session = report?.session;
  return (
    <Dialog title="Report detail" wide onClose={onClose}>
      <ErrorNotice error={error} onRetry={reload} />
      {!report ? (
        error ? null : <Loading />
      ) : (
        <>
          <div className="row">
            <Pill tone={PRIORITY[report.priority][1]}>{PRIORITY[report.priority][0]}</Pill>
            <Pill tone={REPORT_STATUS[report.status][1]}>{REPORT_STATUS[report.status][0]}</Pill>
            <span className="small muted">Received {when(report.createdAt)}</span>
          </div>
          <div className="section">
            <h3>{reasonLabel(report.reason, false)}</h3>
            <p style={{ margin: 0, whiteSpace: 'pre-wrap' }} className={report.details ? undefined : 'muted'}>
              {report.details || 'The reporter did not add any details.'}
            </p>
          </div>
          <div className="two" style={{ gap: 12 }}>
            <div className="card pad section" style={{ background: 'var(--chrome)' }}>
              <span className="small muted">Reported member</span>
              <Person
                name={report.reported.displayName}
                sub={report.reported.country}
                url={report.reported.avatarUrl}
              />
              <span className="small muted">
                {report.reported.reportsAgainst} report{report.reported.reportsAgainst === 1 ? '' : 's'} in total ·
                blocked by {report.reported.blockedBy} ·{' '}
                {report.reported.warnings === null
                  ? ''
                  : `${report.reported.warnings} warning${report.reported.warnings === 1 ? '' : 's'} · `}
                {report.reported.sanctions} past suspension
                {report.reported.sanctions === 1 ? '' : 's'}
              </span>
              <div className="row">
                {report.reported.status === 'suspended' ? (
                  <Pill tone="danger">
                    {report.reported.suspendedUntil ? `Suspended to ${date(report.reported.suspendedUntil)}` : 'Suspended'}
                  </Pill>
                ) : (
                  <Pill tone="lime">Active</Pill>
                )}
                <button className="link" type="button" onClick={() => go(`/users/${report.reported.id}`)}>
                  View member →
                </button>
              </div>
            </div>
            <div className="card pad section" style={{ background: 'var(--chrome)' }}>
              <span className="small muted">Reported by</span>
              {report.reporter.id ? (
                <>
                  <Person
                    name={report.reporter.displayName}
                    sub={report.reporter.country}
                    url={report.reporter.avatarUrl}
                  />
                  <span className="small muted">
                    {report.reporter.reportsMade} report{report.reporter.reportsMade === 1 ? '' : 's'} made ·{' '}
                    {report.reporter.blockedReported ? 'blocked this member' : 'did not block this member'}
                  </span>
                  <button className="link" type="button" style={{ justifySelf: 'start' }} onClick={() => go(`/users/${report.reporter.id}`)}>
                    View member →
                  </button>
                </>
              ) : (
                <>
                  <b>Deleted account</b>
                  <span className="small muted">
                    They deleted their account after making this report. You can still decide it.
                  </span>
                </>
              )}
            </div>
          </div>
          <div className="section">
            <h3>The call</h3>
            {session ? (
              <dl className="facts">
                <dt>When</dt>
                <dd>{when(session.startedAt)}</dd>
                <dt>Length</dt>
                <dd>{duration(session.startedAt, session.endedAt) ?? 'Still running or not recorded'}</dd>
                <dt>Type</dt>
                <dd>{EXCHANGES[session.exchangeType] ?? session.exchangeType}</dd>
                <dt>Languages</dt>
                <dd>{session.languages.join(' ↔ ') || '—'}</dd>
                {session.lesson ? (
                  <>
                    <dt>Mission</dt>
                    <dd>{session.lesson}</dd>
                  </>
                ) : null}
              </dl>
            ) : (
              <p className="muted" style={{ margin: 0 }}>
                The call record is no longer available.
              </p>
            )}
            <div className="notice">
              <Lock size={18} aria-hidden="true" />
              <span>
                Chat, audio and video are never recorded, so admins only see who talked, when and in which languages.
              </span>
            </div>
          </div>
          {report.otherReports.length ? (
            <div className="section">
              <h3>Other reports about {report.reported.displayName || 'this member'}</h3>
              <ul className="list">
                {report.otherReports.map((o) => (
                  <li key={o.id}>
                    <span>
                      {reasonLabel(o.reason)} · <span className="muted">{date(o.createdAt)}</span>
                    </span>
                    <div className="row">
                      <Pill tone={REPORT_STATUS[o.status][1]}>{REPORT_STATUS[o.status][0]}</Pill>
                      <button className="link" type="button" onClick={() => go(`/reports/${o.id}`)}>
                        Open →
                      </button>
                    </div>
                  </li>
                ))}
              </ul>
            </div>
          ) : null}
          {report.history.length || closed ? (
            <div className="section">
              <h3>History</h3>
              <ul className="list">
                {report.history.map((h, i) => (
                  <li key={i}>
                    <span>
                      {ACTIONS[h.action]?.label ?? h.action} by {h.admin ?? 'a former admin'}
                      {h.details?.note ? ` · “${h.details.note}”` : ''}
                    </span>
                    <span className="small muted">{when(h.at)}</span>
                  </li>
                ))}
              </ul>
              {closed && report.resolutionNote ? (
                <p className="small muted" style={{ margin: 0 }}>
                  Decision note: {report.resolutionNote}
                </p>
              ) : null}
            </div>
          ) : null}
          {closed ? null : (
            <label className="field">
              Decision note (optional)
              <textarea
                className="input"
                placeholder="What did you decide, and why? Only admins see this."
                maxLength={1000}
                value={note}
                onChange={(e) => setNote(e.target.value)}
              />
            </label>
          )}
          <ErrorNotice error={failure} />
          <div className="actions">
            {closed ? (
              <button className="btn" type="button" disabled={busy} onClick={() => setStatus('open')}>
                Reopen
              </button>
            ) : (
              <>
                {report.status === 'open' ? (
                  <button className="btn" type="button" disabled={busy} onClick={() => setStatus('reviewing')}>
                    Mark in review
                  </button>
                ) : null}
                {report.reported.status === 'suspended' || report.reported.role === 'admin' ? null : (
                  <>
                    {report.reported.warnings === null ? null : (
                      <button className="btn" type="button" disabled={busy} onClick={() => setAction('warn')}>
                        Warn member
                      </button>
                    )}
                    <button className="btn danger" type="button" disabled={busy} onClick={() => setAction('suspend')}>
                      Suspend member
                    </button>
                  </>
                )}
                <button className="btn" type="button" disabled={busy} onClick={() => setStatus('dismissed')}>
                  Dismiss
                </button>
                <button className="btn primary" type="button" disabled={busy} onClick={() => setStatus('resolved')}>
                  Resolve
                </button>
              </>
            )}
          </div>
        </>
      )}
    </Dialog>
  );
}
