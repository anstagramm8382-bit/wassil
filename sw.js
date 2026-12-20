// WASL service worker — network-first لملفات التطبيق، ولا يُخزَّن أي طلب إلى Supabase/API/Storage.
const VERSION = 'wasl-v121-same-profile-layout-225';
const SHELL = ['./', 'index.html', 'admin.html', 'config.js', 'wasl-theme.js', 'wasl-v2.css', 'wasl-tg.css', 'wasl-glass.css', 'wasl-design.css', 'dev-ali.jpg', 'wasl-admin-v2.css', 'manifest.json', 'app-version.json', 'logo.png', 'logo-96.png', 'icon-192.png', 'icon-512.png', 'apple-touch-icon.png', 'favicon-32.png', 'logo.svg', 'icon-maskable-192.png', 'icon-maskable-512.png'];
self.addEventListener('install', e => { e.waitUntil(caches.open(VERSION).then(c => Promise.allSettled(SHELL.map(u => c.add(u)))).then(() => self.skipWaiting())); });
self.addEventListener('activate', e => { e.waitUntil(caches.keys().then(k => Promise.all(k.filter(x => x.startsWith('wasl-') && x !== VERSION).map(x => caches.delete(x)))).then(() => self.clients.claim())); });
self.addEventListener('message', event => { if (event.data && event.data.type === 'SKIP_WAITING') self.skipWaiting(); });
self.addEventListener('fetch', e => {
  const u = new URL(e.request.url);
  if (e.request.method !== 'GET' || u.origin !== location.origin) return;
  const request = e.request.mode === 'navigate' ? new Request(e.request, { cache: 'no-store' }) : e.request;
  e.respondWith(fetch(request).then(r => {
    if (r.ok && e.request.method === 'GET') {
      const cp = r.clone();
      caches.open(VERSION).then(c => c.put(e.request, cp));
    }
    return r;
  }).catch(() => caches.open(VERSION).then(c => c.match(e.request)).then(r => r || (e.request.mode === 'navigate' ? caches.match('index.html') : Response.error()))));
});

self.addEventListener('push', event => {
  let data = {};
  try { data = event.data ? event.data.json() : {}; } catch (_) { data = { body: event.data ? event.data.text() : '' }; }
  const icon = new URL('icon-192.png', self.registration.scope).href;
  const rawUrl = typeof data.url === 'string' ? data.url : './';
  const target = rawUrl.startsWith('/?openChat=') || rawUrl.startsWith('/?openCall=')
    ? new URL('.' + rawUrl, self.registration.scope).href
    : new URL(rawUrl, self.registration.scope).href;
  event.waitUntil(self.registration.showNotification(data.title || 'وَصْل', {
    body: data.body || 'لديك إشعار جديد',
    icon,
    badge: icon,
    tag: data.tag || 'wasl-notification',
    data: { url: target },
    renotify: true,
    requireInteraction: !!data.requireInteraction
  }));
});
self.addEventListener('notificationclick', event => {
  event.notification.close();
  const target = event.notification.data && event.notification.data.url
    ? event.notification.data.url
    : self.registration.scope;
  event.waitUntil((async () => {
    const clients = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    for (const client of clients) {
      if (new URL(client.url).origin === self.location.origin) {
        if (client.navigate) await client.navigate(target);
        return client.focus();
      }
    }
    return self.clients.openWindow(target);
  })());
});
