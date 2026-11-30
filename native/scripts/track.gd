class_name Track
extends RefCounted
## Track geometry: centripetal Catmull-Rom loop resampled every 2 m, tangents, normals, curvature and the
## racing line (K1999 curvature relaxation across the usable width).

var def: Dictionary
var N: int
var ds: float
var length: float
var x := PackedFloat32Array(); var y := PackedFloat32Array()
var tx := PackedFloat32Array(); var ty := PackedFloat32Array()
var nx := PackedFloat32Array(); var ny := PackedFloat32Array()
var curv := PackedFloat32Array()
var line := PackedFloat32Array()      # racing line lateral offset from centre
var lx := PackedFloat32Array(); var ly := PackedFloat32Array()
var lineK := PackedFloat32Array(); var lineR := PackedFloat32Array(); var lhd := PackedFloat32Array()
var bounds := Rect2()

func _init(d: Dictionary) -> void:
	def = d
	var P: Array = d.pts
	var n := P.size()
	var raw: Array[Vector2] = []
	for i in n:
		var p0 := Vector2(P[(i - 1 + n) % n][0], P[(i - 1 + n) % n][1]); var p1 := Vector2(P[i][0], P[i][1])
		var p2 := Vector2(P[(i + 1) % n][0], P[(i + 1) % n][1]); var p3 := Vector2(P[(i + 2) % n][0], P[(i + 2) % n][1])
		var t0 := 0.0
		var t1 := t0 + maxf(pow(p0.distance_to(p1), 0.5), 1e-3)
		var t2 := t1 + maxf(pow(p1.distance_to(p2), 0.5), 1e-3)
		var t3 := t2 + maxf(pow(p2.distance_to(p3), 0.5), 1e-3)
		var steps: int = maxi(8, ceili(p1.distance_to(p2) / 0.5))
		for s in steps:
			var t := t1 + (t2 - t1) * s / steps
			var A1 := _L(p0, p1, t0, t1, t); var A2 := _L(p1, p2, t1, t2, t); var A3 := _L(p2, p3, t2, t3, t)
			var B1 := _L(A1, A2, t0, t2, t); var B2 := _L(A2, A3, t1, t3, t)
			raw.append(_L(B1, B2, t1, t2, t))
	# resample at even spacing
	var cum := PackedFloat32Array([0.0])
	for i in range(1, raw.size() + 1):
		cum.append(cum[i - 1] + raw[i - 1].distance_to(raw[i % raw.size()]))
	length = cum[raw.size()]
	N = int(round(length / 2.0)); ds = length / N
	x.resize(N); y.resize(N)
	var j := 0
	for i in N:
		var dd := i * ds
		while cum[j + 1] < dd: j += 1
		var a := raw[j]; var b := raw[(j + 1) % raw.size()]
		var f := (dd - cum[j]) / maxf(cum[j + 1] - cum[j], 1e-6)
		x[i] = a.x + (b.x - a.x) * f; y[i] = a.y + (b.y - a.y) * f
	tx.resize(N); ty.resize(N); nx.resize(N); ny.resize(N)
	var mn := Vector2(1e9, 1e9); var mx := Vector2(-1e9, -1e9)
	for i in N:
		var ia := (i - 1 + N) % N; var ib := (i + 1) % N
		var v := Vector2(x[ib] - x[ia], y[ib] - y[ia]).normalized()
		tx[i] = v.x; ty[i] = v.y; nx[i] = -v.y; ny[i] = v.x
		mn = mn.min(Vector2(x[i], y[i])); mx = mx.max(Vector2(x[i], y[i]))
	bounds = Rect2(mn, mx - mn)
	curv = curvature_of(x, y, 4)
	_racing_line()

static func _L(pa: Vector2, pb: Vector2, ta: float, tb: float, t: float) -> Vector2:
	return (tb - t) / (tb - ta) * pa + (t - ta) / (tb - ta) * pb

func curvature_of(xs: PackedFloat32Array, ys: PackedFloat32Array, w: int) -> PackedFloat32Array:
	var k := PackedFloat32Array(); k.resize(N)
	for i in N:
		var a := (i - w + N) % N; var b := (i + w) % N
		var ax := xs[a]; var ay := ys[a]; var bx := xs[i]; var by := ys[i]; var cx := xs[b]; var cy := ys[b]
		var cross := (bx - ax) * (cy - ay) - (by - ay) * (cx - ax)
		var d1 := Vector2(bx - ax, by - ay).length(); var d2 := Vector2(cx - bx, cy - by).length(); var d3 := Vector2(cx - ax, cy - ay).length()
		var den := d1 * d2 * d3
		k[i] = 2.0 * cross / den if den > 1e-9 else 0.0
	return k

# ---------- K1999 racing line (Coulom), as used by TORCS robots ----------
var _X := PackedFloat64Array(); var _Y := PackedFloat64Array(); var _lane := PackedFloat64Array(); var _lim := 0.0

