// ===== Detailed car model: classic boxy touring coupe =====
// All coordinates are car-local: x forward, y up, z to the car's right. Units are metres.
const CM = {
  M(x = 0, y = 0, z = 0, rx = 0, ry = 0, rz = 0, sx = 1, sy = 1, sz = 1) {
    const o = new THREE.Object3D(); o.position.set(x, y, z); o.rotation.set(rx, ry, rz); o.scale.set(sx, sy, sz); o.updateMatrix(); return o.matrix;
  },
  densify(pts, step, closed = true) {
    const out = [], n = pts.length;
    for (let i = 0; i < (closed ? n : n - 1); i++) {
      const a = pts[i], b = pts[(i + 1) % n], k = Math.max(1, Math.ceil(Math.hypot(b[0] - a[0], b[1] - a[1]) / step));
      for (let j = 0; j < k; j++) out.push([a[0] + (b[0] - a[0]) * j / k, a[1] + (b[1] - a[1]) * j / k]);
    }
    if (!closed) out.push(pts[n - 1]);
    return out;
  },
  shape(pts) { const s = new THREE.Shape(); s.moveTo(pts[0][0], pts[0][1]); for (let i = 1; i < pts.length; i++) s.lineTo(pts[i][0], pts[i][1]); s.closePath(); return s; },
  extrude(pts, depth, bevel = 0, steps = 1, segs = 2) {
    const g = new THREE.ExtrudeGeometry(this.shape(pts), { depth: Math.max(0.001, depth - bevel * 2), steps, bevelEnabled: bevel > 0, bevelThickness: bevel, bevelSize: bevel, bevelSegments: segs, curveSegments: 6 });
    g.translate(0, 0, -(depth - bevel * 2) / 2); return g;
  },
  arc(cx, cy, r, a0, a1, n) { const p = []; for (let i = 0; i <= n; i++) { const t = a0 + (a1 - a0) * i / n; p.push([cx + Math.cos(t) * r, cy + Math.sin(t) * r]); } return p; },
};

// Collects coloured, tagged triangles into one vertex-coloured geometry (one draw call)
// Smooth shading across soft edges, crisp across hard creases. Groups of coincident vertices are cached
// from the undeformed shape so normals can be recomputed cheaply after every dent.
function smoothNormals(g, creaseDeg = 40) {
  if (g.index) { g.computeVertexNormals(); return; }
  const pos = g.attributes.position.array, n = pos.length / 3, fn = new Float32Array(n * 3);
  for (let f = 0; f < n; f += 3) {
    const a = f * 3, b = a + 3, c = a + 6;
    const ux = pos[b] - pos[a], uy = pos[b + 1] - pos[a + 1], uz = pos[b + 2] - pos[a + 2];
    const vx = pos[c] - pos[a], vy = pos[c + 1] - pos[a + 1], vz = pos[c + 2] - pos[a + 2];
    let nx = uy * vz - uz * vy, ny = uz * vx - ux * vz, nz = ux * vy - uy * vx; const l = Math.hypot(nx, ny, nz) || 1; nx /= l; ny /= l; nz /= l;
    for (let k = 0; k < 3; k++) { fn[a + k * 3] = nx; fn[a + k * 3 + 1] = ny; fn[a + k * 3 + 2] = nz; }
  }
  let groups = g.userData.groups;
  if (!groups) {
    const base = g.userData.base || pos, map = new Map();
    for (let i = 0; i < n; i++) { const k = Math.round(base[i * 3] * 500) + ',' + Math.round(base[i * 3 + 1] * 500) + ',' + Math.round(base[i * 3 + 2] * 500); let a = map.get(k); if (!a) map.set(k, a = []); a.push(i); }
    groups = g.userData.groups = [...map.values()];
  }
  const out = new Float32Array(n * 3), ct = Math.cos(creaseDeg * Math.PI / 180);
  for (const grp of groups) for (const i of grp) {
    let sx = 0, sy = 0, sz = 0;
    for (const j of grp) if (fn[i * 3] * fn[j * 3] + fn[i * 3 + 1] * fn[j * 3 + 1] + fn[i * 3 + 2] * fn[j * 3 + 2] > ct) { sx += fn[j * 3]; sy += fn[j * 3 + 1]; sz += fn[j * 3 + 2]; }
    const l = Math.hypot(sx, sy, sz) || 1; out[i * 3] = sx / l; out[i * 3 + 1] = sy / l; out[i * 3 + 2] = sz / l;
  }
  const na = g.attributes.normal;
  if (na && na.array.length === out.length) { na.array.set(out); na.needsUpdate = true; } else g.setAttribute('normal', new THREE.BufferAttribute(out, 3));
}

// re-shade only the surface around a dent: vertices flagged as moved, every vertex sharing a face with them, and every
// vertex coincident with those. Cost scales with the dent, not the whole car.
function smoothNormalsPartial(g, flags, creaseDeg = 40) {
  if (!g.userData.groups) { smoothNormals(g, creaseDeg); flags.fill(0); return; }
  const pos = g.attributes.position.array, n = pos.length / 3, groups = g.userData.groups;
  let gi = g.userData.gi; if (!gi) { gi = g.userData.gi = new Int32Array(n); groups.forEach((grp, k) => { for (const i of grp) gi[i] = k; }); }
  const seen = g.userData.seenG || (g.userData.seenG = new Uint8Array(groups.length)), list = [];
  const touch = i => { const k = gi[i]; if (!seen[k]) { seen[k] = 1; list.push(k); } };
  for (let i = 0; i < n; i++) if (flags[i]) { const f = i - i % 3; touch(f); touch(f + 1); touch(f + 2); flags[i] = 0; }
  // faces of every vertex in the touched groups need their normals
  const fnc = g.userData.fnc || (g.userData.fnc = new Float32Array(n)), stamp = (g.userData.stamp = (g.userData.stamp || 0) + 1);
  const fst = g.userData.fst || (g.userData.fst = new Int32Array(n / 3));
  const faceN = f => {
    if (fst[f] === stamp) return; fst[f] = stamp; const a = f * 9, b = a + 3, c = a + 6;
    const ux = pos[b] - pos[a], uy = pos[b + 1] - pos[a + 1], uz = pos[b + 2] - pos[a + 2], vx = pos[c] - pos[a], vy = pos[c + 1] - pos[a + 1], vz = pos[c + 2] - pos[a + 2];
    let nx = uy * vz - uz * vy, ny = uz * vx - ux * vz, nz = ux * vy - uy * vx; const l = Math.hypot(nx, ny, nz) || 1; fnc[f * 3] = nx / l; fnc[f * 3 + 1] = ny / l; fnc[f * 3 + 2] = nz / l;
  };
  const na = g.attributes.normal.array, ct = Math.cos(creaseDeg * Math.PI / 180);
  for (const k of list) {
    const grp = groups[k]; for (const i of grp) faceN((i / 3) | 0);
    for (const i of grp) {
      const fi = ((i / 3) | 0) * 3; let sx = 0, sy = 0, sz = 0;
      for (const j of grp) { const fj = ((j / 3) | 0) * 3; if (fnc[fi] * fnc[fj] + fnc[fi + 1] * fnc[fj + 1] + fnc[fi + 2] * fnc[fj + 2] > ct) { sx += fnc[fj]; sy += fnc[fj + 1]; sz += fnc[fj + 2]; } }
      const l = Math.hypot(sx, sy, sz) || 1; na[i * 3] = sx / l; na[i * 3 + 1] = sy / l; na[i * 3 + 2] = sz / l;
    }
    seen[k] = 0;
  }
  g.attributes.normal.needsUpdate = true;
}

