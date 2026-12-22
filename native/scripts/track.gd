class_name Track
extends RefCounted
## Track geometry: centripetal Catmull-Rom loop resampled every 2 m, tangents, normals, curvature and the
## racing line (K1999 curvature relaxation across the usable width).

var def: Dictionary
var kind := "road"      # road circuit, rally stage or oval (D.TRACKS "kind")
var hw := 7.5           # half the road's width here (m): narrow rally lanes, wide ovals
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
# run-off: per sample, distance from the centre line to the barrier on the + side (wp) and - side (wn), and where a
# gravel trap starts on that side (0 = grass only)
var wp := PackedFloat32Array(); var wn := PackedFloat32Array()
var bank := PackedFloat32Array()   # oval banking angle (radians) per sample, 0 elsewhere
var turn_sg := 1.0                 # which way the circuit turns overall (+1: left-handers, k > 0)
var gp := PackedFloat32Array(); var gn := PackedFloat32Array()
var _hash := {}
const CELL := 24.0

func _init(d: Dictionary) -> void:
	def = d
	kind = d.get("kind", "road"); hw = float(d.get("hw", hw)); ogrip = float(d.get("ogrip", 1.0)); oprog = float(d.get("oprog", 0.45))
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
	_runoff()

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
	_lim = hw - 1.15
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

## smooth curves for the visuals: Catmull-Rom between samples (u is a fractional sample index)
static func cr2(a: Vector2, b: Vector2, c: Vector2, d: Vector2, t: float) -> Vector2:
	var t2 := t * t; var t3 := t2 * t
	return 0.5 * ((2.0 * b) + (c - a) * t + (2.0 * a - 5.0 * b + 4.0 * c - d) * t2 + (3.0 * b - a - 3.0 * c + d) * t3)
func Pc(u: float, o: float) -> Vector2:
	var i := int(floor(u)); var t := u - i
	return cr2(P(i - 1, o), P(i, o), P(i + 1, o), P(i + 2, o), t)
## how many pieces to cut the segment i..i+1 into so a bend reads as a curve (about one per 2.5 degrees)
func subdiv(i: int) -> int:
	var j := (i + 1) % N
	var a := absf(wrapf(atan2(ty[j], tx[j]) - atan2(ty[i], tx[i]), -PI, PI))
	return clampi(int(ceil(a / 0.045)), 1, 8)

## Rally pace notes, the co-driver's calls: one per corner, in order round the stage.
## [entry index, dir (+1 right on screen, -1 left), grade (6 fast .. 1 slow, 0 hairpin), "long"/"tightens"/"opens"/""]
var notes: Array = []
func pace_notes() -> Array:
	if not notes.is_empty(): return notes
	var K := curvature_of(x, y, 6)
	var on := PackedByteArray(); on.resize(N)
	for i in N: on[i] = 1 if absf(K[i]) > 1.0 / 170.0 else 0
	# start the scan on a straight so no corner is split across the start/finish
	var s0 := 0
	for i in N:
		if on[i] == 0: s0 = i; break
	var i := 0
	var segs := []
	while i < N:
		var j := (s0 + i) % N
		if on[j] == 1:
			var a := i; var sg := signf(K[j])
			while i < N and on[(s0 + i) % N] == 1 and signf(K[(s0 + i) % N]) == sg: i += 1
			segs.append([a, i, sg])
		else: i += 1
	# merge a corner that eases for a moment and carries on the same way
	var merged := []
	for sgm in segs:
		if merged.size() and merged[-1][2] == sgm[2] and (sgm[0] - merged[-1][1]) * ds < 14.0: merged[-1][1] = sgm[1]
		else: merged.append(sgm)
	for m in merged:
		var a: int = m[0]; var b: int = m[1]; var len_m := (b - a) * ds
		if len_m < 8.0: continue
		var kmax := 0.0; var at := a; var turn := 0.0
		for q in range(a, b):
			var kk := absf(K[(s0 + q) % N]); turn += kk * ds
			if kk > kmax: kmax = kk; at = q
		if turn < deg_to_rad(16): continue
		var R := 1.0 / maxf(kmax, 1e-5)
		var g := 6
		for lim in [[14.0, 0], [20.0, 1], [32.0, 2], [50.0, 3], [75.0, 4], [110.0, 5]]:
			if R < lim[0]: g = lim[1]; break
		if g <= 2 and turn > deg_to_rad(120): g = 0
		var mod := ""
		if len_m > 70.0 and g > 0: mod = "long"
		elif float(at - a) / maxf(1.0, b - a) > 0.66 and len_m > 25.0: mod = "tightens"
		elif float(at - a) / maxf(1.0, b - a) < 0.25 and len_m > 25.0: mod = "opens"
		# screen left/right: the world's y axis points down the screen, so k < 0 is a left-hander on screen
		notes.append([(s0 + a) % N, int(m[2]), g, mod])
	notes.sort_custom(func(p, q): return p[0] < q[0])
	return notes

