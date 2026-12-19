// BATI-HAÏTI — espaces mairie et ministère
import { html, useState, useEffect, t, L, sb, q, rpc, errMsg, navigate, fmtDate, names, useApp, can, agentOrgs,
  loadStatusLabels, statusLabel } from './lib.js';
import { Card, Badge, Spinner, Empty, ErrorBox, toast, Uploader, Tabs } from './ui.js';

const GROUPS = {
  recus: ['submitted', 'received'],
  verification: ['under_verification', 'incomplete', 'documents_requested'],
  attente: ['waiting_owner', 'waiting_architect', 'waiting_contractor', 'waiting_institutional_opinion'],
  analyse: ['technical_analysis', 'inspection_to_schedule', 'inspection_done'],
  transmis: ['forwarded_to_ministry', 'waiting_institutional_opinion'],
  decision: ['waiting_decision'],
  decides: ['approved_by_authority', 'refused_by_authority', 'archived'],
};
const GROUP_LABEL = { tous: 'Tous', recus: 'Reçus', verification: 'Incomplets / vérification', attente: 'En attente',
  analyse: 'En analyse', transmis: 'Transmis', decision: 'À décider', decides: 'Décisions enregistrées' };

export function AgencyDashboard() {
  const ctx = useApp(); const orgs = agentOrgs(ctx);
  const [org, setOrg] = useState(orgs[0]?.organization_id); const [group, setGroup] = useState('tous');
  const [apps, setApps] = useState(null); const [stats, setStats] = useState(null); const [error, setError] = useState(null);
  const [mine, setMine] = useState(false); const [search, setSearch] = useState('');
  const o = orgs.find((x) => x.organization_id === org);
  useEffect(() => {
    (async () => {
      try {
        await loadStatusLabels(); setApps(null);
        let rows;
        if (o.org_type === 'municipality') {
          rows = await q(sb.from('applications').select('id,reference,status,submitted_at,response_due_at,updated_at,projects(name,project_type_code),application_assignments(assignee_id,organization_id,closed_at,purpose)')
            .eq('municipality_id', o.municipality_id).neq('status', 'draft').order('submitted_at', { ascending: false }));
        } else {
          const asg = await q(sb.from('application_assignments').select('application_id').eq('organization_id', org));
          const ids = [...new Set(asg.map((a) => a.application_id))];
          rows = ids.length ? await q(sb.from('applications').select('id,reference,status,submitted_at,response_due_at,updated_at,municipalities(name),projects(name,project_type_code),application_assignments(assignee_id,organization_id,closed_at,purpose,due_at)').in('id', ids).order('updated_at', { ascending: false })) : [];
        }
        setApps(rows);
        if (can(ctx, 'stats.institution')) rpc('institution_stats', { p_org: org }).then(setStats).catch(() => setStats(null));
      } catch (e) { setError(e); }
    })();
  }, [org]);
  if (error) return html`<${ErrorBox} error=${error}/>`;
  if (!apps) return html`<${Spinner}/>`;
  const filtered = apps.filter((a) => group === 'tous' || GROUPS[group].includes(a.status))
    .filter((a) => !mine || a.application_assignments?.some((x) => x.assignee_id === ctx.profile.id && !x.closed_at))
    .filter((a) => !search || (a.reference + ' ' + a.projects?.name).toLowerCase().includes(search.toLowerCase()));
  const count = (g) => g === 'tous' ? apps.length : apps.filter((a) => GROUPS[g].includes(a.status)).length;
  const overdue = apps.filter((a) => a.response_due_at && new Date(a.response_due_at) < new Date()).length;
  return html`<div className="stack">
    <div className="page-h"><div><h1>${o.org_type === 'municipality' ? 'Espace mairie' : 'Espace institutionnel'}</h1>
      <div className="muted">${o.org_name} · ${ctx.roles.filter((r) => r.organization_id === org).map((r) => L(r, 'role')).join(', ')}</div></div>
      ${orgs.length > 1 && html`<select value=${org} onChange=${(e) => setOrg(e.target.value)}>${orgs.map((x) => html`<option key=${x.organization_id} value=${x.organization_id}>${x.org_name}</option>`)}</select>`}</div>
    <div className="kpis">
      <div className="kpi"><b>${count('recus')}</b><span>Reçus</span></div>
      <div className="kpi"><b>${count('verification') + count('analyse')}</b><span>En cours</span></div>
      <div className="kpi warn"><b>${count('attente')}</b><span>En attente</span></div>
      <div className="kpi"><b>${count('decision')}</b><span>À décider</span></div>
      <div className="kpi bad"><b>${overdue}</b><span>Délais dépassés</span></div>
      <div className="kpi ok"><b>${count('decides')}</b><span>Décisions</span></div>
    </div>
    <${Card} title=${t('inbox')} actions=${html`<input type="search" placeholder="Référence ou projet…" value=${search} onChange=${(e) => setSearch(e.target.value)}/>
      <label className="check"><input type="checkbox" checked=${mine} onChange=${(e) => setMine(e.target.checked)}/> Affectés à moi</label>`}>
      <${Tabs} tabs=${Object.keys(GROUP_LABEL).map((k) => ({ key: k, label: GROUP_LABEL[k], count: count(k) }))} current=${group} onChange=${setGroup}/>
      ${filtered.length === 0 ? html`<${Empty}/>` : html`<div className="table-wrap"><table><thead><tr><th>${t('reference')}</th><th>Projet</th>
        ${o.org_type !== 'municipality' && html`<th>Commune</th>`}<th>${t('status')}</th><th>Déposé</th><th>Échéance</th></tr></thead><tbody>
        ${filtered.map((a) => { const late = a.response_due_at && new Date(a.response_due_at) < new Date();
          return html`<tr key=${a.id} className="click" onClick=${() => navigate('/dossier/' + a.id + '?onglet=instruction')}>
          <td><a href=${'#/dossier/' + a.id + '?onglet=instruction'}>${a.reference}</a></td><td>${a.projects?.name}</td>
          ${o.org_type !== 'municipality' && html`<td>${a.municipalities?.name}</td>`}
          <td><${Badge} status=${a.status} pub=${false}/></td><td>${fmtDate(a.submitted_at)}</td>
          <td className=${late ? 'bad' : ''}>${a.response_due_at ? fmtDate(a.response_due_at) : '—'}</td></tr>`; })}</tbody></table></div>`}<//>
    ${stats && html`<div className="grid2">
      <${Card} title="Dépôts des 12 derniers mois">${stats.by_month.length ? html`<div className="bars">${stats.by_month.map((m) => html`
        <div key=${m.month} className="bar" title=${m.month + ' : ' + m.n}><span style=${{ height: (100 * m.n / Math.max(...stats.by_month.map((x) => x.n))) + '%' }}></span><small>${m.month.slice(5)}</small><b>${m.n}</b></div>`)}</div>` : html`<${Empty}/>`}<//>
      <${Card} title="Charge de travail des agents">${stats.workload.length ? html`<ul className="list">${stats.workload.map((w) => html`
        <li key=${w.user_id} className="row between"><span>${w.name}</span><b>${w.open} dossier(s)</b></li>`)}</ul>` : html`<${Empty}>Aucun dossier affecté.<//>`}<//>
    </div>`}
  </div>`;
}

