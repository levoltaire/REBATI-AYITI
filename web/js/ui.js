// BATI-HAÏTI — composants d'interface partagés
import { html, useState, useEffect, useRef, t, L, getLang, fmtDate, errMsg, statusLabel, statusTone,
  uploadDocument, openDocument, shrinkImage, rpc, q, sb, names } from './lib.js';

export const Logo = ({ small }) => html`
  <span className=${'logo' + (small ? ' small' : '')}>
    <svg viewBox="0 0 40 40" aria-hidden="true"><rect width="40" height="40" rx="9" fill="#0b3d91"/>
      <path d="M8 30V18l12-9 12 9v12h-8v-8h-8v8z" fill="#fff"/><rect x="8" y="31" width="24" height="3" fill="#d21034"/></svg>
    <b>BATI-HAÏTI</b>
  </span>`;

export const Spinner = () => html`<div className="spinner" role="status">${t('loading')}</div>`;
export const Empty = ({ children }) => html`<p className="empty">${children || t('no_data')}</p>`;
export const ErrorBox = ({ error }) => error ? html`<div className="alert error" role="alert">${errMsg(error)}</div>` : null;
export const Badge = ({ status, pub = true }) => html`<span className=${'badge ' + statusTone(status)}>${statusLabel(status, pub)}</span>`;

export function Card({ title, actions, children, className = '' }) {
  return html`<section className=${'card ' + className}>
    ${(title || actions) && html`<header className="card-h"><h2>${title}</h2><div className="row">${actions}</div></header>`}
    ${children}</section>`;
}

export function Tabs({ tabs, current, onChange }) {
  return html`<nav className="tabs" role="tablist">${tabs.map((tb) => html`
    <button role="tab" aria-selected=${current === tb.key} className=${current === tb.key ? 'on' : ''}
      onClick=${() => onChange(tb.key)}>${tb.label}${tb.count ? html` <span className="pill">${tb.count}</span>` : ''}</button>`)}</nav>`;
}

export function Modal({ title, onClose, children }) {
  useEffect(() => { const k = (e) => e.key === 'Escape' && onClose(); addEventListener('keydown', k); return () => removeEventListener('keydown', k); }, []);
  return html`<div className="modal-bg" onClick=${(e) => e.target === e.currentTarget && onClose()}>
    <div className="modal" role="dialog" aria-modal="true" aria-label=${title}>
      <header className="card-h"><h2>${title}</h2><button className="ghost" onClick=${onClose} aria-label="Fermer">✕</button></header>
      ${children}</div></div>`;
}

// Petit gestionnaire de messages éphémères
let pushToast = () => {};
export const toast = (msg, tone = 'ok') => pushToast({ msg, tone, id: Math.random() });
export function Toasts() {
  const [items, setItems] = useState([]);
  pushToast = (x) => { setItems((s) => [...s, x]); setTimeout(() => setItems((s) => s.filter((y) => y.id !== x.id)), 5000); };
  return html`<div className="toasts" aria-live="polite">${items.map((x) => html`<div key=${x.id} className=${'toast ' + x.tone}>${x.msg}</div>`)}</div>`;
}

// ------------------------------------------------------------ timeline du dossier
export function Timeline({ history, namesMap }) {
  if (!history?.length) return html`<${Empty}/>`;
  return html`<ol className="timeline">${history.map((h) => html`
    <li key=${h.id} className=${statusTone(h.to_status)}>
      <div className="dot"></div>
      <div><${Badge} status=${h.to_status}/> <small>${fmtDate(h.changed_at, true)}</small>
        <div className="muted">${namesMap?.[h.changed_by] || ''}${h.from_status ? ` · ${statusLabel(h.from_status)} → ${statusLabel(h.to_status)}` : ''}</div>
        ${h.comment && html`<p className="comment">${h.comment}</p>`}
        ${h.document_ids?.length ? html`<small className="muted">📎 ${h.document_ids.length} document(s) associé(s)</small>` : ''}
      </div></li>`)}</ol>`;
}

// Progression simplifiée pour le propriétaire
const STEPS = [['draft'], ['submitted', 'received'], ['under_verification', 'incomplete', 'documents_requested', 'waiting_owner', 'waiting_architect', 'waiting_contractor'],
  ['technical_analysis', 'forwarded_to_ministry', 'waiting_institutional_opinion', 'inspection_to_schedule', 'inspection_done'],
  ['waiting_decision'], ['approved_by_authority', 'refused_by_authority', 'archived']];
