class_name Landmarks
extends Node3D
## One big, memorable thing per circuit, set back behind the barrier where the race camera sweeps past it every
## lap: a Ferris wheel by the lake, container cranes at the docks, a windmill on the hill, a lighthouse on the
## coast, hot-air balloons over the isle, a bell tower in the park, a castle keep in the forest, a cable car in
## the Alps, a TV mast at Serra, nodding oil pumps and a rock arch in the desert. Static parts are merged into
## one mesh; moving parts (the wheel, sails, beam, cabins, pumps, balloons) are a node or two each, animated here.

## where it stands (local x/z points that must be clear of the track, radius) and how tall it is: tall things go
## on the far side of the track from the camera, and their height (which leans towards the camera on screen)
## must not cover the road either
const SHAPE := {
	"ferris": [[Vector2(-8, 0), Vector2(0, 0), Vector2(8, 0), Vector2(-8, 3)], 6.0, 23.0],
	"cranes": [[Vector2(-12, -5), Vector2(-12, 5), Vector2(12, -5), Vector2(12, 5), Vector2(-9, 15), Vector2(9, 15)], 5.0, 24.0],
	"windmill": [[Vector2(0, 0), Vector2(0, 3)], 6.0, 20.0],
	"lighthouse": [[Vector2(0, 0), Vector2(3.5, 1.5)], 5.0, 19.0],
	"balloons": [[Vector2(-16, -4), Vector2(0, 4), Vector2(16, -4)], 4.0, 26.0],
	"campanile": [[Vector2(0, 0), Vector2(7.5, -2), Vector2(7.5, 4)], 5.5, 21.0],
	"castle": [[Vector2(0, 0), Vector2(8, 0), Vector2(16, -1.5)], 5.0, 20.0],
	"cablecar": [[Vector2(-50, 0), Vector2(-25, 0), Vector2(0, 0), Vector2(25, 0), Vector2(50, 0)], 5.0, 17.0],
	"mast": [[Vector2(0, 0), Vector2(4.5, 2)], 4.5, 26.0],
	"pumps": [[Vector2(-7.5, -3), Vector2(6, 3), Vector2(14, 0)], 6.0, 13.0],
}
const BY_TRACK := { "harbour": "ferris", "docklands": "cranes", "hillside": "windmill", "coastal": "lighthouse",
	"hairpin": "balloons", "parco": "campanile", "ardenne": "castle", "alpine": "cablecar", "serra": "mast", "sands": "pumps" }

var kind := ""
var t := 0.0
var mat: StandardMaterial3D
var glow_mat: StandardMaterial3D
var night := false; var dusk := false; var k := 1.0
var spin: Array = []        # [node, axis(Vector3), rad/s]
var gondolas: MultiMesh; var g_path: Array = []; var g_up := false
var beam: Node3D
var balloons: Array = []    # [node, base pos, phase]
var pumps: Array = []       # beam nodes

func _init(kind_: String, conditions: Dictionary) -> void:
	kind = kind_; night = conditions.night; dusk = conditions.tod == "dusk"
	k = 0.5 if night else (0.88 if dusk else 1.0)
	mat = StandardMaterial3D.new(); mat.vertex_color_use_as_albedo = true; mat.roughness = 0.9
	mat.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP; mat.specular_mode = BaseMaterial3D.SPECULAR_DISABLED
	glow_mat = StandardMaterial3D.new(); glow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; glow_mat.vertex_color_use_as_albedo = true

func C(h: String, m := 1.0) -> Color:
	# the landmark's colour pulled toward the shared soft palette (a quarter less saturated)
	var c0 := Color.html(h); var c := Color.from_hsv(c0.h, c0.s * 0.75, minf(1.0, c0.v * 1.02)) * (k * m); c.a = 1.0
	return c

func _mesh(b: Geo.Builder, m: Material = null) -> MeshInstance3D:
	var mi := MeshInstance3D.new(); mi.mesh = b.build(); mi.material_override = m if m else mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if Q.low else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	return mi

