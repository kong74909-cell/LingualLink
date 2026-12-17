import { X } from 'lucide-react';
import { useCallback, useEffect, useRef, useState } from 'react';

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
  if (url) return <img className={className} src={url} alt="" />;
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
    <div className="who">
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

export function Pager({ page, pageSize, total, onPage }) {
  const pages = Math.max(1, Math.ceil(total / pageSize));
  const from = total === 0 ? 0 : (page - 1) * pageSize + 1;
  const to = Math.min(total, page * pageSize);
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

export function Dialog({ title, onClose, wide = false, children }) {
  const ref = useRef(null);
  useEffect(() => {
    const previous = document.activeElement;
    ref.current?.focus();
    const onKey = (e) => {
      if (e.key === 'Escape') onClose();
    };
    document.addEventListener('keydown', onKey);
    return () => {
      document.removeEventListener('keydown', onKey);
      previous?.focus?.();
    };
  }, [onClose]);
  return (
    <div className="scrim" onMouseDown={(e) => e.target === e.currentTarget && onClose()}>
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
          <button className="icon-btn" type="button" aria-label="Close" onClick={onClose}>
            <X size={18} />
          </button>
        </div>
        {children}
      </div>
    </div>
  );
}

/** Loads data with `load`, and reloads when `deps` change or `reload()` is called. */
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
