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
    return g;
  }
}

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
const lerpPts = (pts, x) => { if (x <= pts[0][0]) return pts[0][1]; for (let i = 1; i < pts.length; i++) if (x <= pts[i][0]) { const [x0, y0] = pts[i - 1], [x1, y1] = pts[i]; return y0 + (y1 - y0) * (x - x0) / (x1 - x0); } return pts[pts.length - 1][1]; };

// Original late-80s box-flared touring saloon: upright glasshouse, long flat bonnet, crisp shoulder crease,
// squared-off box arches that follow the wheels, deep air dam, raised boot with wing.
function buildCarModel(car) {
  const sp = car.spec, L2 = car.L2, W2 = car.W2, a = car.a, b = car.b, r = car.r;
  const paint = new THREE.Color(car.color);
  const out = { parts: {}, lightMats: {}, wheels: [], decals: [] };
  const litMat = new THREE.MeshPhongMaterial({ vertexColors: true, shininess: 90, specular: 0x666666, side: THREE.DoubleSide });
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
  const B = new GeoBuilder();

  // ---- body shell (lofted cross-sections every 5 cm: arches stay truly round)
  const rings = [];
  for (let x = -L2; x <= L2 + 1e-6; x += 0.05) {
    const w = wOf(x), wL = w + flare(x), yB = yb(x), yS = ys(x), yT = yt(x), cr = crown(x), arch = inArch(x);
    const yIn = arch ? yB : 0.24;
    const half = [[w - 0.26, 0.24], [w - 0.25, yIn], [wL - 0.012, yB], [wL, yB + 0.02], [wL, yS - 0.012], [w + 0.003, yS], [w - 0.006, yS + 0.006],
      [w - 0.022, yT - 0.04], [w - 0.06, yT - 0.006], [w * 0.55, yT + cr * 0.8]];
    const ring = [[x, 0.24, 0], ...half.map(([z, y]) => [x, y, z]), [x, yT + cr, 0], ...half.slice().reverse().map(([z, y]) => [x, y, -z])];
    rings.push(ring.map(([px, py, pz]) => [lean(px, py), py, pz]));
  }
  B.add(loftGeo(rings), paint, 'p');
  // ---- glasshouse: upright, slim pillars, gentle tumblehome
  const yTopG = x => x > xA ? yt(xws) + (yRoof - 0.01 - yt(xws)) * (xws - x) / (xws - xA) : x < xC ? yt(xrw) + (yRoof - 0.01 - yt(xrw)) * (x - xrw) / (xC - xrw) : yRoof;
  const gRings = [];
  for (let x = xrw - 0.02; x <= xws + 0.03; x += 0.05) {
    const w = wOf(x), g0 = yt(x) - 0.02, gT = Math.max(yTopG(x), g0 + 0.01), w0 = w - 0.07, wT = w - 0.16;
    // roof and glass slopes curve across the car, not flat
    const half = [[w0, g0], [wT, gT - 0.04], [wT - 0.05, gT - 0.005], [wT * 0.62, gT + 0.022], [wT * 0.3, gT + 0.032]];
    gRings.push([[x, g0, 0], ...half.map(([z, y]) => [x, y, z]), [x, gT + 0.036, 0], ...half.slice().reverse().map(([z, y]) => [x, y, -z])]);
  }
  B.add(loftGeo(gRings), paint, 'p');
  // glass + black rubber surrounds
  const quad = (p0, p1, p2, p3) => { const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.Float32BufferAttribute([...p0, ...p1, ...p2, ...p0, ...p2, ...p3], 3)); return g; };
  const slopeGlass = (bx, by, tx, ty, wb0, wt0, outSign, off, grow) => {
    const dx = tx - bx, dy = ty - by, l = Math.hypot(dx, dy), nx = outSign * dy / l, ny = -outSign * dx / l;
    const A = [bx - dx / l * grow + nx * off, by - dy / l * grow + ny * off], T = [tx + dx / l * grow + nx * off, ty + dy / l * grow + ny * off];
    return quad([A[0], A[1], -(wb0 + grow)], [A[0], A[1], wb0 + grow], [T[0], T[1], wt0 + grow], [T[0], T[1], -(wt0 + grow)]);
  };
  // curved glass: wraps across the car (follows the roof crown) and bows slightly outward along its length
  const curvedGlass = (bx, by, tx, ty, hw0, hw1, outSign, off, grow) => {
    const dx = tx - bx, dy = ty - by, l = Math.hypot(dx, dy), nx = outSign * dy / l, ny = -outSign * dx / l, ux = dx / l, uy = dy / l;
    const NU = 12, NV = 6, P = [], pos = [];
    for (let j = 0; j <= NV; j++) { const v = j / NV, row = []; for (let i = 0; i <= NU; i++) {
      const u = i / NU * 2 - 1, hw = hw0 + (hw1 - hw0) * v + grow, bow = 0.018 * Math.sin(Math.PI * v), cr = 0.036 * (1 - u * u);
      const cx = bx + dx * v + ux * grow * (2 * v - 1), cy = by + dy * v + uy * grow * (2 * v - 1);
      row.push([cx + nx * (off + bow), cy + ny * (off + bow) + cr, u * hw]); } P.push(row); }
    for (let j = 0; j < NV; j++) for (let i = 0; i < NU; i++) { const a = P[j][i], b2 = P[j][i + 1], c = P[j + 1][i + 1], d2 = P[j + 1][i]; pos.push(...a, ...b2, ...c, ...a, ...c, ...d2); }
    const g = new THREE.BufferGeometry(); g.setAttribute('position', new THREE.Float32BufferAttribute(pos, 3)); return g;
  };
  void slopeGlass;
  const ws0 = [xws - 0.03, yt(xws) + 0.03], ws1 = [xA + 0.05, yRoof - 0.04];
  B.add(curvedGlass(ws0[0], ws0[1], ws1[0], ws1[1], W2 - 0.14, W2 - 0.23, 1, 0.008, 0.035), TRIM, 't');
  B.add(curvedGlass(ws0[0], ws0[1], ws1[0], ws1[1], W2 - 0.14, W2 - 0.23, 1, 0.016, 0), GLASS, 'g');
  const rw0 = [xrw + 0.05, yt(xrw) + 0.03], rw1 = [xC - 0.05, yRoof - 0.04];
  B.add(curvedGlass(rw0[0], rw0[1], rw1[0], rw1[1], W2 - 0.14, W2 - 0.23, -1, 0.008, 0.035), TRIM, 't');
  B.add(curvedGlass(rw0[0], rw0[1], rw1[0], rw1[1], W2 - 0.14, W2 - 0.23, -1, 0.016, 0), GLASS, 'g');
  const yBelt = yt(xB), zSide = (y, extra) => (W2 - 0.07) + ((W2 - 0.16) - (W2 - 0.07)) * clamp((y - (yBelt - 0.02)) / (yRoof - 0.035 - (yBelt - 0.02)), 0, 1) + extra;
  const sideWin = (pts, s, extra, grow) => {
    const cx = pts.reduce((q, p) => q + p[0], 0) / pts.length, cy = pts.reduce((q, p) => q + p[1], 0) / pts.length;
    const P = pts.map(([x, y]) => { const dx = x - cx, dy = y - cy, l = Math.hypot(dx, dy) || 1; return [x + dx / l * grow, y + dy / l * grow]; });
    const g = new THREE.ShapeGeometry(CM.shape(P)); const p = g.attributes.position;
    for (let i = 0; i < p.count; i++) p.setZ(i, s * zSide(p.getY(i), extra));
    return g;
  };
  const yWb = y => y, wTop = yRoof - 0.075;
  const door = [[xws - 0.07, yt(xws - 0.07) + 0.035], [xB + 0.03, yt(xB) + 0.035], [xB + 0.03, wTop], [xA - 0.05, wTop]];
  const quarter = [[xB - 0.03, yt(xB) + 0.035], [xC - 0.14, yt(xC - 0.14) + 0.035], [xC + 0.08, wTop], [xB - 0.03, wTop]];
  void yWb;
  for (const s of [-1, 1]) for (const w of [door, quarter]) { B.add(sideWin(w, s, 0.006, 0.035), TRIM, 't'); B.add(sideWin(w, s, 0.012, 0), GLASS, 'g'); }
  // ---- racing side skirts: run arch to arch at bumper height and flare width, so the kit reads as one piece
  {
    const k0 = -b + rA - 0.02, k1 = a - rA + 0.02, so = W2 + FL + 0.004, si = W2 - 0.04;
    const sec = [[si, 0.17], [so - 0.02, 0.175], [so, 0.2], [so + 0.004, 0.42], [so - 0.01, 0.44], [si, 0.45]];
    for (const s of [-1, 1]) {
      const rings = [];
      for (let x = k0; x <= k1 + 1e-6; x += (k1 - k0) / 16) { const r2 = sec.map(([z, y]) => [x, y, s * z]); rings.push(s > 0 ? r2 : r2.reverse()); }
      B.add(loftGeo(rings), paint, 'p');
      B.box(k1 - k0 - 0.02, 0.02, 0.03, (k0 + k1) / 2, 0.175, s * (so - 0.005), TRIM, 't');
    }
  }
  // ---- front: black lamp panel and slatted grille (nose leans forward)
  const tilt = -Math.atan(0.12), nose = y => L2 + (y - 0.5) * 0.12;
  B.box(0.02, 0.2, (wOf(L2) - 0.02) * 2, nose(0.6) + 0.012, 0.6, 0, TRIM, 't', 0, 0, tilt);
  for (let k = 0; k < 4; k++) B.box(0.02, 0.018, W2 * 0.46, nose(0.545 + k * 0.035) + 0.026, 0.545 + k * 0.035, 0, CHROME, 'c', 0, 0, tilt);
  // ---- rear: black centre panel, boot shut line
  B.box(0.02, 0.15, W2 * 0.62, -L2 - 0.008, 0.76, 0, TRIM, 't');
  B.box(0.03, 0.008, (W2 - 0.1) * 2, xrw - 0.06, yt(xrw - 0.06) + 0.006, 0, TRIM, 't');
  // ---- sides: rub strips, sills, door shut lines, handles, repeaters, fuel flap
  const xs0 = -b + rA + 0.15, xs1 = a - rA - 0.15;
  for (const s of [-1, 1]) {
    B.box(xs1 - xs0 + 0.24, 0.05, 0.022, (xs0 + xs1) / 2, 0.4, s * (W2 + FL + 0.012), TRIM, 't');
    B.box(0.012, yt(xws) - 0.32, 0.01, xws + 0.04, (yt(xws) + 0.32) / 2, s * (W2 + 0.004), TRIM, 't');
    B.box(0.012, yt(xB) - 0.32, 0.01, xB - 0.05, (yt(xB) + 0.32) / 2, s * (W2 + 0.004), TRIM, 't');
    B.box(0.13, 0.025, 0.022, xB - 0.22, 0.79, s * (W2 - 0.006), CHROME, 'c');
    B.box(0.06, 0.025, 0.01, a - rA - 0.24, 0.66, s * (W2 + 0.004), 0xff8a1e, 't');
  }
  B.add(new THREE.CylinderGeometry(0.06, 0.06, 0.01, 16), TRIM, 't', CM.M(-b + 0.02, 0.81, W2 - 0.007, Math.PI / 2, 0, 0));
  for (const s of [-0.3, 0.22]) B.box(0.018, 0.012, W2 * 0.8, xws - 0.02, yt(xws) + 0.045, s * W2, TRIM, 't', 0, 0.25, 0);
  B.add(new THREE.CylinderGeometry(0.005, 0.005, 0.6, 4), TRIM, 't', CM.M(-L2 + 0.4, yt(-L2 + 0.4) + 0.3, -W2 * 0.7, 0, 0, 0.3));
  out.bodyGeo = B.build();
  out.body = new THREE.Mesh(out.bodyGeo, litMat);

  // ---- race-number roundels on the doors (separate textured, deformable)
  const cv = document.createElement('canvas'); cv.width = cv.height = 128; const g2 = cv.getContext('2d');
  g2.fillStyle = '#fff'; g2.beginPath(); g2.arc(64, 64, 62, 0, 7); g2.fill();
  g2.fillStyle = '#15171b'; g2.font = 'italic 800 76px Saira, system-ui, sans-serif'; g2.textAlign = 'center'; g2.textBaseline = 'middle'; g2.fillText(String(car.num || 1), 62, 68);
  const decTex = new THREE.CanvasTexture(cv); decTex.encoding = THREE.sRGBEncoding;
  const decMat = new THREE.MeshLambertMaterial({ map: decTex, transparent: true, alphaTest: 0.4 });
  for (const s of [-1, 1]) {
    const pg = new THREE.PlaneGeometry(0.42, 0.42, 4, 4); pg.applyMatrix4(CM.M((xws + xB) / 2 - 0.02, 0.6, s * (W2 + 0.007), 0, s > 0 ? 0 : Math.PI, 0));
    pg.userData.base = Float32Array.from(pg.attributes.position.array);
    out.decals.push(new THREE.Mesh(pg, decMat));
  }

  // ---- detachable parts (each one draw call, pivot at its mounting point)
  const part = (build, px, py, pz) => { const gb = new GeoBuilder(); build(gb); const m = new THREE.Mesh(gb.build(px, py, pz), litMat); m.position.set(px, py, pz); return m; };
  // wrap-around bumpers: a rounded profile swept along a path that runs across the nose/tail, curves round
  // the corner and continues back along the side to meet the flare at the wheel arch
  const bumperPath = front => {
    const sx = front ? 1 : -1, W = W2 + FL + 0.012, Rc = 0.32, xF = L2 + 0.05, xEnd = (front ? a : b) + rA + 0.08, cx = xF - Rc;
    const half = [];
    for (let x = xEnd; x < cx - 0.01; x += 0.05) half.push([x, W, 0, 1]);
    for (let k = 0; k <= 10; k++) { const t = k / 10 * Math.PI / 2; half.push([cx + Math.sin(t) * Rc, W - Rc + Math.cos(t) * Rc, Math.sin(t), Math.cos(t)]); }
    for (let z = W - Rc - 0.07; z > 0.01; z -= 0.08) half.push([xF, z, 1, 0]);
    const path = [...half, [xF, 0, 1, 0], ...half.slice().reverse().map(([x, z, nx, nz]) => [x, -z, nx, -nz])];
    return path.map(([x, z, nx, nz]) => [sx * x, z, sx * nx, nz]);
  };
  const sweep = (path, prof) => loftGeo(path.map(([x, z, nx, nz]) => prof.map(([o, y]) => [x + nx * o, y, z + nz * o])));
  const bumper = (front, gb) => {
    const p = bumperPath(front), lo = front ? 0.17 : 0.19;
    gb.add(sweep(p, [[-0.17, lo], [0, lo], [0.028, lo + 0.05], [0.034, 0.41], [0.004, 0.465], [-0.09, 0.49], [-0.17, 0.47]]), paint, 'p');
    gb.add(sweep(p, [[0.026, 0.375], [0.046, 0.38], [0.046, 0.42], [0.03, 0.425]]), TRIM, 't');                          // rub strip
    gb.add(sweep(p, [[-0.06, lo - 0.012], [0.06, lo - 0.008], [0.06, lo + 0.008], [-0.06, lo + 0.006]]), TRIM, 't');      // splitter / lip
  };
  const fx = L2 + 0.05;
  out.parts.bumperF = part(gb => {
    bumper(true, gb);
    gb.box(0.02, 0.06, W2 * 0.8, fx + 0.034, 0.27, 0, TRIM, 't');                                         // lower intake
    for (const s of [-1, 1]) {
      gb.box(0.02, 0.055, 0.13, fx + 0.035, 0.31, s * W2 * 0.58, 0xfff1b8, 't');                         // fog lamps
      gb.box(0.02, 0.04, 0.1, fx + 0.03, 0.44, s * W2 * 0.7, 0xff8a1e, 't');                             // indicators
    }
    gb.box(0.01, 0.08, 0.4, fx + 0.036, 0.315, 0, 0xf4f4f4, 't');                                         // plate
  }, L2, 0.32, 0);
  out.parts.bumperR = part(gb => {
    bumper(false, gb);
    gb.box(0.16, 0.04, W2 * 1.3, -L2 - 0.02, 0.19, 0, TRIM, 't');                                         // diffuser
    gb.box(0.01, 0.08, 0.4, -fx - 0.036, 0.3, 0, 0xf4f4f4, 't');                                           // plate
    for (const s of [-1, 1]) gb.box(0.012, 0.03, 0.12, -fx - 0.034, 0.3, s * W2 * 0.62, 0xc0262b, 't');  // reflectors
    for (const z of [-W2 * 0.62, -W2 * 0.46]) gb.add(new THREE.CylinderGeometry(0.032, 0.032, 0.18, 14), CHROME, 'c', CM.M(-fx - 0.02, 0.23, z, 0, 0, Math.PI / 2));
  }, -L2, 0.34, 0);
  // bonnet: a thin lofted panel sitting proud of the shell so its shut lines show
  const bx0 = xws + 0.03, bonRings = [];
  for (let x = bx0; x <= L2 - 0.07; x += 0.06) {
    const w = wOf(x) - 0.075, y = yt(x), cr = crown(x) || 0.022;
    const half = [[w, y - 0.004], [w + 0.004, y + 0.012], [w * 0.55, y + cr * 0.8 + 0.014]];
    bonRings.push([[x, y + 0.006, 0], ...half.map(([z, yy]) => [x, yy, z]), [x, y + cr + 0.016, 0], ...half.slice().reverse().map(([z, yy]) => [x, yy, -z])]);
  }
  out.parts.bonnet = part(gb => gb.add(loftGeo(bonRings), paint, 'p'), bx0, yt(bx0) + 0.01, 0);
  if (sp.spoiler) {
    const wy = yt(-L2 + 0.2) + 0.13;
    out.parts.spoiler = part(gb => {
      gb.box(0.3, 0.032, W2 * 1.84, -L2 + 0.19, wy, 0, paint, 'p', 0, 0, 0.07);
      gb.box(0.024, 0.045, W2 * 1.84, -L2 + 0.05, wy + 0.015, 0, TRIM, 't');
      for (const s of [-1, 1]) { gb.box(0.14, 0.13, 0.035, -L2 + 0.21, wy - 0.07, s * W2 * 0.6, TRIM, 't'); gb.box(0.3, 0.1, 0.018, -L2 + 0.19, wy, s * W2 * 0.93, TRIM, 't'); }
    }, -L2 + 0.21, wy - 0.12, 0);
  }
  for (const s of [-1, 1]) {
    const k = s < 0 ? 'mirrorL' : 'mirrorR', mz = s * (W2 - 0.05), my = yt(xws) + 0.08, mx = xws - 0.1;
    out.parts[k] = part(gb => {
      gb.box(0.07, 0.03, 0.12, mx + 0.01, my - 0.02, mz + s * 0.06, TRIM, 't');
      gb.box(0.15, 0.1, 0.16, mx, my + 0.03, mz + s * 0.15, paint, 'p');
      gb.box(0.008, 0.075, 0.13, mx - 0.076, my + 0.03, mz + s * 0.15, CHROME, 'c');
    }, mx, my, mz);
  }
  // quad round headlamps with chrome bezels (unlit lamps)
  const lampG = new THREE.CylinderGeometry(0.072, 0.072, 0.02, 20);
  for (const s of [-1, 1]) {
    const k = s < 0 ? 'lightFL' : 'lightFR', ly = 0.605, lx = nose(ly) + 0.03;
    const grp = part(gb => { for (const zz of [0.47, 0.77]) gb.add(new THREE.TorusGeometry(0.079, 0.013, 8, 24), CHROME, 'c', CM.M(lx, ly, s * W2 * zz, 0, Math.PI / 2, tilt)); }, lx, ly, s * W2 * 0.62);
    const lm = new THREE.MeshBasicMaterial({ color: 0xfff6d8 }); out.lightMats[k] = { mat: lm, on: 0xfff6d8 };
    const lb = new GeoBuilder(); for (const zz of [0.47, 0.77]) lb.add(lampG, 0xffffff, 't', CM.M(lx - 0.004, ly, s * W2 * zz, 0, 0, Math.PI / 2 + tilt));
    const lamp = new THREE.Mesh(lb.build(lx, ly, s * W2 * 0.62), lm); grp.add(lamp);
    out.parts[k] = grp;
  }
  // tail-light clusters: red / amber / clear segments, unlit
  for (const s of [-1, 1]) {
    const k = s < 0 ? 'lightRL' : 'lightRR', tb = new GeoBuilder(), tx = -L2 - 0.012;
    tb.box(0.035, 0.15, W2 * 0.44, tx, 0.76, s * W2 * 0.56, 0xd8121c, 't');
    tb.box(0.035, 0.15, W2 * 0.14, tx - 0.002, 0.76, s * W2 * 0.86, 0xff8a1e, 't');
    tb.box(0.035, 0.15, W2 * 0.1, tx - 0.002, 0.76, s * W2 * 0.3, 0xf4f4f4, 't');
    const tm = new THREE.MeshBasicMaterial({ vertexColors: true, color: 0xffffff }); out.lightMats[k] = { mat: tm, on: 0xffffff };
    const mm = new THREE.Mesh(tb.build(-L2, 0.76, s * W2 * 0.6), tm); mm.position.set(-L2, 0.76, s * W2 * 0.6);
    out.parts[k] = mm;
  }

  // ---- wheels: rounded tyre, 5-spoke rim, brake disc and caliper
  const tyreProf = [[r * 0.67, -0.125], [r * 0.9, -0.135], [r * 0.985, -0.11], [r, -0.07], [r, 0.07], [r * 0.985, 0.11], [r * 0.9, 0.135], [r * 0.67, 0.125]].map(p => new THREE.Vector2(p[0], p[1]));
  car.wheels.forEach(W => {
    const s = W.py > 0 ? 1 : -1;
    const steer = new THREE.Group(); steer.position.set(W.px, r, W.py);
    const squash = new THREE.Group(); steer.add(squash);
    const wb = new GeoBuilder();
    wb.add(new THREE.LatheGeometry(tyreProf, 36), RUBBER, 'r', CM.M(0, 0, 0, Math.PI / 2, 0, 0));
    wb.add(new THREE.CylinderGeometry(r * 0.66, r * 0.66, 0.22, 32, 1, true), 0x7d838a, 'c', CM.M(0, 0, 0, Math.PI / 2, 0, 0));
    wb.add(new THREE.CylinderGeometry(r * 0.66, r * 0.66, 0.01, 32), 0x2b2e33, 'c', CM.M(0, 0, s * 0.02, Math.PI / 2, 0, 0));
    wb.add(new THREE.TorusGeometry(r * 0.645, 0.02, 6, 36), 0xe8ebee, 'c', CM.M(0, 0, s * 0.11));
    // cross-spoke (mesh) rim like the classic touring cars
    for (let k = 0; k < 10; k++) { const t = k * Math.PI * 2 / 10; for (const tw of [-0.32, 0.32]) wb.add(new THREE.BoxGeometry(r * 0.5, 0.022, 0.02), 0xd6dade, 'c', CM.M(Math.cos(t) * r * 0.36, Math.sin(t) * r * 0.36, s * (0.09 + (tw > 0 ? 0.006 : 0)), 0, 0, t + tw)); }
    wb.add(new THREE.CylinderGeometry(0.06, 0.06, 0.04, 16), 0xe6e9ec, 'c', CM.M(0, 0, s * 0.095, Math.PI / 2, 0, 0));
    const spin = new THREE.Mesh(wb.build(), litMat); squash.add(spin);
    const bb = new GeoBuilder();
    bb.add(new THREE.CylinderGeometry(r * 0.52, r * 0.52, 0.025, 16), 0x6f747b, 'c', CM.M(0, 0, s * 0.03, Math.PI / 2, 0, 0));
    bb.box(0.12, 0.16, 0.06, -r * 0.34, r * 0.22, s * 0.05, 0xd23a2a, 't', 0, 0, 0.5);
    squash.add(new THREE.Mesh(bb.build(), litMat));
    out.wheels.push({ steer, squash, spin });
  });
  return out;
}
