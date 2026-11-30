// ===== Race engine: scene, FX, input, audio, HUD, race loop =====
let renderer, scene, camera;
THREE.ColorManagement.legacyMode = false;   // proper sRGB colour pipeline
const SHADOW_MAT = (() => {
  const cv = document.createElement('canvas'); cv.width = cv.height = 64; const g = cv.getContext('2d');
  const gr = g.createRadialGradient(32, 32, 4, 32, 32, 32); gr.addColorStop(0, 'rgba(0,0,0,0.55)'); gr.addColorStop(1, 'rgba(0,0,0,0)');
  g.fillStyle = gr; g.fillRect(0, 0, 64, 64);
  return new THREE.MeshBasicMaterial({ map: new THREE.CanvasTexture(cv), transparent: true, depthWrite: false });
})();

function rng(seed) { let a = 0; for (const ch of seed) a = (a * 31 + ch.charCodeAt(0)) | 0; return () => { a |= 0; a = a + 0x6D2B79F5 | 0; let t = Math.imul(a ^ a >>> 15, 1 | a); t = t + Math.imul(t ^ t >>> 7, 61 | t) ^ t; return ((t ^ t >>> 14) >>> 0) / 4294967296; }; }

// ---------- effects ----------
// soft particles: per-particle size and alpha so smoke and spray billow out and thin away
function softPtsMat(map, blending) {
  return new THREE.ShaderMaterial({ transparent: true, depthWrite: false, blending: blending || THREE.NormalBlending, uniforms: { map: { value: map }, scale: { value: 400 } },
    vertexShader: 'attribute float aSize; attribute float aAlpha; attribute vec3 aCol; varying vec4 vC; uniform float scale; void main(){ vC = vec4(aCol, aAlpha); vec4 mv = modelViewMatrix * vec4(position, 1.0); gl_PointSize = aSize * scale / -mv.z; gl_Position = projectionMatrix * mv; }',
    fragmentShader: 'uniform sampler2D map; varying vec4 vC; void main(){ float a = texture2D(map, gl_PointCoord).a * vC.a; if (a < 0.004) discard; gl_FragColor = vec4(vC.rgb, a);\n#include <tonemapping_fragment>\n#include <encodings_fragment>\n}' });
}
const FX = {
  init(sc, W) {
    this.sc = sc; this.W = W || {};
    const dotCv = document.createElement('canvas'); dotCv.width = dotCv.height = 64; const dg = dotCv.getContext('2d'), gr = dg.createRadialGradient(32, 32, 0, 32, 32, 32);
    gr.addColorStop(0, 'rgba(255,255,255,1)'); gr.addColorStop(0.4, 'rgba(255,255,255,0.55)'); gr.addColorStop(1, 'rgba(255,255,255,0)'); dg.fillStyle = gr; dg.fillRect(0, 0, 64, 64);
    const dot = this.dot = new THREE.CanvasTexture(dotCv);
    // ballistic points (sparks, flames, glass) and soft billowing points (smoke, dust, spray)
    const mkPts = (n, mat, soft) => {
      const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.BufferAttribute(new Float32Array(n * 3).fill(-999), 3));
      if (soft) { g.setAttribute('aCol', new THREE.BufferAttribute(new Float32Array(n * 3).fill(1), 3)); g.setAttribute('aSize', new THREE.BufferAttribute(new Float32Array(n), 1)); g.setAttribute('aAlpha', new THREE.BufferAttribute(new Float32Array(n), 1)); }
      else g.setAttribute('color', new THREE.BufferAttribute(new Float32Array(n * 3).fill(1), 3));
      const pts = new THREE.Points(g, mat); pts.frustumCulled = false; sc.add(pts);
      return { pts, g, n, i: 0, soft, v: new Float32Array(n * 3), life: new Float32Array(n), max: new Float32Array(n), s0: new Float32Array(n), gr: new Float32Array(n), a0: new Float32Array(n) };
    };
    this.sparks = mkPts(500, new THREE.PointsMaterial({ map: dot, size: 0.4, vertexColors: true, blending: THREE.AdditiveBlending, transparent: true, depthWrite: false }));
    this.flameP = mkPts(240, new THREE.PointsMaterial({ map: dot, size: 0.75, vertexColors: true, blending: THREE.AdditiveBlending, transparent: true, depthWrite: false }));
    this.glassP = mkPts(400, new THREE.PointsMaterial({ map: dot, size: 0.16, vertexColors: true, transparent: true, depthWrite: false }));
    this.glassP.bounce = 0.25; this.glassP.rest = true;
    this.smoke = mkPts(500, softPtsMat(dot), true);
    this.sprayP = W && W.wet ? mkPts(700, softPtsMat(dot), true) : null;
    const sg = new THREE.PlaneGeometry(1, 1); sg.rotateX(-Math.PI / 2);
    this.skids = new THREE.InstancedMesh(sg, new THREE.MeshBasicMaterial({ color: 0xffffff, transparent: true, opacity: 0.45, depthWrite: false, polygonOffset: true, polygonOffsetFactor: -2 }), 1600);
    this.skids.setColorAt(0, new THREE.Color(0x111111)); this.skids.count = 0; this.skidI = 0; this.skids.frustumCulled = false; sc.add(this.skids);
    this.debrisList = []; this.shake = 0; this.flashT = 99; this.nextBolt = 8 + Math.random() * 10;
    this.rain = W && W.wet ? this.makeRain(sc, W) : null;
    this._m = new THREE.Matrix4(); this._q = new THREE.Quaternion(); this._v = new THREE.Vector3(); this._s = new THREE.Vector3(); this._c = new THREE.Color();
  },
  // GPU rain: thousands of streaks wrapped around the camera focus, wind-slanted, plus splash rings on the ground
  makeRain(sc, W) {
    const n = 6500, seed = new Float32Array(n * 2 * 4), end = new Float32Array(n * 2), pos = new Float32Array(n * 2 * 3);
    for (let k = 0; k < n; k++) { const s = [Math.random(), Math.random(), Math.random(), Math.random()]; for (let j = 0; j < 2; j++) { seed.set(s, (k * 2 + j) * 4); end[k * 2 + j] = j; } }
    const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.BufferAttribute(pos, 3)); g.setAttribute('aSeed', new THREE.BufferAttribute(seed, 4)); g.setAttribute('aEnd', new THREE.BufferAttribute(end, 1));
    const col = new THREE.Color(W.night ? 0x9aa6bc : 0xdfe6ee), U = { uT: { value: 0 }, uC: { value: new THREE.Vector2() }, uBox: { value: new THREE.Vector3(96, 42, 76) }, uWind: { value: new THREE.Vector2(3.5, 1.2) }, uCol: { value: col }, uA: { value: W.night ? 0.5 : 0.42 } };
    const mat = new THREE.ShaderMaterial({ transparent: true, depthWrite: false, uniforms: U,
      vertexShader: [
        'attribute vec4 aSeed; attribute float aEnd; uniform float uT; uniform vec2 uC; uniform vec3 uBox; uniform vec2 uWind; uniform float uA; varying float vA;',
        'void main(){',
        '  float sp = 24.0 + aSeed.w * 12.0, y = mod(aSeed.z * uBox.y - uT * sp, uBox.y);',
        '  vec2 p = uC + (fract(aSeed.xy - uC / uBox.xz) - 0.5) * uBox.xz;',
        '  float ed = length((p - uC) / (uBox.xz * 0.5)); p += uWind * (y / sp);',
        '  vec3 P = vec3(p.x, y, p.y) + aEnd * vec3(-uWind.x, sp, -uWind.y) * 0.03;',
        '  vA = (1.0 - aEnd * 0.85) * uA * (0.45 + 0.55 * aSeed.w) * smoothstep(0.0, 1.5, y) * (1.0 - smoothstep(0.75, 1.0, ed));',
        '  gl_Position = projectionMatrix * modelViewMatrix * vec4(P, 1.0); }'].join('\n'),
      fragmentShader: 'uniform vec3 uCol; varying float vA; void main(){ gl_FragColor = vec4(uCol, vA);\n#include <tonemapping_fragment>\n#include <encodings_fragment>\n}' });
    const lines = new THREE.LineSegments(g, mat); lines.frustumCulled = false; sc.add(lines);
    // splash rings
    const rn = 1100, pl = new THREE.PlaneGeometry(1, 1); pl.rotateX(-Math.PI / 2);
    const rg = new THREE.InstancedBufferGeometry(); rg.index = pl.index; rg.setAttribute('position', pl.attributes.position); rg.setAttribute('uv', pl.attributes.uv); rg.instanceCount = rn;
    const rs = new Float32Array(rn * 3); for (let k = 0; k < rn * 3; k++) rs[k] = Math.random(); rg.setAttribute('aSeed', new THREE.InstancedBufferAttribute(rs, 3));
    const RU = { uT: U.uT, uC: U.uC, uBox: { value: new THREE.Vector2(70, 52) }, uCol: { value: new THREE.Color(W.night ? 0x8c97ab : 0xc8d2dc) }, uA: { value: W.night ? 0.45 : 0.38 } };
    const rmat = new THREE.ShaderMaterial({ transparent: true, depthWrite: false, uniforms: RU,
      vertexShader: [
        'attribute vec3 aSeed; uniform float uT; uniform vec2 uC; uniform vec2 uBox; varying vec2 vUv; varying float vT;',
        'void main(){ float c = uT * 1.7 + aSeed.z, t = fract(c), cyc = floor(c);',
        '  vec2 p = uC + (fract(aSeed.xy + vec2(fract(sin(cyc * 12.99 + aSeed.x * 78.2) * 437.5), fract(sin(cyc * 39.35 + aSeed.y * 11.1) * 246.3)) * 0.13 - uC / uBox) - 0.5) * uBox;',
        '  float s = 0.1 + t * 0.55; vUv = uv; vT = t;',
        '  gl_Position = projectionMatrix * modelViewMatrix * vec4(position.x * s + p.x, 0.045, position.z * s + p.y, 1.0); }'].join('\n'),
      fragmentShader: 'uniform vec3 uCol; uniform float uA; varying vec2 vUv; varying float vT; void main(){ float d = length(vUv - 0.5) * 2.0, ring = smoothstep(0.16, 0.0, abs(d - 0.78)) + smoothstep(0.3, 0.0, d) * (1.0 - smoothstep(0.0, 0.2, vT)) * 0.8; float a = ring * (1.0 - vT) * uA; if (a < 0.004) discard; gl_FragColor = vec4(uCol, a);\n#include <tonemapping_fragment>\n#include <encodings_fragment>\n}' });
    const rings = new THREE.Mesh(rg, rmat); rings.frustumCulled = false; sc.add(rings);
    return { U, lines, rings };
  },
  emit(P, x, y, z, vx, vy, vz, life, r, g, b, s0, grow, a0) {
    const k = P.i; P.i = (P.i + 1) % P.n;
    P.g.attributes.position.setXYZ(k, x, y, z); P.v[k * 3] = vx; P.v[k * 3 + 1] = vy; P.v[k * 3 + 2] = vz; P.life[k] = P.max[k] = life;
    if (P.soft) { P.g.attributes.aCol.setXYZ(k, r, g, b); P.s0[k] = s0 || 1; P.gr[k] = grow || 1; P.a0[k] = a0 == null ? 0.4 : a0; }
    else P.g.attributes.color.setXYZ(k, r, g, b);
  },
  spark(x, y, h, n, cvx, cvy) {
    if (!this.sc) return;
    for (let i = 0; i < n; i++) this.emit(this.sparks, x, h, y, cvx * 0.6 + (Math.random() - 0.5) * 9, 1 + Math.random() * 4, cvy * 0.6 + (Math.random() - 0.5) * 9, 0.25 + Math.random() * 0.4, 4, 2.6 + Math.random() * 0.8, 0.9);
  },
  // glass: glittering shards that scatter, bounce and lie on the tarmac
  shards(car, lx, ly, n) {
    if (!this.sc || !car) return;
    const c = Math.cos(car.hd), s = Math.sin(car.hd), x = car.x + c * lx - s * ly, y = car.y + s * lx + c * ly;
    for (let i = 0; i < n; i++) { const b = 0.75 + Math.random() * 0.5;
      this.emit(this.glassP, x + (Math.random() - 0.5) * 0.8, 0.7 + Math.random() * 0.5, y + (Math.random() - 0.5) * 0.8, car.vx * 0.8 + (Math.random() - 0.5) * 6, 1 + Math.random() * 3, car.vy * 0.8 + (Math.random() - 0.5) * 6, 5 + Math.random() * 5, 0.8 * b, 0.9 * b, 1.0 * b); }
  },
  puff(x, y, h, dark, cvx, cvy) {
    if (!this.sc) return;
    const g = dark ? 0.12 + Math.random() * 0.08 : 0.72 + Math.random() * 0.15;
    this.emit(this.smoke, x + (Math.random() - 0.5) * 0.6, h, y + (Math.random() - 0.5) * 0.6, cvx * 0.3 + (Math.random() - 0.5), 1.2 + Math.random(), cvy * 0.3 + (Math.random() - 0.5), 1.3 + Math.random() * 0.9, g, g, g * 1.02, 1.3, 2.6, dark ? 0.6 : 0.42);
  },
  skid(W, x, y, gouge) {
    if (!W.lastSkid) { W.lastSkid = [x, y]; return; }
    const [px, py] = W.lastSkid, dx = x - px, dy = y - py, d = Math.hypot(dx, dy);
    if (d < 0.5) return;
    if (d > 3) { W.lastSkid = [x, y]; return; }
    const k = this.skidI; this.skidI = (this.skidI + 1) % 1600; this.skids.count = Math.max(this.skids.count, k + 1);
    this._q.setFromAxisAngle(new THREE.Vector3(0, 1, 0), -Math.atan2(dy, dx));
    this._m.compose(this._v.set((x + px) / 2, 0.025, (y + py) / 2), this._q, this._s.set(d, 1, gouge ? 0.12 : 0.24));
    this.skids.setMatrixAt(k, this._m); this.skids.setColorAt(k, this._c.set(gouge ? 0x9a9a9a : this.W.wet ? 0x2a2d31 : 0x111111));
    this.skids.instanceMatrix.needsUpdate = true; if (this.skids.instanceColor) this.skids.instanceColor.needsUpdate = true;
    W.lastSkid = [x, y];
  },
  // detached parts become rigid bodies: they tumble, bounce on their corners, slide, roll (wheels), hit walls and
  // get punted by cars before settling where they land
  debris(obj, car, power, isWheel) {
    if (!this.sc) return;
    car.mesh.updateMatrixWorld(true);
    const cl = obj.clone(); cl.visible = true; cl.position.set(0, 0, 0); cl.quaternion.identity(); cl.scale.set(1, 1, 1); cl.updateMatrixWorld(true);
    const box = new THREE.Box3().setFromObject(cl), c = box.getCenter(new THREE.Vector3()), sz = box.getSize(new THREE.Vector3());
    const body = new THREE.Group(); cl.position.copy(c).negate(); body.add(cl);
    obj.matrixWorld.clone().multiply(new THREE.Matrix4().makeTranslation(c.x, c.y, c.z)).decompose(body.position, body.quaternion, this._s);
    body.traverse(o => { if (o.isMesh) o.castShadow = true; });
    this.sc.add(body);
    let pts = [];
    if (isWheel) { const r = car.r; for (let k = 0; k < 18; k++) { const t = k / 18 * Math.PI * 2; for (const zz of [-0.12, 0.12]) pts.push(new THREE.Vector3(Math.cos(t) * r - c.x, Math.sin(t) * r - c.y, zz - c.z)); } }
    else { const h = sz.clone().multiplyScalar(0.5); for (const x of [-1, 1]) for (const y of [-1, 1]) for (const z of [-1, 1]) pts.push(new THREE.Vector3(x * h.x, y * h.y, z * h.z)); for (const [x, z] of [[0, 1], [0, -1], [1, 0], [-1, 0]]) pts.push(new THREE.Vector3(x * h.x, -h.y, z * h.z)); }
    const side = (Math.random() - 0.5) * 2, I = Math.max(0.004, (sz.x * sz.x + sz.y * sz.y + sz.z * sz.z) / 12);
    const v = new THREE.Vector3(car.vx * (0.65 + Math.random() * 0.3) + side * 2.5 * power, 1.5 + Math.random() * 3.5 * power, car.vy * (0.65 + Math.random() * 0.3) - side * 2.5 * power);
    const w = new THREE.Vector3((Math.random() - 0.5) * 9, (Math.random() - 0.5) * 9, (Math.random() - 0.5) * 9).multiplyScalar(power);
    if (isWheel) { const vh = new THREE.Vector3(v.x, 0, v.z); w.add(new THREE.Vector3(0, 1, 0).cross(vh).multiplyScalar(1 / car.r)); }
    this.debrisList.push({ o: body, v, w, pts, I, wheel: isWheel, rest: 0, idx: car.idx, mu: isWheel ? 0.9 : 0.55, e: isWheel ? 0.35 : 0.22 });
    if (this.debrisList.length > 50) { const d = this.debrisList.shift(); this.sc.remove(d.o); }
  },
  stepDebris(d, h) {
    const o = d.o, v = d.v, w = d.w, q = o.quaternion, p = o.position, up = this._up || (this._up = new THREE.Vector3(0, 1, 0));
    v.y -= 9.81 * h; p.addScaledVector(v, h);
    const wq = this._wq || (this._wq = new THREE.Quaternion()); wq.set(w.x * h * 0.5, w.y * h * 0.5, w.z * h * 0.5, 0).multiply(q);
    q.set(q.x + wq.x, q.y + wq.y, q.z + wq.z, q.w + wq.w).normalize();
    const r = this._r || (this._r = new THREE.Vector3()), vp = this._vp || (this._vp = new THREE.Vector3()), t = this._t || (this._t = new THREE.Vector3()), rx = this._rx || (this._rx = new THREE.Vector3());
    let pen = 0, contact = false;
    for (const lp of d.pts) {
      r.copy(lp).applyQuaternion(q); const y = p.y + r.y; if (y >= 0) continue;
      contact = true; pen = Math.max(pen, -y);
      vp.copy(w).cross(r).add(v); const vn = vp.y; if (vn >= 0) continue;
      rx.copy(r).cross(up); const kn = 1 + rx.lengthSq() / d.I, j = -(1 + d.e) * vn / kn;
      v.y += j; w.addScaledVector(rx, j / d.I);
      t.set(vp.x, 0, vp.z); const vt = t.length();
      if (vt > 1e-4) { t.multiplyScalar(1 / vt); rx.copy(r).cross(t); const jt = Math.min(vt / (1 + rx.lengthSq() / d.I), d.mu * j); v.addScaledVector(t, -jt); w.addScaledVector(rx, -jt / d.I); }
    }
    p.y += pen;
    w.multiplyScalar(1 - (contact ? (d.wheel ? 0.5 : 1.2) : 0.1) * h); if (contact && d.wheel) { v.x *= 1 - 0.35 * h; v.z *= 1 - 0.35 * h; }
    if (contact && v.lengthSq() < 0.04 && w.lengthSq() < 0.15) d.rest += h; else d.rest = 0;
    if (p.y < -1) p.y = 0.3;
  },
  updateDebris(dt) {
    const R = typeof Race !== 'undefined' && Race.active ? Race : null, T = R && R.T;
    for (const d of this.debrisList) {
      const p = d.o.position;
      // cars punt debris out of the way
      if (R) for (const c of R.cars) {
        if (p.y > 1.4) continue; const [lx, ly] = c.toLocal(p.x, p.z), ex = c.L2 + 0.25 - Math.abs(lx), ey = c.W2 + 0.25 - Math.abs(ly);
        if (ex <= 0 || ey <= 0) continue;
        const cs = Math.cos(c.hd), sn = Math.sin(c.hd); let nx, nz;
        if (ex < ey) { const sx = Math.sign(lx) || 1; nx = cs * sx; nz = sn * sx; p.x += nx * ex; p.z += nz * ex; } else { const sy = Math.sign(ly) || 1; nx = -sn * sy; nz = cs * sy; p.x += nx * ey; p.z += nz * ey; }
        const rel = (d.v.x - c.vx) * nx + (d.v.z - c.vy) * nz;
        if (rel < 0) { d.v.x -= nx * rel * 1.3; d.v.z -= nz * rel * 1.3; d.v.y += Math.min(4, -rel * 0.35); d.w.x += (Math.random() - 0.5) * -rel * 2; d.w.z += (Math.random() - 0.5) * -rel * 2; d.rest = 0; if (-rel > 4 && typeof Sound !== 'undefined') Sound.crash(-rel * 0.3, c); }
      }
      if (d.rest > 1.2) continue;
      const n = Math.max(1, Math.ceil(dt / (1 / 120))), h = dt / n;
      for (let k = 0; k < n; k++) this.stepDebris(d, h);
      // barriers
      if (T) { d.idx = nearestIdx(T, p.x, p.z, d.idx, 12); const lat = lateralAt(T, d.idx, p.x, p.z);
        if (Math.abs(lat) > WALL - 0.3) { const sg = lat > 0 ? -1 : 1, nx = T.nx[d.idx] * sg, nz = T.ny[d.idx] * sg, pn = Math.abs(lat) - (WALL - 0.3); p.x += nx * pn; p.z += nz * pn; const vn = d.v.x * nx + d.v.z * nz; if (vn < 0) { d.v.x -= nx * vn * 1.4; d.v.z -= nz * vn * 1.4; d.w.y += (Math.random() - 0.5) * 4; } } }
    }
  },
  flame(car) {
    if (!this.sc || !car) return;
    const c = Math.cos(car.hd), s = Math.sin(car.hd), lx = -car.L2 - 0.18, lz = -car.W2 * 0.54;
    const x = car.x + c * lx - s * lz, y = car.y + s * lx + c * lz;
    for (let k = 0; k < 9; k++) { const sp = 3 + Math.random() * 5, hot = Math.random();
      this.emit(this.flameP, x, 0.26 + Math.random() * 0.06, y, car.vx - c * sp + (Math.random() - 0.5), 0.4 + Math.random() * 0.6, car.vy - s * sp + (Math.random() - 0.5), 0.06 + Math.random() * 0.1, hot < 0.3 ? 1.2 : 5, hot < 0.3 ? 1.6 : 1.9, hot < 0.3 ? 5 : 0.35); }
  },
  dust(x, y, cvx, cvy) {
    if (!this.sc) return; const g = 0.5 + Math.random() * 0.12;
    this.emit(this.smoke, x + (Math.random() - 0.5) * 0.5, 0.4, y + (Math.random() - 0.5) * 0.5, cvx * 0.25 + (Math.random() - 0.5) * 2, 0.6 + Math.random(), cvy * 0.25 + (Math.random() - 0.5) * 2, 0.9 + Math.random() * 0.7, g * 0.62, g * 0.5, g * 0.34, 1.2, 2.4, 0.4);
  },
  // wet spray: fine mist thrown up and back by every tyre, lit by the ambient light (and tail lamps at night)
  spray(x, y, cvx, cvy, big) {
    if (!this.sc || !this.sprayP) return;
    const W = this.W, base = this.sprayCol || (this.sprayCol = new THREE.Color(W.fog).multiplyScalar(W.night ? 1.6 : 1.12)), r = base.r, g = base.g, b = base.b;
    const red = W.night && Math.random() < 0.35 ? 0.35 : 0;
    this.emit(this.sprayP, x - cvx * 0.04 + (Math.random() - 0.5) * 0.5, 0.25 + Math.random() * 0.2, y - cvy * 0.04 + (Math.random() - 0.5) * 0.5, cvx * 0.55 + (Math.random() - 0.5) * 2.4, 0.6 + Math.random() * 1.3, cvy * 0.55 + (Math.random() - 0.5) * 2.4,
      0.6 + Math.random() * 0.6, Math.min(1.5, r + red), g * (1 - red), b * (1 - red), big ? 1.4 : 0.8, big ? 3.4 : 4.2, big ? 0.16 : 0.26);
  },
  crash(sev, car) { Sound.crash(sev, car); if (car && !car.isPlayer) return; this.shake = Math.min(1.2, this.shake + sev * 0.06); if (sev > 0.8) Haptics.pulse(sev > 8 ? 5 : sev > 4 ? 3 : 1, sev > 4 ? 30 : 15); },
  update(dt) {
    const scale = renderer ? renderer.getDrawingBufferSize(this._s).y * 0.5 : 400;
    for (const P of [this.sparks, this.smoke, this.sprayP, this.flameP, this.glassP]) {
      if (!P) continue;
      const pos = P.g.attributes.position, A = P.g.attributes;
      if (P.soft) P.pts.material.uniforms.scale.value = scale;
      for (let k = 0; k < P.n; k++) {
        if (P.life[k] <= 0) continue;
        P.life[k] -= dt;
        if (P.life[k] <= 0) { pos.setXYZ(k, 0, -999, 0); if (P.soft) A.aAlpha.setX(k, 0); continue; }
        if (!P.soft) P.v[k * 3 + 1] -= 14 * dt;
        let y = pos.getY(k) + P.v[k * 3 + 1] * dt;
        if (y < 0.04 && !P.soft) { y = 0.04; P.v[k * 3 + 1] *= -(P.bounce || 0.3); if (P.rest) { P.v[k * 3] *= 0.6; P.v[k * 3 + 2] *= 0.6; } }
        pos.setXYZ(k, pos.getX(k) + P.v[k * 3] * dt, y, pos.getZ(k) + P.v[k * 3 + 2] * dt);
        if (P.soft) {
          P.v[k * 3] *= 0.96; P.v[k * 3 + 2] *= 0.96; P.v[k * 3 + 1] *= 0.97;
          const t = 1 - P.life[k] / P.max[k];
          A.aSize.setX(k, P.s0[k] * (1 + P.gr[k] * t)); A.aAlpha.setX(k, P.a0[k] * Math.pow(1 - t, 1.3) * Math.min(1, t * 12));
        }
      }
      pos.needsUpdate = true;
      if (P.soft) { A.aSize.needsUpdate = true; A.aAlpha.needsUpdate = true; A.aCol.needsUpdate = true; } else A.color.needsUpdate = true;
    }
    this.updateDebris(dt);
    this.shake *= Math.pow(0.04, dt);
    if (this.rain && typeof Race !== 'undefined' && Race.active) {
      const U = this.rain.U; U.uT.value += dt; U.uC.value.set(Race.cx, Race.cy + 8);
      // lightning: a double strobe, then thunder rolling in a moment later
      this.flashT += dt; this.nextBolt -= dt;
      if (this.nextBolt <= 0) { this.flashT = 0; this.nextBolt = 12 + Math.random() * 22; const dist = Math.random(); setTimeout(() => { if (Race.active && typeof Sound !== 'undefined') Sound.thunder(dist); }, 300 + dist * 2600); }
    }
  },
  flash() { const t = this.flashT; return t < 0.07 ? 1 : t < 0.14 ? 0.15 : t < 0.22 ? 0.75 : Math.max(0, 1 - (t - 0.22) * 3.5) * 0.6; },
};

