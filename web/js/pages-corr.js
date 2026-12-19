// BATI-HAÏTI — module de correspondances administratives
import { html, useState, useEffect, t, sb, q, rpc, errMsg, navigate, fmtDate, names, useApp, agentOrgs, can } from './lib.js';
import { Card, Spinner, Empty, ErrorBox, Modal, toast, Logo } from './ui.js';

const KIND = { private: 'Message', institutional: 'Message de service', official: 'Lettre officielle' };

export function CorrespondenceList({ applicationId }) {
  const [rows, setRows] = useState(null); const [error, setError] = useState(null); const [nm, setNm] = useState({});
  useEffect(() => {
    (async () => {
      try {
        let qq = sb.from('correspondences').select('id,reference,subject,kind,status,sender_id,sender_org_id,created_at,sent_at,action_required,response_due_at,application_id,organizations:sender_org_id(name),correspondence_recipients(recipient_user_id,recipient_org_id,first_read_at,type)')
          .order('created_at', { ascending: false }).limit(200);
        if (applicationId) qq = qq.eq('application_id', applicationId);
        const r = await q(qq); setRows(r); setNm(await names(r.map((x) => x.sender_id)));
      } catch (e) { setError(e); }
    })();
  }, [applicationId]);
  if (error) return html`<${ErrorBox} error=${error}/>`;
  if (!rows) return html`<${Spinner}/>`;
  if (!rows.length) return html`<${Empty}>Aucune correspondance.<//>`;
  return html`<ul className="mail">${rows.map((c) => html`<li key=${c.id} className=${c.status === 'pending_signature' ? 'pending' : ''}>
    <a href=${'#/correspondance/' + c.id}>
      <div className="row between"><b>${c.subject}</b><small>${fmtDate(c.sent_at || c.created_at, true)}</small></div>
      <div className="muted small">${c.reference} · ${KIND[c.kind]} · de ${c.organizations?.name || nm[c.sender_id] || '—'}
        ${c.status === 'pending_signature' ? ' · ✍ en attente de signature' : ''}
        ${c.action_required ? ' · ⚑ action demandée' : ''}${c.response_due_at ? ' avant le ' + fmtDate(c.response_due_at) : ''}</div></a></li>`)}</ul>`;
}

export function CorrespondencesPage() {
  return html`<div className="stack"><div className="page-h"><h1>${t('correspondences')}</h1></div>
    <${Card}><p className="muted small">Pour écrire, ouvrez le dossier concerné : les destinataires possibles sont les intervenants de ce dossier.</p>
    <${CorrespondenceList}/><//></div>`;
}

