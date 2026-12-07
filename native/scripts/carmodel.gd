class_name CarModel
extends RefCounted
## Procedural touring saloon (original design), proportioned on the classic touring cars (late-80s/90s three-box
## saloons): a long flat bonnet, the cabin set back with the windscreen well behind the front axle, a short high
## boot, squared-off flares round big low-profile wheels, and edges softened rather than sharp, built once per car model and shared by every
## car of that model. Paint hue, damage and glass cracks live in the material, so geometry is never duplicated.

static var _cache := {}

const TRIM := Color(0.094, 0.098, 0.11)
const CHROME := Color(0.78, 0.8, 0.82)
const GLASS := Color(0.106, 0.149, 0.192)
const RUBBER := Color(0.086, 0.09, 0.098)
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

## How far the body sits ahead (+) of the physics centre: the axles are 53/47 about the centre of mass, the body
## hangs 37% of its overhang out front. The car's collision box uses the same offset (plus the proud front bumper).
static func body_dx(sp: Dictionary) -> float:
	return sp.wb * 0.53 - (sp.len / 2.0 - 0.373 * (sp.len - sp.wb))

## Returns a dictionary of shared meshes + part home positions for one car spec.
static func get_model(spec: Dictionary) -> Dictionary:
	if _cache.has(spec.id): return _cache[spec.id]
	var m := _build(spec)
	_cache[spec.id] = m
	return m

