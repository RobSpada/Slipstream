class_name Fx
extends Node3D
## Effects: GPU particles (sparks, flames, glass, smoke, dust, spray), skid marks, rigid-body debris (Jolt),
## rain + splash rings, lightning timing and camera shake.

static var i: Fx = null
static var bank_T: Track = null   # a banked oval: effects start on its tilted surface

class PSys:
	var mm: MultiMesh; var node: MultiMeshInstance3D; var mat: ShaderMaterial; var n := 0; var k := 0
	var until := 0.25    # drawn only while something is alive (the first frames always draw, so the shader compiles before the start)
	func emit(pos: Vector3, vel: Vector3, life: float, col: Color, size := 1.0, now := 0.0) -> void:
		until = maxf(until, now + life + 0.1)
		if Fx.bank_T != null: pos.y += Fx.bank_T.h_at(pos.x, pos.z)   # (sparks and smoke start on an oval's banking)
		mm.set_instance_transform(k, Transform3D(Basis.from_scale(Vector3(size, size, size)), pos))
		mm.set_instance_custom_data(k, Color(vel.x, vel.y, vel.z, now))
		mm.set_instance_color(k, Color(col.r, col.g, col.b, life))
		k = (k + 1) % n

var W: Dictionary
var now := 0.0
var sparks: PSys; var flames: PSys; var glass: PSys; var smoke: PSys; var spray: PSys; var confetti_s: PSys; var fireworks: PSys
var skid_mat: ShaderMaterial; var skid_wet := false
var skid_live: Array = []      # ribbons being laid right now
var skid_done: Array = []      # finished pieces waiting to be merged into one mesh
var skid_old: Array = []       # merged meshes, oldest first (the oldest go when there are too many)
const SKID_N := 28             # points per ribbon piece
const SKID_W := 0.21           # half width (a tyre's contact patch)
const SKID_SH := """
shader_type spatial;
render_mode blend_mix, depth_draw_never, cull_disabled, specular_disabled;
void fragment() {
	// rubber in the surface: soft at the edges, even along the line
	float e = 1.0 - pow(abs(UV.y * 2.0 - 1.0), 2.5);
	ALBEDO = COLOR.rgb;
	ROUGHNESS = 0.92;
	ALPHA = COLOR.a * e;
}
"""
var debris_list: Array = []
var shake := 0.0
var rumble_k := 0.0   # fine, fast camera buzz: kerbs, scraping a wall, rubbing doors (decays in a few frames)
var dust_col := Color(0.31, 0.25, 0.17)   # set from the circuit's ground: sand in the desert, earth elsewhere
var dust_heavy := false                   # sandy run-off throws big plumes
var flash_t := 99.0; var next_bolt := 10.0
var rain_mat: ShaderMaterial; var ripple_mat: ShaderMaterial; var amb_mat: ShaderMaterial
var spray_col := Color.WHITE
var thin := 1.0   # share of smoke/dust/spray actually emitted (slower phones shed some, see Race._govern)
var track: Track

func setup(conditions: Dictionary, T: Track, dot: Texture2D) -> void:
	i = self; W = conditions; track = T
	var add_sh: Shader = preload("res://shaders/particle_add.gdshader"); var mix_sh: Shader = preload("res://shaders/particle.gdshader")
	sparks = _psys(500, add_sh, dot, { "gravity": 14.0, "s0": 0.16, "grow": 0.0, "a0": 1.0, "fade_in": 40.0, "stick": true })
	flames = _psys(240, add_sh, dot, { "gravity": -2.0, "drag": 3.0, "s0": 0.32, "grow": 0.6, "a0": 1.0, "fade_in": 30.0 })
	glass = _psys(400, add_sh, dot, { "gravity": 14.0, "s0": 0.07, "grow": 0.0, "a0": 0.9, "fade_in": 40.0, "stick": true })
	smoke = _psys(500, mix_sh, dot, { "gravity": -0.6, "drag": 1.6, "s0": 1.0, "grow": 1.7, "a0": 0.45, "cartoon": true, "puff": _puff_tex() })
	# rain spray is big soft quads stacked on top of each other: on phones half as many, each a bit denser
	spray = _psys(700, mix_sh, dot, { "gravity": -0.3, "drag": 2.0, "s0": 0.8, "grow": 4.0, "a0": 0.36 if Q.low else 0.24 }) if conditions.wet else null
	spray_col = (conditions.fog_col as Color) * (1.6 if conditions.night else 1.12)
	# the finish party: same two shaders as the sparks and the spray, so nothing new to compile at the flag
	confetti_s = _psys(360, mix_sh, dot, { "gravity": 1.6, "drag": 1.4, "s0": 0.6, "grow": 0.0, "a0": 1.0, "fade_in": 30.0 })
	fireworks = _psys(420, add_sh, dot, { "gravity": 3.0, "drag": 1.6, "s0": 0.9, "grow": -0.5, "a0": 1.0, "fade_in": 40.0 })
	# tyre marks: ribbons of rubber laid into the tarmac (see skid)
	var sk := Shader.new(); sk.code = SKID_SH
	skid_mat = ShaderMaterial.new(); skid_mat.shader = sk
	skid_wet = conditions.get("wet", false)
	if conditions.wet: _make_rain(conditions)

