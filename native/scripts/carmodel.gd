class_name CarModel
extends RefCounted
## Procedural late-80s box-flared touring saloon (original design), built once per car model and shared by every
## car of that model. Paint hue, damage and glass cracks live in the material, so geometry is never duplicated.

static var _cache := {}

const TRIM := Color(0.094, 0.098, 0.11)
const CHROME := Color(0.78, 0.8, 0.82)
const GLASS := Color(0.106, 0.149, 0.192)
const RUBBER := Color(0.15, 0.15, 0.17)   # soft charcoal: dark enough for rubber, light enough that its curves show
const WHITE := Color(1, 1, 1)

static func c(hex: String) -> Color:
	return Color.html(hex).srgb_to_linear()

static func lerp_pts(pts: Array, x: float) -> float:
	if x <= pts[0][0]: return pts[0][1]
	for i in range(1, pts.size()):
		if x <= pts[i][0]:
			var x0: float = pts[i - 1][0]; var y0: float = pts[i - 1][1]; var x1: float = pts[i][0]; var y1: float = pts[i][1]
			return y0 + (y1 - y0) * (x - x0) / (x1 - x0)
	return pts[pts.size() - 1][1]

## Returns a dictionary of shared meshes + part home positions for one car spec.
static func get_model(spec: Dictionary) -> Dictionary:
	if _cache.has(spec.id): return _cache[spec.id]
	var m := _build(spec)
	_cache[spec.id] = m
	return m

const SHR := 0.19