## Oval lanes: lateral offsets of the racing lanes across the banking (3 on the short track, 4 on the big ones),
## 4 m apart - room for two cars side by side with a door's width between them
var _lanes := PackedFloat32Array()
func lanes() -> PackedFloat32Array:
	if _lanes.is_empty():
		var n := 4 if hw >= 10.0 else 3
		var gap := minf(4.6, (2.0 * hw - 3.4) / (n - 1))
		for k in n: _lanes.append((k - (n - 1) / 2.0) * gap)
	return _lanes
func lane_near(lat: float) -> int:
	var L := lanes(); var best := 0
	for k in L.size():
		if absf(L[k] - lat) < absf(L[best] - lat): best = k
	return best

## ---------- oval banking, in 3D ----------
## The turns are tilted up the outside: the racing surface pivots on its inside edge (the flat apron stays at
## ground level) and climbs at the banking angle to the outside wall; behind the wall a grassy embankment carries
## that height and slopes back down to the ground. Everything here is visual (the racing itself stays on the flat
## map); cars, walls, marks and particles all sit on this surface.
const EMB_TOP := 4.5     # flat top of the embankment behind the outside wall (m)
const EMB_SLOPE := 1.3   # its back slope: metres out per metre down
func banked() -> bool: return kind == "oval" and float(def.get("bank", 0.0)) > 0.0

## outer-positive lateral coordinate: -hw at the inside edge, +hw at the outside edge
func out_lat(lat: float) -> float: return -turn_sg * lat

## height of the racing surface's outside edge at sample position fi (fractional index)
func edge_h(fi: float) -> float:
	var i0 := int(floorf(fi)) % N; var t := fi - floorf(fi)
	return 2.0 * hw * tan(lerpf(bank[i0], bank[(i0 + 1) % N], t))

## height of the oval's surface at fractional index fi, lateral offset lat
func surf_h(fi: float, lat: float) -> float:
	if not banked(): return 0.0
	var o := out_lat(lat)
	if o <= -hw: return 0.0
	var i0 := int(floorf(fi)) % N; var t := fi - floorf(fi)
	var tb := tan(lerpf(bank[i0], bank[(i0 + 1) % N], t))
	if o <= hw: return (o + hw) * tb
	var H := 2.0 * hw * tb
	var wo := lerpf(wall(i0, -turn_sg), wall((i0 + 1) % N, -turn_sg), t)
	var top := wo + 0.75 + EMB_TOP
	if o <= top: return H
	return maxf(0.0, H - (o - top) / EMB_SLOPE)

## the surface's up vector at a point on the racing surface (tilted toward the inside on the banking)
func surf_up(fi: float, lat: float) -> Vector3:
	if not banked(): return Vector3.UP
	var o := out_lat(lat)
	if o <= -hw or o >= hw: return Vector3.UP
	var i0 := int(floorf(fi)) % N; var i1 := (i0 + 1) % N; var t := fi - floorf(fi)
	var tb := tan(lerpf(bank[i0], bank[i1], t))
	# the surface rises toward the outside (-turn_sg * n), so its normal leans toward the inside
	# (the lean's direction turns smoothly with the track between samples - held per sample, every banked corner
	# was shaded in steps)
	var n := Vector2(lerpf(nx[i0], nx[i1], t), lerpf(ny[i0], ny[i1], t)).normalized()
	return (Vector3.UP + Vector3(n.x, 0, n.y) * turn_sg * tb).normalized()