## the cartoon puff (bumpy outline, ink rim, highlight), drawn once
static var _puff: ImageTexture
static func _puff_tex() -> ImageTexture:
	if _puff: return _puff
	var n := 128; var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	for y in n:
		for x in n:
			var q := Vector2((x + 0.5) / n * 2.0 - 1.0, (y + 0.5) / n * 2.0 - 1.0)
			var r := q.length(); var ang := atan2(q.y, q.x)
			var edge := 0.78 + 0.07 * sin(ang * 5.0 + 3.0) + 0.04 * sin(ang * 9.0 + 1.7)
			var aa := 1.5 / n * 2.0
			var body := 1.0 - smoothstep(edge - aa, edge, r)
			var rim := smoothstep(edge - 0.16, edge - 0.1, r)
			var hi := 1.0 - smoothstep(0.18, 0.24, (q - Vector2(-0.28, -0.3)).length())
			img.set_pixel(x, y, Color(lerpf(1.0, 0.72, rim), hi * 0.35 * (1.0 - rim), 0.0, body))
	img.generate_mipmaps(); _puff = ImageTexture.create_from_image(img)
	return _puff

func _psys(n: int, sh: Shader, tex: Texture2D, params: Dictionary) -> PSys:
	var s := PSys.new(); s.n = n
	s.mm = MultiMesh.new(); s.mm.transform_format = MultiMesh.TRANSFORM_3D; s.mm.use_colors = true; s.mm.use_custom_data = true
	var q := QuadMesh.new(); q.size = Vector2(1, 1); s.mm.mesh = q; s.mm.instance_count = n
	for k in n: s.mm.set_instance_custom_data(k, Color(0, 0, 0, -1000)); s.mm.set_instance_color(k, Color(1, 1, 1, 0.001))
	s.mat = ShaderMaterial.new(); s.mat.shader = sh; s.mat.set_shader_parameter("tex", tex)
	for key in params: s.mat.set_shader_parameter(key, params[key])
	s.node = MultiMeshInstance3D.new(); s.node.multimesh = s.mm; s.node.material_override = s.mat
	s.node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; s.node.custom_aabb = AABB(Vector3(-1e5, -10, -1e5), Vector3(2e5, 200, 2e5))
	add_child(s.node)
	return s

func _make_rain(C: Dictionary) -> void:
	var n := 1500 if Q.low else 6500
	var verts := PackedVector3Array(); var uvs := PackedVector2Array(); var cols := PackedColorArray(); var idx := PackedInt32Array()
	for k in n:
		var sd := Vector3(randf(), randf(), randf()); var w := randf(); var base := verts.size()
		for c in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
			verts.append(sd); uvs.append(c); cols.append(Color(w, 0, 0, 1))
		idx.append_array([base, base + 1, base + 2, base, base + 2, base + 3])
	var arr := []; arr.resize(Mesh.ARRAY_MAX); arr[Mesh.ARRAY_VERTEX] = verts; arr[Mesh.ARRAY_TEX_UV] = uvs; arr[Mesh.ARRAY_COLOR] = cols; arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	rain_mat = ShaderMaterial.new(); rain_mat.shader = preload("res://shaders/rain.gdshader")
	rain_mat.set_shader_parameter("col", Color.html("9aa6bc") if C.night else Color.html("dfe6ee")); rain_mat.set_shader_parameter("amount", 0.5 if C.night else 0.42)
	var mi := MeshInstance3D.new(); mi.mesh = m; mi.material_override = rain_mat; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-1e5, -10, -1e5), Vector3(2e5, 200, 2e5)); add_child(mi)
	var rn := 1100
	verts = PackedVector3Array(); uvs = PackedVector2Array(); idx = PackedInt32Array()
	for k in rn:
		var sd := Vector3(randf(), randf(), randf()); var base := verts.size()
		for c in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
			verts.append(sd); uvs.append(c)
		idx.append_array([base, base + 1, base + 2, base, base + 2, base + 3])
	arr = []; arr.resize(Mesh.ARRAY_MAX); arr[Mesh.ARRAY_VERTEX] = verts; arr[Mesh.ARRAY_TEX_UV] = uvs; arr[Mesh.ARRAY_INDEX] = idx
	var rm := ArrayMesh.new(); rm.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	ripple_mat = ShaderMaterial.new(); ripple_mat.shader = preload("res://shaders/ripple.gdshader")
	ripple_mat.set_shader_parameter("col", Color.html("8c97ab") if C.night else Color.html("c8d2dc")); ripple_mat.set_shader_parameter("amount", 0.45 if C.night else 0.38)
	var ri := MeshInstance3D.new(); ri.mesh = rm; ri.material_override = ripple_mat; ri.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ri.custom_aabb = AABB(Vector3(-1e5, -10, -1e5), Vector3(2e5, 200, 2e5)); add_child(ri)

