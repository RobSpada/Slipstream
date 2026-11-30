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
  // racing line: K1999 relaxation (Coulom's algorithm, as used by TORCS robots). The line lives inside the usable
  // band of the track; every point is pulled so its curvature becomes the distance-weighted mean of its neighbours',
  // coarse-to-fine. The result uses the full width: outside on entry, clipping the apex, out to the edge on exit,
  // with curvature changing as gently as the track allows (which is what makes a line fast).
  const lim = HW - 1.15, X = new Float64Array(N), Y = new Float64Array(N), lane = new Float64Array(N).fill(0.5);
  for (let i = 0; i < N; i++) { X[i] = x[i]; Y[i] = y[i]; }
  const rinv = (p, px, py, n) => {
    const x1 = X[n] - px, y1 = Y[n] - py, x2 = X[p] - px, y2 = Y[p] - py, x3 = X[n] - X[p], y3 = Y[n] - Y[p];
    const nnn = Math.sqrt((x1 * x1 + y1 * y1) * (x2 * x2 + y2 * y2) * (x3 * x3 + y3 * y3)); return nnn > 1e-12 ? 2 * (x1 * y2 - x2 * y1) / nnn : 0;
  };
  const adjust = (p, i, n, target) => {
    const ax = x[i] - nx[i] * lim, ay = y[i] - ny[i] * lim, wx = nx[i] * 2 * lim, wy = ny[i] * 2 * lim, old = lane[i];
    const dx = X[n] - X[p], dy = Y[n] - Y[p], den = wx * dy - wy * dx;
    let t = Math.abs(den) > 1e-9 ? ((X[p] - ax) * dy - (Y[p] - ay) * dx) / den : old;
    const qx = ax + wx * t, qy = ay + wy * t, dR = rinv(p, qx + wx * 1e-4, qy + wy * 1e-4, n);
    if (Math.abs(dR) > 1e-9) t += 1e-4 / dR * target;
    t = clampN(t, 0, 1); lane[i] = t; X[i] = ax + wx * t; Y[i] = ay + wy * t;
  };
  const smooth = step => {
    let prev = Math.floor((N - step) / step) * step, pp = prev - step, next = step, nn = next + step;
    for (let i = 0; i <= N - step; i += step) {
      const r0 = rinv(pp, X[prev], Y[prev], i), r1 = rinv(i, X[next], Y[next], nn);
      const lp = Math.hypot(X[i] - X[prev], Y[i] - Y[prev]), ln = Math.hypot(X[i] - X[next], Y[i] - Y[next]);
      adjust(prev, i, next, (ln * r0 + lp * r1) / (ln + lp || 1));
      pp = prev; prev = i; next = nn; nn = next + step; if (nn > N - step) nn = 0;
    }
  };
  const stepInterp = (i0, i1, step) => {
    let next = (i1 + step) % N; if (next > N - step) next = 0;
    let prev = Math.floor(((N + i0 - step) % N) / step) * step; if (prev > N - step) prev -= step;
    const r0 = rinv(prev, X[i0], Y[i0], i1 % N), r1 = rinv(i0, X[i1 % N], Y[i1 % N], next);
    for (let k = i1; --k > i0;) { const f = (k - i0) / (i1 - i0); adjust(i0, k, i1 % N, f * r1 + (1 - f) * r0); }
  };
  for (let step = 128; (step >>= 1) > 0;) {
    if (step * 4 > N) continue;
    for (let it = Math.round(100 * Math.sqrt(step)); it > 0; it--) smooth(step);
    let i = 0; for (; i + step < N; i += step) stepInterp(i, i + step, step); stepInterp(i, N, step);
  }
  const off = new Float32Array(N), lx = new Float32Array(N), ly = new Float32Array(N);
  for (let i = 0; i < N; i++) { off[i] = -lim + lane[i] * 2 * lim; lx[i] = X[i]; ly[i] = Y[i]; }
  T.line = off; T.lx = lx; T.ly = ly;
  T.lineK = curvatureOf(T, lx, ly, 4);
  T.lhd = new Float32Array(N); for (let i = 0; i < N; i++) { const a = (i - 1 + N) % N, b = (i + 1) % N; T.lhd[i] = Math.atan2(ly[b] - ly[a], lx[b] - lx[a]); }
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
