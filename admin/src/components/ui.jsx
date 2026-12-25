import { ArrowDown, ArrowUp, ArrowUpDown, X } from 'lucide-react';
import { Component, useCallback, useEffect, useRef, useState } from 'react';

import { initial } from '../lib/format.js';

export function Logo() {
  return (
    <svg width="32" height="28" viewBox="0 0 32 28" aria-hidden="true" fill="currentColor">
      <rect x="0" y="0" width="10" height="28" />
      <rect x="9" y="20" width="12" height="8" />
      <rect x="22" y="0" width="10" height="28" />
      <rect x="12" y="0" width="12" height="8" />
    </svg>
  );
}

export function Avatar({ name, url, big = false }) {
  const className = big ? 'avatar big' : 'avatar';
  const [broken, setBroken] = useState(null);
  if (url && url !== broken) {
    return <img className={className} src={url} alt="" loading="lazy" onError={() => setBroken(url)} />;
  }
  return (
    <span className={className} aria-hidden="true">
      {initial(name)}
    </span>
  );
}

export function Pill({ children, tone = 'grey' }) {
  return <span className={`pill ${tone}`}>{children}</span>;
}

export function Person({ name, sub, url }) {
  return (
    <div className="who person">
      <Avatar name={name} url={url} />
      <div>
        <b>{name || 'Unnamed member'}</b>
        {sub ? <small>{sub}</small> : null}
      </div>
    </div>
  );
}

export function Tabs({ label, value, options, onChange }) {
  return (
    <div className="tabs" role="group" aria-label={label}>
      {options.map((o) => (
        <button key={o.value} type="button" aria-pressed={value === o.value} onClick={() => onChange(o.value)}>
          {o.label}
          {o.count !== undefined ? <span className="n">{o.count}</span> : null}
        </button>
      ))}
    </div>
  );
}

/** The head of a table: a column with a `key` can be sorted. */
export function SortHead({ columns, sort }) {
  return (
    <thead>
      <tr>
        {columns.map((column) => {
          if (!column.key) return <th key={column.label}>{column.label}</th>;
          const active = sort.key === column.key;
          const Icon = !active ? ArrowUpDown : sort.desc ? ArrowDown : ArrowUp;
          return (
            <th key={column.key} aria-sort={active ? (sort.desc ? 'descending' : 'ascending') : undefined}>
              <button className="sort" type="button" onClick={() => sort.toggle(column)}>
                {column.label}
                <Icon size={14} aria-hidden="true" />
              </button>
            </th>
          );
        })}
        <th className="acts">Actions</th>
      </tr>
    </thead>
  );
}

/** "Loading…", and why it takes long when the API was asleep. */
export function Loading({ quiet = false }) {
  const [slow, setSlow] = useState(false);
  useEffect(() => {
    const t = setTimeout(() => setSlow(true), 5000);
    return () => clearTimeout(t);
  }, []);
  return (
    <p className={quiet && !slow ? 'visually-hidden' : 'loading'} role="status">
      {slow ? 'Still loading. The server sleeps when nobody uses it, and may need a minute to start.' : 'Loading…'}
    </p>
  );
}

/** Grey shapes where the numbers of a page will be. */
export function CardsLoading() {
  return (
    <>
      <Loading quiet />
      <div className="kpis" aria-hidden="true">
        {[1, 2, 3, 4].map((n) => (
          <div className="card kpi" key={n}>
            <span className="bone" style={{ width: '55%' }} />
            <span className="bone tall" style={{ width: '35%' }} />
            <span className="bone" style={{ width: '70%' }} />
          </div>
        ))}
      </div>
      <div className="card pad" aria-hidden="true">
        <span className="bone" style={{ width: '25%' }} />
        <span className="bone block" />
      </div>
    </>
  );
}

/**
 * A card with a list: its head, its rows, what to say when there are none, and
 * its pages. `list` comes from `useAnswer`, `rows` are <tr> elements.
 */
export function ListCard({ columns, sort, list, rows, empty, onPage, pages = list.data }) {
  const waiting = !list.data && list.loading;
  return (
    <section className="card">
      <div className={list.old ? 'table-wrap old' : 'table-wrap'} aria-busy={list.loading}>
        <table>
          <SortHead columns={columns} sort={sort} />
          <tbody>
            {waiting
              ? [1, 2, 3, 4, 5, 6].map((row) => (
                  <tr key={row} aria-hidden="true">
                    {[...columns, null].map((_, i) => (
                      <td key={i}>
                        <span className="bone" style={{ width: `${45 + ((row * 17 + i * 29) % 45)}%` }} />
                      </td>
                    ))}
                  </tr>
                ))
              : rows}
          </tbody>
        </table>
      </div>
      {waiting ? <Loading quiet /> : null}
      {list.data && !rows.length ? <p className="empty">{empty}</p> : null}
      {list.data ? <Pager page={pages.page} pageSize={pages.pageSize} total={pages.total} onPage={onPage} /> : null}
    </section>
  );
}

/** The error of a sorted list; sorting needs a migration that the list does not. */
export function SortedListError({ list, sort }) {
  if (!sort.key || list.error?.code !== 'database_outdated') {
    return <ErrorNotice error={list.error} onRetry={list.reload} />;
  }
  return (
    <div className="notice error" role="alert">
      <span>
        Sorting needs a database update. Run <code>supabase/migrations/0019_admin_lists.sql</code> in the Supabase SQL
        Editor (New query → paste → Run), then try again.
      </span>
      <button className="link danger" type="button" onClick={sort.reset}>
        Usual order
      </button>
    </div>
  );
}

