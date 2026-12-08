extends Node
## Settings > Performance test: an auto-driven race that switches parts of the scene off one at a time and times
## the frames on this device, then shows the results. One screenshot of that table says where the time goes on a
## phone this game can't otherwise be measured on.

const PHASES := [
	["Normal", []],
	["No outline pass", ["ink"]],
	["No cars drawn", ["cars"]],
	["No scenery", ["scen"]],
	["No HUD", ["hud"]],
	["3D at 60% res (test only)", ["res"]],
	["No fog, plain sky", ["sky"]],
	["Almost nothing drawn", ["ink", "cars", "scen", "hud"]],
]
const WARMUP := 5.0     # countdown + getting up to speed
const SECS := 6.0       # per phase; the first second of each is not counted

var main
var R: Race
var rows: Array = []
var _t0 := 0; var _last := 0
var _ft := PackedFloat32Array()
var _script_us := 0; var _n := 0
var _draws := 0
var _res0 := 1.0
var _sky := {}

func start(m) -> void:
	main = m
	var grid := []
	for k in 8: grid.append({ "name": D.DRIVERS[k], "carId": ["kestrel", "vale"][k % 2], "color": D.AI_COLORS[k], "up": {}, "skill": 0.9 })
	grid.insert(4, { "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null })
	await main._on_start({ "mode": "quick", "trackId": "harbour", "laps": 9, "grid": grid, "weather": "clear", "time": "day", "probe": true })
	R = main.race
	R.govern = false; R._set_quality(0)   # measure the full look
	R.ais.append(AIDriver.new(R.player, R.T, 0.92))   # hands off: the test drives
	main.hud.banner("Performance test · hands off")
	_res0 = get_viewport().scaling_3d_scale
	_run()

func _process(_dt: float) -> void:
	var us := Time.get_ticks_usec()
	if _last > 0: _ft.append((us - _last) / 1000.0)
	_last = us
	if R and is_instance_valid(R):
		_script_us += R.last_script_us + (main.hud.last_us if main.hud else 0); _n += 1
		_draws += RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME)

func _wait(s: float) -> void:
	await get_tree().create_timer(s, true, false, true).timeout

func _run() -> void:
	await _wait(WARMUP)
	main.hud.banner("")
	for ph in PHASES:
		_switch(ph[1])
		await _wait(1.0)
		_ft.clear(); _script_us = 0; _n = 0; _draws = 0
		await _wait(SECS - 1.0)
		rows.append(_summary(ph[0]))
		_switch([])
	_finish()

func _summary(name: String) -> Dictionary:
	var a := _ft.duplicate(); a.sort()
	var n := maxi(1, a.size()); var tot := 0.0
	for v in a: tot += v
	var slow := 0
	for v in a:
		if v > 20.0: slow += 1
	return { "name": name, "avg": tot / n, "p90": a[mini(n - 1, n * 9 / 10)] if a.size() > 0 else 0.0, "max": a[n - 1] if a.size() > 0 else 0.0,
		"slow": 100.0 * slow / n, "script": _script_us / 1000.0 / maxi(1, _n), "draws": _draws / maxi(1, _n) }

func _switch(off: Array) -> void:
	var ink := R.camera.get_node_or_null("Ink")
	if ink: ink.visible = not off.has("ink")
	for c in R.cars:
		if c.root: c.root.visible = not off.has("cars")
	if R.blobs: R.blobs.visible = not off.has("cars")
	for ch in R.get_children():
		if ch == R.fx or ch == R.blobs or ch == R.trail: continue
		if ch is MultiMeshInstance3D or (ch is MeshInstance3D and ch != R.trail): ch.visible = not off.has("scen")
	main.hud.visible = not off.has("hud")
	get_viewport().scaling_3d_scale = 0.6 if off.has("res") else _res0
	var e := R.env
	if off.has("sky"):
		if _sky.is_empty(): _sky = { "bg": e.background_mode, "fog": e.fog_enabled, "amb": e.ambient_light_source, "refl": e.reflected_light_source }
		e.background_mode = Environment.BG_COLOR; e.background_color = R.W.fog_col; e.fog_enabled = false
		e.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; e.ambient_light_color = R.W.sky_hor; e.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	elif not _sky.is_empty():
		e.background_mode = _sky.bg; e.fog_enabled = _sky.fog; e.ambient_light_source = _sky.amb; e.reflected_light_source = _sky.refl

func _finish() -> void:
	var info := {
		"build": Q.build_id(),
		"screen": "%dx%d @%.1fx" % [DisplayServer.window_get_size().x, DisplayServer.window_get_size().y, Q.dpr],
		"res3d": _res0, "perf": Q.perf,
		"gpu": RenderingServer.get_video_adapter_name(),
	}
	Sound.stop_all(); main._cleanup(); main._back_to_menu()
	get_viewport().scaling_3d_scale = _res0
	main.ui.perf_results(rows, info)
	queue_free()