## fast lookup for anything that only has a world position (skid marks, sparks, dust): a 2 m height grid
var hg := PackedFloat32Array(); var hg_x0 := 0.0; var hg_y0 := 0.0; var hg_w := 0; var hg_h := 0
const HGS := 2.0
func _build_hgrid() -> void:
	if not banked(): return
	var mnx := 1e9; var mny := 1e9; var mxx := -1e9; var mxy := -1e9
	for i in N:
		mnx = minf(mnx, x[i]); mxx = maxf(mxx, x[i]); mny = minf(mny, y[i]); mxy = maxf(mxy, y[i])
	var pad := 80.0
	hg_x0 = mnx - pad; hg_y0 = mny - pad
	hg_w = int(ceil((mxx - mnx + 2 * pad) / HGS)) + 1; hg_h = int(ceil((mxy - mny + 2 * pad) / HGS)) + 1
	hg.resize(hg_w * hg_h); hg.fill(0.0)
	for i in N:
		var H := edge_h(i)
		if H < 0.05: continue
		var o0 := -hw; var o1 := wall(i, -turn_sg) + 0.75 + EMB_TOP + H * EMB_SLOPE
		var o := o0
		while o <= o1:
			var lat := -turn_sg * o
			var px := x[i] + nx[i] * lat; var py := y[i] + ny[i] * lat
			var cx := int(round((px - hg_x0) / HGS)); var cy := int(round((py - hg_y0) / HGS))
			if cx >= 0 and cy >= 0 and cx < hg_w and cy < hg_h:
				var k := cy * hg_w + cx
				hg[k] = maxf(hg[k], surf_h(i, lat))
			o += 0.8
func h_at(px: float, py: float) -> float:
	if hg.is_empty(): return 0.0
	var fx := (px - hg_x0) / HGS; var fy := (py - hg_y0) / HGS
	var ix := int(floorf(fx)); var iy := int(floorf(fy))
	if ix < 0 or iy < 0 or ix >= hg_w - 1 or iy >= hg_h - 1: return 0.0
	var tx2 := fx - ix; var ty2 := fy - iy
	var a := lerpf(hg[iy * hg_w + ix], hg[iy * hg_w + ix + 1], tx2); var b := lerpf(hg[(iy + 1) * hg_w + ix], hg[(iy + 1) * hg_w + ix + 1], tx2)
	return lerpf(a, b, ty2)

## cornering grip multiplier from the banking (1 on flat ground)
## curvature averaged over ~30 m (the sampled centre line is a little noisy): what the oval's corner speeds,
## the rivals' and the player's corner assist alike, are worked out from
var _curv_s := PackedFloat32Array()
func curv_s(i: int) -> float:
	if _curv_s.size() != N:
		_curv_s.resize(N)
		for j in N:
			var acc := 0.0
			for d in range(-7, 8): acc += curv[(j + d + N) % N]
			_curv_s[j] = acc / 15.0
	return _curv_s[i]

func gk(i: int) -> float:
	return 1.0 + 1.15 * bank[i] if kind == "oval" else 1.0

## the banking gets steeper toward the top of the track (progressive banking), so the high groove carries more
## speed through the turns than the bottom one: the long way round is no longer simply the slow way round, and a
## line up high can come past a car hugging the inside
var oprog := 0.45   # how much steeper the banking gets toward the top (def "oprog"): on the short track the high groove is the quick one
var ogrip := 1.0   # per-oval grip trim (def "ogrip"): the superspeedway is made so that it isn't flat out everywhere
func gk_at(i: int, lat: float) -> float:
	if kind != "oval": return 1.0
	return (1.0 + 1.15 * bank[i] * (1.0 + oprog * clampf(out_lat(lat) / hw, -1.0, 1.0))) * ogrip

## the loose surface of a rally stage: grip (with the right tyres) and how loose it is
const SURF := { "gravel": [0.8, 0.6], "dirt": [0.76, 0.65], "snow": [0.62, 0.85] }
func surf_grip() -> float: return SURF.get(def.get("surface", ""), [1.0, 0.0])[0]
func surf_loose() -> float: return SURF.get(def.get("surface", ""), [1.0, 0.0])[1]

func yaw(i: int) -> float:
	return -atan2(ty[i], tx[i])

# ---------- run-off areas ----------
func wall(i: int, sg: float) -> float:
	return wp[i] if sg > 0 else wn[i]

## outer edge of the gravel band (beyond it is grass again up to the barrier)
func gravel_to(i: int, sg: float) -> float:
	return minf(wall(i, sg) - 1.2, gravel_from(i, sg) + 7.5)

func gravel_from(i: int, sg: float) -> float:
	return gp[i] if sg > 0 else gn[i]

