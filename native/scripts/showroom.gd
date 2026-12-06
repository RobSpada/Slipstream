extends Node3D
## The garage behind the menus: the current car (with its paint and damage) on a lit turntable, in a workshop
## with shutter doors, tool walls, tyre racks and a neon sign, spotlights from above. After a podium finish the
## car stands on the podium step with confetti falling.

var car: Car
var cam: Camera3D
var ang := 0.6
var shown := ""
var menu_side := false
# drag to spin, on every menu screen: a drag that starts outside the menu panel turns the car, a flick keeps
# it turning, and it eases back into the slow idle spin
const IDLE := 0.35
var vel := IDLE; var drag_id := -1; var dragging := false; var d0 := Vector2.ZERO; var ui_ref

func _ready() -> void:
	var we := WorldEnvironment.new(); var env := Environment.new(); we.environment = env; add_child(we)
	var sky := Sky.new(); var sm := ShaderMaterial.new(); sm.shader = preload("res://shaders/sky.gdshader")
	sm.set_shader_parameter("top", Color.html("8d959c")); sm.set_shader_parameter("hor", Color.html("6f777e")); sm.set_shader_parameter("gnd", Color.html("3c4146"))
	sm.set_shader_parameter("sun_e", 0.0)
	var spots := PackedVector3Array([Vector3(0.1, 1, 0.15).normalized(), Vector3(1, 0.3, 0.7).normalized(), Vector3(-1, 0.35, -0.4).normalized(), Vector3(0.2, 0.15, -1).normalized()])
	sm.set_shader_parameter("spots", spots); sm.set_shader_parameter("spot_n", 4); sm.set_shader_parameter("spot_e", 3.0)
	sky.sky_material = sm; env.sky = sky; env.background_mode = Environment.BG_COLOR; env.background_color = Color.html("2a2733")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY; env.ambient_light_energy = 0.42; env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES; env.tonemap_exposure = 0.95; env.glow_enabled = not Q.low; env.glow_intensity = 0.2
	var key := DirectionalLight3D.new(); key.light_energy = 1.1; key.shadow_enabled = true; key.look_at_from_position(Vector3(4, 10, 6), Vector3.ZERO, Vector3.UP); add_child(key)
	var floor_mi := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 4.2; cm.bottom_radius = 4.2; cm.height = 0.02; cm.radial_segments = 64; floor_mi.mesh = cm
	var fm := StandardMaterial3D.new(); fm.albedo_color = Color.html("d6cfe8"); fm.roughness = 0.6; Race.toon(fm); floor_mi.material_override = fm; floor_mi.position.y = -0.01; add_child(floor_mi)
	var ring := MeshInstance3D.new(); var tm := TorusMesh.new(); tm.inner_radius = 4.2; tm.outer_radius = 4.35; tm.rings = 64; ring.mesh = tm
	var rm := StandardMaterial3D.new(); rm.albedo_color = Color.html("C80ADC"); rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; ring.material_override = rm; ring.scale.y = 0.05; add_child(ring)
	_garage()
	cam = Camera3D.new(); cam.fov = 40; add_child(cam)
	Ink.attach(cam, false, Color(1, 0.96, 0.9, 0.0), 0.2)

func activate() -> void:
	cam.make_current(); refresh(true)

func refresh(force := false) -> void:
	var id: String = Save.S.current; var c: Dictionary = Save.S.cars[id]
	var key := id + JSON.stringify(c.dmg) + str(c.paint) + JSON.stringify(c.get("style"))
	if not force and key == shown: return
	shown = key
	if car: car.free_visual()
	car = Car.new(D.car_by_id(id), { "name": "You", "color": c.paint, "up": c.up, "dmg": c.dmg, "style": Progress.style_of(c) })
	car.build_visual(self, load("res://tex/scratch.png"), load("res://tex/crack.png"), load("res://tex/num_1.png"), load("res://tex/banner.png"))
	car.mech.visible = car.mech.visible
	car.render(1.0)
	car_lift()

func _input(e: InputEvent) -> void:
	if not visible or car == null: return
	if e is InputEventScreenTouch:
		if e.pressed and drag_id < 0:
			if ui_ref != null and ui_ref.blocks(e.position): return
			drag_id = e.index; dragging = false; d0 = e.position
		elif not e.pressed and e.index == drag_id:
			drag_id = -1
			if dragging: get_viewport().set_input_as_handled()
			dragging = false
	elif e is InputEventScreenDrag and e.index == drag_id:
		if not dragging and absf(e.position.x - d0.x) > 8.0: dragging = true
		if dragging:
			var k := 5.5 / maxf(get_viewport().get_visible_rect().size.x, 1.0)
			ang += e.relative.x * k
			vel = clampf(e.velocity.x * k * 0.8, -5.0, 5.0)
			get_viewport().set_input_as_handled()

