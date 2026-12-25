import { createContext, useCallback, useContext, useEffect, useState } from 'react';

import { CHANGES, query } from './api.js';

/** The answers of the signed-in admin; see `createAnswers`. */
export const Answers = createContext(null);

/**
 * Remembers what the API answered, so a page that was open before shows at
 * once and is brought up to date behind it. It is only in this tab's memory:
 * signing out or reloading empties it.
 */
export function createAnswers() {
  let known = new Map();
  let going = new Map();
  const watchers = new Set();
  return {
    get: (key) => known.get(key),

    /** Two parts of the page that ask the same thing together share one request. */
    load(key, ask) {
      if (going.has(key)) return going.get(key);
      const [store, requests] = [known, going];
      const request = ask().then((data) => {
        store.set(key, data);
        return data;
      });
      const done = () => requests.delete(key);
      requests.set(key, request);
      request.then(done, done);
      return request;
    },

    /** Leaves nothing from before a change, also no answer that is still on its way. */
    forget() {
      known = new Map();
      going = new Map();
    },

    /** Tells the lists on screen to load again. */
    refresh() {
      for (const reload of watchers) reload();
    },
    watch(reload) {
      watchers.add(reload);
      return () => watchers.delete(reload);
    },
  };
}

/** The same API, but whatever it changes is also gone from the answers. */
export function forgetful(api, answers) {
  const changes = Object.entries(CHANGES).map(([name, refresh]) => [
    name,
    async (...args) => {
      try {
        const result = await api[name](...args);
        answers.forget();
        if (refresh) answers.refresh();
        return result;
      } catch (error) {
        answers.forget();
        // Someone else was faster, so the list on screen is old.
        if (refresh && (error?.status === 409 || error?.status === 404)) answers.refresh();
        throw error;
      }
    },
  ]);
  return { ...api, ...Object.fromEntries(changes) };
}

/**
 * Loads `api[name](params)` for a page. An answer from before is shown until
 * the new one is there. While another page or order loads for the first time
 * the rows on screen stay, and `old` says that they are not the ones asked for.
 * `live` loads again after a change and when the admin comes back.
 */
export function useAnswer(api, name, params, { live = false } = {}) {
  const answers = useContext(Answers);
  const key = name + query(params);
  const [state, setState] = useState(() => ({
    data: answers.get(key) ?? null,
    error: null,
    loading: true,
    old: false,
    at: 0,
  }));
  const [tick, setTick] = useState(0);
  const reload = useCallback(() => setTick((t) => t + 1), []);

  useEffect(() => {
    let wanted = true;
    const known = answers.get(key);
    setState((s) => ({ ...s, data: known ?? s.data, error: null, loading: true, old: !known && Boolean(s.data) }));
    answers
      .load(key, () => api[name](params))
      .then(
        (data) => wanted && setState({ data, error: null, loading: false, old: false, at: Date.now() }),
        (error) => wanted && setState((s) => ({ ...s, error, loading: false })),
      );
    return () => {
      wanted = false;
    };
    // The key says everything about the parameters.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [answers, key, tick]);

  useEffect(() => (live ? answers.watch(reload) : undefined), [answers, live, reload]);
  return { ...state, reload };
}