## build it facing the race camera (+z is towards the bottom of the screen)
func build() -> void:
	match kind:
		"ferris": _ferris()
		"cranes": _cranes()
		"windmill": _windmill()
		"lighthouse": _lighthouse()
		"balloons": _balloons()
		"campanile": _campanile()
		"castle": _castle()
		"cablecar": _cablecar()
		"mast": _mast()
		"pumps": _pumps()

func _process(dt: float) -> void:
	t += dt
	for s in spin: (s[0] as Node3D).rotate_object_local(s[1], s[2] * dt)
	if gondolas: _move_gondolas()
	for bl in balloons:
		var n: Node3D = bl[0]; var p: Vector3 = bl[1]; var ph: float = bl[2]
		n.position = p + Vector3(sin(t * 0.07 + ph) * 6.0, sin(t * 0.5 + ph) * 1.2, cos(t * 0.05 + ph) * 3.0)
	for i in pumps.size():
		(pumps[i] as Node3D).rotation.z = sin(t * 1.4 + i * 2.1) * 0.32

# ---------- Ferris wheel ----------
func _ferris() -> void:
	var b := Geo.Builder.new(); var R := 10.0; var hub := Vector3(0, 12.5, 0)
	var steel := C("e8e8ee"); var base := C("3d4a5c")
	for zz in [-1.6, 1.6]:
		b.add(Geo.cyl_between(Vector3(-6, 0, zz), hub + Vector3(0, 0, zz), 0.32, 0.22, 6), steel)
		b.add(Geo.cyl_between(Vector3(6, 0, zz), hub + Vector3(0, 0, zz), 0.32, 0.22, 6), steel)
	b.add(Geo.rbox(15, 1.2, 6), base, "t", Geo.M(0, 0.6, 0))
	b.add(Geo.rbox(4, 2.6, 3), C("f2c14e"), "t", Geo.M(-8.5, 1.3, 3))   # ticket booth
	b.add(Geo.rbox(4.4, 0.4, 3.4), C("e8483c"), "t", Geo.M(-8.5, 2.8, 3))
	add_child(_mesh(b))
	var w := Geo.Builder.new(); var n := 16
	for side in [-1.3, 1.3]:
		for i in n:
			var a0 := i * TAU / n; var a1 := (i + 1) * TAU / n
			w.add(Geo.cyl_between(Vector3(cos(a0) * R, sin(a0) * R, side), Vector3(cos(a1) * R, sin(a1) * R, side), 0.22, 0.22, 5), steel)
		for i in 8:
			var a := i * TAU / 8
			w.add(Geo.cyl_between(Vector3(0, 0, side), Vector3(cos(a) * R, sin(a) * R, side), 0.12, 0.12, 4), steel)
	w.add(Geo.cylinder(0.7, 0.7, 3.4, 10), C("c83a3a"), "t", Geo.M(0, 0, 0, PI / 2, 0, 0))
	# coloured bulbs round the rim (lit at night)
	var wheel := _mesh(w); wheel.position = hub; add_child(wheel)
	var lb := Geo.Builder.new()
	for i in 32:
		var a := i * TAU / 32
		lb.add(Geo.sphere(0.22, 5, 3), Color.html(["ffd23a", "ff5c8a", "6fd0ff"][i % 3]) * (1.0 if night or dusk else 0.8), "t", Geo.M(cos(a) * (R + 0.25), sin(a) * (R + 0.25), 1.45))
	var bulbs := _mesh(lb, glow_mat); bulbs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; wheel.add_child(bulbs)
	spin.append([wheel, Vector3(0, 0, 1), 0.12])
	# gondolas stay hanging upright: one MultiMesh, moved every frame
	var gb := Geo.Builder.new()
	gb.add(Geo.rbox(1.6, 1.4, 1.8), Color(1, 1, 1), "t", Geo.M(0, -1.1, 0))
	gb.add(Geo.rbox(1.8, 0.2, 2.0), Color(0.85, 0.85, 0.85), "t", Geo.M(0, -0.32, 0))
	gondolas = MultiMesh.new(); gondolas.transform_format = MultiMesh.TRANSFORM_3D; gondolas.use_colors = true
	gondolas.mesh = gb.build(); gondolas.instance_count = 12
	var gcols := ["e8483c", "2a8fb0", "f2c14e", "6fd69a", "ad94ff", "ff8aa6"]
	for i in 12: gondolas.set_instance_color(i, C(gcols[i % 6]))
	var gi := MultiMeshInstance3D.new(); gi.multimesh = gondolas; gi.material_override = mat; add_child(gi)
	g_path = [hub, R]; g_up = true
	_move_gondolas()

