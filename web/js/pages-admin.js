// BATI-HAÏTI — administration de la plateforme
import { html, useState, useEffect, L, sb, q, rpc, errMsg, fmtDate, useApp, isAdmin, loadStatusLabels, statusLabel } from './lib.js';
import { Card, Tabs, Spinner, Empty, ErrorBox, toast } from './ui.js';

export function AdminPage() {
  const ctx = useApp();
  const [tab, setTab] = useState('stats');
  if (!isAdmin(ctx)) return html`<${ErrorBox} error=${new Error('Accès réservé à l\'administrateur BATI-HAÏTI.')}/>`;
  const tabs = [['stats', 'Statistiques'], ['users', 'Comptes et rôles'], ['pros', 'Professionnels'], ['orgs', 'Communes et institutions'],
    ['signatories', 'Signataires'], ['requirements', 'Pièces requises'], ['templates', 'Modèles de lettres'], ['audit', 'Journal d\'activité']];
  return html`<div className="stack"><div className="page-h"><h1>Administration</h1></div>
    <${Tabs} tabs=${tabs.map(([key, label]) => ({ key, label }))} current=${tab} onChange=${setTab}/>
    ${tab === 'stats' && html`<${Stats}/>`}${tab === 'users' && html`<${Users}/>`}${tab === 'pros' && html`<${Pros}/>`}
    ${tab === 'orgs' && html`<${Orgs}/>`}${tab === 'signatories' && html`<${Signatories}/>`}
    ${tab === 'requirements' && html`<${Requirements}/>`}${tab === 'templates' && html`<${Templates}/>`}${tab === 'audit' && html`<${Audit}/>`}
  </div>`;
}

const useLoad = (fn, deps = []) => {
  const [data, setData] = useState(null); const [error, setError] = useState(null); const [k, setK] = useState(0);
  useEffect(() => { setError(null); fn().then(setData).catch(setError); }, [...deps, k]);
  return [data, error, () => setK(k + 1)];
};

function Stats() {
  const [s, error] = useLoad(async () => { await loadStatusLabels(); return rpc('admin_stats'); });
  if (error) return html`<${ErrorBox} error=${error}/>`;
  if (!s) return html`<${Spinner}/>`;
  return html`<div className="stack"><div className="kpis">
    <div className="kpi"><b>${s.users}</b><span>Utilisateurs</span></div><div className="kpi"><b>${s.projects}</b><span>Projets</span></div>
    <div className="kpi"><b>${s.submitted}</b><span>Dossiers soumis</span></div><div className="kpi"><b>${s.applications - s.submitted}</b><span>Brouillons</span></div></div>
    <div className="grid2">
      <${Card} title="Utilisateurs par profil"><ul className="list">${Object.entries(s.users_by_type || {}).map(([k, v]) => html`<li key=${k} className="row between"><span>${k}</span><b>${v}</b></li>`)}</ul><//>
      <${Card} title="Dossiers par statut"><ul className="list">${Object.entries(s.by_status).map(([k, v]) => html`<li key=${k} className="row between"><span>${statusLabel(k, false)}</span><b>${v}</b></li>`)}</ul><//>
      <${Card} title="Répartition par commune"><ul className="list">${s.by_municipality.map((m) => html`<li key=${m.name} className="row between"><span>${m.name}</span><b>${m.n}</b></li>`)}</ul><//>
      <${Card} title="Activité des institutions (correspondances émises)"><ul className="list">${s.institution_activity.map((m) => html`<li key=${m.name} className="row between"><span>${m.name}</span><b>${m.correspondences}</b></li>`)}</ul><//>
    </div></div>`;
}

