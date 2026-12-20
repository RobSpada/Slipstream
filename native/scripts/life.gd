class_name Life
extends Node3D
## Life around the track: the grandstand crowd bobs, and jumps up as the player goes by (and all together at the
## finish); marshals wave their flags, frantically yellow when a car's stopped or spinning near their post; a flock
## of birds crosses the sky now and then; confetti and fireworks when the player takes the flag.
## Everything is one MultiMesh or a shader uniform: a couple of draw calls, a handful of numbers per frame.

static var _crowd_mat: ShaderMaterial
static func crowd_mat() -> ShaderMaterial:
	if _crowd_mat == null:
		_crowd_mat = ShaderMaterial.new(); _crowd_mat.shader = preload("res://shaders/crowd.gdshader")
	return _crowd_mat

## a person: body and head (the shader paints the head skin-coloured, the body takes the instance colour)
static func person_mesh() -> ArrayMesh:
	var b := Geo.Builder.new()
	b.add(Geo.rbox(0.46, 0.5, 0.34), Color(1, 1, 1), "t", Geo.M(0, -0.1, 0))
	b.add(Geo.rbox(0.12, 0.42, 0.12), Color(1, 1, 1), "t", Geo.M(-0.29, 0.02, 0, 0, 0, 0.35))
	b.add(Geo.rbox(0.12, 0.42, 0.12), Color(1, 1, 1), "t", Geo.M(0.29, 0.02, 0, 0, 0, -0.35))
	b.add(Geo.rbox(0.28, 0.28, 0.26), Color(1, 1, 1), "t", Geo.M(0, 0.33, 0))
	return b.build()

## a stand full of people seen from the blimp: just a body and a head (24 triangles instead of a few hundred)
static func person_lo_mesh() -> ArrayMesh:
	var b := Geo.Builder.new()
	b.add(Geo.box(0.46, 0.5, 0.34), Color(1, 1, 1), "t", Geo.M(0, -0.1, 0))
	b.add(Geo.box(0.28, 0.28, 0.26), Color(1, 1, 1), "t", Geo.M(0, 0.33, 0))
	return b.build()

var race: Node
var flags: MultiMesh; var flag_base: Array = []; var flag_pos: Array = []; var flag_state: PackedFloat32Array
var birds: MultiMesh; var bird_node: MultiMeshInstance3D
var flock_t := 12.0; var flock_on := false; var flock_p := Vector3.ZERO; var flock_v := Vector3.ZERO
var bird_off: Array = []
var party_t := -1.0; var party_next := 0.0
var cheer_all := 0.0
var hz_t := 0.0

func setup(r: Node, flag_list: Array, biome: String, night: bool) -> void:
	race = r
	# ---- marshal flags: a subdivided quad that the shader waves
	if flag_list.size():
		var st := SurfaceTool.new(); st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var cols := 6; var W := 0.9; var H := 0.6
		for c in cols:
			var x0 := W * c / cols; var x1 := W * (c + 1) / cols
			var q := [Vector3(x0, -H / 2, 0), Vector3(x1, -H / 2, 0), Vector3(x1, H / 2, 0), Vector3(x0, H / 2, 0)]
			for k in [0, 1, 2, 0, 2, 3]:
				st.set_normal(Vector3(0, 0, 1)); st.set_uv(Vector2(q[k].x / W, 0)); st.add_vertex(q[k])
		flags = MultiMesh.new(); flags.transform_format = MultiMesh.TRANSFORM_3D; flags.use_colors = true; flags.use_custom_data = true
		flags.mesh = st.commit(); flags.instance_count = flag_list.size()
		flag_state = PackedFloat32Array(); flag_state.resize(flag_list.size())
		for i in flag_list.size():
			var it: Array = flag_list[i]
			flags.set_instance_transform(i, it[0]); flags.set_instance_color(i, it[1]); flags.set_instance_custom_data(i, Color(0.3, i * 1.7, 0, 0))
			flag_base.append(it[1]); flag_pos.append(Vector2((it[0] as Transform3D).origin.x, (it[0] as Transform3D).origin.z))
		var fm := ShaderMaterial.new(); fm.shader = preload("res://shaders/flag.gdshader")
		var fi := MultiMeshInstance3D.new(); fi.multimesh = flags; fi.material_override = fm; fi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(fi)
	# ---- birds: gulls by the water and at the docks, dark birds (crows, kites, vultures) elsewhere
	var bb := Geo.Builder.new(); var gull := biome in ["coast", "isle", "city", "park"]
	var bc := Color(0.95, 0.95, 0.97) if gull else Color(0.18, 0.17, 0.2)
	if night: bc = bc * 0.4
	bb.add(PackedVector3Array([Vector3(0.35, 0, 0), Vector3(-0.3, 0, 0.12), Vector3(-0.3, 0, -0.12)]), bc)
	for s: float in [-1.0, 1.0]:
		var w := PackedVector3Array([Vector3(0.15, 0, 0), Vector3(-0.15, 0, 0), Vector3(-0.05, 0, s * 0.9)])
		bb.add(w, bc); bb.add(PackedVector3Array([w[0], w[2], w[1]]), bc * 0.85)
	birds = MultiMesh.new(); birds.transform_format = MultiMesh.TRANSFORM_3D; birds.mesh = bb.build(); birds.instance_count = 7
	var bm := ShaderMaterial.new(); bm.shader = preload("res://shaders/bird.gdshader")
	bird_node = MultiMeshInstance3D.new(); bird_node.multimesh = birds; bird_node.material_override = bm; bird_node.visible = false
	bird_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if Q.low else GeometryInstance3D.SHADOW_CASTING_SETTING_ON
	bird_node.custom_aabb = AABB(Vector3(-80, -10, -80), Vector3(160, 40, 160))
	add_child(bird_node)
	for i in 7:
		var row := (i + 1) / 2; var sd := -1.0 if i % 2 else 1.0
		bird_off.append(Vector3(-row * 2.2, randf() * 0.8, sd * row * 2.0) if i > 0 else Vector3.ZERO)
		# drawn (under the ground) for the first second, so their shader is compiled before the start
		birds.set_instance_transform(i, Transform3D(Basis(), Vector3(0, -6, 0)))
	bird_node.visible = true

