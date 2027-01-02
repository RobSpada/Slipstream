class_name Race
extends Node3D
## One race: builds the track scene for the chosen time of day + weather, spawns the grid, runs the fixed-step
## simulation (120 Hz) with interpolated rendering, drives the camera, effects, audio and HUD.

signal finished(out: Dictionary)
## build progress for the loading screen (0..1, what is being built)
signal loading(f: float, what: String)
signal quit_to(where: String)

var cfg: Dictionary
var T: Track
var TH: Dictionary   # the circuit's look (D.THEMES)
var _keep := []      # [x, y, r]: no props here (pit building, grandstands)
var W: Dictionary
var cars: Array = []; var ais: Array = []; var player: Car; var pacer: Pacer; var caution: Caution
## time starts at -4.8: 1.6 s of 'this is you' on the grid, then the start lights from -3.2
var time := -4.8; var acc := 0.0; var lap_start := 0.0; var best = null; var lap_times := []
# reward stats: places gained in passes, clean laps (no real contact, all wheels on track), best lap of the field
var grid_pos := 0; var overtakes := 0; var _last_pos := 0; var _pos_t := 0.0
var led_laps := 0; var perfect_stops := 0
var clean_laps := 0; var _lap_hits := 0; var _lap_off := 0.0
var car_lap_start := {}; var field_best := {}
var done := false; var end_timer := 0.0; var seen := {}; var paused := false; var active := false
var look_x := 0.0; var look_y := 0.0
var kerb_on := 0   # player wheels on a kerb this frame (sound)
var zoom_k := 1.0; var roll := 0.0; var kerb_t := 0.0   # camera: speed pull-back, corner lean
var cx := 0.0; var cy := 0.0; var cvx := 0.0; var cvy := 0.0; var svx := 0.0; var svy := 0.0
var zoom := 1
var cam_mul := 1.0   # tester close-ups only
var camera: Camera3D; var env: Environment; var sun: DirectionalLight3D; var sky_mat: ShaderMaterial
var fx: Fx; var hud
var flood_lights: Array = []; var towers: Array = []; var flood_refl: Array = []; var mist: Array = []
var tex := {}
var add_mat_bb: StandardMaterial3D; var add_mat_flat: StandardMaterial3D
var rumble_t := 0.0; var perf_t := 0.0; var perf_n := 0; var good := 0.0
var base_amb := 1.0
var blobs: MultiMeshInstance3D   # every car's contact shadow, one draw
var last_script_us := 0          # this frame's game logic time (Settings > Performance test)
## time trial / daily race: alone on track, every lap timed, the best lap recorded as a ghost
var trial := false
var ghost_data := PackedFloat32Array()   # the ghost being raced: [x, y, heading, track index] every Trial.GHOST_DT
var ghost_car: MeshInstance3D
var run_ghost := PackedFloat32Array()    # this run's best lap so far
var run_best := 0.0
var _gh_cur := PackedFloat32Array(); var _gh_next := 0.0; var _gh_k := 0
var delta := 0.0; var has_delta := false

func _ready() -> void:
	add_to_group("race")

func tx_(name: String) -> Texture2D:
	if not tex.has(name): tex[name] = load("res://tex/" + name + ".png")
	return tex[name]

# ======================================================================= setup
## lets the loading screen draw between build stages (two frames: one to lay it out, one to show it)
var _lt := 0
func _step(f: float, what: String) -> void:
	if Q.flag("loadprof"): print("LOADSTEP %5d ms  -> %s" % [Time.get_ticks_msec() - _lt, what]); _lt = Time.get_ticks_msec()
	loading.emit(f, what)
	await get_tree().process_frame; await get_tree().process_frame

func start(c: Dictionary, hud_node) -> void:
	cfg = c; hud = hud_node
	await _step(0.02, "Reading the track")
	T = Track.new(D.track_by_id(c.trackId)); TH = D.theme(T.def.id)
	W = D.conditions(c.get("time", "day"), c.get("weather", "clear"))
	# a night race on an oval is run under floodlights: the whole bowl is lit, nothing like a dark country road
	floodlit = W.night and T.kind == "oval"
	zoom = int(Save.S.get("zoom", 1))
	await _step(0.08, "Sky and light")
	_build_environment()
	await _step(0.14, "Laying the tarmac")
	await _build_track()
	await _step(0.7, "Effects")
	fx = Fx.new(); add_child(fx); fx.setup(W, T, tx_("dot"))
	# what the tyres kick up: pale sand in the desert, grey grit at the docks, brown earth elsewhere
	var dc: Color = { "desert": Color(0.86, 0.7, 0.48), "city": Color(0.6, 0.58, 0.54), "alpine": Color(0.62, 0.6, 0.55) }.get(TH.biome, Color(0.52, 0.42, 0.3))
	if T.kind == "rally":
		# a stage throws up its own surface: grit and gravel dust, red earth, powder snow
		var sc := Color.html(TH.get("surf", "c4ab84")); dc = sc.lerp(Color(1, 1, 1), 0.35 if T.def.get("surface", "") == "snow" else 0.1)
	fx.dust_col = dc * (0.5 if (W.night and not floodlit) else 1.0) * (0.8 if W.wet else 1.0); fx.dust_heavy = (TH.biome == "desert" or T.kind == "rally") and not W.wet
	fx.make_ambient(TH.biome, W)
	trial = cfg.get("mode", "") in ["trial", "daily", "qualy"]
	await _step(0.76, "Rolling the cars out")
	_build_cars()
	if trial: _setup_ghost()
	var ids := []
	for car in cars:
		if not ids.has(car.spec.id): ids.append(car.spec.id)
	Sound.prepare(ids); Sound.begin_race(TH.biome)
	if player != null: AIDriver.oval_vtop = player.top_speed()
	if player != null and T.kind == "oval":
		# the corner assist knows what the player's car can carry in each groove: the same numbers the rivals use
		var ap := player.ai_power; var ag := player.ai_grip
		var pd := AIDriver.new(player, T, 0.9); p_prof = pd.lane_prof
		player.ai_power = ap; player.ai_grip = ag
	if player != null and not ais.is_empty(): pacer = Pacer.new(T, player, ais)
	# oval races: fuel, tyres and pit stops (not in a time trial)
	if T.kind == "oval" and not trial and not Q.flag("nopits"):
		pits = Pits.new(self); pits.build(_road_mat, _dim)
		if not Q.flag("nocaution"): caution = Caution.new(self)
		spotter = Spotter.new(self); add_child(spotter)
	if W.night and not floodlit and T.kind == "road" and not Q.flag("nolamps"): _night_lamps()
	if Q.low:
		var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D
		var q := QuadMesh.new(); q.size = Vector2(1, 1); q.orientation = PlaneMesh.FACE_Y; mm.mesh = q; mm.instance_count = cars.size()
		blobs = MultiMeshInstance3D.new(); blobs.multimesh = mm; blobs.material_override = Car._blob_mat()
		blobs.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; blobs.custom_aabb = AABB(Vector3(-1e5, -10, -1e5), Vector3(2e5, 100, 2e5))
		add_child(blobs)
	grid_pos = order().find(player) + 1; _last_pos = grid_pos
	cx = player.x; cy = player.y
	_test_flags()
	get_viewport().scaling_3d_scale = Q.res_hi
	govern = Q.argv.is_empty() or Q.flag("govern")
	# the last race's level, one step lighter each time so a one-off slow race doesn't stick
	if Q.low and govern:
		var ql: int = maxi(0, int(Save.S.opt.get("qauto3", 0)) - 1); Save.S.opt.qauto3 = ql
		if ql > 0: _set_quality(ql)
	await _step(0.9, "Warming up")
	await _warm_world()
	loading.emit(1.0, "Ready")
	active = true

## benchmark switches (tester only): turn whole systems off to see what each costs
func _test_flags() -> void:
	if Q.flag("noink"):
		var ink := camera.get_node_or_null("Ink"); if ink: ink.visible = false
	if Q.flag("nosky"): env.background_mode = Environment.BG_COLOR; env.background_color = W.fog_col; env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.ambient_light_color = W.sky_hor; env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	if Q.flag("nofog"): env.fog_enabled = false
	if Q.flag("noadj"): env.adjustment_enabled = false
	if Q.flag("nofx"): fx.visible = false
	for ch in get_children():
		if Q.flag("noscen") and ch is MultiMeshInstance3D: ch.visible = false
		if Q.flag("nostrip") and ch is MeshInstance3D and ch != fx: ch.visible = false
	if Q.flag("nocars"):
		for c in cars: if c.root: c.root.visible = false
	if Q.flag("nohud"): hud.visible = false
	for a in Q.argv:
		if a.begins_with("--res="): Q.res_hi = float(a.substr(6)); Q.res_lo = Q.res_hi; get_viewport().scaling_3d_scale = Q.res_hi
	hud.begin(self)
	# (the how-to lives on the loading screen now; only conditions worth knowing get a word at the start)
	if W.wet: hud.toast(W.name + " · wet track, less grip", 0)
	elif W.lights: hud.toast(W.name + " · lights on", 0)

const SOFT_SAT := 0.94; const SOFT_CON := 1.07

## a 16-cube colour lookup: split tone (cool shadows, warm highlights) and a soft filmic S-curve
static func grade_lut(warm: Color, cool: Color, curve: float) -> ImageTexture3D:
	var n := 16
	var imgs: Array[Image] = []
	for b in n:
		var im := Image.create(n, n, false, Image.FORMAT_RGB8)
		for g in n:
			for r in n:
				var c := Vector3(r, g, b) / float(n - 1)
				var l := c.dot(Vector3(0.2126, 0.7152, 0.0722))
				# S-curve on luminance, applied as a ratio so hue holds
				var l2 := l + curve * (l - 0.5) * (1.0 - absf(l - 0.5) * 2.0) * 1.4
				var k := l2 / maxf(l, 0.001) if l > 0.001 else 1.0
				c *= k
				var tsh := 1.0 - smoothstep(0.0, 0.45, l); var thi := smoothstep(0.55, 1.0, l)
				var tone := Vector3(1, 1, 1).lerp(Vector3(cool.r, cool.g, cool.b), tsh * 0.6).lerp(Vector3(warm.r, warm.g, warm.b), thi)
				c *= tone
				im.set_pixel(r, g, Color(clampf(c.x, 0, 1), clampf(c.y, 0, 1), clampf(c.z, 0, 1)))
		imgs.append(im)
	var t := ImageTexture3D.new(); t.create(Image.FORMAT_RGB8, n, n, n, false, imgs)
	return t   # the palette is soft by design: only a light grade on top

func _build_environment() -> void:
	var we := WorldEnvironment.new(); env = Environment.new(); we.environment = env; add_child(we)
	var sky := Sky.new(); sky_mat = ShaderMaterial.new(); sky_mat.shader = preload("res://shaders/sky.gdshader")
	sky_mat.set_shader_parameter("top", W.sky_top); sky_mat.set_shader_parameter("hor", W.sky_hor)
	# what the car windows reflect: this sky, dimmer at night and under cloud
	var gk := 0.3 if W.night else (0.75 if W.wx != "clear" else 1.0)
	var gc := Color.html(TH.get("ground", T.def.ground))
	RenderingServer.global_shader_parameter_set("glass_top", Vector3(W.sky_top.r, W.sky_top.g, W.sky_top.b))
	RenderingServer.global_shader_parameter_set("glass_hor", Vector3(W.sky_hor.r, W.sky_hor.g, W.sky_hor.b))
	RenderingServer.global_shader_parameter_set("glass_gnd", Vector3(gc.r, gc.g, gc.b) * 0.3)
	RenderingServer.global_shader_parameter_set("glass_k", gk)
	# the art direction: each landscape's palette - colour multiplier and saturation for the ground. Greens go sage
	# and olive (never acid), sand and snow stay as painted; the time of day warms or cools it on top
	var pal: Color = { "park": Color(1.0, 0.98, 0.88, 0.85), "hills": Color(1.01, 0.97, 0.86, 0.82), "coast": Color(1.0, 0.98, 0.9, 0.85),
		"isle": Color(0.99, 0.98, 0.9, 0.88), "italy": Color(1.02, 0.97, 0.86, 0.85), "forest": Color(0.97, 0.98, 0.9, 0.82),
		"alpine": Color(0.96, 0.99, 1.02, 0.72), "tropic": Color(0.98, 0.99, 0.88, 0.78), "desert": Color(1.0, 0.99, 0.97, 0.95),
		"city": Color(0.98, 0.97, 0.92, 0.66) }.get(TH.biome, Color(1, 1, 1, 0.75))
	var todk: Color = { "morning": Color(1.01, 0.99, 0.96), "dusk": Color(1.03, 0.98, 0.95), "night": Color(0.92, 0.96, 1.06) }.get(W.tod, Color(1, 1, 1))
	pal_v = Vector4(pal.r * todk.r, pal.g * todk.g, pal.b * todk.b, pal.a)
	RenderingServer.global_shader_parameter_set("pal", pal_v)
	sky_mat.set_shader_parameter("gnd", (Color.html(TH.get("ground", T.def.ground)) * (0.35 if (W.night and not floodlit) else 0.75)))
	sky_mat.set_shader_parameter("sun_col", W.sun_col); sky_mat.set_shader_parameter("sun_e", 0.0 if W.night else (0.4 if W.wx != "clear" else 1.0))
	sky_mat.set_shader_parameter("stars", 1.0 if W.stars else 0.0)
	sky.sky_material = sky_mat; sky.radiance_size = Sky.RADIANCE_SIZE_128; sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	env.background_mode = Environment.BG_SKY; env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY; base_amb = W.hemi_e * (0.62 if W.night else (0.4 if W.wx == "clear" else 0.5)); env.ambient_light_energy = base_amb
	if floodlit:
		# the bank of floodlights all round the bowl: a bright, neutral fill from every side
		env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.ambient_light_color = Color(0.62, 0.64, 0.7); base_amb = 0.5; env.ambient_light_energy = base_amb
	env.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	if W.tod == "dusk" and not floodlit:
		# golden hour: warm low sun, cool blue-violet fill from the open sky overhead (not the orange horizon),
		# so the shade side of everything goes lilac and the grass stays green-gold instead of all turning brown
		env.ambient_light_color = Color.html("8e9ad8"); env.ambient_light_sky_contribution = 0.35
	# the native app's renderer (Mobile) takes the sky's ambient at full strength where the browser's is much
	# weaker: the same number washed the whole picture out and filled every shadow in. Balance it to match.
	if Q.flag("verbose"): print("RENDER METHOD ", RenderingServer.get_current_rendering_method(), " native=", _native_r)
	if not _native_r and W.night and not floodlit:
		base_amb *= 1.9; env.ambient_light_energy = base_amb   # (browser: the moonlit fill was so weak the track vanished)
	if _native_r:
		var ak := 0.55
		for a in Q.argv:
			if String(a).begins_with("--ambk="): ak = float(String(a).substr(7))
			if String(a).begins_with("--nfog="): _nfog = float(String(a).substr(7))
		if W.night: ak = 1.15   # (by moonlight the sky fill is all there is: keep the track readable)
		base_amb *= ak; env.ambient_light_energy = base_amb
	# cartoon: linear tone mapping keeps colours exactly as painted (ACES greys them out)
	var tm := "fil"
	for f in ["lin", "fil", "aces", "agx"]: if Q.flag("tone_" + f): tm = f
	env.tonemap_mode = { "lin": Environment.TONE_MAPPER_LINEAR, "fil": Environment.TONE_MAPPER_FILMIC, "aces": Environment.TONE_MAPPER_ACES, "agx": Environment.TONE_MAPPER_AGX }[tm]
	env.tonemap_exposure = (0.84 if floodlit else W.exp) * { "lin": 0.78, "fil": 0.86, "aces": 0.8, "agx": 0.9 }[tm] * { "desert": 0.9, "alpine": 0.91 }.get(TH.biome, 0.96)   # the bright landscapes: no washed-out glare
	env.glow_enabled = not Q.low and not Q.flag("noglow"); env.glow_intensity = 0.5 if W.night else 0.3; env.glow_bloom = 0.04; env.glow_hdr_threshold = 1.0
	env.glow_blend_mode = Environment.GLOW_BLEND_MODE_SOFTLIGHT
	# each landscape's light: hot and golden in the desert and in Italy, crisp and blue in the Alps, lush in the
	# tropics, a touch cooler and greyer at the docks (free: it's the same tonemap pass, different numbers)
	var lgrade: Array = { "desert": [Color(1.07, 0.98, 0.84), 1.06], "italy": [Color(1.05, 0.99, 0.9), 1.04], "alpine": [Color(0.93, 0.98, 1.07), 0.97],
		"forest": [Color(0.96, 1.0, 0.93), 1.0], "tropic": [Color(1.02, 1.0, 0.95), 1.09], "isle": [Color(1.02, 1.0, 0.97), 1.06],
		"coast": [Color(1.01, 1.0, 0.98), 1.05], "city": [Color(0.98, 0.98, 1.02), 0.94] }.get(TH.biome, [Color(1, 1, 1), 1.0])
	# soft, calm look: colours eased well off full saturation and a gentle contrast, so nothing shouts (the
	# per-time-of-day and per-landscape grades still shape the mood on top of it)
	env.adjustment_enabled = true; env.adjustment_saturation = (0.98 if floodlit else W.grade[0]) * 1.02 * float(lgrade[1]) * SOFT_SAT * { "lin": 1.0, "fil": 1.12, "aces": 1.18, "agx": 1.22 }[tm]   # filmic curves grey colours a little: put the pastel back
	env.adjustment_contrast = (1.04 if floodlit else W.grade[1]) * SOFT_CON; env.adjustment_brightness = 1.0
	if _native_r:
		# (the native renderer greys colour and flattens contrast more than the browser's: match the look)
		var nsat := 1.2; var ncon := 1.1
		for a in Q.argv:
			if String(a).begins_with("--nsat="): nsat = float(String(a).substr(7))
			if String(a).begins_with("--ncon="): ncon = float(String(a).substr(7))
		env.adjustment_saturation *= nsat; env.adjustment_contrast *= ncon
	# a film grade on top (one 3D lookup, free in the same pass): shadows a touch cool, highlights a touch warm,
	# a gentle toe and shoulder - light that feels like a photograph rather than flat colour
	if not Q.flag("nolut"):
		var warm := { "day": Color(1.035, 1.01, 0.965), "morning": Color(1.05, 1.0, 0.93), "dusk": Color(1.05, 1.0, 0.95), "night": Color(0.97, 0.99, 1.05) }.get(W.tod, Color(1.03, 1.01, 0.97))
		var cool := Color(0.94, 0.98, 1.08) if not W.night else Color(0.9, 0.95, 1.12)
		if floodlit: warm = Color(1.02, 1.01, 0.99)
		env.adjustment_color_correction = Race.grade_lut(warm, cool, 0.12 if not W.wet else 0.08)
	env.fog_enabled = true; env.fog_mode = Environment.FOG_MODE_DEPTH; env.fog_light_color = W.fog_col; env.fog_density = 1.0
	env.fog_sky_affect = 0.0; env.fog_depth_curve = 1.0
	sun = DirectionalLight3D.new(); sun.light_color = (W.sun_col as Color).lerp(Color(1, 0.96, 0.9), 0.3 if W.tod == "dusk" else 0.0) * (lgrade[0] as Color); sun.light_energy = W.sun_e * (0.8 if W.night else 1.02); sun.shadow_enabled = not W.night and not Q.flag("noshadow")   # sun shadows on every daytime track, every phone (none by moonlight)
	sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL; sun.directional_shadow_max_distance = 90.0
	# realistic: firm, soft-edged sun shadows (the sky fill keeps them blue-tinted, never black)
	sun.shadow_opacity = 1.0 if W.wx == "clear" else 0.8; sun.shadow_bias = 0.04; sun.shadow_normal_bias = 1.2
	if _native_r: sun.shadow_bias = 0.02; sun.shadow_normal_bias = 0.45   # (Mobile scales these up: the cars' shadows vanished)
	# soft, rounded edges (softer still under cloud), never a hard jagged outline
	sun.shadow_blur = 0.7 if W.wx == "clear" else 2.2   # (crisp enough to read as a real sun, still never jagged)
	var dir: Vector3 = W.dir
	if floodlit:
		# the key: the floodlights high on the far side, white and crisp, with their own (soft) shadows
		sun.light_color = Color(1.0, 0.97, 0.92); sun.light_energy = 0.95; sun.shadow_enabled = not Q.flag("noshadow"); sun.shadow_opacity = 0.75
		dir = Vector3(0.25, 1.0, 0.35).normalized()
	sun.look_at_from_position(dir * 100.0, Vector3.ZERO, Vector3.UP if absf(dir.y) < 0.99 else Vector3.FORWARD)
	add_child(sun)
	camera = Camera3D.new(); camera.fov = 40.0; camera.near = 1.0; camera.far = 1200.0; add_child(camera); camera.make_current()
	var grade := { "day": [Color(1.0, 0.94, 0.82, 0.05), 0.26], "morning": [Color(1.0, 0.82, 0.55, 0.09), 0.3],
		"dusk": [Color(1.0, 0.7, 0.55, 0.03), 0.4], "night": [Color(0.22, 0.3, 0.75, 0.1), 0.55] }
	var gr: Array = grade.get(W.tod, grade.day)
	if floodlit: gr = [Color(0.85, 0.9, 1.0, 0.04), 0.4]
	var tn: Color = gr[0]
	if W.wet: tn = tn.lerp(Color(0.55, 0.65, 0.82, 0.1), 0.6)
	elif W.get("wx", "") == "overcast": tn = tn.lerp(Color(0.72, 0.78, 0.88, 0.07), 0.6)

	if not Q.flag("noink"): Ink.attach(camera, W.night, tn, gr[1] * 0.6, cloud_k)
	camera.doppler_tracking = Camera3D.DOPPLER_TRACKING_PHYSICS_STEP
	var al := AudioListener3D.new(); camera.add_child(al); al.make_current()
	add_mat_bb = _add_mat(tx_("glow"), true); add_mat_flat = _add_mat(tx_("glow"), false)

func _add_mat(t: Texture2D, bb: bool) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; m.vertex_color_use_as_albedo = true; m.albedo_texture = t
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED; m.cull_mode = BaseMaterial3D.CULL_DISABLED; m.disable_fog = true
	if bb: m.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
	return m

func sprite(t: Texture2D, color: Color, size: Vector2, pos: Vector3, bb: bool, parent: Node3D) -> Sprite3D:
	var s := Sprite3D.new(); s.texture = t; s.modulate = color; s.pixel_size = 1.0 / t.get_width()
	# flat (ground) sprites lie in XZ, so their length runs along local Z, not Y
	s.scale = Vector3(size.x, size.y * t.get_width() / t.get_height(), 1) if bb else Vector3(size.x, 1, size.y * t.get_width() / t.get_height())
	var m := _add_mat(t, bb)
	s.material_override = m; s.position = pos
	if not bb: s.axis = Vector3.AXIS_Y
	s.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(s); return s

# ---------- mesh helpers ----------
## a ribbon along the track, built in runs of ~100 m so off-screen runs are culled
## corner kerbs with real thickness: a ramp up from the track edge, a raised crown, and a vertical outer face
## down to the grass, so they catch the light, cast a little shadow and read as solid kerb blocks. Each run of
## kerb ramps down at both ends. Colour stripes stay crisp (no blending between blocks).
const KERB_PROF := [[0.0, 0.02], [0.3, 0.15], [0.55, 0.21], [1.1, 0.21], [1.3, 0.17], [1.3, 0.0]]
func _kerbs3d(sg: float, ca: Color, cb: Color, mat: Material) -> void:
	var on := PackedByteArray(); on.resize(T.N)
	var all_on := true
	for i in T.N:
		on[i] = 1 if absf(T.curv[i]) >= 1.0 / 75 else 0
		if on[i] == 0: all_on = false
	if all_on: return
	var V := PackedVector3Array(); var Nn := PackedVector3Array(); var C := PackedColorArray(); var U := PackedVector2Array()
	# every run of kerb, measured along its edge and cut into equal red and white blocks (~1.5 m each, stretched a
	# touch so a run always starts and ends on a whole block) - the same rhythm on every corner of every circuit
	for st in T.N:
		if on[st] == 0 or on[(st - 1 + T.N) % T.N] == 1: continue
		var ids := []
		var k := st
		while on[k] == 1 and ids.size() < T.N:
			ids.append(k); k = (k + 1) % T.N
		ids.append(k)   # the run's last segment ends on the next sample
		if ids.size() < 3: continue
		var E := []; var Dv := []; var cl := [0.0]
		for q in ids.size():
			var e := T.P(ids[q], sg * T.hw); E.append(e); Dv.append(T.P(ids[q], sg * (T.hw + 1.0)) - e)
			if q > 0: cl.append(cl[q - 1] + (E[q] - E[q - 1]).length())
		var tot: float = cl[cl.size() - 1]
		var nblk := maxi(1, int(round(tot / 1.5))); var blk := tot / nblk
		var cuts := cl.duplicate()
		for b in range(1, nblk): cuts.append(b * blk)
		for q in range(1, cl.size()):   # finer cuts on bends, so the kerb follows a smooth curve
			var mm := T.subdiv(ids[q - 1])
			for sub in range(1, mm): cuts.append(lerpf(cl[q - 1], cl[q], float(sub) / mm))
		cuts.sort()
		var at := func(u: float) -> Array:   # edge point and outward vector at distance u along the run
			var q := 1
			while q < cl.size() - 1 and cl[q] < u: q += 1
			var t := clampf((u - cl[q - 1]) / maxf(cl[q] - cl[q - 1], 1e-4), 0.0, 1.0)
			var q0 := maxi(q - 2, 0); var q3 := mini(q + 1, cl.size() - 1)
			return [Track.cr2(E[q0], E[q - 1], E[q], E[q3], t), Track.cr2(Dv[q0], Dv[q - 1], Dv[q], Dv[q3], t)]
		var ramp := func(u: float) -> float: return clampf(minf(u, tot - u) / 2.2, 0.0, 1.0)
		for c in cuts.size() - 1:
			var u0: float = cuts[c]; var u1: float = cuts[c + 1]
			if u1 - u0 < 0.01: continue
			var col: Color = ca if int(((u0 + u1) * 0.5) / blk) % 2 == 0 else cb
			var a0: Array = at.call(u0); var a1: Array = at.call(u1)
			var ci: Vector2 = a0[0]; var cj: Vector2 = a1[0]; var di: Vector2 = a0[1]; var dj: Vector2 = a1[1]
			var ki: float = ramp.call(u0); var kj: float = ramp.call(u1)
			var along := Vector3(cj.x - ci.x, 0, cj.y - ci.y)
			for pk in KERB_PROF.size() - 1:
				var q0: Array = KERB_PROF[pk]; var q1: Array = KERB_PROF[pk + 1]
				var A0 := Vector3(ci.x + di.x * q0[0], q0[1] * ki, ci.y + di.y * q0[0]); var A1 := Vector3(ci.x + di.x * q1[0], q1[1] * ki, ci.y + di.y * q1[0])
				var B0 := Vector3(cj.x + dj.x * q0[0], q0[1] * kj, cj.y + dj.y * q0[0]); var B1 := Vector3(cj.x + dj.x * q1[0], q1[1] * kj, cj.y + dj.y * q1[0])
				var nrm := along.cross(A1 - A0).normalized()
				var outv := Vector3(di.x, 0, di.y).normalized()
				if nrm.dot(Vector3.UP + outv * 0.5) < 0.0: nrm = -nrm
				if nrm.length_squared() < 0.5: nrm = Vector3.UP
				for t in [[A0, A1, B0], [A1, B1, B0]]:
					var tv: Array = t
					# Godot's front faces wind clockwise as seen from the side the normal points to
					if ((tv[1] as Vector3) - tv[0]).cross((tv[2] as Vector3) - tv[0]).dot(nrm) > 0.0: tv = [tv[0], tv[2], tv[1]]
					for v in tv:
						V.append(v); Nn.append(nrm); C.append(col); U.append(Vector2(q0[0], u0 * 0.08))
	if V.is_empty(): return
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = V; arr[Mesh.ARRAY_NORMAL] = Nn; arr[Mesh.ARRAY_COLOR] = C; arr[Mesh.ARRAY_TEX_UV] = U
	var am := ArrayMesh.new(); am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	# no shadow casting: a 20 cm kerb's own shadow map self-shadows its flat top (it all went dark)
	var mi := MeshInstance3D.new(); mi.mesh = am; mi.material_override = mat; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(mi)

var bank_on := false
var cam_h := 0.0
## the oval surface's height under a world point that lies across the track from fractional sample fi
## the centre line between samples on the same Catmull-Rom curve the strip edges use (a straight chord here put
## every vertex's lateral offset - and so its banking height - a little off mid-segment: a saw-tooth of facets
## across every banked corner)
func _cl(i0: int, t: float) -> Vector2:
	var im := (i0 - 1 + T.N) % T.N; var i1 := (i0 + 1) % T.N; var i2 := (i0 + 2) % T.N
	return Track.cr2(Vector2(T.x[im], T.y[im]), Vector2(T.x[i0], T.y[i0]), Vector2(T.x[i1], T.y[i1]), Vector2(T.x[i2], T.y[i2]), t)

