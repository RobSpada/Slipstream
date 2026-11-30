// ===== Car: 4-wheel tyre physics, damage model, deformable mesh =====
const G = 9.81, RHO = 1.2;
const clamp = (v, a, b) => v < a ? a : v > b ? b : v;
const WHEEL_NAMES = ['front-left', 'front-right', 'rear-left', 'rear-right'];
const PART_LABELS = { bumperF: 'Front bumper', bumperR: 'Rear bumper', bonnet: 'Bonnet', spoiler: 'Rear wing', mirrorL: 'Left mirror', mirrorR: 'Right mirror',
  lightFL: 'Left headlights', lightFR: 'Right headlights', lightRL: 'Left tail-light', lightRR: 'Right tail-light' };

function freshDamage() {
  return {
    zone: { f: 0, r: 0, l: 0, rt: 0 }, engine: 1, steer: 1,
    parts: { bumperF: 1, bumperR: 1, bonnet: 1, spoiler: 1, mirrorL: 1, mirrorR: 1, lightFL: 1, lightFR: 1, lightRL: 1, lightRR: 1, glass: 1 },
    wheels: [0, 1, 2, 3].map(() => ({ hp: 1, punct: false, off: false, toe: 0 })),
    deform: null, scuff: null,
  };
}
function damageSummary(d) {
  const z = d.zone, body = (z.f + z.r + z.l + z.rt) / 4;
  const wheel = d.wheels.reduce((s, w) => s + (w.off ? 1 : w.punct ? 0.6 : (1 - w.hp) * 0.5) + Math.min(Math.abs(w.toe) * 4, 0.4), 0) / 4;
  return { body: clamp(body, 0, 1), wheel: clamp(wheel, 0, 1), mech: clamp(1 - (d.engine * 0.75 + d.steer * 0.25), 0, 1) };
}

class Car {
  constructor(spec, o) {
    this.spec = spec; this.name = o.name; this.isPlayer = !!o.isPlayer; this.color = o.color;
    const up = o.up || {}; this.up = up;
    this.mass = spec.mass; this.L2 = spec.len / 2; this.W2 = spec.wid / 2;
    this.a = spec.wb * 0.53; this.b = spec.wb * 0.47; this.t = this.W2 + 0.012; this.h = 0.5; this.r = 0.31;
    this.I = this.mass * (spec.len ** 2 + spec.wid ** 2) / 12 * 1.1;
    this.power = spec.power * 1000 * (1 + 0.12 * (up.engine || 0));
    this.grip = spec.grip * (1 + 0.05 * (up.tyres || 0));
    this.brakeMax = this.mass * G * 1.05 * (1 + 0.12 * (up.brakes || 0));
    this.dfF0 = spec.dfF * (1 + 0.3 * (up.aero || 0)); this.dfR0 = spec.dfR * (1 + 0.3 * (up.aero || 0));
    this.dur = spec.dur * (1 + 0.15 * (up.chassis || 0));
    this.dmg = o.dmg ? JSON.parse(JSON.stringify(o.dmg)) : freshDamage();
    if (!spec.spoiler) this.dmg.parts.spoiler = 0;
    // state
    this.x = 0; this.y = 0; this.hd = 0; this.vx = 0; this.vy = 0; this.w = 0;
    this.steerIn = 0; this.throttle = 0; this.brake = 0; this.reverse = false; this.delta = 0;
    this.axL = 0; this.ayL = 0; this.speed = 0; this.fwdSpeed = 0;
    this.idx = -1; this.laps = -1; this.prog = 0; this.finished = false; this.finishTime = 0; this.wrecked = false;
    this.events = []; this.dmgVer = 0; this.slip = 0; this.scrape = 0;
    const a = this.a, b = this.b, t = this.t;
    this.wheels = [
      { px: a, py: -t, front: true }, { px: a, py: t, front: true },
      { px: -b, py: -t, front: false }, { px: -b, py: t, front: false }];
    const d = spec.drive;
    this.wheels.forEach(w => { w.drive = d === 'A' ? (w.front ? 0.2 : 0.3) : (d === 'F' ? (w.front ? 0.5 : 0) : (w.front ? 0 : 0.5)); w.spin = 0; w.lastSkid = null; w.slip = 0; });
    this.recompute();
    if (o.scene) this.buildMesh(o.scene);
  }

  // ---------- derived effects of damage ----------
  recompute() {
    const d = this.dmg, p = d.parts, s = damageSummary(d);
    this.powerMul = clamp(d.engine, 0, 1) ** 0.7;
    const bonnetUp = p.bonnet > 0 && p.bonnet < 0.5;
    this.cdA = this.spec.cdA * (1 + 0.45 * s.body) + (bonnetUp ? 0.2 : 0) + (p.bumperF <= 0 ? 0.05 : 0) + (p.bumperR <= 0 ? 0.03 : 0) + (p.glass < 0.3 ? 0.04 : 0);
    this.dfF = this.dfF0 * (p.bumperF > 0 ? (p.bumperF < 0.5 ? 0.6 : 1) : 0.3) * (bonnetUp ? 0.5 : 1) * (1 - 0.4 * d.zone.f);
    this.dfR = this.spec.spoiler ? this.dfR0 * (p.spoiler > 0 ? (p.spoiler < 0.5 ? 0.5 : 1) : 0.2) * (1 - 0.4 * d.zone.r) : this.dfR0;
    this.steerMul = 0.55 + 0.45 * clamp(d.steer, 0, 1);
    const off = d.wheels.filter(w => w.off).length;
    const was = this.wrecked;
    this.wrecked = d.engine <= 0 || off >= 2;
    if (this.wrecked && !was) this.events.push({ msg: d.engine <= 0 ? 'Engine destroyed — car wrecked' : 'Too many wheels lost — car wrecked', lvl: 3 });
    this.dmgVer++;
  }

