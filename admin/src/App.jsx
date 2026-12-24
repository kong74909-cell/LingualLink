import {
  Ban, BookOpen, ChartColumn, Flag, LogOut, Megaphone, Search, Settings as Gear, Shield, SpellCheck, TrendingUp, User,
} from 'lucide-react';
import { useCallback, useEffect, useMemo, useState } from 'react';

import { Avatar, ErrorNotice, Logo, useLoad } from './components/ui.jsx';
import { createApi } from './lib/api.js';
import { Announcements } from './pages/Announcements.jsx';
import { Appeals } from './pages/Appeals.jsx';
import { Content } from './pages/Content.jsx';
import { Missions } from './pages/Missions.jsx';
import { Overview } from './pages/Overview.jsx';
import { Reports } from './pages/Reports.jsx';
import { Settings } from './pages/Settings.jsx';
import { Statistics } from './pages/Statistics.jsx';
import { Suspensions } from './pages/Suspensions.jsx';
import { Users } from './pages/Users.jsx';

const PAGES = {
  overview: { title: 'Overview', icon: ChartColumn, group: 'Admin portal' },
  statistics: { title: 'Statistics', icon: TrendingUp, group: 'Admin portal' },
  users: { title: 'Manage Users', icon: User, group: 'Admin portal' },
  reports: { title: 'Feedback & Reports', icon: Flag, group: 'Admin portal' },
  suspensions: { title: 'Suspensions', icon: Ban, group: 'Admin portal' },
  appeals: { title: 'Appeals', icon: Shield, group: 'Admin portal' },
  missions: { title: 'Missions', icon: BookOpen, group: 'Workspace' },
  content: { title: 'Course Content', icon: SpellCheck, group: 'Workspace' },
  announcements: { title: 'Announcements', icon: Megaphone, group: 'Workspace' },
  settings: { title: 'Settings', icon: Gear, group: 'Workspace' },
};
const GROUPS = [...new Set(Object.values(PAGES).map((p) => p.group))];

/** "#/users/<id>?q=aina" → { page: 'users', id, query: 'aina' }. */
function parseHash(hash) {
  const [path, search = ''] = hash.replace(/^#/, '').split('?');
  const [page, id] = path.split('/').filter(Boolean);
  return {
    page: PAGES[page] ? page : 'overview',
    id: id ?? null,
    query: new URLSearchParams(search).get('q') ?? '',
  };
}

function useRoute() {
  const [hash, setHash] = useState(window.location.hash);
  useEffect(() => {
    const onChange = () => setHash(window.location.hash);
    window.addEventListener('hashchange', onChange);
    return () => window.removeEventListener('hashchange', onChange);
  }, []);
  const go = useCallback((path) => {
    window.location.hash = path;
  }, []);
  return [parseHash(hash), go];
}

export function App({ auth, apiUrl = '/api/v1', makeApi = createApi }) {
  const [session, setSession] = useState(undefined);

  useEffect(() => {
    let live = true;
    auth.session().then((s) => live && setSession(s ?? null), () => live && setSession(null));
    const stop = auth.onChange((s) => setSession(s ?? null));
    return () => {
      live = false;
      stop();
    };
  }, [auth]);

  const api = useMemo(() => makeApi({ baseUrl: apiUrl, token: () => auth.token() }), [auth, apiUrl, makeApi]);
  const userId = session?.user?.id;

  if (session === undefined) return <div className="center">Loading…</div>;
  if (!session) return <SignIn auth={auth} />;
  return <Admin key={userId} api={api} auth={auth} />;
}

function SignIn({ auth }) {
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState(null);

  async function submit(e) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      await auth.signIn(email.trim(), password);
    } catch (err) {
      const wrong = /invalid login credentials/i.test(err?.message ?? '');
      setError(new Error(wrong ? 'The email or password is wrong.' : err?.message || 'Could not sign in.'));
      setBusy(false);
    }
  }

  return (
    <main className="signin">
      <form className="card" onSubmit={submit}>
        <div className="brand" style={{ padding: 0 }}>
          <Logo />
          LinguaLink
        </div>
        <div>
          <h1>Admin sign in</h1>
          <p className="muted" style={{ margin: '6px 0 0' }}>
            Manage members, reports, suspensions and appeals.
          </p>
        </div>
        <label className="field">
          Email
          <input
            className="input"
            type="email"
            autoComplete="username"
            placeholder="Enter admin email"
            required
            value={email}
            onChange={(e) => setEmail(e.target.value)}
          />
        </label>
        <label className="field">
          Password
          <input
            className="input"
            type="password"
            autoComplete="current-password"
            placeholder="Enter password"
            required
            value={password}
            onChange={(e) => setPassword(e.target.value)}
          />
        </label>
        <ErrorNotice error={error} />
        <button className="btn primary wide" type="submit" disabled={busy}>
          {busy ? 'Signing in…' : 'Sign in'}
        </button>
        <p className="small muted" style={{ margin: 0 }}>
          Use your LinguaLink account. Only accounts given the admin role can open this panel.
        </p>
      </form>
    </main>
  );
}