const STEP_LABELS = { fr: ['Préparation', 'Dépôt', 'Vérification', 'Analyse', 'Décision', 'Résultat'],
  ht: ['Preparasyon', 'Depo', 'Verifikasyon', 'Analiz', 'Desizyon', 'Rezilta'] };
export function Progress({ status }) {
  const idx = STEPS.findIndex((s) => s.includes(status));
  return html`<ol className="progress">${STEP_LABELS[getLang()].map((l, i) => html`
    <li key=${i} className=${i < idx ? 'done' : i === idx ? 'now' : ''}><span>${i + 1}</span>${l}</li>`)}</ol>`;
}

// ------------------------------------------------------------ carte (Leaflet / OpenStreetMap)
export function MapPicker({ value, onChange, readOnly, points }) {
  const ref = useRef(); const map = useRef(); const marker = useRef();
  useEffect(() => {
    if (!window.L || map.current) return;
    const center = value?.lat ? [value.lat, value.lng] : [18.54, -72.33];
    map.current = window.L.map(ref.current).setView(center, value?.lat ? 16 : 12);
    window.L.tileLayer('https://tile.openstreetmap.org/{z}/{x}/{y}.png', {
      maxZoom: 19, attribution: '© OpenStreetMap' }).addTo(map.current);
    if (value?.lat) marker.current = window.L.marker(center).addTo(map.current);
    (points || []).forEach((p) => window.L.marker([p.lat, p.lng]).addTo(map.current).bindPopup(p.label));
    if (!readOnly) map.current.on('click', (e) => {
      const v = { lat: +e.latlng.lat.toFixed(6), lng: +e.latlng.lng.toFixed(6) };
      marker.current ? marker.current.setLatLng(e.latlng) : (marker.current = window.L.marker(e.latlng).addTo(map.current));
      onChange?.(v);
    });
    setTimeout(() => map.current.invalidateSize(), 200);
  }, []);
  const gps = () => navigator.geolocation?.getCurrentPosition((p) => {
    const v = { lat: +p.coords.latitude.toFixed(6), lng: +p.coords.longitude.toFixed(6) };
    map.current.setView([v.lat, v.lng], 17);
    marker.current ? marker.current.setLatLng([v.lat, v.lng]) : (marker.current = window.L.marker([v.lat, v.lng]).addTo(map.current));
    onChange?.(v);
  }, () => toast('Position GPS indisponible', 'warn'), { enableHighAccuracy: true });
  return html`<div>
    <div ref=${ref} className="map"></div>
    ${!readOnly && html`<div className="row small">
      <button type="button" className="ghost" onClick=${gps}>📍 Utiliser ma position GPS</button>
      <span className="muted">${value?.lat ? `${value.lat}, ${value.lng}` : 'Touchez la carte pour placer le terrain'}</span></div>`}
    <p className="hint">Fond de carte OpenStreetMap. Les limites de parcelles officielles seront affichées uniquement lorsqu'une source autorisée (CNIGS, etc.) sera branchée.</p>
  </div>`;
}

// ------------------------------------------------------------ champ de formulaire dynamique
export function Field({ field, value, onChange, municipalities, disabled }) {
  const id = 'f_' + field.key; const label = L(field, 'label'); const help = L(field, 'help');
  const v = field.validation || {};
  const common = { id, disabled, required: field.required, 'aria-describedby': help ? id + '_h' : undefined };
  let input;
  switch (field.type) {
    case 'section_title': return html`<h3 className="section-title">${label}</h3>`;
    case 'textarea': input = html`<textarea ...${common} rows="3" value=${value || ''} onChange=${(e) => onChange(e.target.value)}/>`; break;
    case 'number': input = html`<input ...${common} type="number" inputMode="decimal" min=${v.min} max=${v.max} value=${value ?? ''} onChange=${(e) => onChange(e.target.value)}/>`; break;
    case 'date': input = html`<input ...${common} type="date" value=${value || ''} onChange=${(e) => onChange(e.target.value)}/>`; break;
    case 'phone': input = html`<input ...${common} type="tel" inputMode="tel" pattern=${v.pattern} value=${value || ''} onChange=${(e) => onChange(e.target.value)}/>`; break;
    case 'email': input = html`<input ...${common} type="email" value=${value || ''} onChange=${(e) => onChange(e.target.value)}/>`; break;
    case 'checkbox': return html`<label className="check"><input type="checkbox" disabled=${disabled} checked=${value === true}
      onChange=${(e) => onChange(e.target.checked)}/> ${label}${field.required ? ' *' : ''}</label>`;
    case 'select': case 'municipality': {
      const opts = field.type === 'municipality'
        ? (municipalities || []).map((m) => ({ value: m.id, label: m.name }))
        : (field.options || []).map((o) => ({ value: o.value, label: L(o, 'label') }));
      input = html`<select ...${common} value=${value || ''} onChange=${(e) => onChange(e.target.value)}>
        <option value="">— Choisir —</option>${opts.map((o) => html`<option key=${o.value} value=${o.value}>${o.label}</option>`)}</select>`;
      break;
    }
    case 'radio': return html`<fieldset className="field"><legend>${label}${field.required ? ' *' : ''}</legend>
      ${(field.options || []).map((o) => html`<label className="check" key=${o.value}><input type="radio" name=${id} disabled=${disabled}
        checked=${value === o.value} onChange=${() => onChange(o.value)}/> ${L(o, 'label')}</label>`)}
      ${help && html`<small className="hint">${help}</small>`}</fieldset>`;
    case 'geo_point': return html`<div className="field"><label>${label}</label>
      <${MapPicker} value=${value} onChange=${onChange} readOnly=${disabled}/></div>`;
    default: input = html`<input ...${common} type="text" maxLength=${v.maxLength} value=${value || ''} onChange=${(e) => onChange(e.target.value)}/>`;
  }
  return html`<div className="field"><label htmlFor=${id}>${label}${field.required ? ' *' : ''}</label>${input}
    ${help && html`<small className="hint" id=${id + '_h'}>${help}</small>`}</div>`;
}