## ambient particles for the landscape (one draw, all on the GPU): snow in the Alps (light flurries, heavier when
## it's grey or dark), sand blowing across the desert, leaves falling in the forest and the park, fireflies on
## warm nights. None when it rains (the rain has the screen).
func make_ambient(biome: String, C: Dictionary) -> void:
	if C.wet or Q.perf: return
	var kind := ""
	if biome == "alpine": kind = "snow"
	elif biome == "desert" and not C.night: kind = "sand"
	elif biome in ["forest", "italy"] and not C.night: kind = "leaves"
	elif biome in ["tropic", "isle", "park", "coast", "hills"] and (C.night or C.tod == "dusk"): kind = "fireflies"
	if kind == "": return
	var n: int = { "snow": 900, "sand": 500, "leaves": 160, "fireflies": 140 }[kind]
	if Q.low: n = n * 6 / 10
	var verts := PackedVector3Array(); var uvs := PackedVector2Array(); var cols := PackedColorArray(); var idx := PackedInt32Array()
	for k in n:
		var sd := Vector3(randf(), randf(), randf()); var w := randf(); var base := verts.size()
		for c in [Vector2(0, 0), Vector2(1, 0), Vector2(1, 1), Vector2(0, 1)]:
			verts.append(sd); uvs.append(c); cols.append(Color(w, 0, 0, 1))
		idx.append_array([base, base + 1, base + 2, base, base + 2, base + 3])
	var arr := []; arr.resize(Mesh.ARRAY_MAX); arr[Mesh.ARRAY_VERTEX] = verts; arr[Mesh.ARRAY_TEX_UV] = uvs; arr[Mesh.ARRAY_COLOR] = cols; arr[Mesh.ARRAY_INDEX] = idx
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	amb_mat = ShaderMaterial.new(); amb_mat.shader = preload("res://shaders/ambient.gdshader")
	var heavy: bool = C.night or C.wx == "overcast"
	match kind:
		"snow":
			amb_mat.set_shader_parameter("vel", Vector3(1.2, -2.2, 0.5)); amb_mat.set_shader_parameter("wobble", 0.9)
			amb_mat.set_shader_parameter("size", 0.3); amb_mat.set_shader_parameter("amount", (0.95 if heavy else 0.55) * (0.6 if C.night else 1.0))
			amb_mat.set_shader_parameter("col", Color(1, 1, 1)); amb_mat.set_shader_parameter("col2", Color(0.88, 0.93, 1.0))
			amb_mat.set_shader_parameter("box", Vector3(90, 30, 70))
		"sand":
			amb_mat.set_shader_parameter("vel", Vector3(9.0, 0.15, 2.5)); amb_mat.set_shader_parameter("wobble", 0.3)
			amb_mat.set_shader_parameter("size", 0.11); amb_mat.set_shader_parameter("stretch", 14.0); amb_mat.set_shader_parameter("amount", 0.42)
			amb_mat.set_shader_parameter("col", Color(0.96, 0.86, 0.66)); amb_mat.set_shader_parameter("col2", Color(0.9, 0.76, 0.55))
			amb_mat.set_shader_parameter("box", Vector3(90, 2.2, 70))
		"leaves":
			amb_mat.set_shader_parameter("vel", Vector3(1.0, -1.1, 0.3)); amb_mat.set_shader_parameter("wobble", 1.4)
			amb_mat.set_shader_parameter("size", 0.6); amb_mat.set_shader_parameter("spin", true); amb_mat.set_shader_parameter("amount", 0.95)
			amb_mat.set_shader_parameter("col", Color(0.95, 0.55, 0.15)); amb_mat.set_shader_parameter("col2", Color(0.8, 0.28, 0.12))
			amb_mat.set_shader_parameter("box", Vector3(90, 16, 70))
		"fireflies":
			amb_mat.set_shader_parameter("vel", Vector3(0.2, 0.1, 0.15)); amb_mat.set_shader_parameter("wobble", 1.2)
			amb_mat.set_shader_parameter("size", 0.45); amb_mat.set_shader_parameter("blink", true); amb_mat.set_shader_parameter("amount", 1.0)
			amb_mat.set_shader_parameter("col", Color(1.6, 1.8, 0.6)); amb_mat.set_shader_parameter("col2", Color(1.2, 1.9, 0.9))
			amb_mat.set_shader_parameter("box", Vector3(90, 4, 70)); amb_mat.set_shader_parameter("y0", 0.4)
	var mi := MeshInstance3D.new(); mi.mesh = m; mi.material_override = amb_mat; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-1e5, -10, -1e5), Vector3(2e5, 200, 2e5)); add_child(mi); amb_node = mi

