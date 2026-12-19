// BATI-HAÏTI — profil, notifications, carte des projets
import { html, useState, useEffect, t, sb, q, rpc, errMsg, fmtDate, useApp, setLang, getLang } from './lib.js';
import { Card, Spinner, Empty, ErrorBox, toast, MapPicker } from './ui.js';

export function ProfilePage({ reloadCtx }) {
  const ctx = useApp(); const p = ctx.profile;
  const [f, setF] = useState({ first_name: p.first_name, last_name: p.last_name, phone: p.phone || '', address: p.address || '', secondary_contact: p.secondary_contact || '', preferred_lang: p.preferred_lang });
  const [pro, setPro] = useState(ctx.professional || null); const [pw, setPw] = useState('');
  const save = async (e) => { e.preventDefault();
    try { await q(sb.from('profiles').update(f).eq('id', p.id));
      if (pro) await q(sb.from('professionals').update({ specialty: pro.specialty, registration_body: pro.registration_body, registration_no: pro.registration_no,
        legal_id: pro.legal_id, qualifications: pro.qualifications, references_text: pro.references_text, company_name: pro.company_name }).eq('user_id', p.id));
      setLang(f.preferred_lang); toast('Profil enregistré'); reloadCtx(); } catch (er) { toast(errMsg(er), 'error'); } };
  const changePw = async () => { if (pw.length < 10) { toast('10 caractères minimum', 'warn'); return; }
    const { error } = await sb.auth.updateUser({ password: pw }); if (error) toast(errMsg(error), 'error'); else { toast('Mot de passe modifié'); setPw(''); } };
  const bootstrap = async () => { try { await rpc('bootstrap_admin'); toast('Vous êtes administrateur'); reloadCtx(); } catch (e) { toast(errMsg(e), 'error'); } };
  const set = (k) => (e) => setF({ ...f, [k]: e.target.value });
  const setP = (k) => (e) => setPro({ ...pro, [k]: e.target.value });
  return html`<div className="stack narrow">
    <form className="card" onSubmit=${save}><h1>${t('profile')}</h1>
      <p className="muted">${p.email} · ${t(p.account_type)}</p>
      <div className="grid2">
        <div className="field"><label>${t('first_name')}</label><input value=${f.first_name} onChange=${set('first_name')}/></div>
        <div className="field"><label>${t('last_name')}</label><input value=${f.last_name} onChange=${set('last_name')}/></div>
        <div className="field"><label>${t('phone')}</label><input type="tel" value=${f.phone} onChange=${set('phone')}/></div>
        <div className="field"><label>Langue / Lang</label><select value=${f.preferred_lang} onChange=${set('preferred_lang')}><option value="fr">Français</option><option value="ht">Kreyòl ayisyen</option></select></div>
      </div>
      <div className="field"><label>Adresse</label><textarea rows="2" value=${f.address} onChange=${set('address')}/></div>
      <div className="field"><label>Contact secondaire</label><input value=${f.secondary_contact} onChange=${set('secondary_contact')}/></div>
      ${pro && html`<h2>Profil professionnel <span className=${'badge ' + (pro.verification_status === 'verified' ? 'green' : 'orange')}>${pro.verification_status}</span></h2>
        <div className="grid2">
          <div className="field"><label>Entreprise / cabinet</label><input value=${pro.company_name || ''} onChange=${setP('company_name')}/></div>
          <div className="field"><label>Spécialité</label><input value=${pro.specialty || ''} onChange=${setP('specialty')}/></div>
          <div className="field"><label>Ordre / organisme d'inscription</label><input value=${pro.registration_body || ''} onChange=${setP('registration_body')}/></div>
          <div className="field"><label>N° d'inscription ou d'agrément</label><input value=${pro.registration_no || ''} onChange=${setP('registration_no')}/></div>
          <div className="field"><label>Identifiant légal (NIF, patente…)</label><input value=${pro.legal_id || ''} onChange=${setP('legal_id')}/></div>
        </div>
        <div className="field"><label>Qualifications</label><textarea rows="2" value=${pro.qualifications || ''} onChange=${setP('qualifications')}/></div>
        <div className="field"><label>Références</label><textarea rows="3" value=${pro.references_text || ''} onChange=${setP('references_text')}/></div>
        <p className="hint">Envoyez vos justificatifs (diplôme, carte d'inscription) à l'administrateur ; la vérification se fait auprès de l'organisme compétent.</p>`}
      <button className="primary">${t('save')}</button></form>
    <div className="card"><h2>Sécurité</h2>
      <div className="row"><input type="password" placeholder="Nouveau mot de passe" autoComplete="new-password" value=${pw} onChange=${(e) => setPw(e.target.value)}/>
        <button onClick=${changePw}>Modifier</button></div>
      <p className="hint">La double authentification (2FA) obligatoire pour les agents publics s'active dans les réglages Supabase Auth (MFA) — voir la documentation de déploiement.</p></div>
    ${!ctx.admin_exists && html`<div className="card"><h2>Première installation</h2>
      <p>Aucun administrateur n'existe encore. Le premier compte qui clique ci-dessous devient administrateur de la plateforme.</p>
      <button className="primary" onClick=${bootstrap}>Devenir administrateur</button></div>`}
  </div>`;
}

export function NotificationsPage() {
  const [rows, setRows] = useState(null); const [error, setError] = useState(null);
  const load = () => q(sb.from('notifications').select('*').order('created_at', { ascending: false }).limit(100)).then(setRows).catch(setError);
  useEffect(() => { load(); }, []);
  const readAll = async () => { await sb.from('notifications').update({ read_at: new Date().toISOString() }).is('read_at', null); load(); };
  if (error) return html`<${ErrorBox} error=${error}/>`;
  if (!rows) return html`<${Spinner}/>`;
  return html`<${Card} title=${t('notifications')} actions=${html`<button onClick=${readAll}>Tout marquer comme lu</button>`}>
    ${rows.length === 0 ? html`<${Empty}/>` : rows.map((n) => html`<a key=${n.id} className=${'item block' + (n.read_at ? '' : ' unread')} href=${n.link || '#/tableau-de-bord'}
      onClick=${() => !n.read_at && sb.from('notifications').update({ read_at: new Date().toISOString() }).eq('id', n.id)}>
      <b>${n.title}</b>${n.body ? html`<div>${n.body}</div>` : ''}<div className="muted small">${fmtDate(n.created_at, true)}</div></a>`)}<//>`;
}

export function MapPage() {
  const [pts, setPts] = useState(null);
  useEffect(() => {
    q(sb.from('applications').select('id,reference,status,projects(name,parcels(lat,lng))')).then((rows) => setPts(rows
      .filter((r) => r.projects?.parcels?.lat).map((r) => ({ lat: r.projects.parcels.lat, lng: r.projects.parcels.lng,
        label: `<a href="#/dossier/${r.id}">${(r.projects.name || '').replace(/[<>&]/g, '')}</a><br>${r.reference || 'brouillon'}` }))));
  }, []);
  if (!pts) return html`<${Spinner}/>`;
  return html`<${Card} title="Carte des projets accessibles">
    <${MapPicker} readOnly points=${pts}/>
    <p className="muted small">${pts.length} projet(s) localisé(s). Seuls les dossiers auxquels vous avez accès apparaissent.</p><//>`;
}