  // ---------- physics ----------
  // ---------- arcade handling: the wheel sets the turn rate, grip pulls the car back in line ----------
  latMu(speed) {
    const d = this.dmg, df = 0.5 * RHO * speed * speed * (this.dfF + this.dfR) / (this.mass * G);
    let punct = 0, off = 0; for (const w of d.wheels) { if (w.off) off++; else if (w.punct) punct++; }
    return this.grip * 1.18 * (1 + df) * (1 - 0.12 * punct - 0.25 * off) * (this.surfMu || 1) * (this.weatherGrip || 1);
  }
  maxYaw(speed) {
    const geo = speed * Math.tan(this.spec.maxSteer * this.steerMul) / this.spec.wb;
    // the wheel can ask for more rotation than the tyres can follow -> the rear steps out (oversteer)
    return Math.min(geo, this.latMu(speed) * G / Math.max(speed, 1) * 1.75);
  }
  step(dt, T) {
    const c = Math.cos(this.hd), s = Math.sin(this.hd);
    let vx = this.vx * c + this.vy * s, vy = -this.vx * s + this.vy * c;
    const speed = Math.hypot(vx, vy), m = this.mass;
    this.speed = speed; this.fwdSpeed = vx;
    // surface under each wheel
    let grass = 0, scrape = 0;
    for (const W of this.wheels) {
      W.wx = this.x + c * W.px - s * W.py; W.wy = this.y + s * W.px + c * W.py;
      W.onGrass = !!(T && this.idx >= 0 && Math.abs(lateralAt(T, this.idx, W.wx, W.wy)) > HW + 0.4);
      if (W.onGrass) grass++;
    }
    this.surfMu = 1 - 0.35 * grass / 4;
    let thr = this.throttle, brk = this.brake;
    if (this.wrecked) { thr = 0; brk = Math.max(brk, 0.15); }
    const mu = this.latMu(speed);
    // longitudinal: engine, brakes, rolling, drag
    const Fmax = m * G * 0.85;
    let Feng;
    if (this.reverse) Feng = vx < -9 ? 0 : -thr * Fmax * 0.4 * this.powerMul;
    else Feng = thr * Math.min(Fmax, this.power * 0.85 * this.powerMul / Math.max(speed, 3));
    if (this.dmg.engine < 0.35 && !this.reverse && Math.random() < (0.35 - this.dmg.engine) * 0.25) Feng *= 0.2;
    const offW = this.dmg.wheels.filter(w => w.off).length, punW = this.dmg.wheels.filter(w => w.punct && !w.off).length;
    const roll = m * G * (0.015 + 0.05 * grass / 4 + 0.03 * punW + 0.25 * offW);
    const Fb = brk * this.brakeMax;
    let Fx = Feng - Math.sign(vx) * (Fb + roll) * clamp(Math.abs(vx) / 0.6, 0, 1) - 0.5 * RHO * this.cdA * vx * Math.abs(vx);
    const axMax = mu * G * (Feng !== 0 && Fb === 0 ? 0.75 : 1.05);
    const ax = clamp(Fx / m, -axMax, axMax);
    vx += ax * dt;
    // steering -> target yaw rate (reverses naturally when backing up)
    const maxSteer = this.spec.maxSteer * this.steerMul;
    const rate = 8 * dt; this.delta += clamp(clamp(this.steerIn, -1, 1) * maxSteer / (1 + speed / 40) - this.delta, -rate, rate);
    let wT = clamp(this.steerIn, -1, 1) * this.maxYaw(speed) * (vx >= 0 ? 1 : -1);
    // damage pulls the car: bent suspension, flat tyres, lost wheels
    let pull = 0;
    this.dmg.wheels.forEach((D, i) => { const W = this.wheels[i], sd = W.py > 0 ? 1 : -1; pull += D.toe * (W.front ? 1.2 : 0.6); if (D.off) pull += sd * 0.16; else if (D.punct) pull += sd * 0.06; });
    wT += pull * Math.min(speed, 30) / 30 * (vx >= 0 ? 1 : -1);
    // gentle, catchable drift at full lock on the power (rear/all-wheel drive)
    const drifting = Math.abs(this.steerIn) > 0.7 && speed > 14 && thr > 0.4 && !this.reverse;
    if (drifting) wT *= 1.3;
    this.spinT = (this.spinT || 0) - dt;
    const spinning = this.spinT > 0;
    this.w += (wT - this.w) * Math.min(1, dt * (spinning ? 1.2 : 11));
    // lateral grip: bleed off sideways velocity, capped by tyre grip (that cap is where slides come from)
    const gripRate = spinning ? 1.0 : drifting ? 1.7 : 6;
    let dvy = -vy * (1 - Math.exp(-gripRate * dt));
    const lim = mu * G * dt * 1.1; dvy = clamp(dvy, -lim, lim);
    vy += dvy;
    // bare hub dragging
    if (offW) { scrape = speed; vx *= 1 - 0.4 * dt * offW; }
    if (speed > 5) vx *= 1 - 0.12 * Math.min(1, Math.abs(vy) / speed) * dt * 3;   // sliding scrubs speed
    if (punW && speed > 8) scrape = Math.max(scrape, speed * 0.3);
    this.vx = vx * c - vy * s; this.vy = vx * s + vy * c;
    this.x += this.vx * dt; this.y += this.vy * dt; this.hd += this.w * dt;
    // for body roll/pitch, skids and sound
    this.axL = ax; this.ayL = vx * this.w;
    const side = Math.abs(vy), sl = side > 1.4 ? Math.min(1, (side - 1.4) / 4) : 0;
    const lock = brk > 0.85 && speed > 12 ? 0.6 : 0;
    this.wheels.forEach((W, i) => {
      W.spin += vx / this.r * dt;
      const D = this.dmg.wheels[i];
      W.slip = D.off ? (speed > 2 ? 1 : 0) : Math.max(W.front ? sl * 0.7 : sl, lock, D.punct && speed > 8 ? 0.5 : 0);
    });
    this.slip = Math.max(sl, lock); this.scrape = scrape;
  }