// image-based lighting: a small HDR sky (gradient, sun, floodlight hot-spots) pre-filtered for glossy reflections
const Env = {
  tex: null, k: 1,
  build(top, hor, gnd, spots) {
    const s = new THREE.Scene();
    const mat = new THREE.ShaderMaterial({ side: THREE.BackSide, depthWrite: false, uniforms: { top: { value: new THREE.Color(top) }, hor: { value: new THREE.Color(hor) }, gnd: { value: new THREE.Color(gnd) } },
      vertexShader: 'varying vec3 vp; void main(){ vp = normalize(position); gl_Position = projectionMatrix * modelViewMatrix * vec4(position,1.0); }',
      fragmentShader: 'uniform vec3 top; uniform vec3 hor; uniform vec3 gnd; varying vec3 vp; void main(){ float y = vp.y; vec3 c = y > 0.0 ? mix(hor, top, pow(y, 0.55)) : mix(hor * 0.7, gnd, pow(min(1.0, -y * 3.0), 0.5)); gl_FragColor = vec4(c, 1.0); }' });
    s.add(new THREE.Mesh(new THREE.SphereGeometry(50, 32, 16), mat));
    for (const [dir, col, size] of spots || []) { const p = new THREE.Mesh(new THREE.PlaneGeometry(size, size * 0.6), new THREE.MeshBasicMaterial({ color: col, side: THREE.DoubleSide })); p.position.copy(new THREE.Vector3(...dir).normalize().multiplyScalar(40)); p.lookAt(0, 0, 0); s.add(p); }
    const pm = new THREE.PMREMGenerator(renderer), rt = pm.fromScene(s, 0.02); pm.dispose();
    s.traverse(o => { if (o.geometry) o.geometry.dispose(); if (o.material) o.material.dispose(); });
    return rt;
  },
  studio() {
    initRenderer();
    // photo studio: darkish cyc with long softboxes so the paint shows shaped highlights, not a flat white sheen
    if (!this.studioRT) this.studioRT = this.build(0x8d959c, 0x6f777e, 0x3c4146, [[[0.1, 1, 0.15], new THREE.Color(5, 5, 5.2), 40], [[1, 0.3, 0.7], new THREE.Color(3.2, 3.2, 3.3), 26], [[-1, 0.35, -0.4], new THREE.Color(2.6, 2.6, 2.7), 26], [[0.2, 0.15, -1], new THREE.Color(1.6, 1.6, 1.7), 30]]);
    this.tex = this.studioRT.texture; this.k = 0.9;
  },
  race(W) {
    if (this.raceRT) this.raceRT.dispose();
    const gnd = new THREE.Color(W.wet ? 0x2a2e33 : 0x4c5244).multiplyScalar(W.night ? 0.2 : 1);
    const spots = [[W.dir, new THREE.Color(W.sun[0]).multiplyScalar(W.sun[1] * (W.night ? 0.8 : 8)), W.wx === 'clear' ? 8 : 34]];
    if (W.flood) for (let k = 0; k < 7; k++) spots.push([[Math.cos(k * 0.9), 0.22, Math.sin(k * 0.9)], new THREE.Color(1, 0.92, 0.78).multiplyScalar(16 * W.flood), 3]);
    this.raceRT = this.build(W.sky[0], W.sky[1], gnd, spots); this.tex = this.raceRT.texture; this.k = W.night ? 1 : 0.8;
  },
};
// wet-road reflection streak: bright at the lamp, smeared towards the viewer with ripple banding
function streakTex() {
  if (streakTex.t) return streakTex.t;
  const cv = document.createElement('canvas'); cv.width = 32; cv.height = 128; const g = cv.getContext('2d'), img = g.createImageData(32, 128);
  for (let y = 0; y < 128; y++) for (let x = 0; x < 32; x++) {
    const v = y / 127, h = Math.abs(x / 31 - 0.5) * 2, band = 0.75 + 0.25 * Math.sin(v * 70 + Math.sin(v * 13) * 3);
    const a = Math.pow(1 - v, 1.6) * Math.max(0, 1 - h * h) * band * Math.min(1, v * 14 + 0.3), k = (y * 32 + x) * 4;
    img.data[k] = img.data[k + 1] = img.data[k + 2] = 255; img.data[k + 3] = Math.round(a * 255);
  }
  g.putImageData(img, 0, 0); streakTex.t = new THREE.CanvasTexture(cv); return streakTex.t;
}

