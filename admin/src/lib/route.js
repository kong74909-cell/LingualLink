import { useCallback, useEffect, useState } from 'react';

/** "#/users/<id>?q=aina" → { page: 'users', id, params: { q: 'aina' } }. */
export function parseRoute(hash, pages) {
  const [path, search = ''] = hash.replace(/^#/, '').split('?');
  const [page, id] = path.split('/').filter(Boolean);
  return {
    page: pages[page] ? page : 'overview',
    id: id ?? null,
    params: Object.fromEntries(new URLSearchParams(search)),
  };
}

function currentRoute() {
  const { hash } = window.location;
  if (/^#\/appeals(?:[/?]|$)/.test(hash)) {
    const [path, search] = hash.split('?');
    const params = new URLSearchParams(search);
    params.set('type', 'appeals');
    return `${path.replace('#/appeals', '#/reports')}?${params}`;
  }
  return /^#\/suspensions(?:[/?]|$)/.test(hash) ? '#/users?filter=suspended' : hash;
}

/** Where the admin is, and `go(path)` to another place. */
export function useRoute(pages) {
  const [hash, setHash] = useState(() => currentRoute());
  useEffect(() => {
    const onChange = () => {
      const next = currentRoute();
      if (next !== window.location.hash) window.history.replaceState(null, '', next);
      setHash(next);
    };
    onChange();
    window.addEventListener('hashchange', onChange);
    return () => window.removeEventListener('hashchange', onChange);
  }, []);
  // `replace` leaves no step for the browser's Back button.
  const go = useCallback((path, { replace = false } = {}) => {
    if (replace) window.history.replaceState(null, '', `#${path}`);
    else window.location.hash = path;
    setHash(`#${path}`);
  }, []);
  return [parseRoute(hash, pages), go];
}

/**
 * The filters, order and page of a list. They are in the address, so Back, a
 * reload and a copied link show the same list; the link in the menu starts
 * afresh. `filters` has the choices of each filter, the usual one first, and
 * anything else in the address counts as the usual one.
 *
 * A column's first click sorts one way (`desc: true` starts with the highest
 * or newest), the second the other way, and the third gives the usual order.
 */
export function useView(route, go, { filters = {}, columns = [] } = {}) {
  const { params } = route;
  const chosen = Object.fromEntries(
    Object.entries(filters).map(([name, choices]) => [name, choices.includes(params[name]) ? params[name] : choices[0]]),
  );
  const page = /^[1-9]\d{0,2}$/.test(params.page ?? '') ? Number(params.page) : 1;
  const column = columns.find((c) => c.key && c.key === params.sort);
  const desc = Boolean(column) && params.dir === 'desc';

  /** The address of an item, or of the list, with this view or a change to it. */
  function path(id, change = {}) {
    const next = { q: params.q, ...chosen, page, sort: column?.key, dir: desc ? 'desc' : undefined, ...change };
    const pairs = Object.entries(next).filter(
      ([name, value]) => value && value !== (name === 'page' ? 1 : filters[name]?.[0]),
    );
    return `/${route.page}${id ? `/${id}` : ''}${pairs.length ? `?${new URLSearchParams(pairs)}` : ''}`;
  }
  const show = (change) => go(path(route.id, { page: 1, ...change }), { replace: true });
  const order = (key, down) => show({ sort: key, dir: down ? 'desc' : undefined });

  return {
    ...chosen,
    page,
    path,
    choose: show,
    turn(to) {
      show({ page: to });
      window.scrollTo(0, 0);
    },
    sort: {
      key: column?.key ?? null,
      desc,
      params: column ? { sort: column.key, dir: desc ? 'desc' : 'asc' } : {},
      reset: () => order(),
      toggle(c) {
        const first = Boolean(c.desc);
        if (column?.key !== c.key) order(c.key, first);
        else if (desc === first) order(c.key, !first);
        else order();
      },
    },
  };
}
