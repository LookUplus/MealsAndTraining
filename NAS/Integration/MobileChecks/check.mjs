// Synthetic fixture only. Page assets and the Swift planner are the real app.
// A loopback server substitutes for fnOS to simulate revision and login failures.
import assert from 'node:assert/strict';
import { spawn, execFileSync } from 'node:child_process';
import { accessSync, constants, mkdtempSync, readFileSync, rmSync } from 'node:fs';
import { createServer } from 'node:http';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';
import { setTimeout as wait } from 'node:timers/promises';
import { once } from 'node:events';

const project = resolve(import.meta.dirname, '../..');
const root = join(project, 'meals/app/www');
const engine = process.env.MEALS_TEST_ENGINE || join(project, 'engine/Tests/.local/engine');
const browser = process.env.MEALS_CHROME || '/Applications/Google Chrome.app/Contents/MacOS/Google Chrome';
accessSync(browser, constants.X_OK);
accessSync(engine, constants.X_OK);

const today = '2026-05-11';
const writes = [];
let homes=0, posts=0, autoLogin=false, deny=false, gatewayDown=false;
let document = JSON.parse(readFileSync(join(project, 'engine/Tests/example.json')));
let origin, revision = 0, fail = false, auth = true;
const server = createServer(async (req, res) => {
  if ('http://' + req.headers.host !== origin) return res.writeHead(403).end();
  const url = new URL(req.url, origin);
  const path = url.pathname.replace(/^\/app\/meals\//, '');
  res.setHeader('Content-Security-Policy', "default-src 'none'; connect-src 'self'; style-src 'self'; script-src 'self'; worker-src 'self'; frame-src 'self'; manifest-src 'self'; img-src 'self' data:; frame-ancestors 'self'; form-action 'none'; base-uri 'none'");
  res.setHeader('Referrer-Policy', 'same-origin');
  res.setHeader('Cache-Control', 'private, no-store');
  if (req.method==='POST') posts++;
  if (url.pathname==='/') {
    homes++;
    res.setHeader('Content-Type','text/html');
    return res.end(autoLogin ? '<script src="/refresh-fixture.js"></script>' : '<p>Fixture sign-in</p>');
  }
  if (url.pathname==='/refresh-fixture.js') {
    res.setHeader('Content-Type','text/javascript');
    return res.end('fetch("/fixture-session")');
  }
  if (url.pathname==='/fixture-session') { auth=true; return res.end('ok'); }
  if (gatewayDown) return res.writeHead(503).end();
  if (deny) return res.writeHead(403).end();
  if (!auth) return res.writeHead(200,{'Content-Type':'text/plain'}).end('invalid token');
  if (path==='api/access') {
    if(req.method!=='GET'||req.headers['x-meals-client']!=='mobile') return res.writeHead(403).end();
    return res.writeHead(200,{'Content-Type':'application/json'}).end('{"ready":true}');
  }
  if (path === 'api/day' || path === 'api/revision') {
    if (fail) return res.writeHead(503).end();
    if (req.headers['x-meals-client'] !== 'mobile') return res.writeHead(403).end();
    const data = { today, updatedAt: Date.now(), revision };
    res.setHeader('Content-Type', 'application/json');
    if (path === 'api/revision') return res.end(JSON.stringify(data));
    if (revision === 0) return res.end(JSON.stringify({...data, view:null}));
    const input = { today, day:url.searchParams.get('day') || today, document, mode:'view' };
    if (req.method === 'POST') {
      if (req.headers.origin !== origin || req.headers['content-type'] !== 'application/json') {
        return res.writeHead(403).end();
      }
      let body = '';
      req.setEncoding('utf8');
      for await (const chunk of req) body += chunk;
      const payload = JSON.parse(body);
      if (payload.revision !== revision) return res.writeHead(409).end();
      Object.assign(input, { day:payload.day, action:payload.action, mode:'action' });
    }
    const output = JSON.parse(execFileSync(engine, { input: JSON.stringify(input) }));
    if (output.error) return res.writeHead(422).end(JSON.stringify({ error:output.error }));
    if (output.document) {
      document = output.document;
      data.revision = ++revision;
      writes.push(input.action.type);
    }
    return res.end(JSON.stringify({...data, view:output.view}));
  }
  const name = path || 'index.html';
  if (!/^[\w-]+\.(css|js|html|webmanifest|png)$/.test(name)) return res.writeHead(404).end();
  const types = {js:'text/javascript', css:'text/css', html:'text/html', webmanifest:'application/manifest+json', png:'image/png'};
  res.setHeader('Content-Type', types[name.split('.').at(-1)]);
  try { res.end(readFileSync(join(root,name))); } catch { res.writeHead(404).end(); }
});

await new Promise(ok => server.listen(0, '127.0.0.1', ok));
origin = 'http://127.0.0.1:' + server.address().port;
const profile = mkdtempSync(join(tmpdir(), 'meals-mobile-'));
const chrome = spawn(browser, [
  '--headless=new', '--disable-background-networking', '--no-first-run', '--disable-gpu',
  '--disable-extensions', '--disable-sync', '--remote-debugging-pipe', '--user-data-dir=' + profile, 'about:blank'
], {stdio:['ignore','ignore','ignore','pipe','pipe']});

// A private pipe avoids a debugging listener and never attaches to the user's browser.
let incoming = '', serial = 0, sessionId;
const callbacks = new Map(), errors = [];
chrome.stdio[4].setEncoding('utf8').on('data', chunk => {
  incoming += chunk;
  while (incoming.includes('\0')) {
    const split = incoming.indexOf('\0');
    const response = JSON.parse(incoming.slice(0,split));
    incoming = incoming.slice(split+1);
    if (response.id) callbacks.get(response.id)?.(response);
    if (response.method === 'Runtime.exceptionThrown') errors.push(response.params.exceptionDetails.text);
  }
});
chrome.once('exit', () => {
  for (const callback of callbacks.values()) callback({error:{message:'Browser exited early'}});
});

function cdp(method, params={}) {
  return new Promise((resolve,reject) => {
    const id = ++serial;
    callbacks.set(id, reply => {
      callbacks.delete(id);
      if (reply.error) reject(Error(reply.error.message));
      else resolve(reply.result);
    });
    chrome.stdio[3].write(JSON.stringify({id,sessionId,method,params})+'\0');
  });
}
async function js(expression) {
  const response = await cdp('Runtime.evaluate',{expression,returnByValue:true,awaitPromise:true});
  if (response.exceptionDetails) throw Error(response.exceptionDetails.exception.description);
  return response.result.value;
}
async function until(predicate, tries=120) {
  for (let i = 0; i < tries; i++) {
    if (await js(predicate)) return;
    await wait(50);
  }
  throw new Error('Timed out waiting for ' + predicate+' · '+await js('document.body.innerText.slice(0,135)')+' '+JSON.stringify(errors));
}
async function viewport(width, dark=false) {
  await cdp('Emulation.setDeviceMetricsOverride', {width,height:840,deviceScaleFactor:1,mobile:true});
  await cdp('Emulation.setEmulatedMedia', {features:[{name:'prefers-color-scheme',value:dark?'dark':'light'}]});
  await wait(100);
}
async function click(selector) {
  const query = 'document.querySelector(' + JSON.stringify(selector) + ')';
  await until(query+' && !'+query+'.disabled');
  await js(query+'.click()');
  await until('!document.body.classList.contains("busy")');
}
const act = (name,attr='') => click('[data-act="'+name+'"]'+attr);
const submit = () => click('dialog button[type=submit]');
const modal = () => js('document.querySelector("dialog").innerText');
async function layout(label) {
  const [width, body, content, dialog, issue] = await js(
    '[innerWidth, document.documentElement.scrollWidth, document.querySelector("dialog").scrollWidth, document.querySelector("dialog").clientWidth, document.querySelector("#issue")?.textContent]'
  );
  assert.equal(width,body,label+' page overflow');
  assert.equal(content,dialog,label+' dialog overflow');
  assert(!issue,issue);
}

const timer = setTimeout(() => chrome.kill(), 65000);
try {
  const target = await cdp('Target.createTarget',{url:'about:blank'});
  sessionId = (await cdp('Target.attachToTarget',{...target,flatten:true})).sessionId;
  await cdp('Page.enable');
  await cdp('Runtime.enable');
  await viewport(390);
  await cdp('Page.navigate',{url:origin+'/app/meals/'});
  await until('document.querySelector("#status")?.dataset.state === "empty"');
  assert.match(await js('document.body.innerText'),/首次同步/);
  assert.equal(await js('document.querySelector("link[rel=manifest]").crossOrigin'),'use-credentials');
  revision++;
  await act('reload');
  await until('!!document.querySelector("#first")');
  assert.match(await js('document.body.innerText'),/全麦吐司/);
  for (const width of [320,390,580,768,1024]) {
    for (const dark of [false,true]) {
      await viewport(width,dark);
      await layout('plan '+width+' dark='+dark);
    }
  }
  await viewport(390);
  await act('day','[data-day="2026-05-12"]');
  assert.match(await js('document.querySelector(".workout").innerText'),/全身力量/);
  await act('day','[data-day="2026-05-13"]');
  await act('workout');
  assert.match(await modal(),/轻松跑/);
  await act('weather');
  await click('[name=rain]');
  await submit();
  await act('workout');
  assert.match(await modal(),/室内替代/);
  await act('weather');
  await act('autoWeather');
  await act('location');
  await act('setPlace','[data-loc=out]');
  assert.equal(await js('document.querySelectorAll(".meal .chip").length'),2);
  await act('day','[data-day="2026-05-11"]');
  await act('shake');
  await act('shake');
  await act('swaps');
  await layout('swaps');
  await act('swap');
  await act('restore');
  const toast = () => document.pantry.items.find(item => item.name==='全麦吐司').grams;
  assert.equal(toast(),400);
  await act('confirm');
  assert.equal(toast(),300);
  await act('confirm');
  assert.match(await js('document.querySelector("#snack").innerText'),/库存优先/);
  await act('snack');
  await act('undoSnack');
  await act('undo');
  assert.equal(toast(),400);
  await act('coffee');
  await layout('coffee');
  await click('input[value=americano]');
  await submit();
  await act('profile');
  await layout('profile');
  await submit();
  await act('tab','[data-tab=calendar]');
  await layout('calendar');
  await act('sick');
  await act('away');
  await act('range');
  await layout('range');
  await submit();
  await act('tab','[data-tab=basket]');
  await viewport(390,true);
  const colors = await js("['.wordmark','#status'].map(s => getComputedStyle(document.querySelector(s)).color)");
  assert.deepEqual(colors,['rgb(242, 241, 246)','rgb(194, 196, 211)']);
  await layout('basket');
  await viewport(390,false);
  await act('item');
  await act('topup');
  await layout('topup');
  await js('document.querySelector("[name=grams]").value="100"');
  await submit();
  assert.equal(toast(),500);
  await act('add');
  await js('let input=document.querySelector("[name=name]");input.value="酸奶";input.dispatchEvent(new Event("input",{bubbles:true}))');
  assert.match(await modal(),/无糖酸奶/);
  await act('pick');
  await js('document.querySelector("[name=grams]").value="300"');
  fail=true;
  await submit();
  assert.equal(await js('document.querySelector("[name=grams]").value'),'300');
  fail=false;
  await submit();
  revision++;
  await act('item');
  await act('defer');
  assert.match(await modal(),/这次操作没有保存/);
  await act('close');
  // Once a worker controls the page, even a plain gateway error on a fresh
  // navigation should provide a usable recovery path.
  await until('!!navigator.serviceWorker?.controller');
  const cold = async suffix => {
    await cdp('Page.navigate',{url:origin+'/app/meals/'+suffix});
    await until('!!document.getElementById("recovery-title") && !document.getElementById("status")');
    assert.doesNotMatch(await js('document.body.innerText'),/invalid token/i);
  };
  const restored = () => until('document.querySelector("#status")?.dataset.state==="ok" && !document.querySelector("#nas-login")');
  const attempt = async name => {
    await until('!!document.querySelector("#'+name+'")');
    await js('document.querySelector("#'+name+'").click()');
  };
  const before = writes.length;
  auth=false;
  await act('status');
  await act('reload');
  await until('!!document.querySelector("#nas-login iframe")');
  assert.equal(await js('!!document.querySelector("#first")'),false);
  await attempt('sign-in');
  assert.equal(await js('document.querySelector("#nas-login").open'),true);
  assert.equal(await js('document.querySelector("iframe").src'),origin+'/');
  auth=true;
  await attempt('check-login');
  await restored();
  console.log('PASS interactive re-login in the same window');
  auth=false; autoLogin=true;
  await act('status');
  await act('reload');
  await restored();
  const beforeCold=homes;
  auth=false;
  await cold('?launch');
  await restored();
  assert.equal(homes,beforeCold+1);
  const postStart = posts;
  await act('tab','[data-tab=plan]');
  await until('document.querySelector("[data-act=confirm]") != null');
  auth=false;
  await act('confirm');
  await restored();
  assert.equal(posts,postStart+1);
  assert.equal(writes.length,before);
  assert.match(await js('document.querySelector("#notice").textContent'),/核对/);
  console.log('PASS automatic warm and cold renewal without replaying a write');
  const beforeDenied=homes;
  auth=false; autoLogin=false; deny=true;
  await cold('index.html');
  await until('document.body.innerText.includes("没有访问权限")');
  assert.equal(homes,beforeDenied);
  assert.equal(await js('document.querySelector("iframe")'),null);
  deny=false; auth=true;
  await attempt('recheck');
  await restored();
  auth=false;
  await cold('');
  await until('document.querySelector("#recovery-title")?.textContent.includes("登录")',240);
  assert.equal(await js('document.querySelector("iframe")'),null);
  assert.equal(homes,beforeDenied+1);
  for (const w of [320,390,820]) {
    await viewport(w,w===820);
    assert.equal(await js('document.documentElement.scrollWidth'),w);
  }
  auth=true;
  await attempt('recheck');
  await restored();
  gatewayDown=true;
  await cold('');
  assert.match(await js('document.body.innerText'),/暂时连不上 NAS/);
  gatewayDown=false;
  await attempt('recheck');
  await restored();
  assert.deepEqual(await js('caches.keys()'),[]);
  console.log('PASS expired, denied and offline recovery boundaries, no response caches');
  assert.deepEqual(writes,['weather','weather','location','ruofan','ruofan','swap','restore','confirm','confirm','snack','undoSnack','undo','coffee','profile','sick','away','away','saveItem','saveItem']);
  assert.deepEqual(errors,[]);
  console.log('PASS · 5 widths × 2 colors · '+writes.length+' planner actions · offline, conflict & session expiry');
} finally {
  clearTimeout(timer);
  server.close();
  if (chrome.exitCode===null && chrome.signalCode===null) {
    const ended = once(chrome,'exit');
    chrome.kill();
    await ended;
  }
  rmSync(profile,{recursive:true,force:true,maxRetries:5,retryDelay:120});
}