// ------------------------------------------------------------ formulaire avec sauvegarde automatique
export function DynamicForm({ form, applicationId, submission, editable, municipalities, onSaved }) {
  const draftKey = `bh_draft_${applicationId}_${form.code}`;
  const [fields, setFields] = useState(null);
  const [data, setData] = useState(() => {
    const local = JSON.parse(localStorage.getItem(draftKey) || 'null');
    return local?.data || submission?.data || {};
  });
  const [version, setVersion] = useState(submission?.version ?? null);
  const [state, setState] = useState(localStorage.getItem(draftKey) ? 'local' : 'idle');
  const [error, setError] = useState(null);
  const timer = useRef();
  useEffect(() => { q(sb.from('form_fields').select('*').eq('form_id', form.id).order('position')).then(setFields).catch(setError); }, [form.id]);

  const save = async (d) => {
    if (!navigator.onLine) { setState('local'); return; }
    setState('saving');
    try {
      const r = await rpc('save_form', { p_app: applicationId, p_form: form.code, p_data: d, p_version: version });
      setVersion(r.version); localStorage.removeItem(draftKey); setState(r.is_complete ? 'complete' : 'saved'); setError(null);
      onSaved?.(r);
    } catch (e) { setState('error'); setError(e); }
  };
  const update = (k, v) => {
    const d = { ...data, [k]: v }; setData(d);
    localStorage.setItem(draftKey, JSON.stringify({ data: d, at: Date.now() }));
    setState('local'); clearTimeout(timer.current); timer.current = setTimeout(() => save(d), 1500);
  };
  useEffect(() => { const on = () => state === 'local' && save(data); addEventListener('online', on); return () => removeEventListener('online', on); });

  if (!fields) return html`<${Spinner}/>`;
  const visible = fields.filter((f) => !f.visible_if);
  const missing = visible.filter((f) => f.required && f.type !== 'section_title'
    && (f.type === 'checkbox' ? data[f.key] !== true : data[f.key] == null || String(data[f.key]).trim() === '' || (typeof data[f.key] === 'object' && !data[f.key]?.lat)));
  const stateText = { idle: '', local: '💾 Gardé sur cet appareil', saving: t('saving'), saved: '✓ ' + t('saved'),
    complete: '✓ Formulaire complet', error: '⚠ Non enregistré' }[state];
  return html`<form className="dform" onSubmit=${(e) => { e.preventDefault(); save(data); }}>
    ${L(form, 'description') && html`<p className="muted">${L(form, 'description')}</p>`}
    <${ErrorBox} error=${error}/>
    ${visible.map((f) => html`<${Field} key=${f.key} field=${f} value=${data[f.key]} disabled=${!editable}
        municipalities=${municipalities} onChange=${(v) => update(f.key, v)}/>`)}
    ${editable && html`<div className="row sticky-actions">
      <button className="primary" type="submit">${t('save')}</button>
      <span className=${'save-state ' + state}>${stateText}</span>
      ${missing.length > 0 && html`<span className="muted">${missing.length} champ(s) obligatoire(s) à remplir</span>`}</div>`}
  </form>`;
}

