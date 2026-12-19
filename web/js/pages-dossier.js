// BATI-HAÏTI — tableau de bord, création de projet, page dossier
import { html, useState, useEffect, useCallback, t, L, sb, q, rpc, errMsg, navigate, fmtDate, names,
  useApp, can, isAgent, agentOrgs, loadStatusLabels, statusLabel } from './lib.js';
import { Card, Tabs, Badge, Spinner, Empty, ErrorBox, Timeline, Progress, DynamicForm, Uploader, DocumentList,
  Modal, toast, MapPicker } from './ui.js';
import { CorrespondenceList, Compose } from './pages-corr.js';
import { AgentPanel, AgencyDashboard } from './pages-agency.js';

const EDITABLE = ['draft', 'incomplete', 'documents_requested', 'waiting_owner', 'waiting_architect', 'waiting_contractor'];
const ROLE_FR = { owner: 'Propriétaire', co_owner: 'Copropriétaire', representative: 'Mandataire', architect: 'Architecte',
  engineer: 'Ingénieur', contractor: 'Constructeur', consultant: 'Consultant' };

// ------------------------------------------------------------ tableau de bord
export function Dashboard() {
  const ctx = useApp();
  if (isAgent(ctx)) return html`<${AgencyDashboard}/>`;
  if (ctx.profile.account_type === 'public_agent') return html`<${Card} title="Compte en attente d'habilitation">
    <p>Votre compte d'agent public a bien été créé. L'administrateur BATI-HAÏTI doit maintenant vous attribuer votre fonction dans votre mairie ou votre ministère.</p>
    <p className="muted">Communiquez-lui l'adresse électronique utilisée : <b>${ctx.profile.email}</b></p><//>`;
  return html`<${PrivateDashboard}/>`;
}