var amb_node: MeshInstance3D

# ---------- emitters (track x/y map to world x/z) ----------
## a pile-up asks for hundreds of sparks and shards in one frame; past a budget per frame more add nothing you can
## see, only time on phones
var budget := 120
func spark(x: float, y: float, h: float, n: int, cvx: float, cvy: float) -> void:
	n = mini(n, budget); budget -= n
	for k in n:
		sparks.emit(Vector3(x, h, y), Vector3(cvx * 0.6 + (randf() - 0.5) * 9, 1 + randf() * 4, cvy * 0.6 + (randf() - 0.5) * 9), 0.25 + randf() * 0.4, Color(4, 2.6 + randf() * 0.8, 0.9), 1.0, now)

func shards(car: Car, lx: float, ly: float, n: int) -> void:
	n = mini(n, budget); budget -= n
	var c := cos(car.hd); var s := sin(car.hd); var x := car.x + c * lx - s * ly; var y := car.y + s * lx + c * ly
	for k in n:
		var b := 0.75 + randf() * 0.5
		glass.emit(Vector3(x + (randf() - 0.5) * 0.8, 0.7 + randf() * 0.5, y + (randf() - 0.5) * 0.8), Vector3(car.vx * 0.8 + (randf() - 0.5) * 6, 1 + randf() * 3, car.vy * 0.8 + (randf() - 0.5) * 6), 5 + randf() * 5, Color(0.8 * b, 0.9 * b, 1.0 * b), 1.0, now)

func puff(x: float, y: float, h: float, dark: bool, cvx: float, cvy: float) -> void:
	if thin < 1.0 and randf() > thin: return
	var g := (0.12 + randf() * 0.08) if dark else (0.72 + randf() * 0.15)
	smoke.emit(Vector3(x + (randf() - 0.5) * 0.6, h, y + (randf() - 0.5) * 0.6), Vector3(cvx * 0.3 + (randf() - 0.5), 1.2 + randf(), cvy * 0.3 + (randf() - 0.5)), 1.3 + randf() * 0.9, Color(g, g, g * 1.02), 1.3 if dark else 1.0, now)

func dust(x: float, y: float, cvx: float, cvy: float, big := false) -> void:
	if thin < 1.0 and randf() > thin: return
	var g := 0.88 + randf() * 0.24
	var sz := (1.25 + randf() * 0.5) if big else 0.9
	smoke.emit(Vector3(x + (randf() - 0.5) * 0.5, 0.4, y + (randf() - 0.5) * 0.5), Vector3(cvx * 0.25 + (randf() - 0.5) * 2, 0.6 + randf() * (1.8 if big else 1.0), cvy * 0.25 + (randf() - 0.5) * 2), (1.2 if big else 0.9) + randf() * 0.7, dust_col * g, sz, now)

const PARTY := [Color(1, 0.25, 0.4), Color(1, 0.85, 0.15), Color(0.2, 0.6, 1), Color(0.3, 0.95, 0.5), Color(0.8, 0.35, 1), Color(1, 1, 1)]
func confetti(p: Vector3) -> void:
	confetti_s.emit(p, Vector3(randf_range(-3, 3), randf_range(0, 3), randf_range(-3, 3)), 2.5 + randf() * 2.0, PARTY[randi() % PARTY.size()], 0.7 + randf() * 0.6, now)

func firework(p: Vector3) -> void:
	var c: Color = PARTY[randi() % PARTY.size()] * 3.0
	var n := 36 if Q.low else 60
	for k in n:
		var d := Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)).normalized() * randf_range(10.0, 14.0)
		fireworks.emit(p, d, 1.1 + randf() * 0.5, c, 1.0, now)
	Sound.firework()