// ------------------------------------------------------------ panneau d'instruction (page dossier)
export function AgentPanel({ d, onChange }) {
  const ctx = useApp(); const app = d.app;
  const [transitions, setTransitions] = useState([]); const [error, setError] = useState(null);
  const [sel, setSel] = useState(''); const [comment, setComment] = useState(''); const [docs, setDocs] = useState([]);
  const [busy, setBusy] = useState(false);
  const myOrgIds = agentOrgs(ctx).map((o) => o.organization_id);
  const mairie = d.assignments; // affichage
  useEffect(() => { rpc('available_transitions', { p_app: app.id }).then(setTransitions).catch(setError); }, [app.status]);
  const tr = transitions.find((x) => x.to_status === sel);
  const run = async (fn, args, msg) => {
    setBusy(true); setError(null);
    try { await rpc(fn, args); toast(msg); setSel(''); setComment(''); setDocs([]); onChange(); }
    catch (e) { setError(e); } finally { setBusy(false); }
  };
  const appDocs = d.docs.filter((x) => x.application_id === app.id);
  return html`<div className="stack">
    <${ErrorBox} error=${error}/>
    <div className="grid2">
      <${Card} title="Changer le statut">
        ${transitions.length === 0 ? html`<p className="muted">Aucune action de statut disponible pour votre fonction à cette étape.</p>` : html`
          <div className="field"><label>Action</label><select value=${sel} onChange=${(e) => setSel(e.target.value)}>
            <option value="">— Choisir —</option>${transitions.map((x) => html`<option key=${x.to_status} value=${x.to_status}>${L(x, 'label')} → ${statusLabel(x.to_status, false)}</option>`)}</select></div>
          ${tr && html`<div className="field"><label>Commentaire explicatif ${tr.comment_required ? '*' : ''}</label>
            <textarea rows="3" value=${comment} onChange=${(e) => setComment(e.target.value)}/></div>
            ${appDocs.length > 0 && html`<fieldset className="field"><legend>Documents associés ${tr.document_required ? '*' : ''}</legend><div className="chips">
              ${appDocs.map((x) => html`<label key=${x.id} className=${'chip' + (docs.includes(x.id) ? ' on' : '')}><input type="checkbox" checked=${docs.includes(x.id)}
                onChange=${() => setDocs(docs.includes(x.id) ? docs.filter((y) => y !== x.id) : [...docs, x.id])}/>${x.title}</label>`)}</div></fieldset>`}
            <button className="primary" disabled=${busy} onClick=${() => run('change_status', { p_app: app.id, p_to: sel, p_comment: comment, p_docs: docs }, 'Statut mis à jour')}>Valider</button>
            <p className="hint">Pensez à envoyer la correspondance correspondante (accusé de réception, demande de pièces…) depuis l'onglet Correspondances.</p>`}`}<//>
      ${can(ctx, 'application.assign') && html`<${AssignBox} app=${app} onDone=${onChange} run=${run}/>`}
    </div>
    <div className="grid2">
      ${can(ctx, 'application.forward') && ['technical_analysis', 'forwarded_to_ministry', 'waiting_institutional_opinion'].includes(app.status) && html`<${ForwardBox} d=${d} run=${run}/>`}
      ${(can(ctx, 'review.write') || can(ctx, 'review.record')) && html`<${ReviewBox} d=${d} run=${run} myOrgIds=${myOrgIds} onChange=${onChange}/>`}
      ${can(ctx, 'inspection.schedule') && html`<${InspectionBox} d=${d} run=${run} onChange=${onChange}/>`}
      ${can(ctx, 'decision.issue') && app.status === 'waiting_decision' && html`<${DecisionBox} d=${d} run=${run} onChange=${onChange}/>`}
    </div>
    <${Card} title="Affectations et transmissions"><ul className="list">${d.assignments.length === 0 ? html`<li className="muted">Aucune.</li>` : d.assignments.map((a) => html`
      <li key=${a.id}>${a.organizations?.name} — ${a.purpose === 'instruction' ? 'instruction' : a.purpose === 'technical_review' ? 'avis technique' : a.purpose}
        ${a.assignee_id ? ' · agent affecté' : ''} · ${fmtDate(a.assigned_at)} ${a.closed_at ? '· clôturé' : '· en cours'} ${a.due_at ? '· échéance ' + fmtDate(a.due_at) : ''}
        ${a.comment ? html`<div className="muted small">${a.comment}</div>` : ''}</li>`)}</ul><//>
    ${d.reviews.length > 0 && html`<${Card} title="Avis techniques">${d.reviews.map((r) => html`<div key=${r.id} className="item">
      <b>${r.organizations?.name}</b> — ${({ favorable: 'Favorable', favorable_with_conditions: 'Favorable avec conditions', unfavorable: 'Défavorable', not_competent: 'Hors compétence' })[r.opinion] || 'Brouillon'}
      ${r.signed_at ? ' · émis le ' + fmtDate(r.signed_at) : ' · non signé'}<p>${r.summary}</p>${r.conditions && html`<p className="muted">Conditions : ${r.conditions}</p>`}</div>`)}<//>`}
  </div>`;
}

function AssignBox({ app, run }) {
  const ctx = useApp();
  const [agents, setAgents] = useState([]); const [who, setWho] = useState(''); const [nm, setNm] = useState({});
  useEffect(() => {
    const orgIds = agentOrgs(ctx).map((o) => o.organization_id);
    q(sb.from('user_roles').select('user_id,organization_id,role_code').in('organization_id', orgIds).is('revoked_at', null))
      .then(async (rows) => { const u = [...new Set(rows.map((r) => r.user_id))]; setAgents(u); setNm(await names(u)); });
  }, []);
  return html`<${Card} title="Affecter à un agent">
    <div className="field"><select value=${who} onChange=${(e) => setWho(e.target.value)}><option value="">— Agent —</option>
      ${agents.map((u) => html`<option key=${u} value=${u}>${nm[u]}</option>`)}</select></div>
    <button disabled=${!who} onClick=${() => run('assign_application', { p_app: app.id, p_assignee: who, p_comment: null }, 'Dossier affecté')}>Affecter</button><//>`;
}