  toLocal(px, py) { const c = Math.cos(this.hd), s = Math.sin(this.hd), dx = px - this.x, dy = py - this.y; return [dx * c + dy * s, -dx * s + dy * c]; }
  dirLocal(dx, dy) { const c = Math.cos(this.hd), s = Math.sin(this.hd); return [dx * c + dy * s, -dx * s + dy * c]; }
  corners() {
    const c = Math.cos(this.hd), s = Math.sin(this.hd), L = this.L2, W = this.W2;
    return [[L, W], [L, -W], [-L, -W], [-L, W]].map(([px, py]) => [this.x + c * px - s * py, this.y + s * px + c * py, px, py]);
  }

  // ---------- damage ----------
  // world point, world direction of the force on this car, closing speed (m/s)
  impact(wx, wy, fdx, fdy, spd, kind) {
    if (spd < 0.6) return;
    if (spd > 3) this.spinT = Math.max(this.spinT || 0, Math.min(1.0, spd * 0.06));
    const [lx, ly] = this.toLocal(wx, wy); const [dx, dy] = this.dirLocal(fdx, fdy);
    const sev = Math.max(0, spd - 0.6) / this.dur;
    const amt = 0.0095 * sev ** 1.5;                     // ~energy based
    const d = this.dmg, P = d.parts, ev = this.events;
    // zone weights
    const wf = Math.max(0, lx / this.L2), wr = Math.max(0, -lx / this.L2), wrt = Math.max(0, ly / this.W2), wl = Math.max(0, -ly / this.W2);
    const sw = wf + wr + wrt + wl || 1;
    d.zone.f = Math.min(1, d.zone.f + amt * wf / sw); d.zone.r = Math.min(1, d.zone.r + amt * wr / sw);
    d.zone.rt = Math.min(1, d.zone.rt + amt * wrt / sw); d.zone.l = Math.min(1, d.zone.l + amt * wl / sw);
    // mechanicals
    const e0 = d.engine;
    d.engine = Math.max(0, d.engine - amt * 1.15 * (wf / sw) ** 1.3 - (amt > 0.45 ? amt * 0.15 : 0));
    if (e0 > 0.6 && d.engine <= 0.6) ev.push({ msg: 'Radiator damaged — engine losing power', lvl: 2 });
    if (e0 > 0.3 && d.engine <= 0.3 && d.engine > 0) ev.push({ msg: 'Engine overheating!', lvl: 3 });
    const s0 = d.steer;
    d.steer = Math.max(0, d.steer - amt * 0.6 * (wf / sw) * (Math.abs(ly) > this.W2 * 0.4 ? 1.4 : 0.6));
    if (s0 > 0.6 && d.steer <= 0.6) ev.push({ msg: 'Steering rack bent', lvl: 2 });
    // body parts
    const parts = this.partDefs;
    for (const k in parts) {
      if (P[k] <= 0) continue;
      const pd = parts[k], dist = Math.hypot(lx - pd.x, ly - pd.z), R = pd.r + Math.min(amt * 1.5, 0.8);
      if (dist > R) continue;
      const h0 = P[k];
      P[k] = Math.max(0, P[k] - amt * pd.weak * (1 - dist / R * 0.6) - (sev > 3 && pd.weak > 6 ? 0.08 : 0));
      if (P[k] <= 0) { this.detachPart(k); ev.push({ msg: pd.label + (k.startsWith('light') ? ' smashed' : ' torn off'), lvl: 2 }); }
      else if (h0 >= 0.5 && P[k] < 0.5) ev.push({ msg: pd.label + (k === 'bonnet' ? ' popped open' : k.startsWith('light') ? ' cracked' : ' hanging loose'), lvl: 1 });
    }
    if (amt > 0.1 && (wf > 0.45 || kind === 'roll')) {
      const g0 = P.glass; P.glass = Math.max(0, P.glass - amt * 0.9);
      if (g0 > 0.75 && P.glass <= 0.75) { ev.push({ msg: 'Windscreen cracked', lvl: 1 }); if (typeof Sound !== 'undefined') Sound.glass(this); }
      if (g0 > 0.12 && P.glass <= 0.12) { ev.push({ msg: 'Windscreen shattered', lvl: 2 }); if (typeof Sound !== 'undefined') Sound.glass(this); if (typeof FX !== 'undefined') FX.shards(this, this.a - 0.6, 0, 26); }
    }
    if (amt > 0.2 && typeof FX !== 'undefined') FX.shards(this, lx, ly, Math.min(18, Math.round(amt * 20)));
    // wheels & suspension
    this.wheels.forEach((W, i) => {
      const D = d.wheels[i]; if (D.off) return;
      const dist = Math.hypot(lx - W.px, ly - W.py); if (dist > 1.05) return;
      const f = 1 - dist / 1.05, hit = amt * 2.4 * f;
      D.hp = Math.max(0, D.hp - hit);
      D.toe = clamp(D.toe + Math.sign(dy || 1) * (W.front ? 1 : -1) * amt * 0.09 * f, -0.12, 0.12);
      if (!D.punct && (hit > 0.08 && Math.random() < hit * 1.4 || D.hp < 0.45)) { D.punct = true; if (typeof Sound !== 'undefined') Sound.pop(this); ev.push({ msg: 'Puncture — ' + WHEEL_NAMES[i] + ' tyre', lvl: 2 }); }
      if (D.hp <= 0.12 || hit > 0.6) { D.off = true; D.punct = true; this.detachWheel(i); if (typeof Sound !== 'undefined') Sound.clank(this); ev.push({ msg: 'Lost the ' + WHEEL_NAMES[i] + ' wheel!', lvl: 3 }); }
      else if (Math.abs(D.toe) > 0.03 && hit > 0.03) ev.push({ msg: 'Suspension bent — car pulling', lvl: 1, once: 'toe' + i });
    });
    // mesh: dents + paint scuffs on every deformable surface
    if (this.mesh) {
      const depth = Math.min(amt * 1.05 + 0.008, 0.24), rad = 0.32 + Math.min(amt * 1.7, 0.8), sc = clamp(0.3 + amt * 4, 0, 1);
      for (const e of this.deformables) this.deformMesh(e, lx, ly, dx, dy, depth, rad, sc);
      if (typeof FX !== 'undefined') FX.spark(wx, wy, 0.6, Math.min(40, 4 + sev * 3), this.vx, this.vy);
    }
    if (typeof FX !== 'undefined' && FX.sc) FX.crash(sev, this);
    this.recompute(); this.syncVisuals();
  }
  scuff(wx, wy, amount) {
    if (!this.mesh) return;
    const [lx, ly] = this.toLocal(wx, wy);
    (this.pendingScuff || (this.pendingScuff = [])).push([lx, ly, amount]);
  }