class GeoBuilder {
  constructor(warp) { this.pos = []; this.col = []; this.tag = []; this.warp = warp; }
  add(geo, color, tag = 't', m) {
    let g = geo.index ? geo.toNonIndexed() : geo.clone();
    if (m) g.applyMatrix4(m);
    const p = g.attributes.position.array, c = new THREE.Color(color);
    if (this.warp) for (let i = 0; i < p.length; i += 3) { const w = this.warp(p[i], p[i + 1], p[i + 2]); p[i] = w[0]; p[i + 1] = w[1]; p[i + 2] = w[2]; }
    for (let i = 0; i < p.length; i += 3) { this.pos.push(p[i], p[i + 1], p[i + 2]); this.col.push(c.r, c.g, c.b); this.tag.push(tag); }
    g.dispose(); return this;
  }
  box(w, h, d, x, y, z, color, tag, rx = 0, ry = 0, rz = 0) { return this.add(new THREE.BoxGeometry(w, h, d), color, tag, CM.M(x, y, z, rx, ry, rz)); }
  build(px = 0, py = 0, pz = 0) {
    const g = new THREE.BufferGeometry();
    const p = Float32Array.from(this.pos); for (let i = 0; i < p.length; i += 3) { p[i] -= px; p[i + 1] -= py; p[i + 2] -= pz; }
    g.setAttribute('position', new THREE.BufferAttribute(p, 3));
    g.setAttribute('color', new THREE.Float32BufferAttribute(this.col, 3));
    g.userData.tags = this.tag; g.userData.base = Float32Array.from(p); smoothNormals(g);
    g.userData.baseCol = Float32Array.from(this.col);
    const rm = new Float32Array(this.tag.length * 3);
    this.tag.forEach((t, i) => rm.set(TAG_RM[t] || TAG_RM.t, i * 3));
    g.setAttribute('aRM', new THREE.BufferAttribute(rm, 3));
    g.setAttribute('aDmg', new THREE.BufferAttribute(new Float32Array(this.tag.length), 1));
    return g;
  }
}

// roughness, metalness, kind (1 paint, 2 glass, 3 windscreen) per surface tag
const TAG_RM = { p: [0.2, 0.1, 1], t: [0.55, 0, 0], g: [0.04, 0.35, 2], w: [0.04, 0.35, 3], c: [0.16, 1, 0], r: [0.88, 0, 0], m: [0.45, 0.6, 0], s: [0.28, 0.35, 0] };
const BV = 0.05, TRIM = 0x18191c, CHROME = 0xc7ccd2, GLASS = 0x1b2631, RUBBER = 0x161719;

// Lofts closed rings of [x,y,z] points (sections ordered by increasing x) into one non-indexed surface with end caps.
function loftGeo(rings) {
  const pos = [], K = rings[0].length;
  const tri = (a, b, c) => pos.push(...a, ...b, ...c);
  for (let s = 0; s < rings.length - 1; s++) {
    const A = rings[s], Bn = rings[s + 1];
    for (let k = 0; k < K; k++) { const k1 = (k + 1) % K; tri(A[k], Bn[k], Bn[k1]); tri(A[k], Bn[k1], A[k1]); }
  }
  for (const [ring, dir] of [[rings[0], -1], [rings[rings.length - 1], 1]]) {
    const c = [0, 0, 0]; ring.forEach(p => { c[0] += p[0] / K; c[1] += p[1] / K; c[2] += p[2] / K; });
    for (let k = 0; k < K; k++) {
      const p = ring[k], q = ring[(k + 1) % K];
      const nx = (p[1] - c[1]) * (q[2] - c[2]) - (p[2] - c[2]) * (q[1] - c[1]);
      if (nx * dir >= 0) tri(c, p, q); else tri(c, q, p);
    }
  }
  const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3)); return g;
}
// subdivide ring segments consistently across every ring (same count per segment) so lofts stay watertight
// and panels have enough vertices to fold into crisp creases
function densifyRings(rings, step, skip, measure) {
  const K = rings[0].length, nSeg = [];
  for (let k = 0; k < K; k++) {
    let mx = 0; for (const R of (measure || rings)) { const p = R[k], q = R[(k + 1) % K]; mx = Math.max(mx, Math.hypot(q[0] - p[0], q[1] - p[1], q[2] - p[2])); }
    nSeg.push(skip && skip(k, K) ? 1 : Math.max(1, Math.ceil(mx / step)));
  }
  return rings.map(R => { const out = []; for (let k = 0; k < K; k++) { const p = R[k], q = R[(k + 1) % K], n = nSeg[k]; for (let j = 0; j < n; j++) { const t = j / n; out.push([p[0] + (q[0] - p[0]) * t, p[1] + (q[1] - p[1]) * t, p[2] + (q[2] - p[2]) * t]); } } return out; });
}
// cylinder between two points (struts, shafts, pipes)
function cylBetween(p0, p1, r0, r1 = r0, seg = 7) {
  const a = new THREE.Vector3(...p0), b = new THREE.Vector3(...p1), d = b.clone().sub(a), len = d.length();
  const g = new THREE.CylinderGeometry(r1, r0, len, seg); const q = new THREE.Quaternion().setFromUnitVectors(new THREE.Vector3(0, 1, 0), d.normalize());
  g.applyMatrix4(new THREE.Matrix4().compose(a.add(b).multiplyScalar(0.5), q, new THREE.Vector3(1, 1, 1))); return g;
}
// coil spring wound around the segment p0 -> p1
function coilSpring(p0, p1, R, wire, turns) {
  const a = new THREE.Vector3(...p0), b = new THREE.Vector3(...p1), d = b.clone().sub(a);
  const curve = new THREE.Curve(); curve.getPoint = t => new THREE.Vector3(Math.cos(t * turns * Math.PI * 2) * R, t * d.length(), Math.sin(t * turns * Math.PI * 2) * R);
  const g = new THREE.TubeGeometry(curve, turns * 8, wire, 4, false);
  g.applyMatrix4(new THREE.Matrix4().compose(a, new THREE.Quaternion().setFromUnitVectors(new THREE.Vector3(0, 1, 0), d.normalize()), new THREE.Vector3(1, 1, 1))); return g;
}
// shared procedural damage textures: scratch / chip map and spider-web glass cracks (greyscale, tileable)
const DamageTex = {
  get scr() { return this._s || (this._s = this.make(256, (g, S, R) => {
    for (let k = 0; k < 26; k++) { const x = R() * S, y = R() * S, r = 14 + R() * 40, v = 40 + R() * 90; this.tile(g, S, x, y, (gg, ox, oy) => { const gr = gg.createRadialGradient(ox, oy, 0, ox, oy, r); gr.addColorStop(0, `rgba(${v},${v},${v},0.9)`); gr.addColorStop(1, 'rgba(0,0,0,0)'); gg.fillStyle = gr; gg.fillRect(ox - r, oy - r, r * 2, r * 2); }); }
    g.lineCap = 'round';
    for (let k = 0; k < 170; k++) { const x = R() * S, y = R() * S, len = 18 + R() * 110, an = (R() - 0.5) * 0.35, v = 110 + R() * 145, w = 0.5 + R() * 1.8;
      this.tile(g, S, x, y, (gg, ox, oy) => { gg.strokeStyle = `rgb(${v},${v},${v})`; gg.lineWidth = w; gg.beginPath(); gg.moveTo(ox, oy); gg.lineTo(ox + Math.cos(an) * len, oy + Math.sin(an) * len); gg.stroke(); }); }
    for (let k = 0; k < 35; k++) { const x = R() * S, y = R() * S, v = 150 + R() * 105, n = 5 + Math.floor(R() * 4), rr = 1.5 + R() * 5;
      this.tile(g, S, x, y, (gg, ox, oy) => { gg.fillStyle = `rgb(${v},${v},${v})`; gg.beginPath(); for (let j = 0; j < n; j++) { const t = j / n * 6.283, q = rr * (0.5 + R() * 0.8); gg.lineTo(ox + Math.cos(t) * q, oy + Math.sin(t) * q); } gg.fill(); }); }
  })); },
  get crk() { return this._c || (this._c = this.make(256, (g, S, R) => {
    g.lineCap = 'round';
    for (let c = 0; c < 3; c++) {
      const cx = R() * S, cy = R() * S, spokes = 11 + Math.floor(R() * 6), rays = [];
      for (let k = 0; k < spokes; k++) {
        let an = k / spokes * 6.283 + (R() - 0.5) * 0.4, x = cx, y = cy; const pts = [[x, y]], L = 50 + R() * 110;
        for (let s = 0; s < 8; s++) { an += (R() - 0.5) * 0.35; x += Math.cos(an) * L / 8; y += Math.sin(an) * L / 8; pts.push([x, y]); }
        rays.push(pts);
        for (let s = 0; s < 8; s++) { const v = 255 - s * 22; this.tile(g, S, 0, 0, (gg, ox, oy) => { gg.strokeStyle = `rgb(${v},${v},${v})`; gg.lineWidth = 1.6 - s * 0.12; gg.beginPath(); gg.moveTo(pts[s][0] + ox, pts[s][1] + oy); gg.lineTo(pts[s + 1][0] + ox, pts[s + 1][1] + oy); gg.stroke(); }); }
      }
      for (let ring = 1; ring < 6; ring++) { const v = 240 - ring * 30;
        for (let k = 0; k < spokes; k++) { if (R() < 0.3) continue; const p = rays[k][ring], q = rays[(k + 1) % spokes][ring];
          this.tile(g, S, 0, 0, (gg, ox, oy) => { gg.strokeStyle = `rgb(${v},${v},${v})`; gg.lineWidth = 1; gg.beginPath(); gg.moveTo(p[0] + ox, p[1] + oy); gg.quadraticCurveTo((p[0] + q[0]) / 2 + ox + (R() - 0.5) * 8, (p[1] + q[1]) / 2 + oy + (R() - 0.5) * 8, q[0] + ox, q[1] + oy); gg.stroke(); }); } }
    }
    for (let k = 0; k < 160; k++) { const x = R() * S, y = R() * S, an = R() * 6.283, l = 4 + R() * 14, v = 90 + R() * 90; g.strokeStyle = `rgb(${v},${v},${v})`; g.lineWidth = 0.7; g.beginPath(); g.moveTo(x, y); g.lineTo(x + Math.cos(an) * l, y + Math.sin(an) * l); g.stroke(); }
  })); },
  tile(g, S, x, y, draw) { for (const ox of [-S, 0, S]) for (const oy of [-S, 0, S]) draw(g, x + ox, y + oy); },
  make(S, fn) {
    const cv = document.createElement('canvas'); cv.width = cv.height = S; const g = cv.getContext('2d'); g.fillStyle = '#000'; g.fillRect(0, 0, S, S);
    let s = 1234567; const R = () => (s = (s * 16807) % 2147483647) / 2147483647;
    fn(g, S, R); const t = new THREE.CanvasTexture(cv); t.wrapS = t.wrapT = THREE.RepeatWrapping; t.anisotropy = 4; return t;
  },
};
// physically based car material: per-vertex roughness/metalness (paint, glass, chrome, trim, rubber), sky reflections
// from an environment map, and damage drawn in the shader: scratches through primer to bare metal, cracked and
// shattered glass. One program shared by every car.
function makeCarMaterial() {
  const u = { uScr: { value: DamageTex.scr }, uCrk: { value: DamageTex.crk }, uGlass: { value: 0 } };
  const env = typeof Env !== 'undefined' ? Env.tex : null;
  const m = new THREE.MeshStandardMaterial({ vertexColors: true, roughness: 0.5, metalness: 0, side: THREE.DoubleSide, envMap: env, envMapIntensity: typeof Env !== 'undefined' ? Env.k : 1 });
  m.userData.u = u;
  m.customProgramCacheKey = () => 'slipcar';
  m.onBeforeCompile = sh => {
    Object.assign(sh.uniforms, u);
    sh.vertexShader = 'attribute vec3 aRM; attribute float aDmg; varying vec3 vRM; varying float vDmg; varying vec3 vOP; varying vec3 vON;\n' + sh.vertexShader.replace('#include <begin_vertex>', '#include <begin_vertex>\n vRM = aRM; vDmg = aDmg; vOP = position; vON = normal;');
    sh.fragmentShader = 'uniform sampler2D uScr; uniform sampler2D uCrk; uniform float uGlass; varying vec3 vRM; varying float vDmg; varying vec3 vOP; varying vec3 vON;\n' + sh.fragmentShader.replace('#include <metalnessmap_fragment>', [
      '#include <metalnessmap_fragment>',
      'roughnessFactor = vRM.x; metalnessFactor = vRM.y;',
      'vec3 bw = pow(abs(normalize(vON)), vec3(4.0)); bw /= (bw.x + bw.y + bw.z + 1e-4);',
      'if (vRM.z > 1.5) {',
      '  float a = clamp(max(smoothstep(0.3, 0.95, vDmg), vRM.z > 2.5 ? uGlass : 0.0), 0.0, 1.0);',
      '  if (a > 0.02) {',
      '    vec3 p = vOP * 1.6; float c = texture2D(uCrk, p.zy).r * bw.x + texture2D(uCrk, p.xz).r * bw.y + texture2D(uCrk, p.xy).r * bw.z;',
      '    float ln = smoothstep(1.0 - a, 1.05 - a, c), craze = smoothstep(0.7, 1.0, a);',
      '    diffuseColor.rgb = mix(diffuseColor.rgb, vec3(0.7, 0.75, 0.8), max(ln * 0.9, craze * 0.4));',
      '    roughnessFactor = mix(roughnessFactor, 0.55, max(ln, craze * 0.8));',
      '    if (a > 0.93 && c < (a - 0.93) * 9.0) discard;',
      '  }',
      '} else if (vDmg > 0.01) {',
      '  vec3 p = vOP * 1.15; float s = texture2D(uScr, p.zy).r * bw.x + texture2D(uScr, p.xz).r * bw.y + texture2D(uScr, p.xy).r * bw.z;',
      '  float k = clamp(vDmg, 0.0, 1.0), pk = vRM.z > 0.5 ? 1.0 : 0.4;',
      '  float primer = smoothstep(1.0 - k * 0.6, 1.08 - k * 0.6, s) * pk * smoothstep(0.35, 0.8, k), bare = smoothstep(1.0 - k * 0.55, 1.03 - k * 0.55, s) * pk;',
      '  diffuseColor.rgb = mix(diffuseColor.rgb, vec3(0.36, 0.37, 0.37), primer * 0.8);',
      '  diffuseColor.rgb = mix(diffuseColor.rgb, vec3(0.62, 0.63, 0.65), bare);',
      '  roughnessFactor = mix(mix(roughnessFactor, 0.75, primer), 0.3, bare); metalnessFactor = mix(metalnessFactor, 1.0, bare);',
      '}'].join('\n'));
  };
  return m;
}
const lerpPts = (pts, x) => { if (x <= pts[0][0]) return pts[0][1]; for (let i = 1; i < pts.length; i++) if (x <= pts[i][0]) { const [x0, y0] = pts[i - 1], [x1, y1] = pts[i]; return y0 + (y1 - y0) * (x - x0) / (x1 - x0); } return pts[pts.length - 1][1]; };