static func _build(sp: Dictionary) -> Dictionary:
	var L2: float = sp.len / 2.0; var W2: float = sp.wid / 2.0; var r := 0.3; var tW := W2 - 0.11   # wheel centre planes: E30 M3 track 1412 mm
	# the physics puts the axles 53/47 either side of the centre of mass; the body hangs 37% of its overhang out front
	# and the rest behind (E30: 761 / 994 mm, a short nose and a long tail). Built round its own middle, then slid along so
	# its wheel arches sit over the physics axles.
	var aP: float = sp.wb * 0.53; var bPh: float = sp.wb * 0.47
	var a: float = aP - body_dx(sp); var b: float = sp.wb - a
	Geo.shift = Vector3(aP - a, 0, 0)
	var out := { "parts": {}, "home": {}, "lamps": {}, "wheel": null, "brake": null, "decal": null, "banner": null, "L2": L2, "W2": W2, "a": aP, "b": bPh, "r": r, "dx": aP - a }
	var rA := r + 0.035; var axles := [a, -b]; var FL := 0.02   # E30 M3: 1.68 m over the box arches, 1.645 over the doors
	# side-view stations measured off the E30 saloon (4325 long, 2570 wheelbase, overhangs 761 / 994): the cowl sits
	# 0.6 m behind the front axle, the windscreen rises over 0.57 m, a long roof ends 0.33 m ahead of the rear axle and
	# the rear window comes down right over it, leaving a boot deck about as long as the bonnet is short
	var xws := a - 0.567; var xA := xws - 0.54; var xC := -b + 0.2; var xrw := -b - 0.33; var xB := (xA + xC) / 2.0 + 0.06
	var yRoof := 1.266
	# the deck line: a bonnet falling gently to the nose, a short boot set high, both ends softened
	var topLine := [[-L2, 0.83], [-L2 + 0.03, 0.87], [-L2 + 0.08, 0.895], [-L2 + 0.2, 0.915], [xrw, 0.918], [xC - 0.2, 0.9], [xws - 0.24, 0.893], [xws, 0.815], [a - 0.357, 0.788], [a - 0.157, 0.765], [a + 0.143, 0.735], [L2 - 0.18, 0.708], [L2 - 0.05, 0.69], [L2, 0.675]]
	var yt := func(x: float) -> float: return lerp_pts(topLine, x)
	var ys := func(x: float) -> float: return minf(0.725 + 0.025 * (0.5 - x / (2.0 * L2)), yt.call(x) - 0.035)
	var crown := func(x: float) -> float: return 0.028 if (x > xws or x < xrw) else 0.0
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
			# a fat, smooth bulge over each wheel
			# squared-off box flares, eased in over a hand's width
			var d: float = absf(x - ac); var z := rA + 0.15
			var t: float = clampf((z - d) / 0.13, 0.0, 1.0)
			f = maxf(f, t * t * (3.0 - 2.0 * t))
		return f * FL
	var wOf := func(x: float) -> float:
		# corners seen from above: rounded, not pointed and not a blob
		var e := 0.0; var k := 0.11
		if x > L2 - 0.3: e = (x - (L2 - 0.3)) / 0.3   # the nose is ~0.12 narrower than the doors each side
		elif x < -L2 + 0.3: e = (-L2 + 0.3 - x) / 0.3; k = 0.05   # a broad, square tail
		return W2 - k * (1.0 - sqrt(maxf(0.0, 1.0 - e * e)))
	var yb := func(x: float) -> float: return maxf(0.3 if absf(x) > L2 - 0.22 else 0.27, archY.call(x))
	var lean := func(x: float, y: float) -> float:
		if x > L2 - 0.12: return x + (y - 0.5) * 0.12 * (x - (L2 - 0.12)) / 0.12
		if x < -L2 + 0.12: return x + (y - 0.45) * 0.16 * ((-L2 + 0.12) - x) / 0.12   # tail panel leans forward at the top
		return x
	var bay0 := xws + 0.08; var bay1 := L2 - 0.17; var yBay := 0.42
	# the body's cross-section (outer half, bottom to top): a rounded bottom edge, sides that bulge a little, and a big
	# round shoulder into the deck. Used for the shell and to sit decals and trim on the surface.
	var SH := 0.06
	var section := func(x: float, w: float, wL: float, yB: float, yS: float, yT: float, cr: float, yIn: float) -> Array:
		var lo := yB + 0.02; var top := yT + cr * 0.4
		var y0: float = maxf(lo + 0.06, yT - SH * 0.85)
		var yU: float = 0.24 if x > -b - rA else 0.285   # the tail's underside tucks up behind the rear wheels
		var h := [[w - 0.26, yU], [w - 0.25, maxf(yIn, yU)], [wL - 0.03, yB], [wL - 0.008, yB + 0.008], [wL, yB + 0.03]]
		h.append([wL + 0.006, lerpf(yB + 0.03, y0, 0.45)])
		h.append([wL + 0.006, y0])
		for k in range(1, 6):
			var th := k * PI / 2.0 / 5.0
			h.append([wL + 0.006 - SH + SH * cos(th), y0 + (top - y0) * sin(th)])
		return h
	var surf := func(x: float, y: float) -> float:
		# the body's half-width at height y (on the shoulder this curves in)
		var w: float = wOf.call(x); var wL: float = w + flare.call(x); var yB: float = yb.call(x)
		var h: Array = section.call(x, w, wL, yB, ys.call(x), yt.call(x), crown.call(x), yB)
		for k in range(3, h.size() - 1):
			var p0: Array = h[k]; var p1: Array = h[k + 1]
			if y >= p0[1] and y <= p1[1] and p1[1] > p0[1]: return lerpf(p0[0], p1[0], (y - p0[1]) / (p1[1] - p0[1]))
		return h[3][0] if y < h[3][1] else h[h.size() - 1][0]
	var B := Geo.Builder.new()
	var paint := WHITE

	# ---- body shell
	var rings := []; var solid := []
	var x := -L2
	while x <= L2 + 1e-6:
		var w: float = wOf.call(x); var wL: float = w + flare.call(x); var yB: float = yb.call(x); var yS: float = ys.call(x); var yT: float = yt.call(x)
		var cr: float = crown.call(x); var arch: bool = inArch.call(x); var bay := x > bay0 and x < bay1
		var yIn: float = yB if arch else (0.24 if x > -b - rA else 0.285)
		var half: Array = section.call(x, w, wL, yB, yS, yT, cr, yIn)
		half.append([wL - SH - 0.04, yBay + 0.03] if bay else [w * 0.55, yT + cr * 0.8])
		var ring := [Vector3(x, 0.24 if x > -b - rA else 0.285, 0)]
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
		if x < xC: return yt.call(xrw) + (yRoof - 0.01 - yt.call(xrw)) * (1.0 - pow(1.0 - clampf((x - xrw) / (xC - xrw), 0, 1), 1.1))   # a long rear screen, rounding into the roof
		return yRoof
	var gRings := []
	x = xrw - 0.02
	while x <= xws + 0.03:
		var w: float = wOf.call(x); var g0: float = yt.call(x) - 0.02; var gT: float = maxf(yTopG.call(x), g0 + 0.01); var tp: float = 0.05 * clampf((xC - x) / (xC - xrw), 0.0, 1.0)   # the C-pillars draw in towards the boot
		var w0 := w - 0.1 - tp; var wT := w - 0.165 - tp * 0.6
		var half := [[w0, g0], [wT, gT - 0.05], [wT - 0.02, gT - 0.016], [wT - 0.06, gT + 0.008], [wT * 0.62, gT + 0.026], [wT * 0.3, gT + 0.034]]
		var ring := [Vector3(x, g0, 0)]
		for h in half: ring.append(Vector3(x, h[1], h[0]))
		ring.append(Vector3(x, gT + 0.037, 0))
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
	B.add(curvedGlass.call(ws0.x, ws0.y, ws1.x, ws1.y, W2 - 0.165, W2 - 0.225, 1.0, 0.008, 0.035), TRIM, "t")
	B.add(curvedGlass.call(ws0.x, ws0.y, ws1.x, ws1.y, W2 - 0.165, W2 - 0.225, 1.0, 0.016, 0.0), GLASS, "w")
	var rw0 := Vector2(xrw + 0.05, yt.call(xrw) + 0.03); var rw1 := Vector2(xC - 0.05, yRoof - 0.04)
	B.add(curvedGlass.call(rw0.x, rw0.y, rw1.x, rw1.y, W2 - 0.14, W2 - 0.23, -1.0, 0.008, 0.035), TRIM, "t")
	B.add(curvedGlass.call(rw0.x, rw0.y, rw1.x, rw1.y, W2 - 0.14, W2 - 0.23, -1.0, 0.016, 0.0), GLASS, "g")
	var yBelt: float = yt.call(xB)
	var zSide := func(y: float, extra: float) -> float: return (W2 - 0.1) + ((W2 - 0.165) - (W2 - 0.1)) * clampf((y - (yBelt - 0.02)) / (yRoof - 0.035 - (yBelt - 0.02)), 0, 1) + extra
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
	var wTop := yRoof - 0.055
	# a broad B-pillar (door frame + quarter-light frame) and a quarter light whose back edge runs parallel to the rear screen
	var door := [Vector2(xws - 0.23, yt.call(xws - 0.23) + 0.035), Vector2(xB + 0.04, yt.call(xB) + 0.035), Vector2(xB + 0.04, wTop), Vector2(xA - 0.05, wTop)]
	var quarter := [Vector2(xB - 0.19, yt.call(xB) + 0.035), Vector2(xC - 0.17, yt.call(xC - 0.17) + 0.035), Vector2(xC + 0.09, wTop), Vector2(xB - 0.19, wTop)]
	for s: float in [-1.0, 1.0]:
		for wn in [door, quarter]:
			B.add(sideWin.call(wn, s, 0.006, 0.035), TRIM, "t"); B.add(sideWin.call(wn, s, 0.012, 0.0), GLASS, "g")
	# ---- side skirts
	var so := W2 + FL + 0.004; var yKit := 0.456
	var k0 := -b + rA - 0.02; var k1 := a - rA + 0.02; var si := W2 - 0.04
	for s: float in [-1.0, 1.0]:
		var rr := []; x = k0
		while x <= k1 + 1e-6:
			# out to the flare at the arches, nearly flush with the doors in between
			var t: float = clampf(minf(x - k0, k1 - x) / 0.35, 0.0, 1.0); var sm := t * t * (3.0 - 2.0 * t)
			var o: float = lerpf(so, W2 + 0.022, sm)
			var sec := [[si, 0.19], [o - 0.03, 0.19], [o - 0.006, 0.23], [o, 0.3], [o - 0.004, 0.38], [lerpf(o, W2, 0.6), 0.43], [W2 - 0.002, yKit]]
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
			B.add(Geo.torus(rA + 0.008, 0.018, 5, 20, PI), paint, "p", Geo.M(ac, r, s * (W2 + flare.call(ac) - 0.008)))
	# ---- front lamp panel + grille
	var tilt := -atan(0.12)
	var nose := func(y: float) -> float: return L2 + (y - 0.5) * 0.12
	B.box(0.02, 0.2, (wOf.call(L2) - 0.02) * 2.0, nose.call(0.6) + 0.012, 0.6, 0, TRIM, "t", 0, 0, tilt)
	# fine horizontal slats across the panel, and the twin kidneys in the middle
	for k in 5: B.box(0.02, 0.012, (wOf.call(L2) - 0.05) * 2.0, nose.call(0.53 + k * 0.035) + 0.016, 0.53 + k * 0.035, 0, c("2a2d33"), "t", 0, 0, tilt)
	for s: float in [-1.0, 1.0]:
		var kz := s * 0.077
		B.box(0.03, 0.17, 0.13, nose.call(0.61) + 0.022, 0.61, kz, CHROME, "c", 0, 0, tilt)
		B.box(0.03, 0.15, 0.11, nose.call(0.61) + 0.03, 0.61, kz, c("101114"), "t", 0, 0, tilt)
		for j in 5: B.box(0.02, 0.145, 0.007, nose.call(0.61) + 0.04, 0.61, kz + (j - 2) * 0.021, c("2c2f36"), "t", 0, 0, tilt)
	# ---- rear panel + boot shut line
	B.box(0.02, 0.11, 0.33, -L2 + 0.03, 0.68, 0, TRIM, "t")   # number-plate recess between the lamps
	B.box(0.03, 0.008, (W2 - 0.1) * 2.0, xrw - 0.06, yt.call(xrw - 0.06) + 0.006, 0, TRIM, "t")
	# ---- sides: shut lines, handles, repeaters, fuel cap, wipers, antenna, roof scoop
	for s: float in [-1.0, 1.0]:
		B.add(Geo.sphere(1, 8, 4), CHROME, "c", Geo.M(xB - 0.22, 0.7, s * (surf.call(xB - 0.22, 0.7) - 0.004), 0, 0, 0, 0.07, 0.018, 0.02))
		B.add(Geo.sphere(1, 8, 4), c("ff8a1e"), "t", Geo.M(a - rA - 0.17, 0.5, s * (surf.call(a - rA - 0.17, 0.5) - 0.002), 0, 0, 0, 0.035, 0.016, 0.012))
	var fy := 0.66
	B.add(Geo.cylinder(0.055, 0.055, 0.016, 18), CHROME, "c", Geo.M(-b + 0.02, fy, surf.call(-b + 0.02, fy) - 0.004, PI / 2))
	B.add(Geo.cylinder(0.035, 0.035, 0.02, 14), TRIM, "t", Geo.M(-b + 0.02, fy, surf.call(-b + 0.02, fy) + 0.002, PI / 2))
	for s: float in [-0.3, 0.22]: B.box(0.018, 0.012, W2 * 0.8, xws - 0.02, yt.call(xws) + 0.045, s * W2, TRIM, "t", 0, 0.25, 0)
	B.add(Geo.cylinder(0.005, 0.005, 0.6, 4), TRIM, "t", Geo.M(-L2 + 0.4, yt.call(-L2 + 0.4) + 0.3, -W2 * 0.7, 0, 0, 0.3))
	out.body = B.build()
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
	# door roundels follow the body's curve (a flat square would float off the rounded shoulder)
	var dcx := (xws + xB) / 2.0 - 0.02; var dcy := 0.62; var dsz := 0.36; var DG := 6
	for s: float in [-1.0, 1.0]:
		for j in DG:
			for i in DG:
				var cs := [Vector2(float(i) / DG, float(j) / DG), Vector2(float(i + 1) / DG, float(j) / DG), Vector2(float(i + 1) / DG, float(j + 1) / DG),
					Vector2(float(i) / DG, float(j) / DG), Vector2(float(i + 1) / DG, float(j + 1) / DG), Vector2(float(i) / DG, float(j + 1) / DG)]
				if s < 0: cs = [cs[0], cs[2], cs[1], cs[3], cs[5], cs[4]]
				for q: Vector2 in cs:
					var xx := dcx + (q.x - 0.5) * dsz * s; var yy := dcy + (q.y - 0.5) * dsz
					dP.append(Vector3(xx, yy, s * (surf.call(xx, yy) + 0.008))); dU.append(Vector2(q.x, 1.0 - q.y))
	# roof number: 0.78 m across, bent over the roof's crown so it sits on the paint everywhere
	var rw := W2 - 0.16; var rs := 0.78; var rcx := (xA + xC) / 2.0 - 0.02; var NG := 8
	for j in NG:
		for i in NG:
			var cs := [Vector2(float(i) / NG, float(j) / NG), Vector2(float(i + 1) / NG, float(j) / NG), Vector2(float(i + 1) / NG, float(j + 1) / NG),
				Vector2(float(i) / NG, float(j) / NG), Vector2(float(i + 1) / NG, float(j + 1) / NG), Vector2(float(i) / NG, float(j + 1) / NG)]
			for q: Vector2 in cs:
				# u runs across the car (z), v along it (x): the digit reads left-to-right from the car's side
				var zz := (q.x - 0.5) * rs; var xx := rcx - (q.y - 0.5) * rs
				var yy := yRoof + 0.037 - 0.029 * pow(zz / rw, 2) + 0.012
				dP.append(Vector3(xx, yy, zz)); dU.append(Vector2(q.x, q.y))
	out.decal = _uv_mesh(PackedVector3Array(dP), PackedVector2Array(dU))
	var bU := []
	var bP: PackedVector3Array = curvedGlass.call(ws0.x, ws0.y, ws1.x, ws1.y, W2 - 0.14, W2 - 0.23, 1.0, 0.02, 0.0, 0.8, 0.97, bU)
	out.banner = _uv_mesh(bP, PackedVector2Array(bU))

	# ---- detachable parts (pivot at their mounting point)
	var part := func(key: String, pivot: Vector3, fill: Callable) -> void:
		var gb := Geo.Builder.new(); fill.call(gb)
		out.parts[key] = gb.build(pivot); out.home[key] = pivot
	var Wc := W2 + 0.004; var Rc := 0.3; var zc := Wc - Rc
	# the front bumper stands proud of the nose (the 80s way); the rear one sits flush with the tail
	var xFof := func(front: bool) -> float: return L2 + 0.09 if front else L2 + 0.015
	var faceX := func(z: float, front: bool) -> float: return xFof.call(front) - 0.03 * minf(1.0, pow(absf(z) / zc, 2))
	var bumperPath := func(front: bool) -> Array:
		var xEnd: float = (a if front else b) + rA + 0.08; var xF: float = xFof.call(front); var cx := xF - 0.03 - Rc; var half := []
		var xx := xEnd
		while xx < cx - 0.005:
			var t := (xx - xEnd) / (cx - xEnd); var sm := t * t * (3.0 - 2.0 * t)
			half.append(Vector2(xx, (W2 + FL * 0.6) + (Wc - (W2 + FL * 0.6)) * sm)); xx += 0.075
		for k in 8:
			var t := float(k) / 7.0 * PI / 2.0
			half.append(Vector2(cx + sin(t) * Rc, zc + cos(t) * Rc))
		var zz := zc - 0.08
		while zz > 0.02:
			half.append(Vector2(faceX.call(zz, front), zz)); zz -= 0.09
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
		var lo := 0.2 if front else 0.29
		var mid := (lo + yKit) / 2.0
		if front:
			# a proud bumper blade (0.36-0.5 m) over an air dam tucked in under it
			gb.add(sweep.call(bumperPath.call(front), [[-0.16, lo + 0.005], [-0.09, lo], [-0.075, lo + 0.012], [-0.07, 0.33], [-0.03, 0.355], [0.012, 0.37], [0.022, 0.4], [0.02, yKit], [0.008, yKit + 0.035], [-0.03, yKit + 0.045], [-0.13, yKit + 0.045]]), paint, "p")
		else:
			gb.add(sweep.call(bumperPath.call(front), [[-0.13, lo + 0.005], [-0.03, lo], [0.0, lo + 0.01], [0.016, lo + 0.045], [0.022, mid], [0.018, yKit - 0.04], [0.0, yKit - 0.008], [-0.04, yKit], [-0.13, yKit]]), paint, "p")
	var fz := func(z: float, front := true) -> float: return faceX.call(z, front) + 0.02
	part.call("bumperF", Vector3(L2, 0.32, 0), func(gb):
		bumper.call(true, gb)
		gb.box(0.03, 0.085, W2 * 0.86, fz.call(0) - 0.096, 0.25, 0, TRIM, "t")
		for k in 3: gb.box(0.012, 0.008, W2 * 0.82, fz.call(0) - 0.084, 0.227 + k * 0.024, 0, c("2c2f34"), "t")
		for s: float in [-1.0, 1.0]:
			# rectangular fog lamps out at the ends of the air dam
			var zf := s * 0.615; var zi := s * W2 * 0.74
			gb.box(0.03, 0.075, 0.17, fz.call(zf) - 0.085, 0.27, zf, TRIM, "t")
			gb.box(0.02, 0.055, 0.15, fz.call(zf) - 0.072, 0.27, zf, c("fff1c8"), "t")
			gb.box(0.012, 0.035, 0.09, fz.call(zi) + 0.003, 0.43, zi, c("ff8a1e"), "t")
		gb.box(0.03, 0.1, 0.035, fz.call(0) - 0.078, 0.25, -W2 * 0.3, c("d81e24"), "t"))
	part.call("bumperR", Vector3(-L2, 0.34, 0), func(gb):
		bumper.call(false, gb)
		gb.box(0.03, 0.06, W2 * 1.1, -fz.call(0, false) + 0.006, 0.315, 0, TRIM, "t")
		for k in range(-3, 4): gb.box(0.12, 0.05, 0.008, -fz.call(0, false) + 0.03, 0.305, k * W2 * 0.15, c("26292e"), "t")
		for s: float in [-1.0, 1.0]: gb.box(0.012, 0.028, 0.12, -fz.call(s * W2 * 0.7, false) - 0.002, 0.36, s * W2 * 0.7, c("c0262b"), "t")
		for z: float in [-W2 * 0.62, -W2 * 0.46]:
			gb.add(Geo.cylinder(0.034, 0.034, 0.16, 10), CHROME, "c", Geo.M(-fz.call(z, false) + 0.06, 0.33, z, 0, 0, PI / 2))
			gb.add(Geo.cylinder(0.025, 0.025, 0.162, 8), c("111214"), "r", Geo.M(-fz.call(z, false) + 0.06, 0.33, z, 0, 0, PI / 2))
		gb.box(0.03, 0.1, 0.035, -fz.call(0, false) - 0.012, 0.34, W2 * 0.3, c("d81e24"), "t"))
	# bonnet
	var bx0 := xws + 0.03; var bon := []
	x = bx0
	while x <= L2 - 0.07:
		var w: float = wOf.call(x) - 0.075; var y: float = yt.call(x) + crown.call(x) * 0.35; var cr: float = crown.call(x) * 0.65
		if cr == 0: cr = 0.03
		var half := [[w, y + 0.006], [w + 0.006, y + 0.016], [w * 0.55, y + cr * 0.8 + 0.01]]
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
		var wy: float = yt.call(-L2 + 0.2) + 0.09
		part.call("spoiler", Vector3(-L2 + 0.21, wy - 0.12, 0), func(gb):
			gb.add(Geo.cylinder(0.16, 0.16, W2 * 1.74, 16), paint, "p", Geo.M(-L2 + 0.18, wy, 0, PI / 2, 0, 0.08, 1, 1, 0.15))
			for s: float in [-1.0, 1.0]:
				gb.add(Geo.cyl_between(Vector3(-L2 + 0.24, wy - 0.13, s * W2 * 0.55), Vector3(-L2 + 0.2, wy, s * W2 * 0.55), 0.032, 0.026, 8), paint, "p")
				gb.add(Geo.sphere(1, 10, 6), paint, "p", Geo.M(-L2 + 0.18, wy, s * W2 * 0.87, 0, 0, 0, 0.17, 0.06, 0.03)))
	for s: float in [-1.0, 1.0]:
		# small door mirrors on the front corner of the door glass: tips ~0.9 m off the centre line
		var mz := s * (W2 - 0.1); var my: float = yt.call(xws) + 0.09; var mx := xws - 0.2
		part.call("mirrorL" if s < 0 else "mirrorR", Vector3(mx, my, mz), func(gb):
			gb.add(Geo.cyl_between(Vector3(mx + 0.02, my - 0.03, mz), Vector3(mx, my + 0.01, mz + s * 0.07), 0.014, 0.014, 6), TRIM, "t")
			gb.add(Geo.sphere(1, 10, 6), paint, "p", Geo.M(mx, my + 0.035, mz + s * 0.11, 0, 0, 0, 0.08, 0.05, 0.075))
			gb.add(Geo.circle(0.064, 10), CHROME, "c", Geo.M(mx - 0.056, my + 0.035, mz + s * 0.11, 0, -PI / 2, 0, 1, 0.68, 1)))
	# headlamps: chrome bezels + reflector bowls (part) and lens (lamp mesh)
	var lampG := Geo.cylinder(0.062, 0.062, 0.02, 14)
	for s: float in [-1.0, 1.0]:
		var key := "lightFL" if s < 0 else "lightFR"; var ly := 0.595; var lx: float = nose.call(ly) + 0.03
		part.call(key, Vector3(lx, ly, s * 0.47), func(gb):
			for zz: float in [0.385, 0.55]:
				gb.add(Geo.torus(0.07, 0.01, 4, 16), CHROME, "c", Geo.M(lx, ly, s * zz, 0, PI / 2, tilt))
				gb.add(Geo.sphere(0.066, 12, 3, 0, TAU, 0, PI / 2), CHROME, "c", Geo.M(lx - 0.012, ly, s * zz, 0, 0, PI / 2 + tilt, 1, 0.5, 1)))
		var lb := Geo.Builder.new()
		for zz: float in [0.385, 0.55]: lb.add(lampG, WHITE, "t", Geo.M(lx - 0.004, ly, s * zz, 0, 0, PI / 2 + tilt))
		out.lamps[key] = lb.build(Vector3(lx, ly, s * 0.47))
	# tail lights (lamp meshes, vertex coloured)
	for s: float in [-1.0, 1.0]:
		var key := "lightRL" if s < 0 else "lightRR"; var tb := Geo.Builder.new(); var tx := -L2 + 0.025; var ty := 0.725
		# E30: amber outboard, a broad red block, the white reversing lamp inboard; 0.31-0.745 m out, 0.15 tall
		tb.box(0.035, 0.15, 0.282, tx, ty, s * 0.541, c("d8121c"), "t")
		tb.box(0.035, 0.15, 0.063, tx + 0.004, ty, s * 0.7135, c("ff8a1e"), "t")
		tb.box(0.035, 0.15, 0.09, tx - 0.002, ty, s * 0.355, c("f4f4f4"), "t")
		for j in 3: tb.box(0.01, 0.007, 0.43, tx - 0.019, ty - 0.05 + j * 0.05, s * 0.527, c("6a0a0e"), "t")
		var piv := Vector3(-L2 + 0.02, ty, s * W2 * 0.6)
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
	# a round, fat tyre: the section is a rounded box whose tread is barely flat and whose sidewalls bulge
	# low-profile race tyre: a near-flat tread, rounded shoulders, a short sidewall down to a big rim
	var HW := 0.105   # 210 mm section: the M3's 205/55 R15, a touch fatter
	var prof := []
	for p in [[r * 0.68, -0.92], [r - 0.075, -1.0], [r - 0.032, -0.965], [r - 0.01, -0.86], [r - 0.001, -0.62], [r, -0.3], [r, 0.3], [r - 0.001, 0.62], [r - 0.01, 0.86], [r - 0.032, 0.965], [r - 0.075, 1.0], [r * 0.68, 0.92]]:
		prof.append(Vector2(p[0], p[1] * HW))
	# phones (web) get a lighter wheel: at race-camera distance a wheel is a few pixels across
	var lo := Q.low
	Geo.shift = Vector3.ZERO   # wheels, brakes and tyre text are placed on the axles by the car
	var wb := Geo.Builder.new(); var s1 := 1.0
	wb.add(Geo.lathe(prof, 20 if lo else 30), RUBBER, "r", Geo.M(0, 0, 0, PI / 2))
	wb.add(Geo.cylinder(r * 0.68, r * 0.68, 0.17, 14 if lo else 20, true), c("7d838a"), "c", Geo.M(0, 0, 0, PI / 2))
	if not lo: wb.add(Geo.cylinder(r * 0.68, r * 0.68, 0.01, 20), c("2b2e33"), "c", Geo.M(0, 0, s1 * 0.02, PI / 2))
	wb.add(Geo.torus(r * 0.665, 0.02, 5, 16 if lo else 24), c("e8ebee"), "s", Geo.M(0, 0, s1 * 0.086))
	var nsp := 5 if lo else 10
	for k in nsp:
		var t := k * TAU / float(nsp)
		for tw: float in [-0.32, 0.32]:
			wb.add(Geo.box(r * 0.5, 0.024, 0.022), c("d6dade"), "s", Geo.M(cos(t) * r * 0.36, sin(t) * r * 0.36, s1 * (0.07 + (0.006 if tw > 0 else 0.0)), 0, 0, t + tw))
	wb.add(Geo.sphere(1, 12, 6, 0, TAU, 0, PI / 2), c("e6e9ec"), "c", Geo.M(0, 0, s1 * 0.074, PI / 2, 0, 0, 0.06, 0.022, 0.06))
	if not lo:
		for k in 5:
			var t := k * TAU / 5.0
			wb.add(Geo.cylinder(0.011, 0.011, 0.03, 6), c("9da3a9"), "c", Geo.M(cos(t) * 0.04, sin(t) * 0.04, s1 * 0.094, PI / 2))
	out.wheel = wb.build()
	# white sidewall lettering: a textured disc on each sidewall (the inner one has mirrored UVs, so on the left-hand
	# wheels, which are mirrored, it reads the right way round from outside)
	var tP := []; var tU := []
	var NS := 36; var rr := r * 0.985
	var side_z := func(rad: float) -> float:
		# the sidewall's z at a radius, read off the tyre section (outer half), lifted a hair off the rubber
		for k in range(prof.size() - 1, 0, -1):
			var p0: Vector2 = prof[k]; var p1: Vector2 = prof[k - 1]
			if p0.y > 0 and ((rad <= p0.x and rad >= p1.x) or (rad >= p0.x and rad <= p1.x)) and absf(p1.x - p0.x) > 1e-5:
				return lerpf(p0.y, p1.y, (rad - p0.x) / (p1.x - p0.x)) + 0.004
		return HW * 0.92 + 0.004
	var rings_r := [r * 0.68, r * 0.74, r * 0.8, r * 0.86, r * 0.92, rr]
	for face: float in [1.0, -1.0]:
		for k in NS:
			var a0 := k * TAU / NS; var a1 := (k + 1) * TAU / NS
			for j in rings_r.size() - 1:
				var r0: float = rings_r[j]; var r1: float = rings_r[j + 1]
				var z0: float = face * side_z.call(r0); var z1: float = face * side_z.call(r1)
				var quadv := [Vector3(cos(a0) * r0, sin(a0) * r0, z0), Vector3(cos(a0) * r1, sin(a0) * r1, z1), Vector3(cos(a1) * r1, sin(a1) * r1, z1),
					Vector3(cos(a0) * r0, sin(a0) * r0, z0), Vector3(cos(a1) * r1, sin(a1) * r1, z1), Vector3(cos(a1) * r0, sin(a1) * r0, z0)]
				if face < 0: quadv = [quadv[0], quadv[2], quadv[1], quadv[3], quadv[5], quadv[4]]
				for v: Vector3 in quadv:
					tP.append(v)
					var uu := 0.5 + v.x / (2.0 * rr); var vv := 0.5 - v.y / (2.0 * rr)
					tU.append(Vector2(uu if face > 0 else 1.0 - uu, vv))
	out.tyre_text = _uv_mesh(PackedVector3Array(tP), PackedVector2Array(tU))
	var bb := Geo.Builder.new()
	bb.add(Geo.cylinder(r * 0.52, r * 0.52, 0.025, 14), c("6f747b"), "c", Geo.M(0, 0, s1 * 0.03, PI / 2))
	bb.box(0.12, 0.16, 0.06, -r * 0.34, r * 0.22, s1 * 0.05, c("d23a2a"), "t", 0, 0, 0.5)
	out.brake = bb.build()
	# low-poly shadow proxy
	Geo.shift = Vector3(aP - a, 0, 0)
	var px := Geo.Builder.new()
	# kept just inside the bodywork so it never shadows the car's own panels
	px.add(Geo.box(L2 * 2.0 - 0.45, 0.4, W2 * 2.0 - 0.22), WHITE, "t", Geo.M(0, 0.48, 0))
	px.add(Geo.box(L2 * 2.0 * 0.36, 0.42, W2 * 1.36), WHITE, "t", Geo.M(-0.15, 0.98, 0))
	out.proxy = px.build()
	Geo.shift = Vector3.ZERO
	return out

static func _uv_mesh(P: PackedVector3Array, U: PackedVector2Array) -> ArrayMesh:
	var n := P.size()
	for i in n: P[i] += Geo.shift
	var N := Geo.smooth_normals(P, 60.0)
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