## called every frame by the race with the player and the field
func tick(dt: float, P: Car, cars: Array, time: float) -> void:
	var cm := crowd_mat()
	cm.set_shader_parameter("cheer_at", Vector2(P.ix, P.iy))
	cheer_all = maxf(0.0, cheer_all - dt * 0.12)
	cm.set_shader_parameter("cheer_all", cheer_all)
	# ---- flags (checked four times a second)
	hz_t -= dt
	if flags and hz_t <= 0.0:
		hz_t = 0.25
		var hz: Array = []
		for c: Car in cars:
			if c.finished: continue
			if c.wrecked or c.spin_t > 0.0 or (time > 6.0 and c.speed < 4.0 and not c.retired):
				hz.append(Vector2(c.x, c.y))
		for i in flag_pos.size():
			var near := false
			for h: Vector2 in hz:
				if (flag_pos[i] as Vector2).distance_to(h) < 70.0: near = true; break
			var want := 1.0 if near else 0.0
			if want != flag_state[i]:
				flag_state[i] = want
				flags.set_instance_color(i, Color(1.0, 0.85, 0.1) if near else flag_base[i])
				flags.set_instance_custom_data(i, Color(1.0 if near else 0.3, i * 1.7, 0, 0))
	# ---- birds
	flock_t -= dt
	if not flock_on and bird_node.visible and time > 1.0: bird_node.visible = false
	if not flock_on and flock_t <= 0.0 and P.speed > 5.0:
		flock_on = true; bird_node.visible = true
		var dir := Vector2(randf_range(-1, 1), randf_range(-1, 1)).normalized()
		flock_v = Vector3(dir.x, 0, dir.y) * randf_range(8.0, 11.0)
		flock_p = Vector3(P.ix, randf_range(16.0, 22.0), P.iy) - flock_v.normalized() * 55.0 + Vector3(randf_range(-10, 10), 0, randf_range(-6, 6))
	if flock_on:
		flock_p += flock_v * dt
		var yaw := atan2(-flock_v.z, flock_v.x)
		var bs := Basis(Vector3.UP, yaw)
		for i in 7:
			var o: Vector3 = bs * bird_off[i]
			birds.set_instance_transform(i, Transform3D(bs.scaled(Vector3(1.6, 1.6, 1.6)), flock_p + o * 1.6 + Vector3(0, sin(time * 1.3 + i) * 0.3, 0)))
		if Vector2(flock_p.x - P.ix, flock_p.z - P.iy).length() > 110.0:
			flock_on = false; bird_node.visible = false; flock_t = randf_range(18.0, 34.0)
	# ---- the finish party
	if party_t >= 0.0:
		party_t += dt; party_next -= dt
		var fx: Fx = Fx.i
		if fx and party_t < 6.0:
			for k in int(dt * 120.0 + randf()):
				var p := Vector3(P.ix + randf_range(-18, 18), 8.0 + randf() * 5.0, P.iy + randf_range(-12, 10))
				fx.confetti(p)
			if party_next <= 0.0:
				party_next = randf_range(0.35, 0.7)
				fx.firework(Vector3(P.ix + randf_range(-22, 22), randf_range(12.0, 18.0), P.iy + randf_range(-16, 2)))

func celebrate() -> void:
	if party_t < 0.0:
		party_t = 0.0; cheer_all = 1.0; Sound.cheer(); Sound.win()
