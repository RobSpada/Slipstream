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
	sm.set_shader_parameter("top", Color.html("8f8aa0")); sm.set_shader_parameter("hor", Color.html("807870")); sm.set_shader_parameter("gnd", Color.html("4a4540"))
	sm.set_shader_parameter("sun_e", 0.0)
	var spots := PackedVector3Array([Vector3(0.1, 1, 0.15).normalized(), Vector3(1, 0.3, 0.7).normalized(), Vector3(-1, 0.35, -0.4).normalized(), Vector3(0.2, 0.15, -1).normalized()])
	sm.set_shader_parameter("spots", spots); sm.set_shader_parameter("spot_n", 4); sm.set_shader_parameter("spot_e", 3.0)
	sky.sky_material = sm; env.sky = sky; env.background_mode = Environment.BG_COLOR; env.background_color = Color.html("3a3646")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY; env.ambient_light_energy = 0.5; env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES; env.tonemap_exposure = 0.88; env.adjustment_enabled = true; env.adjustment_saturation = 0.95; env.adjustment_contrast = 1.0; env.glow_enabled = not Q.low; env.glow_intensity = 0.2
	var key := DirectionalLight3D.new(); key.light_energy = 0.9; key.light_color = Color(1.0, 0.94, 0.85); key.shadow_enabled = true; key.look_at_from_position(Vector3(3, 10, 5), Vector3.ZERO, Vector3.UP); add_child(key)
	_garage()
	cam = Camera3D.new(); cam.fov = 40; add_child(cam)
	Ink.attach(cam, false, Color(1, 0.96, 0.9, 0.0), 0.2)

func activate() -> void:
	cam.make_current(); refresh(true)

## Paint & style preview: options being tried on (paint, or style keys), drawn on the car but not saved
var pv := {}