## a car blowing apart: a fireball, a burst of sparks and glass, a column of smoke, a flash of light and a bang
func explode(car: Car) -> void:
	var p := Vector3(car.x, 0.7, car.y)
	for k in (26 if Q.low else 44):
		var d := Vector3(randf_range(-1, 1), randf_range(0.2, 1.2), randf_range(-1, 1)).normalized() * randf_range(2.5, 7.0)
		flames.emit(p + Vector3(randf_range(-0.6, 0.6), randf_range(0, 0.4), randf_range(-0.6, 0.6)), d + Vector3(car.vx, 0, car.vy) * 0.3,
			0.35 + randf() * 0.45, Color(5, 1.9 + randf() * 0.8, 0.35) if randf() < 0.8 else Color(5, 4, 2), 3.0 + randf() * 2.5, now)
	for k in (16 if Q.low else 28):
		smoke.emit(p + Vector3(randf_range(-0.8, 0.8), randf_range(0, 0.6), randf_range(-0.8, 0.8)), Vector3(randf_range(-1.5, 1.5) + car.vx * 0.2, 1.5 + randf() * 2.5, randf_range(-1.5, 1.5) + car.vy * 0.2),
			1.8 + randf() * 1.6, Color(0.14, 0.13, 0.14) if randf() < 0.7 else Color(0.35, 0.33, 0.33), 2.2 + randf() * 1.2, now)
	# a ring of dust thrown out along the ground by the blast
	for k in (12 if Q.low else 20):
		var a := TAU * k / (12.0 if Q.low else 20.0) + randf() * 0.2; var sp := randf_range(7.0, 10.0)
		smoke.emit(Vector3(car.x + cos(a) * 0.8, 0.3, car.y + sin(a) * 0.8), Vector3(cos(a) * sp, 0.4 + randf() * 0.6, sin(a) * sp), 0.7 + randf() * 0.4, dust_col * 1.05, 1.6 + randf() * 0.6, now)
	var sb := budget; budget = 999
	spark(car.x, car.y, 0.7, 70, car.vx, car.vy); shards(car, 0.0, 0.0, 36)
	budget = sb
	# the flash: a burst of big, short-lived glows (not a real light: a new light makes the GPU recompile the
	# shaders of everything it touches - in the browser that froze the game for seconds)
	for k in 3:
		flames.emit(p + Vector3(0, 0.6 + k * 0.3, 0), Vector3(car.vx * 0.2, 0.5, car.vy * 0.2), 0.22 + k * 0.08, Color(5, 3.2, 1.4), 16.0 - k * 4.0, now)
	Sound.explosion(car)
	burning.append([car, 0.0])
	_scorch(p)
	if car.is_player:
		shake = minf(2.0, shake + 1.4); Haptics.pulse(8, 60)

## the wreck keeps burning for a while after the blast, then smoulders
var burning: Array = []
func _burn(dt: float) -> void:
	for i in range(burning.size() - 1, -1, -1):
		var b: Array = burning[i]; b[1] += dt
		var car: Car = b[0]; var t: float = b[1]
		if t > 9.0 or not is_instance_valid(car):
			burning.remove_at(i); continue
		var heat := clampf(1.0 - t / 7.0, 0.0, 1.0)
		var p := Vector3(car.x, 0.45, car.y)
		if randf() < heat * (0.5 if Q.low else 0.9):
			flames.emit(p + Vector3(randf_range(-0.7, 0.7), randf() * 0.3, randf_range(-0.5, 0.5)), Vector3(randf_range(-0.4, 0.4), 1.4 + randf() * 1.6, randf_range(-0.4, 0.4)),
				0.3 + randf() * 0.35, Color(5, 1.7 + randf() * 0.8, 0.3), 1.6 + randf() * 1.4 * heat, now)
		if randf() < (0.25 if Q.low else 0.45):
			smoke.emit(p + Vector3(randf_range(-0.5, 0.5), 0.5, randf_range(-0.5, 0.5)), Vector3(randf_range(-0.3, 0.3) + 0.6, 1.6 + randf(), randf_range(-0.3, 0.3)),
				2.2 + randf() * 1.5, Color(0.13, 0.12, 0.13).lerp(Color(0.42, 0.4, 0.4), 1.0 - heat), 1.8 + randf(), now)

## a burnt patch on the tarmac where a car blew up
## made once with the race (and drawn invisibly on the grid, see Race._prewarm), so the blast compiles nothing
var scorch_mat: StandardMaterial3D
func get_scorch_mat() -> StandardMaterial3D:
	if scorch_mat == null:
		var m := StandardMaterial3D.new(); m.albedo_texture = load("res://tex/glow.png"); m.albedo_color = Color(0.03, 0.025, 0.03, 0.85)
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		scorch_mat = m
	return scorch_mat
