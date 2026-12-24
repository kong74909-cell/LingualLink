import { useState } from 'react';

import { LiftDialog, SuspendDialog, WarnDialog } from '../components/moderation.jsx';
import { Avatar, Dialog, ErrorNotice, Pager, Person, Pill, Tabs, useLoad, useToast } from '../components/ui.jsx';
import { PRIORITY, REPORT_STATUS, SANCTION_STATE, date, durationLabel, reasonLabel, when } from '../lib/format.js';

const FILTERS = [
  { value: 'all', label: 'All' },
  { value: 'active', label: 'Active' },
  { value: 'suspended', label: 'Suspended' },
  { value: 'admins', label: 'Admins' },
];

export function StatusPill({ user }) {
  if (user.status === 'suspended') {
    return <Pill tone="danger">{user.suspendedUntil ? `Suspended to ${date(user.suspendedUntil)}` : 'Suspended'}</Pill>;
  }
  return <Pill tone="lime">Active</Pill>;
}

export function Users({ api, query, userId, go }) {
  const [filter, setFilter] = useState('all');
  const [page, setPage] = useState(1);
  const [search, setSearch] = useState(query ?? '');
  const [action, setAction] = useState(null);
  const [toast, say] = useToast();
  const list = useLoad(() => api.users({ q: query, filter, page }), [query, filter, page]);
  const suffix = query ? `?q=${encodeURIComponent(query)}` : '';

  function done(message) {
    setAction(null);
    say(message);
    list.reload();
  }

  function onSearch(e) {
    e.preventDefault();
    setPage(1);
    go(search.trim() ? `/users?q=${encodeURIComponent(search.trim())}` : '/users');
  }

  const data = list.data;
  return (
    <>
      <div className="row">
        <Tabs
          label="Filter members"
          value={filter}
          options={FILTERS}
          onChange={(v) => {
            setFilter(v);
            setPage(1);
          }}
        />
        <div className="spacer" />
        <form className="row" onSubmit={onSearch} role="search">
          <input
            className="input"
            style={{ width: 280 }}
            type="search"
            aria-label="Search by name or email"
            placeholder="Search by name or email"
            value={search}
            onChange={(e) => setSearch(e.target.value)}
          />
          <button className="btn" type="submit">
            Search
          </button>
        </form>
      </div>
      <ErrorNotice error={list.error} onRetry={list.reload} />
      <section className="card">
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th>Member</th>
                <th>Learning</th>
                <th>Role</th>
                <th>Status</th>
                <th>Open reports</th>
                <th>Warnings</th>
                <th>Joined</th>
                <th>Actions</th>
              </tr>
            </thead>
            <tbody>
              {data?.users.map((u) => (
                <tr key={u.id} className="clickable" onClick={() => go(`/users/${u.id}${suffix}`)}>
                  <td>
                    <Person name={u.displayName} sub={u.email} url={u.avatarUrl} />
                  </td>
                  <td>{u.learning.length ? u.learning.join(', ') : u.onboarded ? '—' : 'Not onboarded'}</td>
                  <td>{u.role === 'admin' ? 'Admin' : 'Learner'}</td>
                  <td>
                    <StatusPill user={u} />
                  </td>
                  <td className={u.openReports ? 'strong' : undefined}>{u.openReports}</td>
                  <td className={u.warnings ? 'strong' : undefined}>{u.warnings ?? '—'}</td>
                  <td>{date(u.joinedAt)}</td>
                  <td className="nowrap" onClick={(e) => e.stopPropagation()}>
                    <button className="link" type="button" onClick={() => go(`/users/${u.id}${suffix}`)}>
                      View
                    </button>
                    {u.role === 'admin' ? null : u.status === 'suspended' ? (
                      <button className="link" type="button" onClick={() => setAction({ kind: 'lift', user: u })}>
                        Lift
                      </button>
                    ) : (
                      <button className="link danger" type="button" onClick={() => setAction({ kind: 'suspend', user: u })}>
                        Suspend
                      </button>
                    )}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        {data && data.users.length === 0 ? (
          <p className="empty">{query ? `No members match "${query}".` : 'No members here.'}</p>
        ) : null}
        {data ? <Pager page={data.page} pageSize={data.pageSize} total={data.total} onPage={setPage} /> : null}
        {!data && list.loading ? <p className="empty">Loading…</p> : null}
      </section>
      {userId ? (
        <UserDialog
          api={api}
          id={userId}
          go={go}
          onClose={() => go(`/users${suffix}`)}
          onChanged={(message) => {
            say(message);
            list.reload();
          }}
        />
      ) : null}
      {action?.kind === 'suspend' ? (
        <SuspendDialog api={api} user={action.user} onClose={() => setAction(null)} onDone={done} />
      ) : null}
      {action?.kind === 'lift' ? (
        <LiftDialog api={api} user={action.user} onClose={() => setAction(null)} onDone={done} />
      ) : null}
      {toast}
    </>
  );
}

function UserDialog({ api, id, go, onClose, onChanged }) {
  const { data: user, error, reload } = useLoad(() => api.user(id), [id]);
  const [action, setAction] = useState(null);

  function done(message) {
    setAction(null);
    reload();
    onChanged(message);
  }

  if (action === 'suspend') {
    return <SuspendDialog api={api} user={user} onClose={() => setAction(null)} onDone={done} />;
  }
  if (action === 'warn') {
    return <WarnDialog api={api} user={user} onClose={() => setAction(null)} onDone={done} />;
  }
  if (action === 'lift') {
    return <LiftDialog api={api} user={user} onClose={() => setAction(null)} onDone={done} />;
  }

  return (
    <Dialog title="Member details" wide onClose={onClose}>
      <ErrorNotice error={error} onRetry={reload} />
      {!user ? (
        error ? null : <p className="muted">Loading…</p>
      ) : (
        <>
          <div className="row">
            <Avatar name={user.displayName} url={user.avatarUrl} big />
            <div>
              <h3>{user.displayName || 'Unnamed member'}</h3>
              <span className="muted">{user.email}</span>
            </div>
            <div className="spacer" />
            <StatusPill user={user} />
          </div>
          <div className="stats">
            <div>
              <b>{user.stats.sessions}</b>
              <span>Calls</span>
            </div>
            <div>
              <b>{user.stats.reportsAgainst}</b>
              <span>Reports against</span>
            </div>
            <div>
              <b>{user.stats.reportsMade}</b>
              <span>Reports made</span>
            </div>
            <div>
              <b>{user.stats.blockedBy}</b>
              <span>Blocked by</span>
            </div>
          </div>
          <dl className="facts">
            <dt>Role</dt>
            <dd>{user.role === 'admin' ? 'Admin' : 'Learner'}</dd>
            <dt>Country</dt>
            <dd>{user.country || '—'}</dd>
            <dt>Age</dt>
            <dd>{user.age ?? '—'}</dd>
            <dt>Speaks</dt>
            <dd>{user.speaks.map((l) => `${l.name} (${l.level})`).join(', ') || '—'}</dd>
            <dt>Learning</dt>
            <dd>{user.learning.map((l) => `${l.name} (${l.level})`).join(', ') || '—'}</dd>
            <dt>Joined</dt>
            <dd>{date(user.joinedAt)}</dd>
            <dt>Last sign-in</dt>
            <dd>{when(user.lastSignInAt)}</dd>
            {user.bio ? (
              <>
                <dt>Bio</dt>
                <dd>{user.bio}</dd>
              </>
            ) : null}
          </dl>
          <div className="section">
            <h3>Warnings{user.warnings?.length ? ` (${user.warnings.length})` : ''}</h3>
            {!user.warnings ? (
              <div className="notice error" role="alert">
                <span>
                  Warnings need a database update. Run <code>supabase/migrations/0014_warnings.sql</code> in the Supabase
                  SQL Editor (New query → paste → Run), then open this member again.
                </span>
              </div>
            ) : user.warnings.length === 0 ? (
              <p className="muted" style={{ margin: 0 }}>
                Never warned.
              </p>
            ) : (
              <ul className="list">
                {user.warnings.map((w) => (
                  <li key={w.id}>
                    <div>
                      <b>{reasonLabel(w.reason)}</b>
                      <div className="small written" style={{ margin: '2px 0' }}>
                        {w.message}
                      </div>
                      <div className="small muted">
                        {when(w.sentAt)} by {w.by ?? 'a former admin'}
                      </div>
                    </div>
                    <div className="row">
                      {w.acknowledgedAt ? (
                        <Pill tone="lime">Read {date(w.acknowledgedAt)}</Pill>
                      ) : (
                        <Pill tone="purple">Not read yet</Pill>
                      )}
                      {w.reportId ? (
                        <button className="link" type="button" onClick={() => go(`/reports/${w.reportId}`)}>
                          Report →
                        </button>
                      ) : null}
                    </div>
                  </li>
                ))}
              </ul>
            )}
          </div>
          <div className="section">
            <h3>Suspension history</h3>
            {user.sanctions.length === 0 ? (
              <p className="muted" style={{ margin: 0 }}>
                Never suspended.
              </p>
            ) : (
              <ul className="list">
                {user.sanctions.map((s) => (
                  <li key={s.id}>
                    <div>
                      <b>
                        {reasonLabel(s.reason)} · {durationLabel(s.duration)}
                      </b>
                      <div className="small muted">
                        {date(s.createdAt)} by {s.by ?? 'a former admin'}
                        {s.note ? ` · “${s.note}”` : ''}
                      </div>
                    </div>
                    <Pill tone={SANCTION_STATE[s.state][1]}>{SANCTION_STATE[s.state][0]}</Pill>
                  </li>
                ))}
              </ul>
            )}
          </div>
          <div className="section">
            <h3>Reports about this member</h3>
            {user.reports.length === 0 ? (
              <p className="muted" style={{ margin: 0 }}>
                No reports.
              </p>
            ) : (
              <ul className="list">
                {user.reports.map((r) => (
                  <li key={r.id}>
                    <div>
                      <b>{reasonLabel(r.reason)}</b>
                      <div className="small muted">
                        {when(r.createdAt)} · from {r.reporter ?? 'a deleted account'}
                      </div>
                    </div>
                    <div className="row">
                      <Pill tone={PRIORITY[r.priority][1]}>{PRIORITY[r.priority][0]}</Pill>
                      <Pill tone={REPORT_STATUS[r.status][1]}>{REPORT_STATUS[r.status][0]}</Pill>
                      <button className="link" type="button" onClick={() => go(`/reports/${r.id}`)}>
                        Open →
                      </button>
                    </div>
                  </li>
                ))}
              </ul>
            )}
          </div>
          <p className="small muted" style={{ margin: 0 }}>
            LinguaLink never stores chat messages, audio or video, so there is no conversation to review.
          </p>
          {user.role === 'admin' ? null : (
            <div className="actions">
              {user.status === 'suspended' ? (
                <button className="btn primary" type="button" onClick={() => setAction('lift')}>
                  Lift suspension
                </button>
              ) : (
                <>
                  {user.warnings ? (
                    <button className="btn" type="button" onClick={() => setAction('warn')}>
                      Warn member
                    </button>
                  ) : null}
                  <button className="btn danger" type="button" onClick={() => setAction('suspend')}>
                    Suspend account
                  </button>
                </>
              )}
            </div>
          )}
        </>
      )}
    </Dialog>
  );
}