func _hkey(px: float, py: float) -> Vector2i:
	return Vector2i(floori(px / CELL), floori(py / CELL))

## distance from (px,py) to the closest centre-line sample that is more than `skip` samples away from index i
## (i < 0: consider every sample)
func other_dist(px: float, py: float, i: int, skip: int) -> float:
	var c := _hkey(px, py); var best := INF
	for gx in range(c.x - 2, c.x + 3):
		for gy in range(c.y - 2, c.y + 3):
			var arr = _hash.get(Vector2i(gx, gy))
			if arr == null: continue
			for j: int in arr:
				if i >= 0:
					var di: int = absi(i - j); di = mini(di, N - di)
					if di <= skip: continue
				var d := (x[j] - px) * (x[j] - px) + (y[j] - py) * (y[j] - py)
				if d < best: best = d
	return sqrt(best)

## how much room there is at (px,py) outside every barrier (negative = inside the run-off / on track)
func clearance(px: float, py: float) -> float:
	var c := _hkey(px, py); var best := INF
	for gx in range(c.x - 3, c.x + 4):
		for gy in range(c.y - 3, c.y + 4):
			var arr = _hash.get(Vector2i(gx, gy))
			if arr == null: continue
			for j: int in arr:
				var d := sqrt((x[j] - px) * (x[j] - px) + (y[j] - py) * (y[j] - py)) - maxf(wp[j], wn[j])
				if d < best: best = d
	return best if best < INF else 1e6

func _runoff() -> void:
	for i in N:
		var k := _hkey(x[i], y[i])
		if not _hash.has(k): _hash[k] = []
		_hash[k].append(i)
	var HW := hw
	var ksum := 0.0
	for i in N: ksum += curv[i]
	turn_sg = 1.0 if ksum > 0 else -1.0
	wp.resize(N); wn.resize(N); gp.resize(N); gn.resize(N)
	var rawp := PackedFloat32Array(); var rawn := PackedFloat32Array(); rawp.resize(N); rawn.resize(N)
	var gvp := PackedFloat32Array(); var gvn := PackedFloat32Array(); gvp.resize(N); gvn.resize(N)
	for i in N:
		# strongest corner around here: from 30 m before to 60 m after (cars run wide on the exit)
		var kp := 0.0; var kn := 0.0
		for o in range(-15, 31):
			var kk := curv[(i + o + N) % N]
			if kk > 0: kp = maxf(kp, kk)
			else: kn = maxf(kn, -kk)
		# outside of a left-hander (k > 0) is the - side
		var out_n := 6.0 + clampf((kp - 0.004) * 900.0, 0.0, 18.0)
		var out_p := 6.0 + clampf((kn - 0.004) * 900.0, 0.0, 18.0)
		if kind == "rally":
			# a stage: earth or snow banks and the tree line a few metres off the road, a little more room where it bends
			out_n = 3.2 + clampf((kp - 0.006) * 420.0, 0.0, 5.5); out_p = 3.2 + clampf((kn - 0.006) * 420.0, 0.0, 5.5)
		elif kind == "oval":
			# the outside wall right at the edge of the racing surface, all the way round; inside, the flat apron
			# and the infield grass
			out_n = 1.2 if turn_sg > 0 else 17.0; out_p = 17.0 if turn_sg > 0 else 1.2
		rawn[i] = HW + out_n; rawp[i] = HW + out_p
		# gravel traps only on the outside of real corners (radius under ~90 m), like a real circuit
		gvn[i] = 1.0 if kp > 1.0 / 90.0 and kind == "road" else 0.0
		gvp[i] = 1.0 if kn > 1.0 / 90.0 and kind == "road" else 0.0
	# widen then smooth so the barrier line flows
	var smooth := func(a: PackedFloat32Array, r: int, use_max: bool) -> PackedFloat32Array:
		var o := PackedFloat32Array(); o.resize(N)
		for i in N:
			var acc := -INF if use_max else 0.0
			for d in range(-r, r + 1):
				var v := a[(i + d + N) % N]
				if use_max: acc = maxf(acc, v)
				else: acc += v
			o[i] = acc if use_max else acc / (2 * r + 1)
		return o
	if kind != "oval":
		rawp = smooth.call(smooth.call(rawp, 6, true), 8, false); rawn = smooth.call(smooth.call(rawn, 6, true), 8, false)
	gvp = smooth.call(gvp, 4, true); gvn = smooth.call(gvn, 4, true)
	# keep inside-of-corner barriers inside the corner radius, and every barrier clear of other parts of the track
	for i in N:
		for sg: float in [1.0, -1.0]:
			var d: float = rawp[i] if sg > 0 else rawn[i]
			var kin := curv[i] * sg   # > 0: this side is the inside of the bend
			if kin > 0: d = minf(d, maxf(HW + 2.5, 0.85 / kin))
			var tries := 0
			while d > HW + 2.5 and tries < 30:
				var px := x[i] + nx[i] * sg * d; var py := y[i] + ny[i] * sg * d
				var od := other_dist(px, py, i, int((d * 2.5 + 20) / ds))
				if od > HW + 4.0: break
				d -= 1.0; tries += 1
			if sg > 0: rawp[i] = d
			else: rawn[i] = d
	wp = smooth.call(rawp, 3, false); wn = smooth.call(rawn, 3, false)
	for i in N:
		# smoothing must never push a barrier back out past a clamp
		wp[i] = minf(wp[i], rawp[i] + 0.6); wn[i] = minf(wn[i], rawn[i] + 0.6)
	if not Q.flag("nowallclean"): _clean_walls()
	# oval banking: steepest in the middle of the turns, flat on the straights
	bank.resize(N)
	# from a well-smoothed curvature: the banking must flow, a sample's noise would ripple the whole wall
	var ks := PackedFloat32Array(); ks.resize(N)
	for i in N: ks[i] = absf(curv[i])
	for rep in 3:
		var o := PackedFloat32Array(); o.resize(N); var w := 10
		for i in N:
			var acc := 0.0
			for d in range(-w, w + 1): acc += ks[(i + d + N) % N]
			o[i] = acc / (2 * w + 1)
		ks = o
	var kmax := 0.0
	for i in N: kmax = maxf(kmax, ks[i])
	for i in N:
		var f := clampf(ks[i] / maxf(kmax, 1e-6), 0.0, 1.0)
		bank[i] = float(def.get("bank", 0.0)) * f * f * (3.0 - 2.0 * f) if kind == "oval" else 0.0
	_build_hgrid()
	for i in N:
		gp[i] = HW + 3.0 if (gvp[i] > 0.5 and wp[i] > HW + 7.0) else 0.0
		gn[i] = HW + 3.0 if (gvn[i] > 0.5 and wn[i] > HW + 7.0) else 0.0

