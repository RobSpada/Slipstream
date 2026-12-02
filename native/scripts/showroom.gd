extends Node3D
## Studio turntable behind the menus: the current car (with its paint and damage) on a lit floor.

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
	sky.sky_material = sm; env.sky = sky; env.background_mode = Environment.BG_COLOR; env.background_color = Color.html("ece7f6")
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY; env.ambient_light_energy = 0.42; env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	env.tonemap_mode = Environment.TONE_MAPPER_ACES; env.tonemap_exposure = 0.95; env.glow_enabled = not Q.low; env.glow_intensity = 0.2
	var key := DirectionalLight3D.new(); key.light_energy = 1.1; key.shadow_enabled = true; key.look_at_from_position(Vector3(4, 10, 6), Vector3.ZERO, Vector3.UP); add_child(key)
	var floor_mi := MeshInstance3D.new(); var cm := CylinderMesh.new(); cm.top_radius = 4.2; cm.bottom_radius = 4.2; cm.height = 0.02; cm.radial_segments = 64; floor_mi.mesh = cm
	var fm := StandardMaterial3D.new(); fm.albedo_color = Color.html("d6cfe8"); fm.roughness = 0.6; Race.toon(fm); floor_mi.material_override = fm; floor_mi.position.y = -0.01; add_child(floor_mi)
	var ring := MeshInstance3D.new(); var tm := TorusMesh.new(); tm.inner_radius = 4.2; tm.outer_radius = 4.35; tm.rings = 64; ring.mesh = tm
	var rm := StandardMaterial3D.new(); rm.albedo_color = Color.html("C80ADC"); rm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; ring.material_override = rm; ring.scale.y = 0.05; add_child(ring)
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