func _move_gondolas() -> void:
	if g_up:
		var hub: Vector3 = g_path[0]; var R: float = g_path[1]; var a0 := t * 0.12
		for i in 12:
			var a := a0 + i * TAU / 12
			gondolas.set_instance_transform(i, Transform3D(Basis(), hub + Vector3(cos(a) * R, sin(a) * R, 0)))
	else:
		# cable car: cabins run along the line between the pylon tops, out and back
		var p0: Vector3 = g_path[0]; var p1: Vector3 = g_path[1]
		for i in gondolas.instance_count:
			var u := fposmod(t * 0.025 + float(i) / gondolas.instance_count, 1.0)
			var back := u > 0.5; var f := (u * 2.0) if not back else (2.0 - u * 2.0)
			var off := Vector3(0, 0, 1.2 if back else -1.2)
			gondolas.set_instance_transform(i, Transform3D(Basis(), p0.lerp(p1, f) + off))

# ---------- container cranes ----------
func _cranes() -> void:
	var b := Geo.Builder.new()
	for cx in [-9.0, 9.0]:
		var col := C("d23a2a") if cx < 0 else C("2a6cff")
		for lx in [-3.5, 3.5]:
			for lz in [-4.0, 4.0]:
				b.add(Geo.rbox(0.9, 17, 0.9), col, "t", Geo.M(cx + lx, 8.5, lz))
			b.add(Geo.rbox(0.7, 0.7, 9), col, "t", Geo.M(cx + lx, 10, 0))
			b.add(Geo.rbox(1.2, 0.6, 9.6), C("3a3a42"), "t", Geo.M(cx + lx, 0.3, 0))
		b.add(Geo.rbox(8.6, 1.4, 1.2), col, "t", Geo.M(cx, 17.2, -4.0))
		b.add(Geo.rbox(8.6, 1.4, 1.2), col, "t", Geo.M(cx, 17.2, 4.0))
		# the boom reaching out over the quay, the machinery house and the spreader hanging below
		b.add(Geo.rbox(1.6, 1.2, 30), col, "t", Geo.M(cx, 18.4, 3.0))
		b.add(Geo.rbox(5, 3, 5), C("f2f2f2"), "t", Geo.M(cx, 19.8, -6))
		b.add(Geo.cyl_between(Vector3(cx, 24, -4), Vector3(cx, 18.8, 17), 0.15, 0.15, 4), C("f2f2f2"))
		b.add(Geo.rbox(0.8, 6, 0.8), col, "t", Geo.M(cx, 21.5, -4))
		b.add(Geo.rbox(3, 0.7, 6.5), C("ffd21f"), "t", Geo.M(cx, 12.5, 10 + cx * 0.3))
		b.add(Geo.cyl_between(Vector3(cx, 18, 10 + cx * 0.3), Vector3(cx, 12.8, 10 + cx * 0.3), 0.06, 0.06, 3), C("2a2a2a"))
	add_child(_mesh(b))

