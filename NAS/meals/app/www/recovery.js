'use strict';

const recoveryStyles = `
.recovery{margin:clamp(25px,9vh,104px) auto;max-width:440px;text-align:center;display:grid;gap:18px;padding:32px 20px;justify-items:center;background:var(--card);border-radius:26px;box-shadow:0 8px 40px #2d31420a}
.recovery h1{font-weight:700;font-size:1.35rem;line-height:1.4;margin:0 0 7px}
.recovery p{margin:0;line-height:1.58;color:var(--muted);font-size:.94rem}
.recovery .write-warning{color:var(--bold)}
.recovery details{width:100%;padding-top:12px;border-top:1px solid var(--line);font-size:.87rem}
.recovery summary{cursor:pointer;color:var(--muted);line-height:2}
.recovery details p{margin:10px 0;font-size:.86rem;overflow-wrap:anywhere}
.recovery details a,.recovery details button,#nas-login button{color:var(--bold);font-size:.9rem;background:transparent;padding:8px;text-decoration:none}
.recovery .address{user-select:all;-webkit-user-select:all}
.recovery .row{display:flex;justify-content:center;gap:10px;flex-wrap:wrap}
#nas-login{position:fixed;inset:0;width:100%;max-width:100%;height:100%;height:100dvh;max-height:100%;padding:env(safe-area-inset-top) 0 env(safe-area-inset-bottom);border:none;margin:0;background:var(--card);color:var(--ink);border-radius:0;box-shadow:none}
#nas-login[open]{display:flex;flex-direction:column}
#nas-login:not([open]){display:none}
#nas-login header{display:flex;align-items:center;justify-content:space-between;gap:8px;padding:6px 8px;line-height:1.4}
#nas-login button{min-height:42px;flex:none}
#nas-login strong{font-size:.84rem;overflow-wrap:anywhere}
#nas-login p{font-size:.82rem;padding:0 12px 10px}
#nas-login .login-page{flex:1;min-height:0}
#nas-login iframe{width:100%;height:100%;display:block;background:white;border:0}
`;
// This function is also embedded in the worker's cold-start HTML. Keep it
// self-contained: only public UI and fixed, same-origin routes belong here.
function recoverSession(root, reason, onReady, writing = false) {
  const base = '/app/meals/';
  // Back off after a successful access check followed by another immediate
  // login failure. The only stored value is a timestamp scoped to this tab.
  let recent = false;
  try { recent = Date.now() - Number(sessionStorage.getItem('meals.lastReconnect')) < 15000; } catch {}
  const standalone = matchMedia('(display-mode: standalone)').matches || navigator.standalone;
  root.innerHTML = `<section class="welcome card recovery" aria-labelledby="recovery-title">
    <svg width="62" height="62" viewBox="0 0 64 64" aria-hidden="true">
      <rect width="64" height="64" rx="15" fill="#2d3142"/>
      <g fill="none" stroke="#f2f1f6" stroke-linecap="round" stroke-linejoin="round">
        <circle stroke-width="3.6" cx="37" cy="32" r="14.6"/>
        <path stroke-width="2.4" d="M11 19v7q0 4 4 4t4-4v-7m-4 0v26"/>
        <path stroke="#ef8354" stroke-width="3.5" d="m31 32 4 4 8-9"/>
      </g>
    </svg>
    <div role="status" aria-live="polite"><h1 id="recovery-title"></h1><p class="detail"></p></div>
    <p class="write-warning" hidden>刚才的修改尚未确认。恢复后请核对记录，避免重复操作。</p>
    <div class="row center">
      <button type="button" class="btn primary" id="sign-in">登录飞牛</button>
      <button type="button" class="btn quiet" id="recheck">重新检查</button>
    </div>
    <details><summary>仍然打不开？</summary>
      <p class="guide"></p>
      <a href="/" target="_blank" rel="noopener noreferrer">打开飞牛首页</a>
      <button type="button" id="copy-plan">复制餐单链接</button>
      <p class="address" hidden></p>
    </details>
    <dialog id="nas-login" aria-label="飞牛登录">
      <header><button type="button" id="exit-login">返回</button><strong></strong>
        <button type="button" id="check-login">检查登录</button></header>
      <p role="status">请在飞牛页面完成登录，验证通过后会自动返回餐单。</p>
      <div class="login-page"></div>
    </dialog>
  </section>`;
  const get = s => root.querySelector(s);
  const title = get('h1'), detail = get('.detail'), sign = get('#sign-in');
  const modal = get('#nas-login'), frameArea = get('.login-page');
  const host = get('header strong'), note = get('dialog p');
  host.textContent = location.host;
  get('.write-warning').hidden = !writing;
  get('.guide').textContent = standalone
    ? '主屏幕与浏览器分别保存登录状态。若上方登录页无法使用，可复制餐单链接，在已登录飞牛的浏览器打开。'
    : '请用同一浏览器登录飞牛首页，确认使用获准的账号，再回来点「重新检查」。';
  get('#copy-plan').onclick = async event => {
    const address = location.origin + base;
    try {
      await navigator.clipboard.writeText(address);
      event.target.textContent = '已复制';
    } catch {
      get('.address').textContent = address;
      get('.address').hidden = false;
    }
  };

  let frame, timer, probe, finished = false, automatic = false, deadline = 0;
  function stop() {
    clearTimeout(timer);
    probe?.abort();
    probe = null;
  }
  function removeFrame() {
    frame?.remove();
    frame = null;
  }
  function render(state) {
    const offline = state === 'offline', denied = state === 'denied';
    title.textContent = offline ? '暂时连不上 NAS' : denied ? '当前账号没有访问权限' :
      state === 'checking' ? '正在恢复连接…' : '请先登录飞牛';
    detail.textContent = offline ? '请检查网络和 NAS 状态，然后重试。' :
      denied ? '请切换到安装餐单服务时指定的飞牛账号。' :
      state === 'checking' ? '正在确认这台设备的飞牛登录状态。' :
      '在当前窗口完成登录后，餐单会自动打开。';
    sign.hidden = offline;
    sign.textContent = denied ? '切换账号' : state === 'checking' ? '手动登录' : '登录飞牛';
    get('#recheck').hidden = state === 'checking';
    get('#recheck').textContent = offline ? '重试' : '重新检查';
  }
  function loadHome() {
    if (frame || window !== window.top) return;
    // Only the official desktop runs inside the frame. Don't read its DOM,
    // cookies, storage or messages. Confirm access with our own endpoint.
    frame = document.createElement('iframe');
    frame.title = '飞牛 NAS';
    frame.referrerPolicy = 'no-referrer';
    frame.src = '/';
    frameArea.append(frame);
  }
  function schedule(ms) {
    clearTimeout(timer);
    if (!finished && !document.hidden) timer = setTimeout(check, ms);
  }
  async function check() {
    if (finished || probe || document.hidden) return;
    clearTimeout(timer);
    const controller = new AbortController();
    probe = controller;
    const timeout = setTimeout(() => controller.abort(), 5000);
    let state = 'offline';
    try {
      const r = await fetch(base + 'api/access', {
        credentials:'same-origin', mode:'same-origin', redirect:'manual', cache:'no-store',
        headers:{'X-Meals-Client':'mobile', Accept:'application/json'}, signal:controller.signal
      });
      if (r.status === 403) state = 'denied';
      else if (r.status === 401 || r.type === 'opaqueredirect') state = 'login';
      else if (r.status === 200) {
        if (r.headers.get('content-type')?.includes('application/json')) {
          if ((await r.json())?.ready === true) state = 'ok';
        } else state = 'login';
      }
    } catch { /* Timeout, offline, malformed response: never assume success. */ }
    finally { clearTimeout(timeout); }
    if (finished || controller !== probe) return;
    probe = null;
    if (state === 'ok') {
      finished = true;
      stop();
      modal.close();
      removeFrame();
      document.removeEventListener('visibilitychange', resume);
      window.removeEventListener('online', resume);
      window.removeEventListener('pageshow', resume);
      try { sessionStorage.setItem('meals.lastReconnect', String(Date.now())); } catch {}
      onReady();
      return;
    }
    if (modal.open) {
      note.textContent = state === 'denied' ? '此账号无权访问餐单，请在飞牛内切换账号。' :
        state === 'offline' ? '暂时无法验证。请检查网络，再点「检查登录」。' :
        '请在飞牛页面完成登录，验证通过后会自动返回餐单。';
      if (Date.now() < deadline) schedule(2400);
      else note.textContent = '自动检查已暂停。登录完成后请点「检查登录」。';
      return;
    }
    if (automatic && state === 'login' && Date.now() < deadline) {
      schedule(1400);
      return;
    }
    automatic = false;
    removeFrame();
    render(state);
  }
  function resume() {
    if (!document.hidden && (!recent || modal.open)) check();
  }
  function exitLogin() {
    if (finished) return;
    stop();
    removeFrame();
    modal.close();
    check();
  }
  get('#exit-login').onclick = exitLogin;
  modal.oncancel = event => { event.preventDefault(); exitLogin(); };
  get('#check-login').onclick = () => { deadline = Date.now() + 120000; check(); };
  get('#recheck').onclick = check;
  sign.onclick = () => {
    if (window !== window.top) { location.assign('/'); return; }
    automatic = false;
    recent = false;
    deadline = Date.now() + 120000;
    modal.showModal();
    loadHome();
    schedule(650);
  };
  document.addEventListener('visibilitychange', resume);
  window.addEventListener('online', resume);
  window.addEventListener('pageshow', resume);
  automatic = !recent && reason === 'login' && window === window.top;
  render(automatic ? 'checking' : reason);
  if (automatic) {
    deadline = Date.now() + 7000;
    loadHome();
    schedule(750);
  }
}
