// BATI-HAÏTI — bibliothèque commune (client Supabase, traductions, utilitaires)
import React from 'https://esm.sh/react@18.3.1';
import htm from 'https://esm.sh/htm@3.1.1';
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2.45.4';
import { SUPABASE_URL, SUPABASE_ANON_KEY } from '../config.js';

export { React };
export const { useState, useEffect, useMemo, useCallback, useRef, createContext, useContext } = React;
export const html = htm.bind(React.createElement);

export const configured = SUPABASE_URL.startsWith('https://') && SUPABASE_ANON_KEY.length > 20;
export const sb = configured
  ? createClient(SUPABASE_URL, SUPABASE_ANON_KEY, { auth: { persistSession: true, autoRefreshToken: true } })
  : null;

// ------------------------------------------------------------ traductions
const DICT = {
  fr: {
    slogan: 'Construire en règle, simplement.',
    login: 'Se connecter', logout: 'Se déconnecter', register: 'Créer un compte',
    email: 'Adresse électronique', password: 'Mot de passe', first_name: 'Prénom', last_name: 'Nom', phone: 'Téléphone',
    dashboard: 'Tableau de bord', projects: 'Mes projets', new_project: 'Nouveau projet',
    correspondences: 'Correspondances', notifications: 'Notifications', profile: 'Mon profil', admin: 'Administration',
    inbox: 'Dossiers', map: 'Carte', save: 'Enregistrer', saved: 'Enregistré', saving: 'Enregistrement…',
    cancel: 'Annuler', send: 'Envoyer', back: 'Retour', next: 'Suivant', loading: 'Chargement…',
    submit_application: 'Soumettre la demande', status: 'Statut', reference: 'Référence',
    documents: 'Documents', forms: 'Formulaires', timeline: 'Suivi', members: 'Intervenants', processing: 'Instruction',
    upload: 'Téléverser', missing_docs: 'Pièces requises', actions_todo: 'Actions à effectuer',
    no_data: 'Rien pour le moment.', offline: 'Hors ligne — vos saisies sont gardées sur cet appareil et seront envoyées au retour du réseau.',
    disclaimer: 'BATI-HAÏTI aide à préparer et suivre les dossiers. Seule l\'autorité compétente délivre ou refuse un permis.',
    account_type: 'Je suis', owner: 'Propriétaire / demandeur', architect: 'Architecte', engineer: 'Ingénieur / bureau d\'études',
    contractor: 'Constructeur / entrepreneur', public_agent: 'Agent d\'une mairie ou d\'un ministère',
    invite: 'Inviter', accept: 'Accepter', decline: 'Refuser', reply: 'Répondre', forward: 'Transférer', print: 'Imprimer / PDF',
    municipality: 'Commune', project_name: 'Nom du projet', project_type: 'Type de construction', create: 'Créer',
  },
  ht: {
    slogan: 'Bati nan règ, san konplikasyon.',
    login: 'Konekte', logout: 'Dekonekte', register: 'Kreye yon kont',
    email: 'Imèl', password: 'Modpas', first_name: 'Prenon', last_name: 'Non', phone: 'Telefòn',
    dashboard: 'Tablo bò', projects: 'Pwojè m yo', new_project: 'Nouvo pwojè',
    correspondences: 'Korespondans', notifications: 'Notifikasyon', profile: 'Pwofil mwen', admin: 'Administrasyon',
    inbox: 'Dosye yo', map: 'Kat', save: 'Anrejistre', saved: 'Anrejistre', saving: 'Ap anrejistre…',
    cancel: 'Anile', send: 'Voye', back: 'Retounen', next: 'Swivan', loading: 'Ap chaje…',
    submit_application: 'Soumèt demann nan', status: 'Eta', reference: 'Referans',
    documents: 'Dokiman', forms: 'Fòmilè', timeline: 'Swivi', members: 'Moun k ap travay sou li', processing: 'Enstriksyon',
    upload: 'Voye dokiman', missing_docs: 'Dokiman yo mande', actions_todo: 'Sa pou w fè',
    no_data: 'Pa gen anyen pou kounye a.', offline: 'Pa gen entènèt — sa w ekri yo rete sou aparèy la, y ap voye lè rezo a tounen.',
    disclaimer: 'BATI-HAÏTI ede prepare ak swiv dosye yo. Se otorite ki gen dwa a sèlman ki bay oswa refize yon pèmi.',
    account_type: 'Mwen se', owner: 'Pwopriyetè / moun k ap fè demann', architect: 'Achitèk', engineer: 'Enjenyè / biwo etid',
    contractor: 'Kontraktè / antreprenè', public_agent: 'Ajan meri oswa ministè',
    invite: 'Envite', accept: 'Aksepte', decline: 'Refize', reply: 'Reponn', forward: 'Voye bay yon lòt', print: 'Enprime / PDF',
    municipality: 'Komin', project_name: 'Non pwojè a', project_type: 'Kalite konstriksyon', create: 'Kreye',
  },
};
let lang = localStorage.getItem('bh_lang') || 'fr';
export const getLang = () => lang;
export const setLang = (l) => { lang = l; localStorage.setItem('bh_lang', l); };
export const t = (k) => DICT[lang][k] ?? DICT.fr[k] ?? k;
export const L = (obj, base) => (obj ? obj[`${base}_${lang}`] ?? obj[`${base}_fr`] : '');