# ---------- windmill ----------
func _windmill() -> void:
	var b := Geo.Builder.new()
	b.add(Geo.cylinder(2.3, 3.4, 11, 10), C("f2ead8"), "t", Geo.M(0, 5.5, 0))
	b.add(Geo.cylinder(0.0, 2.8, 3.4, 10), C("5a3a2a"), "t", Geo.M(0, 12.7, 0))
	b.add(Geo.rbox(1.5, 2.4, 0.5), C("6a4a32"), "t", Geo.M(0, 1.2, 3.25))
	for y in [4.5, 8.0]:
		b.add(Geo.rbox(1.0, 1.2, 0.4), C("4a6a8a"), "t", Geo.M(0, y, 3.4 - y * 0.08))
	b.add(Geo.rbox(5, 0.5, 4), C("8a8478"), "t", Geo.M(0, 0.25, 0))
	add_child(_mesh(b))
	var s := Geo.Builder.new()
	s.add(Geo.cylinder(0.45, 0.45, 1.4, 8), C("3a2a20"), "t", Geo.M(0, 0, 0, PI / 2, 0, 0))
	for i in 4:
		var a := i * PI / 2 + 0.3
		var dir := Vector3(cos(a), sin(a), 0); var side := Vector3(-sin(a), cos(a), 0)
		s.add(Geo.cyl_between(Vector3.ZERO, dir * 8.0, 0.16, 0.12, 4), C("5a3a2a"))
		var p0 := dir * 1.6 + side * 0.1; var p1 := dir * 7.8 + side * 0.1
		var w0 := side * 1.5
		var q := PackedVector3Array([p0, p1, p1 + w0, p0, p1 + w0, p0 + w0])
		s.add(q, C("f4efe4")); s.add(PackedVector3Array([q[0], q[2], q[1], q[3], q[5], q[4]]), C("d8d2c4"))
	var sails := _mesh(s); sails.position = Vector3(0, 11.6, 3.0); sails.rotation.x = -0.12; add_child(sails)
	spin.append([sails, Vector3(0, 0, 1), -0.6])

# ---------- lighthouse ----------
func _lighthouse() -> void:
	var b := Geo.Builder.new(); var H := 15.0; var n := 6
	for i in n:
		var y0 := H * i / n; var y1 := H * (i + 1) / n
		var r0 := lerpf(2.4, 1.5, y0 / H); var r1 := lerpf(2.4, 1.5, y1 / H)
		b.add(Geo.cylinder(r1, r0, y1 - y0, 12, true), C("e8283a") if i % 2 == 0 else C("f4f4f4"), "t", Geo.M(0, (y0 + y1) / 2, 0))
	b.add(Geo.cylinder(2.3, 2.3, 0.4, 12), C("2a2a30"), "t", Geo.M(0, H + 0.2, 0))
	b.add(Geo.cylinder(1.2, 1.2, 1.8, 10), C("fff0a0", 1.2), "t", Geo.M(0, H + 1.3, 0))
	b.add(Geo.cylinder(0.0, 1.6, 1.5, 10), C("e8283a"), "t", Geo.M(0, H + 2.95, 0))
	b.add(Geo.rbox(6, 3, 4), C("f4f4f4"), "t", Geo.M(3.5, 1.5, 1.5))
	b.add(Geo.cylinder(0.0, 4.0, 1.4, 4), C("e8283a"), "t", Geo.M(3.5, 3.7, 1.5, 0, PI / 4, 0, 1.0, 1.0, 0.7))
	for i in 6:
		b.add(Geo.sphere(1.2 + (i % 3) * 0.4, 6, 4), C("8a8478"), "t", Geo.M(-3.5 + (i % 3) * 1.6, 0.4, -2.5 + i * 0.9, 0, 0, 0, 1.2, 0.6, 1.0))
	add_child(_mesh(b))
	# the beam sweeps round (dusk and night only)
	if night or dusk:
		var bm := Geo.Builder.new()
		for sd in [-1.0, 1.0]:
			var tip := Vector3(sd * 26, -2.0, 0)
			bm.add(PackedVector3Array([Vector3.ZERO, tip + Vector3(0, 0, -3.2), tip + Vector3(0, 0, 3.2)]), Color(1, 0.95, 0.6))
		var bmat := StandardMaterial3D.new(); bmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; bmat.vertex_color_use_as_albedo = true
		bmat.albedo_color = Color(1, 1, 1, 0.22 if night else 0.12); bmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		bmat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD; bmat.cull_mode = BaseMaterial3D.CULL_DISABLED; bmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		var mi := MeshInstance3D.new(); mi.mesh = bm.build(); mi.material_override = bmat; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		beam = Node3D.new(); beam.position = Vector3(0, H + 1.3, 0); beam.add_child(mi); add_child(beam)
		spin.append([beam, Vector3.UP, 0.9])