func _process(dt: float) -> void:
	if not visible or car == null: return
	if not dragging:
		ang += vel * dt
		vel = lerpf(vel, IDLE if vel >= 0 else -IDLE, 1.0 - exp(-dt * 1.6))
	var vs := get_viewport().get_visible_rect().size
	var r := 7.2
	cam.position = Vector3(cos(ang) * r, 2.6, sin(ang) * r)
	cam.look_at(Vector3(0, 0.45, 0), Vector3.UP)
	# keep the car in the left part of the screen while the menu panel sits on the right
	var wide := vs.x / vs.y > 1.6
	cam.h_offset = (2.3 if menu_side else 1.35) if wide else 0.0

# ---------------- the garage ----------------
var podium_n: Node3D; var confetti: CPUParticles3D; var lights_mat: ShaderMaterial
var place := 0

func _garage() -> void:
	var b := Geo.Builder.new(); var R := 15.0; var n := 16; var H := 7.5
	var wall := Color.html("c9c3d8"); var wall2 := Color.html("bdb6cf"); var base := Color.html("4a4658")
	# polished floor, darker outside the turntable
	var fl := MeshInstance3D.new(); var fc := CylinderMesh.new(); fc.top_radius = R + 0.5; fc.bottom_radius = R + 0.5; fc.height = 0.02; fc.radial_segments = n
	fl.mesh = fc; var fm := StandardMaterial3D.new(); fm.albedo_color = Color.html("58546a"); fm.albedo_texture = load("res://tex/noise_pave.png"); fm.uv1_scale = Vector3(5, 5, 1)
	fm.roughness = 0.35; Race.toon(fm); fl.material_override = fm; fl.position.y = -0.03; add_child(fl)
	for i in n:
		var a0 := i * TAU / n; var a1 := (i + 1) * TAU / n; var am := (a0 + a1) * 0.5
		var p0 := Vector3(cos(a0) * R, 0, sin(a0) * R); var p1 := Vector3(cos(a1) * R, 0, sin(a1) * R)
		var c := wall if i % 2 == 0 else wall2
		b.add(PackedVector3Array([p0, p1 + Vector3(0, H, 0), p1, p0, p0 + Vector3(0, H, 0), p1 + Vector3(0, H, 0)]), c)
		b.add(PackedVector3Array([p0 * 0.995, p1 * 0.995 + Vector3(0, 1.0, 0), p1 * 0.995, p0 * 0.995, p0 * 0.995 + Vector3(0, 1.0, 0), p1 * 0.995 + Vector3(0, 1.0, 0)]), base)
		var mid := Vector3(cos(am), 0, sin(am)); var inw := -mid; var yaw := -am - PI / 2
		var at := func(off: Vector3) -> Transform3D: return Transform3D(Basis(Vector3.UP, yaw), mid * (R - 0.25) + off)
		match i % 4:
			0:   # shutter door
				for k in 12:
					b.add(Geo.box(4.6, 0.3, 0.12), Color.html("c5cbd6") if k % 2 else Color.html("b5bcc8"), "t", at.call(Vector3(0, 0.25 + k * 0.38, 0)))
				b.add(Geo.box(5.0, 0.4, 0.3), Color.html("ffd21f"), "t", at.call(Vector3(0, 4.9, 0)))
			1:   # tool wall: red cabinet + pegboard
				b.add(Geo.box(3.2, 1.6, 0.8), Color.html("d23a2a"), "t", at.call(inw * 0.3 + Vector3(0, 0.8, 0)))
				for k in 4: b.add(Geo.box(3.0, 0.05, 0.05), Color.html("8a2020"), "t", at.call(inw * 0.71 + Vector3(0, 0.3 + k * 0.36, 0)))
				b.add(Geo.box(3.6, 2.0, 0.08), Color.html("c9b48a"), "t", at.call(Vector3(0, 2.8, 0)))
				for k in 6: b.add(Geo.box(0.12, 0.6 + (k % 3) * 0.2, 0.08), Color.html("5d636e"), "t", at.call(inw * 0.08 + Vector3(-1.4 + k * 0.55, 2.8, 0)))
			2:   # tyre rack
				for col in 3:
					for row in 3:
						b.add(Geo.cylinder(0.38, 0.38, 0.28, 10), Color.html("26262b"), "t", at.call(inw * 0.4 + Vector3(-1.1 + col * 1.1, 0.42 + row * 0.82, 0)) * Geo.M(0, 0, 0, PI / 2, 0, 0))
				b.add(Geo.box(3.6, 0.08, 0.9), Color.html("5d636e"), "t", at.call(inw * 0.4 + Vector3(0, 2.5, 0)))
			3:   # poster frames
				b.add(Geo.box(2.2, 1.4, 0.06), Color.html("2a6cff"), "t", at.call(Vector3(-1.2, 3.0, 0)))
				b.add(Geo.box(2.2, 1.4, 0.06), Color.html("ff8a1a"), "t", at.call(Vector3(1.3, 3.0, 0)))
	var room := MeshInstance3D.new(); room.mesh = b.build(); var rm := StandardMaterial3D.new(); rm.vertex_color_use_as_albedo = true; rm.roughness = 0.9
	rm.cull_mode = BaseMaterial3D.CULL_DISABLED; Race.toon(rm); room.material_override = rm; add_child(room)
	# neon signs: the logo atlas glowing magenta on dark panels, on four walls
	var nm := StandardMaterial3D.new(); nm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; nm.albedo_texture = load("res://tex/grass_logos.png")
	nm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; nm.albedo_color = Color(1.6, 0.35, 1.8); nm.cull_mode = BaseMaterial3D.CULL_DISABLED
	for k in 4:
		var a := (k * 4 + 2.5) * TAU / n
		var mid := Vector3(cos(a), 0, sin(a))
		var q := MeshInstance3D.new(); var qm := QuadMesh.new(); qm.size = Vector2(5.2, 1.3); q.mesh = qm
		var mat := nm.duplicate() as StandardMaterial3D; mat.uv1_scale = Vector3(1, 0.25, 1); mat.uv1_offset = Vector3(0, 0.25 * (k % 4), 0)
		if k % 2: mat.albedo_color = Color(0.4, 1.4, 1.8)
		q.material_override = mat; q.position = mid * (R - 0.4) + Vector3(0, 5.3, 0); q.rotation.y = -a - PI / 2 + PI
		add_child(q)
	# turntable: a ring of lights chasing round its rim
	var tl := MeshInstance3D.new(); var tq := TorusMesh.new(); tq.inner_radius = 4.25; tq.outer_radius = 4.5; tq.rings = 96; tl.mesh = tq; tl.scale.y = 0.06
	lights_mat = ShaderMaterial.new(); lights_mat.shader = preload("res://shaders/chase.gdshader"); tl.material_override = lights_mat; add_child(tl)
	# spotlight beams from the ceiling
	var bm := StandardMaterial3D.new(); bm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; bm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	bm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD; bm.albedo_color = Color(1.0, 0.92, 1.0, 0.05); bm.cull_mode = BaseMaterial3D.CULL_DISABLED; bm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	for k in 3:
		var a := k * TAU / 3 + 0.4
		var cone := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 0.25; cm.bottom_radius = 2.6; cm.height = 9.0; cm.cap_top = false; cm.cap_bottom = false
		cone.mesh = cm; cone.material_override = bm; cone.position = Vector3(cos(a) * 1.4, 4.5, sin(a) * 1.4)
		cone.rotation = Vector3(sin(a) * 0.16, 0, -cos(a) * 0.16); add_child(cone)
	var fill := OmniLight3D.new(); fill.light_color = Color.html("d07aff"); fill.light_energy = 0.8; fill.omni_range = 14.0; fill.position = Vector3(-4, 3, -5); add_child(fill)
	# the podium (hidden until a top-three finish)
	podium_n = Node3D.new(); podium_n.visible = false; add_child(podium_n)
	var pd := MeshInstance3D.new(); var pc := CylinderMesh.new(); pc.top_radius = 3.0; pc.bottom_radius = 3.1; pc.height = 0.5; pc.radial_segments = 40; pd.mesh = pc
	var pmat := StandardMaterial3D.new(); pmat.albedo_color = Color.html("ffd21f"); pmat.roughness = 0.4; Race.toon(pmat); pd.material_override = pmat; pd.position.y = 0.25
	pd.name = "Step"; podium_n.add_child(pd)
	confetti = CPUParticles3D.new(); confetti.amount = 160 if Q.low else 320; confetti.lifetime = 4.0; confetti.emitting = false
	confetti.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX; confetti.emission_box_extents = Vector3(5, 0.2, 5); confetti.position = Vector3(0, 7, 0)
	confetti.direction = Vector3(0, -1, 0); confetti.spread = 25; confetti.initial_velocity_min = 0.5; confetti.initial_velocity_max = 1.5; confetti.gravity = Vector3(0, -1.6, 0)
	confetti.angular_velocity_min = -360; confetti.angular_velocity_max = 360
	var qmesh := QuadMesh.new(); qmesh.size = Vector2(0.14, 0.09); confetti.mesh = qmesh
	var cmat := StandardMaterial3D.new(); cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; cmat.vertex_color_use_as_albedo = true; cmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	confetti.material_override = cmat
	var g := Gradient.new(); g.offsets = PackedFloat32Array([0.0, 0.2, 0.4, 0.6, 0.8, 1.0])
	g.colors = PackedColorArray([Color(1, 0.25, 0.4), Color(1, 0.85, 0.15), Color(0.2, 0.6, 1), Color(0.3, 0.95, 0.5), Color(0.8, 0.35, 1), Color(1, 1, 1)])
	confetti.color_initial_ramp = g
	add_child(confetti)

## 1-3: stand the car on the podium step (gold, silver, bronze) with confetti; 0: back on the turntable
func podium(pos: int) -> void:
	place = pos
	podium_n.visible = pos >= 1 and pos <= 3
	confetti.emitting = podium_n.visible
	if podium_n.visible:
		var col: String = ["ffd21f", "d8dde6", "d9905a"][pos - 1]
		((podium_n.get_node("Step") as MeshInstance3D).material_override as StandardMaterial3D).albedo_color = Color.html(col)
	if car: car_lift()

func car_lift() -> void:
	var y := 0.5 if podium_n.visible else 0.0
	for c in get_children():
		if c is Node3D and c.has_meta("car_root"): (c as Node3D).position.y = y
	if car and car.root: car.root.position.y = y