## the banked surface's exact height under a world point near sample i (the same surface the strips are built on)
func _surf_y(i: int, px: float, py: float) -> float:
	if i < 0: return T.h_at(px, py)
	var fi := float(i) + ((px - T.x[i]) * T.tx[i] + (py - T.y[i]) * T.ty[i]) / T.ds
	fi = fposmod(fi, float(T.N))
	return _bank_y(fi, Vector2(px, py))

func _bank_y(fi: float, p: Vector2) -> float:
	var i0 := int(floorf(fi)) % T.N; var i1 := (i0 + 1) % T.N; var t := fi - floorf(fi)
	var c := _cl(i0, t)
	var n := Vector2(lerpf(T.nx[i0], T.nx[i1], t), lerpf(T.ny[i0], T.ny[i1], t)).normalized()
	return T.surf_h(fi, (p - c).dot(n))

func _bank_n(fi: float, p: Vector2) -> Vector3:
	var i0 := int(floorf(fi)) % T.N; var i1 := (i0 + 1) % T.N; var t := fi - floorf(fi)
	var c := _cl(i0, t)
	var n := Vector2(lerpf(T.nx[i0], T.nx[i1], t), lerpf(T.ny[i0], T.ny[i1], t)).normalized()
	var lat := (p - c).dot(n)
	var o := T.out_lat(lat)
	# (the track's own edge vertices sit exactly at +-hw: a hair's rounding put some just outside, lit flat, and
	# the banking was shaded in stripes. Within a few cm of the edge they take the banking's tilt.)
	if absf(o) < T.hw + 0.3: return T.surf_up(fi, signf(lat) * minf(absf(lat), T.hw - 0.01))
	if o > T.hw:
		# the embankment's back slope leans away from the track
		var top := T.wall(i0, -T.turn_sg) + 0.75 + T.EMB_TOP
		if o > top + 0.1 and T.edge_h(fi) > 0.05: return (Vector3.UP + Vector3(n.x, 0, n.y) * (-T.turn_sg) / T.EMB_SLOPE).normalized()
		return Vector3.UP
	return T.surf_up(fi, lat)

## world_uv > 0: texture laid flat in world space (1 / world_uv metres per tile), never stretched along the track
func strip(fn: Callable, mat: Material, uv_scale := 0.08, world_uv := 0.0) -> MeshInstance3D:
	var run := maxi(10, int(100.0 / T.ds)); var first: MeshInstance3D = null
	for s0 in range(0, T.N, run):
		var mi := _strip_part(fn, mat, uv_scale, s0, mini(T.N, s0 + run), world_uv)
		if first == null and mi != null: first = mi
	return first

func _strip_part(fn: Callable, mat: Material, uv_scale: float, i0: int, i1: int, world_uv := 0.0) -> MeshInstance3D:
	var V := PackedVector3Array(); var C := PackedColorArray(); var U := PackedVector2Array(); var Nn := PackedVector3Array()
	var nxt = fn.call(i0)
	var prv = fn.call((i0 - 1 + T.N) % T.N)
	for i in range(i0, i1):
		var a = nxt; var b = fn.call((i + 1) % T.N)
		var pa = prv; prv = a; nxt = b
		if a == null or b == null: continue
		# smooth curve through the neighbouring cross-sections (where they exist), cut finer on bends
		var c = fn.call((i + 2) % T.N)
		if pa == null: pa = [2.0 * a[0] - b[0], 2.0 * a[1] - b[1]]
		if c == null: c = [2.0 * b[0] - a[0], 2.0 * b[1] - a[1]]
		var m := T.subdiv(i)
		var two: bool = a.size() > 4
		for sub in m:
			var ta := float(sub) / m; var tb := float(sub + 1) / m
			var e0a: Vector2 = Track.cr2(pa[0], a[0], b[0], c[0], ta); var e1a: Vector2 = Track.cr2(pa[1], a[1], b[1], c[1], ta)
			var e0b: Vector2 = Track.cr2(pa[0], a[0], b[0], c[0], tb); var e1b: Vector2 = Track.cr2(pa[1], a[1], b[1], c[1], tb)
			var ha: float = a[3]
			var p0 := Vector3(e0a.x, ha, e0a.y); var p1 := Vector3(e1a.x, ha, e1a.y); var q0 := Vector3(e0b.x, ha, e0b.y); var q1 := Vector3(e1b.x, ha, e1b.y)
			if bank_on:
				# on an oval's banking every strip lies on the tilted surface
				p0.y += _bank_y(i + ta, e0a); p1.y += _bank_y(i + ta, e1a); q0.y += _bank_y(i + tb, e0b); q1.y += _bank_y(i + tb, e1b)
			var v0 := (i + ta) * T.ds * uv_scale; var v1 := (i + tb) * T.ds * uv_scale
			var ca0: Color = (a[2] as Color).lerp(b[2], ta); var cb0: Color = (a[2] as Color).lerp(b[2], tb)
			var ca1: Color = ((a[4] if two else a[2]) as Color).lerp(b[4] if two else b[2], ta); var cb1: Color = ((a[4] if two else a[2]) as Color).lerp(b[4] if two else b[2], tb)
			if not two: ca0 = a[2]; cb0 = a[2]; ca1 = a[2]; cb1 = a[2]
			# Godot front faces are clockwise seen from above: make every road triangle face up
			var t1 := [[p0, Vector2(0, v0), ca0], [p1, Vector2(1, v0), ca1], [q0, Vector2(0, v1), cb0]]
			var t2 := [[p1, Vector2(1, v0), ca1], [q1, Vector2(1, v1), cb1], [q0, Vector2(0, v1), cb0]]
			for tri in [t1, t2]:
				var tv: Array = tri
				if ((tv[1][0] as Vector3) - tv[0][0]).cross((tv[2][0] as Vector3) - tv[0][0]).y > 0: tv = [tv[0], tv[2], tv[1]]
				for vv in tv:
					V.append(vv[0]); U.append(vv[1]); C.append(vv[2])
					# tilted: light it as the slope it is (the surface's own normal, smooth across the triangles)
					Nn.append(_bank_n(i + (ta if vv[1].y == v0 else tb), Vector2(vv[0].x, vv[0].z)) if bank_on else Vector3.UP)
	if V.size() == 0: return null      # (nothing on this stretch: create nothing, so nothing is left unfreed)
	var mi := MeshInstance3D.new()
	if world_uv > 0.0:
		for k in V.size(): U[k] = Vector2(V[k].x, V[k].z) * world_uv
	var arr := []; arr.resize(Mesh.ARRAY_MAX); arr[Mesh.ARRAY_VERTEX] = V; arr[Mesh.ARRAY_NORMAL] = Nn; arr[Mesh.ARRAY_COLOR] = C; arr[Mesh.ARRAY_TEX_UV] = U
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	mi.mesh = m; mi.material_override = mat; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(mi)
	return mi

static func toon(m: BaseMaterial3D) -> BaseMaterial3D:
	# cartoon look: two-tone diffuse, crisp highlight
	# a toon highlight on a rough surface is too faint to see: skip its per-pixel maths on matte things
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP; m.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX if m.roughness < 0.75 else BaseMaterial3D.SPECULAR_DISABLED
	return m

## phones: the big flat surfaces (the ground, the dry track) are lit per vertex instead of per pixel. They're
## flat, so the sun lands on them exactly the same either way, and they fill most of the screen (~3 million
## pixels at full resolution) - the lighting maths then runs a handful of times instead of millions.
static func flat_lit(m: BaseMaterial3D) -> void:
	if Q.low and Q.perf and not Q.flag("pixlit"): m.shading_mode = BaseMaterial3D.SHADING_MODE_PER_VERTEX

## the track surface (see road.gdshader); in the wet the old reflective material keeps the puddle sheen
func _asphalt_mat() -> Material:
	var sh := Shader.new(); sh.code = (load("res://shaders/road.gdshader") as Shader).code
	if (Q.low and Q.perf and not Q.flag("pixlit")) or Q.flag("vlroad"): sh.code = sh.code.replace("render_mode diffuse_burley,", "render_mode vertex_lighting, diffuse_burley,")
	var m := ShaderMaterial.new(); m.shader = sh
	m.set_shader_parameter("asph", load("res://tex/asphalt.jpg")); m.set_shader_parameter("blob", tx_("noise_blob"))
	m.set_shader_parameter("asph_n", load("res://tex/asphalt_n.png")); m.set_meta("bump", 0.9); _bump_mats.append(m)
	if Q.flag("nograin"): m.set_shader_parameter("grain", 0.0); m.set_shader_parameter("patches", 0.0)
	# wet: dark glossy tarmac and standing water (in the shader now - the same material dry or wet)
	m.set_shader_parameter("wet", 1.0 if W.wet else 0.0)
	if Q.flag("unshroad"): sh.code = sh.code.replace("render_mode diffuse_burley,", "render_mode unshaded,")
	return m

## loose ground with relief (gravel, stage roads): see detail.gdshader
func detail_mat(t: Texture2D, n: Texture2D, bump := 1.0) -> ShaderMaterial:
	var m := ShaderMaterial.new(); m.shader = preload("res://shaders/detail.gdshader")
	m.set_shader_parameter("tex", t); m.set_shader_parameter("tex_n", n); m.set_shader_parameter("blob", tx_("noise_blob")); m.set_shader_parameter("bump", bump)
	m.set_meta("bump", bump); _bump_mats.append(m)
	return m

func vc_mat(t: Texture2D = null, rough := 0.9) -> StandardMaterial3D:
	var m := StandardMaterial3D.new(); m.vertex_color_use_as_albedo = true; m.cull_mode = BaseMaterial3D.CULL_DISABLED; m.roughness = rough
	if t: m.albedo_texture = t
	toon(m)
	return m

func box(w: float, h: float, d: float, color: Color, pos: Vector3, rot_y := 0.0, parent: Node3D = null, shadow := true) -> MeshInstance3D:
	# soft look: rounded edges on every block (pit building, stands, walls)
	var mi := MeshInstance3D.new(); mi.mesh = Geo.rounded_box_mesh(Vector3(w, h, d), minf(0.35, minf(w, minf(h, d)) * 0.3), 3)
	var m := StandardMaterial3D.new(); m.albedo_color = color; m.roughness = 0.85; toon(m); mi.material_override = m
	mi.position = pos; mi.rotation.y = rot_y
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	(parent if parent else self).add_child(mi); return mi

## instanced scenery, split into ~90 m cells so the renderer can skip every cell that's off screen (the race
## camera only ever sees a small part of the circuit)
const CELL := 90.0
func multimesh(mesh: Mesh, list: Array, setup: Callable, mat: Material, shadow := true) -> MultiMeshInstance3D:
	var cells := {}
	for it in list:
		var r: Array = setup.call(it)
		var o: Vector3 = (r[0] as Transform3D).origin
		var key := Vector2i(floori(o.x / CELL), floori(o.z / CELL))
		if not cells.has(key): cells[key] = []
		cells[key].append(r)
	var first: MultiMeshInstance3D = null
	for key in cells:
		var rows: Array = cells[key]
		var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true; mm.mesh = mesh; mm.instance_count = rows.size()
		for k in rows.size():
			mm.set_instance_transform(k, rows[k][0]); mm.set_instance_color(k, rows[k][1])
		var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if shadow else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(mi)
		if first == null: first = mi
	if first == null:
		first = MultiMeshInstance3D.new(); add_child(first)
	return first

## cartoon ink outline for a MultiMesh: draws the same instances again, inflated and inside-out, in ink
func ink(mi: MultiMeshInstance3D, width: float, radial := false) -> void:
	return   # replaced by the full-screen ink pass (Ink.attach), which also draws every crease
	var m := ShaderMaterial.new(); m.shader = preload("res://shaders/outline_env.gdshader")
	m.set_shader_parameter("width", width); m.set_shader_parameter("mode", 1 if radial else 0)
	if W.night: m.set_shader_parameter("ink", Color(0.03, 0.03, 0.06))
	var o := MultiMeshInstance3D.new(); o.multimesh = mi.multimesh; o.material_override = m
	o.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(o)

# ======================================================================= track scene
## ground colour for the time of day and weather
func _lit_ground(c: Color) -> Color:
	if W.wet: c = c.lerp(Color.html("4a524a"), 0.35) * 0.7
	if (W.night and not floodlit): c = c * 0.55
	if W.tod == "dusk": c = c.lerp(Color.html("8a7a50"), 0.06)
	c.a = 1.0
	return c

## the ground: one grid mesh (16 m cells) whose vertex colours carry broad, soft colour drifts and the circuit's
## second ground colour in blotches (snow on the Alpine Ring, red earth at Serra, bare sand by the coast...). The
## colour rides on the vertices, so it costs the GPU nothing per pixel: still one draw, same texture as before.
var _gn: FastNoiseLite; var _gp: FastNoiseLite; var _patch_c: Color; var _patch_t := 1.0
func _ground_setup(gc: Color) -> void:
	_gn = FastNoiseLite.new(); _gn.seed = hash(T.def.id); _gn.frequency = 1.0 / 160.0; _gn.fractal_octaves = 2
	_gp = FastNoiseLite.new(); _gp.seed = hash(T.def.id) + 7; _gp.frequency = 1.0 / 85.0; _gp.fractal_octaves = 3
	var pa: Array = TH.get("patch", ["000000", 0.0])
	var pc := Color.html(pa[0]) * 0.92
	# (on grass, the patches are drier or lusher grass, in the same natural range as the ground itself)
	if TH.tex == "grass" and TH.get("patch_tex", "grass") == "grass": pc = Color.from_hsv(pc.h - 0.012, minf(1.0, pc.s * 1.3), pc.v * 0.47)
	_patch_c = _lit_ground(pc); _patch_t = 0.3 - float(pa[1]) * 0.55
	_gw = FastNoiseLite.new(); _gw.seed = hash(T.def.id) + 13; _gw.frequency = 1.0 / 230.0; _gw.fractal_octaves = 2
	var wa: float = TH.get("water", 0.0)
	water_t = (0.72 - wa * 0.35) if wa > 0.0 else 1.0

## the ground colour at a point (a = the patch noise, 0..1; the ground shader cuts the patches from it)
func ground_at(x: float, y: float, gc: Color) -> Color:
	var n := _gn.get_noise_2d(x, y)
	var c := Color.from_hsv(gc.h + n * 0.025, gc.s * (1.0 - n * 0.12), gc.v * (1.0 + n * 0.13))
	c.a = clampf(_gp.get_noise_2d(x, y) * 0.5 + 0.5, 0.0, 1.0)
	return c

var pal_v := Vector4(1, 1, 1, 1)
## a colour through the landscape palette (the same sum the ground and props shaders do, for colours set on the CPU)
func palc(c: Color) -> Color:
	var l := c.r * 0.3 + c.g * 0.59 + c.b * 0.11
	return Color(lerpf(l, c.r, pal_v.w) * pal_v.x, lerpf(l, c.g, pal_v.w) * pal_v.y, lerpf(l, c.b, pal_v.w) * pal_v.z, c.a)

static var _gshader: Shader
func _ground_mat(gtex: Texture2D) -> ShaderMaterial:
	if _gshader == null:
		_gshader = Shader.new()
		var code: String = (load("res://shaders/ground.gdshader") as Shader).code
		if Q.low and Q.perf and not Q.flag("pixlit"): code = code.replace("render_mode diffuse_lambert_wrap,", "render_mode vertex_lighting, diffuse_lambert_wrap,")
		_gshader.code = code
	var m := ShaderMaterial.new(); m.shader = _gshader
	var pa: Array = TH.get("patch", ["000000", 0.0])
	m.set_shader_parameter("tex", gtex); m.set_shader_parameter("blob", tx_("noise_blob")); m.set_shader_parameter("tex_mul", _gmul)
	if TH.tex == "grass": m.set_shader_parameter("tex_n", load("res://tex/grass_n.png")); m.set_shader_parameter("bump", 0.9); m.set_meta("bump", 0.9); _bump_mats.append(m)
	# sand: rippled, grainy sand (tools: gen_sand.py) instead of the soft noise
	var ptx: String = TH.get("patch_tex", "grass")
	m.set_shader_parameter("patch_tex", load("res://tex/sand_rip.jpg") if ptx == "sand" else (load("res://tex/grass_real.jpg") if ptx == "grass" else tx_("noise_" + ptx)))
	m.set_shader_parameter("patch_mul", 2.0 if ptx == "grass" else 1.0)
	m.set_shader_parameter("patch_col", _patch_c)
	m.set_shader_parameter("patch_t", _patch_t * 0.5 + 0.5)
	m.set_shader_parameter("patch_k", 1.0 if float(pa[1]) > 0.0 else 0.0)
	m.set_shader_parameter("rim", TH.get("rim", 0.1))
	m.set_shader_parameter("mow", TH.get("mow", 0.1 if TH.tex == "grass" else 0.0))
	m.set_shader_parameter("water_t", water_t)
	var wk := 0.45 if W.night else (0.95 if W.tod == "dusk" else 1.0)
	var deep := Color.html(TH.get("water_col", "5aa6c8")) * wk; var shallow := Color.html("9ad8d6") * wk; var beach := Color.html(TH.get("shore", "ecd3a3")) * wk * (0.8 if W.wet else 1.0)
	m.set_shader_parameter("w_deep", deep); m.set_shader_parameter("w_shallow", shallow); m.set_shader_parameter("w_beach", beach)
	m.set_shader_parameter("w_glint", Color(1, 1, 1) * (0.5 if (W.night and not floodlit) else 0.9))
	return m

func _ground_mesh(r: Rect2, gc: Color) -> ArrayMesh:
	_ground_setup(gc)
	var cell := 16.0
	var nx := int(ceil(r.size.x / cell)) + 1; var ny := int(ceil(r.size.y / cell)) + 1
	var V := PackedVector3Array(); var C := PackedColorArray(); var U := PackedVector2Array(); var Nn := PackedVector3Array(); var I := PackedInt32Array()
	var U2 := PackedVector2Array()
	V.resize(nx * ny); C.resize(nx * ny); U.resize(nx * ny); Nn.resize(nx * ny); Nn.fill(Vector3.UP); U2.resize(nx * ny)
	# water: lakes and sea from a broad noise, kept away from the track (stamped out within ~14 m of the barriers,
	# fading in over the next 25 m), so it's always scenery and never under the road
	var land := PackedFloat32Array(); land.resize(nx * ny); land.fill(1.0)
	if water_t < 1.0:
		var rr := int(ceil(45.0 / cell))
		for j0 in range(0, T.N, 2):
			var gi := int(round((T.x[j0] - r.position.x) / cell)); var gj := int(round((T.y[j0] - r.position.y) / cell))
			var wl := maxf(T.wp[j0], T.wn[j0])
			for dj in range(-rr, rr + 1):
				for di in range(-rr, rr + 1):
					var ii := gi + di; var jj := gj + dj
					if ii < 0 or jj < 0 or ii >= nx or jj >= ny: continue
					var k := jj * nx + ii
					var d := Vector2(r.position.x + ii * cell - T.x[j0], r.position.y + jj * cell - T.y[j0]).length() - wl
					land[k] = minf(land[k], clampf((d - 5.0) / 12.0, 0.0, 1.0))
	for j in ny:
		for i in nx:
			var x := r.position.x + i * cell; var y := r.position.y + j * cell; var k := j * nx + i
			V[k] = Vector3(x, 0, y); U[k] = Vector2(x / 24.0, y / 24.0); C[k] = ground_at(x, y, gc)
			U2[k] = Vector2(water_at(x, y) * land[k] if water_t < 1.0 else 0.0, 0.0)
	for j in ny - 1:
		for i in nx - 1:
			var a := j * nx + i
			I.append_array([a, a + 1, a + nx, a + 1, a + nx + 1, a + nx])
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = V; arr[Mesh.ARRAY_NORMAL] = Nn; arr[Mesh.ARRAY_COLOR] = C; arr[Mesh.ARRAY_TEX_UV] = U; arr[Mesh.ARRAY_INDEX] = I
	arr[Mesh.ARRAY_TEX_UV2] = U2
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

var _gw: FastNoiseLite; var water_t := 1.0; var _gc := Color.GREEN
func water_at(x: float, y: float) -> float:
	return clampf(_gw.get_noise_2d(x, y) * 0.5 + 0.5, 0.0, 1.0)

## is this spot open water? (props, trees and buildings stay out of it; clr = T.clearance at the spot)
func is_water(x: float, y: float, clr: float, margin := 0.03) -> bool:
	if water_t >= 1.0: return false
	return water_at(x, y) * clampf((clr - 5.0) / 12.0, 0.0, 1.0) > water_t - margin

