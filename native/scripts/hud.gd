extends Control
## In-race HUD and touch controls: slide-to-turn steering wheel (deadzone, smoothing), gas/brake pedals
## (multi-touch), timing panel, damage diagram, minimap, toasts, start lights, banner, pause menu.

signal pause_pressed
signal resume_pressed
signal retire_pressed
signal quit_pressed

const MAG := Color("C80ADC")
const INK := Color("15171b")
var race
var font_b: FontVariation; var font_i: FontVariation
var touches := {}            # index -> {kind, x0, x}
var steer := 0.0; var gas := false; var brk := false
var wheel_ang := 0.0
var toasts: Array = []; var banner_txt := ""; var banner_t := 0.0
var lights_n := 0; var lights_go := false; var lights_vis := false
var paused_ui := false
var t_upd := 0.0
var info := { "pos": 1, "n": 9, "lap": 1, "laps": 3, "time": 0.0, "spd": 0, "eng": 1.0 }
var map_pts := PackedVector2Array(); var map_rect := Rect2(); var map_cache := PackedVector2Array(); var map_key := Rect2()
var key_steer := 0.0

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	var base: Font = load("res://fonts/Saira.ttf")
	font_b = FontVariation.new(); font_b.base_font = base; font_b.variation_opentype = { TextServerManager.get_primary_interface().name_to_tag("wght"): 700 }
	var it: Font = load("res://fonts/Saira-Italic.ttf")
	font_i = FontVariation.new(); font_i.base_font = it; font_i.variation_opentype = { TextServerManager.get_primary_interface().name_to_tag("wght"): 800 }

func begin(r) -> void:
	race = r; toasts.clear(); banner_txt = ""; lights_vis = true; paused_ui = false
	var b: Rect2 = r.T.bounds
	map_pts = PackedVector2Array()
	for i in range(0, r.T.N, 6): map_pts.append(Vector2(r.T.x[i], r.T.y[i]))
	map_cache = PackedVector2Array()
	map_rect = b
	queue_redraw()

# ---------------- input ----------------
func _sz() -> Vector2: return size

func _zone(p: Vector2) -> String:
	var s := _sz(); var u := s.y / 390.0
	if Rect2(s.x - 98 * u, 14 * u, 70 * u, 70 * u).has_point(p): return "pause"
	if Rect2(s.x - 98 * u, 90 * u, 70 * u, 70 * u).has_point(p): return "zoom"
	if p.x > s.x - 190 * u and p.y > s.y * 0.55: return "gas"
	if p.x > s.x - 340 * u and p.y > s.y * 0.6: return "brake"
	if p.x < s.x * 0.45 and p.y > s.y * 0.35: return "wheel"
	return ""

func _gui_input(ev: InputEvent) -> void:
	if paused_ui:
		_menu_input(ev); return
	if ev is InputEventScreenTouch:
		if ev.pressed:
			var z := _zone(ev.position)
			if z == "pause":
				Haptics.tick(8); Sound.click(); pause_pressed.emit(); return
			if z == "zoom":
				Haptics.tick(8); Sound.click(); race.zoom = (race.zoom + 1) % 3; Save.S.zoom = race.zoom; Save.save(); return
			if z != "":
				touches[ev.index] = { "kind": z, "x0": ev.position.x, "x": ev.position.x }
				if z == "gas" or z == "brake": Haptics.tick(6)
		else:
			touches.erase(ev.index)
	elif ev is InputEventScreenDrag:
		if touches.has(ev.index):
			var t: Dictionary = touches[ev.index]
			t.x = ev.position.x
			var z := _zone(ev.position)
			if (t.kind == "gas" or t.kind == "brake") and (z == "gas" or z == "brake") and z != t.kind:
				t.kind = z; Haptics.tick(5)

func read_input(dt: float) -> Dictionary:
	gas = false; brk = false
	var raw := 0.0; var u := _sz().y / 390.0
	for k in touches:
		var t: Dictionary = touches[k]
		if t.kind == "gas": gas = true
		elif t.kind == "brake": brk = true
		elif t.kind == "wheel": raw = clampf((t.x - t.x0) / (90.0 * u), -1, 1)
	var kb := Input.get_axis("ui_left", "ui_right")
	if kb != 0: raw = kb
	if Input.is_action_pressed("ui_up"): gas = true
	if Input.is_action_pressed("ui_down"): brk = true
	var a: float = absf(raw)
	var tgt := 0.0 if a < 0.08 else signf(raw) * pow((a - 0.08) / 0.92, 1.2)
	steer += (tgt - steer) * minf(1.0, dt * 34.0)
	wheel_ang = steer * 2.1
	return { "steer": steer, "gas": gas, "brake": brk }