function Users() {
  const [search, setSearch] = useState('');
  const [data, error, reload] = useLoad(async () => {
    let qq = sb.from('profiles').select('id,first_name,last_name,email,account_type,created_at').order('created_at', { ascending: false }).limit(100);
    if (search) qq = qq.or(`email.ilike.%${search}%,last_name.ilike.%${search}%`);
    const users = await q(qq);
    const roles = await q(sb.from('user_roles').select('id,user_id,role_code,job_title,organizations(name)').is('revoked_at', null).in('user_id', users.map((u) => u.id)));
    const [allRoles, orgs] = await Promise.all([q(sb.from('roles').select('*')), q(sb.from('organizations').select('id,name,type').order('name'))]);
    return { users, roles, allRoles, orgs };
  }, [search]);
  const [f, setF] = useState({ email: '', role: '', org: '', job: '' });
  if (error) return html`<${ErrorBox} error=${error}/>`;
  if (!data) return html`<${Spinner}/>`;
  const role = data.allRoles.find((r) => r.code === f.role);
  const grant = async (e) => { e.preventDefault();
    try { await rpc('admin_grant_role', { p_email: f.email, p_role: f.role, p_org: f.org || null, p_job_title: f.job || null }); toast('Rôle attribué'); reload(); }
    catch (er) { toast(errMsg(er), 'error'); } };
  const revoke = async (id) => { if (!confirm('Retirer ce rôle ?')) return;
    try { await rpc('admin_revoke_role', { p_user_role: id }); reload(); } catch (er) { toast(errMsg(er), 'error'); } };
  return html`<div className="grid-side">
    <${Card} title="Comptes" actions=${html`<input type="search" placeholder="E-mail ou nom" value=${search} onChange=${(e) => setSearch(e.target.value)}/>`}>
      <div className="table-wrap"><table><thead><tr><th>Nom</th><th>E-mail</th><th>Profil</th><th>Rôles actifs</th></tr></thead><tbody>
      ${data.users.map((u) => html`<tr key=${u.id}><td>${u.first_name} ${u.last_name}</td><td>${u.email}</td><td>${u.account_type}</td>
        <td>${data.roles.filter((r) => r.user_id === u.id).map((r) => html`<span key=${r.id} className="chip on">${r.role_code}${r.organizations ? ' @ ' + r.organizations.name : ''}
          <button className="link" onClick=${() => revoke(r.id)} aria-label="Retirer">✕</button></span>`)}</td></tr>`)}</tbody></table></div><//>
    <form className="card" onSubmit=${grant}><h2>Habiliter un agent</h2>
      <p className="hint">La personne doit d'abord créer son compte (profil « Agent d'une mairie ou d'un ministère »). N'attribuez une fonction qu'après confirmation écrite de son institution.</p>
      <div className="field"><label>E-mail du compte</label><input type="email" required value=${f.email} onChange=${(e) => setF({ ...f, email: e.target.value })}/></div>
      <div className="field"><label>Rôle</label><select required value=${f.role} onChange=${(e) => setF({ ...f, role: e.target.value, org: '' })}><option value="">—</option>
        ${data.allRoles.map((r) => html`<option key=${r.code} value=${r.code}>${r.name_fr}</option>`)}</select></div>
      ${role?.org_type && html`<div className="field"><label>Organisation</label><select required value=${f.org} onChange=${(e) => setF({ ...f, org: e.target.value })}><option value="">—</option>
        ${data.orgs.filter((o) => o.type === role.org_type).map((o) => html`<option key=${o.id} value=${o.id}>${o.name}</option>`)}</select></div>`}
      <div className="field"><label>Fonction affichée</label><input value=${f.job} onChange=${(e) => setF({ ...f, job: e.target.value })}/></div>
      <button className="primary">Attribuer</button></form></div>`;
}

function Pros() {
  const [data, error, reload] = useLoad(async () => {
    const pros = await q(sb.from('professionals').select('*').order('created_at', { ascending: false }));
    const profiles = pros.length ? await q(sb.from('profiles').select('id,first_name,last_name,email').in('id', pros.map((p) => p.user_id))) : [];
    return { pros, profiles };
  });
  if (error) return html`<${ErrorBox} error=${error}/>`;
  if (!data) return html`<${Spinner}/>`;
  const set = async (u, s) => { try { await rpc('admin_verify_professional', { p_user: u, p_status: s }); reload(); } catch (e) { toast(errMsg(e), 'error'); } };
  return html`<${Card} title="Vérification des professionnels">${data.pros.length === 0 ? html`<${Empty}/>` : html`<div className="table-wrap"><table>
    <thead><tr><th>Nom</th><th>Profession</th><th>Inscription</th><th>Statut</th><th></th></tr></thead><tbody>
    ${data.pros.map((p) => { const u = data.profiles.find((x) => x.id === p.user_id) || {};
      return html`<tr key=${p.id}><td>${u.first_name} ${u.last_name}<div className="muted small">${u.email} ${p.company_name ? '· ' + p.company_name : ''}</div></td>
      <td>${p.profession}${p.specialty ? ' · ' + p.specialty : ''}</td><td>${p.registration_body || ''} ${p.registration_no || '—'}</td><td>${p.verification_status}</td>
      <td className="row"><button onClick=${() => set(p.user_id, 'verified')}>Vérifié</button><button className="ghost" onClick=${() => set(p.user_id, 'rejected')}>Rejeter</button></td></tr>`; })}
    </tbody></table></div>`}<p className="hint">Vérifiez les justificatifs auprès de l'ordre ou de l'organisme compétent avant de valider. L'analyse d'un document ne suffit pas à l'authentifier.</p><//>`;
}

