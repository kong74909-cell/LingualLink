import { useState } from 'react';

import { number } from '../lib/format.js';

/** One number of a page. With `href` it opens the page that has the details. */
export function Kpi({ title, icon: Icon, value, extra, note, href }) {
  const Card = href ? 'a' : 'div';
  return (
    <Card className="card kpi" href={href}>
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
    </Card>
  );
}

/** A plain table with the same numbers as a chart. */
export function DataTable({ caption, columns, rows }) {
  return (
    <div className="table-wrap chart-table">
      <table>
        <caption className="visually-hidden">{caption}</caption>
        <thead>
          <tr>
            {columns.map((c) => (
              <th key={c} scope="col">
                {c}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {rows.map(([name, ...values]) => (
            <tr key={name}>
              <th scope="row">{name}</th>
              {values.map((v, i) => (
                <td key={columns[i + 1]}>{v}</td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

/**
 * Ranked horizontal bars. Bars are measured against the longest one, or
 * against `max` when each row has a whole of its own (100%).
 */
export function Bars({ title, note, rows, purple = false, empty, max, table }) {
  const top = max ?? Math.max(1, ...rows.map((r) => r.value));
  return (
    <section className="card pad">
      <div className="card-head">
        <h3>{title}</h3>
        <span className="small muted">{note}</span>
      </div>
      {rows.length === 0 ? (
        <p className="muted" style={{ margin: 0 }}>
          {empty}
        </p>
      ) : table ? (
        <DataTable caption={title} {...table} />
      ) : (
        <div className={purple ? 'bars purple' : 'bars'}>
          {rows.map((r) => (
            <div className="bar" key={r.label} title={r.title}>
              <span>{r.label}</span>
              <div className="track">
                <div className="fill" style={{ width: `${(r.value / top) * 100}%` }} />
              </div>
              <span className="n">{r.display ?? r.value}</span>
            </div>
          ))}
        </div>
      )}
    </section>
  );
}

/** Whole numbers from 0 to just above `max`, at most five of them. */
export function ticks(max) {
  let step = 1;
  for (let ten = 1; Math.ceil(max / step) > 4; ten *= 10) {
    step = [1, 2, 5, 10].map((n) => n * ten).find((n) => Math.ceil(max / n) <= 4) ?? step;
  }
  return Array.from({ length: Math.max(1, Math.ceil(max / step)) + 1 }, (_, i) => i * step);
}

/**
 * One column per day or week. `points` are { label, name, value }: the short
 * text under the axis, the full date, and the count. Point at a column, or
 * focus the chart and use the arrow keys, to read it.
 */
export function Columns({ title, unit, points, change, empty, table = false }) {
  const [active, setActive] = useState(null);
  const total = points.reduce((sum, p) => sum + p.value, 0);
  const count = (n) => `${number(n)} ${n === 1 ? unit[0] : unit[1]}`;
  const marks = ticks(Math.max(...points.map((p) => p.value)));
  const top = marks.at(-1);
  // Few enough dates to read, always with the newest one.
  const every = points.length <= 7 ? 1 : points.length <= 12 ? 2 : 5;
  const now = active === null ? null : points[active];

  function onKeyDown(e) {
    const last = points.length - 1;
    const at = active ?? last;
    const next = {
      ArrowLeft: Math.max(0, at - 1),
      ArrowRight: Math.min(last, at + 1),
      Home: 0,
      End: last,
    }[e.key];
    if (next === undefined) return;
    e.preventDefault();
    setActive(next);
  }

  return (
    <section className="card pad">
      <div className="card-head">
        <div>
          <h3>{title}</h3>
          <div className="chart-total">
            <b>{number(total)}</b>
            <span className={`small tone-${change.tone}`}>{change.text}</span>
          </div>
        </div>
      </div>
      {table ? (
        <DataTable
          caption={title}
          columns={['Date', title]}
          rows={[...points].reverse().map((p) => [p.name, number(p.value)])}
        />
      ) : total === 0 ? (
        <p className="chart-empty muted">{empty}</p>
      ) : (
        <div className="plot">
          {marks.map((m) => (
            <div className="tick" key={m} style={{ bottom: `${(m / top) * 100}%` }} aria-hidden="true">
              <span>{number(m)}</span>
            </div>
          ))}
          <div
            className="columns"
            role="group"
            tabIndex={0}
            aria-label={`${title}: ${count(total)} from ${points[0].name} to ${points.at(-1).name}. Use the arrow keys to read each column.`}
            onKeyDown={onKeyDown}
            onFocus={(e) => e.target.matches(':focus-visible') && setActive((a) => a ?? points.length - 1)}
            onBlur={() => setActive(null)}
            onPointerLeave={() => setActive(null)}
          >
            {points.map((p, i) => (
              <div
                className={i === active ? 'slot active' : 'slot'}
                key={p.name}
                data-value={p.value}
                onPointerEnter={() => setActive(i)}
                onPointerDown={() => setActive(i)}
              >
                {p.value > 0 ? <div className="column" style={{ height: `${(p.value / top) * 100}%` }} /> : null}
                {(points.length - 1 - i) % every === 0 ? (
                  <span className="x" aria-hidden="true">
                    {p.label}
                  </span>
                ) : null}
              </div>
            ))}
            <div className="visually-hidden" role="status">
              {now ? `${now.name}: ${count(now.value)}` : ''}
            </div>
            {now ? (
              <div
                className="tip"
                aria-hidden="true"
                style={{
                  left: `${((active + 0.5) / points.length) * 100}%`,
                  bottom: `calc(${(now.value / top) * 100}% + 8px)`,
                  // Stays inside the card at both ends.
                  transform: `translateX(-${(active / Math.max(1, points.length - 1)) * 100}%)`,
                }}
              >
                <b>{count(now.value)}</b>
                <span>{now.name}</span>
              </div>
            ) : null}
          </div>
        </div>
      )}
    </section>
  );
}