# ---------- hot-air balloons ----------
func _balloons() -> void:
	var sets := [["e8283a", "ffd21f"], ["2a6cff", "ffffff"], ["1e9e50", "ff8a1a"]]
	for i in 3:
		var b := Geo.Builder.new(); var cs: Array = sets[i]
		for sgm in 10:
			b.add(Geo.sphere(4.2, 1, 7, sgm * TAU / 10, TAU / 10), C(cs[sgm % 2]), "t", Geo.M(0, 6.5, 0, 0, 0, 0, 1.0, 1.15, 1.0))
		b.add(Geo.cylinder(1.0, 1.6, 1.4, 10, true), C(cs[0], 0.85), "t", Geo.M(0, 1.8, 0))
		b.add(Geo.rbox(1.2, 0.9, 1.2), C("8a5e3c"), "t", Geo.M(0, -1.4, 0))
		for q in [Vector2(0.55, 0.55), Vector2(-0.55, 0.55), Vector2(0.55, -0.55), Vector2(-0.55, -0.55)]:
			b.add(Geo.cyl_between(Vector3(q.x, -1.0, q.y), Vector3(q.x * 1.6, 1.2, q.y * 1.6), 0.04, 0.04, 3), C("3a2a20"))
		var mi := _mesh(b); mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var base := Vector3((i - 1) * 16.0, 14.0 + i * 3.0, (i % 2) * 8.0 - 4.0)
		mi.position = base; add_child(mi)
		balloons.append([mi, base, i * 2.3])

# ---------- bell tower (Parco) ----------
func _campanile() -> void:
	var b := Geo.Builder.new(); var brick := C("c8714a"); var trim := C("f2ead8")
	b.add(Geo.rbox(5, 17, 5), brick, "t", Geo.M(0, 8.5, 0))
	for y in [5.0, 10.5, 15.5]:
		b.add(Geo.rbox(5.4, 0.35, 5.4), trim, "t", Geo.M(0, y, 0))
	for side in 4:
		var a := side * PI / 2
		var d := Vector3(sin(a), 0, cos(a))
		b.add(Geo.rbox(1.4, 2.6, 0.2), C("3a2a20"), "t", Transform3D(Basis(Vector3.UP, a), d * 2.52 + Vector3(0, 13.2, 0)))
		b.add(Geo.rbox(1.2, 1.2, 0.2), trim, "t", Transform3D(Basis(Vector3.UP, a), d * 2.55 + Vector3(0, 7.5, 0)))
	b.add(Geo.cylinder(0.0, 3.9, 3.4, 4), C("a8452e"), "t", Geo.M(0, 18.7, 0, 0, PI / 4, 0))
	b.add(Geo.sphere(1.1, 8, 5), C("e0961c"), "t", Geo.M(0, 9.2, 2.62, 0, 0, 0, 1, 1, 0.15))   # clock face
	# a little church alongside
	b.add(Geo.rbox(8, 6, 13), C("f2e6d0"), "t", Geo.M(7.5, 3, -2))
	b.add(Geo.cylinder(0.0, 6.2, 3.0, 4), C("a8452e"), "t", Geo.M(7.5, 7.5, -2, 0, PI / 4, 0, 1.0, 1.0, 1.55))
	b.add(Geo.rbox(2, 3.4, 0.3), C("6a4a32"), "t", Geo.M(7.5, 1.7, 4.6))
	add_child(_mesh(b))