function ForwardBox({ d, run }) {
  const [insts, setInsts] = useState([]); const [f, setF] = useState({ org: '', comment: '', days: '', cats: [] });
  useEffect(() => { q(sb.from('institutions').select('organization_id, acronym, competence, organizations(name)').eq('is_active', true)).then(setInsts); }, []);
  const cats = [...new Set(d.docs.map((x) => x.category_code))];
  return html`<${Card} title="Transmettre à une institution">
    ${insts.length === 0 ? html`<p className="muted">Aucune institution configurée par l'administrateur.</p>` : html`
    <div className="field"><select value=${f.org} onChange=${(e) => setF({ ...f, org: e.target.value })}><option value="">— Institution —</option>
      ${insts.map((i) => html`<option key=${i.organization_id} value=${i.organization_id}>${i.organizations?.name}${i.competence ? ' — ' + i.competence : ''}</option>`)}</select></div>
    <div className="field"><label>Objet de la consultation *</label><textarea rows="2" value=${f.comment} onChange=${(e) => setF({ ...f, comment: e.target.value })}/></div>
    <fieldset className="field"><legend>Catégories de pièces partagées (aucune cochée = toutes sauf confidentielles)</legend><div className="chips">
      ${cats.map((c) => html`<label key=${c} className=${'chip' + (f.cats.includes(c) ? ' on' : '')}><input type="checkbox" checked=${f.cats.includes(c)}
        onChange=${() => setF({ ...f, cats: f.cats.includes(c) ? f.cats.filter((x) => x !== c) : [...f.cats, c] })}/>${L(d.cats.find((x) => x.code === c), 'name')}</label>`)}</div></fieldset>
    <div className="field"><label>Délai de réponse (jours, facultatif)</label><input type="number" min="1" value=${f.days} onChange=${(e) => setF({ ...f, days: e.target.value })}/></div>
    <button disabled=${!f.org} onClick=${() => run('forward_to_institution', { p_app: d.app.id, p_org: f.org, p_comment: f.comment, p_categories: f.cats, p_due_days: f.days ? +f.days : null }, 'Dossier transmis')}>Transmettre</button>`}<//>`;
}

