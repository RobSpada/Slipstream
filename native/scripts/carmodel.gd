class_name CarModel
extends RefCounted
## Procedural late-80s box-flared touring saloon (original design), built once per car model and shared by every
## car of that model. Paint hue, damage and glass cracks live in the material, so geometry is never duplicated.

static var _cache := {}

const TRIM := Color(0.2, 0.19, 0.23)      # soft dark plum-grey instead of black (indie polish)
const CHROME := Color(0.8, 0.79, 0.83)
const GLASS := Color(0.106, 0.149, 0.192)
const RUBBER := Color(0.29, 0.29, 0.32)   # dark grey rubber: reads as tyre, and its rounded shape shows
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
	# distance LODs (models/lod_*.bin); the plain meshes stay for splitting and merging
	m["body_lod"] = Lod.apply(m.body, spec.id + "_body"); m["wheel_lod"] = Lod.apply(m.wheel, spec.id + "_wheel")
	_cache[spec.id] = m
	return m

static func _build(sp: Dictionary) -> Dictionary:
	var L2: float = sp.len / 2.0; var W2: float = sp.wid / 2.0; var a: float = sp.wb * 0.53; var b: float = sp.wb * 0.47; var r := 0.34; var tW := W2 + 0.012
	var out := { "parts": {}, "home": {}, "lamps": {}, "wheel": null, "brake": null, "decal": null, "banner": null, "L2": L2, "W2": W2, "a": a, "b": b, "r": r }
	# body style per model, so each car is the kind of car its class says (all five used to be the same four-door
	# saloon): ws = windscreen base back from the front axle, rake = how far the screen leans back, cb / rb = top /
	# base of the rear screen from the rear axle (or "hatch": the rear screen comes down at the tail), roof height,
	# deck heights, arch flare, doors
	var ST: Dictionary = { "ws": 0.6, "rake": 0.58, "cb": 0.5, "rb": 0.05, "roof": 1.34, "bon": 0.9, "boot": 0.895, "nose": 0.765, "FL": 0.055, "doors": 4, "hatch": false, "wing": 1.0 }
	ST.merge({
		# Kestrel 1.6 - a three-door hot hatch: short bonnet, tall glasshouse, the roof running to an upright hatch
		"kestrel": { "ws": 0.52, "rake": 0.6, "cb": 0.0, "rb": 0.0, "roof": 1.37, "bon": 0.88, "boot": 0.93, "FL": 0.05, "doors": 2, "hatch": true, "wing": 0.75 },
		# Vale Sport - a two-door coupe: longer bonnet, low roof set back, a long sloping rear screen, short boot
		"vale": { "ws": 0.64, "rake": 0.62, "cb": 0.66, "rb": 0.14, "roof": 1.31, "bon": 0.885, "boot": 0.885, "FL": 0.06, "doors": 2, "bpil": 0.56, "wing": 0.85, "lamps": "slim" },
		# Strata TR - the four-door touring saloon
		"strata": {},
		# Halcyon RS - the AWD super saloon: lower, wider arches, a big wing
		"halcyon": { "FL": 0.075, "wing": 1.2, "scoop": true },
		# Apex GTR - a GT racer: very low, long nose, raked screen, a fastback running nearly to the tail, wide arches
		"apex": { "ws": 0.85, "rake": 0.78, "cb": 0.45, "rb": 0.0, "roof": 1.2, "bon": 0.8, "boot": 0.83, "nose": 0.68, "FL": 0.1, "doors": 2, "fast": true, "bpil": 0.58, "wing": 1.25, "lamps": "slim", "splitter": true },
	}.get(sp.id, {}), true)
	var rA := r + 0.055; var axles := [a, -b]; var FL: float = ST.FL
	var xws: float = a - float(ST.ws); var xA: float = xws - float(ST.rake); var xC: float = -b + float(ST.cb); var xrw: float = -b - float(ST.rb)
	if ST.hatch: xrw = -L2 + 0.16; xC = -L2 + 0.72   # (a raked hatch, not an estate's upright tailgate)
	if ST.get("fast", false): xrw = -L2 + 0.42
	# B-pillar: near mid-wheelbase with four doors; with two, one long door and the pillar well back
	var xB: float = (xA + xC) / 2.0 + 0.21 if int(ST.doors) == 4 else lerpf(xA, xC, float(ST.get("bpil", 0.6)))
	var yRoof: float = ST.roof
	var bonY: float = ST.bon; var bootY: float = ST.boot; var noseY: float = ST.nose
	var topLine := [[-L2, bootY - 0.11], [-L2 + 0.06, bootY - 0.08], [-L2 + 0.3, bootY - 0.035], [xrw, bootY], [xws, bonY], [L2 - 0.08, noseY + 0.035], [L2, noseY]]
	if xrw < -L2 + 0.32: topLine = [[-L2, bootY - 0.12], [-L2 + 0.05, bootY - 0.04], [xrw, bootY], [xws, bonY], [L2 - 0.08, noseY + 0.035], [L2, noseY]]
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
			var tf := clampf((z - d) / 0.18, 0.0, 1.0)
			f = maxf(f, tf * tf * (3.0 - 2.0 * tf))
		return f * FL
	var wOf := func(x: float) -> float:
		var e := 0.0; var k := 0.16
		if x > L2 - 0.5: e = (x - (L2 - 0.5)) / 0.5
		elif x < -L2 + 0.6: e = (-L2 + 0.6 - x) / 0.6; k = 0.19   # the tail tucks in a little more than the nose
		return W2 - k * e * e
	var yb := func(x: float) -> float: return maxf(0.3 if absf(x) > L2 - 0.22 else 0.27, archY.call(x))
	var lean := func(x: float, y: float) -> float:
		if x > L2 - 0.12: return x + (y - 0.5) * 0.12 * (x - (L2 - 0.12)) / 0.12
		# the tail panel stands upright (no lean)
		return x
	var bay0 := xws + 0.08; var bay1 := L2 - 0.17; var yBay := 0.42
	var B := Geo.Builder.new()
	var paint := WHITE

	# ---- body shell
	var rings := []; var solid := []
	# x stations: every 4.5 cm, plus a quarter-round at each end, so nose and tail corners are rolled, not cut
	var Re := 0.065; var xs_all := []; var ins := []
	for k in 6:
		var th := PI / 2.0 * (1.0 - float(k) / 5.0)
		xs_all.append(-L2 + Re * (1.0 - cos(PI / 2.0 - th))); ins.append(Re * (1.0 - cos(th)))
	var xst := -L2 + Re + 0.045
	while xst < L2 - Re - 0.02: xs_all.append(xst); ins.append(0.0); xst += 0.045
	for k in 6:
		var th := PI / 2.0 * float(k) / 5.0
		xs_all.append(L2 - Re * (1.0 - cos(PI / 2.0 - th))); ins.append(Re * (1.0 - cos(th)))
	var x := -L2
	for xi in xs_all.size():
		x = xs_all[xi]
		var w: float = wOf.call(x); var wL: float = w + flare.call(x); var yB: float = yb.call(x); var yS: float = ys.call(x); var yT: float = yt.call(x)
		var cr: float = crown.call(x); var arch: bool = inArch.call(x); var bay := x > bay0 and x < bay1
		var yIn: float = yB if arch else 0.24; var lo := yB + 0.02; var hi := yS - 0.012
		var ind := 0.006 if lo < 0.46 else 0.0
		var half := [[w - 0.26, 0.24], [w - 0.25, yIn], [wL - 0.012, yB], [wL, lo], [wL, clampf(0.47, lo, hi)], [wL - ind, clampf(0.5, lo, hi)], [wL, clampf(0.53, lo, hi)], [wL, hi],
			[w - 0.006, yS], [w - 0.03, yS + 0.045], [w - 0.07, yT - 0.03], [w - 0.11, yT - 0.004], [w - 0.1, yBay + 0.03] if bay else [w * 0.55, yT + cr * 0.8]]
		var ring := [Vector3(x, 0.24, 0)]
		for h in half: ring.append(Vector3(x, h[1], h[0]))
		ring.append(Vector3(x, yBay if bay else yT + cr, 0))
		for k in range(half.size() - 1, -1, -1): ring.append(Vector3(x, half[k][1], -half[k][0]))
		var dI: float = ins[xi]
		if dI > 0.0:
			# roll the end in: every point moves in across the section (the bottom stays put, under the bumper)
			var Kr := ring.size(); var cen := Vector2.ZERO
			for p in ring: cen += Vector2(p.y, p.z) / Kr
			var moved := []
			for k in Kr:
				var p0: Vector3 = ring[(k - 1 + Kr) % Kr]; var p1: Vector3 = ring[(k + 1) % Kr]; var pc: Vector3 = ring[k]
				var t2 := Vector2(p1.y - p0.y, p1.z - p0.z).normalized(); var nI := Vector2(-t2.y, t2.x)
				if nI.dot(cen - Vector2(pc.y, pc.z)) < 0: nI = -nI
				var dk := dI * clampf((pc.y - 0.3) / 0.12, 0.0, 1.0)
				moved.append(Vector3(pc.x, pc.y + nI.x * dk, pc.z + nI.y * dk))
			ring = moved
		var rr := []
		for p in ring: rr.append(Vector3(lean.call(p.x, p.y), p.y, p.z))
		rings.append(rr)
		if not bay: solid.append(rr)
	B.add(Geo.loft(Geo.densify(rings, 0.09, func(k, K): return k == 0 or k == K - 1 or k == 1 or k == K - 2, solid)), paint, "p")
	# ---- glasshouse
	var yTopG := func(x: float) -> float:
		if x > xA: return yt.call(xws) + (yRoof - 0.01 - yt.call(xws)) * (xws - x) / (xws - xA)
		if x < xC: return yt.call(xrw) + (yRoof - 0.01 - yt.call(xrw)) * (x - xrw) / (xC - xrw)
		return yRoof
	var gRings := []
	x = xrw - 0.02
	while x <= xws + 0.03:
		var w: float = wOf.call(x); var g0: float = yt.call(x) - 0.02; var gT: float = maxf(yTopG.call(x), g0 + 0.01); var w0 := w - 0.07; var wT := w - 0.16
		var half := [[w0, g0], [wT + 0.005, gT - 0.06], [wT - 0.02, gT - 0.022], [wT - 0.07, gT + 0.002], [wT * 0.62, gT + 0.024], [wT * 0.3, gT + 0.033]]
		var ring := [Vector3(x, g0, 0)]
		for h in half: ring.append(Vector3(x, h[1], h[0]))
		ring.append(Vector3(x, gT + 0.036, 0))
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
	# wipers: two slim arms parked along the bottom of the windscreen, lying on the glass
	for wsd: float in [-1.0, 1.0]:
		var wpts := []
		for k in 7:
			var u := lerpf(-0.86, -0.06, float(k) / 6.0) if wsd < 0 else lerpf(0.04, 0.84, float(k) / 6.0)
			wpts.append(glassPt.call(ws0.x, ws0.y, ws1.x, ws1.y, W2 - 0.14, W2 - 0.23, 1.0, 0.026, 0.0, u, 0.07 + 0.05 * absf(u)))
		for k in wpts.size() - 1: B.add(Geo.cyl_between(wpts[k], wpts[k + 1], 0.0065, 0.0065, 5), TRIM, "t")
		B.add(Geo.cyl_between(wpts[0] + Vector3(0.0, -0.004, 0.0), wpts[0] + Vector3(0.05, -0.02, 0.0), 0.011, 0.011, 6), TRIM, "t")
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
	var xQ: float = maxf(xC - 0.34, xrw + 0.1)
	var quarter := [Vector2(xB - 0.1, yt.call(xB) + 0.035), Vector2(xQ, yt.call(xQ) + 0.035), Vector2(maxf(xC + 0.02, xQ + 0.05), wTop), Vector2(xB - 0.1, wTop)]
	# a proper B-pillar: the door frame's rear upright and the pillar behind it, satin black like the frames
	var bpil := [Vector2(xB + 0.03, yt.call(xB) + 0.035), Vector2(xB - 0.1, yt.call(xB) + 0.035), Vector2(xB - 0.1, wTop), Vector2(xB + 0.03, wTop)]
	for s: float in [-1.0, 1.0]:
		B.add(sideWin.call(bpil, s, 0.008, 0.035), TRIM, "t")
		# the rear door's fixed quarter light: a slim upright frame cutting off the back corner of the rear door glass
		var xq: float = -b + rA + 0.17;   # in line with the rear door's rear edge
		if int(ST.doors) == 2 or xq < xQ + 0.04 or xq > xB - 0.12: xq = 999.0
		var yq0: float = yt.call(minf(xq, L2)) + 0.035
		var yq1: float = lerpf(yt.call(xC - 0.34) + 0.035, wTop, clampf((xq - (xC - 0.34)) / 0.36, 0, 1))
		if xq < 900.0: B.add(sideWin.call([Vector2(xq + 0.013, yq0), Vector2(xq - 0.013, yq0), Vector2(xq - 0.013, yq1), Vector2(xq + 0.013, yq1)], s, 0.016, 0.0), TRIM, "t")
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
			# the liner reaches right out to the flared lip, so no light shows through the gap on the wide-arched cars
			var lw: float = 0.24 + FL
			var lg := Geo.xform(Geo.cylinder(rA - 0.006, rA - 0.006, lw, 12, true, -PI / 2, PI), Geo.M(0, 0, 0, -PI / 2))
			B.add(lg, RUBBER, "r", Geo.M(ac, r, s * (W2 + FL - 0.008 - lw / 2.0)))
			B.add(Geo.torus(rA + 0.006, 0.014, 4, 16, PI), paint, "p", Geo.M(ac, r, s * (W2 + flare.call(ac) - 0.006)))
	# ---- front lamp panel + grille
	var tilt := -atan(0.12)
	var nose := func(y: float) -> float: return L2 + (y - 0.5) * 0.12
	var slimL: bool = ST.get("lamps", "round") == "slim"
	var pH: float = minf(0.2, noseY - 0.035 - 0.5)
	if slimL:
		# a modern face: the lamps sit in the paint, only the grille between them is black
		B.box(0.02, minf(0.15, pH), W2 * 0.78, nose.call(0.6) + 0.012, 0.6, 0, TRIM, "t", 0, 0, tilt)
	else:
		B.box(0.02, pH, (wOf.call(L2) - 0.02) * 2.0, nose.call(0.5 + pH / 2.0) + 0.012, 0.5 + pH / 2.0, 0, TRIM, "t", 0, 0, tilt)
	# grille: slim horizontal bars across the middle of the panel, in a satin surround
	var gz := W2 * 0.3
	B.add(Geo.rbox(0.012, 0.15, gz * 2.0 + 0.03, 0.008), c("4a4952"), "s", Geo.M(nose.call(0.6) + 0.02, 0.6, 0, 0, 0, tilt))
	B.add(Geo.rbox(0.014, 0.13, gz * 2.0, 0.006), c("17161b"), "t", Geo.M(nose.call(0.6) + 0.024, 0.6, 0, 0, 0, tilt))
	for gk in 5: B.add(Geo.rbox(0.01, 0.009, gz * 2.0 - 0.02, 0.004), c("6d6c76"), "s", Geo.M(nose.call(0.548 + gk * 0.026) + 0.03, 0.548 + gk * 0.026, 0, 0, 0, tilt))
	# ---- rear panel + boot shut line
	var tailY: float = minf(0.665, bootY - 0.12 - 0.08)   # (the tail lights sit below the tail's top edge on every body)
	B.box(0.02, 0.12, W2 * 0.62, -L2 - 0.004, tailY, 0, TRIM, "t")
	# ---- sides: shut lines, handles, repeaters, fuel cap, wipers, antenna, roof scoop
	# panel gaps, drawn on the skin: the side's z at a height follows the section (flat side, then the shoulder)
	var sideZ := func(px: float, py: float) -> float:
		var w: float = wOf.call(px); var wL: float = w + flare.call(px); var yS: float = ys.call(px); var yT: float = yt.call(px)
		if py <= yS - 0.012: return wL
		if py <= yS: return lerpf(wL, w - 0.006, (py - (yS - 0.012)) / 0.012)
		if py <= yS + 0.045: return lerpf(w - 0.006, w - 0.03, (py - yS) / 0.045)
		if py <= yT - 0.03: return lerpf(w - 0.03, w - 0.07, (py - yS - 0.045) / maxf(yT - 0.075 - yS, 0.01))
		return lerpf(w - 0.07, w - 0.11, clampf((py - (yT - 0.03)) / 0.026, 0, 1))
	var gap := func(pts: Array, sd: float, col: Color, wd := 0.011) -> void:
		for i in pts.size() - 1:
			var p0: Vector2 = pts[i]; var p1: Vector2 = pts[i + 1]; var m := (p0 + p1) / 2.0; var d := p1 - p0
			B.box(d.length() + wd * 0.6, wd, 0.006, m.x, m.y, sd * (sideZ.call(m.x, m.y) + 0.0015), col, "t", 0, 0, atan2(d.y, d.x))
	var GAP := c("3a3744")
	# side repeaters: little amber lenses on the front wings, just behind the arches, sitting on the skin
	for sd: float in [-1.0, 1.0]:
		var rx := a - rA - 0.11; var ry := 0.6
		B.add(Geo.rbox(0.055, 0.02, 0.012, 0.005), c("ff9a1e"), "t", Geo.M(rx, ry, sd * (sideZ.call(rx, ry) + 0.002)))
	var xFd := xws + 0.04; var xBd := xB - 0.035; var xR := -b + rA + 0.17; var xRw: float = xR
	if int(ST.doors) == 2: xR = xBd; xRw = xR   # (one long door each side)   # the rear door ends in a straight upright cut just ahead of the rear arch flare
	# shut lines are drawn by the car shader right on the paint (out.lines) - no strips or raised skins that float;
	# no door handles or repeaters either (clean flanks)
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
	out.body = B.build(Vector3.ZERO, 62.0)   # soft: shading flows round the panels instead of breaking at every facet
	out["handles"] = [xBd - 0.17, xR - 0.17, yt.call(xB) - 0.075]
	# sponsor patches: the side one low on the front door, under the roundel; the boot one only if there is a boot deck
	out["spon"] = [(xFd + xBd) / 2.0, 0.4, minf(0.4, (xFd - xBd) - 0.14), 0.1, (xrw - L2 + 0.04) / 2.0 if xrw + L2 > 0.36 else 99.0, minf(0.24, (xrw + L2) * 0.55)]
	out["fuel"] = [-b + rA * 0.2, yt.call(-b) - 0.1, 0.05]
	out["lines"] = { "doors": [xFd, xBd, xR, 1.2], "bonnet": [99.0, 99.0, 0.0], "boot": [xrw - 0.06, -L2 + 0.025, wOf.call(-L2 + 0.4) - 0.085],
		"bumpers": [99.0, -99.0, -1.0], "sill": ySk }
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
	# door roundels: a grid laid on the door skin itself (it follows the shoulder's tumblehome and any flare)
	var rdx: float = (xFd + xBd) / 2.0; var rdy := 0.64; var rds := minf(0.36, (xFd - xBd) - 0.12)
	var RG := 8
	for s: float in [-1.0, 1.0]:
		for j in RG:
			for i in RG:
				var c00 := Vector2(float(i) / RG, float(j) / RG); var c11 := Vector2(float(i + 1) / RG, float(j + 1) / RG)
				for q: Vector2 in [Vector2(c00.x, c00.y), Vector2(c11.x, c00.y), Vector2(c11.x, c11.y), Vector2(c00.x, c00.y), Vector2(c11.x, c11.y), Vector2(c00.x, c11.y)]:
					var px: float = rdx + s * (q.x - 0.5) * rds; var py: float = rdy + (q.y - 0.5) * rds
					dP.append(Vector3(px, py, s * (sideZ.call(px, py) + 0.011 + 0.0035))); dU.append(Vector2(q.x, 1.0 - q.y))
	# roof number: 0.78 m across, bent over the roof's crown so it sits on the paint everywhere
	var rw := W2 - 0.16; var rs: float = minf(0.78, minf(xA - xC - 0.06, 2.0 * rw - 0.12)); var rcx := (xA + xC) / 2.0; var NG := 8
	for j in NG:
		for i in NG:
			var cs := [Vector2(float(i) / NG, float(j) / NG), Vector2(float(i + 1) / NG, float(j) / NG), Vector2(float(i + 1) / NG, float(j + 1) / NG),
				Vector2(float(i) / NG, float(j) / NG), Vector2(float(i + 1) / NG, float(j + 1) / NG), Vector2(float(i) / NG, float(j + 1) / NG)]
			for q: Vector2 in cs:
				# u runs across the car (z), v along it (x): the digit reads left-to-right from the car's side
				var zz := (q.x - 0.5) * rs; var xx := rcx - (q.y - 0.5) * rs
				var yy := yRoof + 0.036 - 0.035 * pow(zz / rw, 2) + 0.012
				dP.append(Vector3(xx, yy, zz)); dU.append(Vector2(q.x, q.y))
	out.decal = _uv_mesh(PackedVector3Array(dP), PackedVector2Array(dU))
	var bU := []
	var bP: PackedVector3Array = curvedGlass.call(ws0.x, ws0.y, ws1.x, ws1.y, W2 - 0.14, W2 - 0.23, 1.0, 0.02, 0.0, 0.8, 0.97, bU)
	out.banner = _uv_mesh(bP, PackedVector2Array(bU))

	# ---- detachable parts (pivot at their mounting point)
	var part := func(key: String, pivot: Vector3, fill: Callable) -> void:
		var gb := Geo.Builder.new(); fill.call(gb)
		out.parts[key] = gb.build(pivot); out.home[key] = pivot
	var Wc := W2 + 0.004; var Rc := 0.36; var zc := Wc - Rc; var xF := L2 - 0.006
	var faceX := func(z: float) -> float: return xF - 0.03 * minf(1.0, pow(absf(z) / zc, 2))
	var bumperPath := func(front: bool) -> Array:
		var xEnd: float = (a if front else b) + rA + 0.035; var cx := xF - 0.03 - Rc; var half := []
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
			# t: 0 where the bumper meets the arch, 1 once it is round the corner (its ends taper into the wing)
			var dEnd: float = absf(pts[i].x - xEnd)
			res.append([sx * pts[i].x, pts[i].y, sx * -tt.y, tt.x, clampf(dEnd / 0.3, 0.0, 1.0)])
		if not front: res.reverse()   # (mirrored in x: keep the faces' winding pointing out)
		return res
	var sweep := func(path: Array, prof: Array) -> PackedVector3Array:
		var rr := []
		for p in path:
			var ring := []
			var te: float = p[4] if p.size() > 4 else 1.0; var sm: float = te * te * (3.0 - 2.0 * te)
			for q in prof:
				# at the arch the bumper's skin sinks flush with the wing and its bottom lifts to the body's, so the
				# end blends in instead of stopping in a flat cut face
				var off: float = q[0] if q[0] < 0.0 else q[0] * lerpf(0.15, 1.0, sm)
				var yy: float = q[1] if q[1] > 0.3 else lerpf(maxf(q[1], 0.27), q[1], sm)
				ring.append(Vector3(p[0] + p[2] * off, yy, p[1] + p[3] * off))
			rr.append(ring)
		return Geo.loft(rr)
	var bumper := func(front: bool, gb) -> void:
		var lo := 0.15 if front else 0.19
		gb.add(sweep.call(bumperPath.call(front), [[-0.13, lo], [-0.01, lo], [0.004, lo + 0.035], [0.01, lo + 0.09], [0.012, 0.3], [0.011, 0.38], [0.006, 0.43], [-0.004, yKit], [-0.13, yKit]]), paint, "p")
	var fz := func(z: float) -> float: return faceX.call(z) + 0.02
	part.call("bumperF", Vector3(L2, 0.32, 0), func(gb):
		bumper.call(true, gb)
		gb.box(0.03, 0.085, W2 * 0.86, fz.call(0) - 0.006, 0.245, 0, TRIM, "t")
		gb.add(Geo.rbox(0.012, 0.1, 0.46, 0.008), c("2a2c30"), "t", Geo.M(fz.call(0) + 0.004, 0.33, 0))
		gb.add(Geo.rbox(0.012, 0.086, 0.444, 0.006), c("f3f1ea"), "t", Geo.M(fz.call(0) + 0.008, 0.33, 0))
		if ST.get("splitter", false):
			# GT: a flat carbon splitter jutting out under the nose
			gb.add(Geo.rbox(0.16, 0.02, W2 * 1.72, 0.008), TRIM, "t", Geo.M(fz.call(0) - 0.03, 0.145, 0))
		for s: float in [-1.0, 1.0]:
			var zd := s * W2 * 0.66; var zf := s * W2 * 0.47; var zi := s * W2 * 0.74
			gb.add(Geo.cylinder(0.048, 0.048, 0.03, 14), TRIM, "t", Geo.M(fz.call(zd) - 0.008, 0.245, zd, 0, 0, PI / 2))
			if slimL:
				# brake-cooling intakes instead of round fog lamps
				gb.add(Geo.rbox(0.02, 0.06, 0.2, 0.012), TRIM, "t", Geo.M(fz.call(zi) - 0.004, 0.345, s * W2 * 0.68))
				continue
			gb.add(Geo.torus(0.044, 0.008, 4, 16), TRIM, "t", Geo.M(fz.call(zf) + 0.002, 0.345, zf, 0, PI / 2, 0))
			gb.add(Geo.xform(Geo.sphere(0.042, 14, 3, 0, TAU, 0, PI / 2), Geo.M(0, 0, 0, 0, 0, 0, 1, 0.3, 1)), c("f6eccb"), "s", Geo.M(fz.call(zf) - 0.002, 0.345, zf, 0, 0, -PI / 2))
		)
	part.call("bumperR", Vector3(-L2, 0.34, 0), func(gb):
		bumper.call(false, gb)
		gb.box(0.03, 0.06, W2 * 1.1, -fz.call(0) + 0.006, 0.225, 0, TRIM, "t")
		gb.add(Geo.rbox(0.012, 0.1, 0.46, 0.008), c("2a2c30"), "t", Geo.M(-fz.call(0) - 0.004, 0.33, 0))
		gb.add(Geo.rbox(0.012, 0.086, 0.444, 0.006), c("f6d23a"), "t", Geo.M(-fz.call(0) - 0.008, 0.33, 0))
		for s: float in [-1.0, 1.0]: gb.box(0.012, 0.028, 0.12, -fz.call(s * W2 * 0.7) - 0.002, 0.36, s * W2 * 0.7, c("c0262b"), "t")
		for z: float in [-W2 * 0.56]:
			gb.add(Geo.cylinder(0.045, 0.045, 0.14, 12), CHROME, "c", Geo.M(-fz.call(z) + 0.02, 0.26, z, 0, 0, PI / 2))
			gb.add(Geo.cylinder(0.033, 0.033, 0.142, 10), TRIM, "r", Geo.M(-fz.call(z) + 0.02, 0.26, z, 0, 0, PI / 2)))
	# bonnet
	var bx0 := xws + 0.03; var bon := []
	x = bx0
	while x <= L2 - 0.07:
		var w: float = wOf.call(x) - 0.112; var y: float = yt.call(x); var cr: float = crown.call(x)
		if cr == 0: cr = 0.022
		var half := [[w, y - 0.014], [w + 0.004, y + 0.006], [w - 0.03, y + 0.012], [w * 0.55, y + cr * 0.8 + 0.014]]
		var ring := [Vector3(x, y + 0.006, 0)]
		for h in half: ring.append(Vector3(x, h[1], h[0]))
		ring.append(Vector3(x, y + cr + 0.016, 0))
		for k in range(half.size() - 1, -1, -1): ring.append(Vector3(x, half[k][1], -half[k][0]))
		bon.append(ring); x += 0.075
	part.call("bonnet", Vector3(bx0, yt.call(bx0) + 0.01, 0), func(gb):
		gb.add(Geo.loft(Geo.densify(bon, 0.13, func(k, K): return false)), paint, "p")
		if ST.get("scoop", false):
			# the super saloon's intercooler scoop: a raised, open-mouthed hump in the middle of the bonnet, with two
			# slatted vents either side of it
			var sx: float = lerpf(bx0, L2, 0.36); var sy: float = yt.call(sx) + crown.call(sx) + 0.02
			gb.add(Geo.rbox(0.42, 0.07, 0.5, 0.03), paint, "p", Geo.M(sx, sy + 0.012, 0, 0, 0, -0.06))
			gb.add(Geo.rbox(0.03, 0.045, 0.4, 0.01), TRIM, "t", Geo.M(sx + 0.205, sy + 0.012, 0))
			for vz: float in [-1.0, 1.0]:
				var vx: float = lerpf(bx0, L2, 0.62)
				for k in 4: gb.add(Geo.rbox(0.025, 0.012, 0.24, 0.004), TRIM, "t", Geo.M(vx - k * 0.045, yt.call(vx) + crown.call(vx) * 0.5 + 0.018, vz * (W2 * 0.48)))
		)
	if sp.spoiler:
		# a proper rear wing: a cambered aerofoil blade on two pylons, trailing edge raised, flat end plates and a gurney lip
		var wk: float = ST.wing
		var deck: float = yt.call(-L2 + 0.2) + crown.call(-L2 + 0.2)
		var wy: float = deck + 0.2 * clampf(wk, 0.8, 1.4); var chord := 0.32 * clampf(wk, 0.8, 1.25); var span: float = W2 * minf(0.9 * wk, 0.96); var aoa := deg_to_rad(11.0)
		var xLE: float = -L2 + 0.36
		if ST.hatch:
			# a roof spoiler on the hatch's top edge
			deck = yRoof - 0.03; wy = yRoof + 0.035; chord = 0.24; span = W2 - 0.12; xLE = xC + 0.12; aoa = deg_to_rad(6.0)
		span = minf(span, wOf.call(xLE - chord * 0.5) - 0.04)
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
			var zz: float = lerpf(span, -span, k / 4.0); var ring := []
			for p2 in prof: ring.append(Vector3(p2.x, p2.y, zz))
			wingRings.append(ring)
		var teP: Vector2 = Vector2(xLE, wy) + dch * chord
		part.call("spoiler", Vector3(xLE - chord * 0.45, wy - 0.12, 0), func(gb):
			gb.add(Geo.loft(wingRings), paint, "p")
			gb.box(0.008, 0.028, span * 2.0, teP.x + 0.004, teP.y + 0.012, 0, TRIM, "t")   # gurney flap
			for sd: float in [-1.0, 1.0]:
				# end plate: a plain upright plate square to the car, level top and bottom, corners eased
				var ep := []
				var xf: float = xLE - chord * 0.06; var xr: float = teP.x + chord * 0.04; var yb2: float = wy - 0.035; var yt2: float = teP.y + 0.022; var ch := 0.022
				for q in [Vector2(xf, yb2 + ch), Vector2(xf - ch, yb2), Vector2(xr + ch, yb2), Vector2(xr, yb2 + ch), Vector2(xr, yt2 - ch), Vector2(xr + ch, yt2), Vector2(xf - ch, yt2), Vector2(xf, yt2 - ch)]:
					ep.append(q)
				# (a solid rounded plate: lofting it sideways left its faces pointing the wrong way, so it shaded black)
				gb.add(Geo.rbox(xf - xr + 0.03, yt2 - yb2, 0.014, 0.012), paint, "p", Geo.M((xf + xr) / 2.0, (yb2 + yt2) / 2.0, sd * (span + 0.005)))
				# pylon: a swept plate from the boot lid up to the blade's underside
				var pz: float = sd * span * 0.55; var ph: float = wy - 0.012 - deck
				gb.add(Geo.rbox(0.11, ph + 0.02, 0.02, 0.008), paint, "p", Geo.M(xLE - chord * 0.45, deck + ph / 2.0, pz, 0, 0, -0.18))
				gb.box(0.13, 0.012, 0.05, xLE - chord * 0.45, deck + 0.006, pz, TRIM, "t"))
	for s: float in [-1.0, 1.0]:
		# door mirror: a black sail at the front corner of the door glass, a short arm and a squared-off housing with the
		# glass on its back face
		var mz := s * (W2 - 0.05); var my: float = yt.call(xws) + 0.075; var mx := xws - 0.12
		part.call("mirrorL" if s < 0 else "mirrorR", Vector3(mx, my, mz), func(gb):
			gb.add(Geo.rbox(0.09, 0.07, 0.03, 0.012), TRIM, "t", Geo.M(mx + 0.01, my - 0.03, mz - s * 0.005, 0, 0, -0.35))
			gb.add(Geo.rbox(0.05, 0.03, 0.07, 0.01), TRIM, "t", Geo.M(mx - 0.01, my - 0.005, mz + s * 0.04))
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
	if ST.get("splitter", false):
		# GT: a flat splitter jutting out under the nose, and a slatted vent behind each front wheel
		for sd: float in [-1.0, 1.0]:
			var vx2: float = a - rA - 0.16
			for k in 3: B.box(0.13, 0.016, 0.01, vx2, 0.47 + k * 0.045, sd * (W2 + flare.call(vx2) + 0.004), TRIM, "t", 0, 0, 0.35)
	# headlamps: chrome bezels + reflector bowls (part) and lens (lamp mesh)
	var lampG := Geo.xform(Geo.sphere(0.072, 16, 4, 0, TAU, 0, PI / 2), Geo.M(0, 0, 0, 0, 0, 0, 1, 0.22, 1))   # a shallow domed lens
	var slim: bool = ST.get("lamps", "round") == "slim"
	for s: float in [-1.0, 1.0]:
		var key := "lightFL" if s < 0 else "lightFR"; var ly := 0.605; var lx: float = nose.call(ly) + 0.03
		if slim:
			# rectangular lamps: one wide lens a side in a black surround, a chrome reflector behind (GT, coupe)
			part.call(key, Vector3(lx, ly, s * W2 * 0.62), func(gb):
				gb.add(Geo.rbox(0.03, 0.1, W2 * 0.5, 0.012), TRIM, "t", Geo.M(lx - 0.004, ly, s * W2 * 0.62, 0, 0, tilt))
				gb.add(Geo.rbox(0.02, 0.078, W2 * 0.46, 0.01), CHROME, "c", Geo.M(lx - 0.01, ly, s * W2 * 0.62, 0, 0, tilt)))
			var lbs := Geo.Builder.new()
			lbs.add(Geo.rbox(0.016, 0.076, W2 * 0.44, 0.012), c("dfe6ee"), "t", Geo.M(lx + 0.008, ly, s * W2 * 0.62, 0, 0, tilt))
			for zz: float in [0.5, 0.74]: lbs.add(Geo.rbox(0.01, 0.03, 0.06, 0.008), WHITE, "t", Geo.M(lx + 0.016, ly, s * W2 * zz, 0, 0, tilt))
			out.lamps[key] = lbs.build(Vector3(lx, ly, s * W2 * 0.62))
			continue
		part.call(key, Vector3(lx, ly, s * W2 * 0.62), func(gb):
			for zz: float in [0.47, 0.77]:
				gb.add(Geo.torus(0.079, 0.011, 6, 20), TRIM, "t", Geo.M(lx, ly, s * W2 * zz, 0, PI / 2, tilt))
				gb.add(Geo.sphere(0.075, 12, 3, 0, TAU, 0, PI / 2), CHROME, "c", Geo.M(lx - 0.012, ly, s * W2 * zz, 0, 0, PI / 2 + tilt, 1, 0.5, 1)))
		var lb := Geo.Builder.new()
		for zz: float in [0.47, 0.77]:
			# a clear domed lens over the chrome bowl, with the bulb's bright cap in the middle
			lb.add(lampG, c("dfe6ee"), "t", Geo.M(lx - 0.006, ly, s * W2 * zz, 0, 0, -PI / 2 + tilt))
			lb.add(Geo.xform(Geo.sphere(0.022, 10, 3, 0, TAU, 0, PI / 2), Geo.M(0, 0, 0, 0, 0, 0, 1, 0.6, 1)), WHITE, "t", Geo.M(lx + 0.004, ly, s * W2 * zz, 0, 0, -PI / 2 + tilt))
		out.lamps[key] = lb.build(Vector3(lx, ly, s * W2 * 0.62))
	# tail lights (lamp meshes, vertex coloured)
	for s: float in [-1.0, 1.0]:
		var key := "lightRL" if s < 0 else "lightRR"; var tb := Geo.Builder.new(); var tx := -L2 - 0.009; var ty := tailY
		# laid out inside the tail panel (it tucks in and rolls round at the corners): reverse, red, amber outboard
		var z0: float = W2 * 0.17; var z1: float = wOf.call(-L2) - 0.075; var zl := func(f: float) -> float: return lerpf(z0, z1, f)
		tb.add(Geo.rbox(0.03, 0.136, z1 - z0 + 0.02, 0.012), c("1d1c22"), "t", Geo.M(tx + 0.006, ty, s * zl.call(0.5)))
		tb.add(Geo.rbox(0.035, 0.118, (z1 - z0) * 0.6, 0.012), c("d8121c"), "t", Geo.M(tx, ty, s * zl.call(0.48)))
		tb.add(Geo.rbox(0.035, 0.118, (z1 - z0) * 0.18, 0.012), c("ff8a1e"), "t", Geo.M(tx + 0.004, ty, s * zl.call(0.89)))
		tb.add(Geo.rbox(0.035, 0.118, (z1 - z0) * 0.15, 0.012), c("f4f4f4"), "t", Geo.M(tx - 0.002, ty, s * zl.call(0.08)))
		for j in 3: tb.box(0.01, 0.007, (z1 - z0) * 0.92, tx - 0.019, ty - 0.04 + j * 0.04, s * zl.call(0.5), c("6a0a0e"), "t")
		var piv := Vector3(-L2 - 0.014, ty, s * zl.call(0.5))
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
	# ---- the cabin (seen only once the glass is gone - a car that has burnt out): floor pan and tunnel, two bucket
	# seats, the dash and the wheel, the roll cage
	var CAGE := c("9097a0"); var SEAT := c("26282c"); var FLOOR := c("4a4e54")
	var cx0 := xws - 0.08; var cx1 := xC - 0.1
	Mx.box(cx0 - cx1, 0.04, (W2 - 0.1) * 2.0, (cx0 + cx1) / 2.0, 0.27, 0, FLOOR, "m")
	Mx.box(cx0 - cx1, 0.15, 0.26, (cx0 + cx1) / 2.0, 0.35, 0, FLOOR, "m")
	Mx.box(0.06, 0.5, (W2 - 0.12) * 2.0, cx0 + 0.02, 0.52, 0, FLOOR, "m")                     # firewall
	Mx.box(0.26, 0.17, (W2 - 0.16) * 2.0, cx0 - 0.15, 0.74, 0, DARK, "t")                    # dash
	var csx := xws - 0.82
	for sz: float in [-1.0, 1.0]:
		var czc := sz * W2 * 0.46
		Mx.add(Geo.rbox(0.46, 0.1, 0.44, 0.04), SEAT, "t", Geo.M(csx, 0.4, czc))                  # cushion
		Mx.add(Geo.rbox(0.1, 0.62, 0.44, 0.04), SEAT, "t", Geo.M(csx - 0.26, 0.7, czc, 0, 0, 0.22))   # back
		Mx.add(Geo.rbox(0.07, 0.42, 0.06, 0.02), SEAT, "t", Geo.M(csx - 0.24, 0.66, czc + 0.21 * sign(czc), 0, 0, 0.22))   # side bolster
		Mx.add(Geo.rbox(0.07, 0.42, 0.06, 0.02), SEAT, "t", Geo.M(csx - 0.24, 0.66, czc - 0.21 * sign(czc), 0, 0, 0.22))
	var cdz := -W2 * 0.46
	var col0 := Vector3(cx0 - 0.12, 0.74, cdz); var col1 := Vector3(cx0 - 0.42, 0.7, cdz)
	Mx.add(Geo.cyl_between(col0, col1, 0.025), DARK, "m")
	Mx.add(Geo.torus(0.17, 0.018, 5, 18), DARK, "t", Geo.M(col1.x - 0.01, col1.y, cdz, 0, 0, PI / 2 - 0.45))
	Mx.add(Geo.cyl_between(col1 + Vector3(0, -0.15, 0), col1 + Vector3(0, 0.15, 0), 0.012), DARK, "m")
	# cage: main hoop behind the seats, A-pillar bars, roof bars, door bars and the hoop diagonal
	var chx := csx - 0.5; var cy0 := 0.3; var cyt := yRoof - 0.1; var ccz := W2 - 0.2
	var ctr := 0.022
	for sz: float in [-1.0, 1.0]:
		var cz2 := sz * ccz
		Mx.add(Geo.cyl_between(Vector3(chx, cy0, cz2), Vector3(chx, cyt, cz2 * 0.92), ctr), CAGE, "c")
		Mx.add(Geo.cyl_between(Vector3(cx0 - 0.08, 0.76, cz2), Vector3(csx + 0.2, cyt, cz2 * 0.9), ctr), CAGE, "c")
		Mx.add(Geo.cyl_between(Vector3(csx + 0.2, cyt, cz2 * 0.9), Vector3(chx, cyt, cz2 * 0.92), ctr), CAGE, "c")
		Mx.add(Geo.cyl_between(Vector3(cx0 - 0.08, 0.76, cz2), Vector3(cx0 - 0.08, cy0, cz2), ctr), CAGE, "c")
		Mx.add(Geo.cyl_between(Vector3(cx0 - 0.08, 0.36, cz2), Vector3(chx, 0.62, cz2), ctr), CAGE, "c")      # door bars, an X
		Mx.add(Geo.cyl_between(Vector3(cx0 - 0.08, 0.62, cz2), Vector3(chx, 0.36, cz2), ctr), CAGE, "c")
		Mx.add(Geo.cyl_between(Vector3(chx, cyt, cz2 * 0.92), Vector3(cx1 + 0.15, 0.5, cz2 * 0.85), ctr), CAGE, "c")   # back stays
	Mx.add(Geo.cyl_between(Vector3(chx, cyt, -ccz * 0.92), Vector3(chx, cyt, ccz * 0.92), ctr), CAGE, "c")
	Mx.add(Geo.cyl_between(Vector3(chx, cy0, ccz), Vector3(chx, cyt, -ccz * 0.92), ctr), CAGE, "c")
	Mx.add(Geo.cyl_between(Vector3(csx + 0.2, cyt, -ccz * 0.9), Vector3(csx + 0.2, cyt, ccz * 0.9), ctr), CAGE, "c")
	Mx.box(0.4, 0.3, 0.6, cx1 + 0.3, 0.45, 0, DARK, "t")                                     # fuel cell
	out.mech = Mx.build()

	# ---- wheel (spinning part) and brake (disc + caliper, steers but does not spin); built for the right side,
	# mirrored by scaling for the left. Outer face is +z.
	var lo := Q.low
	var SEG := 18 if lo else 30
	var wb := Geo.Builder.new()
	# tyre: a proper section - bead, a sidewall that bulges a touch, a rounded shoulder and a flat tread with two
	# shallow circumferential grooves
	var tw := 0.145; var rT := r; var rB := r * 0.675
	var tp := [[rB, -tw + 0.012], [rB + 0.012, -tw], [rB + 0.035, -tw - 0.004], [r * 0.80, -tw - 0.006], [r * 0.88, -tw + 0.002]]
	for k in 5:
		var th := PI / 2.0 * (k + 1) / 5.0
		tp.append([r * 0.88 + (rT - r * 0.88) * sin(th), -(tw - 0.03) - 0.03 * cos(th) + 0.0])
	tp.append_array([[rT, -0.07], [rT - 0.006, -0.064], [rT - 0.006, -0.05], [rT, -0.044], [rT, 0.044], [rT - 0.006, 0.05], [rT - 0.006, 0.064], [rT, 0.07]])
	var tq := []
	for k in range(4, -1, -1):
		var th := PI / 2.0 * (k + 1) / 5.0
		tq.append([r * 0.88 + (rT - r * 0.88) * sin(th), (tw - 0.03) + 0.03 * cos(th)])
	tp.append_array(tq)
	tp.append_array([[r * 0.88, tw - 0.002], [r * 0.80, tw + 0.006], [rB + 0.035, tw + 0.004], [rB + 0.012, tw], [rB, tw - 0.012]])
	var prof := []
	for q in tp: prof.append(Vector2(q[0], q[1]))
	wb.add(Geo.lathe(prof, SEG), RUBBER, "r", Geo.M(0, 0, 0, PI / 2))
	# rim: a polished stepped lip, a dark barrel behind the spokes, a bead seat at the back
	var R := r * 0.665
	var rp := [[R * 0.94, -0.115], [R, -0.112], [R * 1.012, -0.1], [R * 0.96, -0.09], [R * 0.9, -0.06], [R * 0.9, 0.05], [R * 0.93, 0.075],
		[R * 0.975, 0.088], [R * 1.0, 0.1], [R * 1.035, 0.108], [R * 1.03, 0.118], [R * 0.985, 0.121], [R * 0.95, 0.117], [R * 0.925, 0.106]]
	var barrel := []; var lip := []
	for i in rp.size():
		var v := Vector2(rp[i][0], rp[i][1])
		if i <= 6: barrel.append(v)
		if i >= 6: lip.append(v)
	wb.add(Geo.lathe(barrel, SEG), c("2c2f35"), "t", Geo.M(0, 0, 0, PI / 2))
	wb.add(Geo.lathe(lip, SEG), c("eef1f4"), "s", Geo.M(0, 0, 0, PI / 2))
	# the face: the design depends on the car
	var style_id: String = sp.get("rimstyle", {"kestrel": "five", "vale": "six", "strata": "multi", "halcyon": "mesh", "apex": "y5"}.get(sp.id, "five"))
	var FACE := c("e4e8ec")
	# a spoke: lofted from the hub out to the lip, tapering, rounded on top, dished (deeper at the hub)
	var spoke := func(ang: float, r0: float, r1: float, w0: float, w1: float, th: float, z0: float, z1: float, twist := 0.0) -> PackedVector3Array:
		var NR := 4 if lo else 6
		var srings := []
		for j in NR + 1:
			var t := float(j) / NR
			var rr0 := lerpf(r0, r1, t); var ww := lerpf(w0, w1, t) * 0.5; var zz := lerpf(z0, z1, pow(t, 0.7))
			var a2 := ang + twist * t
			var dr := Vector2(cos(a2), sin(a2)); var dt := Vector2(-sin(a2), cos(a2))
			var cen := dr * rr0
			var sec := [[-ww, -th], [ww, -th], [ww, -th * 0.2], [ww * 0.75, th * 0.6], [ww * 0.35, th], [-ww * 0.35, th], [-ww * 0.75, th * 0.6], [-ww, -th * 0.2]]
			var sring := []
			for q in sec:
				var pp: Vector2 = cen + dt * float(q[0])
				sring.append(Vector3(pp.x, pp.y, zz + float(q[1])))
			srings.append(sring)
		return Geo.loft(srings)
	var hubR := R * 0.3
	match style_id:
		"five":
			for k in 5: wb.add(spoke.call(k * TAU / 5.0, hubR * 0.8, R * 0.95, 0.075, 0.052, 0.016, 0.07, 0.102), FACE, "k")
		"six":
			# six split spokes: pairs either side of each line
			for k in 6:
				for sd in [-1.0, 1.0]: wb.add(spoke.call(k * TAU / 6.0 + sd * 0.07, hubR * 0.85, R * 0.93, 0.03, 0.026, 0.011, 0.07, 0.1, sd * 0.08), FACE, "k")
		"multi":
			for k in 10: wb.add(spoke.call(k * TAU / 10.0, hubR * 0.85, R * 0.93, 0.034, 0.024, 0.01, 0.074, 0.1), FACE, "k")
		"mesh":
			# cross-spoke mesh: two sets of thin spokes twisting opposite ways, over a flat outer ring
			for k in 10:
				for sd in [-1.0, 1.0]: wb.add(spoke.call(k * TAU / 10.0, hubR * 0.9, R * 0.93, 0.02, 0.018, 0.009, 0.078, 0.1, sd * 0.22), FACE, "k")
			wb.add(Geo.torus(R * 0.62, 0.008, 4, SEG), FACE, "k", Geo.M(0, 0, 0.09))
		"y5":
			# five Y spokes: each forks in two toward the rim
			for k in 5:
				var a0 := k * TAU / 5.0
				wb.add(spoke.call(a0, hubR * 0.8, R * 0.55, 0.06, 0.05, 0.012, 0.072, 0.088), FACE, "k")
				for sd in [-1.0, 1.0]: wb.add(spoke.call(a0 + sd * 0.1, R * 0.5, R * 0.93, 0.03, 0.026, 0.011, 0.087, 0.1, sd * 0.12), FACE, "k")
	# hub: a raised boss, five lug nuts on a ring, a centre cap with a coloured ring
	# (a lathed boss: its face rounds over, so it catches the light like the spokes do)
	var hp := [Vector2(hubR * 1.1, 0.064), Vector2(hubR * 1.06, 0.08), Vector2(hubR * 0.98, 0.088), Vector2(hubR * 0.85, 0.091), Vector2(hubR * 0.55, 0.092), Vector2(0.001, 0.092)]
	wb.add(Geo.lathe(hp, SEG), FACE, "k", Geo.M(0, 0, 0, PI / 2))
	for k in 5:
		var t := k * TAU / 5.0 + PI / 5.0
		wb.add(Geo.cylinder(0.0105, 0.0105, 0.016, 6), c("c9ced4"), "c", Geo.M(cos(t) * hubR * 0.66, sin(t) * hubR * 0.66, 0.094, PI / 2))
		wb.add(Geo.cylinder(0.006, 0.006, 0.0172, 8), c("2a2c30"), "t", Geo.M(cos(t) * hubR * 0.66, sin(t) * hubR * 0.66, 0.094, PI / 2))
	wb.add(Geo.sphere(hubR * 0.42, 12 if lo else 16, 4, 0, TAU, 0, PI / 2), c("e9ecef"), "k", Geo.M(0, 0, 0.09, PI / 2, 0, 0, 1, 1, 0.35))
	wb.add(Geo.torus(hubR * 0.44, 0.004, 3, 16), c("c80adc"), "t", Geo.M(0, 0, 0.094))
	# valve stem on the barrel's edge
	wb.add(Geo.cylinder(0.004, 0.005, 0.02, 6), c("2a2c30"), "t", Geo.M(R * 0.87 * cos(0.3), R * 0.87 * sin(0.3), 0.1, PI / 2))
	out.wheel = wb.build()
	# white sidewall lettering: a textured ring on each sidewall. The left-hand wheels are mirrored (scaled), so
	# they get their own copy with the lettering flipped back (tyre_text_l): it reads the right way round from
	# outside on every corner
	var NS := 36; var rr := r * 0.87
	for flip in [false, true]:
		var tP := []; var tU := []
		for face: float in [1.0, -1.0]:
			var zf := face * (tw + 0.0072)
			for k in NS:
				var a0 := k * TAU / NS; var a1 := (k + 1) * TAU / NS
				for q in [[0.0, 0.0], [rr, a0], [rr, a1]]:
					var v := Vector3(cos(q[1]) * q[0], sin(q[1]) * q[0], zf); tP.append(v)
					var uu := 0.5 + v.x / (2.0 * rr); var vv := 0.5 - v.y / (2.0 * rr)
					var mirror: bool = (face < 0) != bool(flip)
					tU.append(Vector2(1.0 - uu if mirror else uu, vv))
		out["tyre_text_l" if flip else "tyre_text"] = _uv_mesh(PackedVector3Array(tP), PackedVector2Array(tU))
	var bb := Geo.Builder.new()
	# behind it all a dark dust shield and hub carrier, so the wheel never looks hollow
	bb.add(Geo.cylinder(R * 0.95, R * 0.95, 0.01, SEG), c("1b1d21"), "t", Geo.M(0, 0, -0.03, PI / 2))
	bb.add(Geo.cylinder(r * 0.2, r * 0.26, 0.05, 12), c("2a2d32"), "t", Geo.M(0, 0, 0.0, PI / 2))
	# vented, cross-drilled disc: two faces with a dark vent between, a machined friction ring, a dark hat
	for zz: float in [0.022, 0.05]: bb.add(Geo.cylinder(R * 0.86, R * 0.86, 0.012, SEG), c("8f959c"), "c", Geo.M(0, 0, zz, PI / 2))
	bb.add(Geo.cylinder(R * 0.83, R * 0.83, 0.018, SEG), c("2a2c30"), "t", Geo.M(0, 0, 0.036, PI / 2))
	bb.add(Geo.torus(R * 0.68, 0.016, 3, SEG), c("b9bfc6"), "c", Geo.M(0, 0, 0.057))
	if not lo:
		for k in 24:
			var t := k * TAU / 24.0; var rd := R * (0.58 if k % 2 == 0 else 0.74)
			bb.add(Geo.cylinder(0.006, 0.006, 0.004, 6), c("2a2c30"), "t", Geo.M(cos(t) * rd, sin(t) * rd, 0.0565, PI / 2))
	bb.add(Geo.cylinder(R * 0.4, R * 0.4, 0.03, 16), c("4b4f56"), "c", Geo.M(0, 0, 0.07, PI / 2))
	# four-pot caliper hugging the top-rear of the disc: a rounded body with its bridge over the disc edge
	var ca := 0.75; var cr2 := R * 0.7
	var cpos := Vector2(cos(PI - ca), sin(PI - ca)) * cr2; var crot := -ca + PI / 2
	bb.add(Geo.rbox(0.2, 0.075, 0.05, 0.02), c("d23a2a"), "t", Geo.M(cpos.x, cpos.y, 0.068, 0, 0, crot))
	bb.add(Geo.rbox(0.2, 0.075, 0.035, 0.015), c("d23a2a"), "t", Geo.M(cpos.x, cpos.y, 0.0, 0, 0, crot))
	bb.add(Geo.rbox(0.16, 0.04, 0.1, 0.015), c("b52a22"), "t", Geo.M(cpos.x + cos(PI - ca) * 0.045, cpos.y + sin(PI - ca) * 0.045, 0.035, 0, 0, crot))
	bb.box(0.11, 0.016, 0.003, cpos.x, cpos.y, 0.094, c("f4f4f4"), "t", 0, 0, crot)
	out.brake = bb.build()
	# low-poly shadow proxy
	var px := Geo.Builder.new()
	# kept just inside the bodywork so it never shadows the car's own panels
	# rounded, like the car: a soft pebble for the body and a smaller one for the cabin (no box corners in the shadow)
	var pebble := func(cx: float, hl: float, hw: float, y0: float, y1: float, rc: float) -> PackedVector3Array:
		var prs := []; var pb_NY := 6; var pb_NA := 28
		for pb_j in pb_NY + 1:
			var tj := float(pb_j) / pb_NY
			var pb_sh := sqrt(maxf(0.0, 1.0 - pow(maxf(0.0, tj - 0.45) / 0.55, 2.0)))   # the top rounds over
			var pb_yy := lerpf(y0, y1, tj); var prg := []
			var pb_ex := maxf(0.02, hl * (0.7 + 0.3 * pb_sh)); var pb_ez := maxf(0.02, hw * (0.7 + 0.3 * pb_sh)); var rq := minf(rc, minf(pb_ex, pb_ez))
			if pb_j == pb_NY: pb_ex = 0.02; pb_ez = 0.02; rq = 0.01
			for pb_k in pb_NA:
				var pb_ang := TAU * float(pb_k) / pb_NA
				var pb_dx := cos(pb_ang); var pb_dz := sin(pb_ang)
				# rounded rectangle: corner circles of radius rq inside the box
				var pb_qx := clampf(pb_dx * 10.0, -1.0, 1.0) * (pb_ex - rq) + pb_dx * rq; var pb_qz := clampf(pb_dz * 10.0, -1.0, 1.0) * (pb_ez - rq) + pb_dz * rq
				prg.append(Vector3(cx + pb_qx, pb_yy, -pb_qz))
			prs.append(prg)
		return Geo.loft(prs)
	px.add(pebble.call(0.0, L2 - 0.12, W2 - 0.06, 0.26, 0.8, 0.6), WHITE, "t")
	px.add(pebble.call(-0.15, L2 * 0.4, W2 * 0.74, 0.74, 1.3, 0.45), WHITE, "t")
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
