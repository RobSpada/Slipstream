extends Control
## In-race HUD and touch controls: slide-to-turn steering wheel (deadzone, smoothing), gas/brake pedals
## (multi-touch), timing panel, damage diagram, minimap, toasts, start lights, banner, pause menu.

signal pause_pressed
signal resume_pressed
signal retire_pressed
signal quit_pressed
signal restart_pressed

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
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS   # HUD dots are drawn small from a 64 px disc
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	var base: Font = load("res://fonts/Saira.ttf")
	font_b = FontVariation.new(); font_b.base_font = base; font_b.variation_opentype = { TextServerManager.get_primary_interface().name_to_tag("wght"): 700 }
	var it: Font = load("res://fonts/Saira-Italic.ttf")
	font_i = FontVariation.new(); font_i.base_font = it; font_i.variation_opentype = { TextServerManager.get_primary_interface().name_to_tag("wght"): 800 }

func begin(r) -> void:
	race = r; toasts.clear(); banner_txt = ""; lights_vis = true; paused_ui = false
	tut = not bool(Save.S.opt.get("tut", false)); tut_step = 0; tut_t = 0.0; tut_hold = 0.0; steered = false
	var b: Rect2 = r.T.bounds
	map_pts = PackedVector2Array()
	for i in range(0, r.T.N, 6): map_pts.append(Vector2(r.T.x[i], r.T.y[i]))
	map_cache = PackedVector2Array()
	map_rect = b
	queue_redraw()

# ---------------- input ----------------
## everything is drawn inside the safe area (clear of the notch / Dynamic Island and home indicator); touches are
## taken anywhere on screen and mapped into the same space, so a thumb near the edge still counts
var so := Vector2.ZERO; var ss := Vector2.ZERO
func _sz() -> Vector2: return ss if ss.x > 0 else size
func _safe() -> void:
	var r := Safe.rect(self); so = r.position; ss = r.size

func _zone(p: Vector2) -> String:
	# touch zones are deliberately much larger than what is drawn
	var s := _sz(); var u := s.y / 390.0
	if p.distance_to(Vector2(s.x - 26 * u, 28 * u)) < 24 * u: return "pause"
	if p.distance_to(Vector2(s.x - 26 * u, 72 * u)) < 22 * u: return "zoom"
	if Save.S.opt.get("swap", false): p.x = s.x - p.x      # left-handed layout: pedals left, wheel right
	if p.x > s.x - 128 * u and p.y > s.y * 0.42: return "gas"
	if p.x > s.x - 260 * u and p.y > s.y * 0.5: return "brake"
	if p.x < s.x * 0.42 and p.y > s.y * 0.3: return "wheel"
	return ""

func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventScreenTouch or ev is InputEventScreenDrag:
		ev = ev.duplicate(); ev.position -= so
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
		elif t.kind == "wheel":
			# full lock 58 pt either side of where the thumb went down. Past full lock the anchor follows the
			# thumb, so moving back the other way starts unwinding the steering straight away.
			var lock := 58.0 * u / float(Save.S.opt.get("steer", 1.0))
			var dx: float = t.x - t.x0
			if absf(dx) > lock: t.x0 = t.x - signf(dx) * lock; dx = signf(dx) * lock
			raw = dx / lock
	if absf(raw) > 0.3: steered = true
	var kb := Input.get_axis("ui_left", "ui_right")
	if kb != 0: raw = kb
	if Input.is_action_pressed("ui_up"): gas = true
	if Input.is_action_pressed("ui_down"): brk = true
	var a: float = absf(raw)
	var tgt := 0.0 if a < 0.025 else signf(raw) * (a - 0.025) / 0.975
	steer += (tgt - steer) * minf(1.0, dt * 50.0)   # follows the thumb within a frame or two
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
		var was: float = info.get("tow", 0.0); info.tow = P.tow
		if was < 0.5 and P.tow >= 0.5: Haptics.tick(12)
	queue_redraw()

