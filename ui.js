// ===== Menus, career, garage, save =====
const SAVE_KEY = 'slipstream.v1';
let S;
const esc = s => String(s).replace(/[&<>"']/g, c => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c]));
const money = n => '$' + Math.round(n).toLocaleString('en-AU');
const freshUp = () => ({ engine: 0, tyres: 0, brakes: 0, aero: 0, chassis: 0 });
function defaultSave() { return { money: 2500, cars: { kestrel: { up: freshUp(), dmg: null, paint: '#C80ADC' } }, current: 'kestrel', unlocked: 0, champ: null, won: {}, muted: false }; }
function loadSave() { try { const r = localStorage.getItem(SAVE_KEY); S = r ? JSON.parse(r) : defaultSave(); } catch (e) { S = defaultSave(); } }
function save() { try { localStorage.setItem(SAVE_KEY, JSON.stringify(S)); } catch (e) {} }

// ---------- repairs ----------
function driveable(d) { return !d || (d.engine > 0 && d.wheels.filter(w => w.off).length < 2); }
function repairQuote(id) {
  const c = S.cars[id], d = c.dmg, V = carById(id).price;
  if (!d) return { body: 0, wheels: 0, mech: 0 };
  const s = damageSummary(d), spec = carById(id);
  let parts = 0; for (const k in d.parts) { if (k === 'spoiler' && !spec.spoiler) continue; parts += 1 - d.parts[k]; }
  const sb = d.scuff && d.scuff.b, scuff = sb && sb.v ? Object.values(sb.v).reduce((a, b) => a + b, 0) / Math.max(1, sb.n) * 4 : 0;
  let body = s.body * 0.22 * V + parts * 0.012 * V + scuff * 0.04 * V;
  if (body > 0 && body < 60) body = 60;
  let wheels = 0; d.wheels.forEach(w => { wheels += w.off ? 0.05 * V : (w.punct ? 0.012 * V : 0) + (1 - w.hp) * 0.02 * V; wheels += Math.abs(w.toe) * 0.3 * V; });
  const mech = (1 - d.engine) * 0.25 * V + (1 - d.steer) * 0.08 * V;
  const r = v => Math.round(v / 10) * 10;
  return { body: r(body), wheels: r(wheels), mech: r(mech) };
}
function doRepair(id, kind) {
  const c = S.cars[id], q = repairQuote(id); if (!c.dmg) return;
  const cost = kind === 'all' ? q.body + q.wheels + q.mech : q[kind];
  if (S.money < cost) return;
  S.money -= cost; const d = c.dmg;
  if (kind === 'body' || kind === 'all') { d.zone = { f: 0, r: 0, l: 0, rt: 0 }; for (const k in d.parts) d.parts[k] = 1; d.deform = null; d.scuff = null; }
  if (kind === 'wheels' || kind === 'all') d.wheels = d.wheels.map(() => ({ hp: 1, punct: false, off: false, toe: 0 }));
  if (kind === 'mech' || kind === 'all') { d.engine = 1; d.steer = 1; }
  const q2 = repairQuote(id); if (q2.body + q2.wheels + q2.mech === 0) c.dmg = null;
  save();
}
function patchUp(id) { const d = S.cars[id].dmg; d.engine = Math.max(d.engine, 0.3); d.wheels.forEach(w => { if (w.off) { w.off = false; w.punct = false; w.hp = 0.5; } }); save(); }

// ---------- garage stats ----------
function carStats(id, up) {
  const c = carById(id);
  return [
    ['Power', c.power * (1 + 0.12 * up.engine) / 600], ['Grip', (c.grip * (1 + 0.05 * up.tyres) - 0.85) / 0.6],
    ['Braking', (1 + 0.12 * up.brakes) / 1.6], ['Downforce', (c.dfF + c.dfR) * (1 + 0.3 * up.aero) / 2.2], ['Strength', c.dur * (1 + 0.15 * up.chassis) / 2.1]];
}
const upCost = (id, lvl) => Math.max(600, Math.round(carById(id).price * 0.1 * (lvl + 1) / 50) * 50);

// ---------- showroom (3D car preview behind menus) ----------
const Show = {
  scene: null, car: null, active: false, ang: 0.6,
  start() {
    initRenderer(); Env.studio();
    if (!this.scene) {
      const s = this.scene = new THREE.Scene(); s.background = new THREE.Color(0xe7ebee);
      s.add(new THREE.HemisphereLight(0xffffff, 0x9aa3ab, 0.6)); const d = new THREE.DirectionalLight(0xffffff, 0.6); d.position.set(4, 10, 6); s.add(d);
      const fl = new THREE.Mesh(new THREE.CircleGeometry(4.2, 48), new THREE.MeshLambertMaterial({ color: 0xc4cbd1 })); fl.rotation.x = -Math.PI / 2; s.add(fl);
      const ring = new THREE.Mesh(new THREE.RingGeometry(4.2, 4.35, 64), new THREE.MeshBasicMaterial({ color: 0xC80ADC })); ring.rotation.x = -Math.PI / 2; ring.position.y = 0.01; s.add(ring);
    }
    this.setCar(S.current);
    if (!this.active) { this.active = true; this.last = performance.now(); this.loop(); }
  },
  setCar(id) {
    if (this.car) this.scene.remove(this.car.mesh);
    const c = S.cars[id];
    this.car = new Car(carById(id), { name: 'You', color: c.paint, up: c.up, dmg: c.dmg, scene: this.scene });
    this.car.x = 0; this.car.y = 0; this.car.hd = 0; this.car.render(); this.shownId = id; this.shownDmg = JSON.stringify(c.dmg) + c.paint;
  },
  refresh() { const c = S.cars[S.current]; if (this.shownId !== S.current || this.shownDmg !== JSON.stringify(c.dmg) + c.paint) this.setCar(S.current); },
  stop() { this.active = false; },
  loop() {
    if (!this.active) return;
    requestAnimationFrame(() => this.loop());
    const now = performance.now(), dt = Math.min(0.05, (now - this.last) / 1000); this.last = now;
    this.ang += dt * 0.35;
    const portrait = VIEW.h > VIEW.w, title = UI.mode === 'title', r = portrait ? (title ? 17 : 19) : 7.5;
    if (!portrait && VIEW.w >= 600) camera.setViewOffset(VIEW.w, VIEW.h, Math.min(230, VIEW.w * 0.2), 0, VIEW.w, VIEW.h); else camera.clearViewOffset();
    camera.position.set(Math.cos(this.ang) * r, portrait ? 5.5 : 2.9, Math.sin(this.ang) * r);
    camera.lookAt(0, portrait ? (title ? 0.3 : -3.6) : 0.4, 0);
    renderer.render(this.scene, camera);
  },
};

// ---------- screens ----------
const UI = {
  root: () => document.getElementById('ui'),
  showHUD(on) { document.getElementById('hud').hidden = !on; document.getElementById('ui').hidden = on; document.body.classList.toggle('racing', on); },
  pauseMenu(on) {
    const m = document.getElementById('pauseM'); m.hidden = !on;
    if (on) m.querySelector('.p-sub').textContent = Race.cfg.mode === 'career' ? 'Retiring counts as a DNF and keeps the damage.' : 'Quick race — nothing carries over.';
  },
  set(html, cls) { this.mode = (cls || '').replace('is-', ''); const r = this.root(); r.className = 'ui ' + (cls || ''); r.innerHTML = html; r.scrollTop = 0; },
  top(title, back) {
    return `<header class="bar">${back ? `<button class="back" data-go="${back}" aria-label="Back">‹</button>` : '<span></span>'}<h2>${esc(title)}</h2><span class="cash">${money(S.money)}</span></header>`;
  },
  go(where, arg) { this[where](arg); },

  title() {
    Show.start();
    const champ = S.champ ? `<p class="hint">Championship in progress: ${esc(TIERS[S.champ.tier].name)}, round ${S.champ.round + 1}</p>` : '';
    this.set(`<div class="title">
      <div class="logo"><span>SLIP</span>STREAM</div>
      <div class="menu">
        <button class="big primary" data-go="career">Career</button>
        <button class="big" data-go="quick">Quick race</button>
        <button class="big" data-go="garage">Garage</button>
        ${champ}
        <div class="row small"><span class="cash">${money(S.money)}</span><button class="link" id="mute">${S.muted ? 'Sound off' : 'Sound on'}</button><button class="link" id="hapt">${S.haptics === false ? 'Haptics off' : 'Haptics on'}</button><button class="link" id="gfx">Graphics: ${S.gfx === 'max' ? 'Max (glow)' : 'Smooth 60fps'}</button><button class="link" id="reset">Reset save</button></div>
      </div></div>`, 'is-title');
    document.getElementById('gfx').onclick = () => { S.gfx = S.gfx === 'max' ? 'smooth' : 'max'; save(); this.title(); };
    document.getElementById('hapt').onclick = () => { S.haptics = S.haptics === false; Haptics.on = S.haptics; save(); if (Haptics.on) Haptics.pulse(2); this.title(); };
    document.getElementById('mute').onclick = () => { S.muted = !S.muted; Sound.setMuted(S.muted); save(); this.title(); };
    document.getElementById('reset').onclick = () => this.confirm('Erase all career progress, cars and money?', () => { S = defaultSave(); save(); this.title(); });
  },

  confirm(msg, yes) {
    const d = document.createElement('div'); d.className = 'modal';
    d.innerHTML = `<div class="card"><p>${esc(msg)}</p><div class="row"><button class="btn" data-x>Cancel</button><button class="btn danger" data-y>Erase</button></div></div>`;
    document.getElementById('app').appendChild(d);
    d.querySelector('[data-x]').onclick = () => d.remove(); d.querySelector('[data-y]').onclick = () => { d.remove(); yes(); };
  },

  conditionBlock(id) {
    const c = S.cars[id], d = c.dmg;
    if (!d) return `<div class="cond ok">Condition: perfect</div>`;
    const s = damageSummary(d), q = repairQuote(id), tot = q.body + q.wheels + q.mech;
    const bar = (lbl, v) => `<div class="meter"><span>${lbl}</span><i><b style="width:${Math.round((1 - v) * 100)}%;background:${dmgColor(v)}"></b></i><em>${Math.round((1 - v) * 100)}%</em></div>`;
    const rep = damageReport({ dmg: d, spec: carById(id) }), items = [...rep.lost.map(l => l + ' missing'), ...rep.list];
    const can = k => S.money >= q[k] && q[k] > 0;
    const fixBtn = (k, lbl) => q[k] > 0 ? `<button class="btn sm" data-fix="${k}" ${can(k) ? '' : 'disabled'}>${lbl} · ${money(q[k])}</button>` : '';
    const drive = driveable(d);
    return `<div class="cond">
      ${bar('Body & aero', s.body)}${bar('Wheels & suspension', s.wheel)}${bar('Engine & steering', s.mech)}
      ${items.length ? `<ul class="dlist">${items.map(i => `<li>${esc(i)}</li>`).join('')}</ul>` : ''}
      ${!drive ? `<p class="warn">Not driveable. Repair the engine or wheels before racing.</p>` : ''}
      <div class="fixes">${fixBtn('body', 'Body')}${fixBtn('wheels', 'Wheels')}${fixBtn('mech', 'Mechanical')}
      ${tot > 0 ? `<button class="btn sm primary" data-fix="all" ${S.money >= tot ? '' : 'disabled'}>Repair all · ${money(tot)}</button>` : ''}
      ${!drive && S.money < q.mech + q.wheels ? `<button class="btn sm" data-fix="patch">Insurance patch-up · free</button>` : ''}</div></div>`;
  },
  bindFix(after) {
    this.root().querySelectorAll('[data-fix]').forEach(b => b.onclick = () => { const k = b.dataset.fix; if (k === 'patch') patchUp(S.current); else doRepair(S.current, k); Show.refresh(); after(); });
  },

  garage() {
    Show.start();
    const id = S.current, c = S.cars[id], spec = carById(id);
    const stats = carStats(id, c.up).map(([l, v]) => `<div class="meter"><span>${l}</span><i><b style="width:${Math.round(clamp(v, 0.04, 1) * 100)}%"></b></i></div>`).join('');
    const ups = UPGRADES.map(u => {
      const lv = c.up[u.id], cost = upCost(id, lv), max = lv >= MAX_UP;
      return `<div class="up"><div><b>${u.name}</b><small>${u.desc}</small><span class="pips">${[0, 1, 2, 3].map(i => `<i class="${i < lv ? 'on' : ''}"></i>`).join('')}</span></div>
        <button class="btn sm" data-up="${u.id}" ${max || S.money < cost ? 'disabled' : ''}>${max ? 'Maxed' : money(cost)}</button></div>`;
    }).join('');
    const show = CARS.map(cs => {
      const own = !!S.cars[cs.id], cur = cs.id === id;
      return `<div class="carrow ${cur ? 'cur' : ''}"><div><b>${esc(cs.name)}</b><small>${esc(cs.cls)} · ${cs.power} kW · ${cs.drive === 'A' ? 'AWD' : cs.drive === 'F' ? 'FWD' : 'RWD'}</small></div>
        ${cur ? '<span class="tag">Driving</span>' : own ? `<button class="btn sm" data-sel="${cs.id}">Drive</button>` : `<button class="btn sm primary" data-buy="${cs.id}" ${S.money < cs.price ? 'disabled' : ''}>${money(cs.price)}</button>`}</div>`;
    }).join('');
    const paints = PAINTS.map(p => `<button class="sw ${p === c.paint ? 'on' : ''}" data-paint="${p}" style="background:${p}" aria-label="Paint ${p}"></button>`).join('');
    this.set(`${this.top('Garage', 'title')}<div class="stage"></div><div class="panel">
      <h3>${esc(spec.name)} <small>${esc(spec.cls)}</small></h3>
      <div class="paints">${paints}</div>
      ${this.conditionBlock(id)}
      <h4>Performance</h4><div class="stats">${stats}</div>
      <h4>Upgrades</h4>${ups}
      <h4>Showroom</h4>${show}</div>`, 'is-garage');
    const R = this.root();
    R.querySelectorAll('[data-up]').forEach(b => b.onclick = () => { const k = b.dataset.up, lv = c.up[k], cost = upCost(id, lv); if (S.money >= cost && lv < MAX_UP) { S.money -= cost; c.up[k]++; save(); this.garage(); } });
    R.querySelectorAll('[data-sel]').forEach(b => b.onclick = () => { S.current = b.dataset.sel; save(); Show.setCar(S.current); this.garage(); });
    R.querySelectorAll('[data-buy]').forEach(b => b.onclick = () => { const cs = carById(b.dataset.buy); if (S.money >= cs.price) { S.money -= cs.price; S.cars[cs.id] = { up: freshUp(), dmg: null, paint: c.paint }; S.current = cs.id; save(); Show.setCar(S.current); this.garage(); } });
    R.querySelectorAll('[data-paint]').forEach(b => b.onclick = () => { c.paint = b.dataset.paint; save(); Show.refresh(); this.garage(); });
    this.bindFix(() => this.garage());
  },

  career() {
    Show.start();
    const rows = TIERS.map((t, i) => {
      const locked = i > S.unlocked, inProg = S.champ && S.champ.tier === i, won = S.won[i];
      const status = locked ? 'Locked — finish top 3 in the previous series' : inProg ? `In progress · round ${S.champ.round + 1} of ${t.rounds.length}` : won ? `Best finish: P${won}` : 'Open';
      const tracks = t.rounds.map(r => trackById(r.track).name).join(' · ');
      return `<button class="tier ${locked ? 'locked' : ''} ${inProg ? 'prog' : ''}" ${locked ? 'disabled' : `data-tier="${i}"`}>
        <span class="tn">${i + 1}</span><span class="tb"><b>${esc(t.name)}</b><small>${esc(tracks)}</small><em>${status}</em></span>
        <span class="tp">${money(PRIZES[0] * t.mult)}<small>per win</small></span></button>`;
    }).join('');
    this.set(`${this.top('Career', 'title')}<div class="stage short"></div><div class="panel">${rows}</div>`, 'is-career');
    this.root().querySelectorAll('[data-tier]').forEach(b => b.onclick = () => this.champ(+b.dataset.tier));
  },

  newChamp(ti) {
    const t = TIERS[ti], names = [...DRIVERS].sort(() => Math.random() - 0.5).slice(0, 8);
    const cols = [...AI_COLORS].sort(() => Math.random() - 0.5);
    const up = { engine: t.aiUp, tyres: t.aiUp, brakes: t.aiUp, aero: t.aiUp, chassis: t.aiUp };
    const drivers = names.map((n, k) => ({ name: n, carId: t.ai[k % t.ai.length], color: cols[k % cols.length], skill: t.skill[0] + Math.random() * (t.skill[1] - t.skill[0]), up }));
    const pts = { You: 0 }; drivers.forEach(d => pts[d.name] = 0);
    S.champ = { tier: ti, round: 0, drivers, pts }; save();
  },

  standingsTable(ch) {
    const rows = Object.entries(ch.pts).sort((a, b) => b[1] - a[1]);
    return `<table class="std"><tbody>${rows.map(([n, p], i) => `<tr class="${n === 'You' ? 'me' : ''}"><td>${i + 1}</td><td>${esc(n)}</td><td class="num">${p}</td></tr>`).join('')}</tbody></table>`;
  },

  champ(ti) {
    const t = TIERS[ti];
    const inThis = S.champ && S.champ.tier === ti, other = S.champ && S.champ.tier !== ti;
    const id = S.current, rec = t.ai[t.ai.length - 1];
    const rounds = t.rounds.map((r, i) => `<li class="${inThis && i < S.champ.round ? 'done' : inThis && i === S.champ.round ? 'next' : ''}"><b>${esc(trackById(r.track).name)}</b><span>${r.laps} laps</span></li>`).join('');
    const drive = driveable(S.cars[id].dmg);
    let action;
    if (other) action = `<p class="warn">You're mid-way through ${esc(TIERS[S.champ.tier].name)}.</p><button class="btn" id="abandon">Abandon it and start this one</button>`;
    else action = `<button class="big primary" id="go" ${drive ? '' : 'disabled'}>${inThis ? 'Race round ' + (S.champ.round + 1) : 'Start championship'}</button>`;
    this.set(`${this.top(t.name, 'career')}<div class="stage short"></div><div class="panel">
      <p class="hint">Points: ${POINTS.join(' · ')}. Top 3 overall unlocks the next series. Damage carries between races.</p>
      <p class="hint">Rivals drive the ${t.ai.map(a => carById(a).name).join(' and ')}. Recommended: ${esc(carById(rec).name)} or upgraded equivalent. You're in the ${esc(carById(id).name)}.</p>
      <ol class="rounds">${rounds}</ol>
      ${inThis ? '<h4>Standings</h4>' + this.standingsTable(S.champ) : ''}
      <h4>Your car</h4>${this.conditionBlock(id)}
      <div class="act">${action}</div></div>`, 'is-champ');
    this.bindFix(() => this.champ(ti));
    const ab = document.getElementById('abandon'); if (ab) ab.onclick = () => { S.champ = null; save(); this.champ(ti); };
    const go = document.getElementById('go'); if (go) go.onclick = () => { if (!inThis) this.newChamp(ti); this.raceChamp(); };
  },

  raceChamp() {
    const ch = S.champ, t = TIERS[ch.tier], rd = t.rounds[ch.round], c = S.cars[S.current];
    // reverse-standings grid (leader starts at the back), round 1 random with you 5th
    let order;
    const me = { name: 'You', isPlayer: true, carId: S.current, color: c.paint, up: c.up, dmg: c.dmg };
    const ais = ch.drivers.map(d => ({ ...d }));
    if (ch.round === 0) { order = ais.sort(() => Math.random() - 0.5); order.splice(4, 0, me); }
    else { order = [...ais, me].sort((a, b) => ch.pts[a.name] - ch.pts[b.name]); }
    this.startRace({ mode: 'career', trackId: rd.track, laps: rd.laps, grid: order, weather: randomWeather(), time: randomTime(), onFinish: out => this.afterChamp(out) });
  },

  startRace(cfg) {
    Show.stop();
    Sound.init(); Sound.setMuted(S.muted);
    Race.start(cfg);
  },

  afterChamp(out) {
    const ch = S.champ, t = TIERS[ch.tier], c = S.cars[S.current];
    c.dmg = out.dmg; const q = repairQuote(S.current); if (q.body + q.wheels + q.mech === 0) c.dmg = null;
    let earned = 0;
    out.results.forEach(r => { if (!r.dnf) { ch.pts[r.isPlayer ? 'You' : r.name] += POINTS[r.pos - 1]; } });
    if (!out.dnf) earned = PRIZES[out.playerPos - 1] * t.mult;
    S.money += earned; ch.round++;
    let finale = null;
    if (ch.round >= t.rounds.length) {
      const st = Object.entries(ch.pts).sort((a, b) => b[1] - a[1]), place = st.findIndex(e => e[0] === 'You') + 1;
      const bonus = t.bonus[place - 1] || 0; S.money += bonus;
      if (!S.won[ch.tier] || place < S.won[ch.tier]) S.won[ch.tier] = place;
      const unlock = place <= 3 && ch.tier === S.unlocked && S.unlocked < TIERS.length - 1;
      if (unlock) S.unlocked++;
      finale = { place, bonus, unlock, table: this.standingsTable(ch) };
      S.champ = null;
    }
    save();
    this.results(out, { earned, mode: 'career', finale, tier: t });
  },

  results(out, info) {
    Show.start();
    const rows = out.results.map(r => `<tr class="${r.isPlayer ? 'me' : ''}"><td>${r.dnf ? 'DNF' : r.pos}</td><td><i class="dot" style="background:${esc(r.color)}"></i>${esc(r.isPlayer ? 'You' : r.name)}<small>${esc(r.carName)}</small></td><td class="num">${r.time != null ? fmtTime(r.time) : r.dnf ? '' : '+lap'}</td>${info.mode === 'career' ? `<td class="num">${r.dnf ? 0 : POINTS[r.pos - 1]}</td>` : ''}</tr>`).join('');
    const rep = out.report, items = [...rep.lost.map(l => l + ' torn off'), ...rep.list];
    const head = out.dnf ? 'DNF' : 'P' + out.playerPos;
    let fin = '';
    if (info.finale) {
      const f = info.finale;
      fin = `<div class="finale"><h3>${esc(info.tier.name)} — final standings: P${f.place}</h3>${f.bonus ? `<p>Championship bonus ${money(f.bonus)}</p>` : ''}${f.unlock ? `<p class="good">New series unlocked: ${esc(TIERS[S.unlocked].name)}</p>` : f.place > 3 ? '<p>Finish top 3 to unlock the next series.</p>' : ''}${f.table}</div>`;
    }
    this.set(`${this.top('Results', null)}<div class="stage short"></div><div class="panel">
      <div class="res-head"><span class="big-pos">${head}</span><span>${out.best ? 'Best lap ' + fmtTime(out.best) : ''}${info.mode === 'career' ? `<b>${out.dnf ? 'No prize money' : '+' + money(info.earned)}</b>` : ''}</span></div>
      <table class="std res"><tbody>${rows}</tbody></table>
      <h4>Damage this race</h4>${items.length ? `<ul class="dlist">${items.map(i => `<li>${esc(i)}</li>`).join('')}</ul>` : '<p class="hint">Clean race, not a scratch that matters.</p>'}
      ${info.mode === 'career' ? '<p class="hint">Damage carries over. Repair in the garage.</p>' : '<p class="hint">Quick race: damage and results are not kept.</p>'}
      ${fin}
      <div class="act">${info.mode === 'career' ? `<button class="big primary" data-go="${S.champ ? 'champNext' : 'career'}">${S.champ ? 'Next round' : 'Career'}</button><button class="big" data-go="garage">Garage</button>` : `<button class="big primary" data-go="quick">Race again</button><button class="big" data-go="title">Menu</button>`}</div></div>`, 'is-results');
  },
  champNext() { this.champ(S.champ.tier); },

  quick() {
    Show.start();
    this.q = this.q || { track: 'harbour', laps: 3, lvl: Math.min(S.unlocked, 1), wx: 'clear', tm: 'day' };
    if (!WX[this.q.wx] && this.q.wx !== 'random') this.q.wx = 'clear'; if (!this.q.tm) this.q.tm = 'day';
    const q = this.q;
    const tr = TRACKS.map(t => `<button class="chip ${q.track === t.id ? 'on' : ''}" data-tr="${t.id}">${esc(t.name)}</button>`).join('');
    const lp = [2, 3, 5].map(n => `<button class="chip ${q.laps === n ? 'on' : ''}" data-lp="${n}">${n} laps</button>`).join('');
    const lv = TIERS.map((t, i) => `<button class="chip ${q.lvl === i ? 'on' : ''}" data-lv="${i}">${esc(t.name)}</button>`).join('');
    const wx = [...Object.keys(WX), 'random'].map(k => `<button class="chip ${q.wx === k ? 'on' : ''}" data-wx="${k}">${k === 'random' ? 'Random' : WX[k].name}</button>`).join('');
    const tm = [...Object.keys(TOD), 'random'].map(k => `<button class="chip ${q.tm === k ? 'on' : ''}" data-tm="${k}">${k === 'random' ? 'Random' : TOD[k].name}</button>`).join('');
    this.set(`${this.top('Quick race', 'title')}<div class="stage short"></div><div class="panel">
      <h4>Track</h4><div class="chips">${tr}</div><h4>Length</h4><div class="chips">${lp}</div><h4>Rivals</h4><div class="chips">${lv}</div><h4>Time of day</h4><div class="chips">${tm}</div><h4>Weather</h4><div class="chips">${wx}</div>
      <p class="hint">You drive your ${esc(carById(S.current).name)} in fresh condition. 8 AI rivals. Damage doesn't carry over.</p>
      <div class="act"><button class="big primary" id="go">Race</button></div></div>`, 'is-quick');
    const R = this.root();
    R.querySelectorAll('[data-tr]').forEach(b => b.onclick = () => { q.track = b.dataset.tr; this.quick(); });
    R.querySelectorAll('[data-lp]').forEach(b => b.onclick = () => { q.laps = +b.dataset.lp; this.quick(); });
    R.querySelectorAll('[data-lv]').forEach(b => b.onclick = () => { q.lvl = +b.dataset.lv; this.quick(); });
    R.querySelectorAll('[data-wx]').forEach(b => b.onclick = () => { q.wx = b.dataset.wx; this.quick(); });
    R.querySelectorAll('[data-tm]').forEach(b => b.onclick = () => { q.tm = b.dataset.tm; this.quick(); });
    document.getElementById('go').onclick = () => {
      const t = TIERS[q.lvl], c = S.cars[S.current], up = { engine: t.aiUp, tyres: t.aiUp, brakes: t.aiUp, aero: t.aiUp, chassis: t.aiUp };
      const names = [...DRIVERS].sort(() => Math.random() - 0.5), cols = [...AI_COLORS].sort(() => Math.random() - 0.5);
      const grid = names.slice(0, 8).map((n, k) => ({ name: n, carId: t.ai[Math.floor(Math.random() * t.ai.length)], color: cols[k], up, skill: t.skill[0] + Math.random() * (t.skill[1] - t.skill[0]) }));
      grid.splice(4, 0, { name: 'You', isPlayer: true, carId: S.current, color: c.paint, up: c.up, dmg: null });
      this.startRace({ mode: 'quick', trackId: q.track, laps: q.laps, grid, weather: q.wx === 'random' ? randomWeather() : q.wx, time: q.tm === 'random' ? randomTime() : q.tm, onFinish: out => this.results(out, { mode: 'quick' }) });
    };
  },
};

function randomWeather() { const r = Math.random(); return r < 0.55 ? 'clear' : r < 0.78 ? 'overcast' : 'rain'; }
function randomTime() { const r = Math.random(); return r < 0.4 ? 'day' : r < 0.6 ? 'morning' : r < 0.8 ? 'dusk' : 'night'; }

// ---------- boot ----------
document.addEventListener('click', e => { if (e.target.closest('button')) { Haptics.tick(8); Sound.click(); } const b = e.target.closest('[data-go]'); if (b) UI.go(b.dataset.go); });
// installed-app support: offline cache when served from a normal web address (silently skipped inside previews)
try { if ('serviceWorker' in navigator && location.protocol === 'https:' && window.self === window.top) navigator.serviceWorker.register('sw.js').catch(() => {}); } catch (e) {}
window.addEventListener('DOMContentLoaded', () => {
  const firstTouch = () => { Sound.init(); Sound.setMuted(S.muted); };
  addEventListener('pointerdown', firstTouch, { once: true }); addEventListener('touchend', firstTouch, { once: true });
  layout(); loadSave(); Sound.setMuted(S.muted); Haptics.on = S.haptics !== false;
  setupInput();
  document.getElementById('pauseBtn').onclick = () => Race.pause();
  document.getElementById('zoomBtn').onclick = () => { Race.zoom = (Race.zoom + 1) % 3; S.zoom = Race.zoom; save(); };
  document.getElementById('pResume').onclick = () => Race.resume();
  document.getElementById('pRetire').onclick = () => { UI.pauseMenu(false); Race.paused = false; Race.retire(); };
  document.getElementById('pQuit').onclick = () => { if (Race.cfg.mode === 'career') { UI.pauseMenu(false); Race.paused = false; Race.retire(); } else { Race.quit(); UI.quick(); } };
  document.addEventListener('visibilitychange', () => { if (document.hidden && Race.active) Race.pause(); });
  try { UI.title(); } catch (e) { document.getElementById('ui').innerHTML = '<p style="padding:24px">Slipstream needs WebGL to run.</p>'; }
});
