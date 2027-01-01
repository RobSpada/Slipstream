class_name Props
extends RefCounted
## Trackside props (rocks, bushes, cacti, palms, pines, containers, tyre stacks, parasols...). Every kind a circuit
## uses is merged into ONE mesh; each instance of a MultiMesh says which kind it is (custom data) and the vertex
## shader (props.gdshader) folds every other kind's vertices away to nothing. So a whole stretch of dressed
## trackside, whatever the mix, is a single draw call. UV2 = (kind, sway weight).

const KINDS := ["rock", "bush", "cactus", "palm", "pine", "container", "tyres", "parasol", "scrub", "lamp", "cone",
	"cypress", "stonepine", "hay", "boulder"]
## footprint radius (m) and whether it's tall (kept a few metres back from the barrier so it can't hide a car)
const SIZE := { "rock": [1.4, false], "bush": [1.6, false], "cactus": [1.2, false], "palm": [2.5, true], "pine": [2.2, true],
	"container": [3.4, false], "tyres": [1.3, false], "parasol": [1.6, false], "scrub": [1.0, false], "lamp": [0.8, true],
	"cone": [0.9, false], "cypress": [1.2, true], "stonepine": [3.6, true], "hay": [1.0, false], "boulder": [4.0, true] }

static var _mat: ShaderMaterial

static func material() -> ShaderMaterial:
	if _mat == null:
		_mat = ShaderMaterial.new(); _mat.shader = preload("res://shaders/props.gdshader")
	return _mat

## a deterministic wobble, so shared corners of a welded mesh move together (no cracks)
static func _jit(p: Vector3, k: float) -> Vector3:
	var h := sin(p.x * 12.9898 + p.y * 78.233 + p.z * 37.719) * 43758.5453
	var h2 := sin(p.x * 39.346 + p.y * 11.135 + p.z * 83.155) * 24634.6345
	return p * (1.0 + (fposmod(h, 1.0) - 0.5) * k) + Vector3(0, (fposmod(h2, 1.0) - 0.5) * k * 0.3, 0)

static func _lumpy(tris: PackedVector3Array, k: float) -> PackedVector3Array:
	var o := PackedVector3Array(); o.resize(tris.size())
	for i in tris.size(): o[i] = _jit(tris[i], k)
	return o

## one tier of conifer branches: a cone whose rim is a ring of n long drooping branch tips with shorter ones
## between, so it's ragged and star-shaped instead of a smooth cone (apex at y = h, rim at y = 0)
static func _tier(r: float, h: float, n: int, droop: float, rot: float) -> PackedVector3Array:
	var o := PackedVector3Array()
	var rim := []
	for i in n * 2:
		var a := rot + TAU * i / (n * 2)
		var long := i % 2 == 0
		var jit := sin(i * 12.9898 + rot * 7.0) * 0.12
		var rr := r * ((1.0 + jit) if long else 0.6)
		rim.append(Vector3(rr * sin(a), -droop if long else 0.1, rr * cos(a)))
	var top := Vector3(0, h, 0); var bot := Vector3(0, 0.15, 0)
	for i in n * 2:
		var p0: Vector3 = rim[i]; var p1: Vector3 = rim[(i + 1) % (n * 2)]
		o.append(top); o.append(p0); o.append(p1)
		o.append(p1); o.append(p0); o.append(bot)
	return o

## one leafy clump: a lumpy sphere shaded by height - dark underneath where the crown shades itself, bright on
## top where the sun lands - so a tree has volume from above instead of reading as a flat disc
static func _clump(b: Geo.Builder, c: Vector3, sc: Vector3, col: Color) -> void:
	var n0 := b.pos.size()
	b.add(_lumpy(Geo.sphere(1.0, 12, 8), 0.16), col, "t", Geo.M(c.x, c.y, c.z, 0, sin(c.x * 3.1) * 3.0, 0, sc.x, sc.y, sc.z))
	for i in range(n0, b.pos.size()):
		var t := clampf((b.pos[i].y - (c.y - sc.y)) / (2.0 * sc.y), 0.0, 1.0)
		b.col[i] = col * lerpf(0.5, 1.18, t); b.col[i].a = 1.0

