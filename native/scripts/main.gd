extends Node
## App root: showroom + menus, or a race + HUD.

var showroom: Node3D
var ui_layer: CanvasLayer; var ui
var race: Race; var hud_layer: CanvasLayer; var hud

func _ready() -> void:
	var targs := OS.get_cmdline_user_args()
	if OS.has_feature("web"):
		# browser test hook: index.html?t=--live=harbour,night,clear,25&t=--x (benchmarks in a real browser)
		var qs = JavaScriptBridge.eval("location.search", true)
		if qs is String and qs.contains("t=--"):
			targs = PackedStringArray()
			for part in (qs as String).trim_prefix("?").split("&"):
				if part.begins_with("t="): targs.append(part.substr(2).uri_decode())
	Q.argv = targs
	# browser: let requestAnimationFrame pace the game. Godot's own web frame limiter drops a frame whenever the
	# browser's callback arrives a hair early, which shows up as random stutter.
	Engine.max_fps = 0 if OS.has_feature("web") else 60
	Q.apply(get_viewport())
	Save.S.muted = false; Haptics.on = Save.S.get("haptics", true)
	Sound.music.call_deferred("menu")
	showroom = preload("res://scripts/showroom.gd").new(); add_child(showroom)
	ui_layer = CanvasLayer.new(); add_child(ui_layer)
	ui = preload("res://scripts/ui.gd").new(); ui.main_ref = self; ui_layer.add_child(ui)
	showroom.ui_ref = ui
	ui.start_race.connect(_on_start)
	showroom.activate(); ui.title()
	if targs.size() > 0:
		var t = preload("res://scripts/tester.gd").new(); t.main = self; t.argv = targs; add_child(t)

func refresh_show() -> void:
	showroom.refresh()

func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED or what == NOTIFICATION_APPLICATION_FOCUS_OUT:
		if race and race.active: _pause()

## builds a fresh copy of the last race's setup, for "Race again" / "Try again" / Restart (set by the screen that
## started it)
var again: Callable

func retry() -> void:
	get_tree().paused = false; Sound.stop_all()
	if race: _cleanup()
	if again.is_valid(): again.call()
	else: _back_to_menu(); ui.title()

func _on_start(cfg: Dictionary) -> void:
	# the loading card goes up first and gets two frames to draw before the heavy building starts
	var ls := LoadScreen.open(self, cfg)
	await get_tree().process_frame; await get_tree().process_frame
	showroom.visible = false; showroom.process_mode = Node.PROCESS_MODE_DISABLED; ui_layer.visible = false
	hud_layer = CanvasLayer.new(); add_child(hud_layer)
	hud = preload("res://scripts/hud.gd").new(); hud_layer.add_child(hud)
	race = Race.new(); add_child(race)
	race.loading.connect(ls.progress)
	race.finished.connect(func(out): _end(cfg, out))
	hud.pause_pressed.connect(_pause); hud.resume_pressed.connect(func():
		get_tree().paused = false; race.resume())
	hud.retire_pressed.connect(func():
		get_tree().paused = false; race.paused = false; hud.pause_menu(false); race.retire())
	hud.restart_pressed.connect(retry)
	# out of the race: the result is booked either way; "results" shows the results screen, "menu" goes home
	hud.results_pressed.connect(func(): skip_results = false; race.finish_race())
	hud.menu_pressed.connect(func(): skip_results = true; race.finish_race())
	hud.quit_pressed.connect(func():
		get_tree().paused = false; Sound.stop_all(); _cleanup(); _back_to_menu(); ui.quick())
	await race.start(cfg, hud)
	# (let the bar run to the end before the card fades: no jump from three quarters to gone)
	var t0 := Time.get_ticks_msec()
	while ls.shown < 0.995 and Time.get_ticks_msec() - t0 < 900: await get_tree().process_frame
	ls.close()
	Sound.music("race")

func _pause() -> void:
	# (only when the race really paused: after a finish or a wreck there's no pause menu, and pausing the tree
	# anyway froze the game with nothing on screen to get out of it - an app switch or a tap on pause did it)
	if race == null or not race.active or race.done: return
	race.pause()
	if not race.paused: return
	get_tree().paused = true
	race.process_mode = Node.PROCESS_MODE_ALWAYS

var skip_results := false
func _end(cfg: Dictionary, out: Dictionary) -> void:
	_cleanup(); _back_to_menu()
	var home := skip_results; skip_results = false
	if cfg.mode == "qualy":
		ui.after_qualy(cfg, out, home); return
	if cfg.mode in ["trial", "daily"]:
		_end_trial(cfg, out, home); return
	var cash := 0
	if cfg.mode != "career" and not out.dnf:
		# quick races pay too (a third of career prize money)
		cash = int(round(D.PRIZES[mini(out.playerPos, D.PRIZES.size()) - 1] * 0.35 / 10.0)) * 10; Save.S.money += cash
	if out.has("stats"): out.rep = Progress.award(out.stats)
	if cfg.mode == "career":
		if not ui.after_champ(out, not home): ui.title()   # (the season's last round still shows the final standings)
	elif home: Save.save(); ui.title()
	else: ui.results(out, { "mode": "quick", "cash": cash })

## time trial / daily race: keep the best lap and its ghost, pay new medals or today's daily reward
func _end_trial(cfg: Dictionary, out: Dictionary, home := false) -> void:
	var daily: bool = cfg.mode == "daily"
	var tg: Array = cfg.targets; var lap: float = out.get("run_best", 0.0)
	var key: String = ("daily:" + cfg.daily.key) if daily else cfg.trackId
	var r := Trial.record(key, Save.S.current, lap, out.get("ghost", PackedFloat32Array()), tg, not daily)
	Save.S.money += r.cash
	var info := { "mode": cfg.mode, "track": cfg.trackId, "targets": tg, "rec": r, "lap": lap, "daily": cfg.get("daily", {}), "cash": r.cash, "daily_paid": false }
	if daily:
		var st := Trial.daily_state()
		if lap > 0.0 and (st.best <= 0.0 or lap < st.best): st.best = lap
		if not st.paid and lap > 0.0 and lap <= tg[1]:
			st.paid = true; info.daily_paid = true
			Save.S.money += int(cfg.daily.cash); info.cash += int(cfg.daily.cash)
		Save.S.daily_trial = st
	if out.has("stats"):
		out.stats.mode = "trial"
		out.rep = Progress.award(out.stats)
		if info.daily_paid: Progress.add_xp(int(cfg.daily.xp), out.rep); out.rep.xp += int(cfg.daily.xp)
	Save.save()
	if home: ui.title()
	else: ui.trial_results(out, info)

func _cleanup() -> void:
	Sound.ff_quiet(false)   # (in case the race was left mid caution-skip)
	if race:
		race.queue_free(); race = null
	if hud_layer:
		hud_layer.queue_free(); hud_layer = null
	Fx.i = null

func _back_to_menu() -> void:
	Sound.music("menu")
	showroom.visible = true; showroom.process_mode = Node.PROCESS_MODE_INHERIT; ui_layer.visible = true
	showroom.activate()
