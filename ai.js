// ===== AI driver: racing line, braking profile, overtaking, recovery =====
class AIDriver {
  constructor(car, T, skill) {
    this.car = car; this.T = T; this.skill = skill;
    this.base = (Math.random() - 0.5) * 1.6; this.offset = this.base; this.want = this.base;
    this.stuck = 0; this.revT = 0; this.revSteer = 0; this.noise = 0; this.noiseT = 0;
    this.profile = this.buildProfile();
  }
  buildProfile() {
    const c = this.car, T = this.T, N = T.N, v = new Float32Array(N);
    const mu = c.grip * 1.18 * 0.9 * this.skill;
    for (let i = 0; i < N; i++) {
      const R = T.lineRadius[i];
      const k = mu * 0.5 * RHO * (c.dfF0 + c.dfR0) * R / c.mass;
      v[i] = Math.min(95, Math.sqrt(mu * G * R / Math.max(0.08, 1 - k)));
    }
    const dec = mu * G * 0.7;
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
    const la = 7 + sp * 0.42, j = (i + Math.round(la / T.ds)) % N;
    const lat = clamp(T.line[j] + this.offset, -(HW - 1.2), HW - 1.2);
    const tx = T.x[j] + T.nx[j] * lat, ty = T.y[j] + T.ny[j] * lat;
    const dx = tx - c.x, dy = ty - c.y;
    const lx = dx * fx + dy * fy, ly = -dx * fy + dy * fx;
    const ang = Math.atan2(ly, lx);
    const wantYaw = 2 * Math.sin(ang) / Math.max(la, 1) * Math.max(c.fwdSpeed, 2);   // pure pursuit -> yaw rate
    this.noiseT -= dt; if (this.noiseT < 0) { this.noiseT = 0.4 + Math.random(); this.noise = (Math.random() - 0.5) * (1 - this.skill) * 0.9; }
    // counter-steer into slides: steer toward where the car is actually travelling
    const vxL = c.vx * fx + c.vy * fy, vyL = -c.vx * fy + c.vy * fx, beta = sp > 4 ? Math.atan2(vyL, Math.abs(vxL)) : 0;
    const gripYaw = c.latMu(sp) * G / Math.max(sp, 1) * 1.0;
    c.steerIn = clamp(clamp(wantYaw, -gripYaw, gripYaw) / Math.max(c.maxYaw(sp), 0.05) + this.noise, -1, 1);
    // speed control
    let vt = this.profile[(i + 2) % N];
    if (c.dmg.wheels.some(w => w.punct)) vt *= 0.85;
    vt *= 0.9 + 0.1 * c.steerMul;
    if (blocker && blocker.dd < 22) vt = Math.min(vt, blocker.o.speed + Math.max(0, blocker.dd - 8) * 0.6);
    if (yieldTo) vt *= 0.97;
    if (sp < vt) { c.throttle = Math.abs(beta) > 0.14 ? 0.3 : c.slip > 0.6 ? 0.55 : 1; c.brake = 0; }
    else if (sp > vt + 1.2) { c.throttle = 0; c.brake = clamp((sp - vt) / 6, 0.2, 1); }
    else { c.throttle = 0.35; c.brake = 0; }
  }
}