function Orgs() {
  const [data, error, reload] = useLoad(async () => ({
    munis: await q(sb.from('municipalities').select('*').order('name')),
    orgs: await q(sb.from('organizations').select('*, institutions(*)').order('name')),
    depts: await q(sb.from('departments').select('*').order('id')),
  }));
  const [m, setM] = useState({ name: '', code: '', department_id: 8 });
  const [o, setO] = useState({ name: '', type: 'ministry', acronym: '', competence: '', ref_prefix: '' });
  if (error) return html`<${ErrorBox} error=${error}/>`;
  if (!data) return html`<${Spinner}/>`;
  const act = async (p, msg) => { try { const { error } = await p; if (error) throw error; toast(msg); reload(); } catch (e) { toast(errMsg(e), 'error'); } };
  const addMuni = async (e) => { e.preventDefault();
    try { const r = await q(sb.from('municipalities').insert({ ...m, code: m.code.toUpperCase(), department_id: +m.department_id }).select().single());
      await q(sb.from('organizations').insert({ type: 'municipality', name: 'Mairie de ' + r.name, municipality_id: r.id, ref_prefix: 'M' + r.code }));
      toast('Commune ajoutée (inactive)'); setM({ ...m, name: '', code: '' }); reload(); } catch (er) { toast(errMsg(er), 'error'); } };
  const addOrg = async (e) => { e.preventDefault();
    try { const r = await q(sb.from('organizations').insert({ name: o.name, type: o.type, ref_prefix: o.ref_prefix || null }).select().single());
      await q(sb.from('institutions').insert({ organization_id: r.id, acronym: o.acronym, competence: o.competence }));
      toast('Institution ajoutée'); setO({ ...o, name: '', acronym: '', competence: '', ref_prefix: '' }); reload(); } catch (er) { toast(errMsg(er), 'error'); } };
  return html`<div className="grid2">
    <${Card} title="Communes"><ul className="list">${data.munis.map((x) => html`<li key=${x.id} className="row between">
      <span>${x.name} <span className="muted">(${x.code})</span></span>
      <label className="check"><input type="checkbox" checked=${x.is_active} onChange=${(e) => act(sb.from('municipalities').update({ is_active: e.target.checked }).eq('id', x.id), 'Commune mise à jour')}/> ouverte</label></li>`)}</ul>
      <form onSubmit=${addMuni} className="stack"><h3>Ajouter une commune</h3>
        <div className="grid2"><input required placeholder="Nom" value=${m.name} onChange=${(e) => setM({ ...m, name: e.target.value })}/>
        <input required placeholder="Code (IHSI à confirmer)" value=${m.code} onChange=${(e) => setM({ ...m, code: e.target.value })}/></div>
        <select value=${m.department_id} onChange=${(e) => setM({ ...m, department_id: e.target.value })}>${data.depts.map((d) => html`<option key=${d.id} value=${d.id}>${d.name_fr}</option>`)}</select>
        <button>Ajouter</button></form><//>
    <${Card} title="Organisations"><ul className="list">${data.orgs.map((x) => html`<li key=${x.id}>
      <b>${x.name}</b> <span className="muted">${x.type}${(Array.isArray(x.institutions) ? x.institutions.length : x.institutions) ? ' · consultable' : ''}</span>
      <div className="row small"><input placeholder="Adresse" value=${x.address || ''} onBlur=${(e) => e.target.value !== (x.address || '') && act(sb.from('organizations').update({ address: e.target.value }).eq('id', x.id), 'Enregistré')}/>
        <input placeholder="Téléphone" value=${x.phone || ''} onBlur=${(e) => e.target.value !== (x.phone || '') && act(sb.from('organizations').update({ phone: e.target.value }).eq('id', x.id), 'Enregistré')}/>
        <input placeholder="Service" value=${x.service_name || ''} onBlur=${(e) => e.target.value !== (x.service_name || '') && act(sb.from('organizations').update({ service_name: e.target.value }).eq('id', x.id), 'Enregistré')}/></div></li>`)}</ul>
      <form onSubmit=${addOrg} className="stack"><h3>Ajouter un ministère ou organisme consultable</h3>
        <input required placeholder="Nom officiel" value=${o.name} onChange=${(e) => setO({ ...o, name: e.target.value })}/>
        <div className="grid2"><select value=${o.type} onChange=${(e) => setO({ ...o, type: e.target.value })}><option value="ministry">Ministère</option><option value="public_agency">Organisme public</option></select>
          <input placeholder="Sigle" value=${o.acronym} onChange=${(e) => setO({ ...o, acronym: e.target.value })}/></div>
        <input placeholder="Domaine de compétence" value=${o.competence} onChange=${(e) => setO({ ...o, competence: e.target.value })}/>
        <input placeholder="Préfixe des références (ex. MTPTC)" value=${o.ref_prefix} onChange=${(e) => setO({ ...o, ref_prefix: e.target.value })}/>
        <button>Ajouter</button></form><//></div>`;
}