# ---------------- first-race coaching ----------------
## shown once (Settings > Replay tutorial brings it back): each tip appears when it becomes useful and points at
## the control it's about
var tut := false; var tut_step := 0; var tut_t := 0.0; var tut_hold := 0.0; var steered := false
const TIPS := [
	["Hold GAS to go", "gas"],
	["Slide your thumb on the wheel to steer", "wheel"],
	["Corner ahead: brake as the 200 · 100 · 50 boards count down", "brake"],
	["Slipstream! Tuck in behind, then pull out to pass", ""],
	["Contact damages the car. Repair it in the Garage between races", ""],
]

func _tut_update(dt: float) -> void:
	if not tut or race == null or race.player == null: return
	var P = race.player
	tut_t += dt
	var done := false
	match tut_step:
		0: done = race.time > 0.5 and P.speed > 9.0
		1: done = steered and tut_t > 1.2
		2:
			if tut_hold <= 0.0 and _next_corner_m() < 240.0: tut_hold = 0.001
			if tut_hold > 0.0: tut_hold += dt; done = tut_hold > 5.0
		3:
			if tut_hold <= 0.0 and P.tow > 0.3: tut_hold = 0.001
			if tut_hold > 0.0: tut_hold += dt; done = tut_hold > 4.5
			elif P.laps >= 1: done = true      # never caught a tow: skip it
		4:
			if tut_hold <= 0.0 and P.laps >= 1: tut_hold = 0.001
			if tut_hold > 0.0: tut_hold += dt; done = tut_hold > 5.0
	if done:
		tut_step += 1; tut_t = 0.0; tut_hold = 0.0
		if tut_step >= TIPS.size():
			tut = false; Save.S.opt.tut = true; Save.save()

func _tut_visible() -> bool:
	if not tut: return false
	match tut_step:
		0, 1: return true
		_: return tut_hold > 0.0

func _next_corner_m() -> float:
	var P = race.player; var T = race.T; var best := 1e9
	for z in race.brake_zones:
		var d: int = posmod(int(z[0]) - P.idx, T.N)
		best = minf(best, d * T.ds)
	return best

func _process(_dt: float) -> void:
	_tut_update(_dt)
	queue_redraw()

# ---------------- drawing ----------------
## Every HUD shape comes from one small white disc texture, tinted per use: a quarter of it is a rounded
## corner, its middle is a solid fill, the whole is a dot. Textured rectangles sharing one texture batch
## together on the GPU; the vector shapes they replace each cost their own draw call (~50 a frame before).
static var _disc: ImageTexture
const _SOLID := Rect2(30, 30, 4, 4)
func _disc_tex() -> ImageTexture:
	if _disc == null:
		var n := 64; var img := Image.create(n, n, false, Image.FORMAT_RGBA8)
		for y in n:
			for x in n:
				var a := clampf(n / 2.0 - Vector2(x + 0.5 - n / 2.0, y + 0.5 - n / 2.0).length() + 0.5, 0.0, 1.0)
				img.set_pixel(x, y, Color(1, 1, 1, a))
		img.generate_mipmaps(); _disc = ImageTexture.create_from_image(img)
	return _disc

func _fill(r: Rect2, col: Color) -> void:
	if r.size.x > 0 and r.size.y > 0: draw_texture_rect_region(_disc_tex(), r, _SOLID, col)

func _panel(r: Rect2, col: Color, rad := 14.0) -> void:
	var t := _disc_tex(); var k := minf(rad, minf(r.size.x, r.size.y) * 0.5)
	var p := r.position; var e := r.end
	draw_texture_rect_region(t, Rect2(p, Vector2(k, k)), Rect2(0, 0, 32, 32), col)
	draw_texture_rect_region(t, Rect2(Vector2(e.x - k, p.y), Vector2(k, k)), Rect2(32, 0, 32, 32), col)
	draw_texture_rect_region(t, Rect2(Vector2(p.x, e.y - k), Vector2(k, k)), Rect2(0, 32, 32, 32), col)
	draw_texture_rect_region(t, Rect2(e - Vector2(k, k), Vector2(k, k)), Rect2(32, 32, 32, 32), col)
	_fill(Rect2(p.x + k, p.y, r.size.x - 2 * k, r.size.y), col)
	_fill(Rect2(p.x, p.y + k, k, r.size.y - 2 * k), col)
	_fill(Rect2(e.x - k, p.y + k, k, r.size.y - 2 * k), col)

