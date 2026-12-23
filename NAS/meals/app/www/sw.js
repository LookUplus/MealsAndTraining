'use strict';
// The installed worker includes recovery.js. No cookies, API responses, login
// pages or meal data are put into Cache Storage, even on a cold start.
importScripts('./recovery.js');
const base = '/app/meals/';
const origin = self.location.origin;

function reconnect(reason) {
  // Run the same public, self-contained UI as the in-page recovery flow, even
  // when the gateway won't serve any of the app's JavaScript. No server text,
  // request URL or query parameters are interpolated into this document.
  const nonce = crypto.randomUUID().replaceAll('-', '');
  const html = `<!doctype html><html lang="zh-CN"><meta charset="utf-8">
    <meta name="viewport" content="width=device-width,initial-scale=1,viewport-fit=cover">
    <title>Meals &amp; Training</title><style nonce="${nonce}">
    :root{color-scheme:light dark;--canvas:#f2f1f6;--ink:#2d3142;--card:#fff;--muted:#585967;--warm:#fce6dd;--bold:#924420;--line:#e7e6ed}
    @media(prefers-color-scheme:dark){:root{--canvas:#1f2230;--ink:#f2f1f6;--card:#2d3142;--muted:#c2c4d3;--warm:#503a3b;--bold:#ffb496;--line:#41465c}}
    *{box-sizing:border-box}body{margin:0;background:var(--canvas);color:var(--ink);font:16px/1.5 system-ui,sans-serif;padding:env(safe-area-inset-top) 16px env(safe-area-inset-bottom)}
    button{cursor:pointer;font:inherit;border:none;font-weight:600}
    .btn{border-radius:14px;padding:10px 18px;min-height:46px;background:var(--warm);color:var(--bold)}
    .btn.primary{background:#ef8354;color:#2d3142}
    ${recoveryStyles}
    </style><main id="app"><a href="/">登录飞牛</a> · <a href="${base}">返回餐单</a></main>
    <script nonce="${nonce}">(${recoverSession.toString()})(document.querySelector('#app'),'${reason}',()=>location.replace('${base}'));</script></html>`;
  return new Response(html, {headers:{
    'Content-Type':'text/html; charset=utf-8','Cache-Control':'private, no-store',
    'Referrer-Policy':'no-referrer','X-Content-Type-Options':'nosniff',
    'Content-Security-Policy':`default-src 'none'; connect-src 'self'; frame-src 'self'; script-src 'nonce-${nonce}'; style-src 'nonce-${nonce}'; base-uri 'none'; form-action 'none'; frame-ancestors 'none'`
  }});
}

async function navigate(request) {
  try {
    const response = await fetch(request, {cache:'no-store', redirect:'manual'});
    if (response.status === 403) return reconnect('denied');
    if (response.status === 401 || response.type === 'opaqueredirect') return reconnect('login');
    if (!response.ok) return reconnect('offline');
    if (!response.headers.get('content-type')?.includes('text/html')) return reconnect('login');
    const page = await response.clone().text();
    // Keep the previous entry point usable if the NAS is rolled back.
    const entry = page.includes('name="meals-entry"') || page.includes('src="/app/meals/app.js"');
    return entry ? response : reconnect('login');
  } catch { return reconnect('offline'); }
}

self.addEventListener('install', event => event.waitUntil(self.skipWaiting()));
self.addEventListener('activate', event => event.waitUntil(self.clients.claim()));
self.addEventListener('fetch', event => {
  const r = event.request, url = new URL(r.url);
  if (r.method !== 'GET' || r.mode !== 'navigate' || r.destination === 'iframe' || url.origin !== origin ||
      ![base, base + 'index.html'].includes(url.pathname)) return;
  event.respondWith(navigate(r));
});
