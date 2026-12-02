// Minimal PWA service worker: caches core app shell assets for fast repeat loads and offline shell fallback.
const CACHE_NAME = 'crisisgrid-shell-v1';
const SHELL_ASSETS = ['/', '/index.html', '/css/app.css', '/js/map.js', '/js/realtime.js', '/manifest.webmanifest', '/icon-192.png'];

self.addEventListener('install', event => {
  event.waitUntil(
    caches.open(CACHE_NAME).then(cache => cache.addAll(SHELL_ASSETS)).then(() => self.skipWaiting())
  );
});

self.addEventListener('activate', event => {
  event.waitUntil(
    caches.keys().then(keys => Promise.all(keys.filter(k => k !== CACHE_NAME).map(k => caches.delete(k)))).then(() => self.clients.claim())
  );
});

self.addEventListener('fetch', event => {
  const req = event.request;
  if (req.method !== 'GET' || req.url.includes('supabase.co')) return;
  event.respondWith(
    fetch(req).catch(() => caches.match(req).then(cached => cached || caches.match('/index.html')))
  );
});
