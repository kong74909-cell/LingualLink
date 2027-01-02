import { Ban, ChevronRight, TriangleAlert } from 'lucide-react';
import { useEffect, useState } from 'react';

import { LiftDialog, SuspendDialog, WarnDialog } from '../components/moderation.jsx';
import {
  Avatar, Dialog, ErrorNotice, ListCard, Loading, Person, Pill, SortedListError, Tabs, useLoad, useToast,
} from '../components/ui.jsx';
import { useAnswer } from '../lib/answers.js';
import { PRIORITY, REPORT_STATUS, SANCTION_STATE, date, durationLabel, reasonLabel, when } from '../lib/format.js';
import { useView } from '../lib/route.js';

const FILTERS = [
  { value: 'all', label: 'All' },
  { value: 'active', label: 'Active' },
  { value: 'suspended', label: 'Suspended' },
  { value: 'admins', label: 'Admins' },
];

const COLUMNS = [
  { key: 'name', label: 'Member' },
  { label: 'Learning' },
  { key: 'role', label: 'Role' },
  { key: 'status', label: 'Status', desc: true },
  { key: 'reports', label: 'Open reports', desc: true },
  { key: 'warnings', label: 'Warnings', desc: true },
  { key: 'joined', label: 'Joined', desc: true },
];

export function StatusPill({ user }) {
  if (user.status === 'suspended') {
    return <Pill tone="danger">{user.suspendedUntil ? `Suspended to ${date(user.suspendedUntil)}` : 'Suspended'}</Pill>;
  }
  return <Pill tone="lime">Active</Pill>;
}

export function Users({ api, route, go }) {
  const query = route.params.q ?? '';
  const view = useView(route, go, { filters: { filter: FILTERS.map((f) => f.value) }, columns: COLUMNS });
  const [search, setSearch] = useState(query);
  // Back, or a search from another place, also changes the box.
  useEffect(() => setSearch(query), [query]);
  const [action, setAction] = useState(null);
  const [toast, say] = useToast();
  const list = useAnswer(
    api,
    'users',
    { q: query, filter: view.filter, page: view.page, ...view.sort.params },
    { live: true },
  );
  const find = (text) => go(view.path(null, { q: text, page: 1 }));

  function done(message) {
    setAction(null);
    say(message);
  }

  function onSearch(e) {
    e.preventDefault();
    find(search.trim());
  }

  const data = list.data;
  return (
    <>
      <div className="row">
        <Tabs
          label="Filter members"
          value={view.filter}
          options={FILTERS}
          onChange={(filter) => view.choose({ filter })}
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
            onChange={(e) => {
              setSearch(e.target.value);
              // The X in the box shows everyone again.
              if (!e.target.value && query) find('');
            }}
          />
          <button className="btn" type="submit">
            Search
          </button>
        </form>
      </div>
      <SortedListError list={list} sort={view.sort} />
      <ListCard
        columns={COLUMNS}
        sort={view.sort}
        list={list}
        empty={query ? `No members match "${query}".` : 'No members here.'}
        onPage={view.turn}
        rows={(data?.users ?? []).map((u) => (
          <tr key={u.id} className="clickable" onClick={() => go(view.path(u.id))}>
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
            <td className="acts" onClick={(e) => e.stopPropagation()}>
              <button className="link" type="button" onClick={() => go(view.path(u.id))}>
                View
              </button>
              {u.role === 'admin' ? null : u.status === 'suspended' ? (
                <button className="link" type="button" onClick={() => setAction({ kind: 'lift', user: u })}>
                  Lift
                </button>
              ) : (
                <button
                  className="icon-btn moderation-trigger"
                  type="button"
                  title="Issue warning or suspend account"
                  aria-label={`Moderation actions for ${u.displayName || u.email || 'this member'}`}
                  aria-haspopup="dialog"
                  onClick={() => setAction({ kind: 'choose', user: u })}
                >
                  <TriangleAlert size={19} aria-hidden="true" />
                </button>
              )}
            </td>
          </tr>
        ))}
      />
      {route.id ? (
        <UserDialog
          key={route.id}
          api={api}
          id={route.id}
          go={go}
          onClose={() => go(view.path())}
          onChanged={say}
        />
      ) : null}
      {action?.kind === 'choose' ? (
        <ModerationActions
          user={action.user}
          onChoose={(kind) => setAction({ kind, user: action.user })}
          onClose={() => setAction(null)}
        />
      ) : null}
      {action?.kind === 'warn' ? (
        <WarnDialog api={api} user={action.user} onClose={() => setAction(null)} onDone={done} />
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

function ModerationActions({ user, onChoose, onClose }) {
  return (
    <Dialog title="Moderation actions" onClose={onClose}>
      <Person name={user.displayName} sub={user.email} url={user.avatarUrl} />
      <div className="section">
        <button className="moderation-choice" type="button" disabled={user.warnings === null}
          onClick={() => onChoose('warn')} aria-label="Issue warning">
          <TriangleAlert size={20} aria-hidden="true" />
          <span>
            <b>Issue warning</b>
            <small>{user.warnings === null ? 'Warnings require a database update.' : 'Send a message without restricting account access.'}</small>
          </span>
          <ChevronRight size={18} aria-hidden="true" />
        </button>
        <button className="moderation-choice suspend" type="button"
          onClick={() => onChoose('suspend')} aria-label="Suspend account">
          <Ban size={20} aria-hidden="true" />
          <span>
            <b>Suspend account</b>
            <small>Choose a reason and a temporary or permanent suspension.</small>
          </span>
          <ChevronRight size={18} aria-hidden="true" />
        </button>
      </div>
    </Dialog>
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
        error ? null : <Loading />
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
            The admin panel does not provide access to private chats or calls.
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
                      Issue warning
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