func refresh(force := false) -> void:
	var id: String = Save.S.current; var c: Dictionary = Save.S.cars[id]
	var key := id + JSON.stringify(c.dmg) + str(c.paint) + JSON.stringify(c.get("style")) + JSON.stringify(pv)
	if not force and key == shown: return
	shown = key
	if car: car.free_visual()
	var sty := Progress.style_of(c)
	for k in pv: if k != "paint": sty[k] = pv[k]
	car = Car.new(D.car_by_id(id), { "name": "You", "color": pv.get("paint", c.paint), "up": c.up, "dmg": c.dmg, "style": sty })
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
	var b := Geo.Builder.new()
	var W := 11.0; var Dp := 8.5; var H := 6.5          # half width (x), half depth (z), wall height
	var lower := Color.html("7d93ab"); var upper := Color.html("ddd2bf"); var trim := Color.html("f2cf75"); var steel := Color.html("9a97a6")   # soft toy-studio palette
	# ---- floor: dark epoxy, yellow bay lines round the car, hazard stripes by the door
	var fl := MeshInstance3D.new(); var pm := PlaneMesh.new(); pm.size = Vector2(W * 2, Dp * 2); fl.mesh = pm
	var fm := StandardMaterial3D.new(); fm.albedo_color = Color.html("8f877d"); fm.albedo_texture = load("res://tex/noise_pave.png"); fm.uv1_scale = Vector3(6, 4.6, 1)
	fm.roughness = 0.85; Race.toon(fm); fl.material_override = fm; fl.position.y = -0.01; add_child(fl)
	for q in [[0.0, -2.9, 6.6, 0.12], [0.0, 2.9, 6.6, 0.12], [-3.3, 0.0, 0.12, 5.9], [3.3, 0.0, 0.12, 5.9]]:
		b.add(Geo.rbox(q[2], 0.01, q[3]), trim, "t", Geo.M(q[0], 0.0, q[1]))
	# ---- walls: dark metal panelling below, light block wall above, a yellow rail between
	var walls := [[Vector3(0, 0, -Dp), 0.0, W * 2], [Vector3(0, 0, Dp), PI, W * 2], [Vector3(-W, 0, 0), PI / 2, Dp * 2], [Vector3(W, 0, 0), -PI / 2, Dp * 2]]
	for wd in walls:
		var o: Vector3 = wd[0]; var yaw: float = wd[1]; var ln: float = wd[2]
		var tr := Transform3D(Basis(Vector3.UP, yaw), o)
		b.add(Geo.rbox(ln, 2.2, 0.2), lower, "t", tr * Geo.M(0, 1.1, 0))
		b.add(Geo.rbox(ln, H - 2.2, 0.2), upper, "t", tr * Geo.M(0, 2.2 + (H - 2.2) / 2, 0))
		b.add(Geo.rbox(ln, 0.14, 0.3), trim, "t", tr * Geo.M(0, 2.2, 0.06))
		for k in int(ln / 2.0):   # panel seams
			b.add(Geo.rbox(0.05, 2.1, 0.24), Color.html("7d8fa3"), "t", tr * Geo.M(-ln / 2 + 1.0 + k * 2.0, 1.1, 0))
	# ---- back wall (north): the big roller door with hazard-striped posts
	var door := Transform3D(Basis(), Vector3(0, 0, -Dp + 0.15))
	for k in 14:
		b.add(Geo.rbox(7.6, 0.34, 0.1), Color.html("efe6d6") if k % 2 else Color.html("e2d8c6"), "t", door * Geo.M(0, 0.22 + k * 0.36, 0))
	b.add(Geo.rbox(8.2, 0.5, 0.4), steel, "t", door * Geo.M(0, 5.3, 0.05))
	for sx: float in [-4.2, 4.2]:
		for k in 10:
			b.add(Geo.rbox(0.45, 0.5, 0.36), trim if k % 2 == 0 else Color.html("5c5677"), "t", door * Geo.M(sx, 0.25 + k * 0.5, 0.05))
	# ---- east wall: workbench, red tool chests, pegboard with tools
	var east := Transform3D(Basis(Vector3.UP, -PI / 2), Vector3(W - 0.15, 0, 0))
	b.add(Geo.rbox(5.5, 0.12, 1.0), Color.html("c49a72"), "t", east * Geo.M(-1.0, 1.0, 0.55))
	for k in 2:
		var cx := -3.0 + k * 2.6
		b.add(Geo.rbox(1.4, 0.94, 0.85), Color.html("e0786c"), "t", east * Geo.M(cx, 0.47, 0.5))
		for d in 4: b.add(Geo.rbox(1.3, 0.03, 0.03), Color.html("e8e8ee"), "t", east * Geo.M(cx, 0.2 + d * 0.22, 0.94))
	b.add(Geo.rbox(5.0, 1.8, 0.06), Color.html("e6cfa6"), "t", east * Geo.M(-1.0, 2.3 + 0.95, 0.12))
	for k in 9:
		var tx := -3.2 + k * 0.55
		b.add(Geo.rbox(0.07, 0.5 + (k % 3) * 0.15, 0.06), Color.html("7d7a88") if k % 2 else Color.html("e0786c"), "t", east * Geo.M(tx, 3.2, 0.18))
	b.add(Geo.rbox(1.6, 2.0, 0.7), Color.html("8fbede"), "t", east * Geo.M(3.6, 1.0, 0.4))           # tall blue locker
	b.add(Geo.rbox(0.04, 1.9, 0.02), Color.html("6f9cc0"), "t", east * Geo.M(3.6, 1.0, 0.76))
	# ---- west wall: tyre stacks (lying flat, so they read as tyres) and oil drums
	var west := Transform3D(Basis(Vector3.UP, PI / 2), Vector3(-W + 0.15, 0, 0))
	var tyre := Geo.lathe([Vector2(0.2, 0.03), Vector2(0.27, 0.0), Vector2(0.33, 0.02), Vector2(0.36, 0.08), Vector2(0.36, 0.18), Vector2(0.33, 0.24), Vector2(0.27, 0.26), Vector2(0.2, 0.23)], 16)
	var rim := Geo.lathe([Vector2(0.0, 0.17), Vector2(0.2, 0.17)], 14)
	for st in 5:
		var sx := -3.4 + st * 0.82; var n := 3 + (st % 3)
		for k in n:
			b.add(tyre, Color.html("3a3844"), "t", west * Geo.M(sx, k * 0.26, 0.5))
		b.add(rim, Color.html("d8d4dc"), "t", west * Geo.M(sx, (n - 1) * 0.26, 0.5))
	for k in 3:
		var dx := 1.9 + k * 0.75
		b.add(Geo.cylinder(0.3, 0.3, 0.9, 14), Color.html("8fbede") if k != 1 else Color.html("e0786c"), "t", west * Geo.M(dx, 0.45, 0.45))
		b.add(Geo.cylinder(0.31, 0.31, 0.05, 14), Color.html("efe6d6"), "t", west * Geo.M(dx, 0.62, 0.45))
	# a covered car in the corner, waiting its turn
	b.add(Geo.rbox(4.2, 1.0, 1.9), Color.html("a7a3b5"), "t", west * Geo.M(-0.2, 0.55, 3.2))
	b.add(Geo.sphere(1.0, 12, 6, 0, TAU, 0, PI / 2), Color.html("b3afc0"), "t", west * Geo.M(0.0, 1.0, 3.2, 0, 0, 0, 1.6, 0.5, 0.85))
	# ---- south wall: window strip, chequered banner
	var south := Transform3D(Basis(Vector3.UP, PI), Vector3(0, 0, Dp - 0.15))
	for k in 6:
		b.add(Geo.rbox(2.6, 1.1, 0.06), Color.html("bfe1f2"), "t", south * Geo.M(-8.0 + k * 3.2, 4.3, 0.12))
		b.add(Geo.rbox(2.75, 0.1, 0.1), steel, "t", south * Geo.M(-8.0 + k * 3.2, 3.7, 0.14))
	for k in 16:
		for r in 2:
			b.add(Geo.rbox(0.5, 0.5, 0.04), Color.html("f6f0e4") if (k + r) % 2 == 0 else Color.html("5c5677"), "t", south * Geo.M(-4.0 + k * 0.5, 2.85 + r * 0.5, 0.14))
	# rolling tool cart and cones near the car
	b.add(Geo.rbox(1.0, 0.8, 0.6), Color.html("e0786c"), "t", Geo.M(4.8, 0.55, -2.6, 0, 0.4, 0))
	for k in 4: b.add(Geo.cylinder(0.06, 0.06, 0.1, 6), Color.html("4a4658"), "t", Geo.M(4.8 + (k % 2 - 0.5) * 0.8, 0.06, -2.6 + (k / 2 - 0.5) * 0.45))
	for k in 2:
		b.add(Geo.cylinder(0.05, 0.2, 0.62, 10), Color.html("f0915f"), "t", Geo.M(-5.2 + k * 0.6, 0.33, 4.6))
		b.add(Geo.rbox(0.46, 0.04, 0.46), Color.html("4a4658"), "t", Geo.M(-5.2 + k * 0.6, 0.02, 4.6))
	var room := MeshInstance3D.new(); room.mesh = b.build(); var rm := StandardMaterial3D.new(); rm.vertex_color_use_as_albedo = true; rm.roughness = 0.85
	Race.toon(rm); room.material_override = rm; add_child(room)
	# ---- the neon sign over the roller door, and strip lights along the top of the side walls
	var nm := StandardMaterial3D.new(); nm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; nm.albedo_texture = load("res://tex/grass_logos.png")
	nm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; nm.albedo_color = Color(1.45, 0.62, 1.6); nm.uv1_scale = Vector3(1, 0.25, 1)
	var sign_q := MeshInstance3D.new(); var qm := QuadMesh.new(); qm.size = Vector2(6.0, 1.5); sign_q.mesh = qm; sign_q.material_override = nm
	sign_q.position = Vector3(0, 6.0, -Dp + 0.3); add_child(sign_q)
	var lb := Geo.Builder.new()
	for wd in walls:
		var tr := Transform3D(Basis(Vector3.UP, wd[1]), wd[0])
		lb.add(Geo.rbox(float(wd[2]) * 0.8, 0.12, 0.12), Color(1.3, 1.3, 1.25), "t", tr * Geo.M(0, H - 0.4, 0.3))
	var lmat := StandardMaterial3D.new(); lmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; lmat.vertex_color_use_as_albedo = true
	var lmi := MeshInstance3D.new(); lmi.mesh = lb.build(); lmi.material_override = lmat; add_child(lmi)
	# ---- the turntable: a dark steel disc with a ring of chasing lights
	var tt := MeshInstance3D.new(); var tc := CylinderMesh.new(); tc.top_radius = 3.2; tc.bottom_radius = 3.25; tc.height = 0.06; tc.radial_segments = 48; tt.mesh = tc
	var tm := StandardMaterial3D.new(); tm.albedo_color = Color.html("5c5677"); tm.roughness = 0.8; Race.toon(tm); tt.material_override = tm; tt.position.y = 0.02; add_child(tt)
	var tl := MeshInstance3D.new(); var tq := TorusMesh.new(); tq.inner_radius = 3.08; tq.outer_radius = 3.2; tq.rings = 96; tl.mesh = tq; tl.scale.y = 0.08; tl.position.y = 0.05
	lights_mat = ShaderMaterial.new(); lights_mat.shader = preload("res://shaders/chase.gdshader"); tl.material_override = lights_mat; add_child(tl)
	var fill := OmniLight3D.new(); fill.light_color = Color.html("b9a0e0"); fill.light_energy = 0.45; fill.omni_range = 12.0; fill.position = Vector3(-4, 3, -4); add_child(fill)
	var warm := OmniLight3D.new(); warm.light_color = Color.html("ffd9a0"); warm.light_energy = 0.5; warm.omni_range = 12.0; warm.position = Vector3(5, 3.5, 4); add_child(warm)
	# ---- the podium (hidden until a top-three finish)
	podium_n = Node3D.new(); podium_n.visible = false; add_child(podium_n)
	var pd := MeshInstance3D.new(); var pc := CylinderMesh.new(); pc.top_radius = 2.9; pc.bottom_radius = 3.0; pc.height = 0.5; pc.radial_segments = 40; pd.mesh = pc
	var pmat := StandardMaterial3D.new(); pmat.albedo_color = Color.html("f0cf72"); pmat.roughness = 0.4; Race.toon(pmat); pd.material_override = pmat; pd.position.y = 0.25
	pd.name = "Step"; podium_n.add_child(pd)
	confetti = CPUParticles3D.new(); confetti.amount = 160 if Q.low else 320; confetti.lifetime = 4.0; confetti.emitting = false
	confetti.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX; confetti.emission_box_extents = Vector3(5, 0.2, 5); confetti.position = Vector3(0, 6, 0)
	confetti.direction = Vector3(0, -1, 0); confetti.spread = 25; confetti.initial_velocity_min = 0.5; confetti.initial_velocity_max = 1.5; confetti.gravity = Vector3(0, -1.6, 0)
	confetti.angular_velocity_min = -360; confetti.angular_velocity_max = 360
	var qmesh := QuadMesh.new(); qmesh.size = Vector2(0.14, 0.09); confetti.mesh = qmesh
	var cmat := StandardMaterial3D.new(); cmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; cmat.vertex_color_use_as_albedo = true; cmat.cull_mode = BaseMaterial3D.CULL_DISABLED
	confetti.material_override = cmat
	var g := Gradient.new(); g.offsets = PackedFloat32Array([0.0, 0.2, 0.4, 0.6, 0.8, 1.0])
	g.colors = PackedColorArray([Color(0.93, 0.55, 0.6), Color(0.95, 0.83, 0.5), Color(0.52, 0.7, 0.9), Color(0.55, 0.85, 0.66), Color(0.76, 0.56, 0.88), Color(1, 1, 1)])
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
	var y := 0.5 if podium_n.visible else 0.05   # the turntable deck is 5 cm high
	for c in get_children():
		if c is Node3D and c.has_meta("car_root"): (c as Node3D).position.y = y
	if car and car.root: car.root.position.y = y