// ---------- layout: the game always runs landscape (rotated when the phone is held upright) ----------
const VIEW = { w: innerWidth, h: innerHeight, rot: false };
function layout() {
  const W = innerWidth, H = innerHeight, rot = H > W, gw = rot ? H : W, gh = rot ? W : H;
  VIEW.w = gw; VIEW.h = gh; VIEW.rot = rot;
  const app = document.getElementById('app'); if (!app) return;
  app.style.width = gw + 'px'; app.style.height = gh + 'px';
  app.style.transform = rot ? `translate(${W}px,0) rotate(90deg)` : 'none';
  const cl = document.documentElement.classList;
  cl.toggle('rot', rot); cl.toggle('land', gw >= 600); cl.toggle('short', gh <= 430);
  if (renderer) { renderer.setSize(gw, gh, false); camera.aspect = gw / gh; camera.updateProjectionMatrix(); if (Post.ok) Post.setSize(); }
}
addEventListener('resize', layout); addEventListener('orientationchange', () => setTimeout(layout, 250));

// ---------- haptics: Android vibration API, iOS 18+ switch-toggle tick; queued ticks flush on the next touch event ----------
const Haptics = {
  on: true, el: null, pend: 0, last: 0,
  init() {
    const l = document.createElement('label'); l.setAttribute('aria-hidden', 'true');
    l.style.cssText = 'position:absolute;left:-40px;top:0;width:1px;height:1px;opacity:0;overflow:hidden';
    const i = document.createElement('input'); i.type = 'checkbox'; i.setAttribute('switch', ''); i.tabIndex = -1;
    l.appendChild(i); document.getElementById('app').appendChild(l); this.el = l;
    l.addEventListener('click', e => e.stopPropagation());
  },
  tick(ms = 10) {
    if (!this.on) return;
    const now = performance.now(); if (now - this.last < 30) { this.pend = Math.min(6, this.pend + 1); return; } this.last = now;
    try { if (navigator.vibrate) navigator.vibrate(ms); } catch (_) {}
    try { if (this.el) this.el.click(); } catch (_) {}
  },
  pulse(n = 1, ms = 18) { if (!this.on) return; this.tick(ms); this.pend = Math.min(6, this.pend + n - 1); },
  flush() { if (this.pend > 0 && performance.now() - this.last > 45) { this.pend--; this.tick(); } },
};

// ---------- input: steering wheel turned by sliding left/right, deadzone + smoothing, pedals, keyboard ----------
const WHEEL_MAX = 2.1, WHEEL_DEAD = 0.08, WHEEL_PX = 90;   // ±120° wheel, full lock after ~85px of slide
const Input = { wheel: 0, wheelId: null, x0: 0, w0: 0, steer: 0, gas: false, brake: false, keys: {}, det: 0 };
// pointer position in game (landscape) coordinates, even when the game is drawn rotated
const gameX = e => VIEW.rot ? e.clientY : e.clientX;
function setupInput() {
  const wheel = document.getElementById('wheel'), svg = wheel.querySelector('svg');
  wheel.addEventListener('pointerdown', e => { e.preventDefault(); Input.wheelId = e.pointerId; Input.x0 = gameX(e); Input.w0 = Input.wheel; try { wheel.setPointerCapture(e.pointerId); } catch (_) {} Haptics.tick(8); });
  wheel.addEventListener('pointermove', e => {
    if (e.pointerId !== Input.wheelId) return;
    const prev = Input.wheel;
    Input.wheel = clamp(Input.w0 + (gameX(e) - Input.x0) / WHEEL_PX * WHEEL_MAX, -WHEEL_MAX, WHEEL_MAX);
    // detent tick every 20° of wheel, a firmer bump at full lock
    const det = Math.round(Input.wheel / 0.35);
    if (det !== Input.det) { Input.det = det; Haptics.tick(6); }
    if (Math.abs(Input.wheel) >= WHEEL_MAX && Math.abs(prev) < WHEEL_MAX) Haptics.pulse(2, 20);
    Haptics.flush();
  });
  const end = e => { if (e.pointerId === Input.wheelId) Input.wheelId = null; };
  wheel.addEventListener('pointerup', end); wheel.addEventListener('pointercancel', end); wheel.addEventListener('lostpointercapture', end);
  Input.svg = svg;
  const btn = (id, key) => { const b = document.getElementById(id); const on = e => { e.preventDefault(); Input[key] = true; b.classList.add('on'); Haptics.tick(12); try { b.setPointerCapture(e.pointerId); } catch (_) {} }; const off = () => { Input[key] = false; b.classList.remove('on'); };
    b.addEventListener('pointerdown', on); b.addEventListener('pointerup', off); b.addEventListener('pointercancel', off); b.addEventListener('lostpointercapture', off);
    b.addEventListener('pointermove', () => Haptics.flush()); };
  btn('gas', 'gas'); btn('brk', 'brake');
  addEventListener('keydown', e => { Input.keys[e.key.toLowerCase()] = true; if (e.key === 'Escape' && Race.active) Race.pause(); });
  addEventListener('keyup', e => { Input.keys[e.key.toLowerCase()] = false; });
  document.getElementById('hud').addEventListener('touchmove', e => e.preventDefault(), { passive: false });
  document.getElementById('hud').addEventListener('touchstart', () => Haptics.flush(), { passive: true });
  Haptics.init();
}
function readInput(dt) {
  const k = Input.keys, kl = k['arrowleft'] || k['a'], kr = k['arrowright'] || k['d'];
  if (kl || kr) Input.wheel = clamp(Input.wheel + ((kr ? 1 : 0) - (kl ? 1 : 0)) * dt * 5, -WHEEL_MAX, WHEEL_MAX);
  else if (Input.wheelId === null) Input.wheel *= Math.exp(-dt * 12);          // self-centres when released
  if (Input.svg) Input.svg.style.transform = `rotate(${Input.wheel}rad)`;
  // deadzone, then a gentle curve for fine control near centre
  const a = Math.abs(Input.wheel), t = a < WHEEL_DEAD ? 0 : (a - WHEEL_DEAD) / (WHEEL_MAX - WHEEL_DEAD);
  const target = Math.sign(Input.wheel) * Math.pow(t, 1.2);
  Input.steer += (target - Input.steer) * Math.min(1, dt * 20);
  let gas = Input.gas, brake = Input.brake;
  if (k['arrowup'] || k['w']) gas = true; if (k['arrowdown'] || k['s']) brake = true;
  return { steer: Input.steer, gas, brake };
}

// ---------- scene building ----------
function initRenderer() {
  if (renderer) return;
  const cv = document.getElementById('view');
  const dpr = Math.min(window.devicePixelRatio || 1, 2);
  renderer = new THREE.WebGLRenderer({ canvas: cv, antialias: true, powerPreference: 'high-performance', stencil: false });
  renderer.setPixelRatio(dpr); renderer.maxDpr = dpr;
  renderer.shadowMap.autoUpdate = false;
  renderer.shadowMap.enabled = true; renderer.shadowMap.type = THREE.PCFShadowMap;
  renderer.outputEncoding = THREE.sRGBEncoding; renderer.toneMapping = THREE.ACESFilmicToneMapping; renderer.toneMappingExposure = 1;
  camera = new THREE.PerspectiveCamera(40, 1, 1, 1200);
  layout();
}

function stripGeo(T, fn, closed = true) {
  // fn(i) -> [x1,y1,x2,y2,r,g,b]; builds a ribbon with hard colour per segment
  const pos = [], col = [];
  for (let i = 0; i < T.N; i++) {
    const a = fn(i), b = fn((i + 1) % T.N); if (!a || !b) continue;
    const y = a[7] || 0.01;
    pos.push(a[0], y, a[1], a[2], y, a[3], b[0], y, b[1], a[2], y, a[3], b[2], y, b[3], b[0], y, b[1]);
    for (let k = 0; k < 6; k++) col.push(a[4], a[5], a[6]);
  }
  const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3)); g.setAttribute('color', new THREE.Float32BufferAttribute(col, 3));
  const uv = []; for (let i = 0; i < pos.length; i += 3) uv.push(pos[i] / 6, pos[i + 2] / 6);
  g.setAttribute('uv', new THREE.Float32BufferAttribute(uv, 2)); g.computeVertexNormals();
  return g;
}
function noiseTex(base, amp, size, stripes) {
  const cv = document.createElement('canvas'); cv.width = cv.height = size; const g = cv.getContext('2d');
  const img = g.createImageData(size, size), R = rng('tex' + base + stripes);
  for (let y = 0; y < size; y++) for (let x = 0; x < size; x++) {
    let v = base + (R() - 0.5) * amp; if (stripes) v += (Math.floor(y / (size / 4)) % 2 ? 1 : -1) * stripes;
    const k = (y * size + x) * 4; img.data[k] = img.data[k + 1] = img.data[k + 2] = clamp(v, 0, 255); img.data[k + 3] = 255;
  }
  g.putImageData(img, 0, 0);
  const t = new THREE.CanvasTexture(cv); t.wrapS = t.wrapT = THREE.RepeatWrapping; t.anisotropy = 4; t.encoding = THREE.sRGBEncoding; return t;
}