function PrivateDashboard() {
  const ctx = useApp();
  const [data, setData] = useState(null); const [error, setError] = useState(null);
  const load = useCallback(async () => {
    try {
      await loadStatusLabels();
      const mine = await q(sb.from('project_members').select('id,role,status,project_id,projects(id,name,created_at)')
        .eq('user_id', ctx.profile.id).in('status', ['active', 'invited']));
      const pids = mine.filter((m) => m.status === 'active').map((m) => m.project_id);
      const apps = pids.length ? await q(sb.from('applications').select('id,project_id,reference,status,response_due_at,updated_at,municipalities(name)').in('project_id', pids)) : [];
      const notifs = await q(sb.from('notifications').select('*').is('read_at', null).order('created_at', { ascending: false }).limit(5));
      setData({ mine, apps, notifs });
    } catch (e) { setError(e); }
  }, []);
  useEffect(() => { load(); }, []);
  if (error) return html`<${ErrorBox} error=${error}/>`;
  if (!data) return html`<${Spinner}/>`;
  const invitations = data.mine.filter((m) => m.status === 'invited');
  const active = data.mine.filter((m) => m.status === 'active');
  const todo = data.apps.filter((a) => EDITABLE.includes(a.status));
  const respond = async (id, accept) => {
    try { await rpc('respond_invitation', { p_member: id, p_accept: accept }); toast(accept ? 'Invitation acceptée' : 'Invitation refusée'); load(); }
    catch (e) { toast(errMsg(e), 'error'); }
  };
  const pro = ctx.professional;
  return html`<div className="stack">
    <div className="page-h"><h1>Bonjour ${ctx.profile.first_name} 👋</h1>
      ${can(ctx, 'project.create') && html`<a className="button primary" href="#/nouveau-projet">＋ ${t('new_project')}</a>`}</div>
    ${pro && pro.verification_status !== 'verified' && html`<div className="alert warn">Profil professionnel : vérification
      ${pro.verification_status === 'pending' ? 'en attente' : pro.verification_status}. <a href="#/profil">Compléter mon profil</a></div>`}
    ${invitations.length > 0 && html`<${Card} title="Invitations à des projets">${invitations.map((m) => html`
      <div className="row between item" key=${m.id}><span><b>${m.projects?.name || 'Projet'}</b> — rôle : ${ROLE_FR[m.role]}</span>
        <span className="row"><button className="primary" onClick=${() => respond(m.id, true)}>${t('accept')}</button>
        <button onClick=${() => respond(m.id, false)}>${t('decline')}</button></span></div>`)}<//>`}
    <div className="kpis">
      <div className="kpi"><b>${active.length}</b><span>Projets</span></div>
      <div className="kpi"><b>${data.apps.filter((a) => a.status !== 'draft').length}</b><span>Dossiers déposés</span></div>
      <div className="kpi warn"><b>${todo.length}</b><span>${t('actions_todo')}</span></div>
      <div className="kpi"><b>${data.notifs.length}</b><span>Messages non lus</span></div>
    </div>
    <${Card} title=${t('projects')}>
      ${data.apps.length === 0 ? html`<${Empty}>Aucun projet. ${can(ctx, 'project.create') ? html`<a href="#/nouveau-projet">Créer mon premier projet</a>` : 'Vous verrez ici les projets auxquels vous êtes invité.'}<//>`
        : html`<div className="table-wrap"><table><thead><tr><th>Projet</th><th>Commune</th><th>${t('reference')}</th><th>${t('status')}</th><th>Échéance</th></tr></thead>
          <tbody>${data.apps.map((a) => html`<tr key=${a.id} className="click" onClick=${() => navigate('/dossier/' + a.id)}>
            <td><a href=${'#/dossier/' + a.id}>${active.find((m) => m.project_id === a.project_id)?.projects?.name}</a>
              <div className="muted small">${ROLE_FR[active.find((m) => m.project_id === a.project_id)?.role]}</div></td>
            <td>${a.municipalities?.name}</td><td>${a.reference || '—'}</td><td><${Badge} status=${a.status}/></td>
            <td>${a.response_due_at ? fmtDate(a.response_due_at) : '—'}</td></tr>`)}</tbody></table></div>`}<//>
    ${data.notifs.length > 0 && html`<${Card} title="Dernières notifications" actions=${html`<a href="#/notifications">Tout voir</a>`}>
      ${data.notifs.map((n) => html`<a className="item block" key=${n.id} href=${n.link || '#/notifications'}><b>${n.title}</b>
        <div className="muted small">${fmtDate(n.created_at, true)}</div></a>`)}<//>`}
  </div>`;
}

// ------------------------------------------------------------ nouveau projet
export function NewProject() {
  const [munis, setMunis] = useState([]); const [types, setTypes] = useState([]);
  const [f, setF] = useState({ name: '', municipality_id: '', project_type_code: '' });
  const [error, setError] = useState(null); const [busy, setBusy] = useState(false);
  useEffect(() => {
    q(sb.from('municipalities').select('id,name').eq('is_active', true).order('name')).then(setMunis);
    q(sb.from('project_types').select('*')).then(setTypes);
  }, []);
  const submit = async (e) => {
    e.preventDefault(); setBusy(true); setError(null);
    try { const r = await rpc('create_project', { p: f }); toast('Projet créé'); navigate(`/dossier/${r.application_id}?onglet=formulaires`); }
    catch (er) { setError(er); setBusy(false); }
  };
  return html`<div className="narrow"><form className="card" onSubmit=${submit}>
    <h1>${t('new_project')}</h1>
    <p className="muted">Commencez par l'essentiel : vous compléterez les formulaires ensuite, à votre rythme. Tout est enregistré automatiquement.</p>
    <${ErrorBox} error=${error}/>
    <div className="field"><label htmlFor="n">${t('project_name')} *</label><input id="n" required placeholder="Ex. : Maison familiale Delmas 33" value=${f.name} onChange=${(e) => setF({ ...f, name: e.target.value })}/></div>
    <div className="field"><label htmlFor="m">${t('municipality')} *</label><select id="m" required value=${f.municipality_id} onChange=${(e) => setF({ ...f, municipality_id: e.target.value })}>
      <option value="">— Choisir —</option>${munis.map((m) => html`<option key=${m.id} value=${m.id}>${m.name}</option>`)}</select>
      <small className="hint">Seules les communes de la phase pilote sont ouvertes pour l'instant.</small></div>
    <div className="field"><label htmlFor="ty">${t('project_type')}</label><select id="ty" value=${f.project_type_code} onChange=${(e) => setF({ ...f, project_type_code: e.target.value })}>
      <option value="">— Choisir —</option>${types.map((x) => html`<option key=${x.code} value=${x.code}>${L(x, 'name')}</option>`)}</select></div>
    <div className="row"><button className="primary big" disabled=${busy}>${busy ? t('loading') : t('create')}</button><a className="button" href="#/tableau-de-bord">${t('cancel')}</a></div>
  </form></div>`;
}

// ------------------------------------------------------------ page dossier
export function ApplicationPage({ id, query }) {
  const ctx = useApp();
  const [d, setD] = useState(null); const [error, setError] = useState(null);
  const [tab, setTab] = useState(query.get('onglet') || 'suivi');
  const load = useCallback(async () => {
    try {
      await loadStatusLabels();
      const app = (await q(sb.from('applications').select('*, municipalities(name,code), projects(*, parcels(*))').eq('id', id)))[0];
      if (!app) throw new Error('Dossier introuvable ou accès non autorisé.');
      const [history, forms, subs, docs, cats, members, missing, decision, munis, assignments, reviews, inspections] = await Promise.all([
        q(sb.from('status_history').select('*').eq('application_id', id).order('changed_at')),
        rpc('applicable_forms', { p_app: id }),
        q(sb.from('form_submissions').select('*').eq('application_id', id)),
        q(sb.from('documents').select('*').eq('project_id', app.project_id).is('deleted_at', null).order('created_at')),
        q(sb.from('document_categories').select('*').order('position')),
        q(sb.from('project_members').select('*').eq('project_id', app.project_id).in('status', ['active', 'invited'])),
        rpc('missing_documents', { p_app: id }),
        q(sb.from('decisions').select('*').eq('application_id', id)),
        q(sb.from('municipalities').select('id,name').eq('is_active', true).order('name')),
        q(sb.from('application_assignments').select('*, organizations(name,type)').eq('application_id', id).order('assigned_at')),
        q(sb.from('technical_reviews').select('*, organizations(name)').eq('application_id', id)),
        q(sb.from('inspections').select('*').eq('application_id', id).order('created_at')),
      ]);
      const nm = await names([...history.map((h) => h.changed_by), ...members.map((m) => m.user_id)]);
      setD({ app, history, forms, subs, docs, cats, members, missing, decision: decision[0], munis, assignments, reviews, inspections, nm });
    } catch (e) { setError(e); }
  }, [id]);
  useEffect(() => { load(); }, [id]);
  if (error) return html`<${ErrorBox} error=${error}/>`;
  if (!d) return html`<${Spinner}/>`;

  const { app } = d; const project = app.projects;
  const myRoles = d.members.filter((m) => m.user_id === ctx.profile.id && m.status === 'active').map((m) => m.role);
  const isMember = myRoles.length > 0;
  const editable = isMember && EDITABLE.includes(app.status);
  const agent = !isMember && isAgent(ctx);
  const docsApp = d.docs.filter((x) => !x.application_id || x.application_id === app.id);
  const mandatoryMissing = d.missing.filter((m) => m.is_mandatory && !m.provided);
  const incompleteForms = d.forms.filter((f) => !d.subs.find((s) => s.form_code === f.code)?.is_complete);
  const tabs = [
    { key: 'suivi', label: t('timeline') },
    { key: 'formulaires', label: t('forms'), count: isMember && app.status === 'draft' ? incompleteForms.length : 0 },
    { key: 'documents', label: t('documents'), count: mandatoryMissing.length },
    { key: 'correspondances', label: t('correspondences') },
    { key: 'intervenants', label: t('members') },
    ...(agent ? [{ key: 'instruction', label: t('processing') }] : []),
    ...(isMember && app.status === 'draft' && myRoles.some((r) => ['owner', 'co_owner', 'representative'].includes(r)) ? [{ key: 'soumission', label: '✔ ' + t('submit_application') }] : []),
  ];
  return html`<div className="stack">
    <div className="page-h"><div><a href="#/tableau-de-bord" className="muted">← ${t('dashboard')}</a>
      <h1>${project.name}</h1>
      <div className="muted">${app.municipalities?.name} · ${app.reference || 'Brouillon non soumis'} ${app.submitted_at ? '· déposé le ' + fmtDate(app.submitted_at) : ''}</div></div>
      <${Badge} status=${app.status}/></div>
    <${Progress} status=${app.status}/>
    ${app.response_due_at && EDITABLE.includes(app.status) && html`<div className="alert warn">Réponse attendue avant le <b>${fmtDate(app.response_due_at)}</b>.</div>`}
    ${d.decision && html`<div className=${'alert ' + (d.decision.outcome === 'approved' ? 'ok' : 'error')}>
      <b>Décision de l'autorité compétente :</b> ${d.decision.outcome === 'approved' ? 'approuvé' : 'refusé'} le ${fmtDate(d.decision.decided_at)}
      ${d.decision.official_number ? ` (n° ${d.decision.official_number})` : ''}. ${d.decision.reasons}</div>`}
    <${Tabs} tabs=${tabs} current=${tab} onChange=${setTab}/>

    ${tab === 'suivi' && html`<div className="grid-side">
      <${Card} title="Historique du dossier"><${Timeline} history=${[...d.history].reverse()} namesMap=${d.nm}/><//>
      <div className="stack">
        ${isMember && EDITABLE.includes(app.status) && html`<${Card} title=${t('actions_todo')}>
          ${app.status === 'draft' && incompleteForms.map((f) => html`<div className="item" key=${f.code}>📝 Compléter « ${L(f, 'title')} »</div>`)}
          ${mandatoryMissing.map((m) => html`<div className="item" key=${m.category_code}>📎 Fournir : ${L(m, 'name')} <span className="muted">(${ROLE_FR[m.responsible_role] || m.responsible_role})</span></div>`)}
          ${app.status !== 'draft' && html`<p>La mairie attend une action de votre part : consultez les correspondances, déposez les pièces, puis signalez votre réponse.</p>
            <${RespondButton} app=${app} onDone=${load}/>`}
          ${app.status === 'draft' && !incompleteForms.length && !mandatoryMissing.length && html`<p>✅ Tout est prêt. Le propriétaire peut soumettre la demande.</p>`}<//>`}
        <${Card} title="Terrain">
          <p>${project.parcels?.address || '—'} ${project.parcels?.locality ? '· ' + project.parcels.locality : ''}</p>
          ${project.parcels?.lat && html`<${MapPicker} readOnly value=${{ lat: project.parcels.lat, lng: project.parcels.lng }}/>`}<//>
      </div></div>`}

    ${tab === 'formulaires' && html`<${FormsTab} d=${d} editable=${editable} myRoles=${myRoles} onSaved=${load}/>`}

    ${tab === 'documents' && html`<div className="stack">
      <${Card} title=${t('missing_docs')}>
        ${d.missing.length === 0 ? html`<p className="muted">Aucune pièce obligatoire n'est encore configurée pour cette commune et ce type de projet.
          La liste officielle sera intégrée par l'administrateur après validation par les autorités. Vous pouvez néanmoins déposer vos plans et justificatifs.</p>`
        : html`<ul className="checklist">${d.missing.map((m) => html`<li key=${m.category_code} className=${m.provided ? 'ok' : m.is_mandatory ? 'ko' : ''}>
            ${m.provided ? '✅' : m.is_mandatory ? '⬜' : '◻️'} ${L(m, 'name')} ${m.is_mandatory ? '' : html`<span className="muted">(facultatif)</span>`}
            <span className="muted small"> — ${ROLE_FR[m.responsible_role] || m.responsible_role}</span></li>`)}</ul>`}<//>
      <${Card} title=${t('documents')} actions=${(isMember || agent) && html`<span></span>`}>
        ${(isMember || agent) && html`<${Uploader} projectId=${app.project_id} applicationId=${app.id}
          categories=${d.cats.filter((c) => isMember ? !['decision', 'review_report', 'inspection_report', 'internal_note'].includes(c.code) : true)} onDone=${load}/>`}
        <${DocumentList} documents=${docsApp} categories=${d.cats} projectId=${app.project_id} applicationId=${app.id} canUpload=${isMember} onChange=${load}/><//>
    </div>`}

    ${tab === 'correspondances' && html`<${CorrTab} app=${app} docs=${docsApp}/>`}
    ${tab === 'intervenants' && html`<${MembersTab} d=${d} myRoles=${myRoles} onChange=${load}/>`}
    ${tab === 'instruction' && agent && html`<${AgentPanel} d=${d} onChange=${load}/>`}
    ${tab === 'soumission' && html`<${SubmitTab} d=${d} incompleteForms=${incompleteForms} mandatoryMissing=${mandatoryMissing} onDone=${() => { setTab('suivi'); load(); }}/>`}
  </div>`;
}

function RespondButton({ app, onDone }) {
  const [busy, setBusy] = useState(false);
  const go = async () => {
    const comment = prompt('Message à la mairie (facultatif) : quelles pièces avez-vous déposées ?') ?? null;
    if (comment === null) return;
    setBusy(true);
    try { await rpc('change_status', { p_app: app.id, p_to: 'under_verification', p_comment: comment, p_docs: [] }); toast('Réponse transmise à la mairie'); onDone(); }
    catch (e) { toast(errMsg(e), 'error'); } finally { setBusy(false); }
  };
  return html`<button className="primary" disabled=${busy} onClick=${go}>J'ai fourni les éléments demandés</button>`;
}

function FormsTab({ d, editable, myRoles, onSaved }) {
  const [cur, setCur] = useState(d.forms[0]?.code);
  const form = d.forms.find((f) => f.code === cur);
  if (!form) return html`<${Empty}/>`;
  const canFill = editable && myRoles.some((r) => form.filled_by.includes(r));
  return html`<div className="grid-side reverse">
    <nav className="card steps-nav">${d.forms.map((f, i) => {
      const s = d.subs.find((x) => x.form_code === f.code);
      return html`<button key=${f.code} className=${f.code === cur ? 'on' : ''} onClick=${() => setCur(f.code)}>
        <span className=${'stepnum' + (s?.is_complete ? ' done' : '')}>${s?.is_complete ? '✓' : i + 1}</span>${L(f, 'title')}</button>`;
    })}
      <button disabled><span className="stepnum">${d.forms.length + 1}</span>Documents techniques (onglet Documents)</button>
      <button disabled><span className="stepnum">${d.forms.length + 2}</span>Déclaration et soumission</button></nav>
    <${Card} title=${L(form, 'title')}>
      ${!canFill && html`<div className="alert info">${editable ? 'Ce formulaire est rempli par un autre intervenant : vous pouvez le consulter.' : 'Lecture seule à ce stade de la procédure.'}</div>`}
      <${DynamicForm} key=${form.code} form=${form} applicationId=${d.app.id} editable=${canFill}
        submission=${d.subs.find((s) => s.form_code === form.code)} municipalities=${d.munis} onSaved=${onSaved}/><//>
  </div>`;
}

function SubmitTab({ d, incompleteForms, mandatoryMissing, onDone }) {
  const [capacity, setCapacity] = useState(d.subs.find((s) => s.form_code === 'owner_identification')?.data?.capacity || 'owner');
  const [decl, setDecl] = useState(false); const [terms, setTerms] = useState(false);
  const [error, setError] = useState(null); const [busy, setBusy] = useState(false);
  const statement = 'Je déclare sur l\'honneur que les informations fournies dans ce dossier sont exactes et complètes, et que les documents déposés sont authentiques.';
  const ready = !incompleteForms.filter((f) => true).length && !mandatoryMissing.length;
  const submit = async () => {
    setBusy(true); setError(null);
    try { const ref = await rpc('submit_application', { p_app: d.app.id, p_capacity: capacity, p_statement: statement, p_accept_terms: decl && terms });
      toast('Dossier soumis : ' + ref); onDone(); }
    catch (e) { setError(e); } finally { setBusy(false); }
  };
  return html`<${Card} title="Formulaire 6 — Déclaration et soumission">
    <h3>Récapitulatif</h3>
    <ul className="checklist">
      ${d.forms.map((f) => { const ok = d.subs.find((s) => s.form_code === f.code)?.is_complete;
        return html`<li key=${f.code} className=${ok ? 'ok' : ''}>${ok ? '✅' : '⬜'} ${L(f, 'title')}</li>`; })}
      <li className=${mandatoryMissing.length ? 'ko' : 'ok'}>${mandatoryMissing.length ? '⬜ Pièces manquantes : ' + mandatoryMissing.map((m) => m.name_fr).join(', ') : '✅ Pièces obligatoires configurées : fournies'}</li>
      <li>📎 ${d.docs.length} document(s) déposé(s) · 👥 ${d.members.filter((m) => m.status === 'active').length} intervenant(s)</li>
    </ul>
    <p className="muted small">Les formulaires sans champ obligatoire (architecte, travaux) ne bloquent pas la soumission.</p>
    <${ErrorBox} error=${error}/>
    <div className="field"><label>Qualité du demandeur</label><select value=${capacity} onChange=${(e) => setCapacity(e.target.value)}>
      <option value="owner">Propriétaire</option><option value="representative">Mandataire</option><option value="agent">Représentant</option></select></div>
    <label className="check"><input type="checkbox" checked=${decl} onChange=${(e) => setDecl(e.target.checked)}/> ${statement}</label>
    <label className="check"><input type="checkbox" checked=${terms} onChange=${(e) => setTerms(e.target.checked)}/> J'accepte les conditions d'utilisation de BATI-HAÏTI.</label>
    <p className="muted small">Votre consentement est horodaté et associé à une empreinte numérique du contenu du dossier. Le mode de signature électronique ayant valeur juridique reste à confirmer avec les autorités.</p>
    <button className="primary big" disabled=${busy || !decl || !terms} onClick=${submit}>${busy ? t('loading') : t('submit_application')}</button>
    ${!ready && html`<p className="muted">Le système vérifiera la complétude au moment de la soumission.</p>`}
  <//>`;
}

function MembersTab({ d, myRoles, onChange }) {
  const ctx = useApp();
  const [f, setF] = useState({ email: '', role: 'architect', resp: '' }); const [busy, setBusy] = useState(false);
  const canInvite = can(ctx, 'project.invite') && myRoles.some((r) => ['owner', 'co_owner', 'representative', 'architect'].includes(r));
  const isOwner = myRoles.some((r) => ['owner', 'co_owner', 'representative'].includes(r));
  const invite = async (e) => {
    e.preventDefault(); setBusy(true);
    try { await rpc('invite_member', { p_project: d.app.project_id, p_email: f.email, p_role: f.role, p_responsibilities: f.resp });
      toast('Invitation envoyée. Si la personne n\'a pas encore de compte, l\'invitation apparaîtra à son inscription avec cette adresse.');
      setF({ ...f, email: '', resp: '' }); onChange(); }
    catch (er) { toast(errMsg(er), 'error'); } finally { setBusy(false); }
  };
  const remove = async (id) => { if (!confirm('Retirer cet intervenant du projet ?')) return;
    try { await rpc('remove_member', { p_member: id }); onChange(); } catch (e) { toast(errMsg(e), 'error'); } };
  return html`<div className="grid-side">
    <${Card} title=${t('members')}><ul className="list">${d.members.map((m) => html`<li key=${m.id} className="row between">
      <span><b>${m.user_id ? d.nm[m.user_id] : m.invited_email}</b> — ${ROLE_FR[m.role]}
        ${m.status === 'invited' ? html` <span className="badge orange">invitation en attente</span>` : ''}
        ${m.responsibilities ? html`<div className="muted small">${m.responsibilities}</div>` : ''}</span>
      ${isOwner && m.role !== 'owner' && html`<button className="ghost" onClick=${() => remove(m.id)}>Retirer</button>`}</li>`)}</ul><//>
    ${canInvite && html`<form className="card" onSubmit=${invite}><h2>${t('invite')}</h2>
      <div className="field"><label>${t('email')}</label><input type="email" required value=${f.email} onChange=${(e) => setF({ ...f, email: e.target.value })}/></div>
      <div className="field"><label>Rôle</label><select value=${f.role} onChange=${(e) => setF({ ...f, role: e.target.value })}>
        ${['architect', 'engineer', 'contractor', 'co_owner', 'representative', 'consultant'].map((r) => html`<option key=${r} value=${r}>${ROLE_FR[r]}</option>`)}</select></div>
      <div className="field"><label>Responsabilités dans le projet</label><textarea rows="2" value=${f.resp} onChange=${(e) => setF({ ...f, resp: e.target.value })}/></div>
      <button className="primary" disabled=${busy}>${t('invite')}</button></form>`}
  </div>`;
}

function CorrTab({ app, docs }) {
  const [compose, setCompose] = useState(false); const [k, setK] = useState(0);
  return html`<${Card} title=${t('correspondences')} actions=${html`<button className="primary" onClick=${() => setCompose(true)}>✉ Nouvelle correspondance</button>`}>
    <${CorrespondenceList} key=${k} applicationId=${app.id}/>
    ${compose && html`<${Modal} title="Nouvelle correspondance" onClose=${() => setCompose(false)}>
      <${Compose} app=${app} docs=${docs} onSent=${() => { setCompose(false); setK(k + 1); }}/><//>`}<//>`;
}
