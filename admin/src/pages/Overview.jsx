import { Ban, Flag, User, Zap } from 'lucide-react';

import { ErrorNotice, Pill, useLoad } from '../components/ui.jsx';
import { ACTIONS, actionLabel, change, number, reasonLabel, when } from '../lib/format.js';

function Kpi({ title, icon: Icon, value, extra, note }) {
  return (
    <div className="card kpi">
      <div className="top">
        <span>{title}</span>
        <Icon size={20} aria-hidden="true" />
      </div>
      <div className="value">
        <span>{value}</span>
        {extra}
      </div>
      <div className={`small tone-${note.tone}`} style={{ fontWeight: 600 }}>
        {note.text}
      </div>
    </div>
  );
}

function Bars({ title, rows, purple = false, empty }) {
  const max = Math.max(1, ...rows.map((r) => r.value));
  return (
    <section className="card pad">
      <div className="card-head">
        <h3>{title}</h3>
        <span className="small muted">Last 7 days</span>
      </div>
      {rows.length === 0 ? (
        <p className="muted" style={{ margin: 0 }}>
          {empty}
        </p>
      ) : (
        <div className={purple ? 'bars purple' : 'bars'}>
          {rows.map((r) => (
            <div className="bar" key={r.label}>
              <span>{r.label}</span>
              <div className="track">
                <div className="fill" style={{ width: `${(r.value / max) * 100}%` }} />
              </div>
              <span className="n">{r.display ?? r.value}</span>
            </div>
          ))}
        </div>
      )}
    </section>
  );
}

export function Overview({ api, go }) {
  const { data, error, reload } = useLoad(() => api.overview(), []);
  if (error && !data) return <ErrorNotice error={error} onRetry={reload} />;
  if (!data) return <p className="muted">Loading…</p>;

  const { users, active, reports, suspended, pairs, categories, activity, sessionsThisWeek } = data;
  const activeChange = change(active.today, active.yesterday);
  const sessions = Math.max(1, sessionsThisWeek);
  const deleted = new Set(activity.filter((a) => a.action === 'mission_deleted').map((a) => a.details?.missionId));

  return (
    <>
      <div className="row">
        <h2>Platform activity</h2>
      </div>
      <div className="kpis">
        <Kpi
          title="Total users"
          icon={User}
          value={number(users.total)}
          note={{ ...change(users.newThisWeek, users.newLastWeek), text: `+${users.newThisWeek} new this week` }}
        />
        <Kpi
          title="Practised today"
          icon={Zap}
          value={number(active.today)}
          note={{ ...activeChange, text: activeChange.text.replace('last week', 'the day before') }}
        />
        <Kpi
          title="Open reports"
          icon={Flag}
          value={number(reports.open)}
          extra={reports.urgent ? <Pill tone="danger">{reports.urgent} urgent</Pill> : null}
          note={(() => {
            const c = change(reports.thisWeek, reports.lastWeek);
            return { text: `${reports.thisWeek} received this week`, tone: c.tone === 'up' ? 'bad' : 'muted' };
          })()}
        />
        <Kpi
          title="Suspended accounts"
          icon={Ban}
          value={number(suspended.now)}
          note={{ text: `${suspended.thisWeek} suspension${suspended.thisWeek === 1 ? '' : 's'} this week`, tone: suspended.thisWeek ? 'bad' : 'muted' }}
        />
      </div>
      <div className="two">
        <Bars
          title="Top language pairs"
          empty="No calls in the last 7 days."
          rows={pairs.map((p) => ({
            label: p.pair || 'Unknown',
            value: p.count,
            display: `${Math.round((p.count / sessions) * 100)}%`,
          }))}
        />
        <Bars
          title="Reports by category"
          purple
          empty="No reports in the last 7 days."
          rows={categories.map((c) => ({ label: reasonLabel(c.reason), value: c.count }))}
        />
      </div>
      <section className="card">
        <div className="card-head" style={{ padding: '20px 20px 0' }}>
          <h3>Recent admin activity</h3>
          <button className="link" type="button" onClick={() => go('/reports')}>
            Feedback &amp; Reports →
          </button>
        </div>
        {activity.length === 0 ? (
          <p className="empty">No admin actions yet. Suspensions, report decisions and mission changes will appear here.</p>
        ) : (
          <div className="table-wrap">
            <table>
              <thead>
                <tr>
                  <th>Time</th>
                  <th>Admin</th>
                  <th>Action</th>
                  <th>Member or content</th>
                  <th>Status</th>
                  <th>
                    <span className="visually-hidden">Open</span>
                  </th>
                </tr>
              </thead>
              <tbody>
                {activity.map((a) => {
                  const meta = ACTIONS[a.action] ?? { label: a.action, pill: [a.action, 'grey'] };
                  return (
                    <tr key={a.id}>
                      <td className="strong">{when(a.at)}</td>
                      <td>{a.admin ?? 'Former admin'}</td>
                      <td>{actionLabel(a)}</td>
                      <td>{a.target ?? a.details?.title ?? '—'}</td>
                      <td>
                        <Pill tone={meta.pill[1]}>{meta.pill[0]}</Pill>
                      </td>
                      <td>
                        {a.reportId ? (
                          <button className="link" type="button" onClick={() => go(`/reports/${a.reportId}`)}>
                            View report →
                          </button>
                        ) : a.targetId ? (
                          <button className="link" type="button" onClick={() => go(`/users/${a.targetId}`)}>
                            View member →
                          </button>
                        ) : a.details?.missionId && !deleted.has(a.details.missionId) ? (
                          <button className="link" type="button" onClick={() => go(`/missions/${a.details.missionId}`)}>
                            View mission →
                          </button>
                        ) : null}
                      </td>
                    </tr>
                  );
                })}
              </tbody>
            </table>
          </div>
        )}
      </section>
    </>
  );
}