// ---------- conditions: time of day x weather ----------
const TOD = {
  morning: { name: 'Morning', sky: [0x6fa6d8, 0xf4d9b8], hemi: [0xfff1e0, 0x5a6650, 0.85], sun: [0xffd6a0, 1.55], dir: [0.85, 0.42, 0.45], fog: 0xe6d9c6, fogK: [2.0, 5.6], exp: 0.95, mist: 0.5, bloom: [2.0, 0.4], grade: [1.1, 1.05, [1.04, 1, 0.94]] },
  day:     { name: 'Day', sky: [0x3f8fd8, 0xd8ebf5], hemi: [0xd8ecff, 0x4a5a3a, 0.55], sun: [0xfff0d8, 1.55], dir: [-0.45, 1, 0.35], fog: 0xcfe1ea, fogK: [2.6, 6.5], exp: 0.92, bloom: [2.4, 0.3], grade: [1.18, 1.08, [1, 1, 1]] },
  dusk:    { name: 'Dusk', sky: [0x27396a, 0xf4a35a], hemi: [0xffc49a, 0x2a2f45, 0.7], sun: [0xff9548, 1.9], dir: [-0.95, 0.32, 0.25], fog: 0xd2946c, fogK: [2.2, 5.8], exp: 1.0, lights: true, flood: 0.55, bloom: [1.1, 0.8], grade: [1.15, 1.08, [1.06, 0.98, 0.92]] },
  night:   { name: 'Night', sky: [0x040814, 0x18213c], hemi: [0x5a6ca0, 0x05060a, 0.16], sun: [0xa9bcff, 0.28], dir: [0.3, 1, -0.4], fog: 0x0a0f1c, fogK: [1.9, 4.6], exp: 1.15, lights: true, flood: 1, stars: true, bloom: [0.65, 1.2], grade: [0.82, 1.1, [0.9, 0.96, 1.12]] },
};
const WX = {
  clear:    { name: 'Clear', grip: 1 },
  overcast: { name: 'Overcast', grip: 0.97, dim: 0.35, hemiK: 1.35, sky: [0x7c8792, 0xc6cdd3], fog: 0xb7c0c6, fogK: 0.8, mix: 0.8 },
  rain:     { name: 'Rain', grip: 0.8, wet: true, dim: 0.12, hemiK: 1.2, sky: [0x434c56, 0x7b858f], fog: 0x77818b, fogK: 0.5, mix: 0.95, mist: 0.3, grade: [0.8, 1.06], expK: 0.9 },
};
function conditions(tod, wx) {
  const T0 = TOD[tod] || TOD.day, X = WX[wx] || WX.clear, C = JSON.parse(JSON.stringify(T0));
  const night = tod === 'night', mixK = (X.mix || 0) * (night ? 0.35 : tod === 'dusk' ? 0.6 : 1);
  const mixc = (a, b, k) => new THREE.Color(a).lerp(new THREE.Color(b), k).getHex();
  if (X.sky) { C.sky = [mixc(T0.sky[0], night ? 0x0a0e18 : X.sky[0], mixK), mixc(T0.sky[1], night ? 0x1c222e : X.sky[1], mixK)]; C.fog = mixc(T0.fog, night ? 0x10151f : X.fog, mixK); }
  if (X.dim) C.sun[1] *= night ? 0.6 : X.dim + (1 - X.dim) * (1 - mixK);
  if (X.hemiK) C.hemi[2] *= night ? 1.1 : X.hemiK;
  if (X.fogK) C.fogK = C.fogK.map(v => v * X.fogK);
  C.grip = X.grip; C.wet = !!X.wet; C.lights = !!(T0.lights || X.wet); C.night = night;
  C.mist = Math.max(T0.mist || 0, X.mist || 0); C.flood = T0.flood || (X.wet ? 0.35 : 0);
  if (X.grade) C.grade = [C.grade[0] * X.grade[0], C.grade[1] * X.grade[1], [0.97, 0.99, 1.04]];
  if (X.expK) C.exp *= X.expK;
  if (X.wet) C.hemi[0] = mixc(C.hemi[0], 0xb4bec8, night ? 0.3 : 0.7);
  C.dark = night ? 1 : tod === 'dusk' ? 0.65 : X.wet ? 0.3 : 0.15;
  C.name = T0.name + (wx !== 'clear' ? ' · ' + X.name : ''); C.tod = tod; C.wx = wx;
  return C;
}
const WEATHER = { clear: 1, overcast: 1, rain: 1 };   // keys used by menus
function glowTex() {
  if (glowTex.t) return glowTex.t;
  const cv = document.createElement('canvas'); cv.width = cv.height = 128; const g = cv.getContext('2d');
  const gr = g.createRadialGradient(64, 64, 0, 64, 64, 64); gr.addColorStop(0, 'rgba(255,255,255,1)'); gr.addColorStop(0.18, 'rgba(255,255,255,0.75)'); gr.addColorStop(0.45, 'rgba(255,255,255,0.18)'); gr.addColorStop(1, 'rgba(255,255,255,0)');
  g.fillStyle = gr; g.fillRect(0, 0, 128, 128); glowTex.t = new THREE.CanvasTexture(cv); return glowTex.t;
}
// wet tarmac roughness: glossy standing water in patches and along the racing line
function wetTex() {
  if (wetTex.t) return wetTex.t;
  const S = 256, cv = document.createElement('canvas'); cv.width = cv.height = S; const g = cv.getContext('2d'); g.fillStyle = 'rgb(150,150,150)'; g.fillRect(0, 0, S, S);
  for (let k = 0; k < 70; k++) { const x = Math.random() * S, y = Math.random() * S, r = 10 + Math.random() * 46, v = 40 + Math.random() * 70; for (const ox of [-S, 0, S]) for (const oy of [-S, 0, S]) { const gr = g.createRadialGradient(x + ox, y + oy, 0, x + ox, y + oy, r); gr.addColorStop(0, `rgba(${v},${v},${v},0.85)`); gr.addColorStop(1, `rgba(${v},${v},${v},0)`); g.fillStyle = gr; g.fillRect(x + ox - r, y + oy - r, r * 2, r * 2); } }
  const t = new THREE.CanvasTexture(cv); t.wrapS = t.wrapT = THREE.RepeatWrapping; wetTex.t = t; return t;
}
function puddleTex() {
  if (puddleTex.t) return puddleTex.t;
  const S = 128, cv = document.createElement('canvas'); cv.width = cv.height = S; const g = cv.getContext('2d'); g.fillStyle = '#000'; g.fillRect(0, 0, S, S);
  for (let k = 0; k < 9; k++) { const a = Math.random() * 6.28, d = Math.random() * 26, x = 64 + Math.cos(a) * d, y = 64 + Math.sin(a) * d, r = 16 + Math.random() * 24, gr = g.createRadialGradient(x, y, r * 0.55, x, y, r); gr.addColorStop(0, 'rgba(255,255,255,0.95)'); gr.addColorStop(1, 'rgba(255,255,255,0)'); g.fillStyle = gr; g.fillRect(0, 0, S, S); }
  puddleTex.t = new THREE.CanvasTexture(cv); return puddleTex.t;
}
// soft volumetric shaft: bright at the source (cone apex), fading with distance and towards the silhouette
function volMat(color, k) {
  return new THREE.ShaderMaterial({ transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, side: THREE.DoubleSide, fog: false,
    uniforms: { col: { value: new THREE.Color(color) }, k: { value: k } },
    vertexShader: 'varying float vH; varying vec3 vN; varying vec3 vV; void main(){ vH = uv.y; vec4 mv = modelViewMatrix * vec4(position,1.0); vN = normalize(normalMatrix * normal); vV = normalize(-mv.xyz); gl_Position = projectionMatrix * mv; }',
    fragmentShader: 'uniform vec3 col; uniform float k; varying float vH; varying vec3 vN; varying vec3 vV; void main(){ float e = pow(abs(dot(normalize(vN), normalize(vV))), 1.6); float a = k * e * pow(vH, 1.4); gl_FragColor = vec4(col * a, a); }' });
}
// per-car light rig: a glow on every headlamp, one beam + light shaft per side (each dies with its lamp),
// tail glows and brake flare, and on a wet track mirrored streaks of every lamp on the road
function addCarLights(car, W) {
  const L = car.L2, Wd = car.W2, root = car.mesh, dk = W.dark ?? 1, out = { tail: [], head: [], beams: [], cones: [], refl: [] };
  const spr = (color, sx, sy, x, y, z) => { const s = new THREE.Sprite(new THREE.SpriteMaterial({ map: glowTex(), color, blending: THREE.AdditiveBlending, depthWrite: false, transparent: true, opacity: 0 })); s.scale.set(sx, sy, 1); s.position.set(x, y, z); root.add(s); return s; };
  for (const s of [-1, 1]) {
    out.tail.push(spr(new THREE.Color(1, 0.12, 0.06).multiplyScalar(2.5), 1.4, 0.9, -L - 0.12, 0.76, s * Wd * 0.58));
    for (const zz of [0.47, 0.77]) { const h = spr(new THREE.Color(1, 0.95, 0.85).multiplyScalar(2.3), 0.95, 0.7, L + 0.1, 0.605, s * Wd * zz); h.userData.side = s; out.head.push(h); }
  }
  if (W.lights) for (const s of [-1, 1]) {
    const bm = headlightBeam(car, (W.night ? 0.42 : 0.34) * dk, Wd * 1.45, s * Wd * 0.62); bm.rotation.z += s * 0.035; bm.userData.side = s; root.add(bm); out.beams.push(bm);
    const cg = new THREE.ConeGeometry(1.25, 11, 18, 1, true); cg.translate(0, -5.5, 0); cg.rotateZ(Math.PI / 2);
    const cone = new THREE.Mesh(cg, volMat(0xfff0d8, (W.night ? 0.12 : 0.09) * dk)); cone.position.set(L + 0.08, 0.605, s * Wd * 0.62); cone.rotation.y = -s * 0.035; cone.userData.side = s; root.add(cone); out.cones.push(cone);
  }
  if (W.wet) {
    const mk = (color, lx, lz, len, wid, k, tail, side) => { const m = new THREE.Mesh(new THREE.PlaneGeometry(wid, len), new THREE.MeshBasicMaterial({ map: streakTex(), color, transparent: true, opacity: k, blending: THREE.AdditiveBlending, depthWrite: false })); m.rotation.x = -Math.PI / 2; m.userData = { lx, lz, len, k, tail, side }; m.visible = false; scene.add(m); out.refl.push(m); };
    for (const s of [-1, 1]) {
      mk(new THREE.Color(1, 0.1, 0.04).multiplyScalar(1.5), -L - 0.05, s * Wd * 0.58, 3.4, 0.45, 0.25 + 0.5 * dk, true, s);
      mk(new THREE.Color(1, 0.94, 0.82).multiplyScalar(1.3), L + 0.05, s * Wd * 0.62, 4.6, 0.55, 0.15 + 0.6 * dk, false, s);
    }
  }
  car.lightRig = out; car.lightsOn = W.lights; car.night = W.night; car.dark = dk;
}

// ---------- bloom post-processing (HDR scene -> bright pass -> blur -> ACES + sRGB composite) ----------
const Post = {
  ok: false, tried: false,
  init() {
    this.tried = true;
    try {
      const gl2 = renderer.capabilities.isWebGL2, ext = renderer.extensions;
      if (!gl2 || !(ext.get('EXT_color_buffer_float') || ext.get('EXT_color_buffer_half_float'))) return;
      const opt = { type: THREE.HalfFloatType, depthBuffer: true };
      this.rtScene = new THREE.WebGLRenderTarget(4, 4, opt);
      this.rtA = new THREE.WebGLRenderTarget(4, 4, { type: THREE.HalfFloatType, depthBuffer: false }); this.rtB = this.rtA.clone();
      this.cam = new THREE.OrthographicCamera(-1, 1, 1, -1, 0, 1); this.sc = new THREE.Scene();
      const vs = 'varying vec2 vUv; void main(){ vUv = uv; gl_Position = vec4(position.xy, 0.0, 1.0); }';
      this.bright = new THREE.ShaderMaterial({ uniforms: { t: { value: null }, thr: { value: 1.2 } }, vertexShader: vs,
        fragmentShader: 'uniform sampler2D t; uniform float thr; varying vec2 vUv; void main(){ vec3 c = texture2D(t, vUv).rgb; float l = dot(c, vec3(0.2126,0.7152,0.0722)); gl_FragColor = vec4(c * smoothstep(thr, thr * 1.6, l), 1.0); }' });
      this.blur = new THREE.ShaderMaterial({ uniforms: { t: { value: null }, dir: { value: new THREE.Vector2() } }, vertexShader: vs,
        fragmentShader: 'uniform sampler2D t; uniform vec2 dir; varying vec2 vUv; void main(){ vec3 c = texture2D(t, vUv).rgb * 0.2270; c += (texture2D(t, vUv + dir * 1.3846).rgb + texture2D(t, vUv - dir * 1.3846).rgb) * 0.3162; c += (texture2D(t, vUv + dir * 3.2308).rgb + texture2D(t, vUv - dir * 3.2308).rgb) * 0.0703; gl_FragColor = vec4(c, 1.0); }' });
      // composite: edge-aware anti-aliasing, bloom add, filmic ACES (same curve three.js uses) and sRGB output
      this.comp = new THREE.ShaderMaterial({ uniforms: { tS: { value: null }, tB: { value: null }, exp: { value: 1 }, str: { value: 0.6 }, px: { value: new THREE.Vector2() }, sat: { value: 1 }, con: { value: 1 }, tint: { value: new THREE.Vector3(1, 1, 1) } }, vertexShader: vs,
        fragmentShader: [
          'uniform sampler2D tS; uniform sampler2D tB; uniform float exp; uniform float str; uniform vec2 px; uniform float sat; uniform float con; uniform vec3 tint; varying vec2 vUv;',
          'const vec3 LW = vec3(0.2126, 0.7152, 0.0722);',
          'vec3 RRT(vec3 v){ vec3 a = v * (v + 0.0245786) - 0.000090537; vec3 b = v * (0.983729 * v + 0.4329510) + 0.238081; return a / b; }',
          'vec3 aces(vec3 c){ const mat3 I = mat3(vec3(0.59719,0.07600,0.02840), vec3(0.35458,0.90834,0.13383), vec3(0.04823,0.01566,0.83777)); const mat3 O = mat3(vec3(1.60475,-0.10208,-0.00327), vec3(-0.53108,1.10813,-0.07276), vec3(-0.07367,-0.00605,1.07602)); c *= 1.0 / 0.6; c = I * c; c = RRT(c); c = O * c; return clamp(c, 0.0, 1.0); }',
          'vec3 srgb(vec3 c){ return mix(pow(c, vec3(0.41666)) * 1.055 - 0.055, c * 12.92, vec3(lessThanEqual(c, vec3(0.0031308)))); }',
          'float lum(vec3 c){ return log(1.0 + dot(c, LW)); }',
          'void main(){',
          '  vec3 c = texture2D(tS, vUv).rgb, n = texture2D(tS, vUv + vec2(0.0, px.y)).rgb, s = texture2D(tS, vUv - vec2(0.0, px.y)).rgb, e = texture2D(tS, vUv + vec2(px.x, 0.0)).rgb, w = texture2D(tS, vUv - vec2(px.x, 0.0)).rgb;',
          '  float lc = lum(c), ln = lum(n), ls = lum(s), le = lum(e), lw = lum(w);',
          '  float hi = max(max(max(ln, ls), max(le, lw)), lc), lo = min(min(min(ln, ls), min(le, lw)), lc);',
          '  float k = smoothstep(0.04, 0.16, hi - lo) * 0.6;',
          '  c = mix(c, (n + s + e + w) * 0.25, k * 0.5);',
          '  vec3 col = c + texture2D(tB, vUv).rgb * str;',
          '  vec3 o = srgb(aces(col * exp)); float l = dot(o, LW); o = mix(vec3(l), o, sat); o = (o - 0.5) * con + 0.5; o *= tint;',
          '  gl_FragColor = vec4(clamp(o, 0.0, 1.0), 1.0);',
          '}'].join('\n') });
      this.quad = new THREE.Mesh(new THREE.PlaneGeometry(2, 2), this.comp); this.quad.frustumCulled = false; this.sc.add(this.quad);
      this.ok = true; this.setSize();
    } catch (e) { this.ok = false; }
  },
  setSize() {
    if (!this.ok) return; const v = renderer.getDrawingBufferSize(new THREE.Vector2());
    this.rtScene.setSize(v.x, v.y); const qx = Math.max(1, Math.floor(v.x / 4)), qy = Math.max(1, Math.floor(v.y / 4));
    this.rtA.setSize(qx, qy); this.rtB.setSize(qx, qy); this.px = new THREE.Vector2(1 / qx, 1 / qy); this.comp.uniforms.px.value.set(1 / v.x, 1 / v.y);
  },
  pass(mat, target) { this.quad.material = mat; renderer.setRenderTarget(target); renderer.render(this.sc, this.cam); },
  render(scene, camera, W) {
    if (!this.tried) this.init();
    if (!this.ok) { renderer.toneMappingExposure = W.exp; renderer.render(scene, camera); return; }
    renderer.setRenderTarget(this.rtScene); renderer.render(scene, camera);
    this.bright.uniforms.t.value = this.rtScene.texture; this.bright.uniforms.thr.value = W.bloom[0]; this.pass(this.bright, this.rtA);
    for (const s of [1, 2.2]) {
      this.blur.uniforms.t.value = this.rtA.texture; this.blur.uniforms.dir.value.set(this.px.x * s, 0); this.pass(this.blur, this.rtB);
      this.blur.uniforms.t.value = this.rtB.texture; this.blur.uniforms.dir.value.set(0, this.px.y * s); this.pass(this.blur, this.rtA);
    }
    this.comp.uniforms.tS.value = this.rtScene.texture; this.comp.uniforms.tB.value = this.rtA.texture; this.comp.uniforms.exp.value = W.exp; this.comp.uniforms.str.value = W.bloom[1]; const gr = W.grade || [1, 1, [1, 1, 1]]; this.comp.uniforms.sat.value = gr[0]; this.comp.uniforms.con.value = gr[1]; this.comp.uniforms.tint.value.set(...gr[2]);
    this.pass(this.comp, null);
  },
};

