// BATI-HAÏTI — pages publiques : accueil, connexion, inscription
import { html, useState, useEffect, t, sb, q, errMsg, navigate, getLang } from './lib.js';
import { Logo, ErrorBox } from './ui.js';

export function Home() {
  const [munis, setMunis] = useState([]);
  useEffect(() => { q(sb.from('municipalities').select('name,is_active').eq('is_active', true).order('name')).then(setMunis).catch(() => {}); }, []);
  const ht = getLang() === 'ht';
  return html`<div className="home">
    <section className="hero">
      <div className="hero-text">
        <h1>${ht ? 'Pèmi konstwi w, swiv li sou entènèt.' : 'Votre permis de construire, préparé et suivi en ligne.'}</h1>
        <p className="lead">${t('slogan')}</p>
        <p>${ht ? 'Pwopriyetè, achitèk, enjenyè, kontraktè, meri ak ministè travay ansanm sou menm dosye a.'
                : 'Propriétaires, architectes, ingénieurs, constructeurs, mairies et ministères travaillent sur un même dossier, en toute transparence.'}</p>
        <div className="row"><a className="button primary big" href="#/inscription">${t('register')}</a>
          <a className="button big" href="#/connexion">${t('login')}</a></div>
      </div>
      <div className="hero-art" aria-hidden="true">
        <svg viewBox="0 0 320 240"><rect x="0" y="0" width="320" height="240" rx="20" fill="#e8eef9"/>
          <g stroke="#0b3d91" strokeWidth="2" fill="none" opacity=".35">${[40, 80, 120, 160, 200].map((y) => html`<line key=${y} x1="20" y1=${y} x2="300" y2=${y}/>`)}
            ${[60, 120, 180, 240].map((x) => html`<line key=${x} x1=${x} y1="20" x2=${x} y2="220"/>`)}</g>
          <path d="M70 200V120l90-60 90 60v80z" fill="#fff" stroke="#0b3d91" strokeWidth="4"/>
          <rect x="140" y="150" width="40" height="50" fill="#0b3d91"/><rect x="95" y="135" width="30" height="25" fill="#9fb6e0"/>
          <rect x="195" y="135" width="30" height="25" fill="#9fb6e0"/><rect x="60" y="200" width="200" height="6" fill="#d21034"/>
          <circle cx="262" cy="64" r="22" fill="#1f8a4c"/><path d="M251 64l8 8 15-16" stroke="#fff" strokeWidth="5" fill="none"/></svg>
      </div>
    </section>
    <section className="steps3">
      ${[['1', ht ? 'Prepare dosye a' : 'Préparez le dossier', ht ? 'Ranpli fòmilè yo, voye plan yo, envite achitèk ou.' : 'Remplissez les formulaires, déposez les plans, invitez votre architecte et votre constructeur.'],
         ['2', ht ? 'Soumèt bay meri a' : 'Déposez à la mairie', ht ? 'Ou resevwa yon nimewo dosye touswit.' : 'Vous recevez immédiatement un numéro de dossier et un récépissé.'],
         ['3', ht ? 'Swiv chak etap' : 'Suivez chaque étape', ht ? 'Notifikasyon, korespondans ak desizyon otorite a, tout nan yon sèl kote.' : 'Notifications, correspondances et décision de l\'autorité, au même endroit.']]
        .map(([n, h, p]) => html`<div className="card" key=${n}><span className="num">${n}</span><h3>${h}</h3><p>${p}</p></div>`)}
    </section>
    <section className="card">
      <h2>${ht ? 'Komin ki ouvri' : 'Communes ouvertes (phase pilote)'}</h2>
      <p>${munis.map((m) => m.name).join(' · ') || '—'}</p>
      <p className="muted small">${t('disclaimer')}</p>
    </section>
  </div>`;
}

export function Login() {
  const [email, setEmail] = useState(''); const [pw, setPw] = useState('');
  const [error, setError] = useState(null); const [busy, setBusy] = useState(false); const [info, setInfo] = useState('');
  const submit = async (e) => {
    e.preventDefault(); setBusy(true); setError(null);
    const { error } = await sb.auth.signInWithPassword({ email: email.trim(), password: pw });
    setBusy(false);
    if (error) setError(error); else navigate('/tableau-de-bord');
  };
  const reset = async () => {
    if (!email) { setError(new Error('Indiquez d\'abord votre adresse électronique.')); return; }
    const { error } = await sb.auth.resetPasswordForEmail(email.trim(), { redirectTo: location.origin + '/#/profil' });
    if (error) setError(error); else setInfo('Un lien de réinitialisation vous a été envoyé.');
  };
  return html`<div className="auth-page"><form className="card auth" onSubmit=${submit}>
    <${Logo}/><h1>${t('login')}</h1>
    <${ErrorBox} error=${error}/>${info && html`<div className="alert ok">${info}</div>`}
    <div className="field"><label htmlFor="em">${t('email')}</label><input id="em" type="email" autoComplete="email" required value=${email} onChange=${(e) => setEmail(e.target.value)}/></div>
    <div className="field"><label htmlFor="pw">${t('password')}</label><input id="pw" type="password" autoComplete="current-password" required value=${pw} onChange=${(e) => setPw(e.target.value)}/></div>
    <button className="primary big" disabled=${busy}>${busy ? t('loading') : t('login')}</button>
    <button type="button" className="link" onClick=${reset}>Mot de passe oublié ?</button>
    <p>Pas encore de compte ? <a href="#/inscription">${t('register')}</a></p>
  </form></div>`;
}

