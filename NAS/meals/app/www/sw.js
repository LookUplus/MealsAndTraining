'use strict';
// Only this app's entry page is intercepted. Never put session or planner data in caches.
const base = '/app/meals/';
const origin = self.location.origin;

function reconnect(offline) {
  const title = offline ? '暂时连不上 NAS' : '请重新登录飞牛';
  const tip = offline
    ? '请检查手机网络和 NAS 连接，再试一次。'
    : '请用同一个浏览器登录有权访问餐单的飞牛账号，再回来重试。';
  const html = `<!doctype html><html lang="zh-CN"><meta charset="utf-8">
    <meta name="viewport" content="width=device-width,initial-scale=1">
    <title>Meals &amp; Training</title><style>
    :root{color-scheme:light dark;background:#f2f1f6;color:#2d3142;font:16px/1.65 system-ui}
    main{max-width:27rem;margin:16vh auto;padding:24px}h1{font-size:1.65rem;margin-bottom:0}
    small{font-weight:700}a{display:inline-block;border-radius:13px;background:#ef8354;
    color:#2d3142;text-decoration:none;font-weight:bold;padding:11px 20px;margin:6px 12px 0 0}
    a+a{background:#fce6dd}@media(prefers-color-scheme:dark){:root{background:#1f2230;color:#f2f1f6}}
    </style><main><small>Meals &amp; Training</small><h1>${title}</h1><p>${tip}</p>
    <a href="${base}">重试</a><a href="/" target="_blank" rel="noopener noreferrer">飞牛首页</a></main></html>`;
  return new Response(html, { headers: { 'Content-Type':'text/html; charset=utf-8', 'Cache-Control':'no-store',
    'Referrer-Policy':'no-referrer', 'Content-Security-Policy':"default-src 'none'; style-src 'unsafe-inline'; frame-ancestors 'self'" } });
}

self.addEventListener('activate', event => event.waitUntil(self.clients.claim()));
self.addEventListener('fetch', event => {
  const r = event.request, url = new URL(r.url);
  if (r.method !== 'GET' || r.mode !== 'navigate' || url.origin !== origin ||
      ![base, base + 'index.html'].includes(url.pathname)) return;
  event.respondWith(fetch(r, {cache:'no-store'}).then(async response => {
    if (response.status === 401 || response.status === 403) return reconnect(false);
    if (!response.ok) return response;
    if (!response.headers.get('content-type')?.includes('text/html') ||
        (await response.clone().text()).trim() === 'invalid token') return reconnect(false);
    return response;
  }).catch(() => reconnect(true)));
});