const lin = v => Math.pow(v, 2.2);           // sRGB-ish value -> linear for raw vertex colours
function canvasTex(cv) { const t = new THREE.CanvasTexture(cv); t.encoding = THREE.sRGBEncoding; t.anisotropy = 4; return t; }
function boardTex(text, bg, fg, sub) {
  const cv = document.createElement('canvas'); cv.width = 512; cv.height = 96; const g = cv.getContext('2d');
  g.fillStyle = bg; g.fillRect(0, 0, 512, 96); g.fillStyle = fg; g.font = 'italic 800 54px Saira, system-ui, sans-serif'; g.textAlign = 'center'; g.textBaseline = 'middle';
  g.fillText(text, 256, sub ? 40 : 50); if (sub) { g.font = '600 20px Saira, system-ui, sans-serif'; g.fillText(sub, 256, 78); }
  return canvasTex(cv);
}

function headlightBeam(car, op, width, z) {
  if (!headlightBeam.tex) {
    const cv = document.createElement('canvas'); cv.width = 64; cv.height = 128; const x = cv.getContext('2d');
    const gr = x.createRadialGradient(32, 128, 4, 32, 110, 120); gr.addColorStop(0, 'rgba(255,240,210,1)'); gr.addColorStop(0.5, 'rgba(255,230,190,0.35)'); gr.addColorStop(1, 'rgba(255,230,190,0)');
    x.fillStyle = gr; x.beginPath(); x.moveTo(26, 128); x.lineTo(0, 0); x.lineTo(64, 0); x.lineTo(38, 128); x.fill();
    headlightBeam.tex = canvasTex(cv);
  }
  const g = new THREE.PlaneGeometry(width || car.W2 * 2.6, 11); g.translate(0, 5.5, 0);
  const m = new THREE.Mesh(g, new THREE.MeshBasicMaterial({ map: headlightBeam.tex, transparent: true, opacity: op, blending: THREE.AdditiveBlending, depthWrite: false }));
  m.rotation.x = -Math.PI / 2; m.rotation.z = -Math.PI / 2; m.position.set(car.L2, 0.06, z || 0); return m;
}