export function Register() {
  const [f, setF] = useState({ account_type: 'owner', first_name: '', last_name: '', email: '', phone: '', password: '', company_name: '', terms: false });
  const [error, setError] = useState(null); const [done, setDone] = useState(false); const [busy, setBusy] = useState(false);
  const set = (k) => (e) => setF({ ...f, [k]: e.target.type === 'checkbox' ? e.target.checked : e.target.value });
  const submit = async (e) => {
    e.preventDefault(); setError(null);
    if (f.password.length < 10) { setError(new Error('Le mot de passe doit contenir au moins 10 caractères.')); return; }
    if (!f.terms) { setError(new Error('Vous devez accepter les conditions d\'utilisation.')); return; }
    setBusy(true);
    const { data, error } = await sb.auth.signUp({ email: f.email.trim(), password: f.password, options: {
      emailRedirectTo: location.origin + '/#/tableau-de-bord',
      data: { account_type: f.account_type, first_name: f.first_name.trim(), last_name: f.last_name.trim(),
              phone: f.phone.trim(), company_name: f.company_name.trim(), lang: getLang() } } });
    setBusy(false);
    if (error) setError(error); else if (data.session) navigate('/tableau-de-bord'); else setDone(true);
  };
  if (done) return html`<div className="auth-page"><div className="card auth"><${Logo}/><h1>Vérifiez votre messagerie</h1>
    <p>Un courriel de confirmation a été envoyé à <b>${f.email}</b>. Cliquez sur le lien pour activer votre compte.</p></div></div>`;
  const pro = ['architect', 'engineer', 'contractor'].includes(f.account_type);
  return html`<div className="auth-page"><form className="card auth wide" onSubmit=${submit}>
    <${Logo}/><h1>${t('register')}</h1><${ErrorBox} error=${error}/>
    <fieldset className="field"><legend>${t('account_type')}</legend><div className="choice-grid">
      ${['owner', 'architect', 'engineer', 'contractor', 'public_agent'].map((k) => html`
        <label key=${k} className=${'choice' + (f.account_type === k ? ' on' : '')}>
          <input type="radio" name="at" checked=${f.account_type === k} onChange=${() => setF({ ...f, account_type: k })}/>${t(k)}</label>`)}</div>
      ${f.account_type === 'public_agent' && html`<small className="hint">Votre compte sera activé par l'administrateur BATI-HAÏTI après confirmation de votre fonction par votre institution.</small>`}
      ${pro && html`<small className="hint">Vos justificatifs professionnels seront vérifiés par l'administrateur.</small>`}
    </fieldset>
    <div className="grid2">
      <div className="field"><label htmlFor="fn">${t('first_name')} *</label><input id="fn" required value=${f.first_name} onChange=${set('first_name')}/></div>
      <div className="field"><label htmlFor="ln">${t('last_name')} *</label><input id="ln" required value=${f.last_name} onChange=${set('last_name')}/></div>
      <div className="field"><label htmlFor="em">${t('email')} *</label><input id="em" type="email" required autoComplete="email" value=${f.email} onChange=${set('email')}/></div>
      <div className="field"><label htmlFor="ph">${t('phone')}</label><input id="ph" type="tel" value=${f.phone} onChange=${set('phone')}/></div>
      ${pro && html`<div className="field"><label htmlFor="co">Entreprise / cabinet</label><input id="co" value=${f.company_name} onChange=${set('company_name')}/></div>`}
      <div className="field"><label htmlFor="pw">${t('password')} * <small>(10 caractères min.)</small></label><input id="pw" type="password" autoComplete="new-password" required value=${f.password} onChange=${set('password')}/></div>
    </div>
    <label className="check"><input type="checkbox" checked=${f.terms} onChange=${set('terms')}/>
      J'accepte les conditions d'utilisation et la politique de confidentialité de BATI-HAÏTI.</label>
    <button className="primary big" disabled=${busy}>${busy ? t('loading') : t('register')}</button>
    <p>Déjà inscrit ? <a href="#/connexion">${t('login')}</a></p>
  </form></div>`;
}