## build one kind into a Geo.Builder. biome tweaks colours (desert rocks are red, alpine ones carry snow)
static func _kind(b: Geo.Builder, kind: String, biome: String) -> void:
	match kind:
		"rock", "boulder":
			var rc := Color.html({ "desert": "b9774c", "alpine": "8e939c", "forest": "7d806f", "coast": "a59c8c", "isle": "a59c8c" }.get(biome, "9a958a"))
			var r := _lumpy(Geo.sphere(1.0, 10, 7), 0.2)
			b.add(r, rc, "t", Geo.M(0, 0.4, 0, 0, 0, 0, 1.35, 0.8, 1.0))
			b.add(_lumpy(Geo.sphere(0.62, 8, 6), 0.16), rc * 0.88, "t", Geo.M(0.95, 0.25, 0.45, 0, 0.6, 0, 1.2, 0.75, 1.0))
			if biome == "alpine":
				b.add(Geo.sphere(1.04, 10, 3, 0.0, TAU, 0.0, 0.75), Color.html("f4f8ff"), "t", Geo.M(0, 0.47, 0, 0, 0, 0, 1.35, 0.8, 1.0))
			if biome == "desert":
				b.add(_lumpy(Geo.sphere(0.5, 6, 4), 0.18), rc * 1.08, "t", Geo.M(-1.0, 0.15, -0.5, 0, 0, 0, 1.1, 0.6, 1.0))
		"bush":
			var g1 := Color.html({ "desert": "8d9a4a", "tropic": "2f9a44", "isle": "3aa54d" }.get(biome, "4b9a3c")); var g2 := g1 * 0.82
			b.add(_lumpy(Geo.sphere(0.95, 10, 7), 0.08), g1, "t", Geo.M(0, 0.75, 0))
			b.add(_lumpy(Geo.sphere(0.75, 7, 5), 0.08), g2, "t", Geo.M(0.85, 0.55, 0.3))
			b.add(_lumpy(Geo.sphere(0.7, 7, 5), 0.08), g1 * 1.08, "t", Geo.M(-0.55, 0.5, 0.7))
			if biome in ["park", "italy", "tropic"]:
				for k in 5:
					var a := k * 1.3
					b.add(Geo.sphere(0.13, 4, 3), Color.html(["ff5c8a", "ffd23a", "ffffff", "ff7a3a", "c070ff"][k]), "t", Geo.M(cos(a) * 0.7, 1.35 + sin(k) * 0.15, sin(a) * 0.6))
		"scrub":
			var sc := Color.html("9a9152")
			b.add(_lumpy(Geo.sphere(0.6, 7, 4), 0.2), sc, "t", Geo.M(0, 0.32, 0, 0, 0, 0, 1.0, 0.6, 1.0))
			b.add(_lumpy(Geo.sphere(0.45, 6, 4), 0.2), sc * 0.85, "t", Geo.M(0.6, 0.22, 0.3, 0, 0, 0, 1.0, 0.6, 1.0))
		"cactus":
			var cg := Color.html("4f9a52"); var cd := cg * 0.85
			b.add(Geo.cylinder(0.32, 0.36, 3.0, 8, true), cg, "t", Geo.M(0, 1.5, 0))
			b.add(Geo.sphere(0.32, 8, 4, 0, TAU, 0, PI / 2), cg, "t", Geo.M(0, 3.0, 0))
			for s in [[-1.0, 1.2, 0.9], [1.0, 1.7, 0.7]]:
				var sx: float = s[0]; var y0: float = s[1]; var hh: float = s[2]
				b.add(Geo.cyl_between(Vector3(0, y0, 0), Vector3(sx * 0.75, y0, 0), 0.2, 0.2, 7), cd)
				b.add(Geo.cylinder(0.21, 0.21, hh, 7, true), cd, "t", Geo.M(sx * 0.75, y0 + hh / 2 - 0.05, 0))
				b.add(Geo.sphere(0.21, 7, 3, 0, TAU, 0, PI / 2), cd, "t", Geo.M(sx * 0.75, y0 + hh - 0.05, 0))
				b.add(Geo.sphere(0.2, 7, 4), cd, "t", Geo.M(sx * 0.75, y0, 0))
			b.add(Geo.sphere(0.12, 5, 3), Color.html("ff5c8a"), "t", Geo.M(0.08, 3.28, 0.05))
		"palm":
			var tc := Color.html("a07a52"); var lc := Color.html({ "desert": "6f9a3c" }.get(biome, "3fa34a"))
			var pts := [Vector3(0, 0, 0), Vector3(0.25, 1.8, 0), Vector3(0.7, 3.6, 0), Vector3(1.35, 5.3, 0), Vector3(2.0, 6.6, 0)]
			for k in 4:
				b.add(Geo.cyl_between(pts[k], pts[k + 1], 0.3 - k * 0.04, 0.27 - k * 0.04, 7), tc * (1.0 - k * 0.04))
			var top: Vector3 = pts[4]
			for k in 7:
				var a := k * TAU / 7 + 0.3
				var d := Vector3(cos(a), 0, sin(a))
				var p1 := top + d * 1.4 + Vector3(0, 0.55, 0); var p2 := top + d * 2.9 + Vector3(0, -0.35, 0)
				for seg in [[top, p1, 0.32], [p1, p2, 0.26]]:
					var q0: Vector3 = seg[0]; var q1: Vector3 = seg[1]; var w: float = seg[2]
					var side := d.cross(Vector3.UP).normalized() * w
					var tip := (q1 - q0) * 0.04
					var leaf := PackedVector3Array([q0 - side, q1 - side * 0.6 + tip, q1 + side * 0.6 + tip, q0 - side, q1 + side * 0.6 + tip, q0 + side])
					b.add(leaf, lc * (0.92 + (k % 3) * 0.06))
					b.add(PackedVector3Array([leaf[0], leaf[2], leaf[1], leaf[3], leaf[5], leaf[4]]), lc * 0.8)
			for k in 3:
				b.add(Geo.sphere(0.2, 5, 3), Color.html("6a4a2a"), "t", Geo.M(top.x + cos(k * 2.1) * 0.25, top.y - 0.25, sin(k * 2.1) * 0.25))
		"pine":
			# a real conifer: five or six tiers of drooping, ragged branches (star-shaped from above, every tier
			# turned a little), darkest at the bottom where the tree shades itself, a spike at the top
			var pc := Color.html({ "alpine": "21462f", "forest": "1f4429" }.get(biome, "28502f"))
			b.add(Geo.cylinder(0.16, 0.26, 1.6, 6, true), Color.html("5a3d28"), "t", Geo.M(0, 0.8, 0))
			var tiers := 6
			for k in tiers:
				var f := float(k) / (tiers - 1)
				var rr := lerpf(2.1, 0.55, f); var hh := lerpf(1.5, 1.0, f)
				var y0 := 1.1 + k * 0.95
				var shade := lerpf(0.78, 1.12, f)
				b.add(_tier(rr, hh, 9, 0.35 * (1.0 - f * 0.5), k * 0.7), pc * shade, "t", Geo.M(0, y0, 0))
			b.add(Geo.cylinder(0.0, 0.16, 1.0, 5), pc * 1.1, "t", Geo.M(0, 1.1 + tiers * 0.95 + 0.4, 0))
			if biome == "alpine":
				# snow lying on the upper tiers
				for k in [3, 4, 5]:
					var f2 := float(k) / (tiers - 1)
					b.add(_tier(lerpf(2.1, 0.55, f2) * 0.82, lerpf(1.5, 1.0, f2) * 0.55, 9, 0.12, k * 0.7), Color.html("eef3fa"), "t", Geo.M(0, 1.1 + k * 0.95 + lerpf(1.5, 1.0, f2) * 0.5, 0))
		"cypress":
			b.add(Geo.cylinder(0.14, 0.2, 1.0, 6, true), Color.html("7a5236"), "t", Geo.M(0, 0.5, 0))
			# a tall flame of dense foliage: stacked clumps, darkest at the foot and inside
			for k in 6:
				var f := k / 5.0
				_clump(b, Vector3(sin(k * 2.3) * 0.12, 1.4 + k * 1.15, cos(k * 2.3) * 0.12), Vector3(1.0, 1.15, 1.0) * lerpf(1.02, 0.45, f * f), Color.html("2f5a36") * lerpf(0.85, 1.12, f))
		"stonepine":
			var tc2 := Color.html("8a5e3c")
			b.add(Geo.cyl_between(Vector3(0, 0, 0), Vector3(0.6, 6.4, 0), 0.32, 0.22, 7), tc2)
			b.add(Geo.cyl_between(Vector3(0.45, 4.8, 0), Vector3(-0.9, 6.5, 0.3), 0.16, 0.12, 6), tc2)
			# the umbrella: a broad flat crown of leafy clumps, lit on top and shaded dark underneath
			for k in 3: b.add(Geo.cyl_between(Vector3(0.5, 5.6, 0), Vector3(cos(k * 2.1) * 2.0, 6.7, sin(k * 2.1) * 2.0), 0.13, 0.08, 5), tc2)
			var gc := Color.html("3f7038")
			_clump(b, Vector3(0.3, 7.1, 0), Vector3(2.4, 0.75, 2.3), gc)
			for k in 7:
				var a := k * TAU / 7 + 0.4; var rr := 2.0 + 0.5 * sin(k * 2.7)
				_clump(b, Vector3(0.3 + cos(a) * rr, 6.85 + 0.25 * sin(k * 1.9), sin(a) * rr), Vector3(1.5, 0.62, 1.4) * (0.85 + 0.2 * sin(k * 3.3)), gc * (0.92 + 0.14 * sin(k * 1.7)))
		"container":
			# white body: the instance colour paints it (red, blue, green...), ridges and doors a shade darker
			var w := Color(0.95, 0.95, 0.95)
			b.add(Geo.rbox(6.06, 2.59, 2.44), w, "t", Geo.M(0, 1.295, 0))
			for k in 9:
				var x := -2.6 + k * 0.65
				b.add(Geo.rbox(0.16, 2.3, 2.56), w * 0.86, "t", Geo.M(x, 1.29, 0))
			b.add(Geo.rbox(0.08, 2.4, 2.3), w * 0.78, "t", Geo.M(3.06, 1.3, 0))
			b.add(Geo.rbox(0.06, 2.2, 0.06), Color(0.3, 0.3, 0.32), "t", Geo.M(3.11, 1.3, 0.0))
		"tyres":
			for s in [[0.0, 0.0], [0.82, 0.1], [0.4, 0.72]]:
				for k in 4:
					var tcol := Color(0.13, 0.13, 0.15) if k < 3 else Color(0.92, 0.92, 0.92)
					b.add(Geo.cylinder(0.4, 0.4, 0.26, 8, false), tcol, "t", Geo.M(s[0], 0.13 + k * 0.27, s[1]))
		"parasol":
			var cols := [Color.html({ "coast": "1f8fd6" }.get(biome, "e8283a")), Color(0.97, 0.97, 0.97)]
			b.add(Geo.cylinder(0.04, 0.04, 2.2, 5, true), Color(0.9, 0.9, 0.9), "t", Geo.M(0, 1.1, 0))
			for k in 8:
				b.add(Geo.cylinder(0.0, 1.5, 0.55, 1, true, k * TAU / 8, TAU / 8), cols[k % 2], "t", Geo.M(0, 2.35, 0))
			b.add(Geo.rbox(1.7, 0.05, 0.8), Color.html("ffd23a"), "t", Geo.M(0.3, 0.04, 1.4, 0, 0.3, 0))
		"lamp":
			var g := Color.html("5d636e")
			b.add(Geo.cylinder(0.1, 0.14, 7.0, 6, true), g, "t", Geo.M(0, 3.5, 0))
			b.add(Geo.rbox(1.8, 0.14, 0.14), g, "t", Geo.M(0.85, 6.95, 0))
			b.add(Geo.rbox(0.7, 0.18, 0.36), Color.html("e8e4d0"), "t", Geo.M(1.6, 6.82, 0))
		"cone":
			for s in [[0.0, 0.0], [0.7, 0.35], [-0.4, 0.6]]:
				b.add(Geo.rbox(0.5, 0.05, 0.5), Color(0.15, 0.15, 0.17), "t", Geo.M(s[0], 0.025, s[1]))
				b.add(Geo.cylinder(0.05, 0.2, 0.7, 6, false), Color.html("ff6a1a"), "t", Geo.M(s[0], 0.4, s[1]))
				b.add(Geo.cylinder(0.11, 0.135, 0.12, 6, true), Color(0.97, 0.97, 0.97), "t", Geo.M(s[0], 0.5, s[1]))
		"hay":
			var hc := Color.html("dcb862")
			b.add(Geo.cylinder(0.75, 0.75, 1.2, 12, false), hc, "t", Geo.M(0, 0.75, 0, 0, 0, PI / 2))

