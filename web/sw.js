// BATI-HAÏTI — service worker : interface disponible hors ligne (les données restent servies par Supabase)
const CACHE = 'bati-haiti-v1';
const SHELL = ['/', '/index.html', '/styles.css', '/config.js', '/icon.svg', '/manifest.webmanifest',
  '/js/app.js', '/js/lib.js', '/js/ui.js', '/js/pages-public.js', '/js/pages-dossier.js',
  '/js/pages-corr.js', '/js/pages-agency.js', '/js/pages-admin.js', '/js/pages-misc.js'];

self.addEventListener('install', (e) => e.waitUntil(caches.open(CACHE).then((c) => c.addAll(SHELL)).then(() => self.skipWaiting())));
self.addEventListener('activate', (e) => e.waitUntil(caches.keys()
  .then((keys) => Promise.all(keys.filter((k) => k !== CACHE).map((k) => caches.delete(k)))).then(() => self.clients.claim())));

self.addEventListener('fetch', (e) => {
  const url = new URL(e.request.url);
  if (e.request.method !== 'GET') return;
  // Jamais de cache pour l'API, l'authentification ou les fichiers des dossiers
  if (url.hostname.endsWith('supabase.co') || url.hostname.endsWith('supabase.in')) return;
  const isShell = url.origin === location.origin;
  const isLib = ['esm.sh', 'unpkg.com'].includes(url.hostname);
  if (!isShell && !isLib) return;
  // Réseau d'abord pour l'application (mises à jour), cache en secours ; cache d'abord pour les bibliothèques versionnées
  e.respondWith(isLib
    ? caches.match(e.request).then((r) => r || fetch(e.request).then((res) => { const c = res.clone(); caches.open(CACHE).then((x) => x.put(e.request, c)); return res; }))
    : fetch(e.request).then((res) => { const c = res.clone(); caches.open(CACHE).then((x) => x.put(e.request, c)); return res; })
        .catch(() => caches.match(e.request).then((r) => r || caches.match('/index.html'))));
});