func _dot(c: Vector2, r: float, col: Color) -> void:
	draw_texture_rect(_disc_tex(), Rect2(c - Vector2(r, r), Vector2(r, r) * 2.0), false, col)

## Text is queued and drawn after the shapes of the same layer: the GPU then gets all the shapes in a few batches
## and all the lettering (one font texture) in a few more, instead of switching back and forth for every label.
var _tq: Array = []
var last_us := 0
func _text(p: Vector2, s: String, sz: int, col: Color, f: Font = null, align := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0) -> void:
	_tq.append([f if f else font_b, p, s, align, w, sz, col])

## each font size rasterises its letters the first time they're drawn: do it for everything the race can show
## (toasts, banners, lap times) on the grid, invisibly, instead of in the middle of a corner
var _warm_glyphs := 3
const GLYPHS := "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789 .,:;!?'%/+-—·()"
func _warm_fonts() -> void:
	_warm_glyphs -= 1
	var u := _sz().y / 390.0
	for f in [font_b, font_i]:
		for sz in [9, 10, 11, 12, 13, 15, 18, 22, 24]:
			draw_string(f, Vector2(0, -100), GLYPHS, HORIZONTAL_ALIGNMENT_LEFT, -1, int(sz * u), Color(1, 1, 1, 0))

func _flush_text() -> void:
	# same font and size together: each is its own glyph texture
	_tq.sort_custom(func(a, b): return a[0].get_instance_id() < b[0].get_instance_id() or (a[0] == b[0] and a[5] < b[5]))
	for t in _tq: draw_string(t[0], t[1], t[2], t[3], t[4], t[5], t[6])
	_tq.clear()

func _dmg_col(v: float) -> Color:
	return Color("2ecc71") if v < 0.2 else (Color("f1c40f") if v < 0.5 else (Color("e67e22") if v < 0.8 else Color("e74c3c")))

func _draw() -> void:
	var _pt := Q.t()
	_safe(); draw_set_transform(so)
	_tq.clear()
	_draw_hud()
	_flush_text()
	if _warm_glyphs > 0: _warm_fonts()
	Q.add("hud", _pt)
	last_us = Q.t() - _pt

const GLASS := Color(0.07, 0.075, 0.09, 0.62)
const GLASS_HI := Color(0.07, 0.075, 0.09, 0.8)
const MUTE := Color(1, 1, 1, 0.55)