// ------------------------------------------------------------ documents
export function Uploader({ projectId, applicationId, categories, defaultCategory, documentId, onDone, compact }) {
  const [cat, setCat] = useState(defaultCategory || '');
  const [busy, setBusy] = useState(false); const [error, setError] = useState(null);
  const pick = async (e) => {
    const files = [...e.target.files]; e.target.value = '';
    if (!files.length) return;
    const c = categories.find((x) => x.code === cat);
    if (!c) { setError(new Error('Choisissez d\'abord la catégorie du document.')); return; }
    setBusy(true); setError(null);
    try {
      for (let f of files) {
        f = await shrinkImage(f);
        if (!c.allowed_mime.includes(f.type)) throw new Error(`« ${f.name} » : format non accepté (${c.allowed_mime.join(', ')})`);
        if (f.size > c.max_size_mb * 1048576) throw new Error(`« ${f.name} » dépasse ${c.max_size_mb} Mo`);
        await uploadDocument({ file: f, projectId, applicationId, category: cat, documentId });
      }
      toast('Document(s) envoyé(s)'); onDone?.();
    } catch (er) { setError(er); } finally { setBusy(false); }
  };
  return html`<div className=${'uploader' + (compact ? ' compact' : '')}>
    <${ErrorBox} error=${error}/>
    <div className="row">
      ${!documentId && html`<select value=${cat} onChange=${(e) => setCat(e.target.value)} aria-label="Catégorie">
        <option value="">— Catégorie du document —</option>
        ${categories.map((c) => html`<option key=${c.code} value=${c.code}>${L(c, 'name')}</option>`)}</select>`}
      <label className=${'button ' + (busy ? 'disabled' : 'primary')}>
        ${busy ? t('saving') : documentId ? '⬆ Nouvelle version' : '⬆ ' + t('upload')}
        <input type="file" hidden multiple=${!documentId} disabled=${busy} accept="application/pdf,image/jpeg,image/png" onChange=${pick}/></label>
    </div>
    ${!compact && html`<small className="hint">PDF, JPG ou PNG. Les photos sont réduites automatiquement. Un contrôle antivirus côté serveur est prévu (statut « en attente » tant qu'il n'est pas branché).</small>`}
  </div>`;
}

export function DocumentList({ documents, categories, projectId, applicationId, canUpload, onChange }) {
  const [versions, setVersions] = useState({}); const [open, setOpen] = useState(null);
  useEffect(() => {
    const ids = documents.map((d) => d.id);
    if (!ids.length) return;
    q(sb.from('document_versions').select('*').in('document_id', ids).order('version_no', { ascending: false }))
      .then((rows) => setVersions(rows.reduce((m, r) => ((m[r.document_id] ||= []).push(r), m), {})));
  }, [documents]);
  const catName = (c) => L(categories.find((x) => x.code === c), 'name') || c;
  if (!documents.length) return html`<${Empty}>Aucun document pour l'instant.<//>`;
  return html`<ul className="doclist">${documents.map((d) => {
    const vs = versions[d.id] || []; const cur = vs[0];
    return html`<li key=${d.id}>
      <div className="grow"><b>${d.title}</b><div className="muted small">${catName(d.category_code)} · v${d.current_version} · ${fmtDate(d.created_at)}
        ${cur?.scan_status === 'pending' ? ' · analyse antivirus en attente' : ''}</div>
        ${open === d.id && html`<ul className="versions">${vs.map((v) => html`<li key=${v.id}>
          v${v.version_no} — ${v.original_name} (${Math.round(v.size_bytes / 1024)} Ko) · ${fmtDate(v.uploaded_at, true)}
          <button className="link" onClick=${() => openDocument(v.id).catch((e) => toast(errMsg(e), 'error'))}>Ouvrir</button></li>`)}</ul>`}
      </div>
      <div className="row">
        ${cur && html`<button className="ghost" onClick=${() => openDocument(cur.id).catch((e) => toast(errMsg(e), 'error'))}>Ouvrir</button>`}
        ${vs.length > 1 && html`<button className="ghost" onClick=${() => setOpen(open === d.id ? null : d.id)}>Historique (${vs.length})</button>`}
        ${canUpload && html`<${Uploader} compact projectId=${projectId} applicationId=${applicationId} categories=${categories}
            documentId=${d.id} defaultCategory=${d.category_code} onDone=${onChange}/>`}
      </div></li>`;
  })}</ul>`;
}

export function NameList({ ids }) {
  const [map, setMap] = useState({});
  useEffect(() => { names(ids).then(setMap); }, [ids.join()]);
  return ids.map((id) => map[id]).filter(Boolean).join(', ');
}
