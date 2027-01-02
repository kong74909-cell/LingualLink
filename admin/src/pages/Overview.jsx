import { Ban, Flag, User, Zap } from 'lucide-react';

import { Bars, Kpi } from '../components/charts.jsx';
import { CardsLoading, ErrorNotice, Pill } from '../components/ui.jsx';
import { useAnswer } from '../lib/answers.js';
import { ACTIONS, actionLabel, change, number, reasonLabel, when } from '../lib/format.js';

export function Overview({ api, go }) {
  const { data, error, reload } = useAnswer(api, 'overview', undefined, { live: true });
  if (error && !data) return <ErrorNotice error={error} onRetry={reload} />;
  if (!data) return <CardsLoading />;

  const { users, active, reports, suspended, pairs, categories, activity, sessionsThisWeek } = data;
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
          href="#/users"
          icon={User}
          value={number(users.total)}
          note={{ ...change(users.newThisWeek, users.newLastWeek), text: `+${users.newThisWeek} new this week` }}
        />
        <Kpi
          title="Practised today"
          href="#/statistics"
          icon={Zap}
          value={number(active.today)}
          note={change(active.today, active.yesterday, 'the day before')}
        />
        <Kpi
          title="Open reports"
          href="#/reports"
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
          href="#/users?filter=suspended"
          icon={Ban}
          value={number(suspended.now)}
          note={{ text: `${suspended.thisWeek} suspension${suspended.thisWeek === 1 ? '' : 's'} this week`, tone: suspended.thisWeek ? 'bad' : 'muted' }}
        />
      </div>
      <div className="two">
        <Bars
          title="Top language pairs"
          note="Last 7 days"
          empty="No calls in the last 7 days."
          rows={pairs.map((p) => ({
            label: p.pair || 'Unknown',
            value: p.count,
            display: `${Math.round((p.count / sessions) * 100)}%`,
          }))}
        />
        <Bars
          title="Reports by category"
          note="Last 7 days"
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
          <p className="empty">No admin actions yet. Suspensions, report decisions, content changes, announcements and settings will appear here.</p>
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
                  <th className="acts">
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
                      <td>{a.target ?? a.details?.title ?? a.details?.message ?? '—'}</td>
                      <td>
                        <Pill tone={meta.pill[1]}>{meta.pill[0]}</Pill>
                      </td>
                      <td className="acts">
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
                        ) : a.details?.announcementId ? (
                          <button className="link" type="button" onClick={() => go('/announcements')}>
                            Announcements →
                          </button>
                        ) : a.action === 'content_updated' ? (
                          <button className="link" type="button" onClick={() => go(`/content/${a.details.item}`)}>
                            View text →
                          </button>
                        ) : a.action.startsWith('matching_') ? (
                          <button className="link" type="button" onClick={() => go('/settings')}>
                            Settings →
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
