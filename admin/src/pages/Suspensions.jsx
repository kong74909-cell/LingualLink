import { useState } from 'react';

import { LiftDialog } from '../components/moderation.jsx';
import { ErrorNotice, Pager, Person, Pill, Tabs, useLoad, useToast } from '../components/ui.jsx';
import { date, durationLabel, reasonLabel } from '../lib/format.js';

const STATE = {
  active: ['Suspended', 'danger'],
  expired: ['Expired', 'grey'],
  lifted: ['Lifted early', 'lime'],
};

export function Suspensions({ api, go }) {
  const [filter, setFilter] = useState('all');
  const [page, setPage] = useState(1);
  const [lifting, setLifting] = useState(null);
  const [toast, say] = useToast();
  const list = useLoad(() => api.suspensions({ filter, page }), [filter, page]);
  const data = list.data;

  return (
    <>
      <div className="row">
        <Tabs
          label="Suspension type"
          value={filter}
          options={[
            { value: 'all', label: 'All suspensions' },
            { value: 'temporary', label: 'Temporary' },
            { value: 'permanent', label: 'Permanent' },
            { value: 'ended', label: 'Ended' },
          ]}
          onChange={(v) => {
            setFilter(v);
            setPage(1);
          }}
        />
        <div className="spacer" />
        <button className="btn" type="button" onClick={() => go('/users')}>
          Suspend a member
        </button>
      </div>
      <ErrorNotice error={list.error} onRetry={list.reload} />
      <section className="card">
        <div className="table-wrap">
          <table>
            <thead>
              <tr>
                <th>Member</th>
                <th>Reason</th>
                <th>Duration</th>
                <th>Suspended</th>
                <th>Ends</th>
                <th>Status</th>
                <th>Actions</th>
              </tr>
            </thead>
            <tbody>
              {data?.sanctions.map((s) => (
                <tr key={s.id}>
                  <td>
                    <Person name={s.user.displayName} sub={s.by ? `by ${s.by}` : undefined} url={s.user.avatarUrl} />
                  </td>
                  <td>{reasonLabel(s.reason)}</td>
                  <td>{durationLabel(s.duration)}</td>
                  <td>{date(s.createdAt)}</td>
                  <td>{s.state === 'lifted' ? `Lifted ${date(s.liftedAt)}` : s.endsAt ? date(s.endsAt) : 'Never'}</td>
                  <td>
                    <Pill tone={STATE[s.state][1]}>{STATE[s.state][0]}</Pill>
                  </td>
                  <td className="nowrap">
                    <button className="link" type="button" onClick={() => go(`/users/${s.user.id}`)}>
                      Review
                    </button>
                    {s.state === 'active' ? (
                      <button className="link" type="button" onClick={() => setLifting(s.user)}>
                        Lift
                      </button>
                    ) : null}
                  </td>
                </tr>
              ))}
            </tbody>
          </table>
        </div>
        {data && data.sanctions.length === 0 ? <p className="empty">No suspensions here.</p> : null}
        {data ? <Pager page={data.page} pageSize={data.pageSize} total={data.total} onPage={setPage} /> : null}
        {!data && list.loading ? <p className="empty">Loading…</p> : null}
      </section>
      {lifting ? (
        <LiftDialog
          api={api}
          user={lifting}
          onClose={() => setLifting(null)}
          onDone={(message) => {
            setLifting(null);
            say(message);
            list.reload();
          }}
        />
      ) : null}
      {toast}
    </>
  );
}