func _scorch(p: Vector3) -> void:
	var q := MeshInstance3D.new(); var qm := QuadMesh.new(); qm.size = Vector2(6.5, 6.5); q.mesh = qm
	q.material_override = get_scorch_mat(); q.rotation = Vector3(-PI / 2, randf() * TAU, 0); q.position = Vector3(p.x, 0.035, p.z); q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(q)

func rumble(k: float) -> void:
	rumble_k = maxf(rumble_k, k)

func spray_at(x: float, y: float, cvx: float, cvy: float, big: bool) -> void:
	if spray == null or (thin < 1.0 and randf() > thin): return
	var red := 0.35 if (W.night and randf() < 0.35) else 0.0
	spray.emit(Vector3(x - cvx * 0.04 + (randf() - 0.5) * 0.5, 0.25 + randf() * 0.2, y - cvy * 0.04 + (randf() - 0.5) * 0.5), Vector3(cvx * 0.55 + (randf() - 0.5) * 2.4, 0.6 + randf() * 1.3, cvy * 0.55 + (randf() - 0.5) * 2.4),
		0.6 + randf() * 0.6, Color(minf(1.5, spray_col.r + red), spray_col.g * (1 - red), spray_col.b * (1 - red)), 1.75 if big else 1.0, now)

func flame(car: Car) -> void:
	var c := cos(car.hd); var s := sin(car.hd); var lx := -car.L2 - 0.18; var lz := -car.W2 * 0.54
	var x := car.x + c * lx - s * lz; var y := car.y + s * lx + c * lz
	for k in 9:
		var sp := 3 + randf() * 5; var hot := randf()
		flames.emit(Vector3(x, 0.26 + randf() * 0.06, y), Vector3(car.vx - c * sp + (randf() - 0.5), 0.4 + randf() * 0.6, car.vy - s * sp + (randf() - 0.5)), 0.06 + randf() * 0.1,
			Color(1.2, 1.6, 5) if hot < 0.3 else Color(5, 1.9, 0.35), 1.0, now)

## A tyre mark is one continuous ribbon along the wheel's path - no pieces laid end to end, so no joins and no
## dashes - in a see-through dark grey that darkens with how hard the tyre is sliding, softened at its edges and
## faded in where it starts and out where it ends, so it reads as rubber laid into the tarmac. Ribbons are cut into
## short pieces as they're laid (each piece continues exactly where the last ended); finished pieces are merged
## into one mesh at a time, and the oldest marks go once there are a lot.
func skid(Wd: Dictionary, x: float, y: float, gouge: bool, slip := 1.0, h_exact := NAN) -> void:
	var cur := Vector2(x, y)
	var rb = Wd.get("rib")
	if rb != null and Vector2(rb.last.x, rb.last.z).distance_to(cur) > 4.0:
		skid_end(Wd); rb = null
	var k := clampf((slip - 0.3) / 0.6, 0.0, 1.0)
	var col := Color(0.55, 0.55, 0.55, 0.7) if gouge else (Color(0.12, 0.12, 0.13, 0.16 + 0.24 * k) if skid_wet else Color(0.16, 0.16, 0.17, 0.11 + 0.22 * k))
	# (on banking, the surface's exact height: the coarse lookup grid put marks under the tarmac in places and
	# above it in others - a saw-tooth of dark streaks across every banked corner)
	var hb := h_exact if not is_nan(h_exact) else (bank_T.h_at(x, y) if bank_T != null else 0.0)
	var h := hb + (0.06 if hb > 0.02 else 0.045)   # (clear of every line painted on the road: no flicker)
	var p3 := Vector3(x, h, y)
	if rb == null:
		rb = { "pts": PackedVector3Array([p3]), "cols": PackedColorArray([Color(col, 0.0)]), "last": p3, "prev": null, "mi": null, "dirty": false, "acc": 0.0 }
		Wd["rib"] = rb; skid_live.append(rb)
		return
	if Vector2(rb.last.x, rb.last.z).distance_to(cur) < 0.4: return
	# (packed arrays are values: take them out, add, put them back)
	var pa: PackedVector3Array = rb.pts; var ca: PackedColorArray = rb.cols
	pa.append(p3); ca.append(col); rb.pts = pa; rb.cols = ca
	rb.last = p3; rb.dirty = true
	if pa.size() >= SKID_N:
		# this piece is full: keep it, and carry the line on from its last point
		var pts: PackedVector3Array = rb.pts; var cols: PackedColorArray = rb.cols
		_rib_build(rb)
		skid_live.erase(rb); skid_done.append(rb)
		var nb := { "pts": PackedVector3Array([pts[pts.size() - 1]]), "cols": PackedColorArray([cols[cols.size() - 1]]), "last": p3, "prev": pts[pts.size() - 2], "mi": null, "dirty": false, "acc": 0.0 }
		Wd["rib"] = nb; skid_live.append(nb)
		if skid_done.size() >= 12: _rib_merge()