  // ---------- mesh ----------
  buildMesh(scene) {
    const root = new THREE.Group(), body = new THREE.Group();
    root.add(body); this.mesh = root; this.bodyGroup = body;
    const M = buildCarModel(this);
    this.model = M;
    body.add(M.body);
    if (M.mech) { body.add(M.mech); M.mech.visible = false; }
    // shadows come from a cheap invisible proxy (layer 1 is seen only by the sun's shadow camera), not the full mesh
    const pg = new THREE.BoxGeometry(this.L2 * 2 - 0.1, 0.52, this.W2 * 2); pg.translate(0, 0.5, 0);
    const cg = new THREE.BoxGeometry((this.L2 * 2) * 0.42, 0.5, this.W2 * 1.62); cg.translate(-0.15, 1.05, 0);
    const proxyGeo = new THREE.BufferGeometry(), pa = [...pg.toNonIndexed().attributes.position.array, ...cg.toNonIndexed().attributes.position.array];
    proxyGeo.setAttribute('position', new THREE.Float32BufferAttribute(pa, 3));
    const proxy = new THREE.Mesh(proxyGeo, Car.proxyMat || (Car.proxyMat = new THREE.MeshBasicMaterial())); proxy.castShadow = true; proxy.layers.set(1); body.add(proxy);
    this.deformables = [{ key: 'b', geo: M.bodyGeo, mesh: M.body }];
    M.decals.forEach((d, i) => { body.add(d); this.deformables.push({ key: 'n' + i, geo: d.geometry, mesh: d, decal: true }); });
    this.partDefs = {
      bumperF: { x: this.L2, z: 0, r: 1.0, weak: 6, label: PART_LABELS.bumperF },
      bumperR: { x: -this.L2, z: 0, r: 1.0, weak: 6, label: PART_LABELS.bumperR },
      bonnet: { x: this.L2 * 0.6, z: 0, r: 1.1, weak: 3.2, label: PART_LABELS.bonnet },
      spoiler: { x: -this.L2 + 0.25, z: 0, r: 0.9, weak: 5, label: PART_LABELS.spoiler },
      mirrorL: { x: this.a - 0.5, z: -this.W2 - 0.12, r: 0.55, weak: 14, label: PART_LABELS.mirrorL },
      mirrorR: { x: this.a - 0.5, z: this.W2 + 0.12, r: 0.55, weak: 14, label: PART_LABELS.mirrorR },
      lightFL: { x: this.L2, z: -this.W2 * 0.62, r: 0.5, weak: 12, label: PART_LABELS.lightFL },
      lightFR: { x: this.L2, z: this.W2 * 0.62, r: 0.5, weak: 12, label: PART_LABELS.lightFR },
      lightRL: { x: -this.L2, z: -this.W2 * 0.6, r: 0.5, weak: 12, label: PART_LABELS.lightRL },
      lightRR: { x: -this.L2, z: this.W2 * 0.6, r: 0.5, weak: 12, label: PART_LABELS.lightRR },
    };
    this.partMesh = M.parts; this.lightMats = M.lightMats;
    for (const [k, key, bk] of [['bonnet', 'bo', 1.7], ['bumperF', 'bf', 0.5], ['bumperR', 'br', 0.5]]) { const p = M.parts[k]; this.deformables.push({ key, geo: p.geometry, mesh: p, off: p.position.clone(), buckle: bk }); }
    for (const k in M.parts) { const p = M.parts[k]; p.userData.home = p.position.clone(); body.add(p); }
    this.wheelMesh = M.wheels.map(w => { root.add(w.steer); return w.steer; });
    // runtime damage buffers, restored from save (sparse) when present
    this.disp = {}; this.scuffA = {};
    const sd = this.dmg.deform || {}, ss = this.dmg.scuff || {};
    for (const e of this.deformables) {
      const n = e.geo.attributes.position.count;
      const D = this.disp[e.key] = new Float32Array(n * 3), S = this.scuffA[e.key] = new Float32Array(n);
      const src = sd[e.key], ssrc = ss[e.key];
      if (src && !Array.isArray(src) && src.n === n) for (const i in src.v) { const v = src.v[i]; D[i * 3] = v[0]; D[i * 3 + 1] = v[1]; D[i * 3 + 2] = v[2]; }
      if (ssrc && !Array.isArray(ssrc) && ssrc.n === n) for (const i in ssrc.v) S[i] = ssrc.v[i];
      this.applyDisp(e); this.recolor(e);
    }
    for (const k in this.partMesh) if (this.dmg.parts[k] <= 0) this.partMesh[k].visible = false;
    this.wheelMesh.forEach((g, i) => { if (this.dmg.wheels[i].off) g.visible = false; });
    this.syncVisuals();
    scene.add(root);
  }
  applyDisp(e) {
    const pos = e.geo.attributes.position, base = e.geo.userData.base, D = this.disp[e.key];
    let any = false;
    for (let i = 0; i < D.length; i++) if (D[i] !== 0) { any = true; break; }
    if (!any) return;
    for (let i = 0; i < pos.count; i++) pos.setXYZ(i, base[i * 3] + D[i * 3], base[i * 3 + 1] + D[i * 3 + 1], base[i * 3 + 2] + D[i * 3 + 2]);
    pos.needsUpdate = true; smoothNormals(e.geo);
  }
  deformMesh(e, lx, ly, dx, dy, depth, rad, scuffAmt, noRecolor) {
    const g = e.geo, pos = g.attributes.position, base = g.userData.base, D = this.disp[e.key], S = this.scuffA[e.key];
    const dl = Math.hypot(dx, dy) || 1, ux = dx / dl, uz = dy / dl;
    let moved = false;
    const o = e.off || { x: 0, y: 0, z: 0 }, buck = e.buckle == null ? 0.7 : e.buckle, axial = Math.abs(ux), seed = (this.impN = (this.impN || 0) + 1) * 17.31;
    const rnd = (i, k = 0) => { const v = Math.sin(base[i * 3] * 127.1 + base[i * 3 + 1] * 311.7 + base[i * 3 + 2] * 74.7 + seed + k * 19.19) * 43758.5453; return v - Math.floor(v); };
    const lam = 0.17 + (seed % 7) * 0.006;                       // fold pitch for this hit
    // only visit vertices in x-slices the dent can reach (bins built once per geometry)
    let B = g.userData.xbins;
    if (!B) { const w = 0.25, ox = (e.off ? e.off.x : 0); let x0 = 1e9, x1 = -1e9; for (let i = 0; i < pos.count; i++) { const v = base[i * 3] + ox; x0 = Math.min(x0, v); x1 = Math.max(x1, v); }
      const nb = Math.ceil((x1 - x0) / w) + 1, lists = Array.from({ length: nb }, () => []); for (let i = 0; i < pos.count; i++) lists[Math.floor((base[i * 3] + ox - x0) / w)].push(i);
      B = g.userData.xbins = { x0, w, lists: lists.map(l => Int32Array.from(l)) }; }
    const flags = e.flags || (e.flags = new Uint8Array(pos.count));
    const b0 = Math.max(0, Math.floor((lx - rad - 0.45 - B.x0) / B.w)), b1 = Math.min(B.lists.length - 1, Math.floor((lx + rad + 0.45 - B.x0) / B.w));
    for (let bi = b0; bi <= b1; bi++) for (const i of B.lists[bi]) {
      const x = base[i * 3] + D[i * 3] + o.x, y = base[i * 3 + 1] + D[i * 3 + 1] + o.y, z = base[i * 3 + 2] + D[i * 3 + 2] + o.z;
      const dist = Math.hypot(x - lx, z - ly);
      if (dist >= rad) continue;
      const q = dist / rad, plate = clamp((1 - q) / 0.45, 0, 1), hf = clamp(1.1 - Math.abs(y - 0.5) * 0.8, 0.3, 1.1), f = plate * hf;
      if (depth > 0) {
        // sheet steel: pushed back as a stiff plate, the excess length buckling into sharp folds (not a soft clay bowl)
        const u = (x - lx) * ux + (z - ly) * uz, tri = 1 - Math.abs(2 * (((u / lam) % 1 + 1) % 1) - 1);
        let ox = D[i * 3] + ux * depth * f, oz = D[i * 3 + 2] + uz * depth * f, oy = D[i * 3 + 1];
        if (y > 0.62 && axial > 0.35) oy += depth * buck * 0.45 * axial * plate * (0.2 + 0.8 * tri) * (0.85 + 0.3 * rnd(i));          // bonnet / boot ridges
        else oy -= depth * f * 0.06;
        if (axial > 0.45 && Math.abs(z) > this.W2 * 0.7 && y < 0.98) oz += Math.sign(z) * depth * 0.32 * f * (tri * 2 - 1);      // concertina sides
        if (axial < 0.45 && Math.abs(z) > this.W2 * 0.7) ox += depth * 0.18 * f * (tri * 2 - 1) * Math.sign(ux || 1);            // side hit: panel creases
        // crumpled-metal facets: small deterministic kinks, identical for coincident vertices so the skin never tears
        const jit = depth * f * 0.035; ox += (rnd(i) - 0.5) * jit; oz += (rnd(i, 1) - 0.5) * jit; oy += (rnd(i, 2) - 0.5) * jit * 0.6;
        const mag = Math.hypot(ox, oz); if (mag > 0.38) { ox *= 0.38 / mag; oz *= 0.38 / mag; }
        D[i * 3] = ox; D[i * 3 + 1] = clamp(oy, -0.1, 0.12); D[i * 3 + 2] = oz;
        pos.setXYZ(i, base[i * 3] + ox, base[i * 3 + 1] + D[i * 3 + 1], base[i * 3 + 2] + oz); moved = true; flags[i] = 1;
      }
      // paint damage concentrates at the contact height; glass only cracks on real hits
      const hs = clamp(1.3 - Math.abs(y - 0.48) * 1.5, 0.12, 1);
      S[i] = Math.min(1, S[i] + scuffAmt * 0.75 * plate * plate * hs * (0.8 + 0.4 * rnd(i, 3)));
    }
    if (moved) { pos.needsUpdate = true; e.dirty = true; }
    if (!noRecolor) this.recolor(e);
  }
  // damage mask for the shader (scratches, primer, bare metal, cracked glass); paint colours stay untouched
  recolor(e) {
    if (e.decal) { const s = this.scuffA[e.key]; let m = 0; for (let i = 0; i < s.length; i++) m = Math.max(m, s[i]); e.mesh.material.color.setScalar(1 - m * 0.12); return; }
    const a = e.geo.attributes.aDmg; if (!a) return;
    a.array.set(this.scuffA[e.key]); a.needsUpdate = true;
  }
  detachPart(k) {
    const m = this.partMesh && this.partMesh[k]; if (!m || !m.visible) return;
    if (typeof FX !== 'undefined') FX.debris(m, this, 0.6);
    m.visible = false;
  }
  detachWheel(i) {
    const g = this.wheelMesh && this.wheelMesh[i]; if (!g || !g.visible) return;
    if (typeof FX !== 'undefined') FX.debris(g, this, 1.0, true);
    g.visible = false;
  }
  syncVisuals() {
    if (!this.mesh) return;
    const P = this.dmg.parts, pm = this.partMesh;
    const hang = (k, rx, rz, dy) => { const m = pm[k]; if (!m || P[k] <= 0) return; const h = P[k] < 0.5; m.rotation.x = h ? rx : 0; m.rotation.z = h ? rz : 0; m.position.y = m.userData.home.y - (h ? dy : 0); };
    if (pm.bonnet && P.bonnet > 0) pm.bonnet.rotation.z = P.bonnet < 0.5 ? 0.5 : 0;
    hang('bumperF', 0.28, -0.12, 0.1); hang('bumperR', -0.28, 0.12, 0.1); hang('spoiler', 0.4, 0.15, 0.02);
    hang('mirrorL', 0.6, 0, 0.05); hang('mirrorR', -0.6, 0, 0.05);
    for (const k in this.lightMats) { const L = this.lightMats[k]; L.mat.color.set(P[k] < 0.5 ? 0x2a2a2a : L.on); }
    let roll = 0, pitch = 0, drop = 0;
    this.dmg.wheels.forEach((D, i) => {
      const W = this.wheels[i], w = this.model.wheels[i];
      if (D.off) { roll += (W.py > 0 ? 1 : -1) * 0.07; pitch += (W.front ? -1 : 1) * 0.05; drop += 0.1; return; }
      w.squash.scale.y = 1; w.squash.position.y = D.punct ? -0.04 : 0;   // flat tyre: wheel stays round, sits lower
      if (D.punct) { roll += (W.py > 0 ? 1 : -1) * 0.02; drop += 0.02; }
    });
    this.tilt = { roll, pitch, drop };
    // mechanicals are only drawn once damage exposes them (bonnet open/gone, bumper or wheel gone)
    if (this.model.mech) this.model.mech.visible = !!this.showMech || P.bonnet < 0.5 || P.bumperF <= 0 || P.bumperR <= 0 || this.dmg.wheels.some(w => w.off);
    if (this.model && this.model.litMat.userData.u) this.model.litMat.userData.u.uGlass.value = clamp((1 - P.glass) * 1.25, 0, 1);
  }
  render(alpha = 1) {
    if (!this.mesh) return;
    this.frameN = (this.frameN || 0) + 1;
    // dented panels: recompute shading a moment later, spread out so a crash never hitches a frame
    if (this.deformables && this.frameN % 2 === 0) for (const e of this.deformables) if (e.dirty) { e.dirty = false; if (e.flags) smoothNormalsPartial(e.geo, e.flags); else smoothNormals(e.geo); break; }
    if (this.pendingScuff && this.pendingScuff.length && this.frameN % 5 === 0) {
      for (const [lx, ly, a] of this.pendingScuff) for (const e of this.deformables) if (e.mesh.visible) this.deformMesh(e, lx, ly, 0, 0, 0, 0.5, a, true);
      this.pendingScuff.length = 0; for (const e of this.deformables) this.recolor(e);
    }
    const px = this.px ?? this.x, py = this.py ?? this.y, ph = this.phd ?? this.hd;
    let dh = this.hd - ph; dh = Math.atan2(Math.sin(dh), Math.cos(dh));
    this.ix = px + (this.x - px) * alpha; this.iy = py + (this.y - py) * alpha;
    this.mesh.position.set(this.ix, 0, this.iy); this.mesh.rotation.y = -(ph + dh * alpha);
    // lights: brake flare, tail/head lamps, glows and reflections
    const P = this.dmg.parts, braking = this.brake > 0.15 && this.speed > 0.4 && !this.wrecked, on = this.lightsOn && !this.wrecked;
    for (const k of ['lightRL', 'lightRR', 'lightFL', 'lightFR']) {
      const L = this.lightMats && this.lightMats[k]; if (!L) continue;
      const ok = P[k] >= 0.5, rear = k[5] === 'R';
      if (!ok) L.mat.color.set(0x2a2a2a);
      else { L.mat.color.set(L.on); L.mat.color.multiplyScalar(rear ? (braking ? 5 : on ? 2 : 1) : (on ? 4.5 : 1.1)); }
    }
    const R = this.lightRig;
    if (R) {
      R.tail.forEach((s, i) => { const ok = P[i ? 'lightRR' : 'lightRL'] >= 0.5; s.material.opacity = !ok ? 0 : braking ? 1 : on ? 0.45 : 0; s.visible = s.material.opacity > 0; const sc = braking ? 1.8 : 1; s.scale.set(1.4 * sc, 0.9 * sc, 1); });
      const hk = side => P[side < 0 ? 'lightFL' : 'lightFR'] >= 0.5 && on, dk = this.dark ?? 1;
      R.head.forEach(s => { s.material.opacity = hk(s.userData.side) ? 0.35 + 0.65 * dk : 0; s.visible = s.material.opacity > 0; });
      R.beams.forEach(b => { b.visible = hk(b.userData.side); });
      R.cones.forEach(c => { c.visible = hk(c.userData.side); });
      if (R.refl.length) {
        // wet road: each lamp mirrored as a streak that stretches towards the (fixed) camera
        const hd = this.phd != null ? this.phd + (this.hd - this.phd) * alpha : this.hd, cs = Math.cos(hd), sn = Math.sin(hd);
        for (const r of R.refl) {
          const lit = r.userData.tail ? (P[r.userData.side < 0 ? 'lightRL' : 'lightRR'] >= 0.5 && (braking || on)) : hk(r.userData.side);
          r.visible = lit; if (!lit) continue;
          const lx = r.userData.lx, lz = r.userData.lz, wx = this.ix + cs * lx - sn * lz, wz = this.iy + sn * lx + cs * lz, len = r.userData.len;
          r.position.set(wx, 0.04, wz + len * 0.42); r.material.opacity = r.userData.k * (r.userData.tail && braking ? 1.6 : 1);
        }
      }
      if (this.spot) this.spot.intensity = this.spotI * ((P.lightFL >= 0.5) + (P.lightFR >= 0.5)) / 2 * (on ? 1 : 0);
    }
    const t = this.tilt || { roll: 0, pitch: 0, drop: 0 };
    this.bodyGroup.rotation.x = t.roll - clamp(this.ayL, -14, 14) * 0.005;
    this.bodyGroup.rotation.z = t.pitch + clamp(this.axL, -14, 14) * 0.0035;
    this.bodyGroup.position.y = -t.drop;
    this.model.wheels.forEach((w, i) => {
      const W = this.wheels[i], D = this.dmg.wheels[i];
      w.steer.rotation.y = -((W.front ? this.delta : 0) + D.toe);
      w.spin.rotation.z = -W.spin;
    });
  }
  serializeDamage() {
    const d = this.dmg, deform = {}, scuff = {};
    if (this.deformables) for (const e of this.deformables) {
      const D = this.disp[e.key], S = this.scuffA[e.key], n = S.length, dv = {}, sv = {};
      for (let i = 0; i < n; i++) {
        if (D[i * 3] || D[i * 3 + 1] || D[i * 3 + 2]) dv[i] = [+D[i * 3].toFixed(3), +D[i * 3 + 1].toFixed(3), +D[i * 3 + 2].toFixed(3)];
        if (S[i] > 0.01) sv[i] = +S[i].toFixed(2);
      }
      deform[e.key] = { n, v: dv }; scuff[e.key] = { n, v: sv };
    }
    return { zone: d.zone, engine: d.engine, steer: d.steer, parts: d.parts, wheels: d.wheels, deform, scuff };
  }
}