function Signatories() {
  const [data, error, reload] = useLoad(async () => ({
    sigs: await q(sb.from('signatories').select('*, organizations(name)').order('created_at', { ascending: false })),
    orgs: await q(sb.from('organizations').select('id,name,type').neq('type', 'platform').order('name')),
  }));
  const [f, setF] = useState({ email: '', org: '', title: '', decide: false, ref: '', to: '' });
  if (error) return html`<${ErrorBox} error=${error}/>`;
  if (!data) return html`<${Spinner}/>`;
  const add = async (e) => { e.preventDefault();
    try { await rpc('admin_set_signatory', { p_email: f.email, p_org: f.org, p_title: f.title, p_can_decide: f.decide, p_delegation_ref: f.ref, p_valid_to: f.to || null });
      toast('Signataire enregistré'); reload(); } catch (er) { toast(errMsg(er), 'error'); } };
  return html`<div className="grid-side">
    <${Card} title="Signataires désignés"><ul className="list">${data.sigs.map((s) => html`<li key=${s.id}><b>${s.title}</b> — ${s.organizations?.name}
      ${s.can_issue_decisions ? html` <span className="badge green">peut décider</span>` : ''}<div className="muted small">Délégation : ${s.delegation_ref || '—'} · du ${fmtDate(s.valid_from)} ${s.valid_to ? 'au ' + fmtDate(s.valid_to) : ''}</div></li>`)}</ul><//>
    <form className="card" onSubmit=${add}><h2>Désigner un signataire</h2>
      <p className="hint">Uniquement sur présentation de l'acte de nomination ou de délégation de l'institution.</p>
      <div className="field"><label>E-mail de l'agent</label><input type="email" required value=${f.email} onChange=${(e) => setF({ ...f, email: e.target.value })}/></div>
      <div className="field"><label>Institution</label><select required value=${f.org} onChange=${(e) => setF({ ...f, org: e.target.value })}><option value="">—</option>
        ${data.orgs.map((o) => html`<option key=${o.id} value=${o.id}>${o.name}</option>`)}</select></div>
      <div className="field"><label>Titre (affiché sous la signature)</label><input required value=${f.title} onChange=${(e) => setF({ ...f, title: e.target.value })}/></div>
      <div className="field"><label>Référence de l'acte de délégation</label><input required value=${f.ref} onChange=${(e) => setF({ ...f, ref: e.target.value })}/></div>
      <div className="field"><label>Fin de validité</label><input type="date" value=${f.to} onChange=${(e) => setF({ ...f, to: e.target.value })}/></div>
      <label className="check"><input type="checkbox" checked=${f.decide} onChange=${(e) => setF({ ...f, decide: e.target.checked })}/> Habilité à enregistrer les décisions de permis</label>
      <button className="primary">Enregistrer</button></form></div>`;
}