// Original late-80s box-flared touring saloon: upright glasshouse, long flat bonnet, crisp shoulder crease,
// squared-off box arches that follow the wheels, deep air dam, raised boot with wing.
function buildCarModel(car) {
  const sp = car.spec, L2 = car.L2, W2 = car.W2, a = car.a, b = car.b, r = car.r, tW = W2 + 0.012;
  const paint = new THREE.Color(car.color);
  const out = { parts: {}, lightMats: {}, wheels: [], decals: [] };
  const litMat = makeCarMaterial();
  out.litMat = litMat;
  const rA = r + 0.055, axles = [a, -b], FL = 0.055;          // arch radius, box-flare width
  const xws = a - 0.6, xA = xws - 0.58, xC = -b + 0.5, xrw = -b - 0.05, xB = (xA + xC) / 2 + 0.06;
  const yRoof = 1.34;
  const topLine = [[-L2, 0.9], [-L2 + 0.05, 0.955], [xrw, 0.94], [xws, 0.885], [L2 - 0.08, 0.78], [L2, 0.745]];
  const yt = x => lerpPts(topLine, x);
  const ys = x => Math.min(0.725 + 0.025 * (0.5 - x / (2 * L2)), yt(x) - 0.035);           // shoulder crease
  const crown = x => (x > xws || x < xrw) ? 0.022 : 0;
  const archY = x => { let y = 0.27; for (const ac of axles) { const d = Math.abs(x - ac); if (d < rA) y = Math.max(y, r + Math.sqrt(rA * rA - d * d)); } return Math.min(y, ys(x) - 0.03); };
  const inArch = x => axles.some(ac => Math.abs(x - ac) < rA);
  const flare = x => { let f = 0; for (const ac of axles) { const d = Math.abs(x - ac), z = rA + 0.14; f = Math.max(f, d < z - 0.07 ? 1 : d < z ? (z - d) / 0.07 : 0); } return f * FL; };
  const wOf = x => { const e = x > L2 - 0.28 ? (x - (L2 - 0.28)) / 0.28 : x < -L2 + 0.28 ? (-L2 + 0.28 - x) / 0.28 : 0; return W2 - 0.075 * e * e; };
  const yb = x => { const ends = Math.abs(x) > L2 - 0.22 ? 0.3 : 0.27; return Math.max(ends, archY(x)); };
  const lean = (x, y) => x > L2 - 0.12 ? x + (y - 0.5) * 0.12 * (x - (L2 - 0.12)) / 0.12 : x;   // forward-leaning nose
  const bay0 = xws + 0.08, bay1 = L2 - 0.17, yBay = 0.42;                                     // engine bay under the bonnet
  const B = new GeoBuilder();

  // ---- body shell: lofted cross-sections every 5 cm, subdivided so panels can fold into real creases
  const rings = [];
  for (let x = -L2; x <= L2 + 1e-6; x += 0.062) {
    const w = wOf(x), wL = w + flare(x), yB = yb(x), yS = ys(x), yT = yt(x), cr = crown(x), arch = inArch(x), bay = x > bay0 && x < bay1;
    const yIn = arch ? yB : 0.24, lo = yB + 0.02, hi = yS - 0.012, cl = v => clamp(v, lo, hi);
    const ind = lo < 0.46 ? 0.006 : 0;                                                           // lower-door character line
    const half = [[w - 0.26, 0.24], [w - 0.25, yIn], [wL - 0.012, yB], [wL, lo], [wL, cl(0.47)], [wL - ind, cl(0.5)], [wL, cl(0.53)], [wL, hi], [w + 0.003, yS], [w - 0.006, yS + 0.006],
      [w - 0.022, yT - 0.04], [w - 0.06, yT - 0.006], bay ? [w - 0.1, yBay + 0.03] : [w * 0.55, yT + cr * 0.8]];
    const ring = [[x, 0.24, 0], ...half.map(([z, y]) => [x, y, z]), [x, bay ? yBay : yT + cr, 0], ...half.slice().reverse().map(([z, y]) => [x, y, -z])];
    rings.push(ring.map(([px, py, pz]) => [lean(px, py), py, pz])); if (!bay) rings.solid = (rings.solid || []).concat([rings[rings.length - 1]]);
  }
  B.add(loftGeo(densifyRings(rings, 0.16, (k, K) => k === 0 || k === K - 1 || k === 1 || k === K - 2, rings.solid)), paint, 'p');
  // ---- glasshouse: upright, slim pillars, gentle tumblehome
  const yTopG = x => x > xA ? yt(xws) + (yRoof - 0.01 - yt(xws)) * (xws - x) / (xws - xA) : x < xC ? yt(xrw) + (yRoof - 0.01 - yt(xrw)) * (x - xrw) / (xC - xrw) : yRoof;
  const gRings = [];
  for (let x = xrw - 0.02; x <= xws + 0.03; x += 0.08) {
    const w = wOf(x), g0 = yt(x) - 0.02, gT = Math.max(yTopG(x), g0 + 0.01), w0 = w - 0.07, wT = w - 0.16;
    const half = [[w0, g0], [wT, gT - 0.04], [wT - 0.05, gT - 0.005], [wT * 0.62, gT + 0.022], [wT * 0.3, gT + 0.032]];
    gRings.push([[x, g0, 0], ...half.map(([z, y]) => [x, y, z]), [x, gT + 0.036, 0], ...half.slice().reverse().map(([z, y]) => [x, y, -z])]);
  }
  B.add(loftGeo(densifyRings(gRings, 0.3, (k, K) => k === 0 || k === K - 1)), paint, 'p');
  // ---- curved glass with black surrounds
  const quad = (p0, p1, p2, p3) => { const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.Float32BufferAttribute([...p0, ...p1, ...p2, ...p0, ...p2, ...p3], 3)); return g; };
  void quad;
  const glassPt = (bx, by, tx, ty, hw0, hw1, outSign, off, grow, u, v) => {
    const dx = tx - bx, dy = ty - by, l = Math.hypot(dx, dy), nx = outSign * dy / l, ny = -outSign * dx / l, ux = dx / l, uy = dy / l;
    const hw = hw0 + (hw1 - hw0) * v + grow, bow = 0.018 * Math.sin(Math.PI * v), cr = 0.036 * (1 - u * u);
    const cx = bx + dx * v + ux * grow * (2 * v - 1), cy = by + dy * v + uy * grow * (2 * v - 1);
    return [cx + nx * (off + bow), cy + ny * (off + bow) + cr, u * hw];
  };
  const curvedGlass = (bx, by, tx, ty, hw0, hw1, outSign, off, grow, v0 = 0, v1 = 1, uv) => {
    const NU = 10, NV = 5, P = [], pos = [], uvs = [];
    for (let j = 0; j <= NV; j++) { const v = v0 + (v1 - v0) * j / NV, row = []; for (let i = 0; i <= NU; i++) row.push(glassPt(bx, by, tx, ty, hw0, hw1, outSign, off, grow, i / NU * 2 - 1, v)); P.push(row); }
    for (let j = 0; j < NV; j++) for (let i = 0; i < NU; i++) {
      const q = [[j, i], [j, i + 1], [j + 1, i + 1], [j, i], [j + 1, i + 1], [j + 1, i]];
      for (const [jj, ii] of q) { pos.push(...P[jj][ii]); uvs.push(1 - ii / NU, jj / NV); }
    }
    const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3)); if (uv) g.setAttribute('uv', new THREE.Float32BufferAttribute(uvs, 2)); return g;
  };
  const ws0 = [xws - 0.03, yt(xws) + 0.03], ws1 = [xA + 0.05, yRoof - 0.04];
  B.add(curvedGlass(ws0[0], ws0[1], ws1[0], ws1[1], W2 - 0.14, W2 - 0.23, 1, 0.008, 0.035), TRIM, 't');
  B.add(curvedGlass(ws0[0], ws0[1], ws1[0], ws1[1], W2 - 0.14, W2 - 0.23, 1, 0.016, 0), GLASS, 'w');
  const rw0 = [xrw + 0.05, yt(xrw) + 0.03], rw1 = [xC - 0.05, yRoof - 0.04];
  B.add(curvedGlass(rw0[0], rw0[1], rw1[0], rw1[1], W2 - 0.14, W2 - 0.23, -1, 0.008, 0.035), TRIM, 't');
  B.add(curvedGlass(rw0[0], rw0[1], rw1[0], rw1[1], W2 - 0.14, W2 - 0.23, -1, 0.016, 0), GLASS, 'g');
  const yBelt = yt(xB), zSide = (y, extra) => (W2 - 0.07) + ((W2 - 0.16) - (W2 - 0.07)) * clamp((y - (yBelt - 0.02)) / (yRoof - 0.035 - (yBelt - 0.02)), 0, 1) + extra;
  const sideWin = (pts, s, extra, grow) => {
    const cx = pts.reduce((q, p) => q + p[0], 0) / pts.length, cy = pts.reduce((q, p) => q + p[1], 0) / pts.length;
    const P = pts.map(([x, y]) => { const dx = x - cx, dy = y - cy, l = Math.hypot(dx, dy) || 1; return [x + dx / l * grow, y + dy / l * grow]; });
    const NU = 5, NV = 3, at = (u, v) => { const bx = P[0][0] + (P[1][0] - P[0][0]) * u, by = P[0][1] + (P[1][1] - P[0][1]) * u, tx = P[3][0] + (P[2][0] - P[3][0]) * u, ty = P[3][1] + (P[2][1] - P[3][1]) * u, x = bx + (tx - bx) * v, y = by + (ty - by) * v; return [x, y, s * zSide(y, extra)]; };
    const pos = [];
    for (let j = 0; j < NV; j++) for (let i = 0; i < NU; i++) { const a0 = at(i / NU, j / NV), a1 = at((i + 1) / NU, j / NV), a2 = at((i + 1) / NU, (j + 1) / NV), a3 = at(i / NU, (j + 1) / NV); pos.push(...a0, ...a1, ...a2, ...a0, ...a2, ...a3); }
    const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3)); return g;
  };
  const wTop = yRoof - 0.075;
  const door = [[xws - 0.07, yt(xws - 0.07) + 0.035], [xB + 0.03, yt(xB) + 0.035], [xB + 0.03, wTop], [xA - 0.05, wTop]];
  const quarter = [[xB - 0.03, yt(xB) + 0.035], [xC - 0.14, yt(xC - 0.14) + 0.035], [xC + 0.08, wTop], [xB - 0.03, wTop]];
  for (const s of [-1, 1]) for (const w of [door, quarter]) { B.add(sideWin(w, s, 0.006, 0.035), TRIM, 't'); B.add(sideWin(w, s, 0.012, 0), GLASS, 'g'); }
  // ---- side skirts: arch to arch at bumper height and flare width, body coloured, no trim strips
  const so = W2 + FL + 0.004, yKit = 0.456;
  {
    const k0 = -b + rA - 0.02, k1 = a - rA + 0.02, si = W2 - 0.04;
    const sec = [[si, 0.17], [so - 0.025, 0.17], [so - 0.004, 0.2], [so, 0.3], [so, 0.4], [so - 0.01, 0.44], [si, yKit]];
    for (const s of [-1, 1]) {
      const rr = [];
      for (let x = k0; x <= k1 + 1e-6; x += (k1 - k0) / 14) { const r2 = sec.map(([z, y]) => [x, y, s * z]); rr.push(s > 0 ? r2 : r2.reverse()); }
      B.add(loftGeo(rr), paint, 'p');
    }
  }
  // ---- wheel arches: black liners for depth and a rolled lip on every flare
  for (const ac of axles) for (const s of [-1, 1]) {
    const lg = new THREE.CylinderGeometry(rA - 0.006, rA - 0.006, 0.26, 12, 1, true, -Math.PI / 2, Math.PI); lg.rotateX(-Math.PI / 2);
    B.add(lg, RUBBER, 'r', CM.M(ac, r, s * (W2 - 0.1)));
    B.add(new THREE.TorusGeometry(rA + 0.006, 0.014, 4, 16, Math.PI), paint, 'p', CM.M(ac, r, s * (W2 + flare(ac) - 0.006)));
  }
  // ---- front: black lamp panel and slatted grille (nose leans forward)
  const tilt = -Math.atan(0.12), nose = y => L2 + (y - 0.5) * 0.12;
  B.box(0.02, 0.2, (wOf(L2) - 0.02) * 2, nose(0.6) + 0.012, 0.6, 0, TRIM, 't', 0, 0, tilt);
  for (let k = 0; k < 4; k++) B.box(0.02, 0.018, W2 * 0.46, nose(0.545 + k * 0.035) + 0.026, 0.545 + k * 0.035, 0, CHROME, 'c', 0, 0, tilt);
  // ---- rear: black centre panel, boot shut line
  B.box(0.02, 0.15, W2 * 0.62, -L2 - 0.008, 0.76, 0, TRIM, 't');
  B.box(0.03, 0.008, (W2 - 0.1) * 2, xrw - 0.06, yt(xrw - 0.06) + 0.006, 0, TRIM, 't');
  // ---- sides: door shut lines, handles, repeaters, quick-fill fuel cap, wipers, antenna
  for (const s of [-1, 1]) {
    B.box(0.01, yt(xws) - 0.36, 0.008, xws + 0.04, (yt(xws) + 0.36) / 2, s * (W2 + 0.004), TRIM, 't');
    B.box(0.01, yt(xB) - 0.36, 0.008, xB - 0.05, (yt(xB) + 0.36) / 2, s * (W2 + 0.004), TRIM, 't');
    B.box(0.13, 0.025, 0.022, xB - 0.22, 0.79, s * (W2 - 0.006), CHROME, 'c');
    B.box(0.06, 0.025, 0.01, a - rA - 0.24, 0.66, s * (W2 + 0.004), 0xff8a1e, 't');
  }
  B.add(new THREE.CylinderGeometry(0.055, 0.055, 0.016, 18), CHROME, 'c', CM.M(-b + 0.02, 0.82, W2 - 0.004, Math.PI / 2, 0, 0));
  B.add(new THREE.CylinderGeometry(0.035, 0.035, 0.02, 14), TRIM, 't', CM.M(-b + 0.02, 0.82, W2 + 0.002, Math.PI / 2, 0, 0));
  for (const s of [-0.3, 0.22]) B.box(0.018, 0.012, W2 * 0.8, xws - 0.02, yt(xws) + 0.045, s * W2, TRIM, 't', 0, 0.25, 0);
  B.add(new THREE.CylinderGeometry(0.005, 0.005, 0.6, 4), TRIM, 't', CM.M(-L2 + 0.4, yt(-L2 + 0.4) + 0.3, -W2 * 0.7, 0, 0, 0.3));
  // roof: small NACA scoop feeding the cabin
  B.box(0.24, 0.035, 0.2, (xA + xC) / 2 + 0.32, yRoof + 0.045, 0, paint, 'p', 0, 0, 0.12);
  B.box(0.02, 0.026, 0.16, (xA + xC) / 2 + 0.44, yRoof + 0.05, 0, TRIM, 't', 0, 0, 0.12);
  out.bodyGeo = B.build();
  out.body = new THREE.Mesh(out.bodyGeo, litMat);

  // ---- decals: door roundels, roof number (reads from the TV-style camera) and a windscreen banner
  const tex = (w, h, draw) => { const cv = document.createElement('canvas'); cv.width = w; cv.height = h; draw(cv.getContext('2d'), w, h); const t = new THREE.CanvasTexture(cv); t.encoding = THREE.sRGBEncoding; t.anisotropy = 4; return t; };
  const numTex = tex(128, 128, (g2) => { g2.fillStyle = '#fff'; g2.beginPath(); g2.arc(64, 64, 62, 0, 7); g2.fill(); g2.fillStyle = '#15171b'; g2.font = 'italic 800 76px Saira, system-ui, sans-serif'; g2.textAlign = 'center'; g2.textBaseline = 'middle'; g2.fillText(String(car.num || 1), 62, 68); });
  const decMat = new THREE.MeshLambertMaterial({ map: numTex, transparent: true, alphaTest: 0.4 });
  {
    const gs = [];
    for (const s of [-1, 1]) { const pg = new THREE.PlaneGeometry(0.42, 0.42, 4, 4); pg.applyMatrix4(CM.M((xws + xB) / 2 - 0.02, 0.6, s * (W2 + 0.007), 0, s > 0 ? 0 : Math.PI, 0)); gs.push(pg); }
    { const pg = new THREE.PlaneGeometry(0.56, 0.56, 2, 2); pg.rotateX(-Math.PI / 2); pg.rotateY(-Math.PI / 2); pg.translate((xA + xC) / 2 - 0.08, yRoof + 0.044, 0); gs.push(pg); }
    const P = [], Nn = [], U = []; for (const g0 of gs) { const g = g0.toNonIndexed(); P.push(...g.attributes.position.array); Nn.push(...g.attributes.normal.array); U.push(...g.attributes.uv.array); }
    const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.Float32BufferAttribute(P, 3)); g.setAttribute('normal', new THREE.Float32BufferAttribute(Nn, 3)); g.setAttribute('uv', new THREE.Float32BufferAttribute(U, 2));
    g.userData.base = Float32Array.from(P); out.decals.push(new THREE.Mesh(g, decMat));
  }
  {
    const banTex = tex(512, 64, (g2, w, h) => { g2.fillStyle = '#f2f3f5'; g2.fillRect(0, 0, w, h); g2.fillStyle = '#121418'; g2.font = 'italic 800 42px Saira, system-ui, sans-serif'; g2.textAlign = 'center'; g2.textBaseline = 'middle'; g2.fillText('SLIPSTREAM', w / 2, h / 2 + 2); });
    const bg = curvedGlass(ws0[0], ws0[1], ws1[0], ws1[1], W2 - 0.14, W2 - 0.23, 1, 0.02, 0, 0.8, 0.97, true);
    bg.computeVertexNormals(); bg.userData.base = Float32Array.from(bg.attributes.position.array);
    out.decals.push(new THREE.Mesh(bg, new THREE.MeshLambertMaterial({ map: banTex, side: THREE.DoubleSide })));
  }

  // ---- detachable parts (each one draw call, pivot at its mounting point)
  const part = (build, px, py, pz) => { const gb = new GeoBuilder(); build(gb); const mm = new THREE.Mesh(gb.build(px, py, pz), litMat); mm.position.set(px, py, pz); return mm; };
  // bumpers: tight to the body, crisp-edged, swept round the corners and back to the arches at kit width.
  // Plan shape tapers from the flare to the body corner so nothing sticks out like a bumper car.
  const Wc = W2 + 0.012, Rc = 0.2, zc = Wc - Rc, xF = L2 + 0.012;
  const faceX = z => xF - 0.03 * Math.min(1, (Math.abs(z) / zc) ** 2);
  const bumperPath = front => {
    const xEnd = (front ? a : b) + rA + 0.08, cx = xF - 0.03 - Rc, half = [];
    for (let x = xEnd; x < cx - 0.005; x += 0.075) { const t = (x - xEnd) / (cx - xEnd), sm = t * t * (3 - 2 * t); half.push([x, so + (Wc - so) * sm]); }
    for (let k = 0; k <= 7; k++) { const t = k / 7 * Math.PI / 2; half.push([cx + Math.sin(t) * Rc, zc + Math.cos(t) * Rc]); }
    for (let z = zc - 0.08; z > 0.02; z -= 0.09) half.push([faceX(z), z]);
    const pts = [...half, [xF, 0], ...half.slice().reverse().map(([x, z]) => [x, -z])];
    return pts.map((p, i) => {
      const q0 = pts[Math.max(0, i - 1)], q1 = pts[Math.min(pts.length - 1, i + 1)], tx = q1[0] - q0[0], tz = q1[1] - q0[1], l = Math.hypot(tx, tz) || 1;
      const sx = front ? 1 : -1; return [sx * p[0], p[1], sx * -tz / l, tx / l];
    });
  };
  const sweep = (path, prof) => loftGeo(path.map(([x, z, nx, nz]) => prof.map(([o, y]) => [x + nx * o, y, z + nz * o])));
  const bumper = (front, gb) => {
    const lo = front ? 0.15 : 0.19;
    gb.add(sweep(bumperPath(front), [[-0.13, lo], [-0.006, lo], [0.012, lo + 0.03], [0.019, lo + 0.08], [0.02, 0.3], [0.02, 0.36], [0.02, 0.42], [0.012, 0.446], [-0.012, yKit], [-0.13, yKit]]), paint, 'p');
  };
  const fz = z => faceX(z) + 0.02;
  out.parts.bumperF = part(gb => {
    bumper(true, gb);
    gb.box(0.03, 0.085, W2 * 0.86, fz(0) - 0.006, 0.245, 0, TRIM, 't');                                            // air intake
    for (let k = 0; k < 3; k++) gb.box(0.012, 0.008, W2 * 0.82, fz(0) + 0.006, 0.222 + k * 0.024, 0, 0x2c2f34, 't');  // intake slats
    for (const s of [-1, 1]) {
      const zd = s * W2 * 0.66, zf = s * W2 * 0.47, zi = s * W2 * 0.74;
      gb.add(new THREE.CylinderGeometry(0.048, 0.048, 0.03, 10), TRIM, 't', CM.M(fz(zd) - 0.008, 0.245, zd, 0, 0, Math.PI / 2));   // brake ducts
      gb.add(new THREE.CylinderGeometry(0.046, 0.046, 0.02, 10), 0xfff1c8, 't', CM.M(fz(zf) + 0.002, 0.345, zf, 0, 0, Math.PI / 2)); // fog lamps
      gb.add(new THREE.TorusGeometry(0.048, 0.009, 4, 10), CHROME, 'c', CM.M(fz(zf) + 0.008, 0.345, zf, 0, Math.PI / 2, 0));
      gb.box(0.012, 0.035, 0.09, fz(zi) + 0.001, 0.405, zi, 0xff8a1e, 't');                                        // indicators
    }
    gb.box(0.03, 0.1, 0.035, fz(0) + 0.012, 0.2, -W2 * 0.3, 0xd81e24, 't');                                         // tow strap
  }, L2, 0.32, 0);
  out.parts.bumperR = part(gb => {
    bumper(false, gb);
    gb.box(0.03, 0.06, W2 * 1.1, -fz(0) + 0.006, 0.225, 0, TRIM, 't');                                              // diffuser opening
    for (let k = -3; k <= 3; k++) gb.box(0.12, 0.05, 0.008, -fz(0) + 0.03, 0.215, k * W2 * 0.15, 0x26292e, 't');     // diffuser fins
    for (const s of [-1, 1]) gb.box(0.012, 0.028, 0.12, -fz(s * W2 * 0.7) - 0.002, 0.36, s * W2 * 0.7, 0xc0262b, 't'); // reflectors
    for (const z of [-W2 * 0.62, -W2 * 0.46]) { gb.add(new THREE.CylinderGeometry(0.034, 0.034, 0.16, 10), CHROME, 'c', CM.M(-fz(z) + 0.02, 0.26, z, 0, 0, Math.PI / 2)); gb.add(new THREE.CylinderGeometry(0.025, 0.025, 0.162, 8), 0x111214, 'r', CM.M(-fz(z) + 0.02, 0.26, z, 0, 0, Math.PI / 2)); }
    gb.box(0.03, 0.1, 0.035, -fz(0) - 0.012, 0.25, W2 * 0.3, 0xd81e24, 't');                                       // tow strap
  }, -L2, 0.34, 0);
  // bonnet: lofted panel (densely meshed so it buckles), sitting proud of the shell; race pins at the nose
  const bx0 = xws + 0.03, bonRings = [];
  for (let x = bx0; x <= L2 - 0.07; x += 0.075) {
    const w = wOf(x) - 0.075, y = yt(x), cr = crown(x) || 0.022;
    const half = [[w, y - 0.004], [w + 0.004, y + 0.012], [w * 0.55, y + cr * 0.8 + 0.014]];
    bonRings.push([[x, y + 0.006, 0], ...half.map(([z, yy]) => [x, yy, z]), [x, y + cr + 0.016, 0], ...half.slice().reverse().map(([z, yy]) => [x, yy, -z])]);
  }
  out.parts.bonnet = part(gb => {
    gb.add(loftGeo(densifyRings(bonRings, 0.13)), paint, 'p');
    for (const s of [-1, 1]) { const px = L2 - 0.24, pz = s * W2 * 0.62, py = yt(px) + 0.03;
      gb.add(new THREE.CylinderGeometry(0.018, 0.018, 0.02, 8), CHROME, 'c', CM.M(px, py, pz));
      gb.add(new THREE.TorusGeometry(0.03, 0.006, 3, 8, Math.PI * 1.4), 0x1c1d20, 't', CM.M(px - 0.02, py + 0.004, pz, Math.PI / 2, 0, 0)); }
  }, bx0, yt(bx0) + 0.01, 0);
  if (sp.spoiler) {
    const wy = yt(-L2 + 0.2) + 0.13;
    out.parts.spoiler = part(gb => {
      gb.box(0.3, 0.032, W2 * 1.84, -L2 + 0.19, wy, 0, paint, 'p', 0, 0, 0.07);
      gb.box(0.024, 0.045, W2 * 1.84, -L2 + 0.05, wy + 0.015, 0, TRIM, 't');
      for (const s of [-1, 1]) { gb.box(0.14, 0.13, 0.035, -L2 + 0.21, wy - 0.07, s * W2 * 0.6, TRIM, 't'); gb.box(0.3, 0.1, 0.018, -L2 + 0.19, wy, s * W2 * 0.93, TRIM, 't'); }
    }, -L2 + 0.21, wy - 0.12, 0);
  }
  // aero door mirrors: rounded housing on a slim stalk
  for (const s of [-1, 1]) {
    const k = s < 0 ? 'mirrorL' : 'mirrorR', mz = s * (W2 - 0.05), my = yt(xws) + 0.08, mx = xws - 0.1;
    out.parts[k] = part(gb => {
      gb.add(cylBetween([mx + 0.02, my - 0.03, mz], [mx, my + 0.01, mz + s * 0.11], 0.014, 0.014, 6), TRIM, 't');
      gb.add(new THREE.SphereGeometry(1, 10, 6), paint, 'p', CM.M(mx, my + 0.035, mz + s * 0.16, 0, 0, 0, 0.085, 0.052, 0.085));
      gb.add(new THREE.CircleGeometry(0.068, 10), CHROME, 'c', CM.M(mx - 0.06, my + 0.035, mz + s * 0.16, 0, -Math.PI / 2, 0, 1, 0.68, 1));
    }, mx, my, mz);
  }
  // quad round headlamps with chrome bezels and reflector bowls
  const lampG = new THREE.CylinderGeometry(0.072, 0.072, 0.02, 14);
  for (const s of [-1, 1]) {
    const k = s < 0 ? 'lightFL' : 'lightFR', ly = 0.605, lx = nose(ly) + 0.03;
    const grp = part(gb => { for (const zz of [0.47, 0.77]) { gb.add(new THREE.TorusGeometry(0.079, 0.013, 4, 16), CHROME, 'c', CM.M(lx, ly, s * W2 * zz, 0, Math.PI / 2, tilt)); gb.add(new THREE.SphereGeometry(0.075, 12, 3, 0, Math.PI * 2, 0, Math.PI / 2), CHROME, 'c', CM.M(lx - 0.012, ly, s * W2 * zz, 0, 0, Math.PI / 2 + tilt, 1, 0.5, 1)); } }, lx, ly, s * W2 * 0.62);
    const lm = new THREE.MeshBasicMaterial({ color: 0xfff6d8, transparent: true, opacity: 0.92 }); out.lightMats[k] = { mat: lm, on: 0xfff6d8 };
    const lb = new GeoBuilder(); for (const zz of [0.47, 0.77]) lb.add(lampG, 0xffffff, 't', CM.M(lx - 0.004, ly, s * W2 * zz, 0, 0, Math.PI / 2 + tilt));
    const lamp = new THREE.Mesh(lb.build(lx, ly, s * W2 * 0.62), lm); grp.add(lamp);
    out.parts[k] = grp;
  }
  // tail-light clusters: red / amber / clear segments with ribbed lenses
  for (const s of [-1, 1]) {
    const k = s < 0 ? 'lightRL' : 'lightRR', tb = new GeoBuilder(), tx = -L2 - 0.012;
    tb.box(0.035, 0.15, W2 * 0.44, tx, 0.76, s * W2 * 0.56, 0xd8121c, 't');
    tb.box(0.035, 0.15, W2 * 0.14, tx - 0.002, 0.76, s * W2 * 0.86, 0xff8a1e, 't');
    tb.box(0.035, 0.15, W2 * 0.1, tx - 0.002, 0.76, s * W2 * 0.3, 0xf4f4f4, 't');
    for (let j = 0; j < 4; j++) tb.box(0.01, 0.007, W2 * 0.7, tx - 0.019, 0.705 + j * 0.036, s * W2 * 0.6, 0x6a0a0e, 't');
    const tm = new THREE.MeshBasicMaterial({ vertexColors: true, color: 0xffffff }); out.lightMats[k] = { mat: tm, on: 0xffffff };
    const mm = new THREE.Mesh(tb.build(-L2, 0.76, s * W2 * 0.6), tm); mm.position.set(-L2, 0.76, s * W2 * 0.6);
    out.parts[k] = mm;
  }

  // ---- mechanicals: engine bay, crash structure, suspension, driveline, exhaust (static, revealed by damage)
  const Mx = new GeoBuilder(), IRON = 0x3a3d42, ALLOY = 0x9aa0a6, STEEL = 0x5d6268, DARK = 0x1d1f22, BAYP = paint.clone().multiplyScalar(0.55);
  {
    const ex = (bay0 + bay1) / 2 - 0.12, ez = -0.04;                                                  // inline-four, slightly offset
    Mx.box(0.5, 0.26, 0.3, ex, yBay + 0.15, ez, IRON, 'm');                                            // block
    Mx.box(0.52, 0.06, 0.28, ex, yBay + 0.31, ez, ALLOY, 'm');                                         // head
    const yCam = Math.min(yt(ex) - 0.06, yBay + 0.39);
    Mx.box(0.48, 0.07, 0.22, ex, yCam, ez, 0xb3262a, 'p');                                              // crackle-red cam cover
    for (let k = 0; k < 5; k++) Mx.box(0.012, 0.012, 0.2, ex - 0.2 + k * 0.1, yCam + 0.04, ez, 0xc93a3e, 'p');
    for (let k = 0; k < 4; k++) Mx.add(new THREE.CylinderGeometry(0.012, 0.012, 0.04, 8), DARK, 'r', CM.M(ex - 0.18 + k * 0.12, yCam + 0.05, ez));
    Mx.add(new THREE.CylinderGeometry(0.03, 0.03, 0.02, 12), DARK, 't', CM.M(ex + 0.16, yCam + 0.045, ez + 0.06));
    for (let k = 0; k < 4; k++) {                                                                    // individual throttle bodies
      const x = ex - 0.18 + k * 0.12;
      Mx.add(cylBetween([x, yBay + 0.27, ez + 0.14], [x, yBay + 0.27, ez + 0.32], 0.034), ALLOY, 'c');
      Mx.add(new THREE.TorusGeometry(0.036, 0.008, 3, 10), CHROME, 'c', CM.M(x, yBay + 0.27, ez + 0.33));
      Mx.add(cylBetween([x, yBay + 0.21, ez - 0.15], [x + 0.02, yBay + 0.21, ez - 0.3], 0.022), 0x8a5b3c, 'm');   // headers
      Mx.add(cylBetween([x + 0.02, yBay + 0.21, ez - 0.3], [ex + 0.05, yBay - 0.1, ez - 0.32], 0.022), 0x7d5236, 'm');
    }
    Mx.box(0.5, 0.15, 0.14, ex, yBay + 0.27, ez + 0.43, DARK, 't');                                   // air box
    Mx.add(cylBetween([ex + 0.24, yBay + 0.27, ez + 0.43], [bay1 - 0.02, yBay + 0.27, 0.4], 0.05), DARK, 'r');
    const rx = L2 - 0.14;                                                                             // radiator, fan, hoses
    Mx.box(0.045, 0.27, W2 * 1.2, rx - 0.04, yBay + 0.1, 0, 0x2a2d31, 'm');
    for (let k = 0; k < 9; k++) Mx.box(0.05, 0.006, W2 * 1.18, rx - 0.035, yBay - 0.02 + k * 0.03, 0, 0x474b51, 'm');
    Mx.box(0.05, 0.035, W2 * 1.2, rx - 0.04, yBay + 0.25, 0, ALLOY, 'c');
    Mx.add(new THREE.CylinderGeometry(0.14, 0.14, 0.05, 12), DARK, 't', CM.M(rx - 0.1, yBay + 0.1, 0, 0, 0, Math.PI / 2));
    Mx.add(cylBetween([rx - 0.03, yBay + 0.3, 0.18], [ex + 0.25, yBay + 0.3, ez + 0.05], 0.025), DARK, 'r');
    Mx.add(cylBetween([rx - 0.03, yBay + 0.02, -0.2], [ex + 0.25, yBay + 0.08, ez - 0.05], 0.025), DARK, 'r');
    Mx.box(0.13, 0.17, 0.24, bay0 + 0.1, yBay + 0.09, -(W2 - 0.38), DARK, 't');                        // battery
    Mx.add(new THREE.CylinderGeometry(0.1, 0.1, 0.12, 10), DARK, 't', CM.M(bay0 + 0.07, yBay + 0.25, W2 - 0.4, 0, 0, Math.PI / 2));  // brake servo
    Mx.box(0.06, 0.06, 0.08, bay0 + 0.16, yBay + 0.3, W2 - 0.4, 0xe9e6dc, 't');                         // fluid reservoir
    for (const s of [-1, 1]) {                                                                        // strut towers
      Mx.add(new THREE.CylinderGeometry(0.1, 0.12, yt(a) - yBay - 0.08, 10), BAYP, 'p', CM.M(a, (yt(a) + yBay - 0.08) / 2, s * (W2 - 0.24)));
      Mx.add(new THREE.CylinderGeometry(0.045, 0.045, 0.02, 12), STEEL, 'c', CM.M(a, yt(a) - 0.07, s * (W2 - 0.24)));
    }
    Mx.box(0.06, yt(bay0) - yBay, (W2 - 0.12) * 2, bay0 - 0.02, (yt(bay0) + yBay) / 2, 0, BAYP, 'p');     // bulkhead
  }
  for (const sx of [1, -1]) Mx.box(0.06, 0.1, W2 * 1.36, sx * (L2 - 0.075), 0.32, 0, 0x6f747a, 'm');    // crash beams behind the bumpers
  for (const sx of [1, -1]) for (const s of [-1, 1]) Mx.box(0.16, 0.08, 0.08, sx * (L2 - 0.18), 0.32, s * W2 * 0.55, 0x5f646a, 'm');
  // front: MacPherson struts, coil springs, lower arms, steering rack and tie rods, subframe
  for (const s of [-1, 1]) {
    const hz = s * (tW - 0.17), top = [a, yt(a) - 0.09, s * (W2 - 0.24)];
    Mx.add(new THREE.CylinderGeometry(0.075, 0.075, 0.05, 10), STEEL, 'm', CM.M(a, r, hz, Math.PI / 2, 0, 0));       // hub
    Mx.add(cylBetween([a, r - 0.06, hz], [a, r + 0.12, hz - s * 0.02], 0.04), STEEL, 'm');                            // upright
    Mx.add(cylBetween([a, r + 0.1, hz - s * 0.02], top, 0.03), DARK, 'm');                                            // damper
    Mx.add(coilSpring([a, r + 0.22, hz - s * 0.045], top, 0.07, 0.011, 5), 0xd0202a, 'p');
    Mx.add(cylBetween([a, 0.19, hz], [a + 0.06, 0.2, s * 0.3], 0.022), STEEL, 'm');                                   // lower arm
    Mx.add(cylBetween([a, 0.19, hz], [a - 0.26, 0.2, s * 0.32], 0.02), STEEL, 'm');
    Mx.add(cylBetween([a - 0.13, 0.27, hz - s * 0.02], [a - 0.15, 0.27, s * 0.26], 0.012), ALLOY, 'm');               // tie rod
  }
  Mx.add(cylBetween([a - 0.15, 0.27, -0.27], [a - 0.15, 0.27, 0.27], 0.03), ALLOY, 'm');
  Mx.box(0.12, 0.08, 0.7, a, 0.2, 0, STEEL, 'm');
  // rear: semi-trailing arms, spring/damper units, differential, half-shafts with CV boots, propshaft
  const rx2 = -b;
  Mx.add(new THREE.SphereGeometry(1, 10, 6), 0x6a6f75, 'm', CM.M(rx2, r - 0.02, 0, 0, 0, 0, 0.15, 0.13, 0.15));
  Mx.add(new THREE.CylinderGeometry(0.06, 0.06, 0.12, 9), 0x6a6f75, 'm', CM.M(rx2 + 0.16, r - 0.02, 0, 0, 0, Math.PI / 2));
  for (const s of [-1, 1]) {
    const hz = s * (tW - 0.17);
    Mx.add(new THREE.CylinderGeometry(0.075, 0.075, 0.05, 10), STEEL, 'm', CM.M(rx2, r, hz, Math.PI / 2, 0, 0));
    Mx.add(cylBetween([rx2, r, s * 0.16], [rx2, r, hz - s * 0.04], 0.022), 0x7a7f86, 'c');                            // half-shaft
    for (const zz of [s * 0.2, hz - s * 0.08]) Mx.add(new THREE.CylinderGeometry(0.042, 0.03, 0.08, 8), DARK, 'r', CM.M(rx2, r, zz, Math.PI / 2, 0, 0));
    Mx.add(cylBetween([rx2, 0.26, hz - s * 0.05], [rx2 + 0.45, 0.25, s * 0.45], 0.04), STEEL, 'm');                  // trailing arm
    Mx.add(cylBetween([rx2 - 0.06, r - 0.02, hz - s * 0.1], [rx2 - 0.06, 0.66, s * (W2 - 0.3)], 0.026), DARK, 'm');   // damper
    Mx.add(coilSpring([rx2 + 0.12, 0.25, s * (tW - 0.34)], [rx2 + 0.12, 0.5, s * (tW - 0.34)], 0.065, 0.011, 4), 0xd0202a, 'p');
  }
  Mx.box(0.12, 0.08, 0.95, rx2 + 0.3, 0.26, 0, STEEL, 'm');
  Mx.add(cylBetween([bay0 - 0.25, 0.32, 0], [rx2 + 0.22, r - 0.02, 0], 0.036), 0x7a7f86, 'c');                         // propshaft
  Mx.add(cylBetween([bay0 + 0.05, 0.36, 0], [bay0 - 0.35, 0.33, 0], 0.12, 0.09, 9), ALLOY, 'm');                      // gearbox
  Mx.add(cylBetween([(bay0 + bay1) / 2 - 0.07, 0.3, -0.36], [-L2 + 0.1, 0.24, -W2 * 0.54], 0.03), 0x787c80, 'c');     // exhaust
  Mx.add(cylBetween([-b - 0.12, 0.23, -W2 * 0.5], [-b - 0.62, 0.23, -W2 * 0.53], 0.09, 0.09, 9), 0x6c7075, 'm');      // silencer
  Mx.box(0.5, 0.16, 0.8, rx2 + 0.55, 0.32, 0, DARK, 't');                                                            // fuel cell
  out.mech = new THREE.Mesh(Mx.build(), litMat);

  // ---- wheels: rounded tyre, cross-spoke rim, brake disc and caliper
  const tyreProf = [[r * 0.67, -0.125], [r * 0.9, -0.135], [r * 0.985, -0.11], [r, -0.07], [r, 0.07], [r * 0.985, 0.11], [r * 0.9, 0.135], [r * 0.67, 0.125]].map(p => new THREE.Vector2(p[0], p[1]));
  car.wheels.forEach(W => {
    const s = W.py > 0 ? 1 : -1;
    const steer = new THREE.Group(); steer.position.set(W.px, r, W.py);
    const squash = new THREE.Group(); steer.add(squash);
    const wb = new GeoBuilder();
    wb.add(new THREE.LatheGeometry(tyreProf, 22), RUBBER, 'r', CM.M(0, 0, 0, Math.PI / 2, 0, 0));
    wb.add(new THREE.CylinderGeometry(r * 0.66, r * 0.66, 0.22, 18, 1, true), 0x7d838a, 'c', CM.M(0, 0, 0, Math.PI / 2, 0, 0));
    wb.add(new THREE.CylinderGeometry(r * 0.66, r * 0.66, 0.01, 18), 0x2b2e33, 'c', CM.M(0, 0, s * 0.02, Math.PI / 2, 0, 0));
    wb.add(new THREE.TorusGeometry(r * 0.645, 0.02, 4, 22), 0xe8ebee, 's', CM.M(0, 0, s * 0.11));
    for (let k = 0; k < 10; k++) { const t = k * Math.PI * 2 / 10; for (const tw of [-0.32, 0.32]) wb.add(new THREE.BoxGeometry(r * 0.5, 0.022, 0.02), 0xd6dade, 's', CM.M(Math.cos(t) * r * 0.36, Math.sin(t) * r * 0.36, s * (0.09 + (tw > 0 ? 0.006 : 0)), 0, 0, t + tw)); }
    wb.add(new THREE.CylinderGeometry(0.06, 0.06, 0.04, 10), 0xe6e9ec, 'c', CM.M(0, 0, s * 0.095, Math.PI / 2, 0, 0));
    for (let k = 0; k < 5; k++) { const t = k * Math.PI * 2 / 5; wb.add(new THREE.CylinderGeometry(0.011, 0.011, 0.03, 6), 0x9da3a9, 'c', CM.M(Math.cos(t) * 0.04, Math.sin(t) * 0.04, s * 0.12, Math.PI / 2, 0, 0)); }
    const spin = new THREE.Mesh(wb.build(), litMat); squash.add(spin);
    const bb = new GeoBuilder();
    bb.add(new THREE.CylinderGeometry(r * 0.52, r * 0.52, 0.025, 14), 0x6f747b, 'c', CM.M(0, 0, s * 0.03, Math.PI / 2, 0, 0));
    bb.box(0.12, 0.16, 0.06, -r * 0.34, r * 0.22, s * 0.05, 0xd23a2a, 't', 0, 0, 0.5);
    squash.add(new THREE.Mesh(bb.build(), litMat));
    out.wheels.push({ steer, squash, spin });
  });
  return out;
}