func _draw_hud() -> void:
	if race == null: return
	var s := _sz(); var u := s.y / 390.0; var P = race.player
	# --- top-left: position + lap/time chips ---
	var x0 := 10 * u; var y0 := 10 * u
	var pos_s := ("DAILY" if race.cfg.mode == "daily" else "TRIAL") if race.trial else "P%d" % info.pos
	var pw: float = font_i.get_string_size(pos_s, HORIZONTAL_ALIGNMENT_LEFT, -1, int(22 * u)).x
	var pc := Rect2(x0, y0, pw + 36 * u, 34 * u)
	_panel(pc, MAG, 10 * u)
	_text(pc.position + Vector2(9 * u, 25 * u), pos_s, int(22 * u), Color.WHITE, font_i)
	if not race.trial: _text(pc.position + Vector2(11 * u + pw, 25 * u), "/%d" % info.n, int(11 * u), Color(1, 1, 1, 0.8), font_i)
	var lc := Rect2(pc.end.x + 6 * u, y0, 84 * u, 34 * u)
	_panel(lc, GLASS, 10 * u)
	_text(lc.position + Vector2(9 * u, 13 * u), "LAP %d/%d" % [info.lap, info.laps], int(9 * u), MUTE)
	var lap_now: float = maxf(0.0, race.time - race.lap_start) if race.trial and race.player.laps >= 0 else info.time
	_text(lc.position + Vector2(9 * u, 28 * u), D.fmt_time(lap_now), int(13 * u), Color.WHITE)
	if race.trial:
		# your best, and the live gap to the ghost (green = ahead of it)
		var pb: float = float(race.cfg.get("pb", 0.0))
		var bc := Rect2(lc.end.x + 6 * u, y0, 96 * u, 34 * u)
		_panel(bc, GLASS, 10 * u)
		_text(bc.position + Vector2(9 * u, 13 * u), "BEST " + (D.fmt_time(pb) if pb > 0.0 else "—"), int(9 * u), MUTE)
		if race.has_delta and race.player.laps >= 0:
			var dl: float = race.delta
			_text(bc.position + Vector2(9 * u, 28 * u), ("−" if dl < 0 else "+") + "%.2f" % absf(dl), int(13 * u), Color("4ade80") if dl < 0 else Color("ff6b6b"))
		elif race.player.laps < 0: _text(bc.position + Vector2(9 * u, 28 * u), "flying lap", int(11 * u), MUTE)
	# --- damage glyph (only the parts that are hurt light up) ---
	var d: Dictionary = P.dmg; var z: Dictionary = d.zone
	var dg := Rect2(x0, y0 + 40 * u, 30 * u, 44 * u)
	_panel(dg, GLASS, 8 * u)
	var cxp := dg.position.x + dg.size.x / 2; var top := dg.position.y + 6 * u
	var bw := 10 * u; var bh := 30 * u
	var zc := func(v: float) -> Color: return Color(1, 1, 1, 0.3) if v < 0.08 else _dmg_col(v)
	_fill(Rect2(cxp - bw / 2, top + 2 * u, bw, bh * 0.3), zc.call(z.f)); _fill(Rect2(cxp - bw / 2, top + 2 * u + bh * 0.7, bw, bh * 0.3), zc.call(z.r))
	_fill(Rect2(cxp - bw / 2, top + 2 * u + bh * 0.32, bw * 0.46, bh * 0.36), zc.call(z.l)); _fill(Rect2(cxp + bw * 0.04, top + 2 * u + bh * 0.32, bw * 0.46, bh * 0.36), zc.call(z.rt))
	for i in 4:
		var wv: Dictionary = d.wheels[i]; var wx := cxp + (-1 if i % 2 == 0 else 1) * (bw / 2 + 3.5 * u); var wy := top + (3 if i < 2 else 23) * u
		var c := Color(0.9, 0.2, 0.2, 0.5) if wv.off else (_dmg_col(0.9) if wv.punct else (Color(1, 1, 1, 0.3) if wv.hp > 0.92 else _dmg_col(1.0 - wv.hp)))
		_fill(Rect2(wx - 2 * u, wy, 4 * u, 8 * u), c)
	if info.eng < 0.995:
		_text(Vector2(dg.end.x + 5 * u, dg.position.y + 14 * u), "ENG %d%%" % int(round(info.eng * 100)), int(9 * u), _dmg_col(1.0 - info.eng))
	if Q.low: _text(Vector2(x0, dg.end.y + 12 * u), "%d fps" % Engine.get_frames_per_second(), int(9 * u), MUTE)
	# --- top-right: minimap + round pause / zoom buttons ---
	var mr := Rect2(s.x - 146 * u, 10 * u, 92 * u, 66 * u)
	_panel(mr, Color(0.07, 0.075, 0.09, 0.42), 12 * u)
	if map_pts.size() > 1:
		var sc: float = minf((mr.size.x - 14 * u) / map_rect.size.x, (mr.size.y - 14 * u) / map_rect.size.y)
		var off := mr.position + (mr.size - map_rect.size * sc) / 2
		if map_cache.is_empty() or map_key != mr:
			map_key = mr; map_cache = PackedVector2Array()
			for p in map_pts: map_cache.append(off + (p - map_rect.position) * sc)
			map_cache.append(map_cache[0])
		draw_polyline(map_cache, Color(1, 1, 1, 0.85), 2.0 * u, true)
		for c in race.cars:
			if c.is_player: continue
			_dot(off + (Vector2(c.x, c.y) - map_rect.position) * sc, 2.2 * u, Color(c.color))
		var pp: Vector2 = off + (Vector2(P.x, P.y) - map_rect.position) * sc
		_dot(pp, 3.6 * u, Color.WHITE); _dot(pp, 2.6 * u, MAG)
	for k in 2:
		var bc := Vector2(s.x - 26 * u, (28 + k * 44) * u)
		_dot(bc, 16 * u, GLASS_HI)
		if k == 0:
			_fill(Rect2(bc.x - 5 * u, bc.y - 6 * u, 3.5 * u, 12 * u), Color.WHITE); _fill(Rect2(bc.x + 1.5 * u, bc.y - 6 * u, 3.5 * u, 12 * u), Color.WHITE)
		else:
			draw_arc(bc, 6 * u, 0, TAU, 20, Color.WHITE, 2 * u, true)
			draw_line(bc + Vector2(4.5, 4.5) * u, bc + Vector2(8.5, 8.5) * u, Color.WHITE, 2.2 * u, true)
	# --- speed: small readout bottom centre ---
	var mph: bool = Save.S.opt.get("mph", false)
	var spd_s := str(int(round(info.spd * 0.6214)) if mph else info.spd)
	var sw: float = font_i.get_string_size(spd_s, HORIZONTAL_ALIGNMENT_LEFT, -1, int(24 * u)).x
	var sc2 := Rect2(s.x / 2 - (sw + 46 * u) / 2, s.y - 40 * u, sw + 46 * u, 30 * u)
	_panel(sc2, GLASS, 10 * u)
	_text(sc2.position + Vector2(9 * u, 23 * u), spd_s, int(24 * u), Color.WHITE, font_i)
	_text(sc2.position + Vector2(12 * u + sw, 23 * u), "mph" if mph else "km/h", int(9 * u), MUTE)
	# --- slipstream tag above the speed, with the tow strength as a bar ---
	var tow_v: float = info.get("tow", 0.0)
	var ta := smoothstep(0.12, 0.35, tow_v)
	if ta > 0.01:
		var tt := "SLIPSTREAM"; var tsz := int(12 * u)
		var tws: float = font_i.get_string_size(tt, HORIZONTAL_ALIGNMENT_LEFT, -1, tsz).x
		var tr := Rect2(s.x / 2 - (tws + 20 * u) / 2, sc2.position.y - 26 * u, tws + 20 * u, 21 * u)
		_panel(tr, Color(0.1, 0.55, 1.0, 0.55 * ta), 8 * u)
		_fill(Rect2(tr.position.x + 6 * u, tr.end.y - 5 * u, (tr.size.x - 12 * u) * clampf(tow_v, 0, 1), 2.5 * u), Color(1, 1, 1, 0.9 * ta))
		_text(tr.position + Vector2(10 * u, 14.5 * u), tt, tsz, Color(1, 1, 1, ta), font_i)
	# --- steering: slim translucent wheel ---
	var swp: bool = Save.S.opt.get("swap", false)
	var wc := Vector2(s.x - 76 * u if swp else 76 * u, s.y - 72 * u); var R := 48 * u
	var steering := false
	for k in touches: if touches[k].kind == "wheel": steering = true
	var ring := Color(1, 1, 1, 0.5 if steering else 0.32)
	draw_arc(wc, R, 0, TAU, 48, Color(0.07, 0.075, 0.09, 0.35), 12 * u, true)
	draw_arc(wc, R, 0, TAU, 48, ring, 3 * u, true)
	for k: int in [1, 2]:
		var a: float = wheel_ang + PI / 2 + k * TAU / 3.0
		draw_line(wc, wc + Vector2(cos(a), sin(a)) * R, ring, 3 * u, true)
	_dot(wc, 7 * u, ring)
	var ma := wheel_ang - PI / 2
	_dot(wc + Vector2(cos(ma), sin(ma)) * R, 5 * u, MAG)
	# --- pedals: compact, translucent, gas lights up ---
	var gr := Rect2(14 * u if swp else s.x - 84 * u, s.y - 112 * u, 70 * u, 96 * u)
	var bkr := Rect2(94 * u if swp else s.x - 160 * u, s.y - 84 * u, 66 * u, 68 * u)
	_panel(bkr, Color(0.9, 0.25, 0.28, 0.85) if brk else GLASS, 16 * u)
	_text(bkr.position + Vector2(0, bkr.size.y / 2 + 5 * u), "BRAKE", int(12 * u), Color.WHITE, font_i, HORIZONTAL_ALIGNMENT_CENTER, bkr.size.x)
	_panel(gr, MAG if gas else Color(MAG.r, MAG.g, MAG.b, 0.55), 16 * u)
	var chev := gr.position + Vector2(gr.size.x / 2, gr.size.y / 2 - 8 * u)
	draw_polyline(PackedVector2Array([chev + Vector2(-9, 5) * u, chev + Vector2(0, -4) * u, chev + Vector2(9, 5) * u]), Color.WHITE, 3 * u, true)
	_text(gr.position + Vector2(0, gr.size.y / 2 + 16 * u), "GAS", int(13 * u), Color.WHITE, font_i, HORIZONTAL_ALIGNMENT_CENTER, gr.size.x)
	# --- start lights ---
	var ty := 12 * u
	if lights_vis:
		var lr := Rect2(s.x / 2 - 50 * u, 10 * u, 100 * u, 30 * u)
		_panel(lr, GLASS_HI, 15 * u)
		for k in 3:
			var on := lights_go or k < lights_n
			_dot(lr.position + Vector2((24 + k * 26) * u, 15 * u), 8 * u, (Color("2ecc71") if lights_go else Color("ff4d55")) if on else Color(1, 1, 1, 0.15))
		ty = 46 * u
	_flush_text()   # overlays below draw over the base HUD, text included
	# --- coaching tip: a bright card above the speed, and a pulsing ring on the control it means ---
	if _tut_visible():
		var tip: Array = TIPS[tut_step]
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
		var tsz2 := int(15 * u); var tw2: float = font_b.get_string_size(tip[0], HORIZONTAL_ALIGNMENT_LEFT, -1, tsz2).x + 40 * u
		var tr2 := Rect2(s.x / 2 - tw2 / 2, s.y * 0.2, tw2, 36 * u)
		_panel(tr2, Color(1, 1, 1, 0.94), 14 * u)
		_fill(Rect2(tr2.position.x, tr2.position.y, 6 * u, tr2.size.y), MAG)
		_text(Vector2(tr2.position.x + 6 * u, tr2.position.y + 24 * u), tip[0], tsz2, Color(0.08, 0.08, 0.1), font_b, HORIZONTAL_ALIGNMENT_CENTER, tw2 - 6 * u)
		var tgt := Rect2()
		match tip[1]:
			"gas": tgt = gr
			"brake": tgt = bkr
			"wheel": tgt = Rect2(wc - Vector2(R, R), Vector2(R, R) * 2)
		if tgt.size.x > 0:
			var g := tgt.grow((6 + 6 * pulse) * u)
			draw_arc(g.get_center(), maxf(g.size.x, g.size.y) * 0.62, 0, TAU, 48, Color(1, 1, 1, 0.5 + 0.5 * pulse), 3.5 * u, true)
	# --- notifications: small pills, top centre, newest on top, max 2 ---
	var shown := 0
	for t in toasts:
		if shown >= 2: break
		shown += 1
		var acc: Color = [Color(1, 1, 1, 0.9), Color("f1c40f"), Color("ff8a3d"), Color("ff4d55")][clampi(t.lvl, 0, 3)]
		var tw: float = font_b.get_string_size(t.msg, HORIZONTAL_ALIGNMENT_LEFT, -1, int(12 * u)).x + 30 * u
		var a: float = clampf(t.t / 0.4, 0, 1)
		var tr := Rect2(s.x / 2 - tw / 2, ty, tw, 24 * u)
		_panel(tr, Color(GLASS_HI.r, GLASS_HI.g, GLASS_HI.b, GLASS_HI.a * a), 12 * u)
		_dot(tr.position + Vector2(11 * u, 12 * u), 3.5 * u, Color(acc, a))
		_text(Vector2(tr.position.x + 10 * u, ty + 16.5 * u), t.msg, int(12 * u), Color(1, 1, 1, a), null, HORIZONTAL_ALIGNMENT_CENTER, tw)
		ty += 28 * u
	if banner_txt != "":
		var bw2: float = font_i.get_string_size(banner_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, int(24 * u)).x + 48 * u
		var brr := Rect2(s.x / 2 - bw2 / 2, s.y * 0.36, bw2, 46 * u)
		_panel(brr, GLASS_HI, 16 * u)
		_fill(Rect2(brr.position.x + 16 * u, brr.end.y - 4 * u, brr.size.x - 32 * u, 2 * u), MAG)
		_text(Vector2(brr.position.x, brr.position.y + 31 * u), banner_txt, int(24 * u), Color.WHITE, font_i, HORIZONTAL_ALIGNMENT_CENTER, bw2)
	if paused_ui:
		_flush_text(); _draw_menu()