function buildScene(T, W) {
  scene = new THREE.Scene();
  W = W || WEATHER.clear;
  renderer.toneMappingExposure = W.exp;
  // sky dome with a vertical gradient
  const skyMat = new THREE.ShaderMaterial({ side: THREE.BackSide, depthWrite: false, fog: false,
    uniforms: { top: { value: new THREE.Color(W.sky[0]) }, hor: { value: new THREE.Color(W.sky[1]) } },
    vertexShader: 'varying vec3 vp; void main(){ vp = normalize(position); gl_Position = projectionMatrix * modelViewMatrix * vec4(position,1.0); }',
    fragmentShader: 'uniform vec3 top; uniform vec3 hor; varying vec3 vp; void main(){ float h = clamp(vp.y*1.6,0.0,1.0); gl_FragColor = vec4(mix(hor, top, pow(h,0.7)),1.0); }' });
  const sky = new THREE.Mesh(new THREE.SphereGeometry(900, 24, 12), skyMat); scene.add(sky); T.sky = sky;
  scene.background = new THREE.Color(W.fog); scene.fog = new THREE.Fog(W.fog, 160, 520);
  const hemi = new THREE.HemisphereLight(W.hemi[0], W.hemi[1], W.hemi[2]); scene.add(hemi); T.hemi = hemi; T.hemiI = W.hemi[2];
  Env.race(W);
  const sun = new THREE.DirectionalLight(W.sun[0], W.sun[1]); sun.castShadow = true;
  sun.shadow.mapSize.set(1024, 1024); const sc = sun.shadow.camera; sc.left = -50; sc.right = 50; sc.top = 50; sc.bottom = -50; sc.near = 10; sc.far = 300;
  sun.shadow.bias = -0.0006; sun.shadow.normalBias = 0.02; sun.shadow.camera.layers.enable(1); scene.add(sun); scene.add(sun.target); T.sun = sun;
  const d = new THREE.Vector3(...W.dir).normalize(); T.sunOff = d.multiplyScalar(110);
  let minX = 1e9, maxX = -1e9, minY = 1e9, maxY = -1e9;
  for (let i = 0; i < T.N; i++) { minX = Math.min(minX, T.x[i]); maxX = Math.max(maxX, T.x[i]); minY = Math.min(minY, T.y[i]); maxY = Math.max(maxY, T.y[i]); }
  T.bounds = { minX, maxX, minY, maxY };
  const gw = maxX - minX + 1200, gh = maxY - minY + 1200, gt = noiseTex(225, 26, 128, 9); gt.repeat.set(gw / 24, gh / 24);
  const gc = new THREE.Color(T.def.ground); if (W.wet) { gc.lerp(new THREE.Color(0x4a524a), 0.35); gc.multiplyScalar(0.7); } if (W.night) gc.multiplyScalar(0.55); if (W.tod === 'dusk') gc.lerp(new THREE.Color(0x8a7a50), 0.2);
  const ground = new THREE.Mesh(new THREE.PlaneGeometry(gw, gh), new THREE.MeshLambertMaterial({ color: gc, map: gt })); ground.receiveShadow = true;
  ground.rotation.x = -Math.PI / 2; ground.position.set((minX + maxX) / 2, 0, (minY + maxY) / 2); scene.add(ground);
  // road surfaces: phong so a wet track gets a real sheen from the sun
  // road: PBR so a wet track mirrors the sky and lights, with patchy standing water
  const vc = W.wet ? new THREE.MeshStandardMaterial({ vertexColors: true, side: THREE.DoubleSide, map: noiseTex(238, 34, 128, 0), metalness: 0, roughness: 0.5, roughnessMap: wetTex(), envMap: Env.tex, envMapIntensity: 1.15 })
    : new THREE.MeshPhongMaterial({ vertexColors: true, side: THREE.DoubleSide, map: noiseTex(238, 34, 128, 0), shininess: 12, specular: 0x101010 });
  if (W.wet) vc.color.setScalar(0.5);
  const addR = (g, mat) => { const m = new THREE.Mesh(g, mat || vc); m.receiveShadow = true; scene.add(m); return m; };
  const P = (i, o) => [T.x[i] + T.nx[i] * o, T.y[i] + T.ny[i] * o];
  const L = (r, g, b) => [lin(r), lin(g), lin(b)];
  addR(stripGeo(T, i => { const a = P(i, -WALL), b = P(i, WALL); return [...a, ...b, ...L(0.66, 0.68, 0.64), 0.012]; }));
  addR(stripGeo(T, i => { const a = P(i, -HW), b = P(i, HW); return [...a, ...b, ...L(0.36, 0.37, 0.39), 0.02]; }));
  // rubbered-in racing line
  addR(stripGeo(T, i => { const o = T.line[i], a = P(i, o - 1.1), b = P(i, o + 1.1); return [...a, ...b, ...L(0.29, 0.295, 0.31), 0.022]; }));
  for (const sg of [-1, 1]) {
    addR(stripGeo(T, i => { const a = P(i, sg * (HW - 0.55)), b = P(i, sg * (HW - 0.3)); return [...a, ...b, ...L(0.95, 0.95, 0.95), 0.03]; }));
    addR(stripGeo(T, i => {
      const k = T.curv[i]; if (Math.abs(k) < 1 / 75) return null;
      const a = P(i, sg * HW), b = P(i, sg * (HW + 1.3)), red = Math.floor(i / 1.5) % 2 === 0;
      return [...a, ...b, ...(red ? L(0.86, 0.17, 0.17) : L(0.97, 0.97, 0.97)), 0.035];
    }));
    // gravel traps on the outside of the tighter corners
    addR(stripGeo(T, i => {
      const k = T.curv[i], out = k > 0 ? -1 : 1; if (Math.abs(k) < 1 / 65 || out !== sg) return null;
      const a = P(i, sg * (HW + 1.35)), b = P(i, sg * (WALL - 0.3)); return [...a, ...b, ...L(0.82, 0.73, 0.55), 0.016];
    }), new THREE.MeshLambertMaterial({ vertexColors: true, side: THREE.DoubleSide, map: noiseTex(225, 70, 64, 0) }));
  }
  // painted grid slots
  const gridMat = new THREE.MeshBasicMaterial({ color: 0xf2f2f2 });
  for (let k = 0; k < 9; k++) {
    const row = Math.floor(k / 2), back = 9 + row * 9 + (k % 2) * 3.5, i = (T.N - Math.round((back - 2.6) / T.ds) + T.N) % T.N, lat = (k % 2 ? 3.2 : -3.2);
    const [x, y] = P(i, lat), m = new THREE.Mesh(new THREE.PlaneGeometry(0.25, 2.6), gridMat);
    m.rotation.x = -Math.PI / 2; m.rotation.z = -Math.atan2(T.ty[i], T.tx[i]); m.position.set(x, 0.03, y); scene.add(m);
  }
  // barriers: concrete blocks alternating white / red with a dark base
  const wallPos = [], wallCol = [];
  for (const sg of [-1, 1]) for (let i = 0; i < T.N; i++) {
    const j = (i + 1) % T.N, a = P(i, sg * (WALL + 0.25)), b = P(j, sg * (WALL + 0.25));
    const blk = Math.floor(i / 3) % 2 === 0, c = blk ? L(0.95, 0.95, 0.95) : L(0.84, 0.2, 0.22);
    const q = (h0, h1, cc) => { wallPos.push(a[0], h0, a[1], b[0], h0, b[1], a[0], h1, a[1], b[0], h0, b[1], b[0], h1, b[1], a[0], h1, a[1]); for (let k = 0; k < 6; k++) wallCol.push(...cc); };
    q(0, 0.25, L(0.22, 0.23, 0.26)); q(0.25, 1.0, c);
  }
  const wg = new THREE.BufferGeometry(); wg.setAttribute('position', new THREE.Float32BufferAttribute(wallPos, 3)); wg.setAttribute('color', new THREE.Float32BufferAttribute(wallCol, 3)); wg.computeVertexNormals();
  { const wm = new THREE.Mesh(wg, new THREE.MeshLambertMaterial({ vertexColors: true, side: THREE.DoubleSide })); wm.castShadow = true; wm.receiveShadow = true; scene.add(wm); }
  // start/finish line + gantry
  const cv = document.createElement('canvas'); cv.width = 128; cv.height = 16; const g = cv.getContext('2d');
  for (let x = 0; x < 16; x++) for (let y = 0; y < 2; y++) { g.fillStyle = (x + y) % 2 ? '#111' : '#fff'; g.fillRect(x * 8, y * 8, 8, 8); }
  const line = new THREE.Mesh(new THREE.PlaneGeometry(HW * 2, 1.6), new THREE.MeshBasicMaterial({ map: canvasTex(cv) }));
  line.rotation.x = -Math.PI / 2; line.rotation.z = -Math.atan2(T.ty[0], T.tx[0]) + Math.PI / 2; line.position.set(T.x[0], 0.04, T.y[0]); scene.add(line);
  const gantry = new THREE.Group(), gm = new THREE.MeshLambertMaterial({ color: 0x2a2e36 });
  const post = new THREE.BoxGeometry(0.6, 7, 0.6);
  for (const sg of [-1, 1]) { const p = new THREE.Mesh(post, gm); p.position.set(0, 3.5, sg * (WALL + 0.8)); p.castShadow = true; gantry.add(p); }
  const gtx = boardTex('SLIPSTREAM', '#C80ADC', '#ffffff');
  const beam = new THREE.Mesh(new THREE.BoxGeometry(1.2, 1.6, WALL * 2 + 2.2), [gm, gm, gm, gm, new THREE.MeshBasicMaterial({ map: gtx }), new THREE.MeshBasicMaterial({ map: gtx })]);
  beam.position.y = 7; beam.castShadow = true; gantry.add(beam);
  gantry.position.set(T.x[0], 0, T.y[0]); gantry.rotation.y = -Math.atan2(T.ty[0], T.tx[0]); scene.add(gantry);
  const R = rng(T.def.id);
  const farOK = (x, y, min) => { for (let i = 0; i < T.N; i += 3) if ((T.x[i] - x) ** 2 + (T.y[i] - y) ** 2 < min * min) return false; return true; };
  const im = (geo, mat, list, setup, shadow = true) => { const m = new THREE.InstancedMesh(geo, mat, Math.max(1, list.length)); const o = new THREE.Object3D(), c = new THREE.Color(); list.forEach((it, k) => { setup(o, c, it); o.updateMatrix(); m.setMatrixAt(k, o.matrix); m.setColorAt(k, c); }); m.count = list.length; m.castShadow = shadow; m.receiveShadow = true; scene.add(m); return m; };
  const yaw = i => -Math.atan2(T.ty[i], T.tx[i]);
  // tyre walls in front of the barrier on the outside of corners
  const tyres = [];
  for (let i = 0; i < T.N; i += 1) { const k = T.curv[i]; if (Math.abs(k) < 1 / 60) continue; const sg = k > 0 ? -1 : 1; for (const row of [0, 1]) { const [x, y] = P(i, sg * (WALL - 0.3 - row * 0.62)); tyres.push([x, y, i, row]); } }
  const tyG = new THREE.CylinderGeometry(0.32, 0.32, 0.95, 10); tyG.translate(0, 0.475, 0);
  im(tyG, new THREE.MeshLambertMaterial(), tyres, (o, c, [x, y, i, row]) => { o.position.set(x, 0, y); o.rotation.set(0, 0, 0); o.scale.set(1, 1, 1); c.set(row ? 0x1a1b1e : (Math.floor(i / 2) % 3 === 0 ? 0xd62b2b : 0x18191c)); });
  // advertising boards along the straights
  const ads = [boardTex('REBEL SECTOR', '#111317', '#ffffff', 'GAME DESIGN'), boardTex('VOLTA OIL', '#f5c400', '#111317'), boardTex('KESTREL TYRES', '#0e4fa8', '#ffffff'), boardTex('SLIPSTREAM', '#ffffff', '#C80ADC')].map(t => new THREE.MeshLambertMaterial({ map: t }));
  const boardG = new THREE.PlaneGeometry(7, 1.05);
  for (let i = 0, n = 0; i < T.N; i += 9) {
    if (Math.abs(T.curv[i]) > 1 / 220) continue;
    const sg = n % 2 ? 1 : -1; n++;
    const [x, y] = P(i, sg * (WALL + 0.4)), m = new THREE.Mesh(boardG, ads[n % ads.length]);
    m.position.set(x, 1.35, y); m.rotation.y = yaw(i) + (sg > 0 ? Math.PI : 0); m.castShadow = true; scene.add(m);
    const st = new THREE.Mesh(new THREE.BoxGeometry(7, 0.1, 0.1), gm); st.position.set(x, 0.8, y); st.rotation.y = yaw(i); scene.add(st);
  }
  // distance boards before corner entries
  const dbMat = [3, 2, 1].map(nm => { const c2 = document.createElement('canvas'); c2.width = c2.height = 64; const x2 = c2.getContext('2d'); x2.fillStyle = '#fff'; x2.fillRect(0, 0, 64, 64); x2.fillStyle = '#111'; x2.font = '800 44px Saira, sans-serif'; x2.textAlign = 'center'; x2.textBaseline = 'middle'; x2.fillText(nm, 32, 35); return new THREE.MeshLambertMaterial({ map: canvasTex(c2) }); });
  for (let i = 0; i < T.N; i++) {
    const k0 = Math.abs(T.curv[(i - 1 + T.N) % T.N]), k1 = Math.abs(T.curv[i]);
    if (!(k0 < 1 / 70 && k1 >= 1 / 70)) continue;
    const sg = T.curv[i] > 0 ? -1 : 1;
    [3, 2, 1].forEach((nm, j) => { const ii = (i - Math.round(nm * 33 / T.ds) + T.N) % T.N, [x, y] = P(ii, sg * (WALL + 1.2)); const b2 = new THREE.Mesh(new THREE.BoxGeometry(0.08, 1.1, 1.1), dbMat[j]); b2.position.set(x, 1.6, y); b2.rotation.y = yaw(ii); b2.castShadow = true; scene.add(b2); });
  }
  // pit building, pit wall and control tower along the start straight
  {
    const i0 = (T.N - Math.round(70 / T.ds)) % T.N, i1 = T.N - Math.round(6 / T.ds), im2 = Math.round((i0 + i1) / 2);
    const [x, y] = P(im2, -(WALL + 16)), len = (i1 - i0) * T.ds;
    if (farOK(x, y, WALL + 10)) {
      const grp = new THREE.Group(); grp.position.set(x, 0, y); grp.rotation.y = yaw(im2);
      const box = (w, h, dd, col, px, py, pz) => { const mm = new THREE.Mesh(new THREE.BoxGeometry(w, h, dd), new THREE.MeshLambertMaterial({ color: col })); mm.position.set(px, py, pz); mm.castShadow = true; mm.receiveShadow = true; grp.add(mm); return mm; };
      box(len, 5, 10, 0xaeb5bd, 0, 2.5, 0); box(len + 2, 0.4, 13, 0x3a3f48, 0, 5.2, 1.5); box(len, 0.6, 0.3, 0xC80ADC, 0, 4.7, 5.05);
      for (let k = 0; k < Math.floor(len / 6); k++) box(4.4, 3.4, 0.2, 0x23272e, -len / 2 + 3 + k * 6, 1.7, 5.02);
      box(6, 12, 6, 0xc3c8ce, len / 2 - 4, 6, -1); box(7, 2.2, 7, 0x2a3140, len / 2 - 4, 13, -1);
      box(len, 1.1, 0.5, 0xdadde1, 0, 0.55, 9.5);
      scene.add(grp);
    }
  }
  // grandstands with a crowd
  const stands = [], crowd = [];
  for (let i = 30; i < T.N; i += Math.floor(T.N / 4)) {
    const [x, y] = P(i, WALL + 14); if (!farOK(x, y, WALL + 9)) continue;
    stands.push([x, y, i]);
    for (let r2 = 0; r2 < 4; r2++) for (let c2 = 0; c2 < 34; c2++) if (R() < 0.8) {
      const lx = -12 + c2 * 0.72 + (R() - 0.5) * 0.2, lz = -2.2 + r2 * 1.3, yy = yaw(i), cs = Math.cos(yy), sn = Math.sin(yy);
      crowd.push([x + lx * cs + lz * sn, y - lx * sn + lz * cs, 1.0 + r2 * 0.8, R()]);
    }
  }
  for (const [x, y, i] of stands) {
    const grp = new THREE.Group(); grp.position.set(x, 0, y); grp.rotation.y = yaw(i);
    for (let r2 = 0; r2 < 4; r2++) { const st = new THREE.Mesh(new THREE.BoxGeometry(25, 0.8 + r2 * 0.8, 1.3), new THREE.MeshLambertMaterial({ color: 0x8b929c })); st.position.set(0, (0.8 + r2 * 0.8) / 2, -2.2 + r2 * 1.3); st.castShadow = true; st.receiveShadow = true; grp.add(st); }
    const roof = new THREE.Mesh(new THREE.BoxGeometry(26, 0.25, 6.5), new THREE.MeshLambertMaterial({ color: 0x4a525e })); roof.position.set(0, 5.4, -0.4); roof.castShadow = true; grp.add(roof);
    for (const px of [-12, 0, 12]) { const pl = new THREE.Mesh(new THREE.BoxGeometry(0.25, 5.4, 0.25), new THREE.MeshLambertMaterial({ color: 0x3a3f48 })); pl.position.set(px, 2.7, 2.6); grp.add(pl); }
    scene.add(grp);
  }
  const pal = [0xe5484d, 0x1f6feb, 0xf5c400, 0xffffff, 0x16a36a, 0xff7a00, 0xC80ADC, 0x222831];
  im(new THREE.BoxGeometry(0.42, 0.7, 0.32), new THREE.MeshLambertMaterial(), crowd, (o, c, [x, y, h, r2]) => { o.position.set(x, h + 0.35, y); c.set(pal[Math.floor(r2 * pal.length)]); }, false);
  // marshal posts and floodlight towers
  const posts = [], towers = [];
  for (let i = 0; i < T.N; i += Math.round(110 / T.ds)) { const sg = (i / Math.round(110 / T.ds)) % 2 ? 1 : -1, [x, y] = P(i, sg * (WALL + 3)); if (farOK(x, y, WALL + 2)) posts.push([x, y, i]); }
  for (let i = 20; i < T.N; i += Math.round(85 / T.ds)) { const sg = (i % 2) ? 1 : -1, [x, y] = P(i, sg * (WALL + 6)); if (farOK(x, y, WALL + 4)) towers.push([x, y]); }
  im(new THREE.BoxGeometry(2, 2.2, 2), new THREE.MeshLambertMaterial(), posts, (o, c, [x, y, i]) => { o.position.set(x, 1.1, y); o.rotation.set(0, yaw(i), 0); c.set(0xff7a00); });
  const tw = new THREE.CylinderGeometry(0.18, 0.25, 16, 6); tw.translate(0, 8, 0);
  im(tw, new THREE.MeshLambertMaterial(), towers, (o, c, [x, y]) => { o.position.set(x, 0, y); c.set(0x6a717b); });
  const lampOn = W.flood > 0;
  im(new THREE.BoxGeometry(2.4, 1.2, 0.5), new THREE.MeshBasicMaterial({ color: lampOn ? new THREE.Color(1, 0.95, 0.82).multiplyScalar(4 * W.flood + 1) : new THREE.Color(0xb8bdc4) }), towers, (o, c, [x, y]) => { o.position.set(x, 16.4, y); c.set(0xffffff); }, false);
  T.towers = towers.map(([x, y]) => { let bi = 0, bd = 1e9; for (let i = 0; i < T.N; i += 2) { const d2 = (T.x[i] - x) ** 2 + (T.y[i] - y) ** 2; if (d2 < bd) { bd = d2; bi = i; } } return [x, y, T.x[bi], T.y[bi]]; });
  T.flood = null;
  if (lampOn) {
    // light pools on the track, volumetric shafts through the air, and four real lights that follow the camera
    const poolMat = new THREE.MeshBasicMaterial({ map: glowTex(), color: new THREE.Color(1, 0.9, 0.72).multiplyScalar((W.wet ? 0.3 : 0.42) * W.flood), transparent: true, blending: THREE.AdditiveBlending, depthWrite: false });
    const shaftMat = volMat(0xffe9c8, 0.07 * W.flood * (W.wet ? 1.8 : 1));
    for (const [x, y, cx2, cy2] of T.towers) {
      const px = x * 0.35 + cx2 * 0.65, py = y * 0.35 + cy2 * 0.65;
      const pool = new THREE.Mesh(new THREE.PlaneGeometry(34, 34), poolMat); pool.rotation.x = -Math.PI / 2; pool.position.set(px, 0.05, py); scene.add(pool);
      const lamp = new THREE.Vector3(x, 16.4, y), dir = new THREE.Vector3(px, 0, py).sub(lamp), len = dir.length();
      const cg = new THREE.ConeGeometry(11, len, 24, 1, true); cg.translate(0, -len / 2, 0);
      const sh = new THREE.Mesh(cg, shaftMat); sh.position.copy(lamp); sh.quaternion.setFromUnitVectors(new THREE.Vector3(0, -1, 0), dir.normalize()); scene.add(sh);
      const halo = new THREE.Sprite(new THREE.SpriteMaterial({ map: glowTex(), color: new THREE.Color(1, 0.92, 0.75).multiplyScalar(2.2 * W.flood), blending: THREE.AdditiveBlending, depthWrite: false, transparent: true })); halo.scale.set(9, 9, 1); halo.position.copy(lamp); scene.add(halo);
    }
    T.flood = [0, 1].map(() => { const pl = new THREE.PointLight(0xffe2b8, 1.9 * W.flood, 52, 1.3); scene.add(pl); return pl; });
    // wet track: each nearby floodlight mirrored in the tarmac as a long shimmering streak towards the camera
    if (W.wet) T.floodRefl = [0, 1, 2, 3].map(() => { const m = new THREE.Mesh(new THREE.PlaneGeometry(1.8, 14), new THREE.MeshBasicMaterial({ map: streakTex(), color: new THREE.Color(1, 0.88, 0.66).multiplyScalar(0.75 * W.flood), transparent: true, blending: THREE.AdditiveBlending, depthWrite: false })); m.rotation.x = -Math.PI / 2; scene.add(m); return m; });
  }
  if (W.stars) {
    const n = 900, sp = new Float32Array(n * 3); for (let k = 0; k < n; k++) { const u = Math.random() * Math.PI * 2, v = Math.random() * 0.9 + 0.1, r = 850; sp[k * 3] = Math.cos(u) * Math.sqrt(1 - v * v) * r; sp[k * 3 + 1] = v * r; sp[k * 3 + 2] = Math.sin(u) * Math.sqrt(1 - v * v) * r; }
    const sg = new THREE.BufferGeometry(); sg.setAttribute('position', new THREE.BufferAttribute(sp, 3));
    const stars = new THREE.Points(sg, new THREE.PointsMaterial({ color: 0xffffff, size: 1.6, sizeAttenuation: false, fog: false, transparent: true, opacity: 0.85 })); T.sky.add(stars);
  }
  T.mist = null;
  if (W.mist) {
    // low drifting mist sheets
    const mc = document.createElement('canvas'); mc.width = mc.height = 256; const mg = mc.getContext('2d');
    for (let k = 0; k < 60; k++) { const x = Math.random() * 256, y = Math.random() * 256, r = 30 + Math.random() * 60, gr = mg.createRadialGradient(x, y, 0, x, y, r); gr.addColorStop(0, 'rgba(255,255,255,0.22)'); gr.addColorStop(1, 'rgba(255,255,255,0)'); mg.fillStyle = gr; mg.fillRect(0, 0, 256, 256); }
    const mt = new THREE.CanvasTexture(mc); mt.wrapS = mt.wrapT = THREE.RepeatWrapping; mt.repeat.set(gw / 160, gh / 160);
    T.mist = [];
    for (let k = 0; k < 2; k++) { const m = new THREE.Mesh(new THREE.PlaneGeometry(gw, gh), new THREE.MeshBasicMaterial({ map: mt.clone(), color: W.night ? 0x6d7690 : W.wet ? new THREE.Color(W.fog).multiplyScalar(1.1) : 0xffffff, transparent: true, opacity: W.mist * (0.6 + k * 0.3), depthWrite: false })); m.material.map.needsUpdate = true; m.rotation.x = -Math.PI / 2; m.position.set((minX + maxX) / 2, 1.2 + k * 1.6, (minY + maxY) / 2); m.userData.vx = 0.4 + k * 0.3; scene.add(m); T.mist.push(m); }
  }
  // trees and buildings (seeded)
  const conifers = [], broad = [], blds = [];
  for (let n = 0; n < 1100 && conifers.length + broad.length + blds.length < 480; n++) {
    const i = Math.floor(R() * T.N), sg = R() < 0.5 ? -1 : 1, isB = T.def.city ? R() < 0.7 : R() < 0.08, dd = WALL + (isB ? (T.def.city ? 16 : 38) : 9) + R() * 70;
    const [x, y] = P(i, sg * dd); if (!farOK(x, y, dd - 2 > WALL + 8 ? WALL + (isB ? 14 : 8) : WALL + 8)) continue;
    (isB ? blds : R() < 0.5 ? conifers : broad).push([x, y, R(), dd]);
  }
  const tg2 = new THREE.ConeGeometry(2.2, 6.5, 8); tg2.translate(0, 4.8, 0);
  im(tg2, new THREE.MeshLambertMaterial(), conifers, (o, c, [x, y, r, dd]) => { o.position.set(x, 0, y); const s = (0.6 + r * 0.6) * (dd < 28 ? 0.75 : 1); o.scale.set(s, s, s); o.rotation.set(0, r * 6, 0); c.setHSL(0.3 + r * 0.05, 0.42, 0.22 + r * 0.08); });
  const crownG = new THREE.IcosahedronGeometry(2.6, 1); crownG.translate(0, 4.6, 0);
  im(crownG, new THREE.MeshLambertMaterial(), broad, (o, c, [x, y, r, dd]) => { o.position.set(x, 0, y); const s = (0.6 + r * 0.6) * (dd < 28 ? 0.75 : 1); o.scale.set(s, s * 0.9, s); o.rotation.set(0, r * 6, 0); c.setHSL(0.22 + r * 0.08, 0.45, 0.28 + r * 0.1); });
  const trunk = new THREE.CylinderGeometry(0.25, 0.35, 2.4, 6); trunk.translate(0, 1.2, 0);
  im(trunk, new THREE.MeshLambertMaterial(), [...conifers, ...broad], (o, c, [x, y, r, dd]) => { o.position.set(x, 0, y); const s = (0.6 + r * 0.6) * (dd < 28 ? 0.75 : 1); o.scale.set(s, s, s); c.set(0x6b4a33); });
  const bg = new THREE.BoxGeometry(1, 1, 1); bg.translate(0, 0.5, 0);
  im(bg, new THREE.MeshLambertMaterial(), blds, (o, c, [x, y, r, dd]) => { o.position.set(x, 0, y); o.scale.set(10 + r * 12, Math.min(6 + r * (T.def.city ? 30 : 8), 4 + (dd - WALL) * 0.45), 10 + ((r * 7) % 1) * 12); o.rotation.set(0, r * 3, 0); const pl = [0xe9e4da, 0xd5dde4, 0xf2efe9, 0xc9d3cf, 0xb7c3cc, 0xeadfd0]; c.set(pl[Math.floor(r * 6)]); });
  // wet weather: mirror-flat puddles with ragged edges, lying in the road where water collects
  if (W.wet) {
    const pm = new THREE.MeshStandardMaterial({ color: 0x1e2226, roughness: 0.03, metalness: 0, envMap: Env.tex, envMapIntensity: 1.6, alphaMap: puddleTex(), transparent: true, depthWrite: false, polygonOffset: true, polygonOffsetFactor: -3 });
    for (let k = 0; k < 34; k++) { const i = Math.floor(R() * T.N), [x, y] = P(i, (R() - 0.5) * HW * 1.7); const pd = new THREE.Mesh(new THREE.PlaneGeometry(1, 1), pm); pd.rotation.set(-Math.PI / 2, 0, R() * 6.28); pd.scale.set(2 + R() * 4, 1.2 + R() * 2.4, 1); pd.position.set(x, 0.028, y); pd.receiveShadow = true; scene.add(pd); }
  }
  FX.init(scene, W);
}