func _build_track() -> void:
	var b := T.bounds
	var gw := b.size.x + 1200; var gh := b.size.y + 1200
	var gbase := Color.html(TH.get("ground", T.def.ground))
	# the palette colour as designed (no saturation boost)
	# realism: grass is a deep, natural green in sunlight (the old pastel lime washed out to cream in the sun)
	var grassy: bool = TH.tex == "grass"
	# (stylised: the grass stays in the palette's sage and olive - the old x1.45 saturation made it acid green)
	var gc := _lit_ground(Color.from_hsv(gbase.h - (0.012 if grassy else 0.0), minf(1.0, gbase.s * (1.12 if grassy else 1.15)), gbase.v * (0.5 if grassy else 0.6)))
	var gtex: Texture2D = load("res://tex/sand_rip.jpg") if TH.tex == "sand" else (load("res://tex/grass_real.jpg") if TH.tex == "grass" else tx_("noise_" + TH.tex))
	_gmul = 2.0 if TH.tex == "grass" else 1.0
	_gc = gc
	var ground := MeshInstance3D.new(); ground.mesh = _ground_mesh(b.grow(600.0), gc); ground.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ground.material_override = _ground_mat(gtex); add_child(ground)
	if water_t < 1.0:
		var nw := 0
		for i in range(0, T.N, 5):
			for sg: float in [-1.0, 1.0]:
				for off: float in [10.0, 20.0, 35.0]:
					var q := T.P(i, sg * (T.wall(i, sg) + off))
					if is_water(q.x, q.y, T.clearance(q.x, q.y), 0.0):
						nw += 1
						if not prop_seen.has("water"): prop_seen["water"] = q
		if Q.flag("verbose"): print("WATER spots ", nw)
	# drifting cloud shadows (none at night): drawn by the ink pass, see Ink.attach
	cloud_k = 0.0 if (W.night or Q.perf) else (0.14 if W.wet else (0.14 if W.wx == "overcast" else (0.18 if W.tod == "dusk" else 0.24)))
	# physics: ground plane + barrier walls (debris collides with them)
	var gb := StaticBody3D.new(); gb.collision_layer = 1; var gs := CollisionShape3D.new(); gs.shape = WorldBoundaryShape3D.new(); gb.add_child(gs); add_child(gb)
	# road surfaces
	var road: Material = _asphalt_mat()
	_road_mat = road
	# track surface colours; at night and dusk they're dimmed so the headlights and floodlights do the work
	var dim := 0.5 if (W.night and not floodlit) else (0.95 if W.tod == "dusk" else 1.0)
	_dim = dim
	var L := func(r: float, g: float, bb: float) -> Color: return Color(r * dim, g * dim, bb * dim)
	var verge := gc * 1.08; verge.a = 1.0
	var verge_mat: Material = vc_mat(gtex, 0.95)
	var mow: float = TH.get("mow", 0.1 if TH.tex == "grass" else 0.0)
	if mow > 0.0:
		var vs := Shader.new(); vs.code = (load("res://shaders/verge.gdshader") as Shader).code; _verge_sh = vs
		if Q.low and Q.perf and not Q.flag("pixlit"): vs.code = vs.code.replace("render_mode diffuse_lambert_wrap,", "render_mode vertex_lighting, diffuse_lambert_wrap,")
		var vm := ShaderMaterial.new(); vm.shader = vs; vm.set_shader_parameter("tex", gtex); vm.set_shader_parameter("mow", mow); vm.set_shader_parameter("tex_mul", _gmul); vm.set_shader_parameter("blob", tx_("noise_blob"))
		if TH.tex == "grass": vm.set_shader_parameter("tex_n", load("res://tex/grass_n.png")); vm.set_shader_parameter("bump", 0.9); vm.set_meta("bump", 0.9); _bump_mats.append(vm)
		verge_mat = vm
	if verge_mat is StandardMaterial3D and _gmul > 1.0: (verge_mat as StandardMaterial3D).albedo_color = Color(_gmul, _gmul, _gmul)
	strip(func(i):
		var a := T.P(i, -T.wn[i]); var bb := T.P(i, T.wp[i])
		var ca := ground_at(a.x, a.y, gc) * 1.08; var cb := ground_at(bb.x, bb.y, gc) * 1.08; ca.a = 1.0; cb.a = 1.0
		return [a, bb, ca, 0.012, cb], verge_mat)
	# asphalt colour by landscape: sun-bleached and warm in the desert, fresh and dark at the docks
	var at: Color = { "desert": Color(1.12, 1.04, 0.92), "city": Color(0.86, 0.86, 0.88), "alpine": Color(0.98, 1.0, 1.04), "italy": Color(1.05, 1.0, 0.94) }.get(TH.biome, Color(1, 1, 1))
	var rally := T.kind == "rally"; var oval := T.kind == "oval"
	bank_on = T.banked()
	Fx.bank_T = T if bank_on else null
	var loose_c := Color.html(TH.get("surf", "c4ab84")) * dim; loose_c.a = 1.0
	var loose_m: Material = detail_mat(load("res://tex/gravel_peb.jpg"), load("res://tex/gravel_n.png"))
	if rally:
		# a loose stage road: packed gravel / dirt / snow in world space, worn into two darker ruts on the line,
		# its edges spilling onto the verge
		if T.def.get("surface", "") == "snow":
			# packed snow: wind-rippled and bright, no grit in it
			loose_m = vc_mat(load("res://tex/sand_rip.jpg"), 0.9)
		strip(func(i): return [T.P(i, -T.hw), T.P(i, T.hw), loose_c, 0.02], loose_m, 0.08, 1.0 / 7.0)
		var rut := loose_c * (0.8 if T.def.get("surface", "") != "snow" else 0.86); rut.a = 1.0
		if T.def.get("surface", "") == "snow": rut = Color(rut.r * 0.8, rut.g * 0.87, rut.b * 0.97, 1.0)   # icy, polished ruts
		for w: float in [-0.85, 0.85]:
			strip(func(i): return [T.P(i, clampf(T.line[i] * 0.85 + w, -T.hw + 0.5, T.hw - 0.5) - 0.32), T.P(i, clampf(T.line[i] * 0.85 + w, -T.hw + 0.5, T.hw - 0.5) + 0.32), rut, 0.022], loose_m, 0.08, 1.0 / 7.0)
		for sg: float in [-1.0, 1.0]:
			strip(func(i):
				var vg := ground_at(T.P(i, sg * (T.hw + 1.6)).x, T.P(i, sg * (T.hw + 1.6)).y, gc) * 1.08; vg.a = 1.0
				return [T.P(i, sg * (T.hw - 0.05)), T.P(i, sg * (T.hw + 1.6)), loose_c, 0.017, vg.lerp(loose_c, 0.25)], loose_m, 0.08, 1.0 / 7.0)
	elif oval:
		# an oval: wide dark tarmac, steeper (and a shade darker, the camera sees it tilted) up the banking; a flat
		# light apron inside, with the yellow line that marks the racing surface
		var base: Color = L.call(0.2 * at.r, 0.2 * at.g, 0.205 * at.b)
		if not Q.flag("nobase"): strip(func(i):
			var bk := T.bank[i] / maxf(float(T.def.get("bank", 0.3)), 0.01)
			var lo: Color = base; var hi: Color = base * (1.0 - 0.16 * bk); hi.a = 1.0
			if T.turn_sg > 0: return [T.P(i, -T.hw), T.P(i, T.hw), hi, 0.02, lo]
			return [T.P(i, -T.hw), T.P(i, T.hw), lo, 0.02, hi], road)
		var isg := T.turn_sg   # the inside is the side the circuit turns toward
		var apron: Color = L.call(0.47, 0.465, 0.45)
		# concrete: finer, fainter grain than the tarmac
		var conc: Material = road
		if road is ShaderMaterial:
			conc = (road as ShaderMaterial).duplicate(); conc.set_shader_parameter("grain", 0.35); conc.set_shader_parameter("patches", 0.04); conc.set_shader_parameter("scale", 0.12)
		strip(func(i): return [T.P(i, isg * T.hw), T.P(i, isg * (T.hw + 5.5)), apron, 0.019], conc)
		var yl := Color.html(TH.get("paint", ["ffffff", "f2cf75"])[1]) * (dim * 0.9); yl.a = 1.0
		strip(func(i): return [T.P(i, isg * (T.hw - 0.4)), T.P(i, isg * (T.hw - 0.1)), yl, 0.03], road)
		# up at the top of the banking: a concrete strip to the foot of the wall, and behind the wall the
		# embankment that carries the height, grass on top, sloping back down to the ground
		var osg := -isg
		strip(func(i): return [T.P(i, osg * (T.hw - 0.02)), T.P(i, osg * (T.wall(i, osg) + 0.3)), apron * 0.92, 0.02], conc)
		var emb := ground_at(T.x[0], T.y[0], gc) * 1.04; emb.a = 1.0
		var emb2 := emb * 0.9; emb2.a = 1.0
		# (only where the banking actually lifts it: lying on the ground it would flicker against the grass)
		strip(func(i):
			if T.edge_h(i) < 0.08 and T.edge_h((i + 1) % T.N) < 0.08: return null
			return [T.P(i, osg * (T.wall(i, osg) + 0.7)), T.P(i, osg * (T.wall(i, osg) + 0.75 + T.EMB_TOP)), emb, 0.04], road)
		strip(func(i):
			var H := T.edge_h(i)
			if H < 0.08 and T.edge_h((i + 1) % T.N) < 0.08: return null
			return [T.P(i, osg * (T.wall(i, osg) + 0.75 + T.EMB_TOP)), T.P(i, osg * (T.wall(i, osg) + 0.75 + T.EMB_TOP + H * T.EMB_SLOPE + 0.3)), emb, 0.04, emb2], road)
	else:
		# palette tarmac: a warm violet grey, the racing line a soft shade darker
		# the tarmac itself: a deeper, richer grey, dusty toward the edges
		var main_rd: Material = road
		if road is ShaderMaterial: main_rd = (road as ShaderMaterial).duplicate(); main_rd.set_shader_parameter("edge_k", 1.0); _bump_mats.append(main_rd)
		strip(func(i): return [T.P(i, -T.hw), T.P(i, T.hw), L.call(0.235 * at.r, 0.235 * at.g, 0.24 * at.b), 0.02], main_rd)
	# rubbered-in racing line: darkest through the corners and in the braking zones before them
	var rub := PackedFloat32Array(); rub.resize(T.N)
	var rspan := maxi(2, int(6.0 / T.ds))
	for i in T.N:
		var a0 := Vector2(T.x[i] - T.x[(i - rspan + T.N) % T.N], T.y[i] - T.y[(i - rspan + T.N) % T.N]).angle()
		var a1 := Vector2(T.x[(i + rspan) % T.N] - T.x[i], T.y[(i + rspan) % T.N] - T.y[i]).angle()
		rub[i] = clampf(absf(wrapf(a1 - a0, -PI, PI)) * 2.2, 0.0, 1.0)
	var rub2 := rub.duplicate(); var rback := int(45.0 / T.ds)
	for i in T.N:
		if rub[i] > 0.35:
			for d in range(1, rback):
				var j := (i - d + T.N) % T.N; rub2[j] = maxf(rub2[j], rub[i] * (1.0 - float(d) / rback) * 0.8)
	var rl_mat: Material = road
	if road is ShaderMaterial:
		rl_mat = (road as ShaderMaterial).duplicate(); rl_mat.set_shader_parameter("rubber", 1.0)
	if oval:
		# the rubbered groove: only a few percent darker than the tarmac right under it (which itself darkens
		# up the banking), in two soft steps so it has no hard edge
		var ob: Color = L.call(0.2 * at.r, 0.2 * at.g, 0.205 * at.b)
		var under := func(i: int) -> Color:
			var bk := T.bank[i] / maxf(float(T.def.get("bank", 0.3)), 0.01)
			var f := clampf((T.line[i] + T.hw) / (2.0 * T.hw), 0.0, 1.0)
			if T.turn_sg > 0: f = 1.0 - f   # (f = 0 on the low side, 1 at the top of the banking)
			var c: Color = ob * (1.0 - 0.16 * bk * f); c.a = 1.0
			return c
		for band in [[1.9, 0.975, 0.0218], [0.95, 0.95, 0.0222]]:
			var w: float = band[0]; var kk: float = band[1]; var hh: float = band[2]
			strip(func(i):
				var c: Color = under.call(i) * (kk * (1.0 - 0.04 * rub2[i])); c.a = 1.0
				return [T.P(i, T.line[i] - w), T.P(i, T.line[i] + w), c, hh], rl_mat)
	elif not rally: strip(func(i):
		var k := 1.0 - 0.1 * rub2[i]
		return [T.P(i, T.line[i] - 1.1), T.P(i, T.line[i] + 1.1), L.call(0.25 * at.r * k, 0.25 * at.g * k, 0.255 * at.b * k), 0.022], rl_mat)
	var tcol := func(h: String, k := 1.0) -> Color:
		var c := Color.html(h) * (dim * k); c.a = 1.0
		return c
	var kerb_a: Color = tcol.call(TH.kerb[0], 0.94); var kerb_b: Color = tcol.call(TH.kerb[1], 0.97)
	var paint: Array = TH.get("paint", ["ffffff", "ffffff"])
	var paint_a: Color = tcol.call(paint[0], 0.82); var paint_b: Color = tcol.call(paint[1], 0.8)
	# gravel traps: real packed pebbles (tools: gen_gravel.py), laid in world space so they're never stretched
	var gravel: Material = detail_mat(load("res://tex/gravel_peb.jpg"), load("res://tex/gravel_n.png"))
	var gravel_col := Color(0.93, 0.92, 0.88) * (0.42 if (W.night and not floodlit) else (0.95 if W.tod == "dusk" else 1.0)) * (0.75 if W.wet else 1.0); gravel_col.a = 1.0
	for sg: float in ([-1.0, 1.0] if T.kind == "road" else []):
		strip(func(i): return [T.P(i, sg * (T.hw - 0.55)), T.P(i, sg * (T.hw - 0.3)), L.call(0.95, 0.95, 0.95), 0.03], road)
		_kerbs3d(sg, kerb_a, kerb_b, road)
		# gravel traps in the run-off: a band of at most ~11 m behind a strip of grass, with a darker grass lip
		var g_end := func(i: int) -> float: return T.gravel_to(i, sg)
		strip(func(i):
			var g0 := T.gravel_from(i, sg)
			if g0 <= 0: return null
			return [T.P(i, sg * g0), T.P(i, sg * g_end.call(i)), gravel_col, 0.016], gravel, 0.08, 1.0 / 10.0)
		strip(func(i):
			var g0 := T.gravel_from(i, sg)
			if g0 <= 0: return null
			var lip := gc * 0.86; lip.a = 1.0
			return [T.P(i, sg * (g0 - 0.35)), T.P(i, sg * g0), lip, 0.015], verge_mat)
	# grid slots
	var gridn: int = 0 if rally else (cfg.grid.size() if cfg.has("grid") else 9)
	for k: int in gridn:
		var row := k / 2; var back := 9 + row * 9 + (k % 2) * 3.5
		var i := (T.N - int(round((back - 2.6) / T.ds)) + T.N) % T.N; var p := T.P(i, 3.2 if k % 2 else -3.2)
		box(2.6, 0.01, 0.25, Color(0.95, 0.95, 0.95), Vector3(p.x, 0.03 + (T.surf_h(i, 3.2 if k % 2 else -3.2) if bank_on else 0.0), p.y), T.yaw(i), null, false)
	# barriers: concrete blocks alternating white / red with a dark base (mesh + collision)
	var wall_a := Color.html(TH.wall[0]) * 0.95; var wall_b := Color.html(TH.wall[1]) * 0.9
	# soft look: chunky rounded blocks - a 0.7 m thick barrier with a fully rounded top, like big soft toy bricks
	# (lofted along the circuit in ~120-segment pieces so off-screen ones are skipped)
	var faces := PackedVector3Array()
	var dark := Color(0.22, 0.23, 0.26)
	var prof := []   # [lateral offset outward, height, normal lateral, normal up, dark band?]
	prof.append([0.0, 0.0, -1.0, 0.0, true]); prof.append([0.0, 0.22, -1.0, 0.0, true])
	prof.append([0.0, 0.22, -1.0, 0.0, false])
	for k in 7:
		var th := PI - PI * k / 6.0
		prof.append([0.35 + cos(th) * 0.35, 0.62 + sin(th) * 0.35, cos(th), sin(th), false])
	prof.append([0.7, 0.22, 1.0, 0.0, false]); prof.append([0.7, 0.22, 1.0, 0.0, true]); prof.append([0.7, 0.0, 1.0, 0.0, true])
	if rally:
		# a stage is lined by soft banks of earth or snow, not barriers: a low rounded mound
		prof.clear()
		for k in 9:
			var u := float(k) / 8.0; var th := PI * u
			prof.append([-0.2 + u * 3.0, 0.55 * pow(sin(th), 0.8), -cos(th) * 0.55, sin(th) + 0.45, false])   # (normals up and out: lit by the sun, not black)
	elif oval:
		# an oval's wall: tall flat concrete (a SAFER barrier) with a dark kick strip, rounded on top
		prof.clear()
		prof.append([0.0, 0.0, -1.0, 0.0, true]); prof.append([0.0, 0.16, -1.0, 0.0, true]); prof.append([0.0, 0.16, -1.0, 0.0, false])
		prof.append([0.0, 1.05, -1.0, 0.0, false])
		for k in 5:
			var th := PI - PI * k / 4.0
			prof.append([0.25 + cos(th) * 0.25, 1.05 + sin(th) * 0.18, cos(th), sin(th), false])
		prof.append([0.5, 0.0, 1.0, 0.0, false])
	if rally:
		# banks are the landscape heaped up: the verge's colour with some of the road's grit in it
		var gv := gc * 1.08; gv.a = 1.0
		wall_a = gv.lerp(loose_c, 0.3) * 0.94; wall_b = gv.lerp(loose_c, 0.15) * 0.88; wall_a.a = 1.0; wall_b.a = 1.0
	elif oval:
		wall_a = Color.html("f2efe8") * (0.5 if (W.night and not floodlit) else 1.0); wall_b = wall_a
	var wall_m := vc_mat(null, 0.8)
	for sg: float in [-1.0, 1.0]:
		var run := 120
		for s0 in range(0, T.N, run):
			var wp := PackedVector3Array(); var wn := PackedVector3Array(); var wc := PackedColorArray()
			for iu in range(s0, mini(T.N, s0 + run)):
				var msub := T.subdiv(iu)
				for sub in msub:
					var i := iu
					var ua := iu + float(sub) / msub; var ub := iu + float(sub + 1) / msub
					var j := (i + 1) % T.N
					# the wall's offset, smoothed between samples, and its line along a Catmull-Rom curve
					var wo := func(u: float) -> float:
						var k0 := int(floor(u)); var t := u - k0
						return lerpf(T.wall(k0 % T.N, sg), T.wall((k0 + 1) % T.N, sg), t) + 0.25
					var wi: float = wo.call(ua); var wj: float = wo.call(ub)
					var a := T.Pc(ua, sg * wi); var bq := T.Pc(ub, sg * wj)
					var da := (T.Pc(ua, sg * (wi + 1.0)) - a).normalized(); var db := (T.Pc(ub, sg * (wj + 1.0)) - bq).normalized()
					var col: Color = wall_a if (i / 3) % 2 == 0 else wall_b
					if rally: col = wall_a.lerp(wall_b, 0.5 + 0.5 * sin(i * 0.37))
					var hA := T.surf_h(ua, sg * wi) if bank_on else 0.0; var hB := T.surf_h(ub, sg * wj) if bank_on else 0.0
					for k in prof.size() - 1:
						var p0: Array = prof[k]; var p1: Array = prof[k + 1]
						if p0[0] == p1[0] and p0[1] == p1[1]: continue
						var c0: Color = dark if p0[4] else col; var c1: Color = dark if p1[4] else col
						var A0 := Vector3(a.x + da.x * p0[0], p0[1] + hA, a.y + da.y * p0[0]); var A1 := Vector3(a.x + da.x * p1[0], p1[1] + hA, a.y + da.y * p1[0])
						var B0 := Vector3(bq.x + db.x * p0[0], p0[1] + hB, bq.y + db.y * p0[0]); var B1 := Vector3(bq.x + db.x * p1[0], p1[1] + hB, bq.y + db.y * p1[0])
						var nA0 := Vector3(da.x * p0[2], p0[3], da.y * p0[2]); var nA1 := Vector3(da.x * p1[2], p1[3], da.y * p1[2])
						var nB0 := Vector3(db.x * p0[2], p0[3], db.y * p0[2]); var nB1 := Vector3(db.x * p1[2], p1[3], db.y * p1[2])
						# wind every face to agree with its normal (the two sides of the track mirror each other, and a face
						# seen from behind gets its normal flipped - it would light as if facing the ground)
						if (B0 - A0).cross(A1 - A0).dot(nA0 + nA1) <= 0.0:   # (Godot: clockwise faces are the front)
							wp.append_array([A0, B0, A1, B0, B1, A1]); wn.append_array([nA0, nB0, nA1, nB0, nB1, nA1]); wc.append_array([c0, c0, c1, c0, c1, c1])
						else:
							wp.append_array([A0, A1, B0, B0, A1, B1]); wn.append_array([nA0, nA1, nB0, nB0, nA1, nB1]); wc.append_array([c0, c1, c0, c0, c1, c1])
					faces.append_array([Vector3(a.x, hA, a.y), Vector3(bq.x, hB, bq.y), Vector3(a.x, 1.2 + hA, a.y), Vector3(bq.x, hB, bq.y), Vector3(bq.x, 1.2 + hB, bq.y), Vector3(a.x, 1.2 + hA, a.y)])
			if wp.is_empty(): continue
			var warr := []; warr.resize(Mesh.ARRAY_MAX); warr[Mesh.ARRAY_VERTEX] = wp; warr[Mesh.ARRAY_NORMAL] = wn; warr[Mesh.ARRAY_COLOR] = wc
			var wmesh := ArrayMesh.new(); wmesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, warr)
			var wmi := MeshInstance3D.new(); wmi.mesh = wmesh; wmi.material_override = wall_m; add_child(wmi)
	var wb := StaticBody3D.new(); wb.collision_layer = 1; var wcs := CollisionShape3D.new(); var cps := ConcavePolygonShape3D.new(); cps.backface_collision = true; cps.set_faces(faces); wcs.shape = cps; wb.add_child(wcs); add_child(wb)
	if oval: _catch_fence(-T.turn_sg)
	if bank_on: _bank_collider()
	# start/finish: a bold three-row chequered line, and a chunky cartoon gantry - candy-striped round pillars,
	# a fat chequered beam with rounded ends, the SLIPSTREAM sign on top and five start-light pods underneath
	var line := MeshInstance3D.new(); var lq := PlaneMesh.new(); lq.size = Vector2(2.4, T.hw * 2); line.mesh = lq
	var lm := StandardMaterial3D.new(); lm.albedo_texture = tx_("checker3v"); lm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_NEAREST
	lm.uv1_scale = Vector3(1, 1, 1); if (W.night and not floodlit): lm.albedo_color = Color(0.5, 0.5, 0.55)
	toon(lm); line.material_override = lm
	line.position = Vector3(T.x[0], 0.045, T.y[0]); line.rotation.y = T.yaw(0); add_child(line)
	if bank_on:
		var up0 := T.surf_up(0, 0.0)
		line.transform = Transform3D(Basis(Quaternion(Vector3.UP, up0)) * Basis(Vector3.UP, T.yaw(0)), Vector3(T.x[0], 0.06 + T.surf_h(0, 0.0), T.y[0]))
	var gantry := Node3D.new(); gantry.position = Vector3(T.x[0], 0, T.y[0]); gantry.rotation.y = T.yaw(0); add_child(gantry)
	var gw0: float = minf(T.wp[0], T.hw + 5.0); var gn0: float = minf(T.wn[0], T.hw + 5.0)
	var nf := 0.55 if (W.night and not floodlit) else 1.0
	var mat := func(c: Color, unshaded := false) -> StandardMaterial3D:
		var m := StandardMaterial3D.new(); m.albedo_color = c * nf; m.albedo_color.a = 1.0
		if unshaded: m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		else: toon(m)
		return m
	var red_m: StandardMaterial3D = mat.call(Color.html("e0786c")); var wht_m: StandardMaterial3D = mat.call(Color.html("f6f0e4"))
	var dark_m: StandardMaterial3D = mat.call(Color.html("4a4658"))
	for zp: float in [gw0 + 1.2, -(gn0 + 1.2)]:
		# pillar: stacked candy stripes on a chunky base, with a ball on top
		for k in 7:
			var cy := CylinderMesh.new(); cy.top_radius = 0.42; cy.bottom_radius = 0.42; cy.height = 1.05; cy.radial_segments = 14
			var mi := MeshInstance3D.new(); mi.mesh = cy; mi.material_override = red_m if k % 2 == 0 else wht_m; mi.position = Vector3(0, 0.55 + k * 1.05, zp); gantry.add_child(mi)
		var base := CylinderMesh.new(); base.top_radius = 0.6; base.bottom_radius = 0.75; base.height = 0.5; base.radial_segments = 14
		var bmi := MeshInstance3D.new(); bmi.mesh = base; bmi.material_override = dark_m; bmi.position = Vector3(0, 0.25, zp); gantry.add_child(bmi)
	# beam: chequered box with rounded caps
	var span := gw0 + gn0 + 2.4; var zc := (gw0 - gn0) / 2.0
	var beam := MeshInstance3D.new(); var bbx := Geo.rounded_box_mesh(Vector3(1.5, 1.5, span), -1.0); beam.mesh = bbx
	var chk := StandardMaterial3D.new(); chk.albedo_color = Color.html("5c5677") * Color(nf, nf, nf); toon(chk); beam.material_override = chk
	beam.position = Vector3(0, 8.2, zc); gantry.add_child(beam)
	for zs: float in [-1.0, 1.0]:
		var cap := MeshInstance3D.new(); var cs := SphereMesh.new(); cs.radius = 0.95; cs.height = 1.9; cs.radial_segments = 14; cs.rings = 8
		cap.mesh = cs; cap.material_override = red_m; cap.position = Vector3(0, 8.2, zc + zs * span / 2); gantry.add_child(cap)
	# SLIPSTREAM sign standing on the beam, readable from both directions
	for sgn: float in [-1.0, 1.0]:
		var sign := MeshInstance3D.new(); var sq := QuadMesh.new(); sq.size = Vector2(minf(span - 2.0, 14.0), 1.6); sign.mesh = sq
		var sm := StandardMaterial3D.new(); sm.albedo_texture = tx_("gantry"); sm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; sm.albedo_color = Color(nf, nf, nf); sign.material_override = sm
		sign.position = Vector3(0.45 + sgn * 0.1, 10.1, zc); sign.rotation.y = sgn * PI / 2; gantry.add_child(sign)
	var sb := MeshInstance3D.new(); var sbm := Geo.rounded_box_mesh(Vector3(0.18, 1.8, minf(span - 1.8, 14.2)), -1.0); sb.mesh = sbm; sb.material_override = dark_m
	sb.position = Vector3(0.45, 10.1, zc); gantry.add_child(sb)
	# five start-light pods hanging under the beam (they follow the countdown)
	start_pods.clear()
	for k in 5:
		var pod := MeshInstance3D.new(); var pbm := Geo.rounded_box_mesh(Vector3(1.25, 0.5, 1.25), -1.0); pod.mesh = pbm; pod.material_override = dark_m
		var zz := zc + (k - 2) * 1.6
		pod.position = Vector3(-1.0, 9.1, zz); gantry.add_child(pod)
		var lens := MeshInstance3D.new(); var lsm := SphereMesh.new(); lsm.radius = 0.48; lsm.height = 0.6; lsm.radial_segments = 14; lsm.rings = 6; lens.mesh = lsm
		var lmat := StandardMaterial3D.new(); lmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; lmat.albedo_color = Color(0.3, 0.07, 0.09)
		lmat.emission_enabled = true; lmat.emission = Color.BLACK
		lens.material_override = lmat; lens.position = Vector3(-1.0, 9.4, zz); gantry.add_child(lens)
		start_pods.append(lmat)
	var R := RandomNumberGenerator.new(); R.seed = hash(T.def.id)
	# scenery must sit outside every barrier with room to spare for its own size
	var far_ok := func(x: float, y: float, mn: float) -> bool: return T.clearance(x, y) > mn
	var inst_mat := StandardMaterial3D.new(); inst_mat.vertex_color_use_as_albedo = true; inst_mat.vertex_color_is_srgb = true; inst_mat.roughness = 0.9; toon(inst_mat)
	# advertising boards along the straights
	var ads := ["ad_rebel", "ad_volta", "ad_kestrel", "ad_slip"]; var n := 0
	for i in range(0, 0 if rally else T.N, 9):
		if absf(T.curv[i]) > 1.0 / 220: continue
		var sg := 1.0 if n % 2 else -1.0; n += 1
		if oval: sg = -T.turn_sg   # on an oval the boards hang on the outside wall
		var p := T.P(i, sg * (T.wall(i, sg) + 0.4))
		var bq := MeshInstance3D.new(); var qm := QuadMesh.new(); qm.size = Vector2(7, 1.05); bq.mesh = qm
		var bmat := StandardMaterial3D.new(); bmat.albedo_texture = tx_(ads[n % 4]); bmat.cull_mode = BaseMaterial3D.CULL_DISABLED; bq.material_override = bmat
		bq.position = Vector3(p.x, 1.35, p.y); bq.rotation.y = T.yaw(i) + (PI if sg > 0 else 0.0); add_child(bq)
	# 200 / 100 / 50 m countdown boards before every braking corner (as on F1 circuits): only where a straight
	# leads into a real corner, on the outside of the approach, tilted back so they read from the camera
	var board_mats := {}
	for nm in [200, 100, 50]:
		var dm := StandardMaterial3D.new(); dm.albedo_texture = tx_("dist_%d" % nm); dm.cull_mode = BaseMaterial3D.CULL_DISABLED
		dm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; dm.albedo_color = Color(0.55, 0.55, 0.6) if (W.night and not floodlit) else Color.WHITE
		board_mats[nm] = dm
	var post_m := StandardMaterial3D.new(); post_m.albedo_color = Color.html("2a2d36"); toon(post_m)
	var bmesh := QuadMesh.new(); bmesh.size = Vector2(4.0, 2.0)
	var pmesh := Geo.rounded_box_mesh(Vector3(0.2, 1.8, 0.2), -1.0)
	var last_entry := -100000; var n_boards := 0
	for i in T.N:
		if absf(T.curv[i]) < 1.0 / 75.0 or absf(T.curv[(i - 1 + T.N) % T.N]) >= 1.0 / 75.0: continue
		# step back over the corner's easing zone, then measure the straight before it
		var ease := 0
		while ease < int(40 / T.ds) and absf(T.curv[(i - ease - 1 + T.N) % T.N]) >= 1.0 / 130.0: ease += 1
		var run := ease
		while run < int(300 / T.ds) and absf(T.curv[(i - run - 1 + T.N) % T.N]) < 1.0 / 130.0: run += 1
		if run * T.ds < 70.0: continue
		# a braking corner: at least 30 degrees of turn in the next 80 m
		var turn := 0.0
		for o in int(80 / T.ds): turn += T.curv[(i + o) % T.N] * T.ds
		if absf(turn) < deg_to_rad(30): continue
		if i - last_entry < int(100 / T.ds): continue
		last_entry = i
		var sg := -1.0 if turn > 0 else 1.0    # outside of the coming corner
		brake_zones.append([i, sg, run])
		for nm in [200, 100, 50]:
			if T.kind != "road": break
			if nm + 15 > run * T.ds: continue
			var ii := (i - int(round(nm / T.ds)) + T.N) % T.N
			var p := T.P(ii, sg * (T.hw + 4.0))
			var sgn := Node3D.new(); sgn.position = Vector3(p.x, 0, p.y); add_child(sgn)
			var pole := MeshInstance3D.new(); pole.mesh = pmesh; pole.material_override = post_m; pole.position.y = 0.9; sgn.add_child(pole)
			var bd := MeshInstance3D.new(); bd.mesh = bmesh; bd.material_override = board_mats[nm]
			bd.position = Vector3(0, 2.1, 0.05); bd.rotation.x = -1.06; bd.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; sgn.add_child(bd)
			n_boards += 1; boards_at.append(ii)
	# pit building along the start straight
	var i0 := (T.N - int(round(70 / T.ds))) % T.N; var i1 := T.N - int(round(6 / T.ds)); var im2 := (i0 + i1) / 2
	var pp := T.P(im2, -(T.wn[im2] + 16)); var plen := (i1 - i0) * T.ds
	if not rally and far_ok.call(pp.x, pp.y, plen * 0.5 + 2):
		_keep.append([pp.x, pp.y, plen * 0.5 + 8.0])
		var grp := Node3D.new(); grp.position = Vector3(pp.x, 0, pp.y); grp.rotation.y = T.yaw(im2); add_child(grp)
		box(plen, 5, 10, Color.html("e2d8c6"), Vector3(0, 2.5, 0), 0, grp); box(plen + 2, 0.4, 13, Color.html("5c5677"), Vector3(0, 5.2, 1.5), 0, grp)
		box(plen, 0.6, 0.3, Color.html("c25bd6"), Vector3(0, 4.7, 5.05), 0, grp)
		for k in int(plen / 6): box(4.4, 3.4, 0.2, Color.html("4a4658"), Vector3(-plen / 2 + 3 + k * 6, 1.7, 5.02), 0, grp, false)
		box(6, 12, 6, Color.html("efe6d6"), Vector3(plen / 2 - 4, 6, -1), 0, grp); box(7, 2.2, 7, Color.html("5c5677"), Vector3(plen / 2 - 4, 13, -1), 0, grp)
		box(plen, 1.1, 0.5, Color.html("f6f0e4"), Vector3(0, 0.55, 9.5), 0, grp)
	# grandstands with a crowd
	var crowd := []
	var step := int(T.N / 4)
	if oval: _oval_stands(R, crowd, far_ok)
	for i in range(30, 0 if (rally or oval) else T.N, step):
		var ssg := -T.turn_sg if oval else 1.0
		var p := T.P(i, ssg * (T.wall(i, ssg) + (12.5 if oval else 16.5)))
		if not far_ok.call(p.x, p.y, 13.8): continue
		_keep.append([p.x, p.y, 17.0])
		if not prop_seen.has("crowd"): prop_seen["crowd"] = p
		stands.append(p)
		var grp := Node3D.new(); grp.position = Vector3(p.x, 0, p.y); grp.rotation.y = T.yaw(i) + (PI if ssg < 0 else 0.0); add_child(grp)
		for r2 in 4: box(26, 0.8 + r2 * 0.8, 1.3, Color.html("8fbede") if r2 % 2 else Color.html("f6f0e4"), Vector3(0, (0.8 + r2 * 0.8) / 2, -2.2 + r2 * 1.3), 0, grp)
		box(27, 0.3, 6.5, Color.html("e0786c"), Vector3(0, 5.2, -0.5), 0, grp)
		var yy := T.yaw(i) + (PI if ssg < 0 else 0.0)
		for r2 in 4:
			for c2 in 34:
				if R.randf() < 0.8:
					var lx := -12 + c2 * 0.72 + (R.randf() - 0.5) * 0.2; var lz := -2.2 + r2 * 1.3
					crowd.append([p.x + lx * cos(yy) + lz * sin(yy), p.y - lx * sin(yy) + lz * cos(yy), 1.0 + r2 * 0.8 + 0.4, R.randf()])
	if rally: _stage_fans(R, crowd)
	elif not oval:
		# road circuits: fans along the spectator fence at the corners, and the fence itself right round
		_stage_fans(R, crowd, 2.6, 0.6)
		for fs: float in [-1.0, 1.0]: _spectator_fence(fs)
	if crowd.size():
		var pal := ["e5484d", "1f6feb", "f5a623", "f2f2f2", "16a36a", "C80ADC", "222831", "ff7a00"]
		multimesh(Life.person_lo_mesh() if oval else Life.person_mesh(), crowd, func(it): return [Transform3D(Basis(Vector3.UP, T.yaw(0) * 0.0), Vector3(it[0], it[2], it[1])), Color.html(pal[int(it[3] * 8) % 8])], Life.crowd_mat(), false)
	# floodlight towers
	var lamp_on: bool = W.flood > 0 and not rally
	for i in range(0, 0 if rally else T.N, int(T.N / 8)):
		var sg := 1.0 if (i / int(T.N / 8)) % 2 else -1.0
		var p := T.P(i, sg * (T.wall(i, sg) + 6))
		if not far_ok.call(p.x, p.y, 3.0): continue
		towers.append([p.x, p.y, T.x[i], T.y[i]])
	var twm := CylinderMesh.new(); twm.top_radius = 0.25; twm.bottom_radius = 0.4; twm.height = 16; twm.radial_segments = 6
	multimesh(twm, towers, func(it): return [Transform3D(Basis(), Vector3(it[0], 8, it[1])), Color.html("6a717b")], inst_mat)
	var head_mat := StandardMaterial3D.new()
	if lamp_on:
		head_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; head_mat.albedo_color = Color(1, 0.95, 0.82) * (2.0 + 2.0 * W.flood)
	else: head_mat.albedo_color = Color.html("b8bdc4")
	var hm := Geo.rounded_box_mesh(Vector3(2.4, 1.2, 0.5), -1.0)
	for t2 in towers:
		var mi := MeshInstance3D.new(); mi.mesh = hm; mi.material_override = head_mat; mi.position = Vector3(t2[0], 16.4, t2[1])
		mi.look_at_from_position(mi.position, Vector3(t2[2], 16.4, t2[3]), Vector3.UP); add_child(mi)
	if lamp_on:
		var shaft_mat := ShaderMaterial.new(); shaft_mat.shader = preload("res://shaders/volume.gdshader")
		shaft_mat.set_shader_parameter("col", Color(1, 0.91, 0.78)); shaft_mat.set_shader_parameter("k", 0.07 * W.flood * (1.8 if W.wet else 1.0))
		for t2 in towers:
			var px: float = t2[0] * 0.35 + t2[2] * 0.65; var py: float = t2[1] * 0.35 + t2[3] * 0.65
			sprite(tx_("glow"), Color(1, 0.9, 0.72, (0.12 if W.wet else 0.16) * W.flood), Vector2(30, 30), Vector3(px, 0.05, py), false, self)
			var lamp := Vector3(t2[0], 16.4, t2[1]); var dirv := Vector3(px, 0, py) - lamp; var ln := dirv.length()
			if not Q.low:
				var cone := MeshInstance3D.new(); cone.mesh = _cone_mesh(11, ln); cone.material_override = shaft_mat; cone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(cone); cone.global_position = lamp
				cone.global_basis = Basis(Quaternion(Vector3.DOWN, dirv.normalized()))
			sprite(tx_("glow"), Color(1, 0.92, 0.75, 1.0) * (1.6 * W.flood), Vector2(9, 9), lamp, true, self)
		for k in (0 if Q.low else 2):
			var ol := OmniLight3D.new(); ol.light_color = Color.html("ffe2b8"); ol.light_energy = 2.4 * W.flood; ol.omni_range = 52; ol.omni_attenuation = 1.3; add_child(ol); flood_lights.append(ol)
		if W.wet:
			for k in 4:
				var s := sprite(tx_("streak"), Color(1, 0.88, 0.66, 0.75 * W.flood), Vector2(1.8, 14), Vector3.ZERO, false, self); flood_refl.append(s)
		var spots := PackedVector3Array()
		for k in 7: spots.append(Vector3(cos(k * 0.9), 0.22, sin(k * 0.9)).normalized())
		sky_mat.set_shader_parameter("spots", spots); sky_mat.set_shader_parameter("spot_n", 7); sky_mat.set_shader_parameter("spot_e", 6.0 * W.flood)
	# trees and buildings (seeded)
	await _step(0.3, "Landmarks")
	_landmark()
	var con := []; var broad := []; var blds := []; var xtra := []
	var nn := 0
	var nmax := (560 if Q.low else 900) if rally else 480
	while nn < nmax * 2.3 and con.size() + broad.size() + blds.size() + xtra.size() < nmax:
		nn += 1
		var i := R.randi_range(0, T.N - 1); var sg := 1.0 if R.randf() < 0.5 else -1.0
		var dd := T.wall(i, sg) + 7 + R.randf() * 90
		if rally: dd = T.wall(i, sg) + 2.5 + R.randf() * (25.0 if R.randf() < 0.6 else 80.0)
		var p := T.P(i, sg * dd)
		var clr := T.clearance(p.x, p.y)
		var rr := R.randf(); var r3 := R.randf()
		if _in_keep(p.x, p.y, 6.0) or is_water(p.x, p.y, clr, 0.08): continue
		var is_bld: bool = (T.def.get("city", false) and rr < 0.55) or rr >= (0.985 if rally else 0.85)
		if is_bld:
			var half := Vector2(10 + r3 * 12, 10 + fmod(r3 * 7, 1.0) * 12).length() / 2
			if clr < half + 4 or _in_keep(p.x, p.y, half + 2.0): continue
			# no building piles: keep a street's width between neighbours
			var crowded := false
			for o in blds:
				var oh := Vector2(10 + o[2] * 12, 10 + fmod(o[2] * 7, 1.0) * 12).length() / 2
				if Vector2(o[0] - p.x, o[1] - p.y).length() < half + oh + 3.0: crowded = true; break
			if crowded: continue
			blds.append([p.x, p.y, r3, clr])
		elif clr < 4.5: continue
		else:
			# the landscape decides what grows: palms by the sea, cypresses and umbrella pines in Italy, firs in the
			# mountains, boulders and cacti in the desert (those come from the prop library, see _props)
			var bio: String = TH.biome; var r4 := R.randf()
			if bio == "desert":
				if clr > 9.0: xtra.append(["boulder" if r4 < 0.45 else ("cactus" if r4 < 0.8 else "palm"), p.x, p.y, (1.2 + r3 * 2.2) if r4 < 0.45 else (0.9 + r3 * 0.5), r3 * TAU])
			elif bio in ["coast", "isle", "tropic"] and r4 < 0.5 and clr > 6.0: xtra.append(["palm", p.x, p.y, 0.9 + r3 * 0.5, r3 * TAU])
			elif bio == "italy" and r4 < 0.6 and clr > 6.0: xtra.append(["cypress" if r4 < 0.38 else "stonepine", p.x, p.y, 0.85 + r3 * 0.4, r3 * TAU])
			elif bio == "alpine" and r4 < 0.15 and clr > 9.0: xtra.append(["boulder", p.x, p.y, 1.0 + r3 * 1.6, r3 * TAU])
			elif rr < (0.8 if bio in ["alpine", "forest"] else (0.12 if bio in ["coast", "isle", "tropic", "desert"] else 0.45)): con.append([p.x, p.y, r3, clr])
			else: broad.append([p.x, p.y, r3, clr])
	# copses right behind the fence: groups of trees and shrubs 6-16 m off the barrier along about a third of the
	# lap, so the circuit is framed by real growth (and their shade falls across the verge) instead of open field
	if not rally and not oval and not T.def.get("city", false) and TH.biome != "desert":
		var gi := 0
		while gi < T.N:
			gi += int(R.randf_range(60.0, 170.0) / T.ds)
			if gi >= T.N: break
			var sg := 1.0 if R.randf() < 0.5 else -1.0
			for k in R.randi_range(4, 9):
				var ii := (gi + R.randi_range(-int(18 / T.ds), int(18 / T.ds)) + T.N) % T.N
				var p := T.P(ii, sg * (T.wall(ii, sg) + R.randf_range(6.0, 16.0)))
				var clr := T.clearance(p.x, p.y)
				if clr < 5.5 or _in_keep(p.x, p.y, 4.0) or is_water(p.x, p.y, clr, 0.08): continue
				var r3 := R.randf()
				if TH.biome == "italy" and R.randf() < 0.6: xtra.append(["cypress" if R.randf() < 0.5 else "stonepine", p.x, p.y, 0.8 + r3 * 0.4, r3 * TAU])
				elif R.randf() < (0.75 if TH.biome in ["alpine", "forest"] else 0.3): con.append([p.x, p.y, r3, clr])
				elif R.randf() < 0.3: xtra.append(["bush", p.x, p.y, 1.0 + r3 * 0.8, r3 * TAU])
				else: broad.append([p.x, p.y, r3, clr])
	# a fir: tiers of ragged, drooping branches (star-shaped from above), each turned a little, darker toward the
	# bottom where the tree shades itself (the same model as the prop-library pine)
	var cb := Geo.Builder.new()
	for k in 6:
		var f := float(k) / 5.0
		cb.add(Props._tier(lerpf(2.4, 0.6, f), lerpf(1.7, 1.1, f), 9, 0.4 * (1.0 - f * 0.5), k * 0.7 + 0.3), Color.WHITE * lerpf(0.7, 1.15, f), "t", Geo.M(0, -2.9 + k * 0.98, 0))
	cb.add(Geo.cylinder(0.0, 0.18, 1.1, 5), Color.WHITE * 1.15, "t", Geo.M(0, 3.0, 0))
	var cone_m := cb.build(Vector3.ZERO, 35.0)
	var tree_mat := StandardMaterial3D.new(); tree_mat.vertex_color_use_as_albedo = true; tree_mat.vertex_color_is_srgb = true; tree_mat.roughness = 1.0; toon(tree_mat)
	# the crowns: a surface of leaves (foliage.gdshader); trunks keep the plain material
	var crown_mat: Material = tree_mat
	if not Q.flag("nofoliage"):
		var cm := ShaderMaterial.new(); cm.shader = preload("res://shaders/foliage.gdshader")
		cm.set_shader_parameter("leaves", load("res://tex/foliage.png")); cm.set_shader_parameter("leaves_n", load("res://tex/foliage_n.png"))
		crown_mat = cm
	var mm_cone := multimesh(cone_m, con, func(it):
		var s: float = (0.6 + it[2] * 0.6) * (0.75 if it[3] < 14 else 1.0)
		return [Transform3D(Basis(Vector3.UP, it[2] * 6).scaled(Vector3(s, s, s)), Vector3(it[0], 4.8 * s, it[1])), palc(Color.from_hsv(0.37 + it[2] * 0.05, 0.58, (0.34 + it[2] * 0.1) * (0.6 if (W.night and not floodlit) else 1.0)))], crown_mat)
	ink(mm_cone, 0.14)
	# round trees: a soft lumpy crown built in Blender (baked occlusion in its vertex colours), scaled to the old sphere
	var crown_m: Mesh = null
	var ca: Array = Models.arrays("tree_round")
	if not ca.is_empty():
		var cv: PackedVector3Array = (ca[Mesh.ARRAY_VERTEX] as PackedVector3Array).duplicate()
		for vi in cv.size(): cv[vi] *= 1.7
		var ca2 := ca.duplicate(); ca2[Mesh.ARRAY_VERTEX] = cv
		var am := ArrayMesh.new(); am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, ca2); crown_m = am
	else:
		var sm := SphereMesh.new(); sm.radius = 2.6; sm.height = 5.2; sm.radial_segments = 14; sm.rings = 8; crown_m = sm
	var mm_crown := multimesh(crown_m, broad, func(it):
		var s: float = (0.6 + it[2] * 0.6) * (0.75 if it[3] < 14 else 1.0)
		return [Transform3D(Basis(Vector3.UP, it[2] * 6).scaled(Vector3(s, s * 0.9, s)), Vector3(it[0], 4.6 * s, it[1])), palc(Color.from_hsv(0.24 + it[2] * 0.08, 0.6, (0.44 + it[2] * 0.14) * (0.6 if (W.night and not floodlit) else 1.0)))], crown_mat)
	ink(mm_crown, 0.16)
	var trunk := CylinderMesh.new(); trunk.top_radius = 0.25; trunk.bottom_radius = 0.35; trunk.height = 2.4; trunk.radial_segments = 8; trunk.cap_top = false; trunk.cap_bottom = false
	var mm_trunk := multimesh(trunk, con + broad, func(it):
		var s: float = (0.6 + it[2] * 0.6)
		return [Transform3D(Basis().scaled(Vector3(s, s, s)), Vector3(it[0], 1.2 * s, it[1])), Color.html("5e4330")], tree_mat)
	ink(mm_trunk, 0.1)
	# phones have no sun shadows: a soft blob under every tree grounds it (one quad each, culled with the rest)
	var blob_at := []
	for it in con + broad:
		blob_at.append([it[0], it[1], (0.6 + it[2] * 0.6) * (0.75 if it[3] < 14 else 1.0) * 6.2])
	# buildings: crisp blocks (just a softened edge), storeys of windows from the shader, and a flat roof with a
	# parapet and a plant box on top (the old ones were pillowy toy blocks with no sense of scale)
	var bm := Geo.rounded_box_mesh(Vector3(1, 1, 1), 0.025, 2)
	var rm := Geo.rounded_box_mesh(Vector3(1, 1, 1), 0.08, 2)
	var bld_mat := ShaderMaterial.new(); bld_mat.shader = preload("res://shaders/building.gdshader")
	bld_mat.set_shader_parameter("night", 1.0 if W.night else (0.4 if W.tod == "dusk" else 0.0))
	var pl := ["f2cf75", "8fbede", "e8a3a8", "8fd1a8", "b9a6dc", "f6f0e4"]
	var roofs := ["e0786c", "6f9cc0", "d48c66", "8a7fb5", "6fae7e", "d98a98"]
	if TH.biome == "desert":
		pl = ["f0d6a8", "e8b98a", "f5e3c0", "d99a6c", "efc9a0", "fff0d6"]; roofs = ["c9794a", "b0603a", "d9a877", "a8552e", "e0b07a", "c98a5a"]
	elif TH.biome in ["alpine", "forest"]:
		pl = ["f2e6d0", "e8d4b0", "fff4e0", "d9c4a0", "f0dcc0", "e6d8c8"]; roofs = ["8a3a2a", "5a3a2a", "a8452e", "4a4a52", "7a2a2a", "6a4a3a"]
	var mm_b := multimesh(bm, blds, func(it):
		var r: float = it[2]; var hh: float = minf(6 + r * (30.0 if T.def.get("city", false) else 8.0), 4 + it[3] * 0.45)
		return [Transform3D(Basis(Vector3.UP, r * 3).scaled(Vector3(10 + r * 12, hh, 10 + fmod(r * 7, 1.0) * 12)), Vector3(it[0], hh / 2, it[1])), Color.html(pl[int(r * 6) % 6]) * (0.5 if (W.night and not floodlit) else 1.0)], bld_mat)
	ink(mm_b, 0.035, true)
	var mm_r := multimesh(rm, blds, func(it):
		var r: float = it[2]; var hh: float = minf(6 + r * (30.0 if T.def.get("city", false) else 8.0), 4 + it[3] * 0.45)
		return [Transform3D(Basis(Vector3.UP, r * 3).scaled(Vector3(10 + r * 12 - 2.4, 1.3, 10 + fmod(r * 7, 1.0) * 12 - 2.4)), Vector3(it[0], hh + 0.45, it[1])), Color.html(roofs[int(r * 17) % 6]) * (0.5 if (W.night and not floodlit) else 1.0)], inst_mat, false)
	await _step(0.42, "Trackside")
	_dress(R, far_ok)
	_grass_logos(R)
	_tufts(R)
	await _step(0.56, "Scenery")
	_props(R, blds, xtra, blob_at)
	if Q.low and not W.night and not blob_at.is_empty():
		var shm := StandardMaterial3D.new(); shm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; shm.albedo_texture = tx_("glow")
		shm.albedo_color = Color(0.05, 0.08, 0.06, 0.28 if W.wx == "overcast" or W.wet else 0.42)
		shm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; shm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		var sq := QuadMesh.new(); sq.size = Vector2(1, 1); sq.orientation = PlaneMesh.FACE_Y
		multimesh(sq, blob_at, func(it):
			var s: float = it[2]
			return [Transform3D(Basis().scaled(Vector3(s, 1, s * 0.85)), Vector3(it[0] + s * 0.12, 0.035, it[1] + s * 0.1)), Color.WHITE], shm, false)
	ink(mm_r, 0.035, true)
	# low drifting mist sheets
	if W.mist > 0:
		for k in (1 if Q.low else 2):
			var mm := MeshInstance3D.new(); var mp := PlaneMesh.new(); mp.size = Vector2(gw, gh); mm.mesh = mp
			var mmat := StandardMaterial3D.new(); mmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; mmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			mmat.albedo_texture = tx_("mist"); mmat.uv1_scale = Vector3(gw / 160.0, gh / 160.0, 1); mmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
			mmat.albedo_color = (Color.html("6d7690") if (W.night and not floodlit) else (W.fog_col * 1.1 if W.wet else Color.WHITE))
			mmat.albedo_color.a = W.mist * (0.6 + k * 0.3)
			mm.material_override = mmat; mm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mm.position = Vector3(b.get_center().x, 1.2 + k * 1.6, b.get_center().y); add_child(mm); mist.append([mm, mmat, 0.4 + k * 0.3])
	# puddles
	if W.wet:
		var pmat := StandardMaterial3D.new(); pmat.albedo_color = Color.html("1e2226"); pmat.roughness = 0.03; pmat.metallic_specular = 1.0
		pmat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; pmat.albedo_texture = tx_("puddle"); pmat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		var pq := QuadMesh.new(); pq.size = Vector2(1, 1); pq.orientation = PlaneMesh.FACE_Y
		var puds := []
		for k in 34: puds.append([R.randi_range(0, T.N - 1), (R.randf() - 0.5) * T.hw * 1.7, R.randf() * 6.28, 2 + R.randf() * 4, 1.2 + R.randf() * 2.4])
		var pmi := multimesh(pq, puds, func(it):
			var p := T.P(it[0], it[1])
			return [Transform3D(Basis(Vector3.UP, it[2]).scaled(Vector3(it[3], 1, it[4])), Vector3(p.x, 0.028, p.y)), Color.WHITE], pmat, false)
		pmat.vertex_color_use_as_albedo = false