## the wheel's gripping again: fade the ribbon out over its last point
func skid_end(Wd: Dictionary) -> void:
	var rb = Wd.get("rib")
	Wd["rib"] = null
	if rb == null: return
	var cols: PackedColorArray = rb.cols
	if cols.size() < 2:
		skid_live.erase(rb)
		if rb.mi != null: (rb.mi as Node).queue_free()
		return
	cols[cols.size() - 1] = Color(cols[cols.size() - 1], 0.0); rb.cols = cols
	_rib_build(rb)
	skid_live.erase(rb); skid_done.append(rb)
	if skid_done.size() >= 12: _rib_merge()

func _rib_arrays(rb: Dictionary, V: PackedVector3Array, C: PackedColorArray, U: PackedVector2Array, Nn: PackedVector3Array, I: PackedInt32Array, along0: float) -> float:
	var pts: PackedVector3Array = rb.pts; var cols: PackedColorArray = rb.cols
	var n := pts.size(); var base := V.size(); var along := along0
	for q in n:
		var a: Vector3 = pts[q - 1] if q > 0 else (rb.prev if rb.prev != null else pts[q])
		var b: Vector3 = pts[q + 1] if q < n - 1 else pts[q]
		var tg := Vector2(b.x - a.x, b.z - a.z)
		if tg.length() < 0.001: tg = Vector2(1, 0)
		tg = tg.normalized()
		var sd := Vector3(-tg.y, 0.0, tg.x) * SKID_W
		if q > 0: along += Vector2(pts[q].x - pts[q - 1].x, pts[q].z - pts[q - 1].z).length()
		V.append(pts[q] - sd); V.append(pts[q] + sd)
		C.append(cols[q]); C.append(cols[q])
		U.append(Vector2(along, 0.0)); U.append(Vector2(along, 1.0))
		Nn.append(Vector3.UP); Nn.append(Vector3.UP)
		if q > 0:
			var o := base + (q - 1) * 2
			I.append_array(PackedInt32Array([o, o + 1, o + 2, o + 1, o + 3, o + 2]))
	return along

func _rib_mesh(list: Array) -> ArrayMesh:
	var V := PackedVector3Array(); var C := PackedColorArray(); var U := PackedVector2Array(); var Nn := PackedVector3Array(); var I := PackedInt32Array()
	for rb in list: _rib_arrays(rb, V, C, U, Nn, I, 0.0)
	if I.is_empty(): return null
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = V; arr[Mesh.ARRAY_COLOR] = C; arr[Mesh.ARRAY_TEX_UV] = U; arr[Mesh.ARRAY_NORMAL] = Nn; arr[Mesh.ARRAY_INDEX] = I
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

func _rib_build(rb: Dictionary) -> void:
	rb.dirty = false
	var m := _rib_mesh([rb])
	if m == null: return
	if rb.mi == null:
		var mi := MeshInstance3D.new(); mi.material_override = skid_mat; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi); rb.mi = mi
	(rb.mi as MeshInstance3D).mesh = m

## finished pieces become one mesh (one draw); past ~2.5 km of marks the oldest are wiped
func _rib_merge() -> void:
	var m := _rib_mesh(skid_done)
	for rb in skid_done:
		if rb.mi != null: (rb.mi as Node).free()
	skid_done.clear()
	if m == null: return
	var mi := MeshInstance3D.new(); mi.mesh = m; mi.material_override = skid_mat; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(mi); skid_old.append(mi)
	while skid_old.size() > 24: (skid_old.pop_front() as Node).free()

## the ribbons being laid are redrawn a few times a second, not on every point
func _skid_tick(dt: float) -> void:
	for rb in skid_live:
		if not rb.dirty: continue
		_rib_build(rb)

func crash(sev: float, car: Car) -> void:
	Sound.crash(sev, car)
	if car and not car.is_player: return
	shake = minf(1.2, shake + sev * 0.06)
	if sev > 0.8: Haptics.pulse(5 if sev > 8 else (3 if sev > 4 else 1), 30 if sev > 4 else 15)