static func _build(sp: Dictionary) -> Dictionary:
	var L2: float = sp.len / 2.0; var W2: float = sp.wid / 2.0; var a: float = sp.wb * 0.53; var b: float = sp.wb * 0.47; var r := 0.34; var tW := W2 + 0.012
	var out := { "parts": {}, "home": {}, "lamps": {}, "wheel": null, "brake": null, "decal": null, "banner": null, "L2": L2, "W2": W2, "a": a, "b": b, "r": r }
	var rA := r + 0.055; var axles := [a, -b]; var FL := 0.055
	var xws := a - 0.6; var xA := xws - 0.58; var xC := -b + 0.5; var xrw := -b - 0.05; var xB := (xA + xC) / 2.0 + 0.21   # four doors: the B-pillar sits near mid-wheelbase
	var yRoof := 1.34
	var topLine := [[-L2, 0.785], [-L2 + 0.06, 0.815], [-L2 + 0.3, 0.86], [xrw, 0.895], [xws, 0.9], [L2 - 0.08, 0.8], [L2, 0.765]]
	var yt := func(x: float) -> float: return lerp_pts(topLine, x)
	var ys := func(x: float) -> float: return minf(0.725 + 0.025 * (0.5 - x / (2.0 * L2)), yt.call(x) - 0.035)
	var crown := func(x: float) -> float: return 0.022 if (x > xws or x < xrw) else 0.0
	var archY := func(x: float) -> float:
		var y := 0.27
		for ac: float in axles:
			var d: float = absf(x - ac)
			if d < rA: y = maxf(y, r + sqrt(rA * rA - d * d))
		return minf(y, ys.call(x) - 0.03)
	var inArch := func(x: float) -> bool:
		for ac: float in axles:
			if absf(x - ac) < rA: return true
		return false
	var flare := func(x: float) -> float:
		var f := 0.0
		for ac: float in axles:
			var d: float = absf(x - ac); var z := rA + 0.2
			var t := 1.0 if d < z - 0.16 else ((z - d) / 0.16 if d < z else 0.0)
			f = maxf(f, t * t * (3.0 - 2.0 * t))
		return f * FL
	var wOf := func(x: float) -> float:
		# soft look: the corners roll round in plan (nose and tail tuck in over a longer, gentler curve)
		var e := 0.0; var k := 0.13
		if x > L2 - 0.42: e = (x - (L2 - 0.42)) / 0.42
		elif x < -L2 + 0.5: e = (-L2 + 0.5 - x) / 0.5; k = 0.16   # the tail tucks in a little more than the nose
		return W2 - k * e * e
	var yb := func(x: float) -> float: return maxf(0.3 if absf(x) > L2 - 0.22 else 0.27, archY.call(x))
	var lean := func(x: float, y: float) -> float:
		if x > L2 - 0.12: return x + (y - 0.5) * 0.12 * (x - (L2 - 0.12)) / 0.12
		# the tail panel stands upright (no lean)
		return x
	# soft look: the radius of the big rounded shoulder (flank -> top), and the height of the body's top at a
	# distance d in from the side, for panels that lie on it (bonnet)
	var shoulderY := func(x: float, d: float) -> float:
		var yS2: float = ys.call(x); var yT2: float = yt.call(x)
		if d >= SHR: return yT2
		var t := acos(clampf(1.0 - maxf(d, 0.0) / SHR, -1.0, 1.0)) / (PI / 2.0)
		return yS2 + (yT2 - yS2) * sin(t * PI / 2.0)
	var bay0 := xws + 0.08; var bay1 := L2 - 0.17; var yBay := 0.42
	var B := Geo.Builder.new()
	var paint := WHITE

	# ---- body shell
	var rings := []; var solid := []
	var x := -L2
	while x <= L2 + 1e-6:
		var w: float = wOf.call(x); var wL: float = w + flare.call(x); var yB: float = yb.call(x); var yS: float = ys.call(x); var yT: float = yt.call(x)
		var cr: float = crown.call(x); var arch: bool = inArch.call(x); var bay := x > bay0 and x < bay1
		var yIn: float = yB if arch else 0.24; var lo := yB + 0.02; var hi := yS - 0.012
		var ind := 0.006 if lo < 0.46 else 0.0
		# soft look: the sill rolls under and the shoulder is one big round curve from the flank up onto the top
		var sh := []
		for t: float in [0.3, 0.58, 0.82]:
			sh.append([w + 0.002 - SHR * (1.0 - cos(t * PI / 2.0)), yS + (yT - yS) * sin(t * PI / 2.0)])
		var half := [[w - 0.26, 0.24], [w - 0.25, yIn], [wL - 0.035, yB], [wL - 0.009, yB + 0.012], [wL, lo], [wL + 0.008, clampf(0.47, lo, hi)], [wL + 0.008 - ind, clampf(0.5, lo, hi)], [wL + 0.008, clampf(0.53, lo, hi)], [wL + 0.004, hi],
			[w + 0.002, yS], sh[0], sh[1], sh[2], [w - SHR, yT], [w - SHR - 0.012, yBay + 0.03] if bay else [w * 0.55, yT + cr * 0.8]]
		var ring := [Vector3(x, 0.24, 0)]
		for h in half: ring.append(Vector3(x, h[1], h[0]))
		ring.append(Vector3(x, yBay if bay else yT + cr, 0))
		for k in range(half.size() - 1, -1, -1): ring.append(Vector3(x, half[k][1], -half[k][0]))
		var rr := []
		for p in ring: rr.append(Vector3(lean.call(p.x, p.y), p.y, p.z))
		rings.append(rr)
		if not bay: solid.append(rr)
		x += 0.062
	B.add(Geo.loft(Geo.densify(rings, 0.16, func(k, K): return k == 0 or k == K - 1 or k == 1 or k == K - 2, solid)), paint, "p")
	# ---- glasshouse
	var yTopG := func(x: float) -> float:
		if x > xA: return yt.call(xws) + (yRoof - 0.01 - yt.call(xws)) * (xws - x) / (xws - xA)
		if x < xC: return yt.call(xrw) + (yRoof - 0.01 - yt.call(xrw)) * (x - xrw) / (xC - xrw)
		return yRoof
	var gRings := []
	x = xrw - 0.02
	while x <= xws + 0.03:
		var w: float = wOf.call(x); var g0: float = yt.call(x) - 0.02; var gT: float = maxf(yTopG.call(x), g0 + 0.01); var w0 := w - 0.07; var wT := w - 0.16
		var half := [[w0, g0], [wT, gT - 0.06], [wT - 0.025, gT - 0.022], [wT - 0.075, gT + 0.002], [wT * 0.62, gT + 0.03], [wT * 0.3, gT + 0.042]]
		var ring := [Vector3(x, g0, 0)]
		for h in half: ring.append(Vector3(x, h[1], h[0]))
		ring.append(Vector3(x, gT + 0.05, 0))
		for k in range(half.size() - 1, -1, -1): ring.append(Vector3(x, half[k][1], -half[k][0]))
		gRings.append(ring)
		x += 0.08
	B.add(Geo.loft(Geo.densify(gRings, 0.3, func(k, K): return k == 0 or k == K - 1)), paint, "p")
	# ---- curved glass + black surrounds
	var glassPt := func(bx: float, by: float, tx: float, ty: float, hw0: float, hw1: float, outS: float, off: float, grow: float, u: float, v: float) -> Vector3:
		var dx := tx - bx; var dy := ty - by; var l := sqrt(dx * dx + dy * dy); var nxx := outS * dy / l; var nyy := -outS * dx / l; var ux := dx / l; var uy := dy / l
		var hw := hw0 + (hw1 - hw0) * v + grow; var bow := 0.018 * sin(PI * v); var crn := 0.036 * (1.0 - u * u)
		var cx := bx + dx * v + ux * grow * (2.0 * v - 1.0); var cy := by + dy * v + uy * grow * (2.0 * v - 1.0)
		return Vector3(cx + nxx * (off + bow), cy + nyy * (off + bow) + crn, u * hw)
	var curvedGlass := func(bx: float, by: float, tx: float, ty: float, hw0: float, hw1: float, outS: float, off: float, grow: float, v0 := 0.0, v1 := 1.0, uvs: Array = []) -> PackedVector3Array:
		var NU := 10; var NV := 5; var G := []
		for j in NV + 1:
			var v := v0 + (v1 - v0) * j / NV; var row := []
			for i in NU + 1: row.append(glassPt.call(bx, by, tx, ty, hw0, hw1, outS, off, grow, float(i) / NU * 2.0 - 1.0, v))
			G.append(row)
		var o := PackedVector3Array()
		for j in NV:
			for i in NU:
				for q in [[j, i], [j, i + 1], [j + 1, i + 1], [j, i], [j + 1, i + 1], [j + 1, i]]:
					o.append(G[q[0]][q[1]]); uvs.append(Vector2(1.0 - float(q[1]) / NU, 1.0 - float(q[0]) / NV))
		return o
	var ws0 := Vector2(xws - 0.03, yt.call(xws) + 0.03); var ws1 := Vector2(xA + 0.05, yRoof - 0.04)
	B.add(curvedGlass.call(ws0.x, ws0.y, ws1.x, ws1.y, W2 - 0.14, W2 - 0.23, 1.0, 0.008, 0.035), TRIM, "t")
	B.add(curvedGlass.call(ws0.x, ws0.y, ws1.x, ws1.y, W2 - 0.14, W2 - 0.23, 1.0, 0.016, 0.0), GLASS, "w")
	var rw0 := Vector2(xrw + 0.05, yt.call(xrw) + 0.03); var rw1 := Vector2(xC - 0.05, yRoof - 0.04)
	B.add(curvedGlass.call(rw0.x, rw0.y, rw1.x, rw1.y, W2 - 0.14, W2 - 0.23, -1.0, 0.008, 0.035), TRIM, "t")
	B.add(curvedGlass.call(rw0.x, rw0.y, rw1.x, rw1.y, W2 - 0.14, W2 - 0.23, -1.0, 0.016, 0.0), GLASS, "g")
	var yBelt: float = yt.call(xB)
	var zSide := func(y: float, extra: float) -> float: return (W2 - 0.07) + ((W2 - 0.16) - (W2 - 0.07)) * clampf((y - (yBelt - 0.02)) / (yRoof - 0.035 - (yBelt - 0.02)), 0, 1) + extra
	var sideWin := func(pts: Array, s: float, extra: float, grow: float) -> PackedVector3Array:
		var cx := 0.0; var cy := 0.0
		for p in pts: cx += p.x / pts.size(); cy += p.y / pts.size()
		var Pp := []
		for p in pts:
			var d := Vector2(p.x - cx, p.y - cy); var l: float = maxf(d.length(), 1e-6)
			Pp.append(Vector2(p.x + d.x / l * grow, p.y + d.y / l * grow))
		var at := func(u: float, v: float) -> Vector3:
			var bt: Vector2 = Pp[0].lerp(Pp[1], u); var tp: Vector2 = Pp[3].lerp(Pp[2], u); var q := bt.lerp(tp, v)
			return Vector3(q.x, q.y, s * zSide.call(q.y, extra))
		var o := PackedVector3Array(); var NU := 5; var NV := 3
		for j in NV:
			for i in NU:
				var a0: Vector3 = at.call(float(i) / NU, float(j) / NV); var a1: Vector3 = at.call(float(i + 1) / NU, float(j) / NV)
				var a2: Vector3 = at.call(float(i + 1) / NU, float(j + 1) / NV); var a3: Vector3 = at.call(float(i) / NU, float(j + 1) / NV)
				o.append_array([a0, a1, a2, a0, a2, a3])
		return o
	var wTop := yRoof - 0.075
	var door := [Vector2(xws - 0.07, yt.call(xws - 0.07) + 0.035), Vector2(xB + 0.03, yt.call(xB) + 0.035), Vector2(xB + 0.03, wTop), Vector2(xA - 0.05, wTop)]
	# the rear side glass runs back to a slim C-pillar whose rear edge follows the rear screen
	var quarter := [Vector2(xB - 0.1, yt.call(xB) + 0.035), Vector2(xC - 0.34, yt.call(xC - 0.34) + 0.035), Vector2(xC + 0.02, wTop), Vector2(xB - 0.1, wTop)]
	# a proper B-pillar: the door frame's rear upright and the pillar behind it, satin black like the frames
	var bpil := [Vector2(xB + 0.03, yt.call(xB) + 0.035), Vector2(xB - 0.1, yt.call(xB) + 0.035), Vector2(xB - 0.1, wTop), Vector2(xB + 0.03, wTop)]
	for s: float in [-1.0, 1.0]:
		B.add(sideWin.call(bpil, s, 0.008, 0.035), TRIM, "t")
		# the rear door's fixed quarter light: a slim upright frame cutting off the back corner of the rear door glass
		var xq: float = -b + rA + 0.17;   # in line with the rear door's rear edge
		var yq0: float = yt.call(xq) + 0.035
		var yq1: float = lerpf(yt.call(xC - 0.34) + 0.035, wTop, clampf((xq - (xC - 0.34)) / 0.36, 0, 1))
		B.add(sideWin.call([Vector2(xq + 0.013, yq0), Vector2(xq - 0.013, yq0), Vector2(xq - 0.013, yq1), Vector2(xq + 0.013, yq1)], s, 0.016, 0.0), TRIM, "t")
		for wn in [door, quarter]:
			B.add(sideWin.call(wn, s, 0.006, 0.035), TRIM, "t"); B.add(sideWin.call(wn, s, 0.012, 0.0), GLASS, "g")
	# ---- side skirts
	var so := W2 + FL + 0.004; var yKit := 0.456; var ySk := 0.33   # the sills stop below the doors
	var k0 := -b + rA - 0.02; var k1 := a - rA + 0.02; var si := W2 - 0.04
	for s: float in [-1.0, 1.0]:
		var rr := []; x = k0
		while x <= k1 + 1e-6:
			# out to the flare at the arches, nearly flush with the doors in between
			var t: float = clampf(minf(x - k0, k1 - x) / 0.35, 0.0, 1.0); var sm := t * t * (3.0 - 2.0 * t)
			var o: float = lerpf(so, W2 + 0.022, sm)
			var sec := [[si, 0.19], [o - 0.03, 0.19], [o - 0.006, 0.215], [o, 0.25], [o - 0.002, 0.29], [lerpf(o, W2, 0.6), 0.315], [W2 - 0.002, ySk]]
			var r2 := []
			for q in sec: r2.append(Vector3(x, q[1], s * q[0]))
			if s < 0: r2.reverse()
			rr.append(r2); x += (k1 - k0) / 14.0
		B.add(Geo.loft(rr), paint, "p")
	# ---- wheel arches: black liners and rolled lips
	for ac: float in axles:
		for s: float in [-1.0, 1.0]:
			var lg := Geo.xform(Geo.cylinder(rA - 0.006, rA - 0.006, 0.26, 12, true, -PI / 2, PI), Geo.M(0, 0, 0, -PI / 2))
			B.add(lg, RUBBER, "r", Geo.M(ac, r, s * (W2 - 0.1)))
			B.add(Geo.torus(rA + 0.006, 0.014, 4, 16, PI), paint, "p", Geo.M(ac, r, s * (W2 + flare.call(ac) - 0.006)))
	# ---- front lamp panel + grille
	var tilt := -atan(0.12)
	var nose := func(y: float) -> float: return L2 + (y - 0.5) * 0.12
	B.box(0.02, 0.2, (wOf.call(L2) - 0.02) * 2.0, nose.call(0.6) + 0.012, 0.6, 0, TRIM, "t", 0, 0, tilt)
	for k in 4: B.box(0.02, 0.018, W2 * 0.46, nose.call(0.545 + k * 0.035) + 0.026, 0.545 + k * 0.035, 0, CHROME, "c", 0, 0, tilt)
	# ---- rear panel + boot shut line
	B.box(0.02, 0.12, W2 * 0.62, -L2 - 0.004, 0.66, 0, TRIM, "t")
	B.box(0.03, 0.007, (wOf.call(-L2 + 0.4) - 0.085) * 2.0, xrw - 0.06, yt.call(xrw - 0.06) + 0.006, 0, c("26282c"), "t")
	# ---- sides: shut lines, handles, repeaters, fuel cap, wipers, antenna, roof scoop
	# panel gaps, drawn on the skin: the side's z at a height follows the section (flat side, then the shoulder)
	var sideZ := func(px: float, py: float) -> float:
		var w: float = wOf.call(px); var wL: float = w + flare.call(px); var yS: float = ys.call(px); var yT: float = yt.call(px)
		if py <= yS - 0.012: return wL
		if py <= yS: return lerpf(wL, w + 0.003, (py - (yS - 0.012)) / 0.012)
		return lerpf(w - 0.006, w - 0.022, clampf((py - yS - 0.006) / maxf(yT - 0.04 - yS - 0.006, 0.01), 0, 1))
	var gap := func(pts: Array, sd: float, col: Color, wd := 0.011) -> void:
		for i in pts.size() - 1:
			var p0: Vector2 = pts[i]; var p1: Vector2 = pts[i + 1]; var m := (p0 + p1) / 2.0; var d := p1 - p0
			B.box(d.length() + wd * 0.6, wd, 0.006, m.x, m.y, sd * (sideZ.call(m.x, m.y) + 0.0015), col, "t", 0, 0, atan2(d.y, d.x))
	var GAP := c("26282c")
	var xFd := xws + 0.04; var xBd := xB - 0.035; var xR := -b + rA + 0.17; var xRw: float = xR   # the rear door ends in a straight upright cut just ahead of the rear arch flare
	for s: float in [-1.0, 1.0]:
		# front wing / front door, front door / rear door, rear door / rear wing
		gap.call([Vector2(xFd, ySk), Vector2(xFd, yt.call(xFd) - 0.012)], s, GAP)
		gap.call([Vector2(xBd, ySk), Vector2(xBd, yt.call(xBd) + 0.02)], s, GAP)
		gap.call([Vector2(xR, ySk), Vector2(xR, yt.call(xR) + 0.02)], s, GAP)
		# door handles, by each door's rear edge, and the side repeater on the front wing
		B.box(0.12, 0.024, 0.02, xBd + 0.11, 0.79, s * (sideZ.call(xBd + 0.11, 0.79) - 0.006), CHROME, "c")
		B.box(0.12, 0.024, 0.02, xR + 0.11, 0.79, s * (sideZ.call(xR + 0.11, 0.79) - 0.006), CHROME, "c")
		B.box(0.06, 0.025, 0.01, a - rA - 0.08, 0.64, s * (sideZ.call(a - rA - 0.08, 0.64) + 0.002), c("ff8a1e"), "t")
	# door skins: each door is its own panel standing a few mm proud of the body, its edges rolled down into the
	# shut lines (like the bumpers), so every gap is a real groove that catches light and ink
	var stepY := func(px: float) -> float:
		# bottom of the rear door: the sill in front of the arch, then the shut line stepping back over the wheel
		var pts := [Vector2(xR, 0.64), Vector2(xR - 0.06, 0.7), Vector2(xRw + 0.05, 0.745), Vector2(xRw, 0.8)]
		if px >= xR: return ySk + 0.004
		for i in pts.size() - 1:
			var p0: Vector2 = pts[i]; var p1: Vector2 = pts[i + 1]
			if px <= p0.x and px >= p1.x: return lerpf(p0.y, p1.y, (p0.x - px) / maxf(p0.x - p1.x, 1e-4)) + 0.004
		return 0.8
	var skin := func(x0: float, x1: float, stepped: bool, sd: float) -> void:
		# a grid over the door's bounding box; each point is lifted by how far inside the door outline it is, so the
		# panel rises out of the body with rolled edges and the shut line is a real groove (like the bumpers)
		var RAISE := 0.011; var ED := 0.004; var NY := 9   # a crisp step, like the bonnet's edge
		var yTop: float = yt.call((x0 + x1) / 2.0) - 0.006
		var inside := func(px: float, py: float) -> float:
			var d: float = minf(minf(x0 - px, px - x1), minf(py - ySk - 0.004, yt.call(px) - 0.006 - py))
			if stepped:
				if px < xR: d = minf(d, py - stepY.call(px))
				elif py < 0.644: d = minf(d, px - xR)
			return d
		var xs := []
		var xx := x0
		while xx > x1: xs.append(xx); xx -= 0.07
		xs.append(x1); xs.append_array([x0 - ED, x1 + ED])
		xs.sort(); xs.reverse()
		if stepped: xs.append_array([xR + ED, xR, xR - 0.0005]); xs.sort(); xs.reverse()
		var rings2 := []
		for px: float in xs:
			var top: float = yt.call(px) - 0.006
			var ring := []
			for jj in NY + 1:
				var py: float = lerpf(ySk + 0.004, top, float(jj) / NY)
				if jj == 1: py = ySk + 0.004 + ED
				elif jj == NY - 1: py = top - ED
				var dd: float = inside.call(px, py)
				var t: float = clampf(dd / ED, 0.0, 1.0); var lift: float = RAISE * t * t * (3.0 - 2.0 * t) if dd > 0 else -0.0004
				ring.append(Vector3(px, py, sd * (sideZ.call(px, py) + 0.0008 + lift)))
			rings2.append(ring)
		var o := PackedVector3Array()
		for i2 in rings2.size() - 1:
			var A: Array = rings2[i2]; var Bq: Array = rings2[i2 + 1]
			for jj in NY:
				var q := [A[jj], Bq[jj + 1], Bq[jj], A[jj], A[jj + 1], Bq[jj + 1]]
				if sd < 0: q = [A[jj], Bq[jj], Bq[jj + 1], A[jj], Bq[jj + 1], A[jj + 1]]
				for v in q: o.append(v)
		B.add(o, paint, "p")
	for s: float in [-1.0, 1.0]:
		skin.call(xFd + 0.004, xBd + 0.004, false, s)
		skin.call(xBd - 0.004, xR + 0.004, false, s)
		# black rubbing strip along the flank (E30 style), broken at every shut line and stopping at the arches
		var ySt := 0.43
		var segs := [[a - rA - 0.06, xFd + 0.01, 0.0], [xFd - 0.01, xBd + 0.01, 0.011], [xBd - 0.01, xR + 0.01, 0.011], [xR - 0.01, -b + rA + 0.06, 0.0]]
		for sg in segs:
			var xa: float = sg[0]; var xb: float = sg[1]
			if xa - xb < 0.05: continue
			var xm: float = (xa + xb) / 2.0
			B.box(xa - xb, 0.038, 0.014, xm, ySt, s * (sideZ.call(xm, ySt) + sg[2] + 0.006), c("1c1d20"), "t")
			B.box(xa - xb, 0.005, 0.004, xm, ySt + 0.012, s * (sideZ.call(xm, ySt) + sg[2] + 0.014), CHROME, "c")
	# boot lid: the shut line across, and down both sides along the deck edge
	for s: float in [-1.0, 1.0]:
		var bz: float = s * (wOf.call(-L2 + 0.4) - 0.085)
		var x0 := xrw - 0.06; var x1 := -L2 + 0.025
		var n := 6
		for i in n:
			var xa: float = lerpf(x0, x1, float(i) / n); var xb: float = lerpf(x0, x1, float(i + 1) / n)
			var ya: float = yt.call(xa) + crown.call(xa) * 0.35 + 0.003; var yb2: float = yt.call(xb) + crown.call(xb) * 0.35 + 0.003
			B.box(Vector2(xb - xa, yb2 - ya).length() + 0.004, 0.006, 0.007, (xa + xb) / 2.0, (ya + yb2) / 2.0, bz, GAP, "t", 0, 0, atan2(yb2 - ya, xb - xa))
	B.add(Geo.cylinder(0.055, 0.055, 0.016, 18), CHROME, "c", Geo.M(-b + 0.02, 0.82, W2 - 0.004, PI / 2))
	B.add(Geo.cylinder(0.035, 0.035, 0.02, 14), TRIM, "t", Geo.M(-b + 0.02, 0.82, W2 + 0.002, PI / 2))
	for s: float in [-0.3, 0.22]: B.box(0.018, 0.012, W2 * 0.8, xws - 0.02, yt.call(xws) + 0.045, s * W2, TRIM, "t", 0, 0.25, 0)
	B.add(Geo.cylinder(0.005, 0.005, 0.6, 4), TRIM, "t", Geo.M(-L2 + 0.4, yt.call(-L2 + 0.4) + 0.3, -W2 * 0.7, 0, 0, 0.3))
	out.body = B.build(Vector3.ZERO, 70.0)   # soft look: smooth shading over the rounded edges
	out.outline = Geo.outline_mesh(out.body, true)

	# ---- decals: door roundels + roof number (one mesh, UVs), windscreen banner
	var dP := []; var dU := []
	var quad := func(w: float, h: float, t: Transform3D) -> void:
		var vv := [Vector3(-w / 2, -h / 2, 0), Vector3(w / 2, -h / 2, 0), Vector3(w / 2, h / 2, 0), Vector3(-w / 2, h / 2, 0)]
		var uu := [Vector2(0, 1), Vector2(1, 1), Vector2(1, 0), Vector2(0, 0)]
		var gx := 4
		for j in gx:
			for i in gx:
				var c00 := Vector2(float(i) / gx, float(j) / gx); var c11 := Vector2(float(i + 1) / gx, float(j + 1) / gx)
				var pts := [Vector2(c00.x, c00.y), Vector2(c11.x, c00.y), Vector2(c11.x, c11.y), Vector2(c00.x, c00.y), Vector2(c11.x, c11.y), Vector2(c00.x, c11.y)]
				for q in pts:
					dP.append(t * Vector3((q.x - 0.5) * w, (q.y - 0.5) * h, 0)); dU.append(Vector2(q.x, 1.0 - q.y))
	for s: float in [-1.0, 1.0]: quad.call(0.4, 0.4, Geo.M((xFd + xBd) / 2.0, 0.675, s * (W2 + 0.016), 0, 0.0 if s > 0 else PI, 0))
	# roof number: 0.78 m across, bent over the roof's crown so it sits on the paint everywhere
	var rw := W2 - 0.16; var rs := 0.78; var rcx := (xA + xC) / 2.0 - 0.02; var NG := 8
	for j in NG:
		for i in NG:
			var cs := [Vector2(float(i) / NG, float(j) / NG), Vector2(float(i + 1) / NG, float(j) / NG), Vector2(float(i + 1) / NG, float(j + 1) / NG),
				Vector2(float(i) / NG, float(j) / NG), Vector2(float(i + 1) / NG, float(j + 1) / NG), Vector2(float(i) / NG, float(j + 1) / NG)]
			for q: Vector2 in cs:
				# u runs across the car (z), v along it (x): the digit reads left-to-right from the car's side
				var zz := (q.x - 0.5) * rs; var xx := rcx - (q.y - 0.5) * rs
				var yy := yRoof + 0.05 - 0.05 * pow(zz / rw, 2) + 0.014
				dP.append(Vector3(xx, yy, zz)); dU.append(Vector2(q.x, q.y))
	out.decal = _uv_mesh(PackedVector3Array(dP), PackedVector2Array(dU))
	var bU := []
	var bP: PackedVector3Array = curvedGlass.call(ws0.x, ws0.y, ws1.x, ws1.y, W2 - 0.14, W2 - 0.23, 1.0, 0.02, 0.0, 0.8, 0.97, bU)
	out.banner = _uv_mesh(bP, PackedVector2Array(bU))

	# ---- detachable parts (pivot at their mounting point)
	var part := func(key: String, pivot: Vector3, fill: Callable) -> void:
		var gb := Geo.Builder.new(); fill.call(gb)
		out.parts[key] = gb.build(pivot, 70.0); out.home[key] = pivot
	var Wc := W2 + 0.004; var Rc := 0.36; var zc := Wc - Rc; var xF := L2 - 0.006
	var faceX := func(z: float) -> float: return xF - 0.03 * minf(1.0, pow(absf(z) / zc, 2))
	var bumperPath := func(front: bool) -> Array:
		var xEnd: float = (a if front else b) + rA + 0.08; var cx := xF - 0.03 - Rc; var half := []
		var xx := xEnd
		while xx < cx - 0.005:
			var t := (xx - xEnd) / (cx - xEnd); var sm := t * t * (3.0 - 2.0 * t)
			half.append(Vector2(xx, (W2 + FL * 0.6) + (Wc - (W2 + FL * 0.6)) * sm)); xx += 0.075
		for k in 8:
			var t := float(k) / 7.0 * PI / 2.0
			half.append(Vector2(cx + sin(t) * Rc, zc + cos(t) * Rc))
		var zz := zc - 0.08
		while zz > 0.02:
			half.append(Vector2(faceX.call(zz), zz)); zz -= 0.09
		var pts := half.duplicate(); pts.append(Vector2(xF, 0))
		for k in range(half.size() - 1, -1, -1): pts.append(Vector2(half[k].x, -half[k].y))
		var res := []; var sx := 1.0 if front else -1.0
		for i in pts.size():
			var q0: Vector2 = pts[maxi(0, i - 1)]; var q1: Vector2 = pts[mini(pts.size() - 1, i + 1)]; var tt := (q1 - q0).normalized()
			res.append([sx * pts[i].x, pts[i].y, sx * -tt.y, tt.x])
		return res
	var sweep := func(path: Array, prof: Array) -> PackedVector3Array:
		var rr := []
		for p in path:
			var ring := []
			for q in prof: ring.append(Vector3(p[0] + p[2] * q[0], q[1], p[1] + p[3] * q[0]))
			rr.append(ring)
		return Geo.loft(rr)
	var bumper := func(front: bool, gb) -> void:
		var lo := 0.15 if front else 0.19
		gb.add(sweep.call(bumperPath.call(front), [[-0.13, lo], [-0.03, lo], [-0.005, lo + 0.02], [0.008, lo + 0.06], [0.012, lo + 0.11], [0.012, 0.3], [0.011, 0.37], [0.004, 0.415], [-0.012, yKit - 0.004], [-0.04, yKit], [-0.13, yKit]]), paint, "p")
	var fz := func(z: float) -> float: return faceX.call(z) + 0.02
	part.call("bumperF", Vector3(L2, 0.32, 0), func(gb):
		bumper.call(true, gb)
		gb.box(0.03, 0.085, W2 * 0.86, fz.call(0) - 0.006, 0.245, 0, TRIM, "t")
		for k in 3: gb.box(0.012, 0.008, W2 * 0.82, fz.call(0) + 0.006, 0.222 + k * 0.024, 0, c("2c2f34"), "t")
		for s: float in [-1.0, 1.0]:
			var zd := s * W2 * 0.66; var zf := s * W2 * 0.47; var zi := s * W2 * 0.74
			gb.add(Geo.cylinder(0.048, 0.048, 0.03, 10), TRIM, "t", Geo.M(fz.call(zd) - 0.008, 0.245, zd, 0, 0, PI / 2))
			gb.add(Geo.cylinder(0.046, 0.046, 0.02, 10), c("fff1c8"), "t", Geo.M(fz.call(zf) + 0.002, 0.345, zf, 0, 0, PI / 2))
			gb.add(Geo.torus(0.048, 0.009, 4, 10), CHROME, "c", Geo.M(fz.call(zf) + 0.008, 0.345, zf, 0, PI / 2, 0))
			gb.box(0.012, 0.035, 0.09, fz.call(zi) + 0.001, 0.405, zi, c("ff8a1e"), "t")
		gb.box(0.03, 0.1, 0.035, fz.call(0) + 0.012, 0.2, -W2 * 0.3, c("d81e24"), "t"))
	part.call("bumperR", Vector3(-L2, 0.34, 0), func(gb):
		bumper.call(false, gb)
		gb.box(0.03, 0.06, W2 * 1.1, -fz.call(0) + 0.006, 0.225, 0, TRIM, "t")
		for k in range(-3, 4): gb.box(0.12, 0.05, 0.008, -fz.call(0) + 0.03, 0.215, k * W2 * 0.15, c("26292e"), "t")
		for s: float in [-1.0, 1.0]: gb.box(0.012, 0.028, 0.12, -fz.call(s * W2 * 0.7) - 0.002, 0.36, s * W2 * 0.7, c("c0262b"), "t")
		for z: float in [-W2 * 0.62, -W2 * 0.46]:
			gb.add(Geo.cylinder(0.034, 0.034, 0.16, 10), CHROME, "c", Geo.M(-fz.call(z) + 0.02, 0.26, z, 0, 0, PI / 2))
			gb.add(Geo.cylinder(0.025, 0.025, 0.162, 8), c("111214"), "r", Geo.M(-fz.call(z) + 0.02, 0.26, z, 0, 0, PI / 2))
		gb.box(0.03, 0.1, 0.035, -fz.call(0) - 0.012, 0.25, W2 * 0.3, c("d81e24"), "t"))
	# bonnet
	var bx0 := xws + 0.03; var bon := []
	x = bx0
	while x <= L2 - 0.07:
		var w: float = wOf.call(x) - 0.075; var y: float = yt.call(x); var cr: float = crown.call(x)
		if cr == 0: cr = 0.022
		var wo: float = wOf.call(x)
		var e0: float = shoulderY.call(x, wo - w); var e1: float = shoulderY.call(x, wo - (w - 0.05)); var e2: float = shoulderY.call(x, wo - (w - 0.11))
		var half := [[w, e0 - 0.004], [w + 0.004, e0 + 0.012], [w - 0.05, e1 + 0.014], [w - 0.11, e2 + 0.015], [w * 0.55, y + cr * 0.8 + 0.014]]
		var ring := [Vector3(x, y + 0.006, 0)]
		for h in half: ring.append(Vector3(x, h[1], h[0]))
		ring.append(Vector3(x, y + cr + 0.016, 0))
		for k in range(half.size() - 1, -1, -1): ring.append(Vector3(x, half[k][1], -half[k][0]))
		bon.append(ring); x += 0.075
	part.call("bonnet", Vector3(bx0, yt.call(bx0) + 0.01, 0), func(gb):
		gb.add(Geo.loft(Geo.densify(bon, 0.13, func(k, K): return false)), paint, "p")
		for s: float in [-1.0, 1.0]:
			var px := L2 - 0.24; var pz := s * W2 * 0.62; var py: float = yt.call(px) + 0.03
			gb.add(Geo.cylinder(0.018, 0.018, 0.02, 8), CHROME, "c", Geo.M(px, py, pz))
			gb.add(Geo.torus(0.03, 0.006, 3, 8, PI * 1.4), c("1c1d20"), "t", Geo.M(px - 0.02, py + 0.004, pz, PI / 2, 0, 0)))
	if sp.spoiler:
		# a proper rear wing: a cambered aerofoil blade on two pylons, trailing edge raised, flat end plates and a gurney lip
		var deck: float = yt.call(-L2 + 0.2) + crown.call(-L2 + 0.2)
		var wy: float = deck + 0.2; var chord := 0.32; var span: float = W2 * 0.9; var aoa := deg_to_rad(11.0)
		var xLE: float = -L2 + 0.36
		var dch := Vector2(-cos(aoa), sin(aoa)); var nrm := Vector2(sin(aoa), cos(aoa))
		var prof := []   # closed section, leading edge first, over the top to the trailing edge and back underneath
		var NP := 9
		for side in [1.0, -1.0]:
			for i in NP + 1:
				var u: float = (float(i) / NP) if side > 0 else (1.0 - float(i) / NP)
				if side < 0 and (i == 0 or i == NP): continue
				var th: float = 5.0 * 0.13 * (0.2969 * sqrt(u) - 0.126 * u - 0.3516 * u * u + 0.2843 * u * u * u - 0.1015 * u * u * u * u)
				var cam: float = -0.05 * (u * (1.0 - u) * 4.0)   # camber turned down: it pushes the tail onto the road
				var v: float = (cam + side * th) * chord
				var p: Vector2 = Vector2(xLE, wy) + dch * (u * chord) + nrm * v
				prof.append(p)
		var wingRings := []
		for k in 5:
			var zz: float = lerpf(-span, span, k / 4.0); var ring := []
			for p2 in prof: ring.append(Vector3(p2.x, p2.y, zz))
			wingRings.append(ring)
		var teP: Vector2 = Vector2(xLE, wy) + dch * chord
		part.call("spoiler", Vector3(-L2 + 0.21, wy - 0.12, 0), func(gb):
			gb.add(Geo.loft(wingRings), paint, "p")
			gb.box(0.008, 0.028, span * 2.0, teP.x + 0.004, teP.y + 0.012, 0, TRIM, "t")   # gurney flap
			for sd: float in [-1.0, 1.0]:
				# end plate: a plain upright plate square to the car, level top and bottom, corners eased
				var ep := []
				var xf: float = xLE + 0.015; var xr: float = teP.x - 0.015; var yb2: float = wy - 0.05; var yt2: float = teP.y + 0.03; var ch := 0.022
				for q in [Vector2(xf, yb2 + ch), Vector2(xf - ch, yb2), Vector2(xr + ch, yb2), Vector2(xr, yb2 + ch), Vector2(xr, yt2 - ch), Vector2(xr + ch, yt2), Vector2(xf - ch, yt2), Vector2(xf, yt2 - ch)]:
					ep.append(q)
				var epR := []
				for zz: float in [span - 0.002, span + 0.012]:
					var rg := []
					for q in ep: rg.append(Vector3(q.x, q.y, sd * zz))
					epR.append(rg)
				gb.add(Geo.loft(epR), paint, "p")
				# pylon: a swept plate from the boot lid up to the blade's underside
				var pz: float = sd * span * 0.55; var ph: float = wy - 0.012 - deck
				gb.box(0.1, ph, 0.018, xLE - chord * 0.45, deck + ph / 2.0, pz, paint, "p", 0, 0, -0.18)
				gb.box(0.13, 0.012, 0.05, xLE - chord * 0.45, deck + 0.006, pz, TRIM, "t"))
	for s: float in [-1.0, 1.0]:
		# door mirror: a black sail at the front corner of the door glass, a short arm and a squared-off housing with the
		# glass on its back face
		var mz := s * (W2 - 0.05); var my: float = yt.call(xws) + 0.075; var mx := xws - 0.12
		part.call("mirrorL" if s < 0 else "mirrorR", Vector3(mx, my, mz), func(gb):
			gb.box(0.09, 0.07, 0.03, mx + 0.01, my - 0.03, mz - s * 0.005, TRIM, "t", 0, 0, -0.35)
			gb.box(0.05, 0.03, 0.07, mx - 0.01, my - 0.005, mz + s * 0.04, TRIM, "t")
			var hz := mz + s * 0.105
			var hr := []
			for q in [[0.03, 0.0], [0.0, 0.02], [-0.045, 0.035], [-0.05, 0.0], [-0.045, -0.035], [0.0, -0.02]]:
				hr.append(q)
			var rings3 := []
			for zz: float in [-0.078, -0.075, -0.07, 0.07, 0.075, 0.078]:
				var sc: float = 0.0 if absf(zz) > 0.076 else (0.82 if absf(zz) > 0.072 else 1.0)
				var rg := []
				for q in hr: rg.append(Vector3(mx + q[0] * sc - 0.01 * (1.0 - sc), my + 0.01 + q[1] * sc, hz + zz))
				rings3.append(rg)
			gb.add(Geo.loft(rings3), paint, "p")
			gb.box(0.006, 0.058, 0.13, mx - 0.052, my + 0.01, hz, c("8fa2b4"), "c"))
	# headlamps: chrome bezels + reflector bowls (part) and lens (lamp mesh)
	var lampG := Geo.cylinder(0.072, 0.072, 0.02, 14)
	for s: float in [-1.0, 1.0]:
		var key := "lightFL" if s < 0 else "lightFR"; var ly := 0.605; var lx: float = nose.call(ly) + 0.03
		part.call(key, Vector3(lx, ly, s * W2 * 0.62), func(gb):
			for zz: float in [0.47, 0.77]:
				gb.add(Geo.torus(0.079, 0.013, 4, 16), CHROME, "c", Geo.M(lx, ly, s * W2 * zz, 0, PI / 2, tilt))
				gb.add(Geo.sphere(0.075, 12, 3, 0, TAU, 0, PI / 2), CHROME, "c", Geo.M(lx - 0.012, ly, s * W2 * zz, 0, 0, PI / 2 + tilt, 1, 0.5, 1)))
		var lb := Geo.Builder.new()
		for zz: float in [0.47, 0.77]: lb.add(lampG, WHITE, "t", Geo.M(lx - 0.004, ly, s * W2 * zz, 0, 0, PI / 2 + tilt))
		out.lamps[key] = lb.build(Vector3(lx, ly, s * W2 * 0.62))
	# tail lights (lamp meshes, vertex coloured)
	for s: float in [-1.0, 1.0]:
		var key := "lightRL" if s < 0 else "lightRR"; var tb := Geo.Builder.new(); var tx := -L2 - 0.009; var ty := 0.665
		tb.box(0.035, 0.12, W2 * 0.44, tx, ty, s * W2 * 0.54, c("d8121c"), "t")
		tb.box(0.035, 0.12, W2 * 0.12, tx + 0.004, ty, s * W2 * 0.82, c("ff8a1e"), "t")
		tb.box(0.035, 0.12, W2 * 0.1, tx - 0.002, ty, s * W2 * 0.28, c("f4f4f4"), "t")
		for j in 3: tb.box(0.01, 0.007, W2 * 0.66, tx - 0.019, ty - 0.04 + j * 0.04, s * W2 * 0.58, c("6a0a0e"), "t")
		var piv := Vector3(-L2 - 0.014, ty, s * W2 * 0.6)
		out.lamps[key] = tb.build(piv); out.home[key] = piv

	# ---- mechanicals: engine bay, crash structure, suspension, driveline (revealed by damage)
	var Mx := Geo.Builder.new()
	var IRON := c("3a3d42"); var ALLOY := c("9aa0a6"); var STEEL := c("5d6268"); var DARK := c("1d1f22"); var BAYP := Color(0.55, 0.55, 0.55)
	var ex := (bay0 + bay1) / 2.0 - 0.12; var ez := -0.04
	Mx.box(0.5, 0.26, 0.3, ex, yBay + 0.15, ez, IRON, "m")
	Mx.box(0.52, 0.06, 0.28, ex, yBay + 0.31, ez, ALLOY, "m")
	var yCam: float = minf(yt.call(ex) - 0.06, yBay + 0.39)
	Mx.box(0.48, 0.07, 0.22, ex, yCam, ez, c("b3262a"), "t")
	for k in 5: Mx.box(0.012, 0.012, 0.2, ex - 0.2 + k * 0.1, yCam + 0.04, ez, c("c93a3e"), "t")
	for k in 4: Mx.add(Geo.cylinder(0.012, 0.012, 0.04, 8), DARK, "r", Geo.M(ex - 0.18 + k * 0.12, yCam + 0.05, ez))
	Mx.add(Geo.cylinder(0.03, 0.03, 0.02, 12), DARK, "t", Geo.M(ex + 0.16, yCam + 0.045, ez + 0.06))
	for k in 4:
		var xx := ex - 0.18 + k * 0.12
		Mx.add(Geo.cyl_between(Vector3(xx, yBay + 0.27, ez + 0.14), Vector3(xx, yBay + 0.27, ez + 0.32), 0.034), ALLOY, "c")
		Mx.add(Geo.torus(0.036, 0.008, 3, 10), CHROME, "c", Geo.M(xx, yBay + 0.27, ez + 0.33))
		Mx.add(Geo.cyl_between(Vector3(xx, yBay + 0.21, ez - 0.15), Vector3(xx + 0.02, yBay + 0.21, ez - 0.3), 0.022), c("8a5b3c"), "m")
		Mx.add(Geo.cyl_between(Vector3(xx + 0.02, yBay + 0.21, ez - 0.3), Vector3(ex + 0.05, yBay - 0.1, ez - 0.32), 0.022), c("7d5236"), "m")
	Mx.box(0.5, 0.15, 0.14, ex, yBay + 0.27, ez + 0.43, DARK, "t")
	Mx.add(Geo.cyl_between(Vector3(ex + 0.24, yBay + 0.27, ez + 0.43), Vector3(bay1 - 0.02, yBay + 0.27, 0.4), 0.05), DARK, "r")
	var rx := L2 - 0.14
	Mx.box(0.045, 0.27, W2 * 1.2, rx - 0.04, yBay + 0.1, 0, c("2a2d31"), "m")
	for k in 9: Mx.box(0.05, 0.006, W2 * 1.18, rx - 0.035, yBay - 0.02 + k * 0.03, 0, c("474b51"), "m")
	Mx.box(0.05, 0.035, W2 * 1.2, rx - 0.04, yBay + 0.25, 0, ALLOY, "c")
	Mx.add(Geo.cylinder(0.14, 0.14, 0.05, 12), DARK, "t", Geo.M(rx - 0.1, yBay + 0.1, 0, 0, 0, PI / 2))
	Mx.add(Geo.cyl_between(Vector3(rx - 0.03, yBay + 0.3, 0.18), Vector3(ex + 0.25, yBay + 0.3, ez + 0.05), 0.025), DARK, "r")
	Mx.add(Geo.cyl_between(Vector3(rx - 0.03, yBay + 0.02, -0.2), Vector3(ex + 0.25, yBay + 0.08, ez - 0.05), 0.025), DARK, "r")
	Mx.box(0.13, 0.17, 0.24, bay0 + 0.1, yBay + 0.09, -(W2 - 0.38), DARK, "t")
	Mx.add(Geo.cylinder(0.1, 0.1, 0.12, 10), DARK, "t", Geo.M(bay0 + 0.07, yBay + 0.25, W2 - 0.4, 0, 0, PI / 2))
	Mx.box(0.06, 0.06, 0.08, bay0 + 0.16, yBay + 0.3, W2 - 0.4, c("e9e6dc"), "t")
	for s: float in [-1.0, 1.0]:
		Mx.add(Geo.cylinder(0.1, 0.12, yt.call(a) - yBay - 0.08, 10), BAYP, "p", Geo.M(a, (yt.call(a) + yBay - 0.08) / 2.0, s * (W2 - 0.24)))
		Mx.add(Geo.cylinder(0.045, 0.045, 0.02, 12), STEEL, "c", Geo.M(a, yt.call(a) - 0.07, s * (W2 - 0.24)))
	Mx.box(0.06, yt.call(bay0) - yBay, (W2 - 0.12) * 2.0, bay0 - 0.02, (yt.call(bay0) + yBay) / 2.0, 0, BAYP, "p")
	for sx: float in [1.0, -1.0]:
		Mx.box(0.06, 0.1, W2 * 1.36, sx * (L2 - 0.075), 0.32, 0, c("6f747a"), "m")
		for s: float in [-1.0, 1.0]: Mx.box(0.16, 0.08, 0.08, sx * (L2 - 0.18), 0.32, s * W2 * 0.55, c("5f646a"), "m")
	for s: float in [-1.0, 1.0]:
		var hz := s * (tW - 0.17); var top := Vector3(a, yt.call(a) - 0.09, s * (W2 - 0.24))
		Mx.add(Geo.cylinder(0.075, 0.075, 0.05, 10), STEEL, "m", Geo.M(a, r, hz, PI / 2))
		Mx.add(Geo.cyl_between(Vector3(a, r - 0.06, hz), Vector3(a, r + 0.12, hz - s * 0.02), 0.04), STEEL, "m")
		Mx.add(Geo.cyl_between(Vector3(a, r + 0.1, hz - s * 0.02), top, 0.03), DARK, "m")
		Mx.add(Geo.coil(Vector3(a, r + 0.22, hz - s * 0.045), top, 0.07, 0.011, 5), c("d0202a"), "t")
		Mx.add(Geo.cyl_between(Vector3(a, 0.19, hz), Vector3(a + 0.06, 0.2, s * 0.3), 0.022), STEEL, "m")
		Mx.add(Geo.cyl_between(Vector3(a, 0.19, hz), Vector3(a - 0.26, 0.2, s * 0.32), 0.02), STEEL, "m")
		Mx.add(Geo.cyl_between(Vector3(a - 0.13, 0.27, hz - s * 0.02), Vector3(a - 0.15, 0.27, s * 0.26), 0.012), ALLOY, "m")
	Mx.add(Geo.cyl_between(Vector3(a - 0.15, 0.27, -0.27), Vector3(a - 0.15, 0.27, 0.27), 0.03), ALLOY, "m")
	Mx.box(0.12, 0.08, 0.7, a, 0.2, 0, STEEL, "m")
	var rx2 := -b
	Mx.add(Geo.sphere(1, 10, 6), c("6a6f75"), "m", Geo.M(rx2, r - 0.02, 0, 0, 0, 0, 0.15, 0.13, 0.15))
	Mx.add(Geo.cylinder(0.06, 0.06, 0.12, 9), c("6a6f75"), "m", Geo.M(rx2 + 0.16, r - 0.02, 0, 0, 0, PI / 2))
	for s: float in [-1.0, 1.0]:
		var hz := s * (tW - 0.17)
		Mx.add(Geo.cylinder(0.075, 0.075, 0.05, 10), STEEL, "m", Geo.M(rx2, r, hz, PI / 2))
		Mx.add(Geo.cyl_between(Vector3(rx2, r, s * 0.16), Vector3(rx2, r, hz - s * 0.04), 0.022), c("7a7f86"), "c")
		for zz: float in [s * 0.2, hz - s * 0.08]: Mx.add(Geo.cylinder(0.042, 0.03, 0.08, 8), DARK, "r", Geo.M(rx2, r, zz, PI / 2))
		Mx.add(Geo.cyl_between(Vector3(rx2, 0.26, hz - s * 0.05), Vector3(rx2 + 0.45, 0.25, s * 0.45), 0.04), STEEL, "m")
		Mx.add(Geo.cyl_between(Vector3(rx2 - 0.06, r - 0.02, hz - s * 0.1), Vector3(rx2 - 0.06, 0.66, s * (W2 - 0.3)), 0.026), DARK, "m")
		Mx.add(Geo.coil(Vector3(rx2 + 0.12, 0.25, s * (tW - 0.34)), Vector3(rx2 + 0.12, 0.5, s * (tW - 0.34)), 0.065, 0.011, 4), c("d0202a"), "t")
	Mx.box(0.12, 0.08, 0.95, rx2 + 0.3, 0.26, 0, STEEL, "m")
	Mx.add(Geo.cyl_between(Vector3(bay0 - 0.25, 0.32, 0), Vector3(rx2 + 0.22, r - 0.02, 0), 0.036), c("7a7f86"), "c")
	Mx.add(Geo.cyl_between(Vector3(bay0 + 0.05, 0.36, 0), Vector3(bay0 - 0.35, 0.33, 0), 0.12, 0.09, 9), ALLOY, "m")
	Mx.add(Geo.cyl_between(Vector3((bay0 + bay1) / 2.0 - 0.07, 0.3, -0.36), Vector3(-L2 + 0.1, 0.24, -W2 * 0.54), 0.03), c("787c80"), "c")
	Mx.add(Geo.cyl_between(Vector3(-b - 0.12, 0.23, -W2 * 0.5), Vector3(-b - 0.62, 0.23, -W2 * 0.53), 0.09, 0.09, 9), c("6c7075"), "m")
	Mx.box(0.5, 0.16, 0.8, rx2 + 0.55, 0.32, 0, DARK, "t")
	out.mech = Mx.build()

	# ---- wheel (spinning part) and brake (disc + caliper, steers but does not spin); built for the right side,
	# mirrored by scaling for the left
	var prof := []
	# tyre section (soft look): a slightly bulging sidewall rolling round a big shoulder - about 10 cm across and
	# 7 cm deep - into a narrow flat tread, so the tyre reads as a rounded balloon, not a cylinder
	var tp := [[0.67, -0.118], [0.72, -0.132], [0.77, -0.14]]
	for k in 7:
		var th := PI / 2.0 * k / 6.0
		tp.append([0.79 + 0.21 * sin(th), -(0.04 + 0.1 * cos(th))])
	var half_n := tp.size()
	for k in range(half_n - 1, -1, -1): tp.append([tp[k][0], -tp[k][1]])
	for p in tp: prof.append(Vector2(r * p[0], p[1]))
	# phones (web) get a lighter wheel: at race-camera distance a wheel is a few pixels across
	var lo := Q.low
	var wb := Geo.Builder.new(); var s1 := 1.0
	wb.add(Geo.lathe(prof, 14 if lo else 22), RUBBER, "r", Geo.M(0, 0, 0, PI / 2))
	wb.add(Geo.cylinder(r * 0.66, r * 0.66, 0.22, 12 if lo else 18, true), c("7d838a"), "c", Geo.M(0, 0, 0, PI / 2))
	if not lo: wb.add(Geo.cylinder(r * 0.66, r * 0.66, 0.01, 18), c("2b2e33"), "c", Geo.M(0, 0, s1 * 0.02, PI / 2))
	wb.add(Geo.torus(r * 0.645, 0.02, 4, 14 if lo else 22), c("e8ebee"), "s", Geo.M(0, 0, s1 * 0.11))
	var nsp := 5 if lo else 10
	for k in nsp:
		var t := k * TAU / float(nsp)
		for tw: float in [-0.32, 0.32]:
			wb.add(Geo.box(r * 0.5, 0.022, 0.02), c("d6dade"), "s", Geo.M(cos(t) * r * 0.36, sin(t) * r * 0.36, s1 * (0.09 + (0.006 if tw > 0 else 0.0)), 0, 0, t + tw))
	wb.add(Geo.cylinder(0.06, 0.06, 0.04, 10), c("e6e9ec"), "c", Geo.M(0, 0, s1 * 0.095, PI / 2))
	if not lo:
		for k in 5:
			var t := k * TAU / 5.0
			wb.add(Geo.cylinder(0.011, 0.011, 0.03, 6), c("9da3a9"), "c", Geo.M(cos(t) * 0.04, sin(t) * 0.04, s1 * 0.12, PI / 2))
	out.wheel = wb.build()
	# white sidewall lettering: a textured disc on each sidewall (the inner one has mirrored UVs, so on the left-hand
	# wheels, which are mirrored, it reads the right way round from outside)
	var tP := []; var tU := []
	# (the lettering sits on the flat of the sidewall, inside the rounded shoulder)
	var NS := 28; var rr := r * 0.87
	for face: float in [1.0, -1.0]:
		var zf := face * 0.1425
		for k in NS:
			var a0 := k * TAU / NS; var a1 := (k + 1) * TAU / NS
			for q in [[0.0, 0.0], [rr, a0], [rr, a1]]:
				var v := Vector3(cos(q[1]) * q[0], sin(q[1]) * q[0], zf); tP.append(v)
				var uu := 0.5 + v.x / (2.0 * rr); var vv := 0.5 - v.y / (2.0 * rr)
				tU.append(Vector2(uu if face > 0 else 1.0 - uu, vv))
	out.tyre_text = _uv_mesh(PackedVector3Array(tP), PackedVector2Array(tU))
	var bb := Geo.Builder.new()
	# behind it all a dark dust shield and hub carrier, so the wheel never looks hollow
	bb.add(Geo.cylinder(r * 0.64, r * 0.64, 0.01, 18), c("1b1d21"), "t", Geo.M(0, 0, s1 * -0.02, PI / 2))
	bb.add(Geo.cylinder(r * 0.2, r * 0.26, 0.05, 12), c("2a2d32"), "t", Geo.M(0, 0, s1 * 0.0, PI / 2))
	# vented disc: two plates with a dark vent gap, a polished friction ring and a dark hat in the middle
	for zz: float in [0.022, 0.05]: bb.add(Geo.cylinder(r * 0.57, r * 0.57, 0.012, 22), c("8f959c"), "c", Geo.M(0, 0, s1 * zz, PI / 2))
	bb.add(Geo.cylinder(r * 0.55, r * 0.55, 0.018, 22), c("2a2c30"), "t", Geo.M(0, 0, s1 * 0.036, PI / 2))
	bb.add(Geo.torus(r * 0.45, 0.018, 3, 22), c("b9bfc6"), "c", Geo.M(0, 0, s1 * 0.057))
	bb.add(Geo.cylinder(r * 0.27, r * 0.27, 0.03, 14), c("4b4f56"), "c", Geo.M(0, 0, s1 * 0.07, PI / 2))
	for k in 5:
		var t := k * TAU / 5.0
		bb.add(Geo.cylinder(0.012, 0.012, 0.012, 6), c("2a2c30"), "t", Geo.M(cos(t) * r * 0.17, sin(t) * r * 0.17, s1 * 0.088, PI / 2))
	# four-pot caliper hugging the top-rear of the disc
	var ca := 0.75; var cr2 := r * 0.47
	bb.box(0.17, 0.085, 0.085, cos(PI - ca) * cr2, sin(PI - ca) * cr2, s1 * 0.04, c("d23a2a"), "t", 0, 0, -ca + PI / 2)
	bb.box(0.12, 0.03, 0.09, cos(PI - ca) * (cr2 + 0.05), sin(PI - ca) * (cr2 + 0.05), s1 * 0.04, c("b52a22"), "t", 0, 0, -ca + PI / 2)
	bb.box(0.09, 0.018, 0.004, cos(PI - ca) * cr2, sin(PI - ca) * cr2, s1 * 0.084, c("f4f4f4"), "t", 0, 0, -ca + PI / 2)
	out.brake = bb.build()
	# low-poly shadow proxy
	var px := Geo.Builder.new()
	# kept just inside the bodywork so it never shadows the car's own panels
	px.add(Geo.box(L2 * 2.0 - 0.45, 0.4, W2 * 2.0 - 0.22), WHITE, "t", Geo.M(0, 0.48, 0))
	px.add(Geo.box(L2 * 2.0 * 0.36, 0.42, W2 * 1.36), WHITE, "t", Geo.M(-0.15, 0.98, 0))
	out.proxy = px.build()
	return out

static func _uv_mesh(P: PackedVector3Array, U: PackedVector2Array) -> ArrayMesh:
	var n := P.size(); var N := Geo.smooth_normals(P, 60.0)
	var col := PackedColorArray(); col.resize(n); col.fill(Color.WHITE)
	var rm := PackedVector2Array(); rm.resize(n); rm.fill(Vector2(0.4, 0.0))
	for f in range(0, n, 3):
		var t := P[f + 1]; P[f + 1] = P[f + 2]; P[f + 2] = t
		var tn := N[f + 1]; N[f + 1] = N[f + 2]; N[f + 2] = tn
		var tu := U[f + 1]; U[f + 1] = U[f + 2]; U[f + 2] = tu
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = P; arr[Mesh.ARRAY_NORMAL] = N; arr[Mesh.ARRAY_TEX_UV] = U; arr[Mesh.ARRAY_COLOR] = col
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, Geo.weld(arr))
	return m
