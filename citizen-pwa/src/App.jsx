import { useEffect, useState } from 'react';
import { supabase } from './lib/supabase';
import { t } from './lib/i18n';
import PublicMapView from './components/PublicMapView';
import ReportView from './components/ReportView';

export default function App() {
  const [tab, setTab] = useState('map');
  const [lang, setLang] = useState('en');
  const [online, setOnline] = useState(() => navigator.onLine);
  const [user, setUser] = useState(null);
  const [showAuth, setShowAuth] = useState(false);
  const [authMode, setAuthMode] = useState('signin');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [fullName, setFullName] = useState('');
  const [authErr, setAuthErr] = useState(null);
  const [authBusy, setAuthBusy] = useState(false);

  useEffect(() => {
    const onOnline = () => setOnline(true);
    const onOffline = () => setOnline(false);
    window.addEventListener('online', onOnline);
    window.addEventListener('offline', onOffline);

    supabase.auth.getSession().then(({ data }) => setUser(data.session?.user ?? null));
    const { data: sub } = supabase.auth.onAuthStateChange((_ev, session) => {
      setUser(session?.user ?? null);
    });

    return () => {
      window.removeEventListener('online', onOnline);
      window.removeEventListener('offline', onOffline);
      sub.subscription.unsubscribe();
    };
  }, []);

  async function handleAuth(e) {
    e.preventDefault();
    setAuthErr(null);
    setAuthBusy(true);
    try {
    if (authMode === 'signin') {
      const { error } = await supabase.auth.signInWithPassword({ email: email.trim(), password });
      if (error) setAuthErr(error.message);
      else setShowAuth(false);
    } else {
      const { error } = await supabase.auth.signUp({
        email: email.trim(),
        password,
        options: { data: { full_name: fullName.trim() } },
      });
      if (error) setAuthErr(error.message);
      else setShowAuth(false);
    }
    } catch (err) {
      setAuthErr(err?.message || 'Something went wrong. Please try again.');
    } finally {
      setAuthBusy(false);
    }
  }

  return (
    <div className="shell">
      <header className="topbar">
        <div className="topbar-left">
          <strong className="brand">
            <span className="brandmark" aria-hidden="true">C</span>
            <span>CRISIS<span className="brand-pink">GRID</span></span>
          </strong>
          <span className="pill">
            <span className={`dot ${online ? 'dot-green' : 'dot-red'}`} />
            {online ? t(lang, 'online') : t(lang, 'offline')}
          </span>
        </div>

        <nav className="topbar-actions">
          <button type="button" className={`btn ${tab === 'map' ? 'btn-primary' : 'btn-ghost'}`} onClick={() => setTab('map')}>
            {t(lang, 'tabMap')}
          </button>
          <button type="button" className={`btn ${tab === 'report' ? 'btn-primary' : 'btn-ghost'}`} onClick={() => setTab('report')}>
            {t(lang, 'tabReport')}
          </button>
          <button type="button" className="btn btn-ghost" onClick={() => setLang(l => (l === 'en' ? 'fil' : 'en'))}>
            {lang === 'en' ? 'EN / FIL' : 'FIL / EN'}
          </button>
          {user ? (
            <button type="button" className="btn btn-ghost" onClick={() => supabase.auth.signOut()}>
              {t(lang, 'signOut')}
            </button>
          ) : (
            <button type="button" className="btn btn-ok" onClick={() => setShowAuth(s => !s)}>
              {t(lang, 'signIn')}
            </button>
          )}
        </nav>
      </header>

      {showAuth && !user && (
        <form className="card auth-box stack" onSubmit={handleAuth}>
          <div className="row-between">
            <h2 className="h2">{authMode === 'signin' ? t(lang, 'signIn') : t(lang, 'register')}</h2>
            <button
              type="button"
              className="btn btn-ghost"
              onClick={() => setAuthMode(m => (m === 'signin' ? 'register' : 'signin'))}
            >
              {authMode === 'signin' ? t(lang, 'register') : t(lang, 'signIn')}
            </button>
          </div>
          {authMode === 'register' && (
            <label className="field">
              <span>Full name</span>
              <input name="fullName" autoComplete="name" value={fullName} onChange={e => setFullName(e.target.value)} required />
            </label>
          )}
          <label className="field">
            <span>Email</span>
            <input name="email" autoComplete="email" type="email" value={email} onChange={e => setEmail(e.target.value)} required />
          </label>
          <label className="field">
            <span>Password</span>
            <input name="password" autoComplete={authMode === 'signin' ? 'current-password' : 'new-password'} type="password" value={password} onChange={e => setPassword(e.target.value)} required minLength={6} />
          </label>
          {authErr && <p className="alert-err" role="alert">{authErr}</p>}
          <button type="submit" className="btn btn-primary" disabled={authBusy}>
            {authBusy ? '…' : authMode === 'signin' ? t(lang, 'signIn') : t(lang, 'register')}
          </button>
        </form>
      )}

      <main className="main">
        {tab === 'map' ? <PublicMapView lang={lang} /> : <ReportView lang={lang} user={user} online={online} />}
      </main>
    </div>
  );
}