# ---------------- timing / messages ----------------
func toast(msg: String, lvl: int) -> void:
	toasts.push_front({ "msg": msg, "lvl": lvl, "t": 3.2 })
	while toasts.size() > 3: toasts.pop_back()

func banner(txt: String) -> void:
	banner_txt = txt; banner_t = 0.0

func update_hud(r, dt: float) -> void:
	var P = r.player
	if r.time < 0:
		var n := mini(3, int(floor((r.time + 3.2) / 1.0)) + 1)
		if n != lights_n:
			Haptics.tick(15); Sound.beep(false)
		lights_n = n; lights_go = false; lights_vis = true
	elif r.time < 1.2:
		if not lights_go:
			Haptics.pulse(2, 30); Sound.beep(true)
		lights_go = true
	else: lights_vis = false
	for t in toasts: t.t -= dt
	toasts = toasts.filter(func(t): return t.t > 0)
	t_upd -= dt
	if t_upd <= 0:
		t_upd = 0.1
		var ord: Array = r.order()
		info.pos = ord.find(P) + 1; info.n = ord.size(); info.lap = clampi(P.laps + 1, 1, r.cfg.laps); info.laps = r.cfg.laps
		info.time = maxf(0.0, r.time); info.spd = int(round(P.speed * 3.6)); info.eng = P.dmg.engine
	queue_redraw()

func _process(_dt: float) -> void:
	queue_redraw()

# ---------------- drawing ----------------
func _panel(r: Rect2, col: Color, rad := 14.0) -> void:
	var sb := StyleBoxFlat.new(); sb.bg_color = col; sb.set_corner_radius_all(int(rad)); sb.anti_aliasing = true
	draw_style_box(sb, r)

func _text(p: Vector2, s: String, sz: int, col: Color, f: Font = null, align := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0) -> void:
	draw_string(f if f else font_b, p, s, align, w, sz, col)

func _dmg_col(v: float) -> Color:
	return Color("2ecc71") if v < 0.2 else (Color("f1c40f") if v < 0.5 else (Color("e67e22") if v < 0.8 else Color("e74c3c")))

func _draw() -> void:
	var _pt := Q.t()
	_draw_hud()
	Q.add("hud", _pt)