# ---------- castle keep (Ardenne) ----------
func _castle() -> void:
	var b := Geo.Builder.new(); var stone := C("9a968c"); var dark := C("6e6a62")
	b.add(Geo.cylinder(3.8, 4.2, 13, 14), stone, "t", Geo.M(0, 6.5, 0))
	for i in 10:
		var a := i * TAU / 10
		b.add(Geo.rbox(1.3, 1.2, 1.0), stone, "t", Transform3D(Basis(Vector3.UP, -a), Vector3(cos(a) * 3.7, 13.6, sin(a) * 3.7)))
	b.add(Geo.cylinder(0.0, 3.0, 4.5, 14), C("3c4660"), "t", Geo.M(0, 15.5, 0))
	b.add(Geo.rbox(0.5, 1.4, 0.2), C("26262e"), "t", Geo.M(0, 9, 4.05))
	b.add(Geo.rbox(0.5, 1.4, 0.2), C("26262e"), "t", Geo.M(-1.5, 5.5, 3.8, 0, -0.35, 0))
	# a ruined curtain wall
	for i in 5:
		var h := 4.5 - absf(i - 1.5) * 0.9
		b.add(Geo.rbox(3.2, h, 1.6), dark if i % 2 else stone, "t", Geo.M(5.5 + i * 3.0, h / 2, 1.0 - i * 0.6, 0, 0.2, 0))
	b.add(Geo.rbox(0.12, 3.2, 0.12), C("3a3a3a"), "t", Geo.M(0, 19.3, 0))
	b.add(Geo.rbox(1.6, 1.0, 0.06), C("ffd21f"), "t", Geo.M(0.85, 20.3, 0))
	add_child(_mesh(b))

# ---------- cable car (Alpine) ----------
func _cablecar() -> void:
	var b := Geo.Builder.new(); var L := 90.0; var steel := C("8a8f9a")
	var tops := []
	for i in 3:
		var x := -L / 2 + i * L / 2; var h := 11.0 + i * 3.0
		for sx in [-1.0, 1.0]:
			b.add(Geo.cyl_between(Vector3(x + sx * 1.6, 0, -1.6), Vector3(x + sx * 0.4, h, 0), 0.22, 0.16, 4), steel)
			b.add(Geo.cyl_between(Vector3(x + sx * 1.6, 0, 1.6), Vector3(x + sx * 0.4, h, 0), 0.22, 0.16, 4), steel)
		b.add(Geo.rbox(1.4, 0.5, 4), C("d23a2a"), "t", Geo.M(x, h, 0))
		tops.append(Vector3(x, h, 0))
	for i in 2:
		for z in [-1.2, 1.2]:
			b.add(Geo.cyl_between(tops[i] + Vector3(0, 0, z), tops[i + 1] + Vector3(0, 0, z), 0.05, 0.05, 3), C("2a2a2a"))
	# stations at either end
	for e: float in [-1.0, 1.0]:
		var x := e * (L / 2 + 5)
		b.add(Geo.rbox(8, 5, 7), C("f2e6d0"), "t", Geo.M(x, 2.5, 0))
		b.add(Geo.cylinder(0.0, 6.2, 2.6, 4), C("8a3a2a"), "t", Geo.M(x, 6.3, 0, 0, PI / 4, 0, 1.0, 1.0, 0.85))
	add_child(_mesh(b))
	var gb := Geo.Builder.new()
	gb.add(Geo.rbox(2.0, 1.8, 1.6), Color(1, 1, 1), "t", Geo.M(0, -2.2, 0))
	gb.add(Geo.rbox(2.1, 0.6, 1.7), Color(0.75, 0.85, 0.95), "t", Geo.M(0, -1.6, 0))
	gb.add(Geo.rbox(0.15, 1.4, 0.15), Color(0.4, 0.4, 0.45), "t", Geo.M(0, -0.7, 0))
	gondolas = MultiMesh.new(); gondolas.transform_format = MultiMesh.TRANSFORM_3D; gondolas.use_colors = true
	gondolas.mesh = gb.build(); gondolas.instance_count = 4
	for i in 4: gondolas.set_instance_color(i, C(["e8283a", "ffd21f", "e8283a", "2a6cff"][i]))
	var gi := MultiMeshInstance3D.new(); gi.multimesh = gondolas; gi.material_override = mat; add_child(gi)
	g_path = [tops[0], tops[2]]; g_up = false
	_move_gondolas()