# ---------------- pause menu ----------------
var menu_btns: Array = []
func pause_menu(on: bool) -> void:
	paused_ui = on; touches.clear(); queue_redraw()

func _draw_menu() -> void:
	var s := _sz(); var u := s.y / 390.0
	_fill(Rect2(Vector2.ZERO, s), Color(0.04, 0.04, 0.06, 0.6))
	var nb := 2 if race.cfg.mode == "career" else 3
	var card := Rect2(s.x / 2 - 130 * u, s.y / 2 - (100 + (nb - 2) * 29) * u, 260 * u, (200 + (nb - 2) * 58) * u)
	_panel(card, Color(1, 1, 1, 0.97), 18 * u)
	_text(card.position + Vector2(0, 38 * u), "Paused", int(24 * u), INK, font_i, HORIZONTAL_ALIGNMENT_CENTER, card.size.x)
	var career: bool = race.cfg.mode == "career"
	_text(card.position + Vector2(0, 58 * u), "Retiring counts as a DNF and keeps the damage." if career else ("Time trial: your best lap is kept." if race.trial else "Quick race — nothing carries over."), int(10 * u), Color(0.4, 0.42, 0.46), null, HORIZONTAL_ALIGNMENT_CENTER, card.size.x)
	menu_btns = [["Resume", "resume"], ["Retire", "retire"]] if career else [["Resume", "resume"], ["Restart", "restart"], ["Quit", "quit"]]
	for k in menu_btns.size():
		var br := Rect2(card.position.x + 24 * u, card.position.y + (74 + k * 58) * u, card.size.x - 48 * u, 48 * u)
		menu_btns[k].append(br)
		_panel(br, MAG if k == 0 else Color(0.11, 0.12, 0.14), 14 * u)
		_text(br.position + Vector2(0, 32 * u), menu_btns[k][0], int(18 * u), Color.WHITE, font_i, HORIZONTAL_ALIGNMENT_CENTER, br.size.x)

func _menu_input(ev: InputEvent) -> void:
	if ev is InputEventScreenTouch and ev.pressed:
		for b in menu_btns:
			if b.size() > 2 and (b[2] as Rect2).has_point(ev.position):
				Haptics.tick(8); Sound.click()
				match b[1]:
					"resume": resume_pressed.emit()
					"retire": retire_pressed.emit()
					"quit": quit_pressed.emit()
					"restart": restart_pressed.emit()