## trackside dressing, all merged or instanced (a handful of draw calls): rubber in the braking zones and patched
## asphalt, stacked tyre walls behind the gravel, marshal posts with flags, grass tufts and wildflowers
## the banked surface as a collider, so wreckage tumbles down the banking instead of falling through it
func _bank_collider() -> void:
	var f := PackedVector3Array(); var osg := -T.turn_sg
	var lat_of := func(i: int, o: float) -> Vector3:
		var lat := osg * o; var p := T.P(i, lat); return Vector3(p.x, T.surf_h(i, lat), p.y)
	var step := 2
	for i in range(0, T.N, step):
		var j := (i + step) % T.N
		if T.edge_h(i) < 0.05 and T.edge_h(j) < 0.05: continue
		var os := [-T.hw, T.hw, T.wall(i, osg) + 0.75 + T.EMB_TOP, T.wall(i, osg) + 0.75 + T.EMB_TOP + T.edge_h(i) * T.EMB_SLOPE]
		for k in os.size() - 1:
			var a0: Vector3 = lat_of.call(i, os[k]); var a1: Vector3 = lat_of.call(i, os[k + 1])
			var b0: Vector3 = lat_of.call(j, os[k]); var b1: Vector3 = lat_of.call(j, os[k + 1])
			f.append_array([a0, b0, a1, b0, b1, a1])
	var sb := StaticBody3D.new(); sb.collision_layer = 1; var cs := CollisionShape3D.new(); var cp := ConcavePolygonShape3D.new()
	cp.backface_collision = true; cp.set_faces(f); cs.shape = cp; sb.add_child(cs); add_child(sb)

## An oval is ringed by big grandstands full of people: tiers rising away from the track behind the outside
## wall (up on top of the embankment height where the turns are banked), the front stretch packed solid.
## All one mesh, the fans one multimesh.
## Oval grandstands, laid out like the real ones: one continuous stand that follows the curve of the track right
## behind the outside wall (on top of the banking where the turns are raised), seating raked up and away from the
## track, an upper deck over the middle and glass suites/press box at the start-finish line.
##   short track (oval_bowl, a Bristol-style bowl): seating all the way round, the whole place a stadium
##   speedway (tri-oval): the front-stretch stand wraps most of the way into turns 1 and 4
##   superspeedway: one enormous front-stretch stand, nothing on the back
## The people are painted into the seat rows (tex/crowd.png: 8 bands, one row each), so a full house costs
## the same as an empty one.
func _oval_stands(R: RandomNumberGenerator, crowd: Array, far_ok: Callable) -> void:
	var osg := -T.turn_sg; var N := T.N
	var nf := 0.55 if (W.night and not floodlit) else 1.0
	# --- where the front stretch is: the straight through the start line (the tri-oval dogleg counts as straight)
	var kmax := 0.0
	for i in N: kmax = maxf(kmax, absf(T.curv_s(i)))
	var straight := func(i: int) -> bool: return absf(T.curv_s((i % N + N) % N)) < 0.5 * kmax
	var fa := 0; var fb := 0
	while straight.call(fa - 1) and fa > -N / 2: fa -= 1
	while straight.call(fb + 1) and fb < N / 2: fb += 1
	var lt := 0   # length of the turn after the front stretch, in samples
	while not straight.call(fb + 1 + lt) and lt < N / 2: lt += 1
	var mid := (fa + fb) / 2   # middle of the front stretch (signed index)
	var tid := String(T.def.get("id", "")); var bowl := tid == "oval_bowl"; var superspd := tid == "oval_super"
	var wrap := 0.15   # (front-stretch stands, a little way into the turns at each end)
	var ca := fa - int(wrap * lt); var cb := fb + int(wrap * lt)   # covered stretch (signed indices)
	var full := bowl
	var tex: Texture2D = load("res://tex/crowd.png")
	var V := PackedVector3Array(); var Nm := PackedVector3Array(); var UV := PackedVector2Array(); var C := PackedColorArray()
	var st := maxi(1, int(round(6.0 / T.ds)))   # a station every ~6 m
	var rise := 0.55 if bowl else 0.47; var tread := 0.85
	var rows_lo := 20 if bowl else (22 if superspd else 20)
	var rows_up := 12 if bowl else (18 if superspd else 14)
	# --- what a station's cross-section looks like: [u, v, band] points, u outward from the front edge, v height;
	# each piece between two points takes the band of its end point (8 bands: 0/1 blue seats full/half, 2/3 red,
	# 4/5 empty blue/red, 6 concrete, 7 glass)
	var cfg_at := func(j: int) -> int:   # 0 none, 1 lower tier, 2 + upper deck, 3 + suites, 4 + press box
		var dj := j - mid
		if not full and (j < ca or j > cb): return 0
		var half := (cb - ca) / 2.0 if not full else N / 2.0
		var f := absf(dj) / maxf(1.0, half)   # 0 at the middle, 1 at the ends
		if full:
			# a bowl: upper deck along both straights, suites over the front one, the press box at the line
			var dj2 := absf(wrapi(j - mid, -N / 2, N / 2))
			if dj2 * T.ds < 40.0: return 4
			if straight.call(j) and dj2 < N / 4: return 3
			return 2 if straight.call(j) else 1
		if f < 0.06: return 4
		if f < 0.33: return 3
		if f < 0.78: return 2
		return 1
	var dens_at := func(j: int, row: int) -> float:
		var dj := absf(wrapi(j - mid, -N / 2, N / 2)) * T.ds
		return clampf(1.0 - dj / (1400.0 if superspd else 900.0), 0.35, 1.0) * (1.0 - 0.25 * float(row) / 40.0)
	var profile := func(j: int, cfg: int, H: float) -> Array:
		var pts := []
		var v := H + 1.4
		pts.append([0.0, H - 0.4, 6]); pts.append([0.0, v, 6])
		var u := 0.0
		var nrow := rows_lo
		for r in nrow:
			pts.append([u + tread, v, 0]); u += tread
			pts.append([u, v + rise, 6]); v += rise
		if cfg >= 2:
			if cfg >= 3:
				pts.append([u, v + 4.2, 7]); v += 4.2          # glass suites
				pts.append([u + 1.6, v, 6]); u += 1.6
			else:
				pts.append([u, v + 2.4, 6]); v += 2.4          # the upper deck's front wall
			for r in rows_up:
				pts.append([u + tread, v, 2]); u += tread
				pts.append([u, v + rise * 1.12, 6]); v += rise * 1.12
			if cfg >= 4:
				pts.append([u, v + 7.0, 7]); v += 7.0           # press box
				pts.append([u + 7.0, v, 6]); u += 7.0
		pts.append([u, v + 1.1, 6]); v += 1.1                  # top rail
		pts.append([u + 0.5, v, 6]); u += 0.5
		pts.append([u, 0.0, 4])                                # back wall to the ground (columns)
		return pts
	var quad := func(a: Vector3, b: Vector3, c: Vector3, d: Vector3, n: Vector3, ua: float, ub: float, band: int, col: Color) -> void:
		# a-b along the stand at the near edge, d-c the same at the far edge
		var v0 := band / 8.0 + 0.004; var v1 := (band + 1) / 8.0 - 0.004
		for q in [[a, ua, v0], [b, ub, v0], [c, ub, v1], [a, ua, v0], [c, ub, v1], [d, ua, v1]]:
			V.append(q[0]); Nm.append(n); UV.append(Vector2(q[1], q[2])); C.append(col)
	var white := Color(nf, nf, nf); var fascia := Color(1.0, 0.62, 0.62) * nf
	var station := func(j: int) -> Array:   # [front edge point, outward dir, H, arc u]
		var i := (j % N + N) % N
		var H := T.edge_h(float(i)) if T.banked() else 0.0
		var o0 := T.wall(i, osg) + 0.75 + (T.EMB_TOP - 0.6 if H > 0.08 else 1.2)
		var p := T.P(i, osg * o0)
		return [p, Vector2(T.nx[i], T.ny[i]) * osg, H]
	var j0 := ca if not full else 0; var j1 := cb if not full else N
	var prev_cfg := 0; var arc := 0.0
	var j := j0
	while j < j1:
		var jn := mini(j + st, j1)
		var cfg: int = cfg_at.call((j + jn) / 2)
		var A: Array = station.call(j); var Bs: Array = station.call(jn)
		var pa: Array = profile.call(j, cfg, A[2]); var pb: Array = profile.call(jn, cfg, Bs[2])
		var seg := (Bs[0] as Vector2).distance_to(A[0]); var ua := arc / 16.0; var ub := (arc + seg) / 16.0
		var tan2 := ((Bs[0] as Vector2) - (A[0] as Vector2)).normalized()
		var W3 := func(S: Array, q: Array) -> Vector3:
			var p2: Vector2 = (S[0] as Vector2) + (S[1] as Vector2) * float(q[0]); return Vector3(p2.x, q[1], p2.y)
		for k in range(1, pa.size()):
			var a0: Vector3 = W3.call(A, pa[k - 1]); var a1: Vector3 = W3.call(A, pa[k])
			var b0: Vector3 = W3.call(Bs, pb[k - 1]); var b1: Vector3 = W3.call(Bs, pb[k])
			var du: float = pa[k][0] - pa[k - 1][0]; var dv: float = pa[k][1] - pa[k - 1][1]
			var ow := ((A[1] as Vector2) + (Bs[1] as Vector2)).normalized()
			var n2 := Vector2(-dv, du).normalized()
			var n := Vector3(ow.x * n2.x, n2.y, ow.y * n2.x).normalized()
			var band: int = pa[k][2]
			if band == 0 or band == 2:
				var row := k / 2
				var dd: float = dens_at.call(j, row)
				var h := float(((j / st) * 7919 + k * 104729) % 1000) / 1000.0
				band = band + (0 if h < dd * 0.85 else 1)
			quad.call(a0, b0, b1, a1, n, ua, ub, band, fascia if k == 1 else white)
		# end caps where the stand starts, stops or steps up/down
		var nxt_cfg: int = cfg_at.call((jn + mini(jn + st, j1)) / 2) if jn < j1 else 0
		for side in 2:
			var S: Array = A if side == 0 else Bs; var pr: Array = pa if side == 0 else pb
			var other: int = prev_cfg if side == 0 else nxt_cfg
			if full and (j == j0 or jn == j1) and other == 0: other = cfg_at.call(j1 - 1 if side == 0 else j0)
			if other >= cfg: continue
			var other_pr: Array = profile.call(j, other, S[2]) if other > 0 else []
			var u_from: float = 0.0 if other == 0 else float(other_pr[other_pr.size() - 2][0])
			var nn := Vector3(tan2.x, 0, tan2.y) * (-1.0 if side == 0 else 1.0)
			for k in range(1, pr.size()):
				var u0: float = pr[k - 1][0]; var u1: float = pr[k][0]
				if u1 - u0 < 0.01 or u1 <= u_from: continue
				var q0: Vector3 = W3.call(S, pr[k - 1]); var q1: Vector3 = W3.call(S, pr[k])
				var g0: Vector3 = W3.call(S, [u0, 0.0]); var g1: Vector3 = W3.call(S, [u1, 0.0])
				quad.call(g0, g1, q1, q0, nn, u0 / 16.0, u1 / 16.0, 6, white * 0.9)
		prev_cfg = cfg
		arc += seg
		if (j / st) % 4 == 0:
			var pm: Vector2 = (A[0] as Vector2) + (A[1] as Vector2) * 14.0
			_keep.append([pm.x, pm.y, 26.0]); stands.append(pm)
			if not prop_seen.has("crowd"): prop_seen["crowd"] = pm
		j = jn
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = V; arr[Mesh.ARRAY_NORMAL] = Nm; arr[Mesh.ARRAY_TEX_UV] = UV; arr[Mesh.ARRAY_COLOR] = C
	var am := ArrayMesh.new(); am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	var mi := MeshInstance3D.new(); mi.mesh = am
	var m := vc_mat(tex, 0.85); mi.material_override = m; add_child(mi)
	# (a stand this size in the shadow pass costs a lot on a phone, and its shadow falls behind it, away from the track)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

## an oval's catch fence on top of the outside wall: posts every few metres and three cables, all one mesh
## rally fans: little groups standing behind the banks on the outside of the slow corners
func _stage_fans(R: RandomNumberGenerator, crowd: Array, back := 3.0, dens := 1.0) -> void:
	var last := -1000
	for i in T.N:
		if absf(T.curv[i]) < 1.0 / 45.0 or i - last < int(120 / T.ds): continue
		last = i
		var sg := -signf(T.curv[i])
		for k in int(R.randi_range(10, 22) * dens):
			var o := T.wall(i, sg) + back + R.randf() * 4.0; var ii := (i + R.randi_range(-8, 8) + T.N) % T.N
			var p := T.P(ii, sg * o)
			if T.clearance(p.x, p.y) < 1.0: continue
			crowd.append([p.x, p.y, 0.4, R.randf()])
		_keep.append([T.P(i, sg * (T.wall(i, sg) + 5.0)).x, T.P(i, sg * (T.wall(i, sg) + 5.0)).y, 7.0])

