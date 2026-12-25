import { useState } from 'react';

import { LiftDialog } from '../components/moderation.jsx';
import { ListCard, Person, Pill, SortedListError, Tabs, useToast } from '../components/ui.jsx';
import { useAnswer } from '../lib/answers.js';
import { date, durationLabel, reasonLabel } from '../lib/format.js';
import { useView } from '../lib/route.js';

const STATE = {
  active: ['Suspended', 'danger'],
  expired: ['Expired', 'grey'],
  lifted: ['Lifted early', 'lime'],
};

const COLUMNS = [
  { key: 'name', label: 'Member' },
  { key: 'reason', label: 'Reason' },
  { key: 'duration', label: 'Duration' },
  { key: 'suspended', label: 'Suspended', desc: true },
  { key: 'ends', label: 'Ends' },
  { key: 'status', label: 'Status' },
];

const FILTERS = { filter: ['all', 'temporary', 'permanent', 'ended'] };

export function Suspensions({ api, route, go }) {
  const view = useView(route, go, { filters: FILTERS, columns: COLUMNS });
  const [lifting, setLifting] = useState(null);
  const [toast, say] = useToast();
  const list = useAnswer(
    api,
    'suspensions',
    { filter: view.filter, page: view.page, ...view.sort.params },
    { live: true },
  );
  const data = list.data;

  return (
    <>
      <div className="row">
        <Tabs
          label="Suspension type"
          value={view.filter}
          options={[
            { value: 'all', label: 'All suspensions' },
            { value: 'temporary', label: 'Temporary' },
            { value: 'permanent', label: 'Permanent' },
            { value: 'ended', label: 'Ended' },
          ]}
          onChange={(filter) => view.choose({ filter })}
        />
        <div className="spacer" />
        <button className="btn" type="button" onClick={() => go('/users')}>
          Suspend a member
        </button>
      </div>
      <SortedListError list={list} sort={view.sort} />
      <ListCard
        columns={COLUMNS}
        sort={view.sort}
        list={list}
        empty="No suspensions here."
        onPage={view.turn}
        rows={(data?.sanctions ?? []).map((s) => (
          <tr key={s.id} className="clickable" onClick={() => go(`/users/${s.user.id}`)}>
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
            <td className="acts" onClick={(e) => e.stopPropagation()}>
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
      />
      {lifting ? (
        <LiftDialog
          api={api}
          user={lifting}
          onClose={() => setLifting(null)}
          onDone={(message) => {
            setLifting(null);
            say(message);
          }}
        />
      ) : null}
      {toast}
    </>
  );
}