export function Pager({ page, pageSize, total, onPage }) {
  const pages = Math.max(1, Math.ceil(total / pageSize));
  const from = total === 0 ? 0 : (page - 1) * pageSize + 1;
  const to = Math.min(total, page * pageSize);
  // The last row of the last page may be gone, for example after resolving it.
  const gone = page > pages;
  useEffect(() => {
    if (gone) onPage(pages);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [gone, pages]);
  return (
    <div className="pager">
      <span>
        {from}–{to} of {total}
      </span>
      <div className="row">
        <button className="btn small" type="button" disabled={page <= 1} onClick={() => onPage(page - 1)}>
          ‹ Previous
        </button>
        <span>
          Page {page} of {pages}
        </span>
        <button className="btn small" type="button" disabled={page >= pages} onClick={() => onPage(page + 1)}>
          Next ›
        </button>
      </div>
    </div>
  );
}

export function ErrorNotice({ error, onRetry }) {
  if (!error) return null;
  return (
    <div className="notice error" role="alert">
      <span>{error.message}</span>
      {onRetry ? (
        <button className="link danger" type="button" onClick={onRetry}>
          Try again
        </button>
      ) : null}
    </div>
  );
}

const FOCUSABLE = 'a[href], button:not(:disabled), input:not(:disabled), select:not(:disabled), textarea:not(:disabled)';

/**
 * A window over the page. Escape, the X and a click beside it close it, but
 * ask first when something was typed here, or `unsaved` says so. Cancel
 * buttons call `onClose` themselves.
 */
export function Dialog({ title, onClose, wide = false, unsaved = false, children }) {
  const ref = useRef(null);
  const typed = useRef(new Map()); // Each field that was typed in, and what it held before.
  const [asking, setAsking] = useState(false);

  function leave() {
    const changed = [...typed.current].some(([field, before]) => field.isConnected && field.value !== before);
    if (changed || unsaved) setAsking(true);
    else onClose();
  }
  function stay() {
    setAsking(false);
    ([...typed.current.keys()].findLast((field) => field.isConnected) ?? ref.current).focus();
  }
  // The page behind renders again and again; the window must not notice.
  const escape = useRef(null);
  useEffect(() => {
    escape.current = asking ? stay : leave;
  });

  useEffect(() => {
    const dialog = ref.current;
    const previous = document.activeElement;
    dialog.focus();

    function onKey(e) {
      if (e.key === 'Escape') escape.current();
      if (e.key !== 'Tab') return;
      // Tab stays in the window.
      const all = [...dialog.querySelectorAll(FOCUSABLE)];
      const end = e.shiftKey ? all[0] : all.at(-1);
      const outside = !dialog.contains(document.activeElement);
      if (outside || document.activeElement === end || (e.shiftKey && document.activeElement === dialog)) {
        e.preventDefault();
        (e.shiftKey ? all.at(-1) : all[0])?.focus();
      }
    }
    const onType = ({ target }) => {
      if (!typed.current.has(target)) typed.current.set(target, target.value);
    };
    document.addEventListener('keydown', onKey);
    dialog.addEventListener('beforeinput', onType);
    return () => {
      document.removeEventListener('keydown', onKey);
      dialog.removeEventListener('beforeinput', onType);
      previous?.focus?.();
    };
  }, []);

  return (
    <div className="scrim" onMouseDown={(e) => e.target === e.currentTarget && leave()}>
      <div
        className={wide ? 'dialog wide' : 'dialog'}
        role="dialog"
        aria-modal="true"
        aria-label={title}
        tabIndex={-1}
        ref={ref}
      >
        <div className="dialog-head">
          <h2>{title}</h2>
          <button className="icon-btn" type="button" aria-label="Close" onClick={leave}>
            <X size={18} />
          </button>
        </div>
        {asking ? (
          <div className="notice error confirm unsaved" role="alert">
            <span>Close and lose what you wrote?</span>
            <div className="spacer" />
            <button className="btn small" type="button" autoFocus onClick={stay}>
              Keep writing
            </button>
            <button className="btn small danger" type="button" onClick={onClose}>
              Discard
            </button>
          </div>
        ) : null}
        {children}
      </div>
    </div>
  );
}

/** Keeps the menu usable when a page breaks. `key` it by page. */
export class PageGuard extends Component {
  state = { broken: false };

  static getDerivedStateFromError() {
    return { broken: true };
  }

  render() {
    if (!this.state.broken) return this.props.children;
    return (
      <div className="notice error" role="alert">
        <span>This page could not be shown. The rest of the panel still works.</span>
        <button className="link danger" type="button" onClick={() => window.location.reload()}>
          Reload
        </button>
      </div>
    );
  }
}

/**
 * Loads what a window needs to decide something, always afresh, and again when
 * `deps` change or `reload()` is called. Pages use `useAnswer` instead.
 */
export function useLoad(load, deps) {
  const [state, setState] = useState({ data: null, error: null, loading: true });
  const [tick, setTick] = useState(0);
  useEffect(() => {
    let live = true;
    setState((s) => ({ ...s, loading: true, error: null }));
    load().then(
      (data) => live && setState({ data, error: null, loading: false }),
      (error) => live && setState((s) => ({ data: s.data, error, loading: false })),
    );
    return () => {
      live = false;
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [...deps, tick]);
  const reload = useCallback(() => setTick((t) => t + 1), []);
  return { ...state, reload };
}

/** A short message in the corner that clears itself. */
export function useToast() {
  const [message, setMessage] = useState(null);
  useEffect(() => {
    if (!message) return undefined;
    const t = setTimeout(() => setMessage(null), 4000);
    return () => clearTimeout(t);
  }, [message]);
  const node = message ? (
    <div className="toast" role="status">
      {message}
    </div>
  ) : null;
  return [node, setMessage];
}
