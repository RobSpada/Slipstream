// ===== Slipstream audio engine =====
// Mix bus: everything -> master -> low-shelf weight -> glue compressor -> limiter -> out, with a reverb send.
// Engine voices are layered synths: combustion harmonics (custom periodic wave) + crank sub-order +
// induction noise, through load-dependent drive and filtering. A virtual gearbox drives the rpm.
const ENGINES = {
  kestrel: { cyl: 4, idle: 950, red: 7600, sub: 0.25, rasp: 0.9, bright: 1.0, crackle: 0.6 },
  vale:    { cyl: 6, idle: 850, red: 7200, sub: 0.35, rasp: 0.6, bright: 0.9, crackle: 0.5 },
  strata:  { cyl: 6, idle: 900, red: 7800, sub: 0.4,  rasp: 0.75, bright: 1.0, crackle: 0.8 },
  halcyon: { cyl: 6, idle: 900, red: 7000, sub: 0.45, rasp: 0.5, bright: 0.8, crackle: 0.7, turbo: true },
  apex:    { cyl: 8, idle: 800, red: 7400, sub: 0.75, rasp: 0.55, bright: 0.85, crackle: 1.0 },
};

const Sound = {
  ctx: null, muted: false, voices: [], ai: [],
  init() {
    if (this.ctx) { if (this.ctx.state !== 'running') this.ctx.resume(); return; }
    try {
      const C = window.AudioContext || window.webkitAudioContext; if (!C) return;
      const ctx = this.ctx = new C({ latencyHint: 'interactive' });
      // --- mix bus
      this.master = ctx.createGain(); this.master.gain.value = this.muted ? 0 : 0.9;
      const shelf = ctx.createBiquadFilter(); shelf.type = 'lowshelf'; shelf.frequency.value = 140; shelf.gain.value = 4;
      const glue = ctx.createDynamicsCompressor(); glue.threshold.value = -20; glue.knee.value = 8; glue.ratio.value = 3.5; glue.attack.value = 0.004; glue.release.value = 0.22;
      const lim = ctx.createDynamicsCompressor(); lim.threshold.value = -3; lim.knee.value = 0; lim.ratio.value = 20; lim.attack.value = 0.001; lim.release.value = 0.08;
      this.master.connect(shelf); shelf.connect(glue); glue.connect(lim); lim.connect(ctx.destination);
      // --- reverb send (generated outdoor-ish impulse: short, diffuse)
      this.verb = ctx.createConvolver(); this.verb.buffer = this.impulse(1.4, 2.6);
      this.verbIn = ctx.createGain(); this.verbIn.gain.value = 0.22; this.verbIn.connect(this.verb); this.verb.connect(this.master);
      // --- shared noise sources
      this.white = this.noiseBuf('white', 2); this.brown = this.noiseBuf('brown', 3); this.pink = this.noiseBuf('pink', 3);
      this.curves = { soft: this.shaper(1.6), hard: this.shaper(5) };
      // --- player engine + environment layers
      this.player = this.makeEngine(true);
      this.road = this.loop(this.brown, 'lowpass', 380, 0.7, 0);
      this.wind = this.loop(this.pink, 'highpass', 700, 0.5, 0);
      this.squeal = this.loop(this.white, 'bandpass', 1250, 9, 0); this.squeal2 = this.loop(this.white, 'bandpass', 1900, 14, 0);
      this.scrapeV = this.loop(this.white, 'bandpass', 3400, 2.5, 0);
      this.rumble = this.loop(this.brown, 'lowpass', 160, 1, 0);
      this.rain = this.loop(this.pink, 'highpass', 500, 0.4, 0);
      this.rainLow = this.loop(this.brown, 'lowpass', 900, 0.5, 0);
      // two AI engine voices, assigned to the nearest rivals each frame
      for (let i = 0; i < 2; i++) this.ai.push(this.makeEngine(false));
      this.crackleT = 0; this.prevThr = 0;
      const unlock = () => { if (ctx.state !== 'running') ctx.resume(); this.unlockIOS(); };
      this.unlockIOS();
      addEventListener('pointerdown', unlock, { passive: true }); addEventListener('touchend', unlock, { passive: true });
    } catch (e) { this.ctx = null; }
  },
  // iPhones mute Web Audio when the ring/silent switch is on. Playing a looping silent <audio> element moves the
  // page's audio session to 'playback', so the game is heard regardless of the switch.
  unlockIOS() {
    try {
      if (!this.silentEl) {
        const rate = 8000, n = rate / 2, buf = new ArrayBuffer(44 + n), v = new DataView(buf);
        const w = (o, s) => { for (let i = 0; i < s.length; i++) v.setUint8(o + i, s.charCodeAt(i)); };
        w(0, 'RIFF'); v.setUint32(4, 36 + n, true); w(8, 'WAVE'); w(12, 'fmt '); v.setUint32(16, 16, true); v.setUint16(20, 1, true); v.setUint16(22, 1, true);
        v.setUint32(24, rate, true); v.setUint32(28, rate, true); v.setUint16(32, 1, true); v.setUint16(34, 8, true); w(36, 'data'); v.setUint32(40, n, true);
        for (let i = 0; i < n; i++) v.setUint8(44 + i, 128);
        let bin = ''; const u8 = new Uint8Array(buf); for (let i = 0; i < u8.length; i++) bin += String.fromCharCode(u8[i]);
        const a = document.createElement('audio'); a.setAttribute('playsinline', ''); a.setAttribute('x-webkit-airplay', 'deny'); a.loop = true; a.preload = 'auto';
        a.src = 'data:audio/wav;base64,' + btoa(bin); this.silentEl = a;
      }
      const p = this.silentEl.play(); if (p && p.catch) p.catch(() => {});
    } catch (e) {}
  },
  setMuted(m) { this.muted = m; if (this.master) this.master.gain.setTargetAtTime(m ? 0 : 0.9, this.ctx.currentTime, 0.05); },

  // ---------- building blocks ----------
  noiseBuf(kind, secs) {
    const ctx = this.ctx, n = ctx.sampleRate * secs, buf = ctx.createBuffer(2, n, ctx.sampleRate);
    for (let ch = 0; ch < 2; ch++) {
      const d = buf.getChannelData(ch); let b0 = 0, b1 = 0, b2 = 0, last = 0;
      for (let i = 0; i < n; i++) {
        const w = Math.random() * 2 - 1;
        if (kind === 'white') d[i] = w;
        else if (kind === 'brown') { last = (last + 0.02 * w) / 1.02; d[i] = last * 3.5; }
        else { b0 = 0.997 * b0 + w * 0.029; b1 = 0.985 * b1 + w * 0.032; b2 = 0.95 * b2 + w * 0.048; d[i] = (b0 + b1 + b2 + w * 0.02) * 1.6; }
      }
    }
    return buf;
  },
  impulse(secs, decay) {
    const ctx = this.ctx, n = ctx.sampleRate * secs, buf = ctx.createBuffer(2, n, ctx.sampleRate);
    for (let ch = 0; ch < 2; ch++) { const d = buf.getChannelData(ch); for (let i = 0; i < n; i++) { const t = i / n; d[i] = (Math.random() * 2 - 1) * Math.pow(1 - t, decay) * (t < 0.01 ? t / 0.01 : 1); } }
    return buf;
  },
  shaper(k) { const n = 2048, c = new Float32Array(n); for (let i = 0; i < n; i++) { const x = i / (n - 1) * 2 - 1; c[i] = Math.tanh(x * k) / Math.tanh(k); } return c; },
  loop(buf, type, f, q, g) {
    const ctx = this.ctx, s = ctx.createBufferSource(); s.buffer = buf; s.loop = true; s.loopStart = Math.random();
    const fl = ctx.createBiquadFilter(); fl.type = type; fl.frequency.value = f; fl.Q.value = q;
    const gn = ctx.createGain(); gn.gain.value = g;
    s.connect(fl); fl.connect(gn); gn.connect(this.master); s.start(0, Math.random() * 1.5);
    return { src: s, f: fl, g: gn };
  },
  combustionWave(cyl, rasp) {
    // harmonic series of the firing pulse: strong low orders, a resonant bump of rasp in the mids
    const N = 48, re = new Float32Array(N), im = new Float32Array(N);
    for (let n = 1; n < N; n++) {
      let amp = 1 / Math.pow(n, 0.85);
      if (n % 2 === 0) amp *= 1.25;
      amp *= 1 + rasp * Math.exp(-Math.pow((n - 9) / 5, 2));
      const ph = (n * 1.7) % (Math.PI * 2);
      re[n] = amp * Math.cos(ph); im[n] = amp * Math.sin(ph);
    }
    return this.ctx.createPeriodicWave(re, im);
  },
  makeEngine(isPlayer) {
    const ctx = this.ctx, v = { isPlayer, spec: null, rpm: 900, gear: 1, cutT: 0 };
    v.out = ctx.createGain(); v.out.gain.value = 0;
    v.pan = ctx.createStereoPanner ? ctx.createStereoPanner() : null;
    if (v.pan) { v.out.connect(v.pan); v.pan.connect(this.master); } else v.out.connect(this.master);
    const send = ctx.createGain(); send.gain.value = isPlayer ? 0.12 : 0.3; v.out.connect(send); send.connect(this.verbIn);
    // combustion layer through clean + driven paths
    v.osc = ctx.createOscillator();
    v.clean = ctx.createGain(); v.drive = ctx.createGain();
    v.shape = ctx.createWaveShaper(); v.shape.curve = this.curves.hard; v.shape.oversample = '2x';
    v.lp = ctx.createBiquadFilter(); v.lp.type = 'lowpass'; v.lp.Q.value = 0.9;
    v.body = ctx.createBiquadFilter(); v.body.type = 'peaking'; v.body.frequency.value = 130; v.body.Q.value = 1.1; v.body.gain.value = 6;
    v.osc.connect(v.clean); v.osc.connect(v.drive); v.drive.connect(v.shape);
    v.clean.connect(v.lp); v.shape.connect(v.lp); v.lp.connect(v.body); v.body.connect(v.out);
    // crank sub-order (the deep part) + slow lope for lumpy idle
    v.sub = ctx.createOscillator(); v.sub.type = 'triangle';
    v.subG = ctx.createGain(); v.subLp = ctx.createBiquadFilter(); v.subLp.type = 'lowpass'; v.subLp.frequency.value = 260;
    v.sub.connect(v.subLp); v.subLp.connect(v.subG); v.subG.connect(v.out);
    v.lope = ctx.createOscillator(); v.lope.type = 'sine'; v.lopeG = ctx.createGain(); v.lopeG.gain.value = 0;
    v.lope.connect(v.lopeG); v.lopeG.connect(v.out.gain);
    // induction / mechanical noise following the firing frequency
    if (isPlayer) {
      v.ind = ctx.createBufferSource(); v.ind.buffer = this.white; v.ind.loop = true;
      v.indF = ctx.createBiquadFilter(); v.indF.type = 'bandpass'; v.indF.Q.value = 3.5; v.indG = ctx.createGain(); v.indG.gain.value = 0;
      v.ind.connect(v.indF); v.indF.connect(v.indG); v.indG.connect(v.out); v.ind.start();
      v.turbo = ctx.createOscillator(); v.turbo.type = 'sine'; v.turboG = ctx.createGain(); v.turboG.gain.value = 0;
      v.turbo.connect(v.turboG); v.turboG.connect(this.master); v.turbo.start();
    }
    v.osc.start(); v.sub.start(); v.lope.start();
    return v;
  },
  setEngineSpec(v, carId) {
    if (v.specId === carId) return;
    v.specId = carId; v.spec = ENGINES[carId] || ENGINES.kestrel;
    v.osc.setPeriodicWave(this.combustionWave(v.spec.cyl, v.spec.rasp)); v.rpm = v.spec.idle;
  },
  gearbox(v, car, thr, dt) {
    // virtual 6-speed: rpm from road speed, auto shifts with an ignition cut
    const E = v.spec, vmax = Math.max(40, Math.cbrt(car.power * 0.85 / (0.5 * 1.2 * car.spec.cdA)) * 0.95);
    const top = [0, 0.3, 0.46, 0.61, 0.75, 0.88, 1.0].map(k => k * vmax);
    const spd = Math.abs(car.fwdSpeed), up = 0.92, down = 0.42;
    const ratioRpm = g => E.idle * 0.9 + (spd / top[g]) * (E.red - E.idle * 0.9);
    if (car.reverse) v.gear = 1;
    else {
      if (v.gear < 6 && ratioRpm(v.gear) > E.red * up && thr > 0.2) { v.gear++; v.cutT = 0.09; }
      else if (v.gear > 1 && ratioRpm(v.gear) < E.red * down) { v.gear--; v.blip = 0.12; }
    }
    let target = Math.max(E.idle, ratioRpm(v.gear));
    if (spd < 3) target = E.idle + thr * (E.red * 0.72 - E.idle);           // free revving at a standstill
    if (car.slip > 0.6 && thr > 0.5) target = Math.min(E.red, target + 1400 * car.slip); // wheelspin flare
    if (v.blip > 0) { target += 1200; v.blip -= dt; }
    v.rpm += (target - v.rpm) * Math.min(1, dt * (target > v.rpm ? 9 : 6));
    if (v.rpm > E.red) v.rpm = E.red - Math.random() * 260;                  // limiter bounce
    v.cutT = Math.max(0, v.cutT - dt);
  },
  driveEngine(v, car, thr, dt, gainMul, panX, doppler) {
    const t = this.ctx.currentTime, E = v.spec;
    this.gearbox(v, car, thr, dt);
    const rpmN = clamp((v.rpm - E.idle) / (E.red - E.idle), 0, 1);
    let load = car.wrecked ? 0 : thr * (v.cutT > 0 ? 0.05 : 1);
    const f = v.rpm / 60 * (E.cyl / 2) * (doppler || 1);
    v.osc.frequency.setTargetAtTime(f, t, 0.012);
    v.sub.frequency.setTargetAtTime(f / (E.cyl >= 8 ? 4 : 2), t, 0.015);
    v.lope.frequency.setTargetAtTime(v.rpm / 60 / 2, t, 0.05);
    v.lopeG.gain.setTargetAtTime((1 - rpmN) * 0.04 * E.sub * gainMul, t, 0.08);
    v.lp.frequency.setTargetAtTime((380 + rpmN * 2600 * E.bright + load * 1900) * (v.isPlayer ? 1 : 0.6), t, 0.03);
    v.clean.gain.setTargetAtTime(0.55 - load * 0.25, t, 0.03);
    v.drive.gain.setTargetAtTime(0.06 + load * 0.32 * (0.6 + rpmN * 0.5), t, 0.03);
    v.subG.gain.setTargetAtTime((0.35 + load * 0.4) * E.sub, t, 0.04);
    // engine damage: misfires
    let mis = 1; if (car.dmg.engine < 0.5 && Math.random() < (0.5 - car.dmg.engine) * 0.5) mis = 0.25;
    const vol = (0.17 + load * 0.2 + rpmN * 0.08) * gainMul * mis;
    v.out.gain.setTargetAtTime(car.wrecked ? 0 : vol, t, v.cutT > 0 ? 0.01 : 0.025);
    if (v.pan) v.pan.pan.setTargetAtTime(clamp(panX, -0.9, 0.9), t, 0.05);
    if (v.isPlayer) {
      v.indF.frequency.setTargetAtTime(f * 2.5 + 300, t, 0.03);
      v.indG.gain.setTargetAtTime(load * (0.05 + rpmN * 0.09), t, 0.03);
      if (E.turbo) { v.turbo.frequency.setTargetAtTime(2400 + rpmN * 5200, t, 0.08); v.turboG.gain.setTargetAtTime(load * rpmN * 0.018, t, 0.2); }
    }
    return rpmN;
  },

  // ---------- one-shots ----------
  env(node, t, a, peak, d) { node.gain.setValueAtTime(0.0001, t); node.gain.exponentialRampToValueAtTime(peak, t + a); node.gain.exponentialRampToValueAtTime(0.0001, t + a + d); },
  burst(buf, type, f, q, peak, a, d, when, dest, rate) {
    const ctx = this.ctx, s = ctx.createBufferSource(); s.buffer = buf; if (rate) s.playbackRate.value = rate;
    const fl = ctx.createBiquadFilter(); fl.type = type; fl.frequency.value = f; fl.Q.value = q;
    const g = ctx.createGain(); s.connect(fl); fl.connect(g); g.connect(dest || this.master);
    const t = when || ctx.currentTime; this.env(g, t, a, Math.max(0.0002, peak), d); s.start(t, Math.random() * 1.5); s.stop(t + a + d + 0.05);
    return g;
  },
  tone(type, f0, f1, peak, a, d, when, dest) {
    const ctx = this.ctx, o = ctx.createOscillator(); o.type = type; const g = ctx.createGain();
    const t = when || ctx.currentTime; o.frequency.setValueAtTime(f0, t); if (f1 !== f0) o.frequency.exponentialRampToValueAtTime(f1, t + a + d);
    o.connect(g); g.connect(dest || this.master); this.env(g, t, a, Math.max(0.0002, peak), d); o.start(t); o.stop(t + a + d + 0.05);
  },
  near(car) { if (!car || car.isPlayer || !Race.player) return 1; const d = Math.hypot(car.x - Race.player.x, car.y - Race.player.y); return 1 / (1 + (d / 14) ** 2); },
  crash(sev, car) {
    if (!this.ctx || sev < 0.6 || this.muted) return;
    const k = this.near(car); if (k < 0.04) return;
    const s = Math.min(sev, 16) / 16, t = this.ctx.currentTime, v = (0.25 + s * 0.85) * k;
    const bus = this.ctx.createGain(); bus.gain.value = 1; bus.connect(this.master); const sendG = this.ctx.createGain(); sendG.gain.value = 0.5; bus.connect(sendG); sendG.connect(this.verbIn);
    this.tone('sine', 95 + s * 30, 38, v * 0.9, 0.004, 0.18 + s * 0.35, t, bus);                       // chassis thump
    this.burst(this.brown, 'lowpass', 420, 0.7, v * 0.9, 0.003, 0.12 + s * 0.3, t, bus);               // body weight
    this.burst(this.white, 'bandpass', 900 + Math.random() * 500, 1.4, v * 0.55, 0.002, 0.08 + s * 0.35, t, bus); // panel crunch
    this.burst(this.white, 'bandpass', 2600 + Math.random() * 900, 2, v * 0.3, 0.001, 0.05 + s * 0.25, t + 0.012, bus);
    if (s > 0.25) for (let i = 0; i < 3 + s * 6; i++) this.burst(this.white, 'bandpass', 1400 + Math.random() * 3000, 6, v * 0.18, 0.001, 0.03 + Math.random() * 0.05, t + 0.02 + Math.random() * (0.1 + s * 0.25), bus); // debris rattle
    for (const p of [517, 1283, 2211]) this.tone('sine', p * (0.9 + Math.random() * 0.2), p * 0.97, v * 0.05, 0.002, 0.35 + s * 0.4, t, bus);   // metal ring
  },
  glass(car) {
    if (!this.ctx || this.muted) return; const k = this.near(car), t = this.ctx.currentTime;
    this.burst(this.white, 'highpass', 3500, 0.7, 0.35 * k, 0.001, 0.25, t);
    for (let i = 0; i < 14; i++) this.tone('sine', 3000 + Math.random() * 5000, 2500 + Math.random() * 4000, 0.04 * k, 0.001, 0.05 + Math.random() * 0.12, t + Math.random() * 0.4);
  },
  // thunder: a sharp crack when close, then a long rolling low rumble through the reverb
  thunder(dist) {
    if (!this.ctx || this.muted) return; const ctx = this.ctx, t = ctx.currentTime, k = 1 - dist * 0.55;
    const bus = ctx.createGain(); bus.gain.value = 1; bus.connect(this.master); const sg = ctx.createGain(); sg.gain.value = 0.9; bus.connect(sg); sg.connect(this.verbIn);
    if (dist < 0.45) { this.burst(this.white, 'lowpass', 2600, 0.6, 0.32 * k, 0.002, 0.3, t, bus); this.burst(this.brown, 'lowpass', 600, 0.7, 0.6 * k, 0.004, 0.5, t + 0.02, bus); }
    for (let i = 0; i < 8; i++) this.burst(this.brown, 'lowpass', 90 + Math.random() * 170, 0.8, (0.45 + Math.random() * 0.55) * 0.75 * k, 0.08 + Math.random() * 0.35, 0.7 + Math.random() * 1.4, t + 0.1 + i * 0.32 + Math.random() * 0.3, bus);
  },
  pop(car) { if (!this.ctx || this.muted) return; const k = this.near(car); this.burst(this.white, 'lowpass', 1800, 0.8, 0.6 * k, 0.001, 0.09); this.tone('sine', 140, 60, 0.4 * k, 0.002, 0.12); },
  clank(car) {
    if (!this.ctx || this.muted) return; const k = this.near(car), t = this.ctx.currentTime;
    for (const p of [310, 742, 1180, 1960]) this.tone('triangle', p, p * 0.95, 0.12 * k, 0.001, 0.4, t);
    this.burst(this.white, 'bandpass', 2200, 3, 0.4 * k, 0.001, 0.35, t);
  },
  backfire(level) {
    const t = this.ctx.currentTime;
    this.burst(this.white, 'lowpass', 900 + Math.random() * 700, 1.2, 0.2 + level * 0.35, 0.001, 0.05 + Math.random() * 0.05, t);
    this.tone('sine', 120 + Math.random() * 60, 50, 0.15 + level * 0.25, 0.001, 0.07, t);
  },
  beep(go) { if (!this.ctx || this.muted) return; this.tone('square', go ? 1320 : 660, go ? 1320 : 660, 0.08, 0.004, go ? 0.5 : 0.22); this.tone('sine', go ? 660 : 330, go ? 660 : 330, 0.12, 0.004, go ? 0.5 : 0.22); },
  click() { if (!this.ctx || this.muted) return; this.tone('sine', 1800, 1400, 0.05, 0.001, 0.03); },
  lap() { if (!this.ctx || this.muted) return; const t = this.ctx.currentTime; this.tone('sine', 880, 880, 0.08, 0.004, 0.15, t); this.tone('sine', 1320, 1320, 0.08, 0.004, 0.25, t + 0.12); },

  // ---------- per-frame update from the race ----------
  update(race, dt) {
    if (!this.ctx || this.ctx.state !== 'running') return;
    const P = race.player, t = this.ctx.currentTime;
    this.setEngineSpec(this.player, P.spec.id);
    const thr = race.time < 0 ? (Input.gas ? 1 : 0) : P.throttle * (P.reverse ? 0.6 : 1);
    const rpmN = this.driveEngine(this.player, P, thr, dt, 1, 0, 1);
    // overrun crackle & pops when lifting at high rpm
    if (this.prevThr > 0.6 && thr < 0.2 && rpmN > 0.45) this.crackleT = 0.5 + Math.random() * 0.5;
    this.prevThr = thr;
    if (this.crackleT > 0) { this.crackleT -= dt; if (Math.random() < dt * 22 * this.player.spec.crackle) { this.backfire(rpmN); if (typeof FX !== 'undefined') FX.flame(P); } }
    if (this.player.cutT > 0.08 && Math.random() < 0.5) { this.backfire(0.5); if (typeof FX !== 'undefined') FX.flame(P); }
    // environment layers
    const spd = P.speed, s01 = clamp(spd / 60, 0, 1);
    const onGrass = P.wheels.some(W => W.onGrass);
    const T = race.T, off = Math.abs(lateralAt(T, P.idx, P.x, P.y));
    const kerb = off > HW - 1 && off < HW + 1.6 && Math.abs(T.curv[P.idx]) > 1 / 75;
    const wet = race.weather && race.weather.wet ? 1 : 0;
    this.road.g.gain.setTargetAtTime(s01 * (0.12 + wet * 0.08), t, 0.1);
    this.road.f.frequency.setTargetAtTime(220 + s01 * 500 + wet * 600, t, 0.1);
    this.wind.g.gain.setTargetAtTime(s01 * s01 * 0.09, t, 0.1);
    const sq = P.reverse ? 0 : clamp(P.slip, 0, 1) * clamp(spd / 10, 0, 1) * (1 - wet * 0.6);
    this.squeal.g.gain.setTargetAtTime(sq * 0.16, t, 0.04); this.squeal2.g.gain.setTargetAtTime(sq * 0.08, t, 0.04);
    this.squeal.f.frequency.setTargetAtTime(1150 + Math.sin(t * 7) * 120 + sq * 200, t, 0.05);
    this.scrapeV.g.gain.setTargetAtTime(clamp(P.scrape / 25, 0, 1) * 0.2 * (0.6 + Math.random() * 0.4), t, 0.02);
    const rum = (kerb ? 0.35 : 0) + (onGrass ? 0.25 : 0);
    this.rumble.g.gain.setTargetAtTime(rum * s01 * (0.5 + 0.5 * Math.sign(Math.sin(t * (8 + spd * 1.2)))), t, 0.01);
    // puncture flap: tyre slapping once per revolution
    if (P.dmg.wheels.some(w => w.punct && !w.off) && spd > 3) { this.flapT = (this.flapT || 0) - dt; if (this.flapT <= 0) { this.flapT = 2 * Math.PI * P.r / spd; this.burst(this.brown, 'lowpass', 300, 1, 0.12, 0.002, 0.05); } }
    this.rain.g.gain.setTargetAtTime(wet * 0.07, t, 0.5); this.rainLow.g.gain.setTargetAtTime(wet * 0.06, t, 0.5);
    // rivals: two nearest cars get engine voices with pan, distance and doppler
    const others = race.cars.filter(c => !c.isPlayer && !c.wrecked).map(c => ({ c, d: Math.hypot(c.x - P.x, c.y - P.y) })).sort((a, b) => a.d - b.d);
    this.ai.forEach((v, i) => {
      const o = others[i];
      if (!o) { v.out.gain.setTargetAtTime(0, t, 0.1); return; }
      this.setEngineSpec(v, o.c.spec.id);
      const dx = o.c.x - P.x, dy = o.c.y - P.y, d = Math.max(o.d, 1);
      const vr = ((o.c.vx - P.vx) * dx + (o.c.vy - P.vy) * dy) / d;     // closing speed
      const g = 0.55 / (1 + (d / 12) ** 2);
      this.driveEngine(v, o.c, o.c.throttle, dt, g, dx / 25, 1 - vr / 343 * 1.5);
    });
  },
  silence() {
    if (!this.ctx) return; const t = this.ctx.currentTime;
    for (const v of [this.player, ...this.ai]) { v.out.gain.setTargetAtTime(0, t, 0.05); if (v.indG) v.indG.gain.setTargetAtTime(0, t, 0.05); if (v.turboG) v.turboG.gain.setTargetAtTime(0, t, 0.05); }
    for (const l of [this.road, this.wind, this.squeal, this.squeal2, this.scrapeV, this.rumble, this.rain, this.rainLow]) l.g.gain.setTargetAtTime(0, t, 0.08);
  },
  // compatibility shims
  engine() {}, tyres() {},
};
