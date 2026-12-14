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

## build one kind into a Geo.Builder. biome tweaks colours (desert rocks are red, alpine ones carry snow)
static func _kind(b: Geo.Builder, kind: String, biome: String) -> void:
	match kind:
		# clay diorama: smooth pebbles and pressed-clay bushes (no faceted lumps)
		"rock", "boulder":
			var rc := Color.html({ "desert": "d9a877", "alpine": "c9c6d6", "forest": "b3b0c2", "coast": "c7bfd0", "isle": "c7bfd0" }.get(biome, "b9b4c9"))
			b.add(Geo.sphere(1.0, 18, 10), rc, "t", Geo.M(0, 0.4, 0, 0, 0, 0, 1.35, 0.72, 1.0))
			b.add(Geo.sphere(0.6, 14, 8), rc * 0.92, "t", Geo.M(1.0, 0.22, 0.5, 0, 0.6, 0, 1.2, 0.7, 1.0))
			if biome == "alpine":
				b.add(Geo.sphere(1.04, 18, 5, 0.0, TAU, 0.0, 0.75), Color.html("f6f0e4"), "t", Geo.M(0, 0.45, 0, 0, 0, 0, 1.35, 0.74, 1.0))
		"bush":
			var g1 := Color.html({ "desert": "b5c27a", "tropic": "5fae6b", "isle": "7cc28a" }.get(biome, "6fb873")); var g2 := Color.html("8fd1a8")
			b.add(Geo.sphere(0.95, 16, 10), g1, "t", Geo.M(0, 0.78, 0))
			b.add(Geo.sphere(0.72, 14, 8), g2, "t", Geo.M(0.85, 0.58, 0.3))
			b.add(Geo.sphere(0.66, 14, 8), g1 * 1.06, "t", Geo.M(-0.55, 0.52, 0.7))
			if biome in ["park", "italy", "tropic"]:
				for k in 5:
					var a := k * 1.3
					b.add(Geo.sphere(0.14, 8, 5), Color.html(["e0786c", "f2cf75", "f6f0e4", "e8a3a8", "b866c9"][k]), "t", Geo.M(cos(a) * 0.7, 1.38 + sin(k) * 0.15, sin(a) * 0.6))
		"scrub":
			var sc := Color.html("c2c27a")
			b.add(Geo.sphere(0.6, 14, 8), sc, "t", Geo.M(0, 0.32, 0, 0, 0, 0, 1.0, 0.65, 1.0))
			b.add(Geo.sphere(0.45, 12, 7), sc * 0.9, "t", Geo.M(0.6, 0.22, 0.3, 0, 0, 0, 1.0, 0.65, 1.0))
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
		# clay trees: gumdrop firs, a long capsule of a cypress, a squashed ball of an umbrella pine - all on sticks
		"pine":
			var pc := Color.html({ "alpine": "5fae6b", "forest": "4e9a63" }.get(biome, "5fae6b"))
			b.add(Geo.cylinder(0.2, 0.24, 1.6, 10, true), Color.html("b98a5e"), "t", Geo.M(0, 0.8, 0))
			for k in 3:
				var rr := 1.8 - k * 0.45; var hh := 1.9 - k * 0.25
				var prof := [Vector2(0.0, 0.0), Vector2(rr * 0.92, 0.0), Vector2(rr, hh * 0.12), Vector2(rr * 0.7, hh * 0.5), Vector2(rr * 0.3, hh * 0.88), Vector2(0.0, hh)]
				b.add(Geo.lathe(prof, 16), pc * (0.92 + k * 0.08), "t", Geo.M(0, 1.5 + k * 1.05, 0))
			if biome == "alpine":
				b.add(Geo.sphere(0.4, 12, 6), Color.html("f6f0e4"), "t", Geo.M(0, 1.5 + 2 * 1.05 + 1.35, 0))
		"cypress":
			b.add(Geo.cylinder(0.14, 0.18, 1.2, 8, true), Color.html("b98a5e"), "t", Geo.M(0, 0.6, 0))
			b.add(Geo.sphere(1.0, 14, 12), Color.html("4e9a63"), "t", Geo.M(0, 4.2, 0, 0, 0, 0, 0.95, 3.4, 0.95))
		"stonepine":
			var tc2 := Color.html("b98a5e")
			b.add(Geo.cyl_between(Vector3(0, 0, 0), Vector3(0.5, 6.2, 0), 0.28, 0.2, 10), tc2)
			b.add(Geo.sphere(1.0, 20, 10), Color.html("6fb873"), "t", Geo.M(0.3, 7.0, 0, 0, 0, 0, 3.3, 1.2, 3.0))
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
const CLAY := ["rock", "boulder", "bush", "scrub", "pine", "cypress", "stonepine"]

## how much each kind sways in the wind (per metre of height)
const SWAY := { "palm": 0.03, "pine": 0.012, "cypress": 0.01, "stonepine": 0.012, "bush": 0.02, "scrub": 0.02, "parasol": 0.01 }

## one mesh holding every kind in `kinds` (index into the returned list = kind id the shader matches)
static func library(kinds: Array, biome: String) -> ArrayMesh:
	var V := PackedVector3Array(); var Nn := PackedVector3Array(); var C := PackedColorArray(); var U2 := PackedVector2Array(); var I := PackedInt32Array()
	for id in kinds.size():
		# the Blender-built model when there is one (soft shapes, baked occlusion), else the code-built fallback
		var k: String = kinds[id]
		var bio: String = { "park": "default", "hills": "default", "city": "default", "italy": "default" }.get(biome, biome)
		# clay kinds are always built here (smooth clay shapes, not the faceted Blender models)
		var a: Array = [] if k in CLAY else Models.pick([k + "_" + bio, k + "_default", k])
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
