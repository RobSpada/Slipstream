// ===== AI driver: racing line, braking profile, overtaking, recovery =====
class AIDriver {
  constructor(car, T, skill) {
    this.car = car; this.T = T; this.skill = skill;
    this.base = (Math.random() - 0.5) * 0.7; this.offset = this.base; this.want = this.base;
    this.stuck = 0; this.revT = 0; this.revSteer = 0; this.noise = 0; this.noiseT = 0;
    this.profile = this.buildProfile();
  }
  buildProfile() {
    const c = this.car, T = this.T, N = T.N, v = new Float32Array(N);
    // corner speed from the car's real grip at that speed (aero, weather, tyres), with a skill-based margin
    const f = 0.8 + 0.1 * this.skill;
    for (let i = 0; i < N; i++) {
      const R = T.lineRadius[i]; let s = 30;
      for (let it = 0; it < 5; it++) s = Math.min(95, Math.sqrt(f * c.latMu(s) * G * R));
      v[i] = s;
    }
    const dec = c.latMu(15) * G * 0.72;
    for (let p = 0; p < 2; p++) for (let i = N - 1; i >= 0; i--) { const nx = v[(i + 1) % N]; v[i] = Math.min(v[i], Math.sqrt(nx * nx + 2 * dec * T.ds)); }
    return v;
  }
  update(dt, cars, raceTime) {
    const c = this.car, T = this.T, N = T.N;
    if (c.wrecked) { c.throttle = 0; c.brake = 1; c.steerIn = 0; return; }
    const sp = c.speed, i = c.idx;
    if (this.revT > 0) { this.revT -= dt; c.reverse = true; c.throttle = 0.7; c.brake = 0; c.steerIn = -this.revSteer; return; }
    c.reverse = false;
    const fx = Math.cos(c.hd), fy = Math.sin(c.hd);
    const along = fx * T.tx[i] + fy * T.ty[i];
    if (raceTime > 2 && sp < 1.2) this.stuck += dt; else this.stuck = Math.max(0, this.stuck - dt * 0.5);
    if (this.stuck > 1.4 || (along < -0.3 && sp < 5 && raceTime > 2)) {
      this.stuck = 0; this.revT = 1.4;
      this.revSteer = (fx * T.ty[i] - fy * T.tx[i]) > 0 ? 1 : -1; return;
    }
    // traffic: nearest car ahead we're closing on, plus cars alongside
    let blocker = null, bd = 1e9, push = 0, yieldTo = false;
    const myLat = lateralAt(T, i, c.x, c.y);
    for (const o of cars) {
      if (o === c) continue;
      let dd = (o.prog - c.prog); if (dd > N / 2) dd -= N; if (dd < -N / 2) dd += N;
      dd *= T.ds;
      if (dd < -6 || dd > 30) continue;
      const oLat = lateralAt(T, o.idx, o.x, o.y), gap = myLat - oLat;
      if (Math.abs(dd) < 6 && Math.abs(gap) < 2.7) { push += Math.sign(gap || (c.prog % 2 ? 1 : -1)) * (2.7 - Math.abs(gap)); if (dd > 1) yieldTo = true; }
      if (dd > 0 && Math.abs(gap) < 3.0 && dd < bd) { bd = dd; blocker = { o, oLat, dd }; }
    }
    if (blocker && (sp > blocker.o.speed - 1 || blocker.o.wrecked)) {
      const lim = HW - 1.3, ol = blocker.oLat;
      const side = (ol > T.line[i] ? -1 : 1);
      let tgt = ol + side * 3.2;
      if (Math.abs(tgt) > lim) tgt = ol - side * 3.2;
      this.want = clamp(tgt, -lim, lim) - T.line[i];
    } else this.want = this.base;
    this.want += push * 1.2;
    this.offset += clamp(this.want - this.offset, -2.5 * dt, 2.5 * dt);
    // look-ahead target
    // path tracking (Stanley-style): steer from the line's own curvature (previewed to beat the yaw lag), plus heading
    // error to the line's direction and a gentle lateral correction. No look-ahead chord, so it never cuts in early.
    let li = this.li ?? i, bd2 = 1e18; for (let k = -6; k <= 10; k++) { const q = (li + k + N) % N, d2 = (T.lx[q] - c.x) ** 2 + (T.ly[q] - c.y) ** 2; if (d2 < bd2) { bd2 = d2; this.li = q; } }
    if (bd2 > 400) this.li = i; li = this.li;
    const lat = clamp(T.line[li] + this.offset, -(HW - 1.1), HW - 1.1);
    const tx = T.x[li] + T.nx[li] * lat, ty = T.y[li] + T.ny[li] * lat, lhd = T.lhd[(li + Math.round(sp * 0.08 / T.ds)) % N];
    const e = (tx - c.x) * -Math.sin(lhd) + (ty - c.y) * Math.cos(lhd);
    let he = lhd + Math.atan(2.4 * e / (sp + 6)) - c.hd; he = Math.atan2(Math.sin(he), Math.cos(he));
    const kff = T.lineK[(li + Math.round(sp * 0.22 / T.ds)) % N];
    const wantYaw = Math.max(c.fwdSpeed, 2) * kff + 3.2 * he;
    this.noiseT -= dt; if (this.noiseT < 0) { this.noiseT = 0.4 + Math.random(); this.noise = (Math.random() - 0.5) * (1 - this.skill) * 0.9; }
    // counter-steer into slides: steer toward where the car is actually travelling
    const vxL = c.vx * fx + c.vy * fy, vyL = -c.vx * fy + c.vy * fx, beta = sp > 4 ? Math.atan2(vyL, Math.abs(vxL)) : 0;
    const gripYaw = c.latMu(sp) * G / Math.max(sp, 1) * 1.1;
    c.steerIn = clamp(clamp(wantYaw, -gripYaw, gripYaw) / Math.max(c.maxYaw(sp), 0.05) + this.noise, -1, 1);
    // speed control
    let vt = this.profile[(i + 2) % N];
    if (c.dmg.wheels.some(w => w.punct)) vt *= 0.85;
    vt *= 0.9 + 0.1 * c.steerMul;
    if (blocker && blocker.dd < 22) vt = Math.min(vt, blocker.o.speed + Math.max(0, blocker.dd - 8) * 0.6);
    if (yieldTo) vt *= 0.97;
    // running wide of the line in a corner: lift until the nose comes back in
    const kNow = T.lineK[i], errOut = -(myLat - (T.line[i] + this.offset)) * Math.sign(kNow || 1);
    if (Math.abs(kNow) > 1 / 200 && errOut > 0.6) vt *= 1 - Math.min(0.25, (errOut - 0.6) * 0.12);
    if (sp < vt) { c.throttle = Math.abs(beta) > 0.14 ? 0.3 : c.slip > 0.6 ? 0.55 : 1; c.brake = 0; }
    else if (sp > vt + 1.2) { c.throttle = 0; c.brake = clamp((sp - vt) / 6, 0.2, 1); }
    else { c.throttle = 0.35; c.brake = 0; }
  }
}