## Barrier lines must be clean curves: no sudden spikes toward the track, no loops where a barrier on the
## inside of a tight bend folds over itself, and no barrier crossing another barrier where two parts of the
## circuit run close. Only ever pulls barriers in (toward the track), never out, so every clamp still holds.
## (The cars' walls are these same offsets, so what you see is exactly what you hit.)
const WALL_SLOPE := 0.3        # a barrier may move at most 0.3 m sideways per metre along the track
func _slope_limit(w: PackedFloat32Array) -> PackedFloat32Array:
	# first round every pinch: a barrier pulled in at one spot eases in along a parabola (no V-shaped points)
	var src := w.duplicate(); var win := int(40.0 / ds); var a := 0.012
	for i in N:
		var m := src[i]
		for d in range(-win, win + 1):
			var dm := d * ds
			m = minf(m, src[(i + d + N) % N] + a * dm * dm)
		w[i] = m
	var k := WALL_SLOPE * ds
	for rep in 2:   # twice round, so the limit also carries across the start/finish wrap
		for i in N: w[i] = minf(w[i], w[(i - 1 + N) % N] + k)
		for ii in N:
			var i := N - 1 - ii
			w[i] = minf(w[i], w[(i + 1) % N] + k)
	return w

static func _seg_hit(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> bool:
	var r := b - a; var s := d - c; var den := r.cross(s)
	if absf(den) < 1e-9: return false
	var t := (c - a).cross(s) / den; var u := (c - a).cross(r) / den
	return t > 0.0 and t < 1.0 and u > 0.0 and u < 1.0

func _clean_walls() -> void:
	for it in 60:
		wp = _slope_limit(wp); wn = _slope_limit(wn)
		if not _fix_crossings(): break
	# finally round everything off, so a barrier never has a corner, only curves (tight or wide);
	# re-check crossings after rounding, since rounding moves the line
	for it in 8:
		wp = _round_wall(wp, 1.0); wn = _round_wall(wn, -1.0)
		if not _fix_crossings(): break

## Pulls barrier samples in wherever a barrier crosses itself or another barrier; false if there were none.
func _fix_crossings() -> bool:
	var floor_w := hw + 2.5
	if true:
		var segs := []; var grid := {}
		for sgi in 2:
			var w: PackedFloat32Array = wp if sgi == 0 else wn; var sg := 1.0 if sgi == 0 else -1.0
			for i in N:
				var j := (i + 1) % N
				var a := Vector2(x[i] + nx[i] * sg * w[i], y[i] + ny[i] * sg * w[i]); var b := Vector2(x[j] + nx[j] * sg * w[j], y[j] + ny[j] * sg * w[j])
				var id := segs.size(); segs.append([a, b, sgi, i])
				var c0 := Vector2i(floori(minf(a.x, b.x) / 8.0), floori(minf(a.y, b.y) / 8.0)); var c1 := Vector2i(floori(maxf(a.x, b.x) / 8.0), floori(maxf(a.y, b.y) / 8.0))
				for gx in range(c0.x, c1.x + 1):
					for gy in range(c0.y, c1.y + 1):
						var key := Vector2i(gx, gy)
						if not grid.has(key): grid[key] = []
						grid[key].append(id)
		var pull := {}   # Vector2i(side, sample) -> true
		for key in grid:
			var ids: Array = grid[key]
			for p in ids.size():
				for q in range(p + 1, ids.size()):
					var A: Array = segs[ids[p]]; var B: Array = segs[ids[q]]
					if A[2] == B[2]:
						var di: int = absi(int(A[3]) - int(B[3])); di = mini(di, N - di)
						if di <= 1: continue
					if _seg_hit(A[0], A[1], B[0], B[1]):
						for S in [A, B]:
							for o in range(-2, 4): pull[Vector2i(S[2], (int(S[3]) + o + N) % N)] = true
		if pull.is_empty(): return false
		for key: Vector2i in pull:
			if key.x == 0: wp[key.y] = maxf(floor_w, wp[key.y] - 0.75)
			else: wn[key.y] = maxf(floor_w, wn[key.y] - 0.75)
	return true

## A barrier's offset curve, made smooth without ever moving it outward: take the lowest offset within
## ROUND_R either way, then blend it twice with a soft bell of radius ROUND_R/2. Each result sample is an
## average of values that are all <= the original there, so the barrier only moves in (every clamp holds),
## and the blend leaves no corners. On the inside of a bend the barrier is also kept at least
## WALL_MIN_R from the bend's centre, so its own curve is never a pinpoint turn.
const ROUND_R := 16.0
const WALL_MIN_R := 7.0
var _curv1 := PackedFloat32Array()
func _round_wall(w: PackedFloat32Array, sg: float) -> PackedFloat32Array:
	var floor_w := hw + 2.5
	if _curv1.size() != N: _curv1 = curvature_of(x, y, 1)
	var kw := int(round(14.0 / ds))
	for i in N:
		# tightest bend within 14 m either way, measured both finely and over 16 m
		var kin := 0.0
		for d in range(-kw, kw + 1):
			var j := (i + d + N) % N
			kin = maxf(kin, maxf(curv[j] * sg, _curv1[j] * sg))
		if kin > 0.0: w[i] = maxf(minf(w[i], 1.0 / kin - WALL_MIN_R), minf(w[i], floor_w))
	var r := int(round(ROUND_R / ds)); var h := maxi(1, r / 2)
	var m := PackedFloat32Array(); m.resize(N)
	for i in N:
		var v := w[i]
		for d in range(-r, r + 1): v = minf(v, w[(i + d + N) % N])
		m[i] = v
	var ker := PackedFloat32Array(); var ks := 0.0
	for d in range(-h, h + 1):
		var c := 0.5 + 0.5 * cos(PI * float(d) / float(h + 1)); ker.append(c); ks += c
	for rep in 2:
		var o := PackedFloat32Array(); o.resize(N)
		for i in N:
			var acc := 0.0
			for d in range(-h, h + 1): acc += ker[d + h] * m[(i + d + N) % N]
			o[i] = acc / ks
		m = o
	for i in N: m[i] = minf(m[i], w[i])   # float safety only: m <= w already
	return m