function Requirements() {
  const [data, error, reload] = useLoad(async () => ({
    reqs: await q(sb.from('requirements').select('*, municipalities(name), regulations(reference,title)').order('created_at')),
    regs: await q(sb.from('regulations').select('*').order('created_at')),
    cats: await q(sb.from('document_categories').select('*').order('position')),
    munis: await q(sb.from('municipalities').select('id,name').order('name')),
    types: await q(sb.from('project_types').select('*')),
  }));
  const [r, setR] = useState({ reference: '', title: '', source_url: '', notes: '' });
  const [f, setF] = useState({ municipality_id: '', project_type_code: '', document_category_code: '', regulation_id: '', is_mandatory: true, responsible_role: 'owner' });
  const ctx = useApp();
  if (error) return html`<${ErrorBox} error=${error}/>`;
  if (!data) return html`<${Spinner}/>`;
  const run = async (p, msg) => { try { const { error } = await p; if (error) throw error; toast(msg); reload(); } catch (e) { toast(errMsg(e), 'error'); } };
  return html`<div className="stack">
    <div className="alert info">N'ajoutez que des exigences issues d'un texte officiel vérifié. Chaque pièce requise doit citer sa référence réglementaire ; elle n'est appliquée aux dossiers qu'une fois « publiée ».</div>
    <div className="grid2">
      <form className="card" onSubmit=${(e) => { e.preventDefault(); run(sb.from('regulations').insert({ ...r, verified_by: ctx.profile.id, verified_at: new Date().toISOString() }), 'Référence ajoutée'); }}>
        <h2>1. Référence réglementaire vérifiée</h2>
        <input required placeholder="Référence (ex. n° de loi, arrêté…)" value=${r.reference} onChange=${(e) => setR({ ...r, reference: e.target.value })}/>
        <input required placeholder="Intitulé" value=${r.title} onChange=${(e) => setR({ ...r, title: e.target.value })}/>
        <input placeholder="Lien vers la source" value=${r.source_url} onChange=${(e) => setR({ ...r, source_url: e.target.value })}/>
        <textarea placeholder="Notes (qui a confirmé, quand)" value=${r.notes} onChange=${(e) => setR({ ...r, notes: e.target.value })}/>
        <button>Ajouter</button></form>
      <form className="card" onSubmit=${(e) => { e.preventDefault(); run(sb.from('requirements').insert({ ...f, municipality_id: f.municipality_id || null, project_type_code: f.project_type_code || null, status: 'draft' }), 'Exigence ajoutée (brouillon)'); }}>
        <h2>2. Pièce requise</h2>
        <select required value=${f.document_category_code} onChange=${(e) => setF({ ...f, document_category_code: e.target.value })}><option value="">— Pièce —</option>
          ${data.cats.map((c) => html`<option key=${c.code} value=${c.code}>${c.name_fr}</option>`)}</select>
        <select required value=${f.regulation_id} onChange=${(e) => setF({ ...f, regulation_id: e.target.value })}><option value="">— Fondement réglementaire —</option>
          ${data.regs.map((x) => html`<option key=${x.id} value=${x.id}>${x.reference} — ${x.title}</option>`)}</select>
        <select value=${f.municipality_id} onChange=${(e) => setF({ ...f, municipality_id: e.target.value })}><option value="">Toutes les communes</option>
          ${data.munis.map((x) => html`<option key=${x.id} value=${x.id}>${x.name}</option>`)}</select>
        <select value=${f.project_type_code} onChange=${(e) => setF({ ...f, project_type_code: e.target.value })}><option value="">Tous types de projets</option>
          ${data.types.map((x) => html`<option key=${x.code} value=${x.code}>${x.name_fr}</option>`)}</select>
        <select value=${f.responsible_role} onChange=${(e) => setF({ ...f, responsible_role: e.target.value })}>
          <option value="owner">Fournie par le propriétaire</option><option value="architect">par l'architecte</option><option value="engineer">par l'ingénieur</option><option value="contractor">par le constructeur</option></select>
        <label className="check"><input type="checkbox" checked=${f.is_mandatory} onChange=${(e) => setF({ ...f, is_mandatory: e.target.checked })}/> Obligatoire</label>
        <button>Ajouter</button></form></div>
    <${Card} title="Pièces requises configurées">${data.reqs.length === 0 ? html`<${Empty}>Aucune exigence configurée.<//>` : html`<div className="table-wrap"><table>
      <thead><tr><th>Pièce</th><th>Commune</th><th>Type</th><th>Fondement</th><th>Statut</th><th></th></tr></thead><tbody>
      ${data.reqs.map((x) => html`<tr key=${x.id}><td>${data.cats.find((c) => c.code === x.document_category_code)?.name_fr}${x.is_mandatory ? '' : ' (facultatif)'}</td>
        <td>${x.municipalities?.name || 'Toutes'}</td><td>${x.project_type_code || 'Tous'}</td><td>${x.regulations?.reference || '⚠ non vérifié'}</td><td>${x.status}</td>
        <td>${x.status !== 'published' ? html`<button onClick=${() => run(sb.from('requirements').update({ status: 'published' }).eq('id', x.id), 'Publiée')}>Publier</button>`
          : html`<button className="ghost" onClick=${() => run(sb.from('requirements').update({ status: 'retired' }).eq('id', x.id), 'Retirée')}>Retirer</button>`}</td></tr>`)}
      </tbody></table></div>`}<//></div>`;
}

