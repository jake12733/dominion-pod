// 앱 화면은 저장해 두고(오프라인에서도 열림), RunPod API 요청은 절대 저장하지 않고 그대로 보낸다
const V = 'dpod-v10';
const SHELL = ['./', 'index.html', 'manifest.webmanifest', 'marble.js', 'qrcode.js', 'icon.svg', 'icon-192.png'];
self.addEventListener('install', (e) => { e.waitUntil(caches.open(V).then((c) => c.addAll(SHELL))); self.skipWaiting(); });
self.addEventListener('activate', (e) => { e.waitUntil(caches.keys().then((ks) => Promise.all(ks.filter((k) => k !== V).map((k) => caches.delete(k))))); self.clients.claim(); });
self.addEventListener('fetch', (e) => {
  const u = new URL(e.request.url);
  if (e.request.method !== 'GET' || u.hostname.endsWith('runpod.io') || u.hostname.endsWith('runpod.net')) return;
  // 새 판을 먼저 받아 보고, 안 되면 저장본
  e.respondWith(fetch(e.request).then((res) => { if (res.ok && u.origin === location.origin) { const c = res.clone(); caches.open(V).then((s) => s.put(e.request, c)); } return res; }).catch(() => caches.match(e.request)));
});