## road circuits: the spectator fence a couple of metres behind the barrier - grey posts, three wires and a
## faint mesh panel - all the way round, so the track has a real edge with height (and a shadow) to it
func _spectator_fence(sg: float) -> void:
	var fb := Geo.Builder.new(); var nf := 0.5 if (W.night and not floodlit) else 1.0
	var post := Color(0.5, 0.52, 0.56) * nf; var wire := Color(0.36, 0.38, 0.42) * nf
	var step := maxi(1, int(round(3.5 / T.ds)))
	var mesh_b := Geo.Builder.new()
	for i in range(0, T.N, step):
		var j := (i + step) % T.N
		var p := T.P(i, sg * (T.wall(i, sg) + 1.9)); var q := T.P(j, sg * (T.wall(j, sg) + 1.9))
		var d := q - p; var ln := d.length()
		if ln > 7.0 or _in_keep(p.x, p.y, 0.5) or T.clearance(p.x, p.y) < 1.2: continue
		fb.add(Geo.box(0.08, 2.0, 0.08), post, "t", Geo.M(p.x, 1.0, p.y))
		var bas := Basis(Vector3.UP, -atan2(d.y, d.x))
		for hgt: float in [0.35, 1.2, 1.95]:
			fb.add(Geo.box(ln, 0.03, 0.03), wire, "t", Transform3D(bas, Vector3((p.x + q.x) / 2, hgt, (p.y + q.y) / 2)))
		mesh_b.add(Geo.box(ln, 1.6, 0.01), Color(0.55, 0.58, 0.62, 0.22) * nf, "t", Transform3D(bas, Vector3((p.x + q.x) / 2, 1.15, (p.y + q.y) / 2)))
	if fb.pos.is_empty(): return
	var mi := MeshInstance3D.new(); mi.mesh = fb.build(); mi.material_override = vc_mat(null, 0.8); add_child(mi)
	var mm := StandardMaterial3D.new(); mm.vertex_color_use_as_albedo = true; mm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mm.cull_mode = BaseMaterial3D.CULL_DISABLED; mm.roughness = 0.9; mm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	var mp := MeshInstance3D.new(); mp.mesh = mesh_b.build(); mp.material_override = mm; mp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(mp)

func _catch_fence(sg: float) -> void:
	var fb := Geo.Builder.new(); var nf := 0.5 if (W.night and not floodlit) else 1.0
	var post := Color(0.42, 0.44, 0.5) * nf; var cable := Color(0.3, 0.32, 0.38) * nf
	var step := maxi(1, int(round(6.0 / T.ds)))
	for i in range(0, T.N, step):
		var o := T.wall(i, sg) + 0.25 + 0.4
		var p := T.P(i, sg * o); var q := T.P(i + step, sg * (T.wall((i + step) % T.N, sg) + 0.65))
		var hp := T.surf_h(i, sg * o); var hq := T.surf_h(i + step, sg * o)
		fb.add(Geo.box(0.12, 4.0, 0.12), post, "t", Geo.M(p.x, 1.1 + 2.0 + hp, p.y))
		var d := q - p; var ln := d.length(); var yaw := -atan2(d.y, d.x)
		var d3 := Vector3(q.x - p.x, hq - hp, q.y - p.y); var ln3 := d3.length()
		var bas := Basis(Vector3.UP, yaw) * Basis(Vector3.FORWARD, -atan2(hq - hp, ln))   # (the cables follow the slope)
		for hgt: float in [2.2, 3.7, 5.0]:
			fb.add(Geo.box(ln3, 0.05, 0.05), cable, "t", Transform3D(bas, Vector3((p.x + q.x) / 2, hgt + (hp + hq) / 2, (p.y + q.y) / 2)))
	var mi := MeshInstance3D.new(); mi.mesh = fb.build(); mi.material_override = vc_mat(null, 0.8); add_child(mi)
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF   # (its posts threw long dark bars right across the track)

func _dress(R: RandomNumberGenerator, far_ok: Callable) -> void:
	if OS.get_cmdline_user_args().has("--nodress"): return
	var dim := 0.5 if (W.night and not floodlit) else (0.95 if W.tod == "dusk" else 1.0)
	# ---- road wear: one see-through mesh
	var V := PackedVector3Array(); var C := PackedColorArray()
	var quad := func(a0: Vector2, a1: Vector2, b0: Vector2, b1: Vector2, h: float, ca: Color, cb: Color) -> void:
		for q in [[a0, ca], [b0, cb], [a1, ca], [a1, ca], [b0, cb], [b1, cb]]:
			V.append(Vector3(q[0].x, h, q[0].y)); C.append(q[1])
	var rubber := Color(0.06, 0.06, 0.08) * dim
	for z in brake_zones:
		var ie: int = z[0]; var run_m: float = z[2] * T.ds
		for pair in R.randi_range(2, 3):
			var ln := minf(run_m - 12.0, R.randf_range(45.0, 95.0))
			if ln < 20: continue
			var n := int(ln / T.ds); var st := ie - n
			var lat0 := R.randf_range(-0.9, 0.9); var ph := R.randf() * TAU; var amp := R.randf_range(0.04, 0.16)
			var str_a := R.randf_range(0.22, 0.42)
			for w: float in [-0.78, 0.78]:
				for k in n + 2:
					var u0 := float(k) / (n + 2); var u1 := float(k + 1) / (n + 2)
					var i0 := (st + k + T.N) % T.N; var i1 := (st + k + 1 + T.N) % T.N
					var al := func(u: float) -> float: return str_a * smoothstep(0.0, 0.3, u) * (1.0 - smoothstep(0.8, 1.0, u))
					var l0: float = T.line[i0] + lat0 + w + sin(u0 * 9.0 + ph) * amp; var l1: float = T.line[i1] + lat0 + w + sin(u1 * 9.0 + ph) * amp
					var ca := rubber; ca.a = al.call(u0); var cb := rubber; cb.a = al.call(u1)
					quad.call(T.P(i0, l0 - 0.11), T.P(i0, l0 + 0.11), T.P(i1, l1 - 0.11), T.P(i1, l1 + 0.11), 0.024, ca, cb)
	# cracks: thin dark zig-zags across the asphalt
	for k in 46:
		var i := R.randi_range(0, T.N - 1); var lat := R.randf_range(-T.hw + 0.8, T.hw - 0.8)
		var ca := Color(0.08, 0.08, 0.1) * dim; ca.a = R.randf_range(0.2, 0.34)
		var segs := R.randi_range(3, 6); var di := 0.0; var dl := 0.0
		for sgi in segs:
			var ni := di + R.randf_range(0.2, 0.9); var nl := dl + R.randf_range(-0.6, 0.6)
			var a0 := T.P((i + int(di)) % T.N, lat + dl); var a1 := T.P((i + int(ni)) % T.N, lat + nl)
			var d := (a1 - a0); var sd := Vector2(-d.y, d.x).normalized() * 0.035
			quad.call(a0 - sd, a0 + sd, a1 - sd, a1 + sd, 0.024, ca, ca)
			di = ni; dl = nl
	# tyre tracks on the grass where cars ran wide out of the corners
	var mud := Color(0.16, 0.12, 0.08) * dim
	for z in brake_zones:
		if R.randf() < 0.45: continue
		var ie: int = z[0]
		var sg := -signf(T.curv[(ie + int(12 / T.ds)) % T.N]) if T.curv[(ie + int(12 / T.ds)) % T.N] != 0.0 else 1.0
		var n := int(R.randf_range(22.0, 40.0) / T.ds); var st := ie + int(R.randf_range(10.0, 25.0) / T.ds)
		var peak := R.randf_range(1.5, 3.5)
		for w: float in [-0.75, 0.75]:
			for k in n:
				var u0 := float(k) / n; var u1 := float(k + 1) / n
				var i0 := (st + k) % T.N; var i1 := (st + k + 1) % T.N
				var o0 := T.hw + 1.3 + sin(u0 * PI) * peak + w; var o1 := T.hw + 1.3 + sin(u1 * PI) * peak + w
				if o0 > T.wall(i0, sg) - 0.6 or o1 > T.wall(i1, sg) - 0.6: continue
				var c0 := mud; c0.a = 0.32 * sin(u0 * PI); var c1 := mud; c1.a = 0.32 * sin(u1 * PI)
				quad.call(T.P(i0, sg * (o0 - 0.12)), T.P(i0, sg * (o0 + 0.12)), T.P(i1, sg * (o1 - 0.12)), T.P(i1, sg * (o1 + 0.12)), 0.024, c0, c1)
	# repaired asphalt patches
	for k in 32:
		# darker, fainter, with a soft rim so they read as resurfaced asphalt rather than tiles
		var i := R.randi_range(0, T.N - 1); var lat := R.randf_range(-T.hw + 1.2, T.hw - 1.2); var hw := R.randf_range(0.7, 1.7)
		var n := R.randi_range(1, 3)
		var col := Color(0.16, 0.17, 0.2) * dim; col.a = R.randf_range(0.06, 0.11)
		var edge := col; edge.a = 0.0
		quad.call(T.P(i, lat - hw + 0.25), T.P(i, lat + hw - 0.25), T.P(i + n, lat - hw + 0.25), T.P(i + n, lat + hw - 0.25), 0.023, col, col)
		quad.call(T.P(i, lat - hw), T.P(i, lat - hw + 0.25), T.P(i + n, lat - hw), T.P(i + n, lat - hw + 0.25), 0.023, edge, edge)
		for side in [[lat - hw, lat - hw + 0.25], [lat + hw - 0.25, lat + hw]]:
			var V0 := V.size()
			quad.call(T.P(i, side[0]), T.P(i, side[1]), T.P(i + n, side[0]), T.P(i + n, side[1]), 0.023, col, col)
			# fade the outer edge of each side strip
			var outer: float = side[0] if side[0] < lat else side[1]
			for q in range(V0, V.size()):
				var pl := Vector2(V[q].x, V[q].z)
				if absf(T.lateral_at(i, pl.x, pl.y) - outer) < 0.05: C[q].a = 0.0
	if V.size() > 0:
		var arr := []; arr.resize(Mesh.ARRAY_MAX); arr[Mesh.ARRAY_VERTEX] = V; arr[Mesh.ARRAY_COLOR] = C
		var nrm := PackedVector3Array(); nrm.resize(V.size()); nrm.fill(Vector3.UP); arr[Mesh.ARRAY_NORMAL] = nrm
		var am := ArrayMesh.new(); am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mm := StandardMaterial3D.new(); mm.vertex_color_use_as_albedo = true; mm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED; mm.cull_mode = BaseMaterial3D.CULL_DISABLED; mm.roughness = 0.9; toon(mm)
		var mi := MeshInstance3D.new(); mi.mesh = am; mi.material_override = mm; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(mi)
	# ---- marshal posts
	var mb := Geo.Builder.new(); var posts := 0; var flag_list := []
	var flagc := [Color(0.1, 0.75, 0.3), Color(1.0, 0.82, 0.1), Color(0.15, 0.4, 0.95)]
	for i in range(int(40 / T.ds), T.N, int(260 / T.ds)):
		var sg := 1.0 if posts % 2 == 0 else -1.0
		var p := T.P(i, sg * (T.wall(i, sg) + 3.2))
		if not far_ok.call(p.x, p.y, 2.6): continue
		_keep.append([p.x, p.y, 2.5])
		var yaw := T.yaw(i); var tr := Transform3D(Basis(Vector3.UP, yaw), Vector3(p.x, 0, p.y))
		var add_box := func(w: float, h: float, d: float, x: float, y: float, z: float, c: Color) -> void:
			mb.add(Geo.box(w, h, d), c * (0.55 if (W.night and not floodlit) else 1.0), "t", tr * Geo.M(x, y, z))
		add_box.call(1.7, 2.1, 1.6, 0, 1.05, 0, Color(1.0, 0.55, 0.12))
		add_box.call(2.0, 0.18, 1.9, 0, 2.2, 0, Color(0.96, 0.96, 0.96))
		add_box.call(1.2, 0.5, 0.06, 0, 1.4, -sg * 0.81, Color(0.2, 0.25, 0.35))
		add_box.call(0.08, 3.6, 0.08, 1.05, 1.8, -sg * 0.5, Color(0.85, 0.85, 0.88))
		var fc: Color = flagc[posts % 3] * (0.55 if (W.night and not floodlit) else 1.0); fc.a = 1.0
		flag_list.append([tr * Geo.M(1.09, 3.25, -sg * 0.5), fc])
		if not prop_seen.has("flag"): prop_seen["flag"] = p
		posts += 1
	if posts > 0:
		var pm := MeshInstance3D.new(); pm.mesh = mb.build(); pm.material_override = vc_mat(null, 0.85); add_child(pm)
	life = Life.new(); add_child(life); life.setup(self, flag_list, TH.biome, W.night)
	# ---- grass tufts and wildflowers
	var tufts := []; var flowers := []
	var grass_spot := func(i: int, sg: float) -> float:
		# a lateral offset on grass: the verge (not the gravel) or the field beyond the barrier
		var w := T.wall(i, sg)
		if R.randf() < 0.55:
			var lo := T.hw + 2.0; var hi := w - 0.8
			if hi <= lo: return -1.0
			var o := R.randf_range(lo, hi)
			var g0 := T.gravel_from(i, sg)
			if g0 > 0 and o > g0 - 0.5 and o < T.gravel_to(i, sg) + 0.5: return -1.0
			return o
		return w + R.randf_range(2.0, 40.0)
	var veg: float = { "city": 0.25, "desert": 0.6 }.get(TH.biome, 1.0)
	var ntuft := 0 if Q.perf else int((500 if Q.low else 1200) * veg)
	var tries := 0
	while tufts.size() < ntuft and tries < ntuft * 3:
		tries += 1
		var i := R.randi_range(0, T.N - 1); var sg := 1.0 if R.randf() < 0.5 else -1.0
		var o: float = grass_spot.call(i, sg)
		if o < 0: continue
		var p := T.P(i, sg * o)
		if o > T.wall(i, sg):
			var tc := T.clearance(p.x, p.y)
			if tc < 1.5 or is_water(p.x, p.y, tc, 0.07): continue
		tufts.append([p, R.randf(), R.randf()])
	var ncl := 0 if Q.perf else int((28 if Q.low else 60) * (0.3 if veg < 1.0 else 1.0))
	for k in ncl:
		var i := R.randi_range(0, T.N - 1); var sg := 1.0 if R.randf() < 0.5 else -1.0
		var o: float = grass_spot.call(i, sg)
		if o < 0: continue
		var c0 := T.P(i, sg * o); var hue: float = [0.13, 0.95, 0.0, 0.78][R.randi_range(0, 3)]
		if is_water(c0.x, c0.y, T.clearance(c0.x, c0.y), 0.08): continue
		for f in R.randi_range(6, 14):
			var p := c0 + Vector2(R.randf_range(-1.8, 1.8), R.randf_range(-1.8, 1.8))
			if T.clearance(p.x, p.y) < 0.5 and absf(T.lateral_at(T.nearest_idx(p.x, p.y, i, 6), p.x, p.y)) < T.hw + 1.8: continue
			flowers.append([p, hue, R.randf()])
	var gbase: Color = Color.html(T.def.get("ground", "6cc24a"))
	if tufts.size() > 0:
		var tb2 := Geo.Builder.new()
		for b in 3:
			var a0 := b * PI / 3.0
			var d := Vector3(cos(a0), 0, sin(a0)) * 0.22
			tb2.add(PackedVector3Array([-d, d, Vector3(d.x * 0.2, 0.42, d.z * 0.2)]), Color.WHITE)
			tb2.add(PackedVector3Array([d, -d, Vector3(d.x * 0.2, 0.42, d.z * 0.2)]), Color.WHITE)
		var tm := tb2.build()
		multimesh(tm, tufts, func(it):
			var p2: Vector2 = it[0]; var s: float = 0.7 + it[1] * 0.8
			var c2 := Color.from_hsv(gbase.h + (it[2] - 0.5) * 0.06, minf(1.0, gbase.s * 1.4), gbase.v * (0.55 + it[2] * 0.25)) * (0.5 if (W.night and not floodlit) else 1.0)
			return [Transform3D(Basis(Vector3.UP, it[1] * 6.0).scaled(Vector3(s, s, s)), Vector3(p2.x, 0, p2.y)), c2], vc_mat(null, 1.0), false)
	if flowers.size() > 0:
		var fb := Geo.Builder.new(); var tip := Vector3(0, 0.07, 0)
		var rim := [Vector3(0.12, 0, 0), Vector3(0, 0, 0.12), Vector3(-0.12, 0, 0), Vector3(0, 0, -0.12)]
		for k in 4: fb.add(PackedVector3Array([rim[k], rim[(k + 1) % 4], tip]), Color.WHITE)
		var fm := fb.build()
		multimesh(fm, flowers, func(it):
			var p2: Vector2 = it[0]
			var c2 := Color.from_hsv(it[1], 0.38 if it[1] > 0.5 or it[1] < 0.05 else 0.5, 0.92) if it[2] > 0.25 else Color(0.95, 0.94, 0.9)
			return [Transform3D(Basis(), Vector3(p2.x, 0.2, p2.y)), c2 * (0.5 if (W.night and not floodlit) else 1.0)], vc_mat(null, 1.0), false)

## the circuit's trackside props (Props): dense in the band just behind the barriers, which is what the race camera
## actually sees, thinning out further back; plus the far trees the landscape asked for (xtra). One MultiMesh per
## 90 m cell holds every kind, so a screenful of rocks, palms and containers is a draw call or two.
func _props(R: RandomNumberGenerator, blds: Array, xtra: Array, blob_at: Array) -> void:
	if Q.flag("noprops"): return
	var pr: Dictionary = TH.get("props", {})
	var kinds: Array = pr.keys()
	for it in xtra:
		if not kinds.has(it[0]): kinds.append(it[0])
	if kinds.is_empty(): return
	var wsum := 0.0
	for k in pr: wsum += float(pr[k])
	var items: Array = xtra.duplicate()
	var free := func(x: float, y: float, r: float) -> bool:
		if _infield(x, y): return false
		for k in _keep:
			if Vector2(x - k[0], y - k[1]).length() < r + k[2]: return false
		for o in blds:
			if Vector2(x - o[0], y - o[1]).length() < r + 12.0 + o[2] * 8.0: return false
		return true
	var step := maxi(1, int(round(4.5 / T.ds)))
	for i in range(0, T.N, step):
		for sg: float in [-1.0, 1.0]:
			if R.randf() > (0.42 if T.kind == "rally" and Q.low else 0.7): continue   # (a stage is long and its trees are close already)
			var r := R.randf() * wsum; var kind: String = pr.keys()[0]
			for k in pr:
				r -= float(pr[k])
				if r <= 0.0: kind = k; break
			var sz: Array = Props.SIZE[kind]; var rad: float = sz[0]; var back := 3.5 if sz[1] else 0.0
			var off := T.wall(i, sg) + 1.0 + rad + back + pow(R.randf(), 1.7) * 28.0
			var p := T.P(i, sg * off) + Vector2(R.randf_range(-2.5, 2.5), R.randf_range(-2.5, 2.5))
			var pclr := T.clearance(p.x, p.y)
			if pclr < rad + 0.6 + back or not free.call(p.x, p.y, rad) or is_water(p.x, p.y, pclr, 0.06): continue
			var sc := 0.8 + R.randf() * 0.45; var yaw := R.randf() * TAU
			if kind == "container":
				yaw = T.yaw(i) + (0.0 if R.randf() < 0.7 else PI / 2)
				items.append([kind, p.x, p.y, 1.0, yaw])
				if R.randf() < 0.45: items.append([kind, p.x, p.y, 1.0, yaw, 2.59])   # stacked
				continue
			items.append([kind, p.x, p.y, sc, yaw])
			# rocks, bushes and scrub come in little groups
			if kind in ["rock", "bush", "scrub", "hay", "cactus"] and R.randf() < 0.5:
				for k in R.randi_range(1, 2):
					var q := p + Vector2(R.randf_range(-1, 1), R.randf_range(-1, 1)).normalized() * rad * R.randf_range(1.3, 2.0)
					if T.clearance(q.x, q.y) > rad * 0.7 + 0.6: items.append([kind, q.x, q.y, sc * R.randf_range(0.55, 0.8), R.randf() * TAU])
	var ids := {}
	for k in kinds.size(): ids[kinds[k]] = k
	# one mesh per kind (the shared all-kinds mesh made every instance run every kind's vertices: 880 per prop)
	var libs := {}
	for k in kinds: libs[k] = Props.library([k], TH.biome)
	var cpal := ["d23a2a", "2a6cff", "1e9e50", "ff8a1a", "ffd21f", "8a4ad6", "e8e8e8"]
	var dimk := (0.5 if (W.night and not floodlit) else 1.0) * (0.85 if W.wet else 1.0)
	var cells := {}
	for it in items:
		var kind: String = it[0]; var x: float = it[1]; var y: float = it[2]; var sc: float = it[3]
		var h: float = it[5] if it.size() > 5 else 0.0
		var col := Color(1, 1, 1) * R.randf_range(0.9, 1.08)
		if kind == "container": col = Color.html(cpal[R.randi_range(0, cpal.size() - 1)])
		col = col * dimk; col.a = 1.0
		var tr := Transform3D(Basis(Vector3.UP, it[4]).scaled(Vector3(sc, sc * R.randf_range(0.9, 1.1), sc)), Vector3(x, h, y))
		var key := Vector2i(floori(x / CELL), floori(y / CELL))
		if not cells.has(key): cells[key] = []
		cells[key].append([tr, col, kind])
		# a soft contact shadow under every prop (phones have no shadow maps): it sits things on the ground
		if h == 0.0: blob_at.append([x, y, Props.SIZE[kind][0] * sc * (2.6 if Props.SIZE[kind][1] else 1.9)])
	var mat := Props.material()
	for key in cells:
		var bykind := {}
		for rw in cells[key]:
			if not bykind.has(rw[2]): bykind[rw[2]] = []
			bykind[rw[2]].append(rw)
		for kd in bykind:
			var rows: Array = bykind[kd]
			var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D; mm.use_colors = true; mm.use_custom_data = true
			mm.mesh = libs[kd]; mm.instance_count = rows.size()
			for k in rows.size():
				mm.set_instance_transform(k, rows[k][0]); mm.set_instance_color(k, rows[k][1]); mm.set_instance_custom_data(k, Color(0, 0, 0, 0))
			var mi := MultiMeshInstance3D.new(); mi.multimesh = mm; mi.material_override = mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
			add_child(mi); prop_nodes.append(mi)
	prop_count = items.size()
	for it in items:
		if not prop_seen.has(it[0]) and (it.size() < 6): prop_seen[it[0]] = Vector2(it[1], it[2])

var prop_count := 0; var logo_count := 0; var prop_nodes: Array[Node3D] = []
var prop_seen := {}   # kind -> where one stands (tester close-ups)

## sponsor names painted on the grass of the wide run-off areas, as at real circuits (one atlas, a few quads per cell)
## grass tufts and clumps through the verges: real little 3D bunches of blades (dark at the root, sunlit at the
## tips) so the grass beside the track has texture and depth instead of being a flat painted sheet. Scattered
## in clusters (more along the fences and the gravel edges, where mowers miss), one draw per 90 m cell.
func _tufts(R: RandomNumberGenerator) -> void:
	if TH.tex != "grass" or T.kind == "oval" or Q.flag("notufts"): return
	var b := Geo.Builder.new()
	var n := 8
	for k in n:
		var a := TAU * k / n + sin(k * 7.3) * 0.4
		var lean := 0.25 + 0.2 * fposmod(sin(k * 3.1) * 43.7, 1.0)
		var h := 0.35 + 0.3 * fposmod(sin(k * 5.7) * 91.3, 1.0)
		var d := Vector3(cos(a), 0, sin(a)); var side := Vector3(-d.z, 0, d.x) * 0.07
		var base := d * 0.06; var tip := d * (0.06 + h * lean) + Vector3(0, h, 0)
		var tri := PackedVector3Array([base - side, base + side, tip])
		var cols := PackedColorArray([Color(0.72, 0.72, 0.7), Color(0.72, 0.72, 0.7), Color(1.4, 1.42, 1.2)])
		b.add(tri, Color.WHITE, "t")
		for j in 3: b.col[b.col.size() - 3 + j] = cols[j]
	var tm := b.build(Vector3.ZERO, 0.0)
	var mat := StandardMaterial3D.new(); mat.vertex_color_use_as_albedo = true; mat.cull_mode = BaseMaterial3D.CULL_DISABLED; mat.roughness = 1.0; toon(mat)
	var list := []
	var gc := _gc
	var step := maxi(1, int((3.2 if Q.low else 2.2) / T.ds))
	for i in range(0, T.N, step):
		for sg: float in [-1.0, 1.0]:
			var w0 := T.hw + 1.9; var w1 := T.wall(i, sg) - 0.4
			if w1 <= w0: continue
			var g0 := T.gravel_from(i, sg); var g1 := T.gravel_to(i, sg)
			# a clump: 2-6 tufts close together; more at the fence line and the gravel's edge
			for c in R.randi_range(1, 2):
				var lat := R.randf_range(w0, w1)
				if R.randf() < 0.35: lat = w1 - R.randf() * 1.2
				elif g0 > 0 and R.randf() < 0.4: lat = (g0 - 0.3 - R.randf() * 0.8) if R.randf() < 0.5 else (g1 + 0.2 + R.randf() * 0.8)
				if g0 > 0 and lat > g0 - 0.1 and lat < g1 + 0.1: continue
				if lat < w0 or lat > w1: continue
				var p := T.P(i, sg * lat)
				if _in_keep(p.x, p.y, 1.5) or is_water(p.x, p.y, T.clearance(p.x, p.y), 0.05): continue
				var gcol := ground_at(p.x, p.y, gc)
				for t in R.randi_range(2, 4 if Q.low else 6):
					var q := p + Vector2(R.randf_range(-0.7, 0.7), R.randf_range(-0.7, 0.7))
					var sc := R.randf_range(1.0, 2.1)
					var cc := Color.from_hsv(gcol.h + R.randf_range(-0.02, 0.03), minf(1.0, gcol.s * R.randf_range(0.95, 1.2)), gcol.v * R.randf_range(0.95, 1.35))
					list.append([q, sc, R.randf() * TAU, cc])
	if list.is_empty(): return
	var dim := 1.0
	var c0 := get_child_count()
	multimesh(tm, list, func(it):
		return [Transform3D(Basis(Vector3.UP, it[2]).scaled(Vector3(it[1], it[1] * 0.9, it[1])), Vector3(it[0].x, 0.0, it[0].y)), palc(it[3]) * dim], mat, false)
	for ci in range(c0, get_child_count()): _tuft_nodes.append(get_child(ci))
	if Q.flag("verbose"): print("TUFTS ", list.size())

func _grass_logos(R: RandomNumberGenerator) -> void:
	if Q.flag("noprops"): return
	var rows := 4; var cells := {}
	var i := int(40 / T.ds); var n := 0; var side := 1.0
	var ln := 15.0; var wd := ln * 0.25
	while i < T.N:
		var placed := false
		for sg: float in [side, -side]:
			# on the grass just behind the barrier of a straight, where the camera sweeps past it
			var span := int(10.0 / T.ds); var ok := true
			for k in range(-span, span + 1):
				if absf(T.curv[(i + k + T.N) % T.N]) > 1.0 / 150.0: ok = false; break
			if not ok: continue
			var lat := T.wall(i, sg) + 1.6 + wd * 0.5
			var c := T.P(i, sg * lat); var yaw := T.yaw(i)
			var f := Vector2(cos(yaw), -sin(yaw))
			for u in [-0.5, 0.0, 0.5]:
				var q: Vector2 = c + f * ln * u
				if T.clearance(q.x, q.y) < wd * 0.5 + 1.0: ok = false; break
				for kz in _keep:
					if Vector2(q.x - kz[0], q.y - kz[1]).length() < kz[2] + 3.0: ok = false; break
			if not ok: continue
			for u in [-0.4, 0.0, 0.4]:
				var q: Vector2 = c + f * ln * u
				_keep.append([q.x, q.y, 3.2])
			var key := Vector2i(floori(c.x / CELL), floori(c.y / CELL))
			if not cells.has(key): cells[key] = []
			cells[key].append([c, yaw + (PI if sg < 0 else 0.0), ln, wd, n % rows]); n += 1
			if not prop_seen.has("logo"): prop_seen["logo"] = c
			placed = true; side = -sg; break
		i += int((160.0 if placed else 20.0) / T.ds)
	logo_count = n
	if cells.is_empty(): return
	var m := StandardMaterial3D.new(); m.albedo_texture = tx_("grass_logos"); m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED; m.vertex_color_use_as_albedo = true; m.roughness = 1.0; toon(m); flat_lit(m)
	var a := 0.8 * (0.7 if W.wet else 1.0)
	var lc := (Color(0.92, 0.3, 0.24) if TH.biome == "desert" else Color(1, 1, 1)) * (0.45 if (W.night and not floodlit) else (0.95 if W.tod == "dusk" else 1.0)); lc.a = a
	for key in cells:
		var V := PackedVector3Array(); var U := PackedVector2Array(); var C := PackedColorArray(); var Nn := PackedVector3Array()
		for it in cells[key]:
			var c: Vector2 = it[0]; var yaw: float = it[1]; var hl: float = it[2] * 0.5; var hw: float = it[3] * 0.5; var row: int = it[4]
			var f := Vector2(cos(yaw), -sin(yaw)); var sd := Vector2(-f.y, f.x)
			var q := [c - f * hl - sd * hw, c + f * hl - sd * hw, c + f * hl + sd * hw, c - f * hl + sd * hw]
			var v0 := float(row) / rows; var v1 := float(row + 1) / rows
			var uv := [Vector2(1, v1), Vector2(0, v1), Vector2(0, v0), Vector2(1, v0)]
			for t in [[0, 2, 1], [0, 3, 2]]:
				for k in t:
					V.append(Vector3(q[k].x, 0.02, q[k].y)); U.append(uv[k]); C.append(lc); Nn.append(Vector3.UP)
		var arr := []; arr.resize(Mesh.ARRAY_MAX); arr[Mesh.ARRAY_VERTEX] = V; arr[Mesh.ARRAY_TEX_UV] = U; arr[Mesh.ARRAY_COLOR] = C; arr[Mesh.ARRAY_NORMAL] = Nn
		var am := ArrayMesh.new(); am.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
		var mi := MeshInstance3D.new(); mi.mesh = am; mi.material_override = m; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; m.cull_mode = BaseMaterial3D.CULL_DISABLED; add_child(mi)