// ------------------------------------------------------------ utilitaires
export const fmtDate = (d, withTime = false) => d ? new Date(d).toLocaleString(lang === 'ht' ? 'fr-HT' : 'fr-FR',
  withTime ? { dateStyle: 'medium', timeStyle: 'short' } : { dateStyle: 'medium' }) : '—';
export const errMsg = (e) => (e?.message || String(e)).replace(/^.*?ERROR:\s*/, '');
export const navigate = (path) => { location.hash = path; };

export async function rpc(fn, args) {
  const { data, error } = await sb.rpc(fn, args);
  if (error) throw error;
  return data;
}
export async function q(promise) {
  const { data, error } = await promise;
  if (error) throw error;
  return data;
}

// Noms affichables
const nameCache = new Map();
export async function names(ids) {
  const missing = [...new Set(ids.filter((id) => id && !nameCache.has(id)))];
  if (missing.length) {
    const rows = await rpc('display_names', { ids: missing });
    rows.forEach((r) => nameCache.set(r.id, r.full_name || '—'));
  }
  return Object.fromEntries(ids.filter(Boolean).map((id) => [id, nameCache.get(id) || '—']));
}

// Libellés de statut (chargés une fois)
let statusLabels = null;
export async function loadStatusLabels() {
  if (!statusLabels) statusLabels = await q(sb.from('status_labels').select('*').order('position'));
  return statusLabels;
}
export const statusLabel = (s, pub = true) => {
  const r = statusLabels?.find((x) => x.status === s);
  return r ? (pub ? L(r, 'public') : L(r, 'label')) : s;
};
export const statusTone = (s) => ({
  draft: 'grey', submitted: 'blue', received: 'blue', under_verification: 'blue', technical_analysis: 'blue',
  incomplete: 'orange', documents_requested: 'orange', waiting_owner: 'orange', waiting_architect: 'orange',
  waiting_contractor: 'orange', forwarded_to_ministry: 'purple', waiting_institutional_opinion: 'purple',
  inspection_to_schedule: 'purple', inspection_done: 'purple', waiting_decision: 'purple',
  approved_by_authority: 'green', refused_by_authority: 'red', archived: 'grey',
}[s] || 'grey');

// Contexte utilisateur partagé
export const AppCtx = createContext(null);
export const useApp = () => useContext(AppCtx);
export const can = (ctx, perm) => !!ctx?.permissions?.includes(perm);
export const isAgent = (ctx) => !!ctx?.roles?.some((r) => ['municipality', 'ministry', 'public_agency'].includes(r.org_type));
export const isAdmin = (ctx) => !!ctx?.roles?.some((r) => r.role_code === 'platform_admin');
export const agentOrgs = (ctx) => (ctx?.roles || []).filter((r) => ['municipality', 'ministry', 'public_agency'].includes(r.org_type))
  .filter((r, i, a) => a.findIndex((x) => x.organization_id === r.organization_id) === i);

// Téléversement : Supabase Storage puis enregistrement contrôlé par la base
export async function uploadDocument({ file, projectId, applicationId, category, title, documentId, comment }) {
  const safe = file.name.normalize('NFD').replace(/[^\w.-]+/g, '_').slice(-80);
  const path = `${projectId}/${crypto.randomUUID()}-${safe}`;
  const { error } = await sb.storage.from('documents').upload(path, file, { contentType: file.type, upsert: false });
  if (error) throw error;
  return rpc('register_document', { p: {
    project_id: projectId, application_id: applicationId, category_code: category, title: title || file.name,
    storage_path: path, original_name: file.name, mime_type: file.type, size_bytes: file.size,
    document_id: documentId || null, comment: comment || null,
  } });
}
export async function openDocument(versionId) {
  const path = await rpc('open_document', { p_version: versionId });
  const { data, error } = await sb.storage.from('documents').createSignedUrl(path, 120);
  if (error) throw error;
  window.open(data.signedUrl, '_blank', 'noopener');
}

// Réduit les photos avant envoi (connexions lentes)
export async function shrinkImage(file, maxSide = 2200) {
  if (!/^image\/(jpeg|png|webp)$/.test(file.type) || file.size < 1_500_000) return file;
  const img = await createImageBitmap(file);
  const scale = Math.min(1, maxSide / Math.max(img.width, img.height));
  const canvas = Object.assign(document.createElement('canvas'), { width: img.width * scale, height: img.height * scale });
  canvas.getContext('2d').drawImage(img, 0, 0, canvas.width, canvas.height);
  const blob = await new Promise((res) => canvas.toBlob(res, 'image/jpeg', 0.85));
  return new File([blob], file.name.replace(/\.\w+$/, '.jpg'), { type: 'image/jpeg' });
}