// ---------- collisions ----------
function wallCollide(car, T, dt) {
  const c = Math.cos(car.hd), s = Math.sin(car.hd), L = car.L2, W = car.W2;
  const pts = [[L, W], [L, -W], [-L, -W], [-L, W], [0, W], [0, -W]];
  for (const [px, py] of pts) {
    const wx = car.x + c * px - s * py, wy = car.y + s * px + c * py;
    const i = nearestIdx(T, wx, wy, car.idx, 10);
    const d = lateralAt(T, i, wx, wy);
    if (Math.abs(d) <= WALL) continue;
    const pen = Math.abs(d) - WALL, sg = d > 0 ? -1 : 1, nx = T.nx[i] * sg, ny = T.ny[i] * sg;
    const rx = wx - car.x, ry = wy - car.y;
    const vpx = car.vx - car.w * ry, vpy = car.vy + car.w * rx;
    const vn = vpx * nx + vpy * ny;
    car.x += nx * pen; car.y += ny * pen;
    if (vn >= 0) continue;
    const rn = rx * ny - ry * nx, im = 1 / car.mass + rn * rn / car.I;
    const j = -(1 + 0.22) * vn / im;
    car.vx += j * nx / car.mass; car.vy += j * ny / car.mass; car.w += rn * j / car.I;
    const tx = -ny, ty = nx, vt = vpx * tx + vpy * ty, rt = rx * ty - ry * tx;
    let jt = -vt / (1 / car.mass + rt * rt / car.I); jt = clamp(jt, -0.45 * j, 0.45 * j);
    car.vx += jt * tx / car.mass; car.vy += jt * ty / car.mass; car.w += rt * jt / car.I;
    if (-vn > 3) car.wallHits = (car.wallHits || 0) + 1;
    if (-vn > 1.2) car.impact(wx, wy, nx, ny, -vn, 'wall');
    else if (Math.abs(vt) > 3) { car.scuff(wx, wy, Math.min(0.25, Math.abs(vt) * dt * 0.6)); if (typeof FX !== 'undefined') FX.spark(wx, wy, 0.4, 1, car.vx, car.vy); }
  }
}

