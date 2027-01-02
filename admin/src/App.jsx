import {
  BookOpen, ChartColumn, Flag, LogOut, Megaphone, Search, Settings as Gear, SpellCheck, TrendingUp, User,
} from 'lucide-react';
import { useEffect, useMemo, useState } from 'react';

import { Avatar, ErrorNotice, Loading, Logo, PageGuard, useLoad } from './components/ui.jsx';
import { Answers, createAnswers, forgetful, useAnswer } from './lib/answers.js';
import { createApi } from './lib/api.js';
import { usePreferences } from './lib/preferences.js';
import { useRoute } from './lib/route.js';
import { Announcements } from './pages/Announcements.jsx';
import { Content } from './pages/Content.jsx';
import { Missions } from './pages/Missions.jsx';
import { Overview } from './pages/Overview.jsx';
import { Reports } from './pages/Reports.jsx';
import { Settings } from './pages/Settings.jsx';
import { Statistics } from './pages/Statistics.jsx';
import { Users } from './pages/Users.jsx';

const PAGES = {
  overview: { title: 'Overview', icon: ChartColumn, group: 'Admin portal', Page: Overview },
  statistics: { title: 'Statistics', icon: TrendingUp, group: 'Admin portal', Page: Statistics },
  users: { title: 'Manage Users', icon: User, group: 'Admin portal', Page: Users },
  reports: { title: 'Feedback & Reports', icon: Flag, group: 'Admin portal', Page: Reports },
  missions: { title: 'Missions', icon: BookOpen, group: 'Workspace', Page: Missions },
  content: { title: 'Course Content', icon: SpellCheck, group: 'Workspace', Page: Content },
  announcements: { title: 'Announcements', icon: Megaphone, group: 'Workspace', Page: Announcements },
  settings: { title: 'Settings', icon: Gear, group: 'Workspace', Page: Settings },
};
const GROUPS = [...new Set(Object.values(PAGES).map((p) => p.group))];

// Coming back after this long loads the lists on screen again.
const AWAY = 60_000;

const Wait = () => (
  <div className="center">
    <Loading />
  </div>
);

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

  if (session === undefined) return <Wait />;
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
  if (!me.data) return <Wait />;
  return <Signed api={api} auth={auth} admin={me.data} />;
}

/** Holds what the API answered to this admin, until they sign out. */
function Signed({ api, auth, admin }) {
  const [answers] = useState(createAnswers);
  const remembered = useMemo(() => forgetful(api, answers), [api, answers]);

  useEffect(() => {
    let left = Date.now();
    const onChange = () => {
      if (document.hidden) left = Date.now();
      else if (Date.now() - left > AWAY) answers.refresh();
    };
    document.addEventListener('visibilitychange', onChange);
    return () => document.removeEventListener('visibilitychange', onChange);
  }, [answers]);

  return (
    <Answers value={answers}>
      <Shell api={remembered} auth={auth} admin={admin} />
    </Answers>
  );
}

function Shell({ api, auth, admin }) {
  const [route, go] = useRoute(PAGES);
  const preferences = usePreferences(admin.id);
  const { values } = preferences;
  const name = values.nickname.trim() || admin.displayName || admin.email;
  // Share the default queries with both lists in Feedback & Reports.
  const reports = useAnswer(api, 'reports', { status: 'open', page: 1 }, { live: true });
  const appeals = useAnswer(api, 'appeals', { filter: 'pending', page: 1 }, { live: true });
  const [search, setSearch] = useState('');
  const { title, Page } = PAGES[route.page];
  const openReports = reports.data?.counts.open;
  const pendingAppeals = appeals.data?.counts.pending;
  const waiting = (values.reports ? openReports ?? 0 : 0) + (values.appeals ? pendingAppeals ?? 0 : 0);
  const breakdown = [
    values.reports && openReports && `${openReports} open report${openReports === 1 ? '' : 's'}`,
    values.appeals && pendingAppeals && `${pendingAppeals} pending appeal${pendingAppeals === 1 ? '' : 's'}`,
  ].filter(Boolean).join(', ');

  useEffect(() => {
    if (!values.reports && !values.appeals) return;
    const timer = setInterval(() => {
      if (document.hidden) return;
      if (values.reports) reports.reload();
      if (values.appeals) appeals.reload();
    }, AWAY);
    return () => clearInterval(timer);
  }, [values.reports, values.appeals, reports.reload, appeals.reload]);

  useEffect(() => {
    document.title = `${title} · LinguaLink Admin`;
    window.scrollTo(0, 0);
    // New ones come in while the admin works, so the numbers are never old for long.
    for (const list of [reports, appeals]) if (list.at && Date.now() - list.at > AWAY) list.reload();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [title]);

  function onSearch(e) {
    e.preventDefault();
    const q = search.trim();
    setSearch('');
    go(q ? `/users?q=${encodeURIComponent(q)}` : '/users');
  }

  return (
    <div className="shell" data-size={values.size} data-font={values.font}>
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
                  aria-label={key === 'reports' && waiting ? `${p.title}, ${breakdown}` : p.title}
                  title={key === 'reports' && waiting ? `${p.title}, ${breakdown}` : p.title}
                  aria-current={route.page === key ? 'page' : undefined}
                >
                  <p.icon size={20} aria-hidden="true" />
                  <span className="label">{p.title}</span>
                  {key === 'reports' && waiting ? (
                    <span className="count" aria-hidden="true">{waiting}</span>
                  ) : null}
                </a>
              ))}
          </nav>
        ))}
        <a className="whoami" href="#/settings" aria-label="My profile" title="My profile">
          <Avatar name={name} url={admin.avatarUrl} />
          <div className="label">
            <b>{name}</b>
            <small>Administrator</small>
          </div>
        </a>
        <button className="btn" type="button" title="Log out" onClick={() => auth.signOut()}>
          <LogOut size={16} aria-hidden="true" />
          <span className="label">Log out</span>
        </button>
      </aside>
      <div className="main">
        <header className="header">
          <h1>{title}</h1>
          {/* Manage Users has a search of its own. */}
          {route.page === 'users' ? null : (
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
          )}
        </header>
        <main className="page">
          <PageGuard key={route.page}>
            <Page api={api} route={route} go={go} admin={admin} preferences={preferences}
              openReports={openReports} pendingAppeals={pendingAppeals} />
          </PageGuard>
        </main>
      </div>
    </div>
  );
}