func _draw_hud() -> void:
	if race == null: return
	var s := size; var u := s.y / 390.0; var P = race.player
	# timing panel
	var pr := Rect2(14 * u, 10 * u, 176 * u, 96 * u)
	_panel(pr, Color(1, 1, 1, 0.92), 14 * u)
	_text(pr.position + Vector2(10 * u, 44 * u), "P%d" % info.pos, int(38 * u), INK, font_i)
	var pw: float = font_i.get_string_size("P%d" % info.pos, HORIZONTAL_ALIGNMENT_LEFT, -1, int(38 * u)).x
	_text(pr.position + Vector2(12 * u + pw, 44 * u), "/%d" % info.n, int(18 * u), INK, font_i)
	_text(pr.position + Vector2(10 * u, 66 * u), "Lap %d/%d" % [info.lap, info.laps], int(15 * u), INK)
	_text(pr.position + Vector2(10 * u, 86 * u), D.fmt_time(info.time), int(13 * u), Color(0.35, 0.37, 0.4))
	if Q.low: _text(pr.position + Vector2(0, 86 * u), "%d fps" % Engine.get_frames_per_second(), int(11 * u), Color(0.35, 0.37, 0.4), null, HORIZONTAL_ALIGNMENT_RIGHT, pr.size.x - 12 * u)
	_text(pr.position + Vector2(0, 40 * u), str(info.spd), int(30 * u), INK, font_i, HORIZONTAL_ALIGNMENT_RIGHT, pr.size.x - 10 * u)
	_text(pr.position + Vector2(0, 56 * u), "km/h", int(11 * u), Color(0.35, 0.37, 0.4), null, HORIZONTAL_ALIGNMENT_RIGHT, pr.size.x - 12 * u)
	# damage diagram
	var dr := Rect2(14 * u, 112 * u, 62 * u, 92 * u)
	_panel(dr, Color(0.11, 0.12, 0.14, 0.82), 12 * u)
	var d: Dictionary = P.dmg; var z: Dictionary = d.zone
	var cxp := dr.position.x + dr.size.x / 2; var top := dr.position.y + 10 * u
	var bw := 18 * u; var bh := 52 * u
	draw_rect(Rect2(cxp - bw / 2, top + 4 * u, bw, bh * 0.33), _dmg_col(z.f)); draw_rect(Rect2(cxp - bw / 2, top + 4 * u + bh * 0.67, bw, bh * 0.33), _dmg_col(z.r))
	draw_rect(Rect2(cxp - bw / 2, top + 4 * u + bh * 0.33, bw * 0.5, bh * 0.34), _dmg_col(z.l)); draw_rect(Rect2(cxp, top + 4 * u + bh * 0.33, bw * 0.5, bh * 0.34), _dmg_col(z.rt))
	for i in 4:
		var wv: Dictionary = d.wheels[i]; var wx := cxp + (-1 if i % 2 == 0 else 1) * (bw / 2 + 5 * u); var wy := top + (6 if i < 2 else 42) * u
		var c := Color(0.85, 0.2, 0.2, 0.35) if wv.off else (_dmg_col(0.9) if wv.punct else _dmg_col(1.0 - wv.hp))
		_panel(Rect2(wx - 4 * u, wy, 8 * u, 14 * u), c, 3 * u)
	_text(Vector2(dr.position.x, dr.end.y - 8 * u), "ENG %d%%" % int(round(info.eng * 100)), int(10 * u), _dmg_col(1.0 - info.eng), null, HORIZONTAL_ALIGNMENT_CENTER, dr.size.x)
	# minimap
	var mr := Rect2(s.x - 186 * u, 14 * u, 78 * u, 70 * u)
	_panel(mr, Color(0.11, 0.12, 0.14, 0.7), 12 * u)
	if map_pts.size() > 1:
		var sc: float = minf((mr.size.x - 16 * u) / map_rect.size.x, (mr.size.y - 16 * u) / map_rect.size.y)
		var off := mr.position + (mr.size - map_rect.size * sc) / 2
		var mp := func(x: float, y: float) -> Vector2: return off + (Vector2(x, y) - map_rect.position) * sc
		if map_cache.is_empty() or map_key != mr:
			map_key = mr; map_cache = PackedVector2Array()
			for p in map_pts: map_cache.append(off + (p - map_rect.position) * sc)
			map_cache.append(map_cache[0])
		draw_polyline(map_cache, Color(1, 1, 1, 0.9), 2.5 * u, true)
		for c in race.cars: draw_circle(mp.call(c.x, c.y), (3.2 if c.is_player else 2.4) * u, MAG if c.is_player else Color(c.color))
	# buttons
	for k in 2:
		var br := Rect2(s.x - 98 * u, (14 + k * 76) * u, 70 * u, 70 * u)
		_panel(br, Color(0.12, 0.13, 0.15, 0.78), 14 * u)
		_text(br.position + Vector2(0, 44 * u), "II" if k == 0 else "±", int(24 * u), Color.WHITE, font_b, HORIZONTAL_ALIGNMENT_CENTER, br.size.x)
	# steering wheel
	var wc := Vector2(100 * u, s.y - 105 * u); var R := 78 * u
	draw_arc(wc, R, 0, TAU, 48, Color(0.12, 0.13, 0.15, 0.85), 18 * u, true)
	draw_arc(wc, R, 0, TAU, 48, Color(1, 1, 1, 0.08), 2 * u, true)
	for k in 3:
		var a := wheel_ang + PI / 2 + k * TAU / 3.0
		if k == 0: continue
		draw_line(wc, wc + Vector2(cos(a), sin(a)) * R * 0.9, Color(0.12, 0.13, 0.15, 0.85), 14 * u)
	draw_circle(wc, 22 * u, Color(0.12, 0.13, 0.15, 0.95)); draw_circle(wc, 10 * u, MAG)
	var ma := wheel_ang - PI / 2
	_panel(Rect2(wc + Vector2(cos(ma), sin(ma)) * R - Vector2(6, 9) * u, Vector2(12, 18) * u), MAG, 4 * u)
	# pedals
	var gr := Rect2(s.x - 182 * u, s.y - 170 * u, 160 * u, 150 * u)
	var bkr := Rect2(s.x - 330 * u, s.y - 128 * u, 140 * u, 108 * u)
	_panel(bkr, Color(0.11, 0.12, 0.14, 0.95 if brk else 0.82), 24 * u)
	_text(bkr.position + Vector2(0, bkr.size.y / 2 + 9 * u), "BRAKE", int(24 * u), Color.WHITE, font_i, HORIZONTAL_ALIGNMENT_CENTER, bkr.size.x)
	_panel(gr, MAG.lightened(0.15) if gas else MAG, 24 * u)
	_text(gr.position + Vector2(0, gr.size.y / 2 + 12 * u), "GAS", int(32 * u), Color.WHITE, font_i, HORIZONTAL_ALIGNMENT_CENTER, gr.size.x)
	# start lights
	if lights_vis:
		var lr := Rect2(s.x / 2 - 90 * u, 40 * u, 180 * u, 56 * u)
		_panel(lr, Color(0.08, 0.08, 0.1, 0.9), 16 * u)
		for k in 3:
			var on := lights_go or k < lights_n
			draw_circle(lr.position + Vector2((40 + k * 50) * u, 28 * u), 16 * u, (Color("2ecc71") if lights_go else Color("e5484d")) if on else Color(0.22, 0.22, 0.25))
	# toasts
	var ty := 40 * u + (70 * u if lights_vis else 0.0)
	for t in toasts:
		var col: Color = [Color(1, 1, 1, 0.94), Color("c9a227"), Color("e07b39"), Color("e5484d")][clampi(t.lvl, 0, 3)]
		var tw: float = font_b.get_string_size(t.msg, HORIZONTAL_ALIGNMENT_LEFT, -1, int(17 * u)).x + 40 * u
		var a: float = clampf(t.t / 0.4, 0, 1)
		_panel(Rect2(s.x / 2 - tw / 2, ty, tw, 40 * u), Color(col.r, col.g, col.b, col.a * a), 20 * u)
		_text(Vector2(s.x / 2 - tw / 2, ty + 27 * u), t.msg, int(17 * u), Color(INK if t.lvl == 0 else Color.WHITE, a), null, HORIZONTAL_ALIGNMENT_CENTER, tw)
		ty += 48 * u
	if banner_txt != "":
		var bw2: float = font_i.get_string_size(banner_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, int(40 * u)).x + 80 * u
		_panel(Rect2(s.x / 2 - bw2 / 2, s.y * 0.4, bw2, 76 * u), Color(0.08, 0.08, 0.1, 0.9), 22 * u)
		_text(Vector2(s.x / 2 - bw2 / 2, s.y * 0.4 + 52 * u), banner_txt, int(40 * u), Color.WHITE, font_i, HORIZONTAL_ALIGNMENT_CENTER, bw2)
	if paused_ui: _draw_menu()