function carCollide(A, B) {
  const dx = B.x - A.x, dy = B.y - A.y;
  if (dx * dx + dy * dy > 40) return;
  const ca = A.corners(), cb = B.corners();
  const axes = [[Math.cos(A.hd), Math.sin(A.hd)], [-Math.sin(A.hd), Math.cos(A.hd)], [Math.cos(B.hd), Math.sin(B.hd)], [-Math.sin(B.hd), Math.cos(B.hd)]];
  let minO = Infinity, n = null;
  for (const [ax, ay] of axes) {
    let a0 = Infinity, a1 = -Infinity, b0 = Infinity, b1 = -Infinity;
    for (const p of ca) { const v = p[0] * ax + p[1] * ay; a0 = Math.min(a0, v); a1 = Math.max(a1, v); }
    for (const p of cb) { const v = p[0] * ax + p[1] * ay; b0 = Math.min(b0, v); b1 = Math.max(b1, v); }
    const o = Math.min(a1, b1) - Math.max(a0, b0);
    if (o <= 0) return;
    if (o < minO) { minO = o; n = [ax, ay]; }
  }
  if (n[0] * dx + n[1] * dy < 0) n = [-n[0], -n[1]];
  let px = 0, py = 0, cnt = 0;
  const inside = (car, x, y) => { const [lx, ly] = car.toLocal(x, y); return Math.abs(lx) <= car.L2 + 0.02 && Math.abs(ly) <= car.W2 + 0.02; };
  for (const p of ca) if (inside(B, p[0], p[1])) { px += p[0]; py += p[1]; cnt++; }
  for (const p of cb) if (inside(A, p[0], p[1])) { px += p[0]; py += p[1]; cnt++; }
  if (cnt) { px /= cnt; py /= cnt; } else { px = (A.x + B.x) / 2; py = (A.y + B.y) / 2; }
  const [nx, ny] = n;
  const tm = A.mass + B.mass;
  A.x -= nx * minO * B.mass / tm; A.y -= ny * minO * B.mass / tm; B.x += nx * minO * A.mass / tm; B.y += ny * minO * A.mass / tm;
  const rax = px - A.x, ray = py - A.y, rbx = px - B.x, rby = py - B.y;
  const vax = A.vx - A.w * ray, vay = A.vy + A.w * rax, vbx = B.vx - B.w * rby, vby = B.vy + B.w * rbx;
  const rvx = vbx - vax, rvy = vby - vay, vn = rvx * nx + rvy * ny;
  if (vn >= 0) return;
  const ran = rax * ny - ray * nx, rbn = rbx * ny - rby * nx;
  const j = -(1 + 0.15) * vn / (1 / A.mass + 1 / B.mass + ran * ran / A.I + rbn * rbn / B.I);
  A.vx -= j * nx / A.mass; A.vy -= j * ny / A.mass; A.w -= ran * j / A.I;
  B.vx += j * nx / B.mass; B.vy += j * ny / B.mass; B.w += rbn * j / B.I;
  const tx = -ny, ty = nx, vt = rvx * tx + rvy * ty, rat = rax * ty - ray * tx, rbt = rbx * ty - rby * tx;
  let jt = -vt / (1 / A.mass + 1 / B.mass + rat * rat / A.I + rbt * rbt / B.I); jt = clamp(jt, -0.35 * j, 0.35 * j);
  A.vx -= jt * tx / A.mass; A.vy -= jt * ty / A.mass; A.w -= rat * jt / A.I;
  B.vx += jt * tx / B.mass; B.vy += jt * ty / B.mass; B.w += rbt * jt / B.I;
  const sp = -vn;
  if (sp > 1.0) { A.impact(px, py, -nx, -ny, sp * 0.82, 'car'); B.impact(px, py, nx, ny, sp * 0.82, 'car'); }
  else { A.scuff(px, py, 0.08); B.scuff(px, py, 0.08); }
}