function ReviewBox({ d, run, myOrgIds, onChange }) {
  const ctx = useApp();
  const draft = d.reviews.find((r) => !r.signed_at && myOrgIds.includes(r.organization_id));
  const [f, setF] = useState({ opinion: draft?.opinion || '', summary: draft?.summary || '', conditions: draft?.conditions || '', doc: draft?.report_document_id || '' });
  const reports = d.docs.filter((x) => x.application_id === d.app.id && x.category_code === 'review_report');
  const canSign = can(ctx, 'review.sign') && draft && ctx.signatory_orgs.some((s) => s.organization_id === draft.organization_id);
  return html`<${Card} title="Avis technique">
    <div className="field"><label>Conclusion</label><select value=${f.opinion} onChange=${(e) => setF({ ...f, opinion: e.target.value })}>
      <option value="">— À compléter —</option><option value="favorable">Favorable</option><option value="favorable_with_conditions">Favorable avec conditions</option>
      <option value="unfavorable">Défavorable</option><option value="not_competent">Hors compétence</option></select></div>
    <div className="field"><label>Synthèse *</label><textarea rows="3" value=${f.summary} onChange=${(e) => setF({ ...f, summary: e.target.value })}/></div>
    <div className="field"><label>Conditions / réserves</label><textarea rows="2" value=${f.conditions} onChange=${(e) => setF({ ...f, conditions: e.target.value })}/></div>
    <div className="field"><label>Rapport joint</label><select value=${f.doc} onChange=${(e) => setF({ ...f, doc: e.target.value })}><option value="">— Aucun —</option>
      ${reports.map((r) => html`<option key=${r.id} value=${r.id}>${r.title}</option>`)}</select>
      <${Uploader} compact projectId=${d.app.project_id} applicationId=${d.app.id} categories=${d.cats.filter((c) => c.code === 'review_report')} defaultCategory="review_report" onDone=${onChange}/></div>
    <div className="row"><button onClick=${() => run('save_review', { p_app: d.app.id, p_opinion: f.opinion || null, p_summary: f.summary, p_conditions: f.conditions || null, p_report_doc: f.doc || null }, 'Avis enregistré (brouillon)')}>Enregistrer le brouillon</button>
      ${canSign && html`<button className="primary" onClick=${() => confirm('Émettre cet avis au nom de votre institution ?') && run('sign_review', { p_review: draft.id }, 'Avis émis')}>✍ Signer et émettre</button>`}</div>
    ${draft && !canSign && html`<p className="hint">Seul un responsable désigné comme signataire peut émettre l'avis.</p>`}<//>`;
}