const SOFT := ["rock", "boulder", "bush", "scrub", "pine", "cypress", "stonepine", "hay", "cactus"]

## how much each kind sways in the wind (per metre of height)
const SWAY := { "palm": 0.03, "pine": 0.012, "cypress": 0.01, "stonepine": 0.012, "bush": 0.02, "scrub": 0.02, "parasol": 0.01 }

## one mesh holding every kind in `kinds` (index into the returned list = kind id the shader matches)
static func library(kinds: Array, biome: String) -> ArrayMesh:
	var V := PackedVector3Array(); var Nn := PackedVector3Array(); var C := PackedColorArray(); var U2 := PackedVector2Array(); var I := PackedInt32Array()
	for id in kinds.size():
		# the Blender-built model when there is one (soft shapes, baked occlusion), else the code-built fallback
		var k: String = kinds[id]
		var bio: String = { "park": "default", "hills": "default", "city": "default", "italy": "default" }.get(biome, biome)
		# (the umbrella pine and cypress are built here: the old models' crowns read as flat blocks from above)
		var a: Array = [] if k in ["stonepine", "cypress"] else Models.pick([k + "_" + bio, k + "_default", k])
		if a.is_empty():
			var b := Geo.Builder.new(); _kind(b, k, biome)
			if b.pos.is_empty(): continue
			var soft: bool = k in SOFT
			a = b.build(Vector3.ZERO, 89.0 if soft else 40.0).surface_get_arrays(0)
		var base := V.size(); var sw: float = SWAY.get(kinds[id], 0.0)
		var P: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		V.append_array(P); Nn.append_array(a[Mesh.ARRAY_NORMAL]); C.append_array(a[Mesh.ARRAY_COLOR])
		for p in P: U2.append(Vector2(id, sw * maxf(0.0, p.y)))
		var idx: PackedInt32Array = a[Mesh.ARRAY_INDEX]
		for q in idx: I.append(q + base)
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = V; arr[Mesh.ARRAY_NORMAL] = Nn; arr[Mesh.ARRAY_COLOR] = C; arr[Mesh.ARRAY_TEX_UV2] = U2; arr[Mesh.ARRAY_INDEX] = I
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m
