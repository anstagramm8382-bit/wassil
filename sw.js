const WASL_SW_VERSION = '2.18.14';

self.addEventListener('install', event => {
  event.waitUntil(self.skipWaiting());
});

self.addEventListener('activate', event => {
  event.waitUntil(self.clients.claim());
});

self.addEventListener('push', event => {
  event.waitUntil((async () => {
    let payload = {};
    try {
      payload = event.data ? event.data.json() : {};
    } catch (_) {
      payload = { body: event.data ? event.data.text() : '' };
    }
    const title = String(payload.title || 'وَصْل | WASL').slice(0, 90);
    const body = String(payload.body || 'لديك إشعار جديد.').slice(0, 240);
    const scope = self.registration.scope;
    const rawUrl = String(payload.url || './');
    const relativeUrl = rawUrl.replace(/^\/+/, '');
    let targetUrl = new URL(relativeUrl || './', scope);
    if (targetUrl.origin !== self.location.origin) targetUrl = new URL('./', scope);
    const icon = new URL('icon-192.png', scope).href;
    const badge = new URL('icon-192.png', scope).href;
    await self.registration.showNotification(title, {
      body,
      icon,
      badge,
      tag: String(payload.tag || 'wasl-notification').slice(0, 100),
      renotify: true,
      data: { url: targetUrl.href },
      dir: 'rtl',
      lang: 'ar'
    });
  })());
});

self.addEventListener('notificationclick', event => {
  event.notification.close();
  event.waitUntil((async () => {
    const scope = self.registration.scope;
    const raw = String(event.notification.data?.url || './');
    const target = new URL(raw, scope);
    if (target.origin !== self.location.origin) return;
    const windows = await self.clients.matchAll({ type: 'window', includeUncontrolled: true });
    for (const client of windows) {
      if (client.url.startsWith(scope) && 'focus' in client) {
        if ('navigate' in client && client.url !== target.href) await client.navigate(target.href);
        return client.focus();
      }
    }
    if (self.clients.openWindow) return self.clients.openWindow(target.href);
  })());
});

self.addEventListener('notificationclose', () => {});