export function CorrespondenceView({ id }) {
  const ctx = useApp();
  const [c, setC] = useState(null); const [error, setError] = useState(null); const [extra, setExtra] = useState({});
  const [mode, setMode] = useState(null);
  const load = async () => {
    try {
      const row = (await q(sb.from('correspondences').select('*, organizations:sender_org_id(*), correspondence_recipients(*), correspondence_attachments(document_id, documents(title, id))').eq('id', id)))[0];
      if (!row) throw new Error('Correspondance introuvable ou accès non autorisé.');
      const thread = await q(sb.from('correspondences').select('id,reference,subject,sent_at,created_at,sender_id').eq('thread_id', row.thread_id).order('created_at'));
      const sig = row.signatory_id ? (await q(sb.from('signatories').select('title,user_id').eq('id', row.signatory_id)))[0] : null;
      const orgIds = row.correspondence_recipients.map((r) => r.recipient_org_id).filter(Boolean);
      const orgs = orgIds.length ? await q(sb.from('organizations').select('id,name').in('id', orgIds)) : [];
      const app = row.application_id ? (await q(sb.from('applications').select('id,reference,project_id').eq('id', row.application_id)))[0] : null;
      const nm = await names([row.sender_id, ...row.correspondence_recipients.map((r) => r.recipient_user_id), ...thread.map((x) => x.sender_id), sig?.user_id]);
      setExtra({ thread, sig, orgs, nm, app }); setC(row);
      if (row.status === 'sent' && row.sender_id !== ctx.profile.id) rpc('mark_correspondence_read', { p_id: id, p_acknowledge: false }).catch(() => {});
    } catch (e) { setError(e); }
  };
  useEffect(() => { load(); }, [id]);
  if (error) return html`<${ErrorBox} error=${error}/>`;
  if (!c) return html`<${Spinner}/>`;
  const { nm, orgs, sig, thread, app } = extra;
  const rcpt = (type) => c.correspondence_recipients.filter((r) => r.type === type)
    .map((r) => r.recipient_user_id ? nm[r.recipient_user_id] : orgs.find((o) => o.id === r.recipient_org_id)?.name).join(', ');
  const mine = c.correspondence_recipients.find((r) => r.recipient_user_id === ctx.profile.id);
  const canSign = c.status === 'pending_signature' && ctx.signatory_orgs.some((s) => s.organization_id === c.sender_org_id);
  const org = c.organizations;
  const act = async (fn, args, msg) => { try { await rpc(fn, args); toast(msg); load(); } catch (e) { toast(errMsg(e), 'error'); } };
  return html`<div className="stack">
    <div className="page-h no-print"><a className="muted" href=${app ? '#/dossier/' + app.id + '?onglet=correspondances' : '#/correspondances'}>← ${t('back')}</a>
      <div className="row">
        ${c.status === 'sent' && html`<button onClick=${() => setMode('reply')}>↩ ${t('reply')}</button>
          <button onClick=${() => setMode('forward')}>↪ ${t('forward')}</button>`}
        ${mine && !mine.acknowledged_at && c.status === 'sent' && html`<button onClick=${() => act('mark_correspondence_read', { p_id: id, p_acknowledge: true }, 'Accusé de réception enregistré')}>✓ Accuser réception</button>`}
        ${canSign && html`<button className="primary" onClick=${() => confirm('Signer et envoyer cette correspondance au nom de l\'institution ?') && act('sign_correspondence', { p_id: id }, 'Correspondance signée et envoyée')}>✍ Signer et envoyer</button>`}
        <button onClick=${() => print()}>🖨 ${t('print')}</button></div></div>

    <article className="letter">
      <header className="letter-h">
        ${org ? html`<div><b className="org">${org.name}</b>${org.service_name ? html`<div>${org.service_name}</div>` : ''}
          <div className="small">${[org.address, org.phone, org.email].filter(Boolean).join(' · ')}</div></div>` : html`<div><b>${nm[c.sender_id]}</b></div>`}
        <div className="right"><${Logo} small/></div></header>
      <div className="letter-meta">
        <div><b>Référence :</b> ${c.reference}${app ? html` · <b>Dossier :</b> <a href=${'#/dossier/' + app.id}>${app.reference || '—'}</a>` : ''}</div>
        <div><b>Date :</b> ${fmtDate(c.sent_at || c.created_at, true)} · <b>Type :</b> ${KIND[c.kind]}</div>
        <div><b>De :</b> ${nm[c.sender_id]}${org ? ' — ' + org.name : ''}</div>
        <div><b>À :</b> ${rcpt('to') || '—'}</div>${rcpt('cc') && html`<div><b>Copie :</b> ${rcpt('cc')}</div>`}
        <div className="subject"><b>Objet :</b> ${c.subject}</div>
        ${c.action_required && html`<div className="alert warn">Réponse ou action demandée${c.response_due_at ? ' avant le ' + fmtDate(c.response_due_at) : ''}.</div>`}
      </div>
      <div className="letter-body">${c.body}</div>
      ${c.correspondence_attachments.length > 0 && html`<div className="letter-att"><b>Pièces jointes :</b><ul>
        ${c.correspondence_attachments.map((a) => html`<li key=${a.document_id}>${a.documents?.title || 'Document'}</li>`)}</ul>
        <small className="muted no-print">Consultez-les dans l'onglet Documents du dossier.</small></div>`}
      <footer className="letter-sign">
        ${c.kind === 'official' ? (c.status === 'sent'
          ? html`<div><b>${sig ? nm[sig.user_id] : ''}</b><div>${sig?.title}</div><div className="stamp">Validé électroniquement par le signataire désigné de l'institution</div></div>`
          : html`<div className="stamp pending">En attente de signature par un signataire habilité — non envoyée</div>`)
        : c.kind === 'institutional' ? html`<div className="muted small">Message de service : n'a pas valeur de décision administrative.</div>`
        : html`<div><b>${nm[c.sender_id]}</b></div>`}
      </footer>
      <div className="muted small">Généré par BATI-HAÏTI. Seule la décision signée par l'autorité compétente fait foi.</div>
    </article>

    <${Card} title="Accusés et lecture" className="no-print"><ul className="list">${c.correspondence_recipients.map((r) => html`<li key=${r.id}>
      ${r.recipient_user_id ? nm[r.recipient_user_id] : orgs.find((o) => o.id === r.recipient_org_id)?.name} (${r.type === 'cc' ? 'copie' : 'destinataire'}) —
      ${r.delivered_at ? 'remis le ' + fmtDate(r.delivered_at, true) : 'non remis'}
      ${r.first_read_at ? ' · lu le ' + fmtDate(r.first_read_at, true) : ' · non lu'}
      ${r.acknowledged_at ? ' · accusé de réception le ' + fmtDate(r.acknowledged_at, true) : ''}</li>`)}</ul><//>
    ${thread.length > 1 && html`<${Card} title="Fil de discussion" className="no-print">${thread.map((x) => html`
      <a key=${x.id} className=${'item block' + (x.id === c.id ? ' on' : '')} href=${'#/correspondance/' + x.id}>
        <b>${x.subject}</b> <span className="muted small">— ${nm[x.sender_id]} · ${fmtDate(x.sent_at || x.created_at, true)}</span></a>`)}<//>`}
    ${mode && app && html`<${Modal} title=${mode === 'reply' ? t('reply') : t('forward')} onClose=${() => setMode(null)}>
      <${Compose} app=${app} parent=${c} mode=${mode} onSent=${(nid) => { setMode(null); navigate('/correspondance/' + nid); }}/><//>`}
  </div>`;
}

export function Compose({ app, docs, parent, mode, onSent }) {
  const ctx = useApp();
  const orgsAgent = agentOrgs(ctx);
  const [contacts, setContacts] = useState([]); const [templates, setTemplates] = useState([]); const [allDocs, setAllDocs] = useState(docs || []);
  const [f, setF] = useState({
    kind: orgsAgent.length ? 'institutional' : 'private', as_org: orgsAgent[0]?.organization_id || '',
    to: parent && mode === 'reply' ? [parent.sender_org_id ? 'org:' + parent.sender_org_id : 'user:' + parent.sender_id] : [],
    cc: [], template_code: '', subject: parent ? (mode === 'reply' ? 'RE : ' : 'TR : ') + parent.subject : '',
    body: parent && mode === 'forward' ? `\n\n----- Correspondance transférée (${parent.reference}) -----\n${parent.body}` : '',
    action_required: false, due: '', attachments: [] });
  const [error, setError] = useState(null); const [busy, setBusy] = useState(false);
  useEffect(() => {
    rpc('correspondence_contacts', { p_app: app.id }).then(setContacts).catch(setError);
    q(sb.from('correspondence_templates').select('*').eq('is_active', true).eq('lang', 'fr')).then(setTemplates);
    if (!docs) q(sb.from('documents').select('id,title').eq('project_id', app.project_id).is('deleted_at', null)).then(setAllDocs);
  }, []);
  const tplAllowed = templates.filter((x) => f.kind === 'official' ? x.kind === 'official' && (!x.organization_id || x.organization_id === f.as_org)
    : x.kind === 'private' && x.code === 'free');
  const applyTpl = (code) => {
    const tp = templates.find((x) => x.code === code && (x.organization_id === f.as_org || !x.organization_id));
    const fill = (s) => (s || '').replaceAll('{{reference}}', app.reference || '');
    setF({ ...f, template_code: code, subject: tp?.subject ? fill(tp.subject) : f.subject, body: tp?.body ? fill(tp.body) : f.body,
      action_required: tp?.requires_response || f.action_required });
  };
  const toggle = (list, v) => setF({ ...f, [list]: f[list].includes(v) ? f[list].filter((x) => x !== v) : [...f[list], v] });
  const send = async (e) => {
    e.preventDefault(); setBusy(true); setError(null);
    const pick = (arr, k) => arr.filter((x) => x.startsWith(k + ':')).map((x) => x.slice(k.length + 1));
    try {
      const id = await rpc('send_correspondence', { p: {
        application_id: app.id, kind: f.kind, as_org: f.kind === 'private' ? null : f.as_org,
        to_users: pick(f.to, 'user'), to_orgs: pick(f.to, 'org'), cc_users: pick(f.cc, 'user'),
        subject: f.subject, body: f.body, template_code: f.template_code || null, action_required: f.action_required,
        response_due_at: f.due ? new Date(f.due + 'T23:59:00').toISOString() : null, attachments: f.attachments,
        in_reply_to: mode === 'reply' ? parent.id : null, forwarded_from: mode === 'forward' ? parent.id : null } });
      toast('Correspondance enregistrée'); onSent?.(id);
    } catch (er) { setError(er); } finally { setBusy(false); }
  };
  const label = (c) => `${c.name || '—'} (${c.kind === 'org' ? 'institution' : c.detail})`;
  return html`<form className="compose" onSubmit=${send}>
    <${ErrorBox} error=${error}/>
    ${orgsAgent.length > 0 && html`<div className="grid2">
      <div className="field"><label>Type</label><select value=${f.kind} onChange=${(e) => setF({ ...f, kind: e.target.value, template_code: '' })}>
        <option value="institutional">Message de service (sans valeur de décision)</option>
        <option value="official">Lettre officielle (signataire habilité)</option></select></div>
      <div className="field"><label>Au nom de</label><select value=${f.as_org} onChange=${(e) => setF({ ...f, as_org: e.target.value })}>
        ${orgsAgent.map((o) => html`<option key=${o.organization_id} value=${o.organization_id}>${o.org_name}</option>`)}</select></div></div>`}
    ${f.kind === 'official' && html`<div className="field"><label>Modèle</label><select value=${f.template_code} onChange=${(e) => applyTpl(e.target.value)}>
      <option value="">— Aucun —</option>${tplAllowed.map((x) => html`<option key=${x.id} value=${x.code}>${x.title}</option>`)}</select>
      ${!ctx.signatory_orgs.some((s) => s.organization_id === f.as_org) && html`<small className="hint">Vous n'êtes pas signataire : la lettre sera mise en attente de signature.</small>`}</div>`}
    <fieldset className="field"><legend>Destinataires *</legend><div className="chips">${contacts.map((c) => html`
      <label key=${c.kind + c.id} className=${'chip' + (f.to.includes(c.kind + ':' + c.id) ? ' on' : '')}>
        <input type="checkbox" checked=${f.to.includes(c.kind + ':' + c.id)} onChange=${() => toggle('to', c.kind + ':' + c.id)}/>${label(c)}</label>`)}</div></fieldset>
    ${contacts.some((c) => c.kind === 'user') && html`<fieldset className="field"><legend>Copie</legend><div className="chips">${contacts.filter((c) => c.kind === 'user').map((c) => html`
      <label key=${'cc' + c.id} className=${'chip' + (f.cc.includes('user:' + c.id) ? ' on' : '')}>
        <input type="checkbox" checked=${f.cc.includes('user:' + c.id)} onChange=${() => toggle('cc', 'user:' + c.id)}/>${label(c)}</label>`)}</div></fieldset>`}
    <div className="field"><label>Objet *</label><input required value=${f.subject} onChange=${(e) => setF({ ...f, subject: e.target.value })}/></div>
    <div className="field"><label>Contenu *</label><textarea required rows="8" value=${f.body} onChange=${(e) => setF({ ...f, body: e.target.value })}/></div>
    ${allDocs.length > 0 && html`<fieldset className="field"><legend>Pièces jointes (documents du dossier)</legend><div className="chips">${allDocs.map((d) => html`
      <label key=${d.id} className=${'chip' + (f.attachments.includes(d.id) ? ' on' : '')}><input type="checkbox" checked=${f.attachments.includes(d.id)}
        onChange=${() => toggle('attachments', d.id)}/>${d.title}</label>`)}</div></fieldset>`}
    <div className="row"><label className="check"><input type="checkbox" checked=${f.action_required} onChange=${(e) => setF({ ...f, action_required: e.target.checked })}/> Demander une réponse ou une action</label>
      ${f.action_required && html`<label>avant le <input type="date" value=${f.due} onChange=${(e) => setF({ ...f, due: e.target.value })}/></label>`}</div>
    <button className="primary" disabled=${busy}>${busy ? t('loading') : t('send')}</button>
  </form>`;
}