function Admin({ api, auth }) {
  const me = useLoad(() => api.me(), []);

  if (me.error?.code === 'not_admin') {
    return (
      <main className="signin">
        <div className="card section" style={{ width: 'min(440px, 100%)', padding: 34 }}>
          <h1 style={{ margin: 0, fontSize: 24 }}>No admin access</h1>
          <p className="muted" style={{ margin: 0 }}>
            This account is not an admin. Ask a LinguaLink admin to give it the admin role, or sign in with
            another account.
          </p>
          <button className="btn primary wide" type="button" onClick={() => auth.signOut()}>
            Sign out
          </button>
        </div>
      </main>
    );
  }
  if (me.error) {
    const outdated = me.error.code === 'database_outdated';
    return (
      <main className="signin">
        <div className="card section" style={{ width: 'min(480px, 100%)', padding: 34 }}>
          <h1 style={{ margin: 0, fontSize: 24 }}>{outdated ? 'The database needs an update' : "Can't open the panel"}</h1>
          {outdated ? (
            <p className="muted" style={{ margin: 0 }}>
              Run <code>supabase/migrations/0004_admin.sql</code> in the Supabase SQL Editor (New query → paste →
              Run), then press Try again.
            </p>
          ) : (
            <ErrorNotice error={me.error} />
          )}
          <div className="actions">
            <button className="btn" type="button" onClick={() => auth.signOut()}>
              Sign out
            </button>
            <button className="btn primary" type="button" disabled={me.loading} onClick={me.reload}>
              {me.loading ? 'Checking…' : 'Try again'}
            </button>
          </div>
        </div>
      </main>
    );
  }
  if (!me.data) return <div className="center">Loading…</div>;
  return <Shell api={api} auth={auth} admin={me.data} />;
}

function Shell({ api, auth, admin }) {
  const [route, go] = useRoute();
  // Counted apart, so one still shows when the other cannot be loaded.
  const reports = useLoad(() => api.reports({ status: 'open' }).then((r) => r.counts), [route.page, route.id]);
  const appeals = useLoad(() => api.appeals({ filter: 'pending' }).then((r) => r.counts), [route.page, route.id]);
  const [search, setSearch] = useState('');
  const page = PAGES[route.page];
  const waiting = {
    reports: [reports.data?.open ?? 0, 'open'],
    appeals: [appeals.data?.pending ?? 0, 'pending'],
  };

  function onSearch(e) {
    e.preventDefault();
    const q = search.trim();
    setSearch('');
    go(q ? `/users?q=${encodeURIComponent(q)}` : '/users');
  }

  return (
    <div className="shell">
      <aside className="sidebar">
        <div className="brand">
          <Logo />
          <span className="label">LinguaLink</span>
        </div>
        {GROUPS.map((group) => (
          <nav className="nav" aria-label={group} key={group}>
            <div className="eyebrow">{group}</div>
            {Object.entries(PAGES)
              .filter(([, p]) => p.group === group)
              .map(([key, p]) => (
            <a
              key={key}
              href={`#/${key}`}
              title={p.title}
              aria-current={route.page === key ? 'page' : undefined}
            >
              <p.icon size={20} aria-hidden="true" />
              <span className="label">{p.title}</span>
              {waiting[key]?.[0] ? (
                <span className="count" aria-label={waiting[key].join(' ')}>
                  {waiting[key][0]}
                </span>
              ) : null}
            </a>
              ))}
          </nav>
        ))}
        <div className="whoami">
          <Avatar name={admin.displayName} url={admin.avatarUrl} />
          <div className="label">
            <b>{admin.displayName || admin.email}</b>
            <small>Administrator</small>
          </div>
        </div>
        <button className="btn" type="button" title="Log out" onClick={() => auth.signOut()}>
          <LogOut size={16} aria-hidden="true" />
          <span className="label">Log out</span>
        </button>
      </aside>
      <div className="main">
        <header className="header">
          <h1>{page.title}</h1>
          <form className="search" onSubmit={onSearch} role="search">
            <Search size={18} aria-hidden="true" />
            <input
              type="search"
              aria-label="Search members"
              placeholder="Search members"
              value={search}
              onChange={(e) => setSearch(e.target.value)}
            />
          </form>
        </header>
        <main className="page">
          {route.page === 'overview' ? <Overview api={api} go={go} /> : null}
          {route.page === 'statistics' ? <Statistics api={api} /> : null}
          {route.page === 'users' ? (
            <Users key={route.query} api={api} query={route.query} userId={route.id} go={go} />
          ) : null}
          {route.page === 'reports' ? <Reports api={api} reportId={route.id} go={go} /> : null}
          {route.page === 'suspensions' ? <Suspensions api={api} go={go} /> : null}
          {route.page === 'appeals' ? <Appeals api={api} appealId={route.id} go={go} /> : null}
          {route.page === 'missions' ? <Missions api={api} missionId={route.id} go={go} /> : null}
          {route.page === 'content' ? <Content api={api} itemKey={route.id} go={go} /> : null}
          {route.page === 'announcements' ? (
            <Announcements api={api} announcementId={route.id} go={go} />
          ) : null}
          {route.page === 'settings' ? <Settings api={api} /> : null}
        </main>
      </div>
    </div>
  );
}
