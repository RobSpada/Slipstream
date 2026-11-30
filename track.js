// ===== Track geometry: centripetal Catmull-Rom loop, sampling, racing line =====
function buildTrack(def) {
  const P = def.pts.map(p => ({ x: p[0], y: p[1] }));
  const n = P.length, raw = [];
  for (let i = 0; i < n; i++) {
    const p0 = P[(i - 1 + n) % n], p1 = P[i], p2 = P[(i + 1) % n], p3 = P[(i + 2) % n];
    const tj = (a, b) => Math.pow(Math.hypot(b.x - a.x, b.y - a.y), 0.5) || 1e-3;
    const t0 = 0, t1 = t0 + tj(p0, p1), t2 = t1 + tj(p1, p2), t3 = t2 + tj(p2, p3);
    const segLen = Math.hypot(p2.x - p1.x, p2.y - p1.y), steps = Math.max(8, Math.ceil(segLen / 0.5));
    for (let s = 0; s < steps; s++) {
      const t = t1 + (t2 - t1) * s / steps;
      const L = (pa, pb, ta, tb) => ({ x: (tb - t) / (tb - ta) * pa.x + (t - ta) / (tb - ta) * pb.x, y: (tb - t) / (tb - ta) * pa.y + (t - ta) / (tb - ta) * pb.y });
      const A1 = L(p0, p1, t0, t1), A2 = L(p1, p2, t1, t2), A3 = L(p2, p3, t2, t3);
      const B1 = L(A1, A2, t0, t2), B2 = L(A2, A3, t1, t3);
      raw.push(L(B1, B2, t1, t2));
    }
  }
  // resample at even spacing
  const DS = 2;
  const cum = [0];
  for (let i = 1; i <= raw.length; i++) { const a = raw[i - 1], b = raw[i % raw.length]; cum.push(cum[i - 1] + Math.hypot(b.x - a.x, b.y - a.y)); }
  const total = cum[raw.length], N = Math.round(total / DS), ds = total / N;
  const x = new Float32Array(N), y = new Float32Array(N);
  let j = 0;
  for (let i = 0; i < N; i++) {
    const d = i * ds;
    while (cum[j + 1] < d) j++;
    const a = raw[j], b = raw[(j + 1) % raw.length], f = (d - cum[j]) / ((cum[j + 1] - cum[j]) || 1);
    x[i] = a.x + (b.x - a.x) * f; y[i] = a.y + (b.y - a.y) * f;
  }
  const tx = new Float32Array(N), ty = new Float32Array(N), nx = new Float32Array(N), ny = new Float32Array(N);
  for (let i = 0; i < N; i++) {
    const a = (i - 1 + N) % N, b = (i + 1) % N;
    let dx = x[b] - x[a], dy = y[b] - y[a]; const l = Math.hypot(dx, dy) || 1; dx /= l; dy /= l;
    tx[i] = dx; ty[i] = dy; nx[i] = -dy; ny[i] = dx; // normal = left-hand of tangent rotated (+90°)
  }
  const T = { def, N, ds, len: total, x, y, tx, ty, nx, ny };
  T.curv = curvatureOf(T, x, y, 4);
  // racing line, built the way a driver reads each corner: turn in from the outside, clip the apex on the
  // inside at the point of tightest curvature, let the car run out to the outside on exit. Control points
  // are placed per corner, joined, then smoothed so the line flows.
  const off = new Float32Array(N), lim = HW - 1.6;
  const lx = new Float32Array(N), ly = new Float32Array(N);
  const box = (arr, w) => { const o = new Float32Array(N); let acc = 0; for (let k = -w; k <= w; k++) acc += arr[(k + N) % N]; for (let i = 0; i < N; i++) { o[i] = acc / (2 * w + 1); acc += arr[(i + w + 1) % N] - arr[(i - w + N) % N]; } return o; };
  const ks = box(box(T.curv, Math.round(12 / ds)), Math.round(12 / ds));
  const ctrl = [], span = Math.round(45 / ds);
  for (let i = 0; i < N; i++) {
    const a = Math.abs(ks[i]); if (a < 1 / 160) continue;
    let peak = true; for (let k = -span; k <= span && peak; k++) if (k && Math.abs(ks[(i + k + N) % N]) > a) peak = false;
    if (!peak) continue;
    const s = Math.sign(ks[i]), D = clampN(1.1 / a, 28, 75) / ds, depth = clampN(a * 90, 0.45, 1);
    ctrl.push([i - D, -s * lim * depth], [i, s * lim * depth], [i + D, -s * lim * depth]);
  }
  if (ctrl.length) {
    const pts = ctrl.map(([i, o]) => [((Math.round(i) % N) + N) % N, o]).sort((p, q) => p[0] - q[0]);
    const merged = []; for (const p of pts) { const q = merged[merged.length - 1]; if (q && p[0] - q[0] < 12 / ds) { q[1] = (q[1] + p[1]) / 2; } else merged.push(p.slice()); }
    for (let m = 0; m < merged.length; m++) {
      const [i0, o0] = merged[m], [i1r, o1] = merged[(m + 1) % merged.length], i1 = m + 1 < merged.length ? i1r : i1r + N;
      for (let i = i0; i < i1; i++) { const f = (i - i0) / Math.max(1, i1 - i0), e2 = f * f * (3 - 2 * f); off[i % N] = o0 + (o1 - o0) * e2; }
    }
  }
  let sm = box(box(off, Math.round(8 / ds)), Math.round(8 / ds));
  for (let i = 0; i < N; i++) off[i] = clampN(sm[i], -lim, lim);
  for (let i = 0; i < N; i++) { lx[i] = x[i] + nx[i] * off[i]; ly[i] = y[i] + ny[i] * off[i]; }
  T.line = off; T.lx = lx; T.ly = ly;
  T.lineRadius = curvatureOf(T, lx, ly, 5).map(k => 1 / Math.max(Math.abs(k), 1e-4));
  return T;
}

function clampN(v, a, b) { return v < a ? a : v > b ? b : v; }
function curvatureOf(T, x, y, w) {
  const N = T.N, k = new Float32Array(N);
  for (let i = 0; i < N; i++) {
    const a = (i - w + N) % N, b = (i + w) % N;
    const ax = x[a], ay = y[a], bx = x[i], by = y[i], cx = x[b], cy = y[b];
    const cross = (bx - ax) * (cy - ay) - (by - ay) * (cx - ax);
    const d1 = Math.hypot(bx - ax, by - ay), d2 = Math.hypot(cx - bx, cy - by), d3 = Math.hypot(cx - ax, cy - ay);
    k[i] = 2 * cross / ((d1 * d2 * d3) || 1);
  }
  return k;
}

// nearest sample search around a hint index
function nearestIdx(T, px, py, hint, range) {
  let best = hint, bd = Infinity;
  if (hint < 0) { range = T.N; hint = 0; }
  for (let k = -range; k <= range; k++) {
    const i = ((hint + k) % T.N + T.N) % T.N;
    const d = (T.x[i] - px) ** 2 + (T.y[i] - py) ** 2;
    if (d < bd) { bd = d; best = i; }
  }
  return best;
}
function lateralAt(T, i, px, py) { return (px - T.x[i]) * T.nx[i] + (py - T.y[i]) * T.ny[i]; }

if (typeof module !== 'undefined') module.exports = { buildTrack, nearestIdx };