## an oval's infield is open grass (and the pits): no trees, houses or landmarks in there
var _infield_poly := PackedVector2Array()
func _infield(x: float, y: float) -> bool:
	if T.kind != "oval": return false
	if _infield_poly.is_empty():
		for i in range(0, T.N, 6): _infield_poly.append(Vector2(T.x[i], T.y[i]))
	return Geometry2D.is_point_in_polygon(Vector2(x, y), _infield_poly)

func _in_keep(x: float, y: float, r: float) -> bool:
	if _infield(x, y): return true
	for k in _keep:
		if Vector2(x - k[0], y - k[1]).length() < r + k[2]: return true
	return false

## the circuit's landmark (Landmarks): the closest spot behind the barrier where all of it, and the lean of its
## height towards the camera, stays clear of the road - preferably on the far (top-of-screen) side of the track
var landmark: Landmarks
var life: Life
var stands: Array[Vector2] = []   # grandstand spots (the crowd's sound comes from here)
func _landmark() -> void:
	if Q.flag("noprops"): return
	var kind: String = Landmarks.BY_TRACK.get(T.def.id, "")
	if kind == "": return
	var sh: Array = Landmarks.SHAPE[kind]; var pts: Array = sh[0]; var rad: float = sh[1]; var hgt: float = sh[2]
	var lean := Vector2(0, hgt * 0.55)
	var best := Vector2.INF; var best_s := -INF
	for pass_ in 2:
		var step := maxi(1, int(8.0 / T.ds))
		for i in range(0, T.N, step):
			for sg: float in [-1.0, 1.0]:
				var nrm := Vector2(T.nx[i], T.ny[i]) * sg
				if pass_ == 0 and nrm.y > -0.45: continue   # first try: only spots north of the road
				for extra: float in [2.0, 8.0, 16.0]:
					var off: float = T.wall(i, sg) + rad + extra
					var p := T.P(i, sg * off)
					var ok := true
					for q: Vector2 in pts:
						var a := p + q
						var aclr := T.clearance(a.x, a.y)
						if aclr < rad + 1.5 or _in_keep(a.x, a.y, rad) or (kind != "balloons" and is_water(a.x, a.y, aclr, 0.1)): ok = false; break
						var b := a + lean
						if T.clearance(b.x, b.y) < 2.5: ok = false; break
					if not ok: continue
					var sc: float = -off + absf(T.curv[i]) * 300.0
					if sc > best_s: best_s = sc; best = p
					break
		if best != Vector2.INF: break
	if best == Vector2.INF: return
	landmark = Landmarks.new(kind, W); landmark.position = Vector3(best.x, 0, best.y); add_child(landmark); landmark.build()
	for q: Vector2 in pts: _keep.append([best.x + q.x, best.y + q.y, rad + 1.0])
	prop_seen["landmark"] = best

var _tmat: StandardMaterial3D
func _tyre_mat() -> StandardMaterial3D:
	if _tmat == null:
		_tmat = StandardMaterial3D.new(); _tmat.vertex_color_use_as_albedo = true; _tmat.roughness = 1.0; toon(_tmat)
	return _tmat

var _beam_mat: StandardMaterial3D
var cloud_k := 0.0
static var _beam: ArrayMesh
## the road pool of one headlamp, in the car's frame (x forward): 13 m long, 0.5 m wide at the lamp, 4.4 m at the
## far end; brightest a couple of metres out, soft at the sides, fading to nothing at the end
static func _beam_mesh() -> ArrayMesh:
	if _beam: return _beam
	var V := PackedVector3Array(); var C := PackedColorArray()
	var rows := 14; var cols := [-1.0, -0.6, 0.0, 0.6, 1.0]; var ca := [0.0, 0.75, 1.0, 0.75, 0.0]
	var Lb := 13.0
	var pt := func(i: int, j: int) -> Array:
		var u := float(i) / rows; var x := u * Lb; var hw := 0.25 + u * 2.0
		var along := smoothstep(0.0, 0.08, u) * (1.0 - smoothstep(0.25, 1.0, u)) * (1.0 + 0.4 * (1.0 - u))
		return [Vector3(x, 0, cols[j] * hw), Color(1, 1, 1, clampf(along * ca[j], 0, 1))]
	for i in rows:
		for j in cols.size() - 1:
			var a: Array = pt.call(i, j); var b: Array = pt.call(i, j + 1); var c: Array = pt.call(i + 1, j); var d: Array = pt.call(i + 1, j + 1)
			for q in [a, c, b, b, c, d]:
				V.append(q[0]); C.append(q[1])
	var arr := []; arr.resize(Mesh.ARRAY_MAX); arr[Mesh.ARRAY_VERTEX] = V; arr[Mesh.ARRAY_COLOR] = C
	_beam = ArrayMesh.new(); _beam.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr); return _beam

func _cone_mesh(radius: float, length: float) -> ArrayMesh:
	var V := PackedVector3Array(); var U := PackedVector2Array(); var Nn := PackedVector3Array(); var seg := 24
	for k in seg:
		var a0 := TAU * k / seg; var a1 := TAU * (k + 1) / seg
		var b0 := Vector3(cos(a0) * radius, -length, sin(a0) * radius); var b1 := Vector3(cos(a1) * radius, -length, sin(a1) * radius)
		V.append_array([Vector3.ZERO, b1, b0]); U.append_array([Vector2(0.5, 0), Vector2(1, 1), Vector2(0, 1)])
		Nn.append_array([Vector3(cos(a0), 0, sin(a0)), Vector3(cos(a1), 0, sin(a1)), Vector3(cos(a0), 0, sin(a0))])
	var arr := []; arr.resize(Mesh.ARRAY_MAX); arr[Mesh.ARRAY_VERTEX] = V; arr[Mesh.ARRAY_TEX_UV] = U; arr[Mesh.ARRAY_NORMAL] = Nn
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr); return m

# ======================================================================= cars
## Rally: the rivals run the stage at the same time as you, as see-through ghosts in their own colours - you race
## their times, never their bumpers (a stage is one car wide)
func _ghostify(car: Car) -> void:
	car.ghost = true
	var gm := StandardMaterial3D.new(); gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS; gm.cull_mode = BaseMaterial3D.CULL_DISABLED
	var cc := Color.html(car.color).lerp(Color.WHITE, 0.35); cc.a = 0.4; gm.albedo_color = cc
	for n in car.root.find_children("*", "GeometryInstance3D", true, false):
		var g := n as GeometryInstance3D
		if g.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY: g.visible = false; continue   # (its shadow proxy)
		g.material_override = gm; g.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for n in car.root.find_children("*", "Light3D", true, false): (n as Node3D).visible = false

func _build_cars() -> void:
	var scr := tx_("scratch"); var crk := tx_("crack"); var ban := tx_("banner")
	var grid: Array = cfg.grid
	for k in grid.size():
		var e: Dictionary = grid[k]
		var sty = e.get("style")
		if sty == null and not e.get("isPlayer", false):
			# rivals get their own look, the same every race
			var R := RandomNumberGenerator.new(); R.seed = hash(e.name)
			# a proper race-team look: a bold design (mostly the motorsport ones), a main colour that contrasts
			# with the paint, and two sponsors (bonnet, quarters and boot)
			var pal := ["f2f2f2", "1b1d24", "ffd23a", "e5322d", "1150b0", "16a36a", "ff8a1f", "7ec8ff", "c80adc"]
			var base := Color.html(e.color)
			var p2: String = pal[R.randi_range(0, pal.size() - 1)]
			for tries in 8:
				var c2 := Color.html(p2)
				if absf(c2.get_luminance() - base.get_luminance()) > 0.22 or absf(c2.h - base.h) > 0.25: break
				p2 = pal[R.randi_range(0, pal.size() - 1)]
			var livs := [12, 13, 14, 15, 16, 17, 18, 19, 12, 13, 14, 17, 1, 2, 5, 10]
			var sh := R.randi_range(0, 7); var ss := (sh + R.randi_range(1, 7)) % 8
			sty = { "liv": livs[R.randi_range(0, livs.size() - 1)], "p2": p2, "rim": ["ffffff", "2a2a30", "ffc23a", "f4f4f4"][R.randi_range(0, 3)], "txt": "ffffff", "glow": "", "sh": sh, "ss": ss }
		# rivals run the same parts as you: every upgrade you fit, the whole field has too, so it stays a fair fight
		var up_k: Dictionary = e.get("up", {}) if e.get("isPlayer", false) or ghost_up(e) else _player_up(grid)
		var car := Car.new(D.car_by_id(e.carId), { "name": e.name, "isPlayer": e.get("isPlayer", false), "color": e.color, "up": up_k, "dmg": e.get("dmg"), "num": k + 1, "style": sty, "setup": e.get("setup", {}) if e.get("isPlayer", false) else AIDriver.ai_setup(T) })
		car.weather_grip = W.grip * T.surf_grip()
		Car.oil = []
		if Q.flag("radtest") and e.get("isPlayer", false): car.dmg.engine = 0.5; car.dmg.zone.f = 0.4; car.recompute()
		# cold tyres off the grid (an oval's rolling start has had a lap behind the pace car to warm them)
		car.tyre_t = (72.0 if T.kind == "oval" else 50.0) + (-8.0 if W.wet else 0.0) + randf_range(-3.0, 3.0)
		# ovals: a gentle draft (a few per cent, worth having, never a catapult) and everyone planted
		if T.kind == "oval": car.draft_k = 0.42; car.tow_pull = 0.0; car.crisp = true; car.oval_aero = true
		if T.banked(): car.bank_T = T
		if car.is_player: car.loose = T.surf_loose()
		car.build_visual(self, scr, crk, tx_("num_%d" % (k + 1)), ban)
		_add_lights(car)
		var row := k / 2; var back := 9 + row * 9 + (k % 2) * 3.5
		var i := (T.N - int(round(back / T.ds)) + T.N) % T.N; var lat := minf(3.2, T.hw - 1.7) * (1.0 if k % 2 else -1.0)
		if T.kind == "rally" and not car.is_player: _ghostify(car)
		car.x = T.x[i] + T.nx[i] * lat; car.y = T.y[i] + T.ny[i] * lat; car.hd = atan2(T.ty[i], T.tx[i])
		car.px = car.x; car.py = car.y; car.phd = car.hd
		car.idx = i; car.laps = -1; car.prog = -T.N + i
		car.set_meta("entry", e)
		var body := AnimatableBody3D.new(); body.collision_layer = 4; body.collision_mask = 0; body.sync_to_physics = false
		var cs := CollisionShape3D.new(); var bs := BoxShape3D.new(); bs.size = Vector3(car.L2 * 2, 1.2, car.W2 * 2); cs.shape = bs; cs.position.y = 0.6
		body.add_child(cs); add_child(body); car.collider = body
		cars.append(car)
		if car.is_player:
			player = car; car.steer_boost = 1.15   # the player's car turns in a little harder than the AI's
		else:
			ais.append(AIDriver.new(car, T, e.get("skill", 0.9))); ais[-1].rescue = _rescue
			AIDriver.race_laps = int(cfg.laps)
			ais[-1].pit_ok = func(c2: Car) -> bool: return pits != null and c2.pit == 0 and not c2.finished
			Sound.attach_rival(car)

## per-car light rig: glow on every headlamp, a tail glow each side, one beam pool per headlamp and, on a wet
## track, mirrored streaks of the tail lamps on the road. Glows and beams are one mesh per car (one draw, see
## lights.gdshader); the car switches its lights through the material.
static var _rig_sh: Shader
func _add_lights(car: Car) -> void:
	var L := car.L2; var Wd := car.W2; var dk: float = W.dark
	var rig := {}
	var V := PackedVector3Array(); var Nn := PackedVector3Array(); var U := PackedVector2Array(); var U2 := PackedVector2Array(); var C := PackedColorArray()
	var glow := func(p: Vector3, size: Vector2, g: int) -> void:
		var hx := size.x / 2.0; var hy := size.y / 2.0
		for q in [[-1, -1], [1, -1], [1, 1], [-1, -1], [1, 1], [-1, 1]]:
			V.append(p); Nn.append(Vector3.UP); U.append(Vector2((q[0] + 1) * 0.5, (1 - q[1]) * 0.5)); U2.append(Vector2(g * 4.0 + q[0] * hx, q[1] * hy)); C.append(Color.WHITE)
	for si in 2:
		var s := -1.0 if si == 0 else 1.0
		glow.call(Vector3(-L - 0.12, 0.76, s * Wd * 0.58), Vector2(1.4, 0.9), 2 + si)
		for zz: float in [0.47, 0.77]: glow.call(Vector3(L + 0.1, 0.605, s * Wd * zz), Vector2(0.95, 0.7), si)
	if W.lights:
		# headlight pools: one soft fan of light on the road per lamp, starting at the bumper and spreading forward
		var bm := _beam_mesh().surface_get_arrays(0)
		var bv: PackedVector3Array = bm[Mesh.ARRAY_VERTEX]; var bc: PackedColorArray = bm[Mesh.ARRAY_COLOR]
		for si in 2:
			var s := -1.0 if si == 0 else 1.0
			var xf := Transform3D(Basis(Vector3.UP, -s * 0.05), Vector3(L + 0.15, 0.06, s * Wd * 0.6))
			for k in bv.size():
				V.append(xf * bv[k]); Nn.append(Vector3.UP); U.append(Vector2(0.5, 0.5)); U2.append(Vector2((4 + si) * 4.0, 0)); C.append(Color(1, 1, 1, bc[k].a))
	if W.wet:
		# tail lamps mirrored on the wet road: a long streak running down the screen from each lamp
		for si in 2:
			var s := -1.0 if si == 0 else 1.0
			var p := Vector3(-L - 0.05, 0.04, s * Wd * 0.58)
			for q in [[-1, -1], [1, -1], [1, 1], [-1, -1], [1, 1], [-1, 1]]:
				V.append(p); Nn.append(Vector3.UP); U.append(Vector2((q[0] + 1) * 0.5, (q[1] + 1) * 0.5)); C.append(Color.WHITE)
				U2.append(Vector2((6 + si) * 4.0 + q[0] * 0.225, q[1] * 1.7 + 3.4 * 0.42))
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = V; arr[Mesh.ARRAY_NORMAL] = Nn; arr[Mesh.ARRAY_TEX_UV] = U; arr[Mesh.ARRAY_TEX_UV2] = U2; arr[Mesh.ARRAY_COLOR] = C
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	if _rig_sh == null: _rig_sh = preload("res://shaders/lights.gdshader")
	var mat := ShaderMaterial.new(); mat.shader = _rig_sh; mat.set_shader_parameter("tex", tx_("glow"))
	mat.set_shader_parameter("beam_col", Color(1.0, 0.93, 0.78, (0.5 if (W.night and not floodlit) else (0.14 if floodlit else 0.3)) * maxf(dk, 0.5)))
	# (the old per-lamp sprites carried these colours as vertex colours, which clamp at 1: keep that look)
	mat.set_shader_parameter("head_col", Vector4(1.0, 0.95, 0.85, 1.0)); mat.set_shader_parameter("tail_col", Vector4(1.0, 0.12, 0.06, 1.0))
	var mi := MeshInstance3D.new(); mi.mesh = m; mi.material_override = mat; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-L - 5, -1, -6), Vector3(2 * L + 21, 4, 12))   # billboards and pools reach past the mesh's own box
	car.root.add_child(mi)
	mat.set_shader_parameter("bend", Vector4(0.0, L + 0.15, 0.0, 0.0)); rig.bend = 0.0
	rig.mi = mi; rig.mat = mat; rig.state = []; rig.refl_k = (0.25 + 0.5 * dk) if W.wet else 0.0
	mat.set_shader_parameter("tex2", tx_("streak"))
	car.rig = rig; car.lights_on = W.lights; car.night = W.night; car.dark = dk

# ======================================================================= loop
var last_flash := 0.0
var start_pods: Array = []
var boards_at: Array = []
var brake_zones: Array = []    # [corner entry index, outside sign, straight length before it in samples]
var ai_tick := 0

## (an old fast-forward of the caution laps, no longer used: the skip jumps straight to the restart)
var ff := false; var _ff_budget := 0.0
func skip_caution() -> void:
	# straight there (not a fast-forward): see Caution.skip_to_restart
	if caution == null or not caution.is_on() or player.wrecked or done: return
	caution.skip_to_restart()
	for c: Car in cars: c.ix = c.x; c.iy = c.y

func _fast_forward(dt: float) -> void:
	# as many extra steps as this frame's own time allows (~30 ms of work), never more than 9
	var t_end := Time.get_ticks_usec() + 22000
	for k in 9:
		if not ff: break
		if caution == null or not caution.is_on() or player.wrecked or done or caution.green_in() < 3.0:
			ff = false; Sound.ff_quiet(false); break
		_update(1.0 / 60.0)
		if Time.get_ticks_usec() > t_end: break

func _process(dt: float) -> void:
	if not active: return
	_govern(dt)
	dt = _even_dt(minf(dt, 0.05))
	var t0 := Q.t(); var ts := t0
	if not paused:
		_update(dt)
		if ff: _fast_forward(dt)
	Q.add("update", t0); t0 = Q.t()
	_draw(dt)
	Q.add("draw", t0); Q.frame()
	last_script_us = Q.t() - ts

## Smooth motion: the display refreshes at a steady rate, but the time measured between frames jitters by a
## millisecond or two (browser timers, the OS). Feeding that jitter into the simulation and camera makes motion
## judder even at a steady frame rate. Each frame's time is snapped to a whole number of display refreshes; any
## real drift is paid back gradually so game time still tracks the clock.
var _iv := 1.0 / 60.0; var _ivs := PackedFloat32Array(); var _drift := 0.0
func _even_dt(raw: float) -> float:
	_ivs.append(raw)
	if _ivs.size() >= 31:
		var srt := _ivs.duplicate(); srt.sort()
		var med: float = srt[srt.size() / 2]
		# only trust a plausible refresh interval (30-144 Hz) taken from frames that hit the refresh
		if med > 0.0068 and med < 0.034: _iv = med
		_ivs = _ivs.slice(15)
	var k := roundf(raw / _iv)
	if k < 1.0 or absf(raw - k * _iv) > _iv * 0.3: _drift = 0.0; return raw
	var q := k * _iv
	_drift += raw - q
	var pay := clampf(_drift, -_iv * 0.05, _iv * 0.05)
	_drift -= pay
	if absf(_drift) > _iv: q += _drift; _drift = 0.0
	return q + pay

## Keeping the frame rate on slower phones. If frames keep missing the display's refresh, the race sheds the
## least visible extras first, one step at a time, and never goes back up mid-race (no flicker between looks):
##   1: cloud shadows off
##   2: half the smoke, dust and spray
##   3: no ambient-occlusion pass, no trackside props
##   4: the big flat surfaces (tarmac, grass) lit per vertex instead of per pixel
##   5: smaller shadow map
## The resolution is never lowered.
## The level reached carries into the next race one step lighter (Settings > Graphics resets it).
var govern := true   # off for tests and Settings > Performance test (they measure the full look)
var qlvl := 0; var _gw_t := 0.0; var _gw_n := 0; var _gw_slow := 0; var _gw_sum := 0.0; var _gw_hold := 4.0
func _govern(raw: float) -> void:
	if not Q.low or paused or not govern: return
	_gw_hold -= raw
	if _gw_hold > 0: return   # the first seconds (and right after a step) settle in first
	_gw_n += 1; _gw_sum += raw
	if raw > 0.0205: _gw_slow += 1
	_gw_t += raw
	if _gw_t < 3.0: return
	# (it used to cut at anything under a locked 60 fps and remember it for good: most phones ended up at the
	# bottom level - flat vertex-lit ground, no scenery, no shading pass - for every race after that. Now only a
	# real struggle (~40 fps and under) trims anything, it only trims effects, and the look itself - scenery,
	# shading, per-pixel lighting - goes only in Settings > Graphics > Performance)
	var bad := _gw_slow > _gw_n * 0.2 or _gw_sum / _gw_n > 0.0185
	_gw_t = 0.0; _gw_n = 0; _gw_slow = 0; _gw_sum = 0.0
	var cap := 5 if Q.perf else 3
	if bad and qlvl < cap:
		_set_quality(qlvl + 1); _gw_hold = 3.0
		Save.S.opt.qauto3 = qlvl

func _set_quality(l: int) -> void:
	qlvl = l
	if l > 0: print("QUALITY level ", l)
	var ink := camera.get_node_or_null("Ink")
	if ink:
		var m: ShaderMaterial = (ink as MeshInstance3D).material_override
		if l >= 1: m.set_shader_parameter("cloud_k", 0.0); m.set_shader_parameter("creases", false)
		ink.visible = l < 3
	fx.thin = 0.5 if l >= 1 else 1.0
	# level 2: the fine detail goes first (grass tufts, surface relief) - the scene still looks the same from
	# the chase camera; level 3 loses the shading pass; only Performance mode goes further
	for n in _tuft_nodes: if is_instance_valid(n): n.visible = l < 2
	for bm in _bump_mats: (bm as ShaderMaterial).set_shader_parameter("bump", 0.0 if l >= 2 else float(bm.get_meta("bump", 0.9)))
	# shadows stay on at every quality level: they are what sits the world on the ground
	sun.shadow_enabled = not W.night or floodlit
	if blobs: (blobs.material_override as StandardMaterial3D).albedo_color.a = 0.55 if sun.shadow_enabled else 1.0
	# a phone that's still struggling at level 3 loses the trackside props (a draw or two and their vertices)
	for n in prop_nodes: n.visible = l < 4
	if fx.amb_node: fx.amb_node.visible = l < 1
	if l >= 4: _vertex_lit()
	if l >= 5: RenderingServer.directional_shadow_atlas_set_size(1024, true)

var _vlit := false; var _verge_sh: Shader
var _nfog := 1.5
var _native_r: bool = RenderingServer.get_current_rendering_method() != "gl_compatibility"
var _tuft_nodes: Array = []; var _bump_mats: Array = []
## the heavy-phone fallback: tarmac, concrete, grass and verges lit per vertex (they're flat; only the shadows
## on them get softer)
func _vertex_lit() -> void:
	if _vlit: return
	_vlit = true
	var shs: Array = []
	if _road_mat is ShaderMaterial: shs.append([(_road_mat as ShaderMaterial).shader, "render_mode diffuse_burley,"])
	if _gshader: shs.append([_gshader, "render_mode diffuse_lambert_wrap,"])
	if _verge_sh: shs.append([_verge_sh, "render_mode diffuse_lambert_wrap,"])
	for e in shs:
		var sh: Shader = e[0]
		if not sh.code.contains("vertex_lighting"): sh.code = sh.code.replace(e[1], "render_mode vertex_lighting, " + String(e[1]).trim_prefix("render_mode "))

# (no dynamic resolution: changing the 3D resolution mid-race reallocates the render buffers, a visible hitch,
# and the picture pumps between sharp and soft. The 3D resolution is fixed for the whole race.)

## Side-by-side assist: with thumb steering it's hard to hold a precise line next to another car, so a small
## unintended drift into a car alongside is held off - the steering toward it is eased and the sideways drift
## cushioned - and you keep your line through the corner. It never stops a deliberate move: steering firmly
## toward the other car for a moment, or closing on it fast, and contact happens as normal.
var test_gas := false
var pits: Pits = null                       # oval races: fuel, tyres, pit road
var floodlit := false
var _road_mat: Material; var _dim := 1.0; var _gmul := 1.0
var test_pedal := Vector2(-1, 0)   # tester: x = throttle, y = brake, set from outside each frame (x < 0: off)
var p_prof: Array = []   # oval: the player's car's corner speed per groove, per sample
var test_steer := 99.0          # tester: a fixed steering input instead of the touch controls (99 = off)
var assist_on := 0.0            # how hard the assist is working right now (0..1), for the HUD and tests
var _toward_t := 0.0            # how long you've been steering firmly toward the car alongside
var assist_events := 0
var spotter: Spotter = null
## Ovals: you drive a lane, not a steering wheel. The car holds its lane round the banking by itself; a flick of
## the stick left or right moves it over a lane (hold it to keep going). Moving into a lane that isn't clear is on
## you - the spotter on the HUD calls "car left / car right". After a spin or a big hit the wheel is yours again
## until the car is pointing down the road.
var test_noassist := false
var p_gas := false; var p_brk := false
var p_lane := -1; var p_lane_lat := 0.0; var _lane_armed := true; var _lane_hold := 0.0
func _lane_drive(P: Car, stick: float, dt: float) -> void:
	if P.idx < 0 or P.wrecked or P.finished or P.pit != 0: return
	var L := T.lanes(); var my_lat := T.lateral_at(P.idx, P.x, P.y)
	var thd := atan2(T.ty[P.idx], T.tx[P.idx])
	var lost: bool = P.spin_t > 0.0 or P.reverse or P.speed < 7.0 or absf(wrapf(P.hd - thd, -PI, PI)) > 0.9
	if p_lane < 0 or lost:
		p_lane = T.lane_near(my_lat); p_lane_lat = my_lat
		if lost: return   # the stick steers directly until the car's back on line
	# the stick slides you across the track - push further to move over quicker; let go and the car holds
	# that line round the banking. No snapping to lanes: you pick your own groove
	var st := 0.0
	if absf(stick) > 0.1: st = signf(stick) * pow((absf(stick) - 0.1) / 0.9, 1.4)
	var lim_l := T.hw - 1.3
	p_lane_lat = clampf(p_lane_lat + st * 6.5 * dt, -lim_l, lim_l)
	# if the car is pushed off its line (contact, a slide) the line comes to where the car is
	if absf(p_lane_lat - my_lat) > 2.5: p_lane_lat = move_toward(p_lane_lat, my_lat, 4.0 * dt)
	# coming in to pit: the car works its way down to the inside for the entry by itself (a push the other way
	# overrides it, and it won't move down onto a car that's alongside)
	if pits != null and P.pit_req and P.pit_ahead < 300.0:
		var want := float(T.turn_sg) * (T.hw * 0.5 if P.pit_ahead > 80.0 else T.hw - 2.4)
		var dir := signf(want - p_lane_lat)
		if absf(want - p_lane_lat) > 0.15 and st * dir > -0.2 and _side_clear(P, my_lat, dir):
			p_lane_lat = move_toward(p_lane_lat, want, 3.4 * dt)
	p_lane = T.lane_near(p_lane_lat); P.lane_tgt = p_lane_lat
	# (no corner assist: carrying too much speed for your height on the banking slides you up the track - it's
	# your throttle and brake that keep you in your groove)
	P.steer_in = AIDriver.lane_steer(P, T, p_lane_lat)

## nobody alongside on that side (within a car's width of room)
func _side_clear(P: Car, my_lat: float, dir: float) -> bool:
	var f := Vector2(T.tx[P.idx], T.ty[P.idx])
	for o in cars:
		if o == P or o.towed or o.pit != 0 or o.idx < 0: continue
		var al := Vector2(o.x - P.x, o.y - P.y).dot(f)
		var dl: float = (o.lat_now - my_lat) * dir
		if absf(al) < 6.0 and dl > 0.5 and dl < 3.6: return false
	return true

func _side_assist(P: Car, dt: float) -> void:
	assist_on = 0.0
	if not Save.S.opt.get("sideassist", true) or P.wrecked or P.reverse or time < 0: _toward_t = 0.0; return
	var f := Vector2(cos(P.hd), sin(P.hd)); var n := Vector2(-f.y, f.x)
	var best = null; var bgap := 9.0; var bside := 0.0
	for o in cars:
		if o == P or o.wrecked or o.retired: continue
		var rel := Vector2(o.x - P.x, o.y - P.y)
		var al := rel.dot(f); var lat := rel.dot(n)
		if absf(al) > P.L2 + float(o.L2) + 0.5: continue          # not alongside
		var gap: float = absf(lat) - (P.W2 + o.W2)
		if gap < -0.4 or gap > 0.9: continue
		if gap < bgap: bgap = gap; best = o; bside = signf(lat)
	if best == null: _toward_t = 0.0; return
	var o: Car = best
	var toward := P.steer_in * bside                        # > 0: steering toward the other car
	_toward_t = _toward_t + dt if toward > 0.45 else maxf(0.0, _toward_t - dt * 2.0)
	if _toward_t > 0.2: return                              # a deliberate move: your call
	var rv := Vector2(o.vx - P.vx, o.vy - P.vy); var closing := -rv.dot(n) * bside   # > 0: the gap is shrinking
	if closing > 3.0: return                                # coming together too fast to hold apart
	var k := 1.0 - smoothstep(0.0, 0.9, bgap)
	if k <= 0.0: return
	assist_on = k
	# ease the steering toward them (the closer, the more), so you hold your line
	# a light touch: it only takes the edge off a small steer toward them and softens a slow drift - it never
	# shoves either car (that felt like an invisible wall)
	if toward > 0.0: P.steer_in -= bside * toward * k * 0.6
	if closing > 0.0:
		var cut := closing * minf(1.0, dt * 6.0) * k * 0.3
		P.vx -= n.x * bside * cut; P.vy -= n.y * bside * cut
		assist_events += 1

