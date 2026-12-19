// BATI-HAÏTI — application principale : routeur, session, mise en page
import { html, React, useState, useEffect, t, sb, configured, rpc, AppCtx, isAgent, isAdmin, can, navigate, getLang, setLang } from './lib.js';
import { createRoot } from 'https://esm.sh/react-dom@18.3.1/client';
import { Logo, Spinner, Toasts, ErrorBox } from './ui.js';
import { Home, Login, Register } from './pages-public.js';
import { Dashboard, NewProject, ApplicationPage } from './pages-dossier.js';
import { CorrespondencesPage, CorrespondenceView } from './pages-corr.js';
import { AdminPage } from './pages-admin.js';
import { ProfilePage, NotificationsPage, MapPage } from './pages-misc.js';

function useRoute() {
  const parse = () => { const [path, qs] = (location.hash.slice(1) || '/').split('?'); return { path, query: new URLSearchParams(qs) }; };
  const [r, setR] = useState(parse());
  useEffect(() => { const h = () => { setR(parse()); scrollTo(0, 0); }; addEventListener('hashchange', h); return () => removeEventListener('hashchange', h); }, []);
  return r;
}

function App() {
  const route = useRoute();
  const [session, setSession] = useState(undefined); const [ctx, setCtx] = useState(null); const [error, setError] = useState(null);
  const [unread, setUnread] = useState(0); const [online, setOnline] = useState(navigator.onLine); const [, force] = useState(0);
  const [menu, setMenu] = useState(false);

  const loadCtx = async () => { try { setCtx(await rpc('my_context')); } catch (e) { setError(e); } };
  useEffect(() => {
    if (!configured) return;
    sb.auth.getSession().then(({ data }) => setSession(data.session));
    const { data: sub } = sb.auth.onAuthStateChange((_e, s) => setSession(s));
    const on = () => setOnline(true), off = () => setOnline(false);
    addEventListener('online', on); addEventListener('offline', off);
    return () => { sub.subscription.unsubscribe(); removeEventListener('online', on); removeEventListener('offline', off); };
  }, []);
  useEffect(() => {
    if (!session) { setCtx(null); return; }
    loadCtx();
    const count = () => sb.from('notifications').select('id', { count: 'exact', head: true }).is('read_at', null).then(({ count }) => setUnread(count || 0));
    count();
    const ch = sb.channel('notif').on('postgres_changes', { event: '*', schema: 'public', table: 'notifications', filter: `user_id=eq.${session.user.id}` }, count).subscribe();
    return () => sb.removeChannel(ch);
  }, [session?.user?.id]);
  useEffect(() => { setMenu(false); }, [route.path]);

  if (!configured) return html`<div className="auth-page"><div className="card auth"><${Logo}/><h1>Configuration requise</h1>
    <p>Renseignez l'URL du projet Supabase et la clé publique (anon) dans <code>web/config.js</code>, puis republiez.</p></div></div>`;
  if (session === undefined) return html`<${Spinner}/>`;

  const p = route.path; const seg = p.split('/').filter(Boolean);
  const publicPage = !session || ['', 'connexion', 'inscription'].includes(seg[0] || '');
  if (session && ['connexion', 'inscription'].includes(seg[0])) { navigate('/tableau-de-bord'); return null; }
  if (!session && seg[0] && !['connexion', 'inscription'].includes(seg[0])) { navigate('/connexion'); return null; }
  if (session && !ctx) return error ? html`<div className="main"><${ErrorBox} error=${error}/></div>` : html`<${Spinner}/>`;

  let page;
  if (!session) page = seg[0] === 'connexion' ? html`<${Login}/>` : seg[0] === 'inscription' ? html`<${Register}/>` : html`<${Home}/>`;
  else switch (seg[0] || '') {
    case '': case 'tableau-de-bord': page = html`<${Dashboard}/>`; break;
    case 'nouveau-projet': page = html`<${NewProject}/>`; break;
    case 'dossier': page = html`<${ApplicationPage} key=${seg[1]} id=${seg[1]} query=${route.query}/>`; break;
    case 'correspondances': page = html`<${CorrespondencesPage}/>`; break;
    case 'correspondance': page = html`<${CorrespondenceView} key=${seg[1]} id=${seg[1]}/>`; break;
    case 'notifications': page = html`<${NotificationsPage}/>`; break;
    case 'profil': page = html`<${ProfilePage} reloadCtx=${loadCtx}/>`; break;
    case 'carte': page = html`<${MapPage}/>`; break;
    case 'admin': page = html`<${AdminPage}/>`; break;
    default: page = html`<${ErrorBox} error=${new Error('Page introuvable')}/>`;
  }
  const link = (href, label, key) => html`<a href=${'#' + href} className=${seg[0] === key ? 'on' : ''}>${label}</a>`;
  const switchLang = () => { setLang(getLang() === 'fr' ? 'ht' : 'fr'); force((x) => x + 1); };
  return html`<${AppCtx.Provider} value=${ctx}>
    <header className="topbar no-print">
      <a href="#/" className="brand"><${Logo}/></a>
      ${session && html`<button className="menu-btn" aria-label="Menu" onClick=${() => setMenu(!menu)}>☰</button>
        <nav className=${'mainnav' + (menu ? ' open' : '')}>
          ${link('/tableau-de-bord', isAgent(ctx) ? t('inbox') : t('dashboard'), 'tableau-de-bord')}
          ${link('/correspondances', t('correspondences'), 'correspondances')}
          ${link('/carte', t('map'), 'carte')}
          ${link('/notifications', html`${t('notifications')}${unread ? html` <span className="pill red">${unread}</span>` : ''}`, 'notifications')}
          ${isAdmin(ctx) && link('/admin', t('admin'), 'admin')}
          ${link('/profil', t('profile'), 'profil')}
          <button className="ghost" onClick=${() => sb.auth.signOut().then(() => navigate('/'))}>${t('logout')}</button></nav>`}
      ${!session && html`<nav className="mainnav pub"><a href="#/connexion">${t('login')}</a><a className="button primary" href="#/inscription">${t('register')}</a></nav>`}
      <button className="lang" onClick=${switchLang} title="Langue / Lang">${getLang() === 'fr' ? 'Kreyòl' : 'Français'}</button>
    </header>
    ${!online && html`<div className="offline">${t('offline')}</div>`}
    <main className=${publicPage ? 'main public' : 'main'}>${page}</main>
    <footer className="footer no-print"><span>BATI-HAÏTI — ${t('slogan')}</span><span className="muted">${t('disclaimer')}</span></footer>
    <${Toasts}/>
  <//>`;
}

createRoot(document.getElementById('root')).render(html`<${App}/>`);
if ('serviceWorker' in navigator) navigator.serviceWorker.register('/sw.js').catch(() => {});