// ---------- race ----------
const Race = {
  active: false, paused: false,
  start(cfg) {
    initRenderer();
    this.cfg = cfg; this.T = buildTrack(trackById(cfg.trackId)); const T = this.T;
    const wk = WX[cfg.weather] ? cfg.weather : 'clear', tk = TOD[cfg.time] ? cfg.time : 'day';
    this.weather = conditions(tk, wk); this.weatherKey = wk;
    buildScene(T, this.weather);
    this.cars = []; this.ais = [];
    const entries = cfg.grid; // array of entries in grid order
    entries.forEach((e, k) => {
      const car = new Car(carById(e.carId), { name: e.name, isPlayer: e.isPlayer, color: e.color, up: e.up, dmg: e.dmg, scene, num: k + 1 });
      car.weatherGrip = this.weather.grip;
      addCarLights(car, this.weather);
      const row = Math.floor(k / 2), back = 9 + row * 9 + (k % 2) * 3.5;
      const i = (T.N - Math.round(back / T.ds) + T.N) % T.N, lat = (k % 2 ? 3.2 : -3.2);
      car.x = T.x[i] + T.nx[i] * lat; car.y = T.y[i] + T.ny[i] * lat; car.hd = Math.atan2(T.ty[i], T.tx[i]);
      car.idx = i; car.laps = -1; car.prog = -1 * T.N + i; car.entry = e;
      this.cars.push(car);
      if (e.isPlayer) {
        this.player = car;
        if (this.weather.lights) { const sp = new THREE.SpotLight(0xfff0d8, this.weather.night ? 3.2 : 1.6, 60, 0.5, 0.65, 1.2); sp.position.set(car.L2 + 0.1, 0.8, 0); sp.target.position.set(car.L2 + 22, 0, 0); car.mesh.add(sp, sp.target); car.spot = sp; car.spotI = sp.intensity * (this.weather.dark ?? 1) * (this.weather.night ? 1 : 1.6); }
      } else this.ais.push(new AIDriver(car, T, e.skill));
    });
    this.time = -3.2; this.acc = 0; this.last = performance.now(); this.lapStart = 0; this.best = null; this.lapTimes = [];
    this.done = false; this.endTimer = 0; this.seen = {};
    this.cx = this.player.x; this.cy = this.player.y; this.perfN = 0; this.perfT = 0; this.zoom = (typeof S !== 'undefined' && S.zoom != null) ? S.zoom : 1;
    this.active = true; this.paused = false; camera.clearViewOffset();
    renderer.setPixelRatio(Math.min(renderer.maxDpr, Race.lastPr || 1.75)); layout();
    UI.showHUD(true); HUD.init(this);
    { const gr = this.weather.grade || [1, 1]; const v = document.getElementById('view'); v.style.filter = (typeof S !== 'undefined' && S.gfx === 'max') ? '' : `saturate(${gr[0]}) contrast(${gr[1]})`; }
    renderer.shadowMap.needsUpdate = true;
    setTimeout(() => HUD.toast(this.weather.name + (this.weather.wet ? ' · wet track, less grip' : this.weather.lights ? ' · lights on' : ''), 0), 400);
    Sound.init();
    if (!this.raf) this.loop();
  },
  pause() { if (!this.active || this.done) return; this.paused = true; Sound.silence(); UI.pauseMenu(true); },
  resume() { this.paused = false; this.last = performance.now(); UI.pauseMenu(false); },
  quit() { Race.lastPr = Math.max(1.25, renderer.getPixelRatio()); renderer.setPixelRatio(renderer.maxDpr); layout(); document.getElementById('view').style.filter = ''; renderer.shadowMap.needsUpdate = true; this.active = false; this.paused = false; Sound.silence(); UI.pauseMenu(false); UI.showHUD(false); },
  retire() { this.player.retired = true; this.finishRace(); },
  loop() {
    this.raf = requestAnimationFrame(() => this.loop());
    if (!this.active) { this.raf && cancelAnimationFrame(this.raf); this.raf = null; return; }
    const now = performance.now(); let dt = Math.min(0.05, (now - this.last) / 1000); this.last = now;
    // dynamic resolution: trade pixel density for a steady 60fps (checked every second)
    if (!this.paused) {
      this.perfN = (this.perfN || 0) + 1; this.perfT = (this.perfT || 0) + dt;
      if (this.perfT > 0.5) {
        const avg = this.perfT / this.perfN, pr = renderer.getPixelRatio();
        if (avg > 0.0178 && pr > 1) { renderer.setPixelRatio(Math.max(1, pr - (avg > 0.024 ? 0.35 : 0.2))); layout(); this.goodSecs = 0; }
        else if (avg < 0.0168) { this.goodSecs = (this.goodSecs || 0) + 0.5; if (this.goodSecs >= 4 && pr < renderer.maxDpr) { renderer.setPixelRatio(Math.min(renderer.maxDpr, pr + 0.125)); layout(); this.goodSecs = 0; } }
        else this.goodSecs = 0;
        this.perfN = 0; this.perfT = 0;
      }
    }
    if (!this.paused) this.update(dt);
    this.draw(dt);
  },
  update(dt) {
    const T = this.T, h = 1 / 120;
    const inp = readInput(dt), P = this.player;
    P.steerIn = inp.steer;
    const fwd = P.fwdSpeed;
    if (P.finished || P.retired) { P.throttle = 0; P.brake = 0.4; }
    else if (inp.brake && !inp.gas) { if (fwd > 0.8 && !P.reverse) { P.brake = 1; P.throttle = 0; } else { P.reverse = true; P.throttle = 1; P.brake = 0; } }
    else if (inp.gas) { if (P.reverse && fwd < -0.6) { P.brake = 1; P.throttle = 0; } else { P.reverse = false; P.throttle = 1; P.brake = 0; } }
    else { P.throttle = 0; P.brake = 0; }
    this.acc += dt;
    let steps = 0;
    while (this.acc >= h && steps < 10) {
      this.acc -= h; steps++;
      this.time += h;
      const go = this.time >= 0;
      if (go) for (const ai of this.ais) ai.update(h, this.cars, this.time);
      for (const c of this.cars) {
        c.px = c.x; c.py = c.y; c.phd = c.hd;
        if (!go) { c.vx = c.vy = c.w = 0; continue; }
        c.step(h, T);
      }
      if (go) {
        for (let a = 0; a < this.cars.length; a++) for (let b = a + 1; b < this.cars.length; b++) carCollide(this.cars[a], this.cars[b]);
        for (const c of this.cars) wallCollide(c, T, h);
        for (const c of this.cars) this.track(c);
      }
    }
    if (steps >= 10) this.acc = 0;
    // effects per frame
    for (const c of this.cars) {
      const e = c.dmg.engine;
      if (e < 0.6 && Math.random() < (0.6 - e) * 2.2 * dt * 30) { const [fx, fy] = [Math.cos(c.hd), Math.sin(c.hd)]; FX.puff(c.x + fx * c.L2 * 0.6, c.y + fy * c.L2 * 0.6, 1.1, e < 0.3, c.vx, c.vy); }
      if (this.weather.wet && c.speed > 6) for (let i = 0; i < 4; i++) { const W = c.wheels[i]; if (c.dmg.wheels[i].off) continue; const n = dt * c.speed * (i < 2 ? 0.35 : 1.1); for (let k = Math.floor(n + Math.random()); k > 0; k--) FX.spray(W.wx, W.wy, c.vx, c.vy, i >= 2 && c.speed > 22 && Math.random() < 0.3); }
      c.wheels.forEach((W, i) => {
        const D = c.dmg.wheels[i];
        if (W.onGrass && c.speed > 6 && Math.random() < dt * 9) FX.dust(W.wx, W.wy, c.vx, c.vy);
        if (W.slip > 0.45 && c.speed > 5) { FX.skid(W, W.wx, W.wy, D.off); if (W.slip > 0.75 && Math.random() < dt * 14) FX.puff(W.wx, W.wy, 0.4, false, c.vx, c.vy); } else W.lastSkid = null;
        if ((D.off || (D.punct && c.speed > 10)) && c.speed > 3 && Math.random() < dt * (D.off ? 40 : 12)) FX.spark(W.wx, W.wy, 0.1, D.off ? 3 : 1, c.vx, c.vy);
      });
    }
    FX.update(dt);
    // player events -> toasts
    while (P.events.length) { const ev = P.events.shift(); if (ev.once) { if (this.seen[ev.once]) continue; this.seen[ev.once] = 1; } HUD.toast(ev.msg, ev.lvl); if (ev.lvl >= 2) Haptics.pulse(ev.lvl, 25); }
    // rumble on kerbs / grass / bare hub, light buzz when the tyres are sliding
    this.rumbleT = (this.rumbleT || 0) - dt;
    if (this.rumbleT <= 0 && P.speed > 6) {
      const T = this.T, off = Math.abs(lateralAt(T, P.idx, P.x, P.y)), kerb = off > HW - 1 && off < HW + 1.6 && Math.abs(T.curv[P.idx]) > 1 / 75;
      const grass = P.wheels.some(W => W.onGrass), hub = P.dmg.wheels.some(w => w.off);
      if (kerb || grass || hub) { Haptics.tick(8); this.rumbleT = hub ? 0.07 : 0.11; }
      else if (P.slip > 0.6) { Haptics.tick(5); this.rumbleT = 0.18; }
    }
    for (const c of this.cars) if (!c.isPlayer) c.events.length = 0;
    // audio
    Sound.update(this, dt);
    // end conditions
    if (!this.done && (P.finished || P.wrecked)) { this.done = true; this.endTimer = P.wrecked ? 3 : 2.5; HUD.banner(P.wrecked ? 'Wrecked — DNF' : 'Finished · P' + (this.order().indexOf(P) + 1)); }
    if (this.done) { this.endTimer -= dt; if (this.endTimer <= 0) this.finishRace(); }
    HUD.update(this, dt);
  },
  track(c) {
    const T = this.T;
    let ni = nearestIdx(T, c.x, c.y, c.idx, 14);
    if ((T.x[ni] - c.x) ** 2 + (T.y[ni] - c.y) ** 2 > 400) ni = nearestIdx(T, c.x, c.y, -1, 0);
    if (c.idx > T.N * 0.75 && ni < T.N * 0.25) {
      c.laps++;
      if (c.isPlayer && c.laps >= 1) { Sound.lap(); const lt = this.time - this.lapStart; this.lapTimes.push(lt); if (!this.best || lt < this.best) this.best = lt; if (c.laps < this.cfg.laps) HUD.toast('Lap ' + c.laps + ' · ' + fmtTime(lt), 0); }
      if (c.isPlayer) this.lapStart = this.time;
    } else if (c.idx < T.N * 0.25 && ni > T.N * 0.75) c.laps--;
    c.idx = ni; c.prog = c.laps * T.N + ni;
    if (!c.finished && c.laps >= this.cfg.laps) { c.finished = true; c.finishTime = this.time; }
  },
  order() {
    return [...this.cars].sort((a, b) => {
      const ka = a.retired || a.wrecked ? 2 : a.finished ? 0 : 1, kb = b.retired || b.wrecked ? 2 : b.finished ? 0 : 1;
      if (ka !== kb) return ka - kb;
      if (ka === 0) return a.finishTime - b.finishTime;
      return b.prog - a.prog;
    });
  },
  finishRace() {
    if (!this.active) return;
    const ord = this.order();
    const res = ord.map((c, k) => ({ name: c.name, isPlayer: c.isPlayer, carName: c.spec.name, color: c.color, dnf: !!(c.wrecked || c.retired), pos: k + 1, time: c.finished ? c.finishTime : null }));
    const P = this.player;
    const out = { results: res, playerPos: ord.indexOf(P) + 1, dnf: !!(P.wrecked || P.retired), best: this.best, dmg: P.serializeDamage(), report: damageReport(P) };
    this.quit();
    this.cfg.onFinish(out);
  },
  draw(dt) {
    if (!scene) return;
    // render every car between its last two physics states so motion is smooth at any frame rate
    const alpha = this.paused ? 1 : clamp(this.acc / (1 / 120), 0, 1);
    for (const c of this.cars) c.render(alpha);
    const P = this.player, ix = P.ix ?? P.x, iy = P.iy ?? P.y;
    // camera: fixed angle, never rotates; critically-damped follow of the interpolated car with a gentle,
    // heavily smoothed look-ahead (raw velocity is noisy in collisions, so it is filtered first)
    const Z = [40, 50, 64][this.zoom] || 50;
    const fv = 1 - Math.exp(-dt * 2.2);
    this.svx = (this.svx ?? 0) + (P.vx - (this.svx ?? 0)) * fv; this.svy = (this.svy ?? 0) + (P.vy - (this.svy ?? 0)) * fv;
    const tx = ix + this.svx * 0.32, ty = iy + this.svy * 0.32;
    const w0 = 4.5, e = Math.exp(-w0 * dt);
    this.cvx = this.cvx ?? 0; this.cvy = this.cvy ?? 0;
    const ex = this.cx - tx, ey = this.cy - ty;
    const nx = (ex + (this.cvx + w0 * ex) * dt) * e, ny = (ey + (this.cvy + w0 * ey) * dt) * e;
    this.cvx = (this.cvx - w0 * (this.cvx + w0 * ex) * dt) * e; this.cvy = (this.cvy - w0 * (this.cvy + w0 * ey) * dt) * e;
    this.cx = tx + nx; this.cy = ty + ny;
    const sh = FX.shake, tt = performance.now() / 1000, jx = Math.sin(tt * 47) * sh * 0.5, jy = Math.sin(tt * 39 + 1.3) * sh * 0.5;
    camera.position.set(this.cx + jx, Z * 0.9 + jy, this.cy + Z * 0.5);
    camera.lookAt(this.cx, 0, this.cy);
    const W = this.weather; scene.fog.near = Z * W.fogK[0]; scene.fog.far = Z * W.fogK[1];
    const sun = this.T.sun, so = this.T.sunOff; sun.position.set(this.cx + so.x, so.y, this.cy + so.z); sun.target.position.set(this.cx, 0, this.cy);
    this.T.sky.position.copy(camera.position);
    // floodlights: real point lights follow the four towers nearest the camera
    if (this.T.flood) { const tw = this.T.towers.map(t => [t, (t[0] - this.cx) ** 2 + (t[1] - this.cy) ** 2]).sort((a, b) => a[1] - b[1]); this.T.flood.forEach((pl, k) => { const t = tw[k]; if (t) pl.position.set(t[0][0] * 0.7 + t[0][2] * 0.3, 13, t[0][1] * 0.7 + t[0][3] * 0.3); }); }
    if (this.T.mist) for (const m of this.T.mist) { m.position.x += m.userData.vx * dt; m.material.map.offset.x += dt * 0.004; }
    if (FX.rain) { const f = FX.flash(); this.T.hemi.intensity = this.T.hemiI * (1 + f * 6); this.T.hemi.color.setHex(W.hemi[0]).lerp(this._flashC || (this._flashC = new THREE.Color(0xdde6ff)), f * 0.8); }
    if (this.T.floodRefl) {
      // mirror point of each lamp on the ground, as seen from the camera, then smeared towards the viewer
      const cp = camera.position, near = this.T.towers.map(t => [t, (t[0] - this.cx) ** 2 + (t[1] - this.cy) ** 2]).sort((a, b) => a[1] - b[1]);
      this.T.floodRefl.forEach((m, k) => { const t = near[k]; if (!t) { m.visible = false; return; } const lx = t[0][0], lz = t[0][1], H = 16.4, f = cp.y / (cp.y + H); m.visible = true; m.position.set(cp.x + (lx - cp.x) * f, 0.05, cp.z + (lz - cp.z) * f + 6); });
    }
    this.fN = (this.fN || 0) + 1; if (this.fN % 2 === 0 || dt === 0) renderer.shadowMap.needsUpdate = true;
    if (typeof S !== 'undefined' && S.gfx === 'max') Post.render(scene, camera, this.weather);
    else { renderer.toneMappingExposure = this.weather.exp; renderer.render(scene, camera); }
  },
};