## the rivals' half of the assist: a rival alongside you (or about to be) doesn't swing across into you - it eases
## its steering toward you and won't close the gap faster than a gentle squeeze
func _ai_give_room(dt: float) -> void:
	var P := player
	if P == null or not Save.S.opt.get("sideassist", true) or P.wrecked: return
	for o in cars:
		if o == P or o.wrecked or o.retired or o.is_player: continue
		var f := Vector2(cos(o.hd), sin(o.hd)); var n := Vector2(-f.y, f.x)
		var rel := Vector2(P.x - o.x, P.y - o.y)
		if absf(rel.dot(f)) > o.L2 + P.L2 + 1.5: continue
		var side := signf(rel.dot(n)); var gap: float = absf(rel.dot(n)) - (o.W2 + P.W2)
		if gap < -0.4 or gap > 2.0: continue
		var toward: float = o.steer_in * side
		var k := 1.0 - smoothstep(0.2, 2.0, gap)
		if toward > 0.0: o.steer_in -= side * toward * k * 0.8
		var closing := Vector2(P.vx - o.vx, P.vy - o.vy).dot(n) * -side   # > 0: this rival closing on you
		var allow := 0.8 + gap * 0.8                                       # a gentle squeeze at most
		if closing > allow:
			var cut := (closing - allow) * minf(1.0, dt * 8.0) * k * 0.6
			o.vx -= n.x * side * cut; o.vy -= n.y * side * cut

func _update(dt: float) -> void:
	var h := 1.0 / 120.0
	var inp: Dictionary = hud.read_input(dt)
	if test_gas: inp.gas = true
	var P := player
	P.steer_in = inp.steer if test_steer > 9.0 else test_steer
	var stage := T.kind == "rally"; var oval := T.kind == "oval"
	if not oval and not stage: _side_assist(P, dt)
	var fwd := P.fwd_speed
	if P.finished or P.retired:
		P.throttle = 0; P.brake = 0.4
	elif inp.brake and not inp.gas:
		if fwd > 0.8 and not P.reverse: P.brake = 1; P.throttle = 0
		else: P.reverse = true; P.throttle = 1; P.brake = 0
	elif inp.gas:
		if P.reverse and fwd < -0.6: P.brake = 1; P.throttle = 0
		else: P.reverse = false; P.throttle = 1; P.brake = 0
	else: P.throttle = 0; P.brake = 0
	# (after the pedals: the corner assist eases the throttle you're holding)
	if oval: _lane_drive(P, P.steer_in, dt)
	if test_pedal.x >= 0.0: P.throttle = test_pedal.x; P.brake = test_pedal.y
	# (your feet, for pit road: there the car's pedals are worked from these)
	p_gas = inp.gas if test_pedal.x < 0.0 else test_pedal.x > 0.5
	p_brk = (inp.brake and not inp.gas) if test_pedal.x < 0.0 else test_pedal.y > 0.5
	if pits != null and time >= 0: pits.frame(dt)
	if caution != null and time >= 0: caution.frame(dt)
	acc += dt
	var steps := 0
	var max_steps := 6 if Q.low else 10   # up to 50 ms of catch-up: a heavy crash frame no longer puts the race into slow motion
	while acc >= h and steps < max_steps:
		acc -= h; steps += 1; time += h
		var go := time >= 0
		var _t := Q.t()
		ai_tick += 1
		if go and (not Q.low or ai_tick % 2 == 0):
			# browser build: AI drivers think at 60 Hz (physics still runs at 120 Hz)
			var ah := h * (2.0 if Q.low else 1.0)
			for ai in ais:
				if caution == null or not caution.controls(ai.car): ai.update(ah, [ai.car] if stage else cars, time)
			if go and not stage and not oval: _ai_give_room(ah)
		if caution != null and go: caution.step(h)
		if pits != null and go:
			for c in cars:
				if c.pit != 0: pits.control(c, h)
		Q.add("ai", _t); _t = Q.t()
		if go and not stage and (not Q.low or ai_tick % 2 == 0): _tow(h * (2.0 if Q.low else 1.0))
		Q.add("tow", _t); _t = Q.t()
		for c in cars:
			c.px = c.x; c.py = c.y; c.phd = c.hd
			if not go:
				c.vx = 0; c.vy = 0; c.w = 0; continue
			if c.towed: continue
			c.step(h, T)
		Q.add("phys", _t); _t = Q.t()
		if go:
			for c in cars: c.cache_corners()
			if not stage:
				for a in cars.size():
					if cars[a].towed: continue
					for b in range(a + 1, cars.size()):
						if cars[b].towed: continue
						# (a car on pit road and one stranded off the racing surface beside it don't touch: a car that
						# spun down onto pit road was being rammed by every car coming in to stop)
						var A0: Car = cars[a]; var B0: Car = cars[b]
						if (A0.pit != 0) != (B0.pit != 0) and absf((B0 if A0.pit != 0 else A0).lat_now) > T.hw + 1.5: continue
						Car.car_collide(A0, B0)
			for c in cars:
				if not c.towed:
					Car.wall_collide(c, T, h)
					if pits != null: pits.wall_collide(c, h)
			if pacer != null and (caution == null or (not caution.is_on() and caution.cool < 0.0)): pacer.step(h, time, cars)
			_stats(h)
			for c in cars:
				if not c.towed: _track(c)
			if trial: _ghost_sample()
		Q.add("coll", _t)
	if steps >= max_steps: acc = 0
	var _te := Q.t()
	# effects
	for c in cars:
		if c.towed: continue
		if c.ghost:
			if c.collider: c.collider.global_transform = Transform3D(Basis(Vector3.UP, -c.hd), Vector3(c.x, 0, c.y))
			continue
		# a loose stage: every wheel throws a plume, more with speed and sliding
		if stage and c.speed > 7:
			var rate: float = dt * (6.0 + c.speed * 0.35 + c.slip * 20.0) * (0.6 if Q.low else 1.0)
			for wi in [2, 3]:
				if randf() < rate: fx.dust(c.wheels[wi].wx, c.wheels[wi].wy, c.vx, c.vy, c.speed > 20)
		var e: float = c.dmg.engine
		if e < 0.6 and randf() < (0.6 - e) * 2.2 * dt * 30: fx.puff(c.x + cos(c.hd) * c.L2 * 0.6, c.y + sin(c.hd) * c.L2 * 0.6, 1.1, e < 0.3, c.vx, c.vy)
		# steam off a cooking engine: white, from the bonnet
		if bank_on and c.rig is Dictionary and c.rig.has("mat") and c.idx >= 0:
			# how much the banking curves up ahead of this car (normal curvature of the bowl), for the headlight pools
			var bk := 0.5 * sin(absf(T.bank[c.idx])) * absf(T.curv[c.idx]) * 3.4
			if absf(bk - float(c.rig.bend)) > 0.0002 or (bk == 0.0 and float(c.rig.bend) != 0.0):
				c.rig.bend = bk; (c.rig.mat as ShaderMaterial).set_shader_parameter("bend", Vector4(bk, c.L2 + 0.15, 0.3 if absf(T.bank[c.idx]) > 0.02 else 0.0, 0.0))
		if c.steam > 0.05 and randf() < c.steam * dt * 40.0: fx.puff(c.x + cos(c.hd) * c.L2 * 0.55, c.y + sin(c.hd) * c.L2 * 0.55, 1.15, false, c.vx * 0.6, c.vy * 0.6)
		if c.oil_new > 0: c.oil_new = 0; _oil_draw()
		if Q.flag("thermdbg") and (c.is_player or c == cars[1]) and int(time * 60.0) % 300 == 0:
			print("  THERM t=%.0f %s tyre %.0f (x%.3f) eng %.0f cool %.2f e %.2f spd %.0f brake %.0f" % [time, c.name.substr(0, 5), c.tyre_t, c.tyre_tf(), c.eng_t, float(c.dmg.cool), float(c.dmg.engine), c.speed * 3.6, c.brake_t])
		if W.wet and c.speed > 6:
			for i in 4:
				if c.dmg.wheels[i].off: continue
				var Wh: Dictionary = c.wheels[i]; var nE: float = dt * c.speed * (0.35 if i < 2 else 1.1) * (0.5 if Q.low else 1.0)
				for k in int(nE + randf()): fx.spray_at(Wh.wx, Wh.wy, c.vx, c.vy, i >= 2 and c.speed > 22 and randf() < 0.3)
		for i in 4:
			var Wh: Dictionary = c.wheels[i]; var Dw: Dictionary = c.dmg.wheels[i]
			if Wh.grass and c.speed > 6 and randf() < dt * (26.0 if fx.dust_heavy else 9.0): fx.dust(Wh.wx, Wh.wy, c.vx, c.vy, fx.dust_heavy)
			elif Wh.gravel and c.speed > 3 and randf() < dt * 30: fx.dust(Wh.wx, Wh.wy, c.vx, c.vy, c.speed > 14)
			# (a mark starts at a real slide and carries on until the tyre has properly gripped again: no dashes; and
			# only round you - a mark laid a lap away is one nobody sees)
			var was_on: bool = Wh.skid_on
			Wh.skid_on = c.speed > 5 and (Wh.slip > (0.38 if was_on else 0.55)) and (c.is_player or Vector2(c.x - cx, c.y - cy).length() < 160.0)
			if Wh.skid_on:
				fx.skid(Wh, Wh.wx, Wh.wy, Dw.off, Wh.slip, _surf_y(c.idx, Wh.wx, Wh.wy) if bank_on else NAN)
				if Wh.slip > 0.75 and randf() < dt * 14: fx.puff(Wh.wx, Wh.wy, 0.4, false, c.vx, c.vy)
			elif was_on: fx.skid_end(Wh)
			if (Dw.off or (Dw.punct and c.speed > 10)) and c.speed > 3 and randf() < dt * (40 if Dw.off else 12): fx.spark(Wh.wx, Wh.wy, 0.1, 3 if Dw.off else 1, c.vx, c.vy)
		if c.collider: c.collider.global_transform = Transform3D(Basis(Vector3.UP, -c.hd), Vector3(c.x, 0, c.y))
	# riding the kerbs: a fast buzz through the camera and a tick in the hand
	kerb_on = 0
	if T.kind == "road" and P.speed > 8 and P.idx >= 0 and absf(T.curv[P.idx]) >= 1.0 / 75:
		var on := 0
		for i in 4:
			var Wh: Dictionary = P.wheels[i]; var lat := absf(T.lateral_at(P.idx, Wh.wx, Wh.wy))
			if lat > T.hw - 0.1 and lat < T.hw + 1.3: on += 1
		kerb_on = on
		if on > 0:
			fx.rumble(0.05 + 0.025 * on + P.speed * 0.0012)
			kerb_t -= dt
			if kerb_t <= 0.0: kerb_t = 0.09; Haptics.tick(6)
	Q.add("fxspawn", _te); _te = Q.t()
	fx.update(dt, Vector2(cx, cy))
	Q.add("fx", _te)
	if spotter != null: spotter.tick(dt)
	while P.events.size():
		var ev: Dictionary = P.events.pop_front()
		if ev.has("once"):
			if seen.has(ev.once): continue
			seen[ev.once] = true
		# (bits of bodywork go in a small line by the damage picture; only what changes how the car drives is called out)
		if spotter != null: spotter.event(ev)
		if ev.get("cos", false): hud.dmg_note(ev.msg); Haptics.pulse(1, 15); continue
		hud.toast(ev.msg, ev.lvl)
		if ev.lvl >= 2: Haptics.pulse(ev.lvl, 25)
	rumble_t -= dt
	if rumble_t <= 0 and P.speed > 6:
		var off: float = absf(T.lateral_at(P.idx, P.x, P.y))
		var kerb: bool = T.kind == "road" and off > T.hw - 1 and off < T.hw + 1.6 and absf(T.curv[P.idx]) > 1.0 / 75
		var grass := false; var hub := false
		for Wh in P.wheels: if Wh.grass or Wh.gravel: grass = true
		for Dw in P.dmg.wheels: if Dw.off: hub = true
		if kerb or grass or hub:
			Haptics.tick(8); rumble_t = 0.07 if hub else 0.11
		elif P.slip > 0.6:
			Haptics.tick(5); rumble_t = 0.18
	for c in cars: if not c.is_player: c.events.clear()
	_te = Q.t()
	Sound.update(self, dt)
	Q.add("snd", _te)
	if not done and (P.finished or P.wrecked):
		done = true; end_timer = (4.2 if P.exploded else 3.0) if P.wrecked else 2.5
		if trial: hud.banner("Wrecked" if P.wrecked else "Run complete · best " + D.fmt_time(run_best if run_best > 0 else null))
		else: hud.banner("Wrecked — DNF" if P.wrecked else "Finished · P%d" % (order().find(P) + 1))
	if done:
		end_timer -= dt
		# wrecked: the race isn't left - the field races on behind a card (race again / results / menu)
		if P.wrecked and not P.finished and not Q.flag("autoend"):
			if end_timer <= 0 and not hud.dnf_ui: hud.dnf_menu(true)
		elif end_timer <= 0: finish_race()
	hud.update_hud(self, dt)

func _track(c: Car) -> void:
	_track_inner(c)
	if c.idx >= 0: c.lat_now = T.lateral_at(c.idx, c.x, c.y)   # (read by everyone else this step)

func _track_inner(c: Car) -> void:
	var ni := T.nearest_idx(c.x, c.y, c.idx, 14)
	if (T.x[ni] - c.x) * (T.x[ni] - c.x) + (T.y[ni] - c.y) * (T.y[ni] - c.y) > 1400: ni = T.nearest_idx(c.x, c.y, -1, 0)
	if c.idx > T.N * 0.75 and ni < T.N * 0.25:
		c.laps += 1
		if c.is_player and c.laps >= 1:
			Sound.lap(); var lt := time - lap_start; lap_times.append(lt)
			# (a lap run under yellow says nothing about the player's pace)
			var dirty: bool = caution != null and caution.lap_dirty
			if caution != null: caution.lap_dirty = caution.is_on()
			if pacer != null and not dirty: pacer.lap_done(lt)
			if P_clean(c): clean_laps += 1
			if order().find(c) == 0: led_laps += 1
			_lap_hits = c.hits; _lap_off = 0.0
			if best == null or lt < best: best = lt
			if trial: _trial_lap(lt)
			elif c.laps < cfg.laps: hud.lap_sub = "last lap %s" % D.fmt_time(lt)   # (shown in the lap call-out, not a notice of its own)
		if c.is_player:
			lap_start = time
			if trial: _gh_cur = PackedFloat32Array(); _gh_next = 0.0; _gh_k = 0
		if c.laps >= 1:
			var lt2: float = time - car_lap_start.get(c, 0.0)
			if not field_best.has(c) or lt2 < field_best[c]: field_best[c] = lt2
		car_lap_start[c] = time
	elif c.idx < T.N * 0.25 and ni > T.N * 0.75: c.laps -= 1
	c.idx = ni; c.prog = c.laps * T.N + ni
	if not c.finished and c.laps >= cfg.laps:
		c.finished = true; c.finish_time = time
		if c.is_player and life and not c.retired and not c.wrecked: life.celebrate()

# ---------------- time trial: ghosts ----------------
func _setup_ghost() -> void:
	ghost_data = cfg.get("ghost", PackedFloat32Array())
	# the ghost: your best lap's car, see-through
	var spec := D.car_by_id(cfg.get("ghost_car", player.spec.id) if cfg.get("ghost_car", "") != "" else player.spec.id)
	var m: Dictionary = CarModel.get_model(spec)
	ghost_car = MeshInstance3D.new(); ghost_car.mesh = m.body
	var gm := StandardMaterial3D.new(); gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS; gm.albedo_color = Color(0.6, 0.88, 1.0, 0.45)
	gm.cull_mode = BaseMaterial3D.CULL_DISABLED
	ghost_car.material_override = gm; ghost_car.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	ghost_car.visible = false; add_child(ghost_car)

func _ghost_sample() -> void:
	var P := player
	if P.laps < 0 or P.finished: return
	var lt := time - lap_start
	while lt >= _gh_next:
		_gh_cur.append(P.x); _gh_cur.append(P.y); _gh_cur.append(P.hd); _gh_cur.append(float(P.idx))
		_gh_next += Trial.GHOST_DT
	# live gap to the ghost: your lap time now against the ghost's when it was at this point of the track
	var n := ghost_data.size() / 4
	if n > 10:
		while _gh_k < n - 1 and int(ghost_data[_gh_k * 4 + 3]) < P.idx and absf(ghost_data[_gh_k * 4 + 3] - P.idx) < T.N * 0.5: _gh_k += 1
		has_delta = _gh_k > 0 and _gh_k < n - 1
		if has_delta: delta = lt - _gh_k * Trial.GHOST_DT

func _trial_lap(lt: float) -> void:
	var pb := float(cfg.get("pb", 0.0))
	var tg: Array = cfg.get("targets", [])
	var line := "Lap %s" % D.fmt_time(lt)
	if run_best <= 0.0 or lt < run_best:
		run_best = lt; run_ghost = _gh_cur
	if pb <= 0.0 or lt < pb:
		line += " · new best!"
		cfg.pb = lt
		ghost_data = _gh_cur   # race this lap from now on
		Haptics.pulse(2, 40)
	else: line += " · +%.2f" % (lt - pb)
	if not tg.is_empty():
		var m := Trial.medal_of(lt, tg)
		if m > 0: line += " · " + Trial.MEDALS[m]
	# qualifying: where the best lap so far would put you on the grid
	if cfg.has("qtimes"):
		var gp := 1
		for qt in cfg.qtimes: if float(qt) < run_best: gp += 1
		line = "Lap %s · P%d on the grid" % [D.fmt_time(lt), gp]
	hud.toast(line, 0)

func _ghost_show() -> void:
	if ghost_car == null: return
	var P := player
	var n := ghost_data.size() / 4
	var lt := time - lap_start
	if n < 2 or P.laps < 0 or P.finished or lt < 0.0:
		ghost_car.visible = false; return
	var f := lt / Trial.GHOST_DT; var i := int(f)
	if i >= n - 1:
		ghost_car.visible = false; return
	var a := f - i
	var gx := lerpf(ghost_data[i * 4], ghost_data[i * 4 + 4], a); var gy := lerpf(ghost_data[i * 4 + 1], ghost_data[i * 4 + 5], a)
	var gh := ghost_data[i * 4 + 2] + wrapf(ghost_data[i * 4 + 6] - ghost_data[i * 4 + 2], -PI, PI) * a
	ghost_car.visible = true
	ghost_car.transform = Transform3D(Basis(Vector3.UP, -gh), Vector3(gx, 0.0, gy))

func order() -> Array:
	var o := cars.duplicate()
	o.sort_custom(func(a: Car, b: Car) -> bool:
		var ka := 2 if (a.retired or a.wrecked) else (0 if a.finished else 1); var kb := 2 if (b.retired or b.wrecked) else (0 if b.finished else 1)
		if ka != kb: return ka < kb
		if ka == 0: return a.finish_time < b.finish_time
		return a.prog > b.prog)
	return o

## the wake: a flowing band of air from the car ahead back to the player's car while it's in a tow
var trail: MeshInstance3D
static var wake_style := 9
const WAKE_NAMES := ["", "Chevrons", "Air ribbons", "Heat shimmer", "Particles", "Vacuum cone", "Neon lanes", "Comic whoosh", "Tether beam", "Airflow"]
const WAKE_W := [0.0, 1.7, 2.4, 1.9, 2.0, 2.6, 2.0, 2.6, 1.6, 2.6]
## where each car has been (newest first, a point every half metre): the leader's wake is laid along this path, so
## it stays in the air where the car went instead of swinging round with every steering input
var paths := {}
func _record_paths() -> void:
	for c in cars:
		var pa: PackedVector2Array = paths.get(c, PackedVector2Array())
		var p := Vector2(c.ix, c.iy)
		if pa.is_empty() or pa[0].distance_to(p) > 8.0: pa = PackedVector2Array([p])
		elif pa[0].distance_to(p) >= 0.5:
			pa.insert(0, p)
			if pa.size() > 90: pa.resize(90)
		paths[c] = pa

func _trail() -> void:
	if player == null: return
	_record_paths()
	if trail == null:
		if not OS.get_cmdline_user_args().has("--wakes"): wake_style = clampi(int(Save.S.get("wake", 9)), 1, 9)
		trail = MeshInstance3D.new(); trail.mesh = ImmediateMesh.new()
		var m := ShaderMaterial.new(); m.shader = preload("res://shaders/wake.gdshader"); m.render_priority = 2
		trail.material_override = m; trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(trail)
	var src = player.tow_src
	var a := smoothstep(0.08, 0.4, player.tow)
	trail.visible = a > 0.01 and src != null
	if not trail.visible: return
	# the wake is the air the leader has just pushed aside: it is laid along the path the leader actually drove
	# (it hangs in the air where the car went, drifting back), from just ahead of its nose back past the follower
	var o: Car = src
	var f0 := Vector2(cos(o.hd), sin(o.hd))
	var pts := PackedVector2Array([Vector2(o.ix, o.iy) + f0 * (o.L2 + 1.5), Vector2(o.ix, o.iy) + f0 * o.L2])
	var hist: PackedVector2Array = paths.get(o, PackedVector2Array())
	pts.append(Vector2(o.ix, o.iy))
	for k in range(1, hist.size()): pts.append(hist[k])
	# not much history yet (just started, or respawned): continue straight back along its heading
	var back := pts[pts.size() - 1]; var bd := -f0
	if pts.size() >= 4: bd = (pts[pts.size() - 1] - pts[pts.size() - 2]).normalized()
	for k in 8: pts.append(back + bd * (k + 1) * 6.0)
	# arc length along it; find where the follower is (nearest point) to size the wake
	var S := PackedFloat32Array([0.0])
	for k in range(1, pts.size()): S.append(S[k - 1] + pts[k].distance_to(pts[k - 1]))
	var me := Vector2(player.ix, player.iy); var best := 1e9; var fs := 0.0; var fy := 0.0
	for k in range(1, pts.size()):
		var a0 := pts[k - 1]; var b0 := pts[k]; var dd := b0 - a0; var l2 := maxf(dd.length_squared(), 1e-6)
		var t := clampf((me - a0).dot(dd) / l2, 0.0, 1.0); var q := a0 + dd * t; var dist := me.distance_to(q)
		if dist < best:
			best = dist; fs = S[k - 1] + sqrt(l2) * t
			var n := Vector2(-dd.y, dd.x).normalized(); fy = (me - q).dot(n)
	var fol_x := fs - player.L2                 # follower's nose, metres back along the wake
	var ln := minf(S[S.size() - 1], maxf(fs + player.L2 + 5.0, o.L2 * 2.0 + 10.0))
	if ln < 4.0: trail.visible = false; return
	var wd := 4.6 if wake_style == 9 else float(WAKE_W[wake_style])
	var im: ImmediateMesh = trail.mesh; im.clear_surfaces(); im.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
	for k in pts.size():
		if k > 0 and S[k - 1] >= ln: break
		var tg := (pts[mini(k + 1, pts.size() - 1)] - pts[maxi(k - 1, 0)]).normalized()
		var n := Vector2(tg.y, -tg.x)
		var u := 1.0 - minf(S[k], ln) / ln
		var l := pts[k] - n * wd * 0.5; var r := pts[k] + n * wd * 0.5
		# (on the surface: through a banked turn the track is metres up, and a flat ribbon would be under it)
		im.surface_set_uv(Vector2(u, 0.0)); im.surface_add_vertex(Vector3(l.x, T.h_at(l.x, l.y) + 0.42, l.y))
		im.surface_set_uv(Vector2(u, 1.0)); im.surface_add_vertex(Vector3(r.x, T.h_at(r.x, r.y) + 0.42, r.y))
	im.surface_end()
	trail.transform = Transform3D.IDENTITY
	var mat: ShaderMaterial = trail.material_override
	mat.set_shader_parameter("strength", a * 0.75); mat.set_shader_parameter("len", ln)
	mat.set_shader_parameter("lead_x", 1.5); mat.set_shader_parameter("lead_len", o.L2 * 2.0); mat.set_shader_parameter("lead_hw", o.W2)
	mat.set_shader_parameter("fol_x", fol_x); mat.set_shader_parameter("fol_len", player.L2 * 2.0); mat.set_shader_parameter("fol_y", -fy)
	mat.set_shader_parameter("style", wake_style); mat.set_shader_parameter("width", wd)

## wind streaks rushing past the player's car while it's in a tow
var streaks: Array = []; var _streak_mat: StandardMaterial3D
func _streaks(dt: float) -> void:
	if player == null: return
	if streaks.is_empty():
		_streak_mat = StandardMaterial3D.new(); _streak_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_streak_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		# little soft cloud puffs (not hard lines) slipping past the car
		_streak_mat.albedo_texture = _cloud_tex(); _streak_mat.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		_streak_mat.cull_mode = BaseMaterial3D.CULL_DISABLED; _streak_mat.disable_fog = true
		for k in 14:
			var m := MeshInstance3D.new(); var q := QuadMesh.new(); var ps := randf_range(0.8, 1.3); q.size = Vector2(ps * 1.6, ps); m.mesh = q; m.material_override = _streak_mat
			m.rotation.x = -PI / 2; m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			var sd := -1.0 if k % 2 == 0 else 1.0
			m.position = Vector3(randf_range(-4.0, 3.0), randf_range(0.25, 1.4), sd * (player.W2 + randf_range(0.15, 1.1)) if k < 12 else 0.0)
			if k >= 12: m.position.y = player.top_y + 0.25
			m.set_meta("v", randf_range(0.7, 1.2)); m.set_meta("sd", sd)
			player.root.add_child(m); streaks.append(m)
	var a := smoothstep(0.15, 0.6, player.tow)
	_streak_mat.albedo_color = Color(1, 1, 1, 0.75 * a)
	for m: MeshInstance3D in streaks:
		m.visible = a > 0.01
		if not m.visible: continue
		m.position.x -= player.speed * 0.3 * float(m.get_meta("v")) * dt
		if m.position.x < -player.L2 - 3.0:
			m.position.x = player.L2 + randf_range(0.5, 3.0); m.position.y = randf_range(0.25, 1.2)
			m.position.z = float(m.get_meta("sd")) * (player.W2 + randf_range(0.2, 0.8))

## a little soft cloud (three round lobes, a faint shade underneath) for the slipstream puffs
static var _cloud: ImageTexture
static func _cloud_tex() -> ImageTexture:
	if _cloud: return _cloud
	var n := 96; var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
	var lobes := [[Vector2(-0.38, 0.12), 0.42], [Vector2(0.05, -0.12), 0.52], [Vector2(0.42, 0.14), 0.38]]
	for y in n:
		for x in n:
			var q := Vector2((x + 0.5) / n * 2.0 - 1.0, (y + 0.5) / n * 2.0 - 1.0)
			var d := 1e9
			for L in lobes: d = minf(d, (q - (L[0] as Vector2)).length() - float(L[1]))
			var a := 1.0 - smoothstep(-0.12, 0.04, d)
			var sh := lerpf(1.0, 0.82, smoothstep(-0.1, 0.45, q.y))
			img.set_pixel(x, y, Color(sh, sh, minf(1.0, sh * 1.04), a))
	img.generate_mipmaps(); _cloud = ImageTexture.create_from_image(img)
	return _cloud

## Every building, tree, sign and stand type gets its shaders compiled the first time it's drawn - in the
## browser that's a stall, and it used to happen as each one first scrolled into view on the opening lap.
## A small hidden view looks down on the whole circuit for the first couple of frames, so everything is
## drawn (and compiled) once while the grid is still waiting for the lights.
func _warm_world() -> void:
	var b := T.bounds
	var sv := SubViewport.new(); sv.size = Vector2i(96, 64); sv.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	sv.msaa_3d = get_viewport().msaa_3d
	var cam := Camera3D.new(); cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	cam.size = maxf(b.size.x, b.size.y) + 120.0; cam.far = 2000.0
	cam.position = Vector3(b.get_center().x, 400.0, b.get_center().y + 1.0)
	sv.add_child(cam); add_child(sv)
	cam.look_at(Vector3(b.get_center().x, 0, b.get_center().y), Vector3.UP); cam.current = true
	for k in 3: await get_tree().process_frame
	sv.queue_free()