function InspectionBox({ d, run, onChange }) {
  const [when, setWhen] = useState(''); const [findings, setFindings] = useState(''); const [doc, setDoc] = useState('');
  const pending = d.inspections.find((i) => i.status === 'scheduled');
  const reports = d.docs.filter((x) => x.application_id === d.app.id && x.category_code === 'inspection_report');
  if (pending) return html`<${Card} title="Rapport de visite">
    <p>Visite prévue le <b>${fmtDate(pending.scheduled_at, true)}</b>.</p>
    <div className="field"><label>Constats *</label><textarea rows="3" value=${findings} onChange=${(e) => setFindings(e.target.value)}/></div>
    <div className="field"><label>Rapport (document) *</label><select value=${doc} onChange=${(e) => setDoc(e.target.value)}><option value="">— Choisir —</option>
      ${reports.map((r) => html`<option key=${r.id} value=${r.id}>${r.title}</option>`)}</select>
      <${Uploader} compact projectId=${d.app.project_id} applicationId=${d.app.id} categories=${d.cats.filter((c) => c.code === 'inspection_report')} defaultCategory="inspection_report" onDone=${onChange}/></div>
    <button className="primary" disabled=${!doc} onClick=${() => run('report_inspection', { p_inspection: pending.id, p_findings: findings, p_report_doc: doc }, 'Rapport enregistré')}>Enregistrer le rapport</button><//>`;
  if (!['technical_analysis', 'inspection_to_schedule'].includes(d.app.status)) return null;
  return html`<${Card} title="Programmer une inspection">
    <div className="field"><label>Date et heure</label><input type="datetime-local" value=${when} onChange=${(e) => setWhen(e.target.value)}/></div>
    <button disabled=${!when} onClick=${() => run('schedule_inspection', { p_app: d.app.id, p_when: new Date(when).toISOString(), p_inspector: null, p_comment: null }, 'Inspection programmée')}>Programmer</button>
    <p className="hint">Envoyez ensuite l'« Invitation à une inspection » depuis l'onglet Correspondances.</p><//>`;
}

function DecisionBox({ d, run, onChange }) {
  const ctx = useApp();
  const [f, setF] = useState({ outcome: '', reasons: '', conditions: '', number: '', date: new Date().toISOString().slice(0, 10), doc: '' });
  const decisionDocs = d.docs.filter((x) => x.application_id === d.app.id && x.category_code === 'decision');
  const isSignatory = ctx.signatory_orgs.some((s) => s.can_issue_decisions);
  return html`<${Card} title="Décision de l'autorité compétente" className="decision">
    ${!isSignatory && html`<div className="alert warn">Vous n'êtes pas enregistré comme signataire habilité à décider. Contactez l'administrateur (acte de délégation requis).</div>`}
    <p className="hint">1) Déposez la décision signée (PDF) · 2) renseignez les informations · 3) enregistrez. La notification officielle est envoyée automatiquement aux intervenants.</p>
    <${Uploader} compact projectId=${d.app.project_id} applicationId=${d.app.id} categories=${d.cats.filter((c) => c.code === 'decision')} defaultCategory="decision" onDone=${onChange}/>
    <div className="field"><label>Document de décision signé *</label><select value=${f.doc} onChange=${(e) => setF({ ...f, doc: e.target.value })}><option value="">— Choisir —</option>
      ${decisionDocs.map((r) => html`<option key=${r.id} value=${r.id}>${r.title}</option>`)}</select></div>
    <div className="field"><label>Décision *</label><select value=${f.outcome} onChange=${(e) => setF({ ...f, outcome: e.target.value })}>
      <option value="">— Choisir —</option><option value="approved">Approuvé</option><option value="refused">Refusé</option></select></div>
    <div className="field"><label>Motivation *</label><textarea rows="3" value=${f.reasons} onChange=${(e) => setF({ ...f, reasons: e.target.value })}/></div>
    <div className="field"><label>Conditions / prescriptions</label><textarea rows="2" value=${f.conditions} onChange=${(e) => setF({ ...f, conditions: e.target.value })}/></div>
    <div className="grid2"><div className="field"><label>N° officiel</label><input value=${f.number} onChange=${(e) => setF({ ...f, number: e.target.value })}/></div>
      <div className="field"><label>Date de la décision *</label><input type="date" value=${f.date} onChange=${(e) => setF({ ...f, date: e.target.value })}/></div></div>
    <button className="primary" disabled=${!f.doc || !f.outcome || !f.reasons} onClick=${() => confirm('Enregistrer définitivement cette décision ?') &&
      run('record_decision', { p_app: d.app.id, p_outcome: f.outcome, p_reasons: f.reasons, p_conditions: f.conditions || null, p_official_number: f.number || null, p_decided_at: f.date, p_doc: f.doc }, 'Décision enregistrée et notifiée')}>Enregistrer la décision</button><//>`;
}
