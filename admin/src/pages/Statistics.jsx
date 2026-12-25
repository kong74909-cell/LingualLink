import { GraduationCap, PhoneCall, User, Zap } from 'lucide-react';
import { useState } from 'react';

import { Bars, Columns, Kpi } from '../components/charts.jsx';
import { CardsLoading, ErrorNotice, Tabs } from '../components/ui.jsx';
import { useAnswer } from '../lib/answers.js';
import { change, dayMonth, dayRange, number } from '../lib/format.js';
import { useView } from '../lib/route.js';

const RANGES = [
  { value: '7', label: '7 days' },
  { value: '30', label: '30 days' },
  { value: '84', label: '12 weeks' },
];

const sum = (values) => values.reduce((a, b) => a + b, 0);

/** A column per day, or per week when there are too many days to tell apart. */
export function points(days, series) {
  const size = days.length > 31 ? 7 : 1;
  return Array.from({ length: Math.ceil(days.length / size) }, (_, i) => {
    const from = i * size;
    const part = days.slice(from, from + size);
    return {
      label: dayMonth(part[0]),
      name: dayRange(part[0], part.at(-1)),
      value: sum(series.slice(from, from + size)),
    };
  });
}

/** "0%", "<1%", "37%": never 0% for someone who has started, nor 100% before the end. */
function percent(part, whole) {
  if (!part || !whole) return '0%';
  if (part >= whole) return '100%';
  return part / whole < 0.01 ? '<1%' : `${Math.floor((part / whole) * 100)}%`;
}

export function Statistics({ api, route, go }) {
  const view = useView(route, go, { filters: { days: ['30', '7', '84'] } });
  const [asTable, setAsTable] = useState(false);
  const { data, error, loading, old, reload } = useAnswer(
    api,
    'statistics',
    { days: Number(view.days), offset: -new Date().getTimezoneOffset() },
    { live: true },
  );

  return (
    <>
      <div className="row">
        <Tabs label="Period" value={view.days} options={RANGES} onChange={(days) => view.choose({ days })} />
        <span className="spacer" />
        <button className="btn small" type="button" aria-pressed={asTable} onClick={() => setAsTable((t) => !t)}>
          {asTable ? 'Show charts' : 'Show tables'}
        </button>
      </div>
      {error?.code === 'database_outdated' ? (
        <div className="notice error" role="alert">
          <span>
            Statistics need a database update. Run <code>supabase/migrations/0011_statistics.sql</code> in the Supabase
            SQL Editor (New query → paste → Run), then try again.
          </span>
          <button className="link danger" type="button" onClick={reload}>
            Try again
          </button>
        </div>
      ) : (
        <ErrorNotice error={error} onRetry={reload} />
      )}
      {data ? (
        <div className={old ? 'statistics refreshing' : 'statistics'} aria-busy={loading}>
          <Numbers data={data} asTable={asTable} reload={reload} />
        </div>
      ) : loading ? (
        <CardsLoading />
      ) : null}
    </>
  );
}

function Numbers({ data, asTable, reload }) {
  const { days, members, calls, lessons, active, languages, completion, uncounted } = data;
  // From the answer, not the tab: the old numbers stay up while new ones load.
  const weeks = days.length > 31;
  const before = weeks ? 'the 12 weeks before' : `the ${days.length} days before`;
  const period = weeks ? 'week' : 'day';
  const learners = sum(completion.courses.map((c) => c.learners));
  const finished = sum(completion.courses.map((c) => c.finished));

  return (
    <>
      {uncounted ? (
        <div className="notice">
          <span>
            The lessons of {number(uncounted)} {uncounted === 1 ? 'member' : 'members'} are not counted yet.
          </span>
          <button className="link" type="button" onClick={reload}>
            Count more
          </button>
        </div>
      ) : null}
      <div className="kpis">
        <Kpi
          title="Total users"
          icon={User}
          value={number(members.total)}
          note={{ text: `+${number(sum(members.series))} in this period`, tone: sum(members.series) ? 'up' : 'muted' }}
        />
        <Kpi title="Active users" icon={Zap} value={number(active.count)} note={change(active.count, active.previous, before)} />
        <Kpi
          title="Calls right now"
          icon={PhoneCall}
          value={number(calls.live)}
          note={{ text: `${number(calls.searching)} searching for a partner`, tone: 'muted' }}
        />
        <Kpi
          title="Course completion"
          icon={GraduationCap}
          value={percent(finished, learners * completion.lessons)}
          note={{ text: 'Average of all course learners', tone: 'muted' }}
        />
      </div>
      <Columns
        title={`New users per ${period}`}
        unit={['new user', 'new users']}
        points={points(days, members.series)}
        change={change(sum(members.series), members.previous, before)}
        empty="Nobody joined in this period."
        table={asTable}
      />
      <div className="two">
        <Columns
          title={`Calls per ${period}`}
          unit={['call', 'calls']}
          points={points(days, calls.series)}
          change={change(sum(calls.series), calls.previous, before)}
          empty="No calls in this period."
          table={asTable}
        />
        <Columns
          title={`Lessons finished per ${period}`}
          unit={['lesson', 'lessons']}
          points={points(days, lessons.series)}
          change={change(sum(lessons.series), lessons.previous, before)}
          empty="No lessons were finished in this period."
          table={asTable}
        />
      </div>
      <div className="two">
        <Bars
          title="Most learned languages"
          note="Learners now"
          purple
          empty="Nobody has chosen a language to learn yet."
          rows={languages.map((l) => ({ label: l.name, value: l.learners }))}
          table={asTable ? { columns: ['Language', 'Learners'], rows: languages.map((l) => [l.name, number(l.learners)]) } : null}
        />
        <Bars
          title="Course completion"
          note={`Average of ${completion.lessons} lessons`}
          purple
          max={1}
          empty="Nobody is learning a language with a course yet."
          rows={completion.courses.map((c) => ({
            label: c.name,
            title: `${number(c.finished)} lessons finished by ${number(c.learners)} ${c.learners === 1 ? 'learner' : 'learners'}`,
            value: c.learners && completion.lessons ? c.finished / (c.learners * completion.lessons) : 0,
            display: percent(c.finished, c.learners * completion.lessons),
          }))}
          table={
            asTable
              ? {
                  columns: ['Course', 'Learners', 'Lessons finished', 'Completion'],
                  rows: completion.courses.map((c) => [
                    c.name,
                    number(c.learners),
                    number(c.finished),
                    percent(c.finished, c.learners * completion.lessons),
                  ]),
                }
              : null
          }
        />
      </div>
      <p className="small muted" style={{ margin: 0 }}>
        Active users had a call or finished a lesson. This page holds totals only, never one member&apos;s activity.
      </p>
    </>
  );
}