# ---------------- pause menu ----------------
var menu_btns: Array = []
func pause_menu(on: bool) -> void:
	paused_ui = on; touches.clear(); queue_redraw()

func _draw_menu() -> void:
	var s := size; var u := s.y / 390.0
	draw_rect(Rect2(Vector2.ZERO, s), Color(0.04, 0.04, 0.06, 0.6))
	var card := Rect2(s.x / 2 - 170 * u, s.y / 2 - 140 * u, 340 * u, 280 * u)
	_panel(card, Color(1, 1, 1, 0.97), 22 * u)
	_text(card.position + Vector2(0, 50 * u), "Paused", int(30 * u), INK, font_i, HORIZONTAL_ALIGNMENT_CENTER, card.size.x)
	var career: bool = race.cfg.mode == "career"
	_text(card.position + Vector2(0, 78 * u), "Retiring counts as a DNF and keeps the damage." if career else "Quick race — nothing carries over.", int(12 * u), Color(0.4, 0.42, 0.46), null, HORIZONTAL_ALIGNMENT_CENTER, card.size.x)
	menu_btns = [["Resume", "resume"], ["Retire", "retire"] if career else ["Quit race", "quit"]]
	for k in menu_btns.size():
		var br := Rect2(card.position.x + 30 * u, card.position.y + (100 + k * 76) * u, card.size.x - 60 * u, 62 * u)
		menu_btns[k].append(br)
		_panel(br, MAG if k == 0 else Color(0.11, 0.12, 0.14), 18 * u)
		_text(br.position + Vector2(0, 41 * u), menu_btns[k][0], int(22 * u), Color.WHITE, font_i, HORIZONTAL_ALIGNMENT_CENTER, br.size.x)

func _menu_input(ev: InputEvent) -> void:
	if ev is InputEventScreenTouch and ev.pressed:
		for b in menu_btns:
			if b.size > 2 and (b[2] as Rect2).has_point(ev.position):
				Haptics.tick(8); Sound.click()
				match b[1]:
					"resume": resume_pressed.emit()
					"retire": retire_pressed.emit()
					"quit": quit_pressed.emit()