## lost parts become rigid bodies: they tumble, bounce on their corners, slide, roll (wheels), hit the barriers and
## get punted by cars before settling where they land
func debris(node: Node3D, car: Car, power: float, is_wheel: bool, blast := Vector3.INF) -> void:
	var gx := node.global_transform
	var dup: Node3D = node.duplicate()
	if dup is MeshInstance3D and (dup as MeshInstance3D).material_override:
		(dup as MeshInstance3D).material_override = (dup as MeshInstance3D).material_override.duplicate()
	dup.position = Vector3.ZERO; dup.rotation = Vector3.ZERO; dup.visible = true
	var rb := RigidBody3D.new(); rb.mass = 18.0 if is_wheel else 6.0
	var pm := PhysicsMaterial.new(); pm.bounce = 0.3 if is_wheel else 0.18; pm.friction = 0.9 if is_wheel else 0.6; rb.physics_material_override = pm
	rb.add_child(dup)
	var cs := CollisionShape3D.new()
	if is_wheel:
		var cy := CylinderShape3D.new(); cy.radius = car.r; cy.height = 0.26; cs.shape = cy; cs.rotation = Vector3(PI / 2, 0, 0)
	else:
		var ab := _aabb(dup)
		var bx := BoxShape3D.new(); bx.size = ab.size.max(Vector3(0.05, 0.05, 0.05)); cs.shape = bx; cs.position = ab.get_center()
	rb.add_child(cs)
	rb.collision_layer = 2; rb.collision_mask = 1 | 2 | 4
	add_child(rb)
	rb.global_transform = Transform3D(gx.basis.orthonormalized(), gx.origin)
	var side := (randf() - 0.5) * 2
	var v := Vector3(car.vx * (0.65 + randf() * 0.3) + side * 2.5 * power, 1.5 + randf() * 3.5 * power, car.vy * (0.65 + randf() * 0.3) - side * 2.5 * power)
	if blast != Vector3.INF:   # thrown outward from the blast, not just along with the car
		var ctr := rb.global_transform * _aabb(dup).get_center()
		var out := ctr - blast; out.y = 0.0
		v = Vector3(car.vx * 0.5, 0, car.vy * 0.5) + out.normalized() * randf_range(3.0, 6.0) * power * 0.6 + Vector3(0, randf_range(4.0, 8.0) * power * 0.55, 0)
	rb.linear_velocity = v
	var av := Vector3(randf() - 0.5, randf() - 0.5, randf() - 0.5) * 9.0 * power
	if is_wheel: av += Vector3.UP.cross(Vector3(v.x, 0, v.z)) / car.r
	rb.angular_velocity = av
	debris_list.append(rb)
	if debris_list.size() > (22 if Q.low else 48):
		var old: RigidBody3D = debris_list.pop_front(); old.queue_free()

func _aabb(n: Node3D) -> AABB:
	var ab := AABB(); var first := true
	for c in [n] + n.find_children("*", "MeshInstance3D", true, false):
		if c is MeshInstance3D and (c as MeshInstance3D).mesh:
			var a := (c as MeshInstance3D).mesh.get_aabb()
			var t: Transform3D = (c as Node3D).transform if c != n else Transform3D.IDENTITY
			a = t * a
			ab = a if first else ab.merge(a); first = false
	return ab

func update(dt: float, focus: Vector2) -> void:
	_skid_tick(dt)
	now += dt; budget = 60 if Q.low else 120
	for s in [sparks, flames, glass, smoke, spray, confetti_s, fireworks]:
		if s == null: continue
		var live: bool = now < s.until
		if s.node.visible != live: s.node.visible = live
		if live: s.mat.set_shader_parameter("now", now)
	if not burning.is_empty(): _burn(dt)
	shake *= pow(0.04, dt)
	rumble_k *= pow(0.0005, dt)
	if amb_mat: amb_mat.set_shader_parameter("focus", focus + Vector2(0, 8))
	if rain_mat:
		rain_mat.set_shader_parameter("now", now); rain_mat.set_shader_parameter("focus", focus + Vector2(0, 8))
		ripple_mat.set_shader_parameter("now", now); ripple_mat.set_shader_parameter("focus", focus + Vector2(0, 8))
		flash_t += dt; next_bolt -= dt
		if next_bolt <= 0:
			flash_t = 0.0; next_bolt = 12 + randf() * 22
			var dist := randf()
			get_tree().create_timer(0.3 + dist * 2.6).timeout.connect(func(): Sound.thunder(dist))

func flash() -> float:
	var t := flash_t
	if t < 0.07: return 1.0
	if t < 0.14: return 0.15
	if t < 0.22: return 0.75
	return maxf(0.0, 1.0 - (t - 0.22) * 3.5) * 0.6