## Shaders compile the first time something using them is drawn, and in the browser that stalls the frame for a
## moment. Everything that only shows up mid-race (the slipstream wake and wind streaks, a broken lamp's own
## material) is drawn, invisibly, during the first frames on the grid, so the compile happens before the start.
var _warm := 4; var _warm_nodes: Array = []
func _prewarm() -> void:
	_warm -= 1
	var on := _warm > 0
	if trail:
		trail.visible = on
		if on:
			trail.transform = Transform3D(Basis.from_scale(Vector3(0.01, 0.01, 0.01)), Vector3(player.ix, 0.45, player.iy))
			(trail.material_override as ShaderMaterial).set_shader_parameter("strength", 0.0)
	if _streak_mat:
		if on: _streak_mat.albedo_color = Color(1, 1, 1, 0)
		for m: MeshInstance3D in streaks: m.visible = on
	if _warm_nodes.is_empty() and on:
		var mats: Array = player.lamp_mats.values().slice(0, 1)
		mats.append(fx.get_scorch_mat())   # the burnt patch a blown-up car leaves
		mats.append(fx.skid_mat)           # tyre marks
		if pits != null and pits.guide_mat != null: mats.append(pits.guide_mat)   # the lit way into pit road
		# a burnt-out car's shell (its own shader, with see-through window holes)
		var hm := (player.mat_body.duplicate() as ShaderMaterial) if player.mat_body else ShaderMaterial.new()
		hm.shader = Car.holes_shader(); hm.set_shader_parameter("burnt", 1.0); mats.append(hm)
		for m in mats:
			var q := MeshInstance3D.new(); var qm := QuadMesh.new(); qm.size = Vector2(0.001, 0.001); q.mesh = qm
			q.material_override = m; q.position = Vector3(0, 0, -2); q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			camera.add_child(q); _warm_nodes.append(q)
	if not on:
		for q in _warm_nodes: q.queue_free()
		_warm_nodes.clear()

func _draw(dt: float) -> void:
	_start_lights(); _trail()   # (no puffs or streaks around the car: only the wake between the two cars)
	if trial: _ghost_show()
	if _warm > 0: _prewarm()
	var alpha := 1.0 if paused else clampf(acc / (1.0 / 120.0), 0, 1)
	var _tr := Q.t()
	# cars out of the camera's view only get moved (lamps, wheels, body roll and damage catch up when they're seen)
	var cam3 := get_viewport().get_camera_3d()
	if caution != null and caution.pc != null:
		caution.pc.lite = false; caution.pc.render(alpha)
	for c in cars:
		c.lite = cam3 != null and not c.is_player and not cam3.is_position_in_frustum(Vector3(c.x, c.vis_y + 0.6, c.y)) and Vector2(c.x - player.x, c.y - player.y).length() > 25.0
		c.render(alpha)
	if blobs:
		var mm := blobs.multimesh
		for i in cars.size():
			var c: Car = cars[i]
			var h: float = c.phd + wrapf(c.hd - c.phd, -PI, PI) * alpha
			mm.set_instance_transform(i, Transform3D(Basis(Quaternion(Vector3.UP, c.vis_up)) * Basis(Vector3.UP, -h) * Basis.from_scale(Vector3(c.blob_size.x, 1, c.blob_size.y) * (0.0 if c.ghost or c.towed else 1.0)), Vector3(c.ix, 0.04 + c.vis_y, c.iy)))
	Q.add("carrender", _tr)
	var P := player
	# the camera pulls back as the speed builds (more road ahead, and the ground rushes by faster)
	var spd_k := smoothstep(8.0, 62.0, maxf(0.0, P.fwd_speed))
	zoom_k += (1.0 + 0.12 * spd_k - zoom_k) * minf(1.0, dt * 0.6)   # slow and gentle, so it never 'breathes'
	var Z: float = [40.0, 50.0, 64.0][zoom] * zoom_k * cam_mul
	# Steady camera: locked to the car, never rotating. No look-ahead swing into corners, no velocity lead, no
	# corner lean - turning the wheel moves only the world under the car, not the view (it made people dizzy).
	cx = P.ix; cy = P.iy; look_x = 0.0; look_y = 0.0; cvx = 0.0; cvy = 0.0
	var sh := fx.shake if Save.S.opt.get("shake", true) else 0.0
	var tt := Time.get_ticks_msec() / 1000.0
	var jx := sin(tt * 47) * sh * 0.5; var jy := sin(tt * 39 + 1.3) * sh * 0.5   # crash shake only
	cam_h = lerpf(cam_h, P.vis_y, minf(1.0, dt * 4.0))   # (up on an oval's banking, the camera rises with the car)
	camera.position = Vector3(cx + jx, Z * 0.9 + jy + cam_h, cy + Z * 0.5)
	camera.look_at(Vector3(cx, cam_h, cy), Vector3.UP)
	if life: life.tick(dt, P, cars, time)
	# (native: the Mobile renderer's depth fog is far denser for the same numbers - it greyed the whole track)
	var fk := 1.15 * (_nfog if _native_r else 1.0)
	env.fog_depth_begin = Z * W.fogK[0] * fk; env.fog_depth_end = Z * W.fogK[1] * fk
	sun.directional_shadow_max_distance = Z * 1.8; sun.directional_shadow_fade_start = 0.92
	if flood_lights.size():
		var near := towers.duplicate()
		near.sort_custom(func(a, b): return Vector2(a[0] - cx, a[1] - cy).length_squared() < Vector2(b[0] - cx, b[1] - cy).length_squared())
		for k in flood_lights.size():
			if k < near.size(): flood_lights[k].position = Vector3(near[k][0] * 0.7 + near[k][2] * 0.3, 13, near[k][1] * 0.7 + near[k][3] * 0.3)
		var cp := camera.global_position
		for k in flood_refl.size():
			if k >= near.size():
				flood_refl[k].visible = false; continue
			var H := 16.4; var f := cp.y / (cp.y + H)
			flood_refl[k].visible = true; flood_refl[k].global_position = Vector3(cp.x + (near[k][0] - cp.x) * f, 0.05, cp.z + (near[k][1] - cp.z) * f + 6)
	for m in mist:
		m[0].position.x += m[2] * dt; m[1].uv1_offset.x += dt * 0.004
	if fx.rain_mat:
		var f := fx.flash()
		if absf(f - last_flash) > 0.002 or (f == 0.0 and last_flash != 0.0):
			# only touch the sky when the flash changes: every sky change re-bakes its lighting
			last_flash = f; env.ambient_light_energy = base_amb * (1 + f * 6); sky_mat.set_shader_parameter("flash", f)

func pause() -> void:
	if not active or done: return
	paused = true; Sound.silence(); hud.pause_menu(true)

func resume() -> void:
	paused = false; hud.pause_menu(false)

func retire() -> void:
	player.retired = true; finish_race()

## slipstream: a car behind another - in its (wide) wake, pointing roughly the same way, within ~48 m - gets a tow
## that builds over a third of a second and fades over about half a second when it pulls out
## where o is relative to c: [along, sideways]. On an oval it's measured along the track and across it, so a draft
## line holds together round the turns (a straight line off the nose leaves the line within a few car lengths)
var _arc := {}
func _rel(c: Car, o: Car) -> Vector2:
	if T.kind == "oval" and _arc.has(c) and _arc.has(o):
		var lapm := T.N * T.ds
		return Vector2(wrapf(float(_arc[o]) - float(_arc[c]), -lapm / 2.0, lapm / 2.0), absf(o.lat_now - c.lat_now))
	var f := Vector2(cos(c.hd), sin(c.hd)); var d := Vector2(o.x - c.x, o.y - c.y)
	return Vector2(d.dot(f), absf(d.cross(f)))

## the oval version, in one pass over the pairs: every pair's gap along the track and across it is worked out
## once and used both ways (who's in whose wake, who's pushing whom, who's held off whom, who's in whose line)
## the oil patches on the track: dark glossy stains where a broken car's dropped its oil (they soak away in time)
var _oil_nodes: Array = []
## a road circuit at night: lamp posts along the barriers, each throwing a warm pool of light across the
## tarmac (drawn as soft additive light on the ground, so dozens cost one draw), heads glowing in the dark
func _night_lamps() -> void:
	var b := Geo.Builder.new(); var heads := Geo.Builder.new()
	var mm := MultiMesh.new(); mm.transform_format = MultiMesh.TRANSFORM_3D
	var q := QuadMesh.new(); q.size = Vector2(1, 1); q.orientation = PlaneMesh.FACE_Y; mm.mesh = q
	var spots := []
	var step := maxi(1, int(round(40.0 / T.ds)))
	var i := 0; var side := 1.0
	while i < T.N:
		# the outside of a bend gets the lamp (that's where the barrier is far from the line); on straights, alternate
		var k: float = T.curv[i]
		var sg := -signf(k) if absf(k) > 1.0 / 160.0 else side
		side = -side
		var wl: float = T.wall(i, sg)
		var lat := sg * clampf(wl - 1.0, T.hw + 2.5, T.hw + 6.0)
		var px: float = T.x[i] + T.nx[i] * lat; var py: float = T.y[i] + T.ny[i] * lat
		spots.append([px, py, i, sg, lat])
		var arm := -sg * 2.2   # the arm reaches out over the track
		var hx: float = px + T.nx[i] * arm; var hy: float = py + T.ny[i] * arm
		b.add(Geo.cylinder(0.12, 0.16, 8.0, 6), Color.html("3a3d48"), "t", Geo.M(px, 4.0, py))
		var ang := atan2(T.ny[i], T.nx[i])
		b.add(Geo.rbox(2.4, 0.12, 0.14), Color.html("3a3d48"), "t", Transform3D(Basis(Vector3.UP, -ang), Vector3((px + hx) * 0.5, 7.95, (py + hy) * 0.5)))
		heads.add(Geo.rbox(1.0, 0.18, 0.55), Color(3.0, 2.6, 2.0), "t", Transform3D(Basis(Vector3.UP, -ang), Vector3(hx, 7.85, hy)))
		i += step
	var posts := MeshInstance3D.new(); posts.mesh = b.build(); var pm := StandardMaterial3D.new(); pm.vertex_color_use_as_albedo = true; pm.roughness = 0.6
	posts.material_override = pm; add_child(posts)
	var hm := MeshInstance3D.new(); hm.mesh = heads.build(); var hmm := StandardMaterial3D.new(); hmm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; hmm.vertex_color_use_as_albedo = true
	hm.material_override = hmm; hm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(hm)
	mm.instance_count = spots.size()
	for n in spots.size():
		var sp: Array = spots[n]; var ii: int = sp[2]
		var pl: float = sp[3] * T.hw * 0.35
		var cxp: float = T.x[ii] + T.nx[ii] * pl; var cyp: float = T.y[ii] + T.ny[ii] * pl
		var ang := atan2(T.ty[ii], T.tx[ii])
		mm.set_instance_transform(n, Transform3D(Basis(Vector3.UP, -ang).scaled(Vector3(34.0, 1.0, 28.0)), Vector3(cxp, 0.05, cyp)))
	var pools := MultiMeshInstance3D.new(); pools.multimesh = mm
	var sh := Shader.new()
	sh.code = """shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;
uniform vec3 col : source_color = vec3(1.0, 0.82, 0.58);
uniform float k = 0.3;
void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float a = pow(clamp(1.0 - r, 0.0, 1.0), 1.4);
	ALBEDO = col * a * k;
}
"""
	var smat := ShaderMaterial.new(); smat.shader = sh; pools.material_override = smat
	pools.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; pools.custom_aabb = AABB(Vector3(-1e5, -10, -1e5), Vector3(2e5, 100, 2e5))
	add_child(pools)

func _oil_draw() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	var keep: Array = []
	for o in Car.oil:
		if (o as Vector4).w > now: keep.append(o)
	Car.oil = keep
	while _oil_nodes.size() < Car.oil.size():
		var mi := MeshInstance3D.new(); var pm := PlaneMesh.new(); pm.size = Vector2(1, 1); mi.mesh = pm
		var m := StandardMaterial3D.new(); m.albedo_texture = tx_("glow"); m.albedo_color = Color(0.02, 0.02, 0.025, 0.85)
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA; m.roughness = 0.08; m.metallic_specular = 0.9; m.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
		mi.material_override = m; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; add_child(mi); _oil_nodes.append(mi)
	for k in _oil_nodes.size():
		var mi: MeshInstance3D = _oil_nodes[k]
		if k >= Car.oil.size(): mi.visible = false; continue
		var o: Vector4 = Car.oil[k]
		mi.visible = true; mi.scale = Vector3(o.z * 2.4, 1, o.z * 2.0); mi.rotation.y = float(k) * 1.7
		mi.position = Vector3(o.x, (_surf_y(T.nearest_idx(o.x, o.y, 0, T.N), o.x, o.y) if bank_on else 0.0) + 0.04, o.y)

func _tow_oval(h: float) -> void:
	var n := cars.size(); var lapm := T.N * T.ds
	var A := PackedFloat32Array(); A.resize(n); var LT := PackedFloat32Array(); LT.resize(n)
	var ok := PackedByteArray(); ok.resize(n)
	var tg := PackedFloat32Array(); tg.resize(n); var srci := PackedInt32Array(); srci.resize(n)
	var ab := PackedFloat32Array(); ab.resize(n)
	var aheadi := PackedInt32Array(); aheadi.resize(n); var aheadd := PackedFloat32Array(); aheadd.resize(n)
	var tgt := PackedFloat32Array(); tgt.resize(n)
	for i in n:
		var c: Car = cars[i]
		srci[i] = -1; aheadi[i] = -1; aheadd[i] = 1e9
		ok[i] = 1 if (c.idx >= 0 and not c.wrecked) else 0
		if ok[i] == 1: A[i] = c.idx * T.ds + (c.x - T.x[c.idx]) * T.tx[c.idx] + (c.y - T.y[c.idx]) * T.ty[c.idx]; LT[i] = c.lat_now
		c.push_k = move_toward(c.push_k, 0.0, h * 2.0); c.aero_brake = 0.0
	var sdr := PackedFloat32Array(); sdr.resize(n)
	for i in n:
		if ok[i] == 0: continue
		var ci: Car = cars[i]
		for j in range(i + 1, n):
			if ok[j] == 0: continue
			var d := wrapf(A[j] - A[i], -lapm / 2.0, lapm / 2.0)
			if absf(d) > 62.0: continue
			var lat := absf(LT[j] - LT[i])
			# side by side (overlapping, a groove apart): the air between the two cars is disturbed and both
			# lose speed - the side draft. Running alone up front with a line coming alongside costs you
			if absf(d) < 5.0 and lat > 1.6 and lat < 5.0:
				var k2 := (1.0 - absf(d) / 5.0) * (1.0 - (lat - 1.6) / 3.4)
				# (the side draft holds back the car being caught more than the one coming: the car alongside and
				# a touch behind pulls the air off its quarter - how a run on the outside gets by)
				var fw := j if d > 0.0 else i; var bk := i if d > 0.0 else j
				sdr[fw] = maxf(sdr[fw], k2); sdr[bk] = maxf(sdr[bk], k2 * 0.35)
			if absf(d) < 3.0 or lat > 3.0: continue
			var cj: Car = cars[j]
			# c = the car behind, o = the one ahead
			var bi := i if d > 0.0 else j; var oi := j if d > 0.0 else i
			var c: Car = ci if d > 0.0 else cj; var o: Car = cj if d > 0.0 else ci
			var along := absf(d)
			# wake (tow)
			if not c.finished and c.speed > 14.0 and o.speed >= 12.0:
				var wake := 1.7 + along * 0.015
				if lat <= wake:
					var v := (1.0 - smoothstep(14.0, 62.0, along)) * (1.0 - smoothstep(0.6 * wake, wake, lat))
					if v > tg[bi]: tg[bi] = v; srci[bi] = oi
			if along > 32.0 or lat > 2.1 or c.finished or c.speed < 10.0: continue
			# push for the car ahead; the car behind held off it by the air (not you: that's yours to judge)
			if along < 10.0: o.push_k = minf(1.0, o.push_k + h * 6.0)
			if c != player:
				var closing := c.fwd_speed - o.fwd_speed
				var okv := sqrt(2.0 * 3.0 * maxf(0.0, along - 5.2))
				if closing > okv: ab[bi] = maxf(ab[bi], clampf((closing - okv) * 2.5, 0.0, 7.0))
			# nose to tail in one line
			if along <= 14.0 and lat <= (2.6 if c.run_hold > 0.0 else 1.8) and c.speed >= 14.0 and not o.finished and along < aheadd[bi]:
				aheadd[bi] = along; aheadi[bi] = oi
	var size := PackedInt32Array(); size.resize(n)
	for i in n: size[i] = 1
	var head := PackedInt32Array(); head.resize(n)
	for i in n:
		var hd := i; var k := 0
		while aheadi[hd] >= 0 and k < n: hd = aheadi[hd]; k += 1
		head[i] = hd
		if hd != i: size[hd] += 1
	for i in n:
		var c: Car = cars[i]
		c.tow = move_toward(c.tow, tg[i], h * (3.0 if tg[i] > c.tow else 1.6))
		if srci[i] >= 0: c.tow_src = cars[srci[i]]
		elif c.tow <= 0.0: c.tow_src = null
		c.aero_brake = ab[i]
		c.train_head = cars[head[i]]; var L := size[head[i]]; c.train_n = L
		# Real aero: the car at the front punches the hole - it only gains a little from the car tucked under its
		# bumper and from the line behind it; the cars in the wake gain far more. So a train goes quicker than a
		# lone car, its leader included, but every car behind has more speed than the leader and can use it: build
		# the run, pull out, pass on the momentum - even with only one car behind you, or none.
		var nL := float(mini(L, 8) - 1)
		var a := 0.0
		if head[i] == i and L > 1: a = 0.06 * c.push_k + 0.045 * nL                       # leading a line (a longer line is a faster line)
		else: a = 0.26 * c.tow + 0.05 * c.push_k + (0.03 * nL if L > 1 else 0.0)        # in someone's wake
		a -= 0.16 * sdr[i]
		tgt[i] = a
	# The pack's wake reaches a long way back: a car (or a line) dropped behind the group in front still runs in
	# the air it's dragging along, and comes back up to it - at the group's own pace and a bit more, not at a lone
	# car's. Not off cars a lap down (that'd tow the leader away from the field), and nothing for whoever's in front.
	var base := tgt.duplicate()
	for c0: Car in cars: c0.catch_k = 0.0
	for i in n:
		if ok[i] == 0: continue
		var c: Car = cars[i]
		if c.finished or c.pit != 0 or c.speed < 14.0: continue
		# the nearest car ahead on the road (a lap down doesn't count), and the pace of the group it's in: the
		# best any car within a few lengths of it is getting from the air (their own air - not any catch-up)
		var gs := PackedFloat32Array(); gs.resize(n)
		var bg := 1e9
		for j in n:
			gs[j] = -1.0
			if j == i or ok[j] == 0: continue
			var o: Car = cars[j]
			if o.pit != 0 or o.finished or o.wrecked: continue
			var g := float(o.prog - c.prog) * T.ds + (A[j] - float(o.idx) * T.ds) - (A[i] - float(c.idx) * T.ds)
			gs[j] = g
			if g > 20.0 and g < bg: bg = g
		if bg > 650.0: continue
		# (the quickest air anyone up the road within reach is getting: a straggler behind a straggler still homes
		# in on the pack, not on the lone car just ahead of it)
		var pace := 0.0
		for j in n:
			if gs[j] >= bg and gs[j] <= 650.0: pace = maxf(pace, base[j])
		var w := smoothstep(20.0, 70.0, bg) * (1.0 - smoothstep(480.0, 650.0, bg))
		tgt[i] = maxf(base[i], lerpf(base[i], minf(0.44, pace + 0.08), w))
		c.catch_k = tgt[i] - base[i]
	for i in n:
		var c: Car = cars[i]
		var a := tgt[i]
		c.run_hold = maxf(0.0, c.run_hold - h)
		# (builds quickly, goes slowly: pull out of a line and you carry its speed for a moment - the slingshot)
		# (a run carries: the tow bleeds away over a couple of seconds once you pull out, not in one)
		c.aero_k = move_toward(c.aero_k, clampf(a, -0.08, 0.48), h * (1.2 if a > c.aero_k else (0.07 if c.run_hold > 0.0 else 0.18)))

func _tow(h: float) -> void:
	if T.kind == "oval": _tow_oval(h); return
	_arc.clear()
	if T.kind == "oval":
		for c: Car in cars:
			if c.idx >= 0: _arc[c] = c.idx * T.ds + (c.x - T.x[c.idx]) * T.tx[c.idx] + (c.y - T.y[c.idx]) * T.ty[c.idx]
	for c: Car in cars:
		var tgt := 0.0; var src = null
		if not (c.wrecked or c.finished) and c.speed > 14.0:
			for o: Car in cars:
				if o == c or o.wrecked or o.speed < 12.0: continue
				var rl := _rel(c, o); var along := rl.x
				# a generous wake: wide (about a car width either side close up, wider further back), long, and
				# forgiving of a slightly different line; full strength across most of its width
				if along < 3.0 or along > (62.0 if T.kind == "oval" else 48.0): continue
				if T.kind != "oval" and cos(o.hd - c.hd) < 0.8: continue
				var lat := rl.y; var wake := (1.7 + along * 0.015) if T.kind == "oval" else (2.2 + along * 0.05)
				if lat > wake: continue
				var v := (1.0 - smoothstep(14.0, 62.0 if T.kind == "oval" else 48.0, along)) * (1.0 - smoothstep(0.6 * wake, wake, lat))
				if v > tgt: tgt = v; src = o
		# builds quickly, and fades gently when you drift out of it (a quick wiggle doesn't lose it)
		c.tow = move_toward(c.tow, tgt, h * (3.0 if tgt > c.tow else 1.6))
		if src != null: c.tow_src = src
		elif c.tow <= 0.0: c.tow_src = null
	if T.kind != "oval": return
	# pack racing: the car in front of a tight follower gets a push (cleaner air off its tail), and a car closing fast
	# on the one ahead in its lane is held off by that car's wake - a draft line runs nose to tail without piling in
	for c: Car in cars:
		c.push_k = move_toward(c.push_k, 0.0, h * 2.0); c.aero_brake = 0.0
	for c: Car in cars:
		if c.wrecked or c.finished or c.speed < 10.0: continue
		for o: Car in cars:
			if o == c or o.wrecked: continue
			var rl := _rel(c, o); var along := rl.x
			if along < 3.0 or along > 32.0 or rl.y > 2.1: continue
			if along < 10.0: o.push_k = minf(1.0, o.push_k + h * 6.0)
			if c == player: continue   # (no automatic slowing for you: closing on a car is yours to judge)
			# the air coming off the car ahead holds you off it: you can close up to its bumper, gently
			var closing := c.fwd_speed - o.fwd_speed
			var ok := sqrt(2.0 * 3.0 * maxf(0.0, along - 5.2))
			if closing > ok: c.aero_brake = maxf(c.aero_brake, clampf((closing - ok) * 2.5, 0.0, 7.0))
	# trains: cars running nose to tail punch one hole in the air together - the longer the line, the faster every
	# car in it goes (the leader too, pushed along by the line behind). Each car's share of drag saved:
	# its own draft, the push from a car tucked in behind, and a little more for every car in its train.
	var ahead := {}
	for c: Car in cars:
		if c.wrecked or c.finished or c.speed < 14.0: continue
		var best := 1e9
		for o: Car in cars:
			if o == c or o.wrecked or o.finished: continue
			var rl := _rel(c, o); var along := rl.x
			if along < 3.0 or along > 14.0 or rl.y > 1.8: continue
			if along < best: best = along; ahead[c] = o
	var size := {}
	for c: Car in cars:
		# walk up the line to its head
		var hd: Car = c; var n := 0
		while ahead.has(hd) and n < cars.size(): hd = ahead[hd]; n += 1
		size[hd] = int(size.get(hd, 1)) + (1 if hd != c else 0)
		c.train_head = hd
	for c: Car in cars:
		var L := int(size.get(c.train_head, 1))
		c.train_n = L
		# (a car on its own is properly slow: a line of five is ~10% quicker down the straights than a lone car,
		# its leader included, and carries more through the turns - two cars working together beat one)
		var a := 0.22 * c.tow + 0.09 * c.push_k + 0.045 * float(mini(L, 8) - 1)
		c.aero_k = move_toward(c.aero_k, minf(0.46, a), h * 0.8)

## the player's fitted parts (what every rival in the race gets too)
func _player_up(grid: Array) -> Dictionary:
	for e in grid:
		if e.get("isPlayer", false): return (e.get("up", {}) as Dictionary).duplicate()
	return {}

## a ghost (time trial) keeps the parts it was recorded with
func ghost_up(e: Dictionary) -> bool:
	return e.get("ghost", false)

## the PIT button: come in next time past the pit entry (or call it off)
func pit_toggle() -> void:
	if pits == null or player == null or player.pit != 0 or player.finished: return
	player.pit_req = not player.pit_req
	hud.toast(("Pit this lap - %s" % pit_svc_name(player.pit_svc)) if player.pit_req else "Pit stop called off", 0)

func pit_set(svc: String) -> void:
	if player == null: return
	player.pit_svc = svc
	if player.pit_req: hud.toast("Pit this lap - %s" % pit_svc_name(svc), 0)

static func pit_svc_name(svc: String) -> String:
	return { "4": "four tyres + fuel", "2": "two tyres + fuel", "f": "fuel only" }.get(svc, "")

func P_clean(c: Car) -> bool:
	return c.hits == _lap_hits and _lap_off < 0.5

func _stats(h: float) -> void:
	var P := player
	if P.finished or P.retired or P.wrecked: return
	if P.surf_mu < 0.95: _lap_off += h
	_pos_t += h
	if _pos_t >= 0.25:
		_pos_t = 0.0
		var p := order().find(P) + 1
		if p < _last_pos and time > 2.0: overtakes += _last_pos - p
		_last_pos = p

## a rival hopelessly wedged off the track (a dozen tries at backing out, ~20 s) is lifted back onto the racing
## line a little up the road - never anywhere near the player's view, and only into a clear stretch
func _rescue(c: Car) -> bool:
	if c.is_player or c.wrecked or c.idx < 0 or player == null: return false
	if Vector2(c.x - player.x, c.y - player.y).length() < 160.0: return false
	var i := (c.idx + 3) % T.N
	var p := T.P(i, T.line[i])
	for o in cars:
		if o != c and Vector2(o.x - p.x, o.y - p.y).length() < 25.0: return false
	if Vector2(p.x - player.x, p.y - player.y).length() < 160.0: return false
	c.x = p.x; c.y = p.y; c.px = p.x; c.py = p.y; c.idx = i
	c.hd = atan2(T.ty[i], T.tx[i]); c.phd = c.hd
	c.vx = 0.0; c.vy = 0.0; c.w = 0.0; c.speed = 0.0
	return true

func finish_race() -> void:
	if not active: return
	var ord := order(); var res := []
	for k in ord.size():
		var c: Car = ord[k]
		var ft = c.finish_time if c.finished else null
		if T.kind == "rally" and not c.finished and not (c.wrecked or c.retired) and c.prog > 0 and time > 1.0:
			# a stage is against the clock: a rival still out there is given the time its pace so far would bring it home in
			var total := float(cfg.laps * T.N)
			ft = time * total / maxf(1.0, float(c.prog))
		res.append({ "name": c.name, "isPlayer": c.is_player, "carName": c.spec.name, "color": c.color, "dnf": c.wrecked or c.retired, "pos": k + 1, "time": ft })
	if T.kind == "rally":
		res.sort_custom(func(a, b2):
			if a.dnf != b2.dnf: return not a.dnf
			if a.time == null or b2.time == null: return a.time != null
			return a.time < b2.time)
		for k in res.size(): res[k].pos = k + 1
	var P := player
	var ppos := ord.find(P) + 1
	for r in res: if r.isPlayer: ppos = r.pos
	var out := { "results": res, "playerPos": ppos, "dnf": P.wrecked or P.retired, "best": best, "dmg": P.serialize_damage(), "report": Save.damage_report(P.dmg, P.spec) }
	var fastest := best != null
	for c in field_best:
		if c != P and best != null and field_best[c] < best: fastest = false
	var dsum := Car.summary(P.dmg)
	out.stats = { "grid": grid_pos, "pos": out.playerPos, "dnf": out.dnf, "overtakes": overtakes, "clean": clean_laps,
		"laps": maxi(0, P.laps), "fastest": fastest, "track": T.def.id, "weather": cfg.get("weather", "clear"), "time": cfg.get("time", "day"),
		"mode": cfg.get("mode", "quick"), "field": cars.size(), "dmg": (dsum.body + dsum.wheel + dsum.mech) / 3.0, "hits": P.hits, "led": led_laps, "perfect": perfect_stops }
	if trial: out.run_best = run_best; out.ghost = run_ghost
	active = false; Sound.stop_all()
	finished.emit(out)

## gantry start lights: red pods come on one by one during the countdown, all go green at the start, then off
var _pods_state := -2
func _start_lights() -> void:
	if start_pods.is_empty(): return
	var st := -1
	if time < 0: st = clampi(int(floor((time + 3.2) / 0.64)) + 1, 0, 5)
	elif time < 1.4: st = 6
	if st == _pods_state: return
	_pods_state = st
	for k in start_pods.size():
		var m: StandardMaterial3D = start_pods[k]
		if st == 6: m.emission = Color("2bff6a"); m.albedo_color = Color("2bff6a")
		elif st >= 0 and k < st: m.emission = Color("ff2333"); m.albedo_color = Color("ff2333")
		else: m.emission = Color.BLACK; m.albedo_color = Color(0.25, 0.05, 0.06)