# ---------- TV mast (Serra) ----------
func _mast() -> void:
	var b := Geo.Builder.new(); var H := 22.0; var n := 7
	for i in n:
		var y0 := H * i / n; var y1 := H * (i + 1) / n
		var w0 := lerpf(3.0, 0.8, y0 / H); var w1 := lerpf(3.0, 0.8, y1 / H)
		var col := C("e8283a") if i % 2 == 0 else C("f4f4f4")
		for c in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
			b.add(Geo.cyl_between(Vector3(c.x * w0, y0, c.y * w0), Vector3(c.x * w1, y1, c.y * w1), 0.16, 0.14, 4), col)
		b.add(Geo.rbox(w1 * 2.0, 0.18, 0.18), col, "t", Geo.M(0, y1, w1)); b.add(Geo.rbox(w1 * 2.0, 0.18, 0.18), col, "t", Geo.M(0, y1, -w1))
		b.add(Geo.rbox(0.18, 0.18, w1 * 2.0), col, "t", Geo.M(w1, y1, 0)); b.add(Geo.rbox(0.18, 0.18, w1 * 2.0), col, "t", Geo.M(-w1, y1, 0))
	b.add(Geo.cylinder(1.4, 1.4, 1.0, 10), C("f4f4f4"), "t", Geo.M(0, 15.5, 0))
	b.add(Geo.rbox(0.2, 4, 0.2), C("e8283a"), "t", Geo.M(0, H + 2, 0))
	b.add(Geo.rbox(5, 3, 4), C("d8d2c4"), "t", Geo.M(4.5, 1.5, 2))
	add_child(_mesh(b))
	var lb := Geo.Builder.new(); lb.add(Geo.sphere(0.45, 6, 4), Color(1.0, 0.15, 0.1), "t", Geo.M(0, H + 4.1, 0))
	add_child(_mesh(lb, glow_mat))

# ---------- oil pumps and a rock arch (Sands) ----------
func _pumps() -> void:
	var b := Geo.Builder.new(); var rock := C("c27a4c")
	# the arch
	b.add(Geo.rbox(4, 9, 5), rock, "t", Geo.M(-12, 4.5, -3, 0, 0, 0.08))
	b.add(Geo.rbox(4, 9, 5), rock * 0.92, "t", Geo.M(-3, 4.5, -3, 0, 0, -0.06))
	b.add(Geo.rbox(14, 3.2, 5.4), rock * 1.05, "t", Geo.M(-7.5, 10, -3))
	b.add(Geo.rbox(5, 1.2, 4.6), rock * 0.85, "t", Geo.M(-7.5, 11.9, -3.2, 0, 0.3, 0.1))
	for i in 2:
		var x := 6.0 + i * 8.0; var z := 3.0 - i * 3.0
		b.add(Geo.rbox(5.5, 0.4, 2.2), C("6a6a70"), "t", Geo.M(x, 0.2, z))
		b.add(Geo.cyl_between(Vector3(x - 0.2, 0.4, z - 0.9), Vector3(x, 4.2, z), 0.14, 0.12, 4), C("ffd21f"))
		b.add(Geo.cyl_between(Vector3(x - 0.2, 0.4, z + 0.9), Vector3(x, 4.2, z), 0.14, 0.12, 4), C("ffd21f"))
		b.add(Geo.rbox(1.4, 1.4, 1.2), C("3a3a42"), "t", Geo.M(x + 1.9, 1.1, z))
		var bb := Geo.Builder.new()
		bb.add(Geo.rbox(6.0, 0.5, 0.45), C("ffd21f"), "t", Geo.M(0.6, 0, 0))
		bb.add(Geo.rbox(0.6, 1.6, 0.7), C("3a3a42"), "t", Geo.M(-2.6, -0.5, 0))   # the horse head
		bb.add(Geo.cyl_between(Vector3(-2.7, -1.2, 0), Vector3(-2.7, -3.6, 0), 0.05, 0.05, 3), C("2a2a2a"))
		var beam_n := _mesh(bb); beam_n.position = Vector3(x, 4.3, z); add_child(beam_n)
		pumps.append(beam_n)
	add_child(_mesh(b))