func _rinv(p: int, px: float, py: float, n: int) -> float:
	var x1 := _X[n] - px; var y1 := _Y[n] - py; var x2 := _X[p] - px; var y2 := _Y[p] - py; var x3 := _X[n] - _X[p]; var y3 := _Y[n] - _Y[p]
	var nnn := sqrt((x1 * x1 + y1 * y1) * (x2 * x2 + y2 * y2) * (x3 * x3 + y3 * y3))
	return 2.0 * (x1 * y2 - x2 * y1) / nnn if nnn > 1e-12 else 0.0

func _adjust(p: int, i: int, n: int, target: float) -> void:
	var ax := x[i] - nx[i] * _lim; var ay := y[i] - ny[i] * _lim; var wx := nx[i] * 2.0 * _lim; var wy := ny[i] * 2.0 * _lim
	var dx := _X[n] - _X[p]; var dy := _Y[n] - _Y[p]; var den := wx * dy - wy * dx
	var t: float = ((_X[p] - ax) * dy - (_Y[p] - ay) * dx) / den if absf(den) > 1e-9 else _lane[i]
	var qx := ax + wx * t; var qy := ay + wy * t
	var dR := _rinv(p, qx + wx * 1e-4, qy + wy * 1e-4, n)
	if absf(dR) > 1e-9: t += 1e-4 / dR * target
	t = clampf(t, 0.0, 1.0); _lane[i] = t; _X[i] = ax + wx * t; _Y[i] = ay + wy * t

func _smooth(step: int) -> void:
	var prev := int(floor(float(N - step) / step)) * step; var pp := prev - step; var nxt := step; var nn := nxt + step
	var i := 0
	while i <= N - step:
		var r0 := _rinv(pp, _X[prev], _Y[prev], i); var r1 := _rinv(i, _X[nxt], _Y[nxt], nn)
		var lp := Vector2(_X[i] - _X[prev], _Y[i] - _Y[prev]).length(); var ln := Vector2(_X[i] - _X[nxt], _Y[i] - _Y[nxt]).length()
		_adjust(prev, i, nxt, (ln * r0 + lp * r1) / maxf(ln + lp, 1e-6))
		pp = prev; prev = i; nxt = nn; nn = nxt + step
		if nn > N - step: nn = 0
		i += step

func _step_interp(i0: int, i1: int, step: int) -> void:
	var nxt := (i1 + step) % N
	if nxt > N - step: nxt = 0
	var prev := int(floor(float((N + i0 - step) % N) / step)) * step
	if prev > N - step: prev -= step
	var r0 := _rinv(prev, _X[i0], _Y[i0], i1 % N); var r1 := _rinv(i0, _X[i1 % N], _Y[i1 % N], nxt)
	var k := i1 - 1
	while k > i0:
		var f := float(k - i0) / (i1 - i0)
		_adjust(i0, k, i1 % N, f * r1 + (1.0 - f) * r0)
		k -= 1

func _racing_line() -> void:
	_lim = D.HW - 1.15
	_X.resize(N); _Y.resize(N); _lane.resize(N)
	for i in N: _X[i] = x[i]; _Y[i] = y[i]; _lane[i] = 0.5
	var step := 128
	while true:
		step >>= 1
		if step <= 0: break
		if step * 4 > N: continue
		for it in int(round(100.0 * sqrt(step))): _smooth(step)
		var i := 0
		while i + step < N:
			_step_interp(i, i + step, step); i += step
		_step_interp(i, N, step)
	line.resize(N); lx.resize(N); ly.resize(N)
	for i in N:
		line[i] = -_lim + _lane[i] * 2.0 * _lim; lx[i] = _X[i]; ly[i] = _Y[i]
	lineK = curvature_of(lx, ly, 4)
	var k5 := curvature_of(lx, ly, 5)
	lineR.resize(N); lhd.resize(N)
	for i in N:
		lineR[i] = 1.0 / maxf(absf(k5[i]), 1e-4)
		var a := (i - 1 + N) % N; var b := (i + 1) % N
		lhd[i] = atan2(ly[b] - ly[a], lx[b] - lx[a])
	_X = PackedFloat64Array(); _Y = PackedFloat64Array(); _lane = PackedFloat64Array()

## nearest centre-line sample, searching around a hint index
func nearest_idx(px: float, py: float, hint: int, rng: int) -> int:
	var best := hint; var bd := INF
	if hint < 0:
		rng = N; hint = 0
	for k in range(-rng, rng + 1):
		var i := ((hint + k) % N + N) % N
		var d := (x[i] - px) * (x[i] - px) + (y[i] - py) * (y[i] - py)
		if d < bd:
			bd = d; best = i
	return best

func lateral_at(i: int, px: float, py: float) -> float:
	return (px - x[i]) * nx[i] + (py - y[i]) * ny[i]

func P(i: int, o: float) -> Vector2:
	i = (i % N + N) % N
	return Vector2(x[i] + nx[i] * o, y[i] + ny[i] * o)

func yaw(i: int) -> float:
	return -atan2(ty[i], tx[i])
