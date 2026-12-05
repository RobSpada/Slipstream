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

func _on_start(cfg: Dictionary) -> void:
	showroom.visible = false; showroom.process_mode = Node.PROCESS_MODE_DISABLED; ui_layer.visible = false
	hud_layer = CanvasLayer.new(); add_child(hud_layer)
	hud = preload("res://scripts/hud.gd").new(); hud_layer.add_child(hud)
	race = Race.new(); add_child(race)
	race.finished.connect(func(out): _end(cfg, out))
	hud.pause_pressed.connect(_pause); hud.resume_pressed.connect(func():
		get_tree().paused = false; race.resume())
	hud.retire_pressed.connect(func():
		get_tree().paused = false; race.paused = false; hud.pause_menu(false); race.retire())
	hud.quit_pressed.connect(func():
		get_tree().paused = false; Sound.stop_all(); _cleanup(); _back_to_menu(); ui.quick())
	race.start(cfg, hud)
	Sound.music("race")

func _pause() -> void:
	if race == null or not race.active: return
	race.pause(); get_tree().paused = true
	race.process_mode = Node.PROCESS_MODE_ALWAYS

func _end(cfg: Dictionary, out: Dictionary) -> void:
	_cleanup(); _back_to_menu()
	var cash := 0
	if cfg.mode != "career" and not out.dnf:
		# quick races pay too (a third of career prize money)
		cash = int(round(D.PRIZES[mini(out.playerPos, D.PRIZES.size()) - 1] * 0.35 / 10.0)) * 10; Save.S.money += cash
	if out.has("stats"): out.rep = Progress.award(out.stats)
	if cfg.mode == "career": ui.after_champ(out)
	else: ui.results(out, { "mode": "quick", "cash": cash })

func _cleanup() -> void:
	if race:
		race.queue_free(); race = null
	if hud_layer:
		hud_layer.queue_free(); hud_layer = null
	Fx.i = null

func _back_to_menu() -> void:
	Sound.music("menu")
	showroom.visible = true; showroom.process_mode = Node.PROCESS_MODE_INHERIT; ui_layer.visible = true
	showroom.activate()