function fmtTime(t) { if (t == null) return '—'; const m = Math.floor(t / 60), s = t - m * 60; return m + ':' + (s < 10 ? '0' : '') + s.toFixed(2); }

function damageReport(car) {
  const d = car.dmg, out = [], P = d.parts;
  const lost = Object.keys(P).filter(k => k !== 'glass' && P[k] <= 0 && (k !== 'spoiler' || car.spec.spoiler)).map(k => PART_LABELS[k]);
  d.wheels.forEach((w, i) => { if (w.off) out.push('Lost ' + WHEEL_NAMES[i] + ' wheel'); else if (w.punct) out.push(WHEEL_NAMES[i] + ' tyre punctured'); if (Math.abs(w.toe) > 0.02) out.push(WHEEL_NAMES[i] + ' suspension bent'); });
  if (d.engine < 0.95) out.push('Engine ' + Math.round(d.engine * 100) + '%');
  if (d.steer < 0.95) out.push('Steering ' + Math.round(d.steer * 100) + '%');
  if (P.glass < 0.6) out.push('Windscreen cracked');
  return { list: out, lost };
}

// ---------- HUD ----------
const HUD = {
  init(race) {
    this.el = id => document.getElementById(id);
    this.t = 0; this.lastDmg = -1;
    const T = race.T, cv = this.el('mini'), g = cv.getContext('2d'), b = T.bounds;
    const S = cv.width, pad = 10, sc = (S - pad * 2) / Math.max(b.maxX - b.minX, b.maxY - b.minY);
    this.map = (x, y) => [pad + (x - b.minX) * sc + ((S - pad * 2) - (b.maxX - b.minX) * sc) / 2, pad + (y - b.minY) * sc + ((S - pad * 2) - (b.maxY - b.minY) * sc) / 2];
    const off = document.createElement('canvas'); off.width = off.height = S; const og = off.getContext('2d');
    og.lineWidth = 5; og.strokeStyle = 'rgba(255,255,255,0.9)'; og.lineJoin = 'round'; og.beginPath();
    for (let i = 0; i <= T.N; i += 2) { const [x, y] = this.map(T.x[i % T.N], T.y[i % T.N]); i ? og.lineTo(x, y) : og.moveTo(x, y); }
    og.closePath(); og.stroke(); this.mapBg = off; this.mg = g;
    this.el('toasts').innerHTML = ''; this.el('banner').className = 'banner';
    this.el('lights').className = 'lights show';
  },
  toast(msg, lvl) {
    const box = this.el('toasts'), d = document.createElement('div');
    d.className = 'toast l' + (lvl || 0); d.textContent = msg; box.prepend(d);
    while (box.children.length > 3) box.lastChild.remove();
    setTimeout(() => d.classList.add('out'), 2600); setTimeout(() => d.remove(), 3200);
  },
  banner(txt) { const b = this.el('banner'); b.textContent = txt; b.className = 'banner show'; },
  update(race, dt) {
    const P = race.player, el = this.el;
    // start lights
    const L = el('lights');
    if (race.time < 0) { const n = Math.min(3, Math.floor((race.time + 3.2) / 1.0) + 1); if (L.dataset.n !== String(n)) { Haptics.tick(15); Sound.beep(false); } L.dataset.n = n; L.className = 'lights show'; }
    else if (race.time < 1.2) { if (L.dataset.n !== 'go') { Haptics.pulse(2, 30); Sound.beep(true); } L.dataset.n = 'go'; L.className = 'lights show go'; } else L.className = 'lights';
    this.t -= dt; if (this.t > 0) return; this.t = 0.1;
    const ord = race.order(), pos = ord.indexOf(P) + 1;
    el('pos').innerHTML = 'P' + pos + '<small>/' + race.cars.length + '</small>';
    el('lap').textContent = 'Lap ' + clamp(P.laps + 1, 1, race.cfg.laps) + '/' + race.cfg.laps;
    el('time').textContent = fmtTime(Math.max(0, race.time - race.lapStart)) + (race.best ? ' · best ' + fmtTime(race.best) : '');
    el('spd').textContent = Math.round(Math.abs(P.fwdSpeed) * 3.6);
    el('gear').textContent = P.reverse ? 'R' : 'km/h';
    // wrong way
    const T = race.T, i = P.idx, wrong = race.time > 2 && P.speed > 3 && (Math.cos(P.hd) * T.tx[i] + Math.sin(P.hd) * T.ty[i]) < -0.3 && !P.reverse;
    el('wrong').style.display = wrong ? 'block' : 'none';
    // minimap
    const g = this.mg, S = g.canvas.width; g.clearRect(0, 0, S, S); g.drawImage(this.mapBg, 0, 0);
    for (const c of race.cars) { const [x, y] = this.map(c.x, c.y); g.fillStyle = c.isPlayer ? '#C80ADC' : c.wrecked ? '#777' : '#20242b'; g.beginPath(); g.arc(x, y, c.isPlayer ? 5 : 3.5, 0, 7); g.fill(); if (c.isPlayer) { g.strokeStyle = '#fff'; g.lineWidth = 2; g.stroke(); } }
    // damage panel
    if (P.dmgVer !== this.lastDmg) { this.lastDmg = P.dmgVer; drawDamage(el('dmg'), P.dmg); }
  },
};

function dmgColor(v) { return v < 0.08 ? '#2fbf71' : v < 0.35 ? '#f2c230' : v < 0.7 ? '#f07a2a' : '#e5484d'; }
function drawDamage(svg, d) {
  const z = d.zone, w = d.wheels, P = d.parts;
  const wc = x => x.off ? 'transparent' : x.punct ? '#e5484d' : dmgColor(1 - x.hp + Math.abs(x.toe) * 4);
  const ws = x => x.off ? 'stroke="#e5484d" stroke-dasharray="3 2"' : '';
  svg.innerHTML = `
  <rect x="8" y="10" width="11" height="17" rx="3" fill="${wc(w[0])}" ${ws(w[0])}/><rect x="45" y="10" width="11" height="17" rx="3" fill="${wc(w[1])}" ${ws(w[1])}/>
  <rect x="8" y="61" width="11" height="17" rx="3" fill="${wc(w[2])}" ${ws(w[2])}/><rect x="45" y="61" width="11" height="17" rx="3" fill="${wc(w[3])}" ${ws(w[3])}/>
  <path d="M20 8 Q32 0 44 8 L44 26 L20 26 Z" fill="${dmgColor(z.f)}"/>
  <rect x="20" y="28" width="10" height="34" fill="${dmgColor(z.l)}"/><rect x="34" y="28" width="10" height="34" fill="${dmgColor(z.rt)}"/>
  <path d="M20 64 L44 64 L44 80 Q32 86 20 80 Z" fill="${dmgColor(z.r)}"/>
  <rect x="26" y="34" width="12" height="16" rx="2" fill="${P.glass < 0.6 ? '#cfd6dd' : '#2a3440'}"/>
  <text x="32" y="98" text-anchor="middle" font-size="10" fill="${dmgColor(1 - d.engine)}" font-weight="700">ENG ${Math.round(d.engine * 100)}%</text>`;
}
