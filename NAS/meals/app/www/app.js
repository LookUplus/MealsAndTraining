'use strict';

(() => {
const base = '/app/meals/';
let recovering = false;
let workerState = '正在准备';
const qs = selector => document.querySelector(selector);
const app = qs('#app'), statusButton = qs('#status'), tabs = qs('#tabs');
const sheet = qs('#sheet'), notice = qs('#notice');
const escape = value => String(value ?? '').replace(/[&<>"']/g, c => ({
  '&':'&amp;', '<':'&lt;', '>':'&gt;', '"':'&quot;', "'":'&#39;'
})[c]);
const number = value => Number.isFinite(value) ? String(value) : '—';
const symbols = {
  home: 'M3 10 12 3l9 7v10H15v-7H9v7H3z',
  plan: 'M5 3v5q0 3 3 3t3-3V3M8 3v18m10 0V3q-5 4-3 10h3',
  calendar: 'M7 3v4M17 3v4M3 10h18M4 5h16q1 0 1 2v12q0 2-2 2H5q-2 0-2-2V7q0-2 1-2ZM8 14h2m4 0h2m-8 3h2',
  basket: 'M2 10h20l-3 10H5zM6 10l4-7m8 7-4-7m-5 11 .3 2.5m5.7-2.5-.3 2.5',
  sync: 'M7 18H6A4.5 4.5 0 0 1 6 9a6.5 6.5 0 0 1 12.7 1 4 4 0 0 1-.5 8h-1M9 15l2.3 2.5L16 12',
  offline: 'M7 18H6a4.5 4.5 0 0 1 0-9 6.5 6.5 0 0 1 12.7 1 4 4 0 0 1-.5 8h-1M12 11v4m0 3h.01',
  refresh: 'M20.5 11a8.5 8.5 0 1 0-2 6M21 4v7h-7',
  up: 'M6 15l6-6 6 6', down:'M6 9l6 6 6-6', prev:'M15 5l-7 7 7 7', next:'M9 5l7 7-7 7',
  close:'M6 6l12 12M18 6 6 18', plus:'M12 5v14M5 12h14', minus:'M5 12h14',
  check:'M4 12l5 5L20 6', out:'M4 10V6h15v4M3 10l2-6h14l2 6a3 3 0 0 1-6 0 3 3 0 0 1-6 0 3 3 0 0 1-6 0M5 14v6h14v-6',
  goal:'M21 12a9 9 0 1 1-9-9M17 12a5 5 0 1 1-5-5m0 5 8-8m-4 0h4v4',
  undo:'M4 10h10a5 5 0 0 1 0 10H9M9 5l-5 5 5 5',
  swap:'M4 8h16l-4-4M20 16H4l4 4',
  moon:'M20 16A9 9 0 0 1 8 4a9 9 0 1 0 12 12Zm-3-13v6m-3-3h6',
  sun:'M12 2v3m0 14v3M2 12h3m14 0h3M5 5l2 2m10 10 2 2M5 19l2-2M17 7l2-2M17 12a5 5 0 1 1-10 0 5 5 0 1 1 10 0Z',
  sunset:'M2 17h20M5 21h14M6 17a6 6 0 0 1 12 0M12 3v4M3 8l2 2M21 8l-2 2',
  coffee:'M3 8h14v5Q17 19 10 19T3 13zM17 9h2a3 3 0 0 1 0 6h-2M6 3v2m4-2v2m4-2v2M3 21h15',
  bag:'M10 3h4q2 0 2 2v2H8V5q0-2 2-2M5 7h14q2 0 2 2v9q0 2-2 2H5q-2 0-2-2V9q0-2 2-2ZM8 11v5m8-5v5',
  heart:'M12 21C-6 8 6-2 12 7 18-2 30 8 12 21ZM9 12h6m-3-3v6',
  rain:'M5 14a4 4 0 0 1 .5-8 6 6 0 0 1 11 1A4 4 0 0 1 19 14M8 15l-2 4m7-4-3 6m8-6-2 4',
  search:'M17 10.5a6.5 6.5 0 1 1-13 0 6.5 6.5 0 1 1 13 0Zm-2 5 6 6',
  arrow:'M6 18 18 6M6 6h12v12', info:'M21 12a9 9 0 1 1-18 0 9 9 0 1 1 18 0ZM12 11v5m0-9h.1',
  edit:'M4 15 16 3l5 5L9 20l-6 1Zm10-10 5 5',
};
const icon = (name, size=20) => `<svg aria-hidden="true" width="${size}" height="${size}" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><path d="${symbols[name]}"/></svg>`;
const tile = name => `<span class="tile">${icon(name)}</span>`;
const pressed = on => `aria-pressed="${!!on}"`;
const disabled = on => on ? ' disabled' : '';
const para = (str, cls='muted') => str ? `<p class="${cls}">${escape(str)}</p>` : '';
const badge = str => `<span class="badge">${escape(str)}</span>`;
const slotName = slot => slot === 'first' ? '第一餐' : '第二餐';
const coffeeName = {americano:'无糖美式', latte:'无糖拿铁', skip:'不喝咖啡'};
const dateOK = s => /^\d{4}-\d\d-\d\d$/.test(s);
const plusDay = (s,d) => new Date(Date.parse(s+'T12:00:00Z') + d*86400000).toISOString().slice(0,10);
const weekName = s => '日一二三四五六'[new Date(s+'T12:00:00Z').getUTCDay()];
const dateText = (s, year=false) => `${year?s.slice(0,4)+'年':''}${+s.slice(5,7)}月${+s.slice(8)}日`;
const clock = ms => new Date(ms).toLocaleTimeString('zh-CN',{hour:'2-digit',minute:'2-digit',hourCycle:'h23'});
const tabNames = {plan:'计划',calendar:'安排',basket:'食材'};
let view = null, rev = -1, savedAt, checkedAt, currentTab='plan';
let loadedAt=0;
let sync = 'loading', pending = false, editing = false, msgTimer, previousFocus;
let wakePending=false, waitingRefresh=false, basketFilter='', formContext;
const isToday = () => view.day===view.today;
const canEdit = () => view.day>=view.today;
const mealAt = slot => view.meals.find(meal=>meal.slot===slot);

function showStatus(state) {
  sync = state;
  const label = ({loading:'连接中',syncing:'同步中',saving:'保存中',ok:'已同步',offline:'连接中断',auth:'请登录',empty:'已连接'})[state];
  statusButton.dataset.state=state;
  const name = ['loading','saving','syncing'].includes(state)?'refresh':(['offline','auth'].includes(state)?'offline':'sync');
  statusButton.innerHTML = icon(name,17)+label;
  statusButton.setAttribute('aria-label',label+'，打开同步与设置');
}

function toast(text) {
  clearTimeout(msgTimer);
  notice.textContent=text;
  msgTimer=setTimeout(()=>{notice.textContent='';},3500);
}

function drawTabs() {
  tabs.hidden = !view;
  tabs.innerHTML = !view?'':Object.entries(tabNames).map(([id,name])=>
    `<button type="button" data-act="tab" data-tab="${id}" ${currentTab===id?'aria-current="page"':''}>${icon(id,22)}${name}</button>`
  ).join('');
}

function welcome() {
  const login = sync==='auth', empty = sync==='empty';
  const title = login?'请先登录飞牛':empty?'等待 Mac 首次同步':'暂时连不上 NAS';
  const detail = login?'请在同一浏览器登录有权访问餐单的飞牛账号，再回来重试。':
    empty?'在 Mac 的 Meals & Training 中打开「NAS 同步」，将现有计划同步到这台 NAS。完成后，手机可以独立使用。':
    '请检查网络与飞牛远程访问状态，再刷新计划。';
  return `<section class="welcome card"><img alt="" width="58" height="58" src="${base}icon-192.png">
    <h1>${title}</h1><p>${detail}</p>
    <div class="row center">${login?'<a class="btn primary" href="/" target="_blank" rel="noopener noreferrer">飞牛首页</a>':''}
    <button type="button" data-act="reload" class="btn ${login?'quiet':'primary'}">${icon('refresh',17)}${empty?'刷新计划':'重试'}</button></div></section>`;
}

function dateRibbon() {
  const {week,day,today}=view;
  const showYear=day.slice(0,4)!==today.slice(0,4);
  return `<div class="date-row row between">
    <h1><button class="date-heading" type="button" data-act="date">
      ${dateText(day,showYear)}<small>周${weekName(day)}</small>${icon('down',15)}</button></h1>
    <div class="row week-ctrl">
      <button class="icon" type="button" data-act="day" data-day="${plusDay(day,-7)}" aria-label="上一周">${icon('prev',17)}</button>
      <button class="today" type="button" data-act="day" data-day="${today}">今天</button>
      <button class="icon" type="button" data-act="day" data-day="${plusDay(day,7)}" aria-label="下一周">${icon('next',17)}</button>
    </div></div>
    <div class="ribbon" role="group" aria-label="本周日期">${week.map(d=>`<button type="button" data-act="day" data-day="${d.day}"
      class="${d.day===today?'is-today':''}" ${d.day===day?'aria-current="date"':''}
      aria-label="${dateText(d.day)}，${escape(d.workout)}，已记录 ${d.confirmed} 餐">
      <span>${weekName(d.day)}</span><strong>${+d.day.slice(8)}</strong>
      <span class="marks" aria-hidden="true">${d.sick?icon('heart',12):d.away?icon('bag',12):`<i class="${d.confirmed>0?'done':''}"></i><i class="${d.confirmed>1?'done':''}"></i>`}</span>
      </button>`).join('')}</div>`;
}


function workoutArt(kind) {
  const route = '<path d="M4 77q48 5 71-19T149 34m-132 51q40 3 63-22t69-20m-117 49q29-2 54-24t63-16" fill="none" stroke="#fce6dd" stroke-width="1.3" opacity=".18"/>';
  const rest = '<path d="M84 19a33 33 0 1 0 31 39A28 28 0 0 1 84 19Z" fill="#ffab80"/><path d="M106 16v20m-10-10h20M123 37v9m-4.5-4.5h9M45 23v12m-6-6h12" stroke="#fce6dd" stroke-width="3"/>';
  const run = '<circle cx="91" cy="45" r="31" fill="#ef8354"/><g fill="none" stroke="#2d3142" stroke-width="9"><path d="m45 56 18 8 19-14 19 15 3 19M65 42l15-12 19 2 8 13 17-9" /><path d="m92 33-10 17" stroke-width="13"/></g><circle cx="103" cy="17" r="7.5" fill="#fce6dd"/><g fill="none" stroke="#fce6dd" stroke-width="6.2"><path d="m45 55 18 8 19-14 19 15 3 19M65 41l15-12 19 2 8 13 17-9"/><path d="M92 32 82 49" stroke-width="10"/></g><path d="M45 80h27m-43-34h18m-3-8h13" stroke="#ef8354" stroke-width="2"/>';
  const weights = '<circle cx="89" cy="49" r="31" fill="#ef8354"/><g stroke="#2d3142" stroke-width="3" fill="#fce6dd" transform="rotate(-29 89 49)"><rect x="40" y="43" width="98" height="12" rx="4"/><rect x="48" y="33" width="11" height="32" rx="4"/><rect x="119" y="33" width="11" height="32" rx="4"/><rect x="58" y="26" width="14" height="46" rx="5"/><rect x="106" y="26" width="14" height="46" rx="5"/></g><path d="m48 27-8-7m16 3-3-10m66 58 6 9m2-15 10 6" stroke="#ef8354" stroke-width="2.5"/>';
  const draw = ['run','walk','hiit'].includes(kind)?run:['rest','away'].includes(kind)?rest:weights;
  return `<svg class="art" viewBox="0 0 148 98" aria-hidden="true" stroke-linecap="round" stroke-linejoin="round">${route}${draw}</svg>`;
}

function workoutCard() {
  const w = view.workout;
  const time = view.sick?'暂停训练':view.away?'出门在外':w.kind==='rest'?'训练安排':'19:00–20:00';
  return `<button type="button" data-act="workout" class="workout card">
    ${workoutArt(w.kind)}
    <span class="workout-copy"><span class="overline">${time} ${icon('next',13)}</span>
    <strong>${escape(w.title)}</strong>
    <span class="workout-meta">${[w.minutes && w.minutes+' 分钟',w.indoor?'室内替代':w.url?'Apple Fitness+':w.canSwitch?'户外':null].filter(Boolean).map(escape).join(' · ')}</span></span>
  </button>`;
}

function coffeeCard() {
  const c=view.coffee;
  const milk=c.choice==='latte' ? ` · ${number(c.milk)} 克奶` : '';
  return `<button type="button" data-act="coffee" class="card line-item">${tile('coffee')}
    <span class="fill">咖啡</span><span class="value">${coffeeName[c.choice]||'还没选'}${milk}</span>
    ${icon('next',15)}</button>`;
}

function mealCard(m) {
  const first=m.slot==='first', home=m.location==='home';
  const canChange=!m.confirmed && canEdit();
  const location = `${icon(home?'home':'out',15)}${home?'在家':'外食'}`;
  const hasStock=m.foods.some(f=>f.stock);
  return `<article class="meal card ${m.confirmed?'recorded':''}" id="${m.slot}">
    <div class="row between">
      <div class="row meal-meta">${icon(first?'sun':'sunset',18)}<b>${slotName(m.slot)}</b>
      ${home?`<span>${first?'12:00–13:00':'17:00 左右'}</span>`:''}</div>
      ${canChange?`<button type="button" class="chip" data-act="location" data-slot="${m.slot}">${location}${icon('down',13)}</button>`:`<span class="chip">${location}</span>`}
    </div>
    <h3>${escape(m.title)}</h3>
    ${Number.isFinite(m.calories)?`<p class="measure">约 ${number(m.calories)} 大卡 <span>·</span> 蛋白质 ${number(m.protein)} 克</p>`:''}
    <ul class="foods">${m.foods.map((food,i)=>{
      const swaps=food.alternatives?.length && isToday() && !m.confirmed;
      const milk=food.milk>0?`<small>${food.grams>food.milk?`随餐 ${food.grams-food.milk} 克 · `:''}拿铁用 ${food.milk} 克</small>`:'';
      const row=`<span class="food-name">${escape(food.name)}${food.stock?badge('库存'):''}</span>
        <span class="amount">${escape(food.amount)}${milk}</span>`;
      return swaps?`<li><button type="button" class="foodrow" data-act="swaps" data-slot="${m.slot}" data-i="${i}">${row}<span class="swap-icon">${icon('swap',16)}<span class="sr">更换食材</span></span></button></li>`:
        `<li><div class="foodrow">${row}</div></li>`;
    }).join('')}</ul>
    ${m.ruofan&&view.shake?`<details class="shake"><summary>若饭 · ${escape(view.shake.variant)}</summary>${para(view.shake.preparation)}${para(view.shake.nutrition)}</details>`:''}
    ${first && home && canChange || m.customized && canChange?`<div class="meal-options">
       ${first&&home?`<button type="button" class="toggle" data-act="shake" ${pressed(m.ruofan)}>若饭代餐<span class="switch"></span></button>`:''}
       ${m.customized?`<button type="button" data-act="restore" data-slot="${m.slot}" class="link">恢复自动排餐</button>`:''}
    </div>`:''}
    ${m.confirmed?`<div class="row between completed"><span class="row">${icon('check',17)}已确认吃完</span>
        ${isToday()?`<button type="button" data-act="undo" data-slot="${m.slot}" class="link">${icon('undo',15)}撤销</button>`:''}</div>`:
      isToday()?`<button type="button" data-act="confirm" data-slot="${m.slot}" class="btn primary wide">${icon('check',18)}确认吃完${hasStock?'并扣减库存':''}</button>`:
      !canEdit()?'<p class="muted centered">这餐未记录</p>':''}
  </article>`;
}

function snackCard() {
  const s=view.snack;
  if (!s) return '';
  const serving = item=>`<h4>${escape(item.title)}</h4>${para(item.portions)}${para(item.nutrition)}${para(item.usage,'accent')}`;
  return `<section id="snack" class="card pane">
    <div class="row">${tile('moon')}<h3 class="fill">晚间加餐</h3>${badge('23:30 · 按需')}</div>
    ${s.recorded?`<div class="row between"><b class="accent">已记录加餐</b>${isToday()?`<button type="button" data-act="undoSnack" class="link">${icon('undo',15)}撤销</button>`:''}</div>
      ${serving(s.recorded)}${para(s.total)}
`:`${para(s.intake,'strong')}${para(s.message)}
      ${s.choices.length&&isToday()?`<div class="pair">${s.choices.map((item,i)=>`<div class="option">
       ${badge(item.stock?'库存优先':i===0?'备选搭配':'合理搭配')}${serving(item)}
       <button type="button" data-act="snack" data-i="${i}" class="btn quiet">${icon('plus',17)}记为已吃</button>
      </div>`).join('')}</div>`:''}`}
  </section>`;
}

function targetText() {
  return view.targets?`每日约 ${number(view.targets.calories)} 大卡 · 蛋白质至少 ${number(view.targets.proteinGrams)} 克`:'当前显示示例份量';
}

function planView() {
  const n=view.meals.filter(m=>m.confirmed).length;
  const note = view.meals.some(m=>m.location==='home')&&view.stockNote;
  return `<div class="intro">${workoutCard()}${coffeeCard()}</div>
    <section class="meals"><div class="section-heading row between"><h2>两餐计划</h2>
      ${(isToday()||!canEdit())?`<div class="progress"><i class="${n>0?'done':''}"></i><i class="${n>1?'done':''}"></i>${n}/2 已确认</div>`:''}</div>
      ${!view.personal&&canEdit()?`<button type="button" class="goal-nudge" data-act="profile">${icon('goal',17)}按饮食目标调整示例份量${icon('next',14)}</button>`:''}
      ${note?`<button type="button" data-act="tab" data-tab="basket" class="subline">${icon('basket',16)}${escape(note)}${icon('next',14)}</button>`:''}
      <div class="pair meal-pair">${view.meals.map(mealCard).join('')}</div>
      ${view.mealEstimate?`<p class="guide estimate">两餐约 ${number(view.mealEstimate.calories)} 大卡 · 蛋白质 ${number(view.mealEstimate.protein)} 克</p>`:''}
      ${!canEdit()&&view.dayTargets?`<p class="guide">当天目标 · ${number(view.dayTargets.calories)} 大卡 · 蛋白质 ${number(view.dayTargets.proteinGrams)} 克</p>`:''}
      <p class="guide">${escape(view.guide)}</p>
    </section>
    ${snackCard()}
    <button type="button" data-act="profile" class="line-item card">${tile('goal')}<span class="fill">饮食目标<small>${targetText()}</small></span>${icon('next',16)}</button>`;
}

function line(act,symbol,title,subtitle,attrs='') {
  return `<button type="button" class="line-item" data-act="${act}" ${attrs}>${tile(symbol)}<span class="fill">${escape(title)}${subtitle?`<small>${escape(subtitle)}</small>`:''}</span>${icon('next',15)}</button>`;
}

function weatherSummary() {
  const w=view.workout;
  if(w.manual) return ['手动', w.temperature!=null?number(w.temperature)+'°C':'', w.rain?'有雨':'无雨'].filter(Boolean).join(' · ');
  return w.forecast || '尚无晚间预报';
}

function scheduleView() {
  const location=m=>`<div class="row between place-row"><b>${slotName(m.slot)}</b>
   ${m.confirmed?'<span class="small">已记录</span>':''}
   <div class="segment compact">${['home','out'].map(x=>`<button type="button" data-act="setPlace" data-slot="${m.slot}" data-loc="${x}" ${pressed(m.location===x)}${disabled(m.confirmed||!canEdit())}>${x==='home'?'在家':'外食'}</button>`).join('')}</div></div>`;
  const w=view.workout;
  return `<div class="pair schedule"><div class="stack">
    <section class="card pane">
      <div class="row between"><h2>当天安排</h2>${canEdit()?'<button type="button" data-act="range" class="link">标记多天</button>':''}</div>
      ${[['away','bag','出门在外','同日未确认的两餐改为外食'],['sick','heart','生病休息','暂停训练，保留餐单']].map(([a,s,t,d])=>`
        <button type="button" class="line-item" data-act="${a}" ${pressed(view[a])}${disabled(!canEdit())}>${tile(s)}<span class="fill">${t}<small>${d}</small></span><span class="switch"></span></button>`).join('')}
      <div class="places">${view.meals.map(location).join('')}</div>
      <p class="muted">${canEdit()?'单独调整用餐地点不影响训练。已记录的餐需先撤销。':'过去的日期仅供回看。'}</p>
      <button type="button" data-act="tab" data-tab="plan" class="btn quiet wide">查看这天的餐单${icon('next',15)}</button>
    </section>
    <section class="card pane">
      <h2>训练安排</h2>
      ${line('workout',w.kind==='rest'?'moon':'calendar',w.title,w.note || w.detail)}
      ${w.canSwitch?line('weather','rain','晚间天气',weatherSummary()):''}
    </section></div>
    <section class="card pane"><h2>本周一览</h2>
     <ul class="week-list">${view.week.map(d=>`<li><button type="button" data-act="day" data-day="${d.day}" ${d.day===view.day?'aria-current="date"':''}>
      <span class="week-date">周${weekName(d.day)}<b>${+d.day.slice(8)}</b></span>
      <span class="fill">${escape(d.workout)}<small>${d.outCount?d.outCount+' 餐外食':'两餐在家'}${d.away&&d.sick?' · 出门在外':''}</small></span>
      ${d.confirmed?badge(d.confirmed+' 餐已记'):''}${icon('next',15)}</button></li>`).join('')}</ul>
    </section></div>`;
}

const normalized = name=>name.trim().normalize('NFKC').toLowerCase().replace(/\s+/g,'');
const matches = (food,q)=>[food.name,...food.aliases].some(name=>normalized(name).includes(q));
const lookup = name=>view.catalog.find(f=>[f.name,...f.aliases].some(n=>normalized(n)===normalized(name)));

function itemList() {
  const q=normalized(basketFilter);
  const items=view.pantry.map((item,i)=>({...item,i})).filter(f=>!q||normalized(f.name).includes(q)||matches(lookup(f.name)||{name:f.name,aliases:[]},q));
  if(!items.length) return `<section class="card empty">${tile('basket')}<h3>${q?'没有匹配的食材':'家里还有什么？'}</h3><p>${q?'试试其他名称。':'添加食材后会优先安排到合适的餐里。库存留空也能正常排餐。'}</p></section>`;
  const categories=[['可排餐',item=>item.eligible],['暂不排餐',item=>!item.eligible&&item.grams!==0],['已用完',item=>item.grams===0]];
  return categories.map(([name,test])=>{
    const group=items.filter(test);
    if(!group.length) return '';
    return `<section class="pantry-group"><h2>${name}<small>${group.length}</small></h2><ul class="card list">
    ${group.map(item=>`<li><button type="button" class="line-item" data-act="item" data-i="${item.i}">
      <span class="fill">${escape(item.name)}${item.deferred?badge(item.deferred):''}
      ${item.grams&& !item.eligible?`<small>${escape(item.note)}</small>`:''}</span>
      <span class="value">${escape(item.amount)}</span>${icon('next',15)}</button></li>`).join('')}</ul></section>`;
  }).join('');
}

function pantryView() {
  const startsTomorrow=view.newStockStartsTomorrow;
  return `<section class="row between basket-head"><h1>家里食材</h1>
    <button class="btn primary" type="button" data-act="add">${icon('plus',18)}添加</button></section>
    <p class="guide">${startsTomorrow?'今天已有记录，新增食材从明天起排。':'库存按确认用量扣减，新增克数会和同类库存相加。'}</p>
    <label class="search">${icon('search',18)}<input aria-label="搜索家里食材" type="search" id="filter" placeholder="搜索家里食材" autocomplete="off" value="${escape(basketFilter)}"></label>
    <div id="items">${itemList()}</div>`;
}

function render() {
  app.innerHTML = !view?welcome():currentTab==='basket'?pantryView():dateRibbon()+(currentTab==='plan'?planView():scheduleView());
  drawTabs();
  app.setAttribute('aria-busy','false');
  app.classList.toggle('compact',currentTab==='basket');
  document.title = (view?tabNames[currentTab]+' · ':'')+'Meals & Training';
}

function closeSheet() {
  sheet.close();
  sheet.replaceChildren();
  editing=false;
  formContext=null;
  if (previousFocus?.isConnected) previousFocus.focus({preventScroll:true});
  previousFocus=null;
}

function showSheet(title, html, context=null) {
  if(!sheet.open) previousFocus=document.activeElement;
  formContext=context;
  editing=!!context;
  sheet.innerHTML=`<div class="sheet-head row between"><h2 id="sheet-title">${escape(title)}</h2><button type="button" class="icon" data-act="close" aria-label="关闭">${icon('close')}</button></div>
    <div class="sheet-body stack">${html}<div id="issue" role="alert"></div></div>`;
  if(!sheet.open) sheet.showModal();
  sheet.scrollTop=0;
  sheet.querySelector('.sheet-head button')?.focus({preventScroll:true});
}

const saveBtn = label=>`<button type="submit" class="btn primary wide">${label}</button>`;
const form = (key,content,submit='保存')=>`<form class="stack" data-form="${key}" autocomplete="off">${content}${saveBtn(submit)}</form>`;
const choices = (name,values,selected) => `<div class="segment">${values.map(([v,t])=>`<label><input type="radio" name="${name}" value="${v}" ${v===selected?'checked':''} required><span>${t}</span></label>`).join('')}</div>`;
const field = (label,name,val,attrs='')=>`<label class="field"><span>${label}</span><input name="${name}" value="${escape(val)}" ${attrs}></label>`;
const dateField = (label,name,day,attrs='')=>field(label,name,day,`type="date" required ${attrs}`);
const checkField = (text,name,on)=>`<label class="check"><input type="checkbox" name="${name}" ${on?'checked':''}>${text}</label>`;

function settingsSheet() {
  const standalone=matchMedia('(display-mode:standalone)').matches || navigator.standalone;
  showSheet('同步与设置',`<section class="panel">
    <h3>飞牛 NAS</h3>
    <p>${sync==='offline'?'连接中断，当前显示上次读取的内容。':sync==='auth'?'需要登录飞牛。':view?'当前记录已从 NAS 读取。':'等待 Mac 从「NAS 同步」发送首次记录。'}</p>
    ${view?`<dl><div><dt>上次检查</dt><dd>${clock(checkedAt)}</dd></div>
      ${savedAt?`<div><dt>上次修改</dt><dd>${new Date(savedAt).toLocaleDateString('zh-CN')} ${clock(savedAt)}</dd></div>`:''}
      <div><dt>数据版本</dt><dd>${rev}</dd></div></dl>`:''}
    <button class="btn quiet wide" type="button" data-act="reload">${icon('refresh',17)}重新同步</button></section>
    ${view?line('profile','goal','饮食目标',targetText()):''}
    <p class="muted">${standalone?'已在桌面独立窗口打开。':'可在浏览器菜单中选择「添加到主屏幕」。'}手机操作直接保存在 NAS，离线时无法提交。Mac 重新联网并打开同步后可获取最新记录。</p>
    <section class="panel"><h3>登录恢复</h3>
    <p>主屏幕启动保护 · <span id="worker-state">${workerState}</span></p>
    <p>连接失效时会在当前窗口尝试恢复。若需要验证，请在此窗口登录飞牛。Safari 与独立主屏幕窗口的登录状态可能不同。</p></section>
    <a class="link" href="/" target="_blank" rel="noopener noreferrer">飞牛首页 ${icon('arrow',16)}</a>`);
}

function workoutSheet() {
  const w=view.workout;
  const lesson=typeof w.url==='string' && w.url.startsWith('https://fitness.apple.com/');
  showSheet('训练安排',`<section class="workout banner">${workoutArt(w.kind)}<span class="workout-copy">
    <span class="overline">${dateText(view.day)}</span><strong>${escape(w.title)}</strong>
    <span class="workout-meta">${w.minutes?escape(w.minutes)+' 分钟':''}</span></span></section>
    ${para(w.note,'accent') || ''}${para(w.detail,'description')}
    ${lesson?`<a class="btn primary wide" href="${escape(w.url)}" target="_blank" rel="noopener noreferrer">查看 Fitness+ 课程${icon('arrow',18)}</a>`:''}
    ${w.canSwitch?line('weather','rain','晚间天气',weatherSummary()):''}
    ${w.forecast?'<a class="muted" href="https://open-meteo.com/" target="_blank" rel="noopener noreferrer">天气数据来自 Open-Meteo ↗</a>':''}
    ${currentTab!=='calendar'?line('tab','calendar','调整当天安排','出门、休息或单独一餐外食','data-tab="calendar"'):''}`);
}


function coffeeSheet() {
  const c=view.coffee;
  if(!canEdit()) return showSheet('咖啡',para(coffeeName[c.choice]||'未记录')+para(c.detail));
  const defaults=c.usual?`${coffeeName[c.usual]}${c.usual==='latte'?' · '+number(c.usualMilk)+' 克奶':''}`:'';
  showSheet(dateText(view.day)+'的咖啡',form('coffee',`
    ${choices('choice',[['americano','无糖美式'],['latte','无糖拿铁'],['skip','不喝']],c.choice)}
    <div id="milk" ${c.choice==='latte'?'':'hidden'}>
     ${field('牛奶（克）','milk',c.milk,'type="number" inputmode="numeric" required min="25" max="600"'+disabled(c.choice!=='latte'))}
     <p class="muted">优先从餐单内的牛奶分出，额外加入的奶单独计入。</p></div>
    ${c.detail?para('当前记录 · '+c.detail):''}
    ${checkField('同时设为每天默认','usual',false)}`)+
    (defaults?`<button type="button" class="link" data-act="usual">使用每日默认 · ${defaults}</button>`:''),{});
}

function weatherSheet() {
  const w=view.workout;
  const explanation='下雨或低于 10°C 时，户外训练会切换为 Apple Fitness+ 室内课程。';
  showSheet('晚间天气',para(weatherSummary(),'strong')+para(explanation)+(!canEdit()?'':form('weather',`
    ${field('手动气温（°C）','temperature',w.manual?w.temperature:'','type="number" step="any" min="-100" max="80" placeholder="可留空"')}
    ${checkField('下雨','rain',w.manual&&w.rain)}`,'应用天气')+
    '<button type="button" class="link" data-act="autoWeather">恢复自动预报</button><p class="muted">自动预报使用 Mac 同步的晚间天气。</p>'),{});
}

function profileSheet() {
  const p=view.profile||{};
  const goal=p.goal||'maintain';
  const num='type="number" inputmode="decimal" required step="any"';
  showSheet('饮食目标',form('profile',`
    ${para(targetText(),'strong')}
    <p class="muted">资料将同步到 NAS 和已连接的 Mac。适用于 20–78 岁的一般成年人，孕期和哺乳期需另行评估。</p>
    <div class="metrics">
     ${field('年龄（岁）','age',p.age,'type="number" inputmode="numeric" required min="20" max="78"')}
     ${field('身高（厘米）','heightCM',p.heightCM,num+' min="130" max="220"')}
     ${field('体重（公斤）','weightKG',p.weightKG,num+' min="40" max="210"')}
    </div>
    <fieldset><legend>能量估算公式</legend>${choices('equation',[['female','女性公式'],['male','男性公式']],p.equation)}</fieldset>
    <label class="field"><span>日常活动量</span><select name="activity">${[['light','以久坐为主'],['moderate','经常走动或每周运动'],['active','日常体力活动较多']].map(([v,t])=>`<option value="${v}" ${v===(p.activity||'moderate')?'selected':''}>${t}</option>`).join('')}</select></label>
    <fieldset><legend>体重目标</legend>${choices('goal',[['lose','减重'],['maintain','维持'],['gain','增重']],goal)}</fieldset>
    <div id="goal-weight" ${goal==='maintain'?'hidden':''}>${field('目标体重（公斤）','goalWeightKG',p.goalWeightKG,num+' min="40" max="210"'+disabled(goal==='maintain'))}</div>
    `,'保存并排餐')+(view.profile?'<button type="button" class="link danger" data-act="clear">删除饮食资料</button>':''),{});
}

function rangeSheet() {
  showSheet('标记多天',form('range',`
   <p class="strong">从 ${dateText(view.day,true)} 开始</p>
   ${dateField('结束日期（包含当天）','through',plusDay(view.day,1),`min="${view.day}" max="${plusDay(view.day,365)}"`)}
   ${choices('mark',[['away','出门在外'],['sick','生病休息']],'away')}
   ${choices('enabled',[['yes','设置标记'],['no','取消标记']],'yes')}
   <p class="muted">改变出门状态时，未确认的两餐会一起切换到外食或在家。生病休息只影响训练。</p>`,'更新安排'),{});
}

function pantryItemSheet(index) {
  const item=view.pantry[index], attrs=`data-i="${index}"`;
  showSheet(item.name,`<p class="strong">${escape(item.amount)} ${item.deferred?badge(item.deferred):''}</p>
    ${para(item.note)}
    <div class="panel">
      ${line('topup','plus','补货','在剩余量上累加',attrs)}
      ${line('edit','edit','修改剩余总量','校正名称、克数与称重方式',attrs)}
      ${item.eligible?line('defer','calendar',item.deferred?'允许今天使用':'从明天起排',item.deferred||'',attrs):''}
      ${item.eligible?line('used','check','标记用完','剩余量归零',attrs):''}
    </div>
    <button type="button" class="link danger" data-act="remove" ${attrs}>移除这项库存</button>`);
}

function itemEditor(item, mode) {
  const edit=mode==='edit',topup=mode==='topup';
  const text=edit?'修改库存':topup?'补货':'添加食材';
  showSheet(text,form('item',`
    ${field('食材名称','name',item?.name,'type="text" required placeholder="搜索，例如 酸奶、红薯" maxlength="70"'+(topup?' readonly':''))}
    <div id="suggestions"></div>
    <div id="basis" hidden></div>
    ${field(edit?'剩余总量（克）':'新增数量（克）','grams',edit?item.grams:'',`type="number" inputmode="numeric" placeholder="${topup?'输入新增克数':'可留空，标记为未称重'}" min="${edit?0:1}" max="1000000" ${topup?'required':''}`)}
    ${para(edit?'保存后会替换该项的剩余总量。':topup?'当前库存 · '+item.amount:'已有相同食材、相同称重方式时，新增克数会累加。')}
    `,edit?'保存':'加入库存'),{item,mode});
  suggest(item?.name||'',!!item,item?.weight);
}

function suggest(name,chosen=false,weight='raw') {
  const q=normalized(name);
  const found=lookup(name);
  const results=view.catalog.filter(f=>!q||matches(f,q)).slice(0,12);
  const ambiguous=!chosen && q && results.length && !found;
  const target=qs('#suggestions');
  target.hidden=chosen;
  if(!chosen) {
    target.innerHTML=!results.length?para('未找到合适的匹配。未识别或不合适的食材只记录库存，不参与排餐。'):`
      <p class="muted">${ambiguous?'请选择实际有的食材':q?'匹配食材':'常用食材'}</p>
      <div class="suggestions">${results.map(f=>`<button type="button" data-act="pick" data-i="${view.catalog.indexOf(f)}">${escape(f.name)}</button>`).join('')}</div>`;
  }
  const basis=qs('#basis');
  basis.hidden=!found?.raw||formContext.mode==='topup';
  basis.innerHTML=!found?.raw?'':choices('weight',[['raw',found.name==='荞麦面'?'干重':'生重'],['prepared','熟重']],weight);
  sheet.querySelector('button[type="submit"]').disabled=!!ambiguous;
}

function swapsSheet(slot,index) {
  const food=mealAt(slot).foods[index];
  showSheet('更换'+food.name,`<p class="muted">根据最近 7 天的记录，优先推荐较少吃过的食材。</p>
    <ul class="list">${food.alternatives.map((alt,i)=>`<li><button class="line-item" type="button" data-act="swap" data-i="${i}">
      <span class="fill">${escape(alt.name)}${alt.stock?badge('库存'):''}<small>近 7 天记录 ${number(alt.recentDays)} 天</small></span>
      <span class="value">${escape(alt.amount)}</span>${icon('next',15)}</button></li>`).join('')}</ul>`,{food,slot});
}

function ask(title,info,confirm,act,success) {
  showSheet(title,`${para(info,'description')}<button type="button" data-act="accept" class="btn primary">${escape(confirm)}</button>
    <button type="button" data-act="close" class="btn quiet">取消</button>`,{act,success});
}

function setVisible(container,on) {
  const target=qs(container);
  target.hidden=!on;
  target.querySelector('input').disabled=!on;
}
sheet.addEventListener('change',e=>{
  if(e.target.name==='choice') setVisible('#milk',e.target.value==='latte');
  if(e.target.name==='goal') setVisible('#goal-weight',e.target.value!=='maintain');
});
sheet.addEventListener('input',e=>{
  if(e.target.name==='name'&&!e.isComposing) suggest(e.target.value);
});
sheet.addEventListener('compositionend',e=>{
  if(e.target.name==='name') suggest(e.target.value);
});
app.addEventListener('input',e=>{
  if(e.target.id==='filter') {
    basketFilter=e.target.value;
    qs('#items').innerHTML=itemList();
  }
});

sheet.addEventListener('submit',e=>{
  e.preventDefault();
  if(pending) return;
  const data=Object.fromEntries(new FormData(e.target));
  switch(e.target.dataset.form) {
    case 'day': return loadDay(data.day,true);
    case 'range': return save({type:data.mark,enabled:data.enabled==='yes',through:data.through},'已更新这段时间的安排');
    case 'weather': return save({type:'weather',rain:!!data.rain,temperature:data.temperature?+data.temperature:undefined},'已更新晚间天气');
    case 'coffee': return save({type:'coffee',choice:data.choice,milk:data.choice==='latte'?+data.milk:undefined,makeUsual:!!data.usual},'咖啡已更新');
    case 'item': {
      const {mode,item}=formContext;
      return save({type:'saveItem',name:data.name.trim(),id:mode==='edit'?item.id:undefined,
        weight:mode==='topup'?item.weight:data.weight,grams:data.grams?+data.grams:undefined},'库存已更新');
    }
    case 'profile': {
      const profile={age:+data.age,heightCM:+data.heightCM,weightKG:+data.weightKG,activity:data.activity,
        equation:data.equation,goal:data.goal,goalWeightKG:data.goalWeightKG?+data.goalWeightKG:undefined};
      return save({type:'profile',profile},'饮食目标已更新');
    }
  }
});


document.addEventListener('click',e=>{
  const button=e.target.closest('button[data-act]');
  if(!button || button.disabled || pending) return;
  const {act,slot,tab,day,loc}=button.dataset;
  const i=Number(button.dataset.i);
  const item=view?.pantry[i];
  switch(act) {
    case 'status': return settingsSheet();
    case 'close': return closeSheet();
    case 'reload': return loadDay(view?.day);
    case 'tab':
      closeSheet(); toast(''); currentTab=tab; render(); window.scrollTo(0,0); refresh(); return;
    case 'day': return loadDay(day,true);
    case 'date': return showSheet('跳转日期',form('day',dateField('日期','day',view.day,'min="1900-01-01" max="2200-12-31"'),'查看计划'),{});
    case 'coffee': return coffeeSheet();
    case 'profile': return profileSheet();
    case 'clear': return ask('删除饮食资料？','删除操作会同步到 NAS 和已连接的 Mac。将恢复示例份量，已记录的用餐与库存保留。','删除并恢复示例份量',{type:'clearProfile'},'资料已删除');
    case 'usual': return save({type:'coffee',choice:'usual'},'已恢复每日默认');
    case 'workout': return workoutSheet();
    case 'weather': return weatherSheet();
    case 'autoWeather': return save({type:'weather',rain:false},'已取消手动天气');
    case 'range': return rangeSheet();
    case 'away': case 'sick': return save({type:act,enabled:!view[act]},'安排已更新');
    case 'location': return showSheet(slotName(slot)+'在哪里吃？',`
      <p class="muted">只调整这一餐，不影响当天训练。</p>
      <div class="pair">${['home','out'].map(x=>`<button type="button" data-act="setPlace" class="btn ${mealAt(slot).location===x?'quiet':''}" data-loc="${x}" data-slot="${slot}">${icon(x,17)}${x==='home'?'在家':'外食'}${mealAt(slot).location===x?icon('check',16):''}</button>`).join('')}</div>`);
    case 'setPlace': if(mealAt(slot).location===loc) return closeSheet();
      return save({type:'location',slot,location:loc},slotName(slot)+'已改为'+(loc==='home'?'在家':'外食'));
    case 'shake': {
      const m=mealAt('first'), action={type:'ruofan',enabled:!m.ruofan};
      if(m.customized) return ask('调整第一餐？','切换代餐会取消这一餐手动更换的食材。','调整代餐',action,'第一餐已更新');
      return save(action,'第一餐已更新');
    }
    case 'confirm': return save({type:act,slot},slotName(slot)+'已记录');
    case 'undo': return save({type:act,slot},slotName(slot)+'记录已撤销');
    case 'restore': return save({type:act,slot},'已恢复自动排餐');
    case 'snack': return save({type:act,id:view.snack.choices[i].id},'加餐已记录');
    case 'undoSnack': return save({type:act},'加餐记录已撤销');
    case 'swaps': return swapsSheet(slot,i);
    case 'swap': return save({type:'swap',slot:formContext.slot,name:formContext.food.name,
      replacement:formContext.food.alternatives[i].name},'已替换食材');
    case 'add': return itemEditor(null,'add');
    case 'topup': case 'edit': return itemEditor(item,act);
    case 'item': return pantryItemSheet(i);
    case 'defer': return save({type:'defer',id:item.id,enabled:!item.deferred},'排餐时间已更新');
    case 'used': return ask('标记用完？',item.name+'的剩余量会归零，不会新增用餐记录。','已用完',{type:'used',id:item.id},'已标记用完');
    case 'remove': return ask('移除食材？','将从库存移除「'+item.name+'」，此操作会同步到其他设备。','移除食材',{type:'removeItem',id:item.id},'已移除食材');
    case 'pick': {
      const name=view.catalog[i].name;
      sheet.querySelector('input[name="name"]').value=name;
      suggest(name,true);
      sheet.querySelector('input[name="grams"]').focus();
      return;
    }
    case 'accept': return save(formContext.act,formContext.success);
  }
});

sheet.addEventListener('cancel',e=>{e.preventDefault(); if(!pending) closeSheet();});
sheet.addEventListener('click',e=>{
  if(e.target===sheet && !pending && !editing) {
    const r=sheet.getBoundingClientRect();
    if(e.clientY<r.top||e.clientY>r.bottom||e.clientX<r.left||e.clientX>r.right) closeSheet();
  }
});

class SyncError extends Error {
  constructor(kind,message) { super(message); this.kind=kind; }
}
async function request(route,payload,signal) {
  const headers={'X-Meals-Client':'mobile','Accept':'application/json'};
  if(payload) headers['Content-Type']='application/json';
  const response=await fetch(base+'api/'+route,{
    method:payload?'POST':'GET', body:payload?JSON.stringify(payload):undefined,
    headers,cache:'no-store',credentials:'same-origin',redirect:'manual',signal
  });
  const text=await response.text();
  if(response.status===403) throw new SyncError('denied');
  if(response.type==='opaqueredirect'||response.status===401||text.trim().toLowerCase()==='invalid token'||
     (response.ok && response.headers.get('content-type')?.includes('text/html')))
    throw new SyncError('auth');
  if(response.status===409) throw new SyncError('conflict');
  let result;
  try { result=JSON.parse(text); } catch { throw new SyncError('offline'); }
  if(!response.ok || result.error) {
    if(response.status>=500) throw new SyncError('offline');
    throw new SyncError('invalid',typeof result.error==='string'?result.error:'请检查提交的内容。');
  }
  if(!Number.isSafeInteger(result.revision)||!dateOK(result.today)) throw new SyncError('offline');
  return result;
}

function validView(v) {
  return v===null || (v && dateOK(v.day) && dateOK(v.today) &&
    Array.isArray(v.week) && v.week.length===7 && v.week.every(d=>dateOK(d.day)&&Number.isInteger(d.confirmed)) &&
    Array.isArray(v.meals) && v.meals.length===2 && v.meals.every(m=>['first','second'].includes(m.slot)&&Array.isArray(m.foods)) &&
    Array.isArray(v.pantry) && Array.isArray(v.catalog) && v.workout && v.coffee);
}

function showProblem(error,writing=false) {
  if(error.kind==='auth' || error.kind==='denied') {
    closeSheet();
    clearTimeout(msgTimer);
    notice.textContent='';
    view=null; rev=-1; basketFilter=''; checkedAt=null; savedAt=null;
    showStatus('auth');
    drawTabs();
    if (typeof recoverSession !== 'function') { render(); return; }
    recovering=true;
    statusButton.hidden=true;
    app.classList.remove('compact');
    app.replaceChildren();
    document.title='重新连接 · Meals & Training';
    if (typeof CSSStyleSheet !== 'undefined' && CSSStyleSheet.prototype.replaceSync) {
      const css = new CSSStyleSheet();
      css.replaceSync(recoveryStyles);
      document.adoptedStyleSheets = [...document.adoptedStyleSheets, css];
    }
    recoverSession(app, error.kind==='denied'?'denied':'login', () => {
      // Never re-submit an interrupted action, even if the session recovers.
      if (writing) history.replaceState(null,'',base+'#check-last-action');
      location.reload();
    }, writing);
    return;
  }
  const problem=error.kind==='invalid'?error.message:
    writing?'未收到 NAS 确认。请先刷新核对，避免重复记录。':'连接失败，当前内容可能已过期。请检查网络后重试。';
  showStatus(error.kind==='invalid'?'ok':'offline');
  if(!view&&!sheet.open) render();
  if(sheet.open) {
    const issue=qs('#issue');
    issue.textContent=problem;
    issue.scrollIntoView({block:'nearest'});
  } else if(view) toast(problem);
}

let pollAbort=null;
async function loadDay(date,scroll=false,action=null,message='',background=false) {
  if(recovering || pending || (background&&sheet.open)) return;
  pollAbort?.abort();
  pending=true;
  const controller=new AbortController();
  const timer=setTimeout(()=>controller.abort(),20000);
  const oldY=window.scrollY;
  const oldFocus=document.activeElement;
  const payload=action?{day:view.day,revision:rev,action}:null;
  const path='day'+(!payload&&date?'?day='+encodeURIComponent(date):'');
  const prev=view?.day;
  if(!background) {
    showStatus(action?'saving':'syncing');
    document.body.classList.add('busy');
    app.setAttribute('aria-busy','true');
  }
  if(sheet.open) qs('#issue').textContent='';
  let inConflict=false;
  try {
    let result;
    try { result=await request(path,payload,controller.signal); }
    catch(error) {
      if(error.kind!=='conflict' || !action) throw error;
      inConflict=true;
      result=await request('day?day='+view.day,null,controller.signal);
    }
    if(!validView(result.view)) throw new SyncError('offline');
    if(background && (sheet.open || document.activeElement===qs('#filter'))) return;
    closeSheet();
    rev=result.revision; savedAt=result.updatedAt; checkedAt=loadedAt=Date.now(); view=result.view;
    waitingRefresh=false;
    try { sessionStorage.removeItem('meals.lastReconnect'); } catch {}
    showStatus(view?'ok':'empty');
    render();
    if(scroll||prev!==view?.day) window.scrollTo(0,0); else window.scrollTo(0,oldY);
    if(inConflict) {
      showSheet('记录已在其他设备上更改',`<p class="description">这次操作没有保存。已载入最新计划，请核对后重新操作。</p>
        <button class="btn primary wide" type="button" data-act="close">查看最新记录</button>`);
    } else if(location.hash==='#check-last-action') {
      history.replaceState(null,'',base);
      toast('已重新连接。请核对刚才的修改，避免重复记录。');
    } else if(message) toast(message);
    if(oldFocus?.isConnected && !sheet.open) oldFocus.focus({preventScroll:true});
  } catch(error) {
    if(action&&error.kind!=='invalid') waitingRefresh=true;
    showProblem(error,!!action);
  } finally {
    pending=false;
    app.setAttribute('aria-busy','false');
    document.body.classList.remove('busy');
    clearTimeout(timer);
    if(wakePending) { wakePending=false; refresh(); }
  }
}

function save(action,message) {
  if(!view) return;
  return loadDay(view.day,false,action,message);
}

async function refresh() {
  if(recovering||document.hidden||sheet.open||document.activeElement===qs('#filter')) return;
  if(pending) { wakePending=true; return; }
  if(!view) return loadDay(undefined,false,null,'',true);
  if(pollAbort) return;
  const controller=new AbortController();
  pollAbort=controller;
  const timer=setTimeout(()=>controller.abort(),10000);
  try {
    const result=await request('revision',null,controller.signal);
    if(pending||sheet.open||controller.signal.aborted) return;
    const newDay=view.today!==result.today;
    if(newDay || result.revision!==rev || waitingRefresh || Date.now()-loadedAt>600000) {
      const target=newDay&&isToday()?result.today:view.day;
      await loadDay(target,false,null,'',true);
    } else {
      checkedAt=Date.now(); showStatus('ok');
    }
  } catch(error) {
    if(!pending&&!sheet.open&&!controller.signal.aborted) {
      if(error.kind==='auth'||error.kind==='denied') showProblem(error); else showStatus('offline');
    } else if(controller.signal.aborted&&!pending&&!sheet.open&&pollAbort===controller) showStatus('offline');
  } finally {
    clearTimeout(timer);
    if(pollAbort===controller) pollAbort=null;
  }
}
document.addEventListener('visibilitychange',()=>{if(!document.hidden) refresh();});
window.addEventListener('online',refresh);
window.addEventListener('offline',()=>{if(!pending) showStatus('offline');});
window.addEventListener('pageshow',event=>{if(event.persisted) refresh();});
setInterval(refresh,30000);
function workerStatus() {
  const active = window.isSecureContext && navigator.serviceWorker?.controller;
  workerState = active?.scriptURL===location.origin+base+'sw.js' ? '已启用' : '未就绪，请联网刷新';
  const state=qs('#worker-state');
  if(state) state.textContent=workerState;
}
if(window.isSecureContext && 'serviceWorker' in navigator) {
  navigator.serviceWorker.addEventListener('controllerchange',workerStatus);
  navigator.serviceWorker.register(base+'sw.js',{scope:base,updateViaCache:'none'})
    .then(workerStatus,workerStatus);
} else workerState='当前浏览器不支持';
loadDay();
})();