function Templates() {
  const [data, error, reload] = useLoad(async () => ({
    tpls: await q(sb.from('correspondence_templates').select('*, organizations(name)').order('code')),
    orgs: await q(sb.from('organizations').select('id,name').neq('type', 'platform').order('name')),
  }));
  const [edit, setEdit] = useState(null);
  if (error) return html`<${ErrorBox} error=${error}/>`;
  if (!data) return html`<${Spinner}/>`;
  const save = async (e) => { e.preventDefault();
    const row = { code: edit.code, kind: edit.kind, lang: edit.lang, title: edit.title, subject: edit.subject, body: edit.body,
      organization_id: edit.organization_id || null, requires_response: edit.requires_response };
    try { if (edit.id && edit.organization_id === edit._orig_org) await q(sb.from('correspondence_templates').update(row).eq('id', edit.id));
      else await q(sb.from('correspondence_templates').insert(row));
      toast('Modèle enregistré'); setEdit(null); reload(); } catch (er) { toast(errMsg(er), 'error'); } };
  return html`<div className="grid-side">
    <${Card} title="Bibliothèque de modèles"><ul className="list">${data.tpls.map((x) => html`<li key=${x.id} className="row between">
      <span><b>${x.title}</b> <span className="muted small">${x.code} · ${x.lang} · ${x.organizations?.name || 'modèle de base'}</span></span>
      <button className="ghost" onClick=${() => setEdit({ ...x, _orig_org: x.organization_id })}>Modifier / décliner</button></li>`)}</ul><//>
    ${edit && html`<form className="card" onSubmit=${save}><h2>${edit.title}</h2>
      <div className="field"><label>Institution (vide = modèle de base)</label><select value=${edit.organization_id || ''} onChange=${(e) => setEdit({ ...edit, organization_id: e.target.value || null })}>
        <option value="">Modèle de base</option>${data.orgs.map((o) => html`<option key=${o.id} value=${o.id}>${o.name}</option>`)}</select></div>
      <div className="field"><label>Langue</label><select value=${edit.lang} onChange=${(e) => setEdit({ ...edit, lang: e.target.value })}><option value="fr">Français</option><option value="ht">Kreyòl</option></select></div>
      <div className="field"><label>Objet</label><input value=${edit.subject} onChange=${(e) => setEdit({ ...edit, subject: e.target.value })}/></div>
      <div className="field"><label>Corps</label><textarea rows="10" value=${edit.body} onChange=${(e) => setEdit({ ...edit, body: e.target.value })}/></div>
      <p className="hint">Variables : {{reference}}, {{projet}}, {{commune}}, {{demandeur}}, {{date}}, {{motifs}}, {{conditions}}, {{numero}}</p>
      <div className="row"><button className="primary">Enregistrer</button><button type="button" onClick=${() => setEdit(null)}>Annuler</button></div></form>`}</div>`;
}

function Audit() {
  const [data, error] = useLoad(async () => q(sb.from('audit_logs').select('*').order('occurred_at', { ascending: false }).limit(200)));
  if (error) return html`<${ErrorBox} error=${error}/>`;
  if (!data) return html`<${Spinner}/>`;
  return html`<${Card} title="200 dernières actions"><div className="table-wrap"><table><thead><tr><th>Date</th><th>Action</th><th>Objet</th><th>Détails</th></tr></thead><tbody>
    ${data.map((a) => html`<tr key=${a.id}><td>${fmtDate(a.occurred_at, true)}</td><td>${a.action}</td><td>${a.entity_type}</td><td><code className="small">${JSON.stringify(a.details)}</code></td></tr>`)}
  </tbody></table></div><//>`;
}
