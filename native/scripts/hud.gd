extends Control
## In-race HUD and touch controls: a floating steering stick (appears under the thumb anywhere on the steering
## side; push sideways to steer; deadzone, smoothing), gas/brake pedals
## (multi-touch), timing panel, damage diagram, minimap, toasts, start lights, banner, pause menu.

signal pause_pressed
signal resume_pressed
signal retire_pressed
signal quit_pressed
signal restart_pressed
signal results_pressed
signal menu_pressed

const MAG := Color("b866c9")   # soft orchid: the game's accent, eased off for the calm look
const INK := Color("15171b")
var race
var font_b: FontVariation; var font_i: FontVariation
var touches := {}            # index -> {kind, x0, x}
const STICK_R := 60.0
var steer := 0.0; var gas := false; var brk := false
var wheel_ang := 0.0
var toasts: Array = []; var banner_txt := ""; var banner_t := 0.0
var lights_n := 0; var lights_go := false; var lights_vis := false
var paused_ui := false
var dnf_ui := false
var skip_r := Rect2()    # the caution "skip to restart" button (empty when not shown)     # wrecked out of the race: race again / results / menu, over the live race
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
	# display font: upright and a touch lighter than the old heavy italic, for a calmer look
	font_i = FontVariation.new(); font_i.base_font = base; font_i.variation_opentype = { TextServerManager.get_primary_interface().name_to_tag("wght"): 720 }

func begin(r) -> void:
	race = r; toasts.clear(); banner_txt = ""; lights_vis = true; paused_ui = false; dnf_ui = false
	pos_prev = 0; pos_t = 9.0; lap_prev = 0; lap_t = 9.0; lap_txt = ""; gap_s = -1.0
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
	if skip_r.size.x > 0.0 and skip_r.grow(6 * u).has_point(p): return "skip"
	if race != null and race.pits != null:
		var pr := _pit_rects(s, u)
		for k in pr:
			if (pr[k] as Rect2).grow(5 * u).has_point(p): return k
	if Save.S.opt.get("swap", false): p.x = s.x - p.x      # left-handed layout: pedals left, wheel right
	if p.x > s.x - 128 * u and p.y > s.y * 0.42: return "gas"
	if p.x > s.x - 260 * u and p.y > s.y * 0.5: return "brake"
	if p.x < s.x * 0.46 and p.y > 100 * u: return "wheel"   # the stick can start anywhere on this side
	return ""

func _gui_input(ev: InputEvent) -> void:
	if ev is InputEventScreenTouch or ev is InputEventScreenDrag:
		ev = ev.duplicate(); ev.position -= so
	if paused_ui or dnf_ui:
		_menu_input(ev); return
	if ev is InputEventScreenTouch:
		if ev.pressed:
			var z := _zone(ev.position)
			if z == "pause":
				Haptics.tick(8); Sound.click(); pause_pressed.emit(); return
			if z == "pit":
				Haptics.tick(10); Sound.click(); race.pit_toggle(); return
			if z.begins_with("svc"):
				Haptics.tick(8); Sound.click(); race.pit_set(z.substr(3)); return
			if z == "skip":
				Haptics.tick(8); Sound.click(); race.skip_caution(); return
			if z == "zoom":
				Haptics.tick(8); Sound.click(); race.zoom = (race.zoom + 1) % 3; Save.S.zoom = race.zoom; Save.save(); return
			if z != "":
				touches[ev.index] = { "kind": z, "x0": ev.position.x, "x": ev.position.x, "y0": ev.position.y, "y": ev.position.y }
				if z == "gas" or z == "brake": Haptics.tick(6)
		else:
			touches.erase(ev.index)
	elif ev is InputEventScreenDrag:
		if touches.has(ev.index):
			var t: Dictionary = touches[ev.index]
			t.x = ev.position.x; t.y = ev.position.y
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
			# floating stick: its base is where the thumb went down; full lock is the stick's radius (60 pt) sideways
			var lock := STICK_R * u / float(Save.S.opt.get("steer", 1.0))
			raw = clampf((t.x - t.x0) / lock, -1.0, 1.0)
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

var note_txt := ""; var note_t := 0.0
func dmg_note(msg: String) -> void:
	note_txt = msg; note_t = 2.4

func banner(txt: String) -> void:
	banner_txt = txt; banner_t = 0.0

## a big call in the middle of the screen for a moment (the yellow, the green), then gone
var flash_txt := ""; var flash_t := 9.0; var flash_col := Color.WHITE
func flash(txt: String, col: Color) -> void:
	flash_txt = txt; flash_t = 0.0; flash_col = col

func update_hud(r, dt: float) -> void:
	var P = r.player
	if r.time < 0:
		var n := mini(3, int(floor((r.time + 3.2) / 1.0)) + 1)
		if n != lights_n and n >= 1:
			Haptics.tick(15); Sound.beep(false)
		lights_n = n; lights_go = false; lights_vis = true
	elif r.time < 1.2:
		if not lights_go:
			Haptics.pulse(2, 30); Sound.beep(true)
		lights_go = true
	else: lights_vis = false
	note_t -= dt
	# (notices wait while the lap call-out is up: one thing at a time in the middle of the screen)
	if not (lap_t < 1.8 and lap_txt != ""):
		for t in toasts: t.t -= dt
	toasts = toasts.filter(func(t): return t.t > 0)
	pos_t += dt; lap_t += dt
	t_upd -= dt
	if t_upd <= 0:
		t_upd = 0.1
		var ord: Array = r.order()
		info.pos = ord.find(P) + 1; info.n = ord.size(); info.lap = clampi(P.laps + 1, 1, r.cfg.laps); info.laps = r.cfg.laps
		if r.time > 2.0 and pos_prev > 0 and info.pos != pos_prev:
			pos_dir = 1 if info.pos < pos_prev else -1; pos_t = 0.0
			if pos_dir > 0: Sound.pass_blip()
		pos_prev = info.pos
		if info.lap != lap_prev:
			if lap_prev > 0 and not P.finished and r.cfg.laps > 1:
				lap_txt = "FINAL LAP" if info.lap == r.cfg.laps else "LAP %d/%d" % [info.lap, r.cfg.laps]; lap_t = 0.0
				if lap_txt == "FINAL LAP": Sound.final_lap()
			lap_prev = info.lap
		gap_s = -1.0
		if info.pos > 1:
			var ah = ord[info.pos - 2]
			gap_s = maxf(0.0, (ah.prog - P.prog) * r.T.ds / maxf(P.speed, 8.0))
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
	["Put your thumb down here and push sideways to steer", "wheel"],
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
		for sz in [9, 10, 11, 12, 13, 15, 18, 22, 24, 26, 30]:
			draw_string(f, Vector2(0, -100), GLYPHS, HORIZONTAL_ALIGNMENT_LEFT, -1, int(sz * u), Color(1, 1, 1, 0))
	# the big ones only ever show digits (speed, countdown): warm just those
	for sz in [34, 72]:
		draw_string(font_i, Vector2(0, -100), "0123456789GO!", HORIZONTAL_ALIGNMENT_LEFT, -1, int(sz * u), Color(1, 1, 1, 0))

func _flush_text() -> void:
	# same font and size together: each is its own glyph texture
	_tq.sort_custom(func(a, b): return a[0].get_instance_id() < b[0].get_instance_id() or (a[0] == b[0] and a[5] < b[5]))
	for t in _tq: draw_string(t[0], t[1], t[2], t[3], t[4], t[5], t[6])
	_tq.clear()

func _dmg_col(v: float) -> Color:
	return Color("8fd1a6") if v < 0.2 else (Color("ecd27e") if v < 0.5 else (Color("e8a777") if v < 0.8 else Color("df8088")))

func _draw() -> void:
	var _pt := Q.t()
	_safe(); draw_set_transform(so)
	_tq.clear()
	_draw_hud()
	var _ft := Q.t(); _flush_text(); Q.add("h_text", _ft)
	if _warm_glyphs > 0: _warm_fonts()
	Q.add("hud", _pt)
	last_us = Q.t() - _pt

const GLASS := Color(0.12, 0.115, 0.15, 0.74)
const GLASS_HI := Color(0.12, 0.115, 0.15, 0.86)
const MUTE := Color(1, 1, 1, 0.6)
const YEL := Color("f0cf72")
const GOOD := Color("86d3a2")
const BAD := Color("e8878d")
const BLUE := Color("7cc4ff")
var tow_a := 0.0
var tyre_a := 0.0; var tyre_lbl := ""; var tyre_col := Color.WHITE

## a HUD plate: rounded corners, batched with the rest (drawn from the disc texture)
func _slant(r: Rect2, col: Color, k := 0.22) -> void:
	# soft look: a rounded plate (k, the old slant, is kept so callers don't change)
	_panel(r, col, minf(r.size.y * 0.34, r.size.x * 0.2))

## text with a soft dark drop under it, for numbers that sit straight on the 3D scene
func _text_sh(p: Vector2, s: String, sz: int, col: Color, f: Font, align := HORIZONTAL_ALIGNMENT_LEFT, w := -1.0) -> void:
	var o := maxf(1.5, sz * 0.06)
	_text(p + Vector2(o, o), s, sz, Color(0, 0, 0, 0.45 * col.a), f, align, w)
	_text(p, s, sz, col, f, align, w)

var pos_prev := 0; var pos_t := 9.0; var pos_dir := 0
var lap_prev := 0; var lap_t := 9.0; var lap_txt := ""; var lap_sub := ""
var gap_s := -1.0

const CH := 44.0          # height of a top-left plate
var left_y := 0.0         # where the left column's next plate goes (this frame)
var dmg_a := 0.0          # the damage plate fades in when the car is hurt

func _any_punct(d: Dictionary) -> bool:
	for i in 4:
		if d.wheels[i].punct or d.wheels[i].off: return true
	return false

## a glass plate of columns: a small label over a value in each, each column as wide as its widest text
func _cols_card(p: Vector2, cols: Array, u: float) -> Rect2:
	var lsz := int(9 * u); var vsz := int(16 * u)
	var ws := []; var tw := 0.0
	for c in cols:
		var w: float = maxf(font_b.get_string_size(c[0], HORIZONTAL_ALIGNMENT_LEFT, -1, lsz).x, font_i.get_string_size(c[1], HORIZONTAL_ALIGNMENT_LEFT, -1, vsz).x)
		ws.append(w); tw += w
	var pad := 13 * u; var gap := 16 * u
	var r := Rect2(p, Vector2(tw + pad * 2 + gap * maxf(0, cols.size() - 1), CH * u))
	_panel(r, GLASS, 11 * u)
	var x := r.position.x + pad
	for k in cols.size():
		if k > 0: _fill(Rect2(x - gap / 2 - 0.5 * u, r.position.y + 10 * u, 1 * u, r.size.y - 20 * u), Color(1, 1, 1, 0.12))
		_text(Vector2(x, r.position.y + 16 * u), cols[k][0], lsz, Color(1, 1, 1, 0.62), font_b)
		_text(Vector2(x, r.position.y + 35 * u), cols[k][1], vsz, cols[k][2], font_i)
		x += float(ws[k]) + gap
	return r

## a plate of label · bar · value rows (fuel, tyres)
func _gauge_card(p: Vector2, rows: Array, u: float, bg: Color) -> Rect2:
	var lsz := int(9 * u); var vsz := int(11 * u)
	var lw := 0.0; var vw := 0.0
	for rw in rows:
		lw = maxf(lw, font_b.get_string_size(rw[0], HORIZONTAL_ALIGNMENT_LEFT, -1, lsz).x)
		vw = maxf(vw, font_b.get_string_size(rw[1], HORIZONTAL_ALIGNMENT_LEFT, -1, vsz).x)
	var bar := 44 * u; var rh := 17 * u
	var r := Rect2(p, Vector2(12 * u + lw + 9 * u + bar + 9 * u + vw + 12 * u, 8 * u + rh * rows.size() + 4 * u))
	_panel(r, bg, 10 * u)
	for k in rows.size():
		var y := r.position.y + 8 * u + k * rh
		_text(Vector2(r.position.x + 12 * u, y + 11 * u), rows[k][0], lsz, Color(1, 1, 1, 0.62), font_b)
		var bb := Rect2(r.position.x + 12 * u + lw + 9 * u, y + 5 * u, bar, 6 * u)
		_panel(bb, Color(1, 1, 1, 0.14), 3 * u)
		if float(rows[k][2]) > 0.02: _panel(Rect2(bb.position, Vector2(maxf(bb.size.y, bb.size.x * float(rows[k][2])), bb.size.y)), rows[k][3], 3 * u)
		_text(Vector2(bb.end.x + 9 * u, y + 12 * u), rows[k][1], vsz, Color.WHITE, font_b)
	return r

var rival_car = null; var _rival_ahead := -1
func _draw_hud() -> void:
	if race == null: return
	var s := _sz(); var u := s.y / 390.0; var P = race.player
	_draw_you(u)
	var x0 := 10 * u; var y0 := 10 * u
	# --- top-left: one timing strip - the position block, then LAP · TIME · GAP in measured columns (labels over
	# values, every column as wide as its widest text, so nothing can run into anything else however long the race) ---
	var pos_s := ({ "daily": "DAILY", "qualy": "QUALI" }.get(race.cfg.mode, "TRIAL")) if race.trial else "P%d" % info.pos
	var pk := 1.0 + 0.18 * maxf(0.0, 1.0 - pos_t * 3.0)
	var psz := int(26 * u)
	var pw: float = font_i.get_string_size(pos_s, HORIZONTAL_ALIGNMENT_LEFT, -1, psz).x
	var nw: float = 0.0 if race.trial else font_i.get_string_size("/%d" % info.n, HORIZONTAL_ALIGNMENT_LEFT, -1, int(12 * u)).x
	var pc := Rect2(x0, y0, pw + nw + 26 * u, CH * u)
	var pcol := MAG
	if pos_t < 1.2 and pos_dir != 0: pcol = pcol.lerp(GOOD if pos_dir > 0 else BAD, 0.6 * (1.0 - pos_t / 1.2))
	_panel(pc.grow(2 * u * (pk - 1.0) * 6), pcol, 11 * u)
	_text(pc.position + Vector2(12 * u, 32 * u), pos_s, psz, Color.WHITE, font_i)
	if not race.trial: _text(pc.position + Vector2(13 * u + pw, 32 * u), "/%d" % info.n, int(12 * u), Color(1, 1, 1, 0.85), font_i)
	if pos_t < 1.2 and pos_dir != 0:
		var ax := pc.end.x - 8 * u; var ay := pc.position.y + 9 * u; var a := 1.0 - pos_t / 1.2
		var tri := PackedVector2Array([Vector2(ax - 5 * u, ay + 4 * u), Vector2(ax + 5 * u, ay + 4 * u), Vector2(ax, ay - 4 * u)]) if pos_dir > 0 else PackedVector2Array([Vector2(ax - 5 * u, ay - 4 * u), Vector2(ax + 5 * u, ay - 4 * u), Vector2(ax, ay + 4 * u)])
		draw_colored_polygon(tri, Color(Color.WHITE, a))
	var cols := []
	var lap_now: float = maxf(0.0, race.time - race.lap_start) if race.trial and race.player.laps >= 0 else info.time
	if not race.trial or info.laps > 1:
		cols.append(["FINAL LAP" if info.lap == info.laps and info.laps > 1 else "LAP", "%d/%d" % [info.lap, info.laps], YEL if info.lap == info.laps and info.laps > 1 else Color.WHITE])
	cols.append(["LAP TIME" if race.trial else "TIME", D.fmt_time(lap_now), Color.WHITE])
	if race.trial:
		var pb: float = float(race.cfg.get("pb", 0.0))
		cols.append(["BEST", D.fmt_time(pb) if pb > 0.0 else "—", Color.WHITE])
		if race.has_delta and race.player.laps >= 0:
			var dl: float = race.delta
			cols.append(["DELTA", ("−" if dl < 0 else "+") + "%.2f" % absf(dl), GOOD if dl < 0 else BAD])
	elif info.pos > 1 and race.time > 3.0 and gap_s >= 0.0:
		cols.append(["AHEAD", "+%.1fs" % gap_s, YEL if gap_s < 1.0 else Color.WHITE])
	elif info.pos == 1 and race.time > 3.0 and info.n > 1:
		cols.append(["AHEAD", "LEADER", GOOD])
	# career: where the season rival is - ahead of you (red) or behind (green)
	var rv: String = str(race.cfg.get("rival", ""))
	if rv != "" and not race.trial:
		if rival_car == null or rival_car.name != rv:
			for c in race.cars: if c.name == rv: rival_car = c
		if rival_car != null:
			var rp: int = race.order().find(rival_car) + 1
			var out: bool = rival_car.wrecked or rival_car.retired
			var ahead: bool = not out and rp < info.pos
			cols.append(["RIVAL", "OUT" if out else "P%d" % rp, GOOD if not ahead else BAD])
			if race.time > 3.0 and _rival_ahead != -1 and int(ahead) != _rival_ahead and not out:
				toast(("Passed your rival, " + rv) if not ahead else (rv + " is past you"), 0 if not ahead else 1)
			_rival_ahead = int(ahead)
	_cols_card(Vector2(pc.end.x + 5 * u, y0), cols, u)
	var ly := y0 + (CH + 6) * u      # the left column fills down from here: gauges, damage, caution, notes
	# fuel and tyres (ovals: the race is long enough to need a stop)
	var gr := Rect2()
	if race.pits != null and P != null:
		var pt: Pits = race.pits
		var fl := pt.fuel_laps(P); var left := pt.laps_left(P)
		var short := fl < left + 0.15 and fl < 1.2
		var blink := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 140.0)
		var fcol := GOOD if fl > 2.5 else (YEL if fl > 1.2 else BAD)
		var tcol := GOOD.lerp(YEL, clampf(P.wear / 0.5, 0, 1)).lerp(BAD, clampf((P.wear - 0.5) / 0.4, 0, 1))
		gr = _gauge_card(Vector2(x0, ly), [["FUEL", "%.1f laps" % fl, clampf(P.fuel, 0, 1), fcol], ["TYRES", "%d%%" % int(round((1.0 - P.wear) * 100)), clampf(1.0 - P.wear, 0, 1), tcol]], u, Color(BAD, 0.45 + 0.3 * blink) if short else GLASS)
	# --- damage: only once the car is actually hurt (over 10% anywhere, a wheel gone or cut, the engine down) ---
	var d: Dictionary = P.dmg; var z: Dictionary = d.zone
	var worst: float = maxf(maxf(float(z.f), float(z.r)), maxf(float(z.l), float(z.rt)))
	var whurt := false
	for i in 4:
		var wv0: Dictionary = d.wheels[i]
		if wv0.off or wv0.punct or wv0.hp < 0.9: whurt = true
	var hot: bool = float(P.eng_t) > 106.0 or float(d.get("cool", 1.0)) < 0.7
	var hurt: bool = worst > 0.1 or whurt or float(info.eng) < 0.9 or hot or (note_t > 0.0 and note_txt != "")
	dmg_a = move_toward(dmg_a, 1.0 if hurt else 0.0, get_process_delta_time() * 4.0)
	if dmg_a > 0.01:
		var hv := maxf(worst, 1.0 - float(info.eng))
		# the latest thing that broke, for a moment; otherwise the worst lasting problem
		var sub := ""; var subc := Color(1, 1, 1, dmg_a)
		if note_t > 0.0 and note_txt != "": sub = note_txt; subc = Color(1, 0.84, 0.66, clampf(note_t / 0.4, 0.0, 1.0) * dmg_a)
		elif P.eng_t > 106.0: sub = "Engine %d°C%s" % [int(P.eng_t), " - lift!" if P.eng_t > 118.0 else ""]; subc = Color(BAD if P.eng_t > 118.0 else YEL, dmg_a * (0.65 + 0.35 * (0.5 + 0.5 * sin(Time.get_ticks_msec() / 120.0)) if P.eng_t > 118.0 else 1.0))
		elif float(d.get("cool", 1.0)) < 0.7: sub = "Radiator leaking"; subc = Color(YEL, dmg_a)
		elif _any_punct(d): sub = "Puncture"; subc = Color(BAD, dmg_a)
		elif info.eng < 0.9: sub = "Engine %d%%" % int(round(info.eng * 100)); subc = Color(_dmg_col(1.0 - info.eng), dmg_a)
		elif whurt: sub = "Wheel damage"
		elif worst > 0.1: sub = "Bodywork"
		var ssz2 := int(11 * u)
		var sw2: float = font_b.get_string_size(sub, HORIZONTAL_ALIGNMENT_LEFT, -1, ssz2).x
		# (beside the fuel and tyres when there are any: one row, so the column stays short)
		var dg := Rect2(gr.end.x + 6 * u if gr.size.x > 0 else x0, ly, maxf(112 * u, 50 * u + sw2), gr.size.y if gr.size.y > 0 else 46 * u)
		_panel(dg, Color(GLASS, GLASS.a * dmg_a), 10 * u)
		var cxp := dg.position.x + 20 * u; var top := dg.position.y + (dg.size.y - 30 * u) / 2
		var bw := 11 * u; var bh := 30 * u
		var zc := func(v: float) -> Color: return Color(1, 1, 1, 0.28 * dmg_a) if v < 0.08 else Color(_dmg_col(v), dmg_a)
		_fill(Rect2(cxp - bw / 2, top, bw, bh * 0.3), zc.call(z.f)); _fill(Rect2(cxp - bw / 2, top + bh * 0.7, bw, bh * 0.3), zc.call(z.r))
		_fill(Rect2(cxp - bw / 2, top + bh * 0.32, bw * 0.46, bh * 0.36), zc.call(z.l)); _fill(Rect2(cxp + bw * 0.04, top + bh * 0.32, bw * 0.46, bh * 0.36), zc.call(z.rt))
		for i in 4:
			var wv: Dictionary = d.wheels[i]; var wx := cxp + (-1 if i % 2 == 0 else 1) * (bw / 2 + 4 * u); var wy := top + (1 if i < 2 else 21) * u
			var c := Color(0.9, 0.2, 0.2, 0.5) if wv.off else (_dmg_col(0.9) if wv.punct else (Color(1, 1, 1, 0.28) if wv.hp > 0.92 else _dmg_col(1.0 - wv.hp)))
			_fill(Rect2(wx - 2.5 * u, wy, 5 * u, 8 * u), Color(c, c.a * dmg_a))
		var tx := dg.position.x + 40 * u
		_text(Vector2(tx, top + 9 * u), "DAMAGE", int(9 * u), Color(1, 1, 1, 0.62 * dmg_a), font_b)
		if hv > 0.1: _text(Vector2(tx + font_b.get_string_size("DAMAGE  ", HORIZONTAL_ALIGNMENT_LEFT, -1, int(9 * u)).x, top + 9 * u), "%d%%" % int(round(hv * 100)), int(9 * u), Color(_dmg_col(hv), dmg_a), font_b)
		_text(Vector2(tx, top + 26 * u), sub, ssz2, subc, font_b)
		if gr.size.x <= 0.0: ly = dg.end.y + 6 * u
	if gr.size.x > 0.0: ly = gr.end.y + 6 * u
	left_y = ly
	if race.T.kind == "rally": _draw_notes(u, s)
	elif race.T.kind == "oval" and not lights_vis:   # (the start lights sit there during the countdown)
		var _sp := Q.t(); _draw_spotter(u, s); Q.add("h_spot", _sp)
	if Save.S.opt.get("fps", false): _text(Vector2(s.x - 150 * u, 96 * u), "%d fps" % Engine.get_frames_per_second(), int(9 * u), MUTE)
	var _mp := Q.t()
	# --- top-right: minimap + pause / zoom ---
	var mr := Rect2(s.x - 150 * u, 10 * u, 96 * u, 70 * u)
	_panel(mr, GLASS, 11 * u)
	if map_pts.size() > 1:
		var sc: float = minf((mr.size.x - 16 * u) / map_rect.size.x, (mr.size.y - 16 * u) / map_rect.size.y)
		var off := mr.position + (mr.size - map_rect.size * sc) / 2
		if map_cache.is_empty() or map_key != mr:
			map_key = mr; map_cache = PackedVector2Array()
			for p in map_pts: map_cache.append(off + (p - map_rect.position) * sc)
			map_cache.append(map_cache[0])
		draw_polyline(map_cache, Color(0, 0, 0, 0.5), 5.0 * u, true)
		draw_polyline(map_cache, Color(1, 1, 1, 0.9), 2.4 * u, true)
		if race.pits != null and P.pit_req and P.pit == 0:
			var pe: Vector2 = race.T.P(int(race.pits.S0 / race.T.ds) % race.T.N, 0.0)
			var blink2 := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
			_dot(off + (pe - map_rect.position) * sc, (3.2 + 1.4 * blink2) * u, Color(GOOD, 0.9))
		for c in race.cars:
			if c.is_player or c.towed: continue
			_dot(off + (Vector2(c.x, c.y) - map_rect.position) * sc, 2.4 * u, Color(c.color))
		if race.caution != null and race.caution.is_on() and race.caution.pc_state in [1, 2, 3]:
			var pcp: Vector2 = off + (Vector2(race.caution.pc.x, race.caution.pc.y) - map_rect.position) * sc
			_dot(pcp, 3.6 * u, Color("1b1d24")); _dot(pcp, 2.6 * u, YEL)
		var pp: Vector2 = off + (Vector2(P.x, P.y) - map_rect.position) * sc
		_dot(pp, 4.4 * u, Color.WHITE); _dot(pp, 3.2 * u, MAG)
	for k in 2:
		var bc := Vector2(s.x - 26 * u, (28 + k * 44) * u)
		_slant(Rect2(bc - Vector2(18, 16) * u, Vector2(36, 32) * u), GLASS_HI)
		if k == 0:
			_fill(Rect2(bc.x - 5 * u, bc.y - 7 * u, 3.5 * u, 14 * u), Color.WHITE); _fill(Rect2(bc.x + 1.5 * u, bc.y - 7 * u, 3.5 * u, 14 * u), Color.WHITE)
		else:
			draw_arc(bc + Vector2(-1.5, -1.5) * u, 6 * u, 0, TAU, 20, Color.WHITE, 2 * u, true)
			draw_line(bc + Vector2(3, 3) * u, bc + Vector2(7.5, 7.5) * u, Color.WHITE, 2.4 * u, true)
	Q.add("h_map", _mp)
	var _sw := Q.t()
	# --- speed: one solid dark plate at the bottom centre - big white number, its unit beside it, the rev-style bar
	# under it, all on dark (nothing grey on a light background) ---
	var mph: bool = Save.S.opt.get("mph", false)
	var spd_s := str(int(round(info.spd * 0.6214)) if mph else info.spd)
	var ssz := int(34 * u)
	var unit := "MPH" if mph else "KM/H"
	var dw: float = font_i.get_string_size("888", HORIZONTAL_ALIGNMENT_LEFT, -1, ssz).x   # fixed width: the plate doesn't jitter
	var uw: float = font_b.get_string_size(unit, HORIZONTAL_ALIGNMENT_LEFT, -1, int(10 * u)).x
	var spw := dw + uw + 36 * u
	var spr := Rect2(s.x / 2 - spw / 2, s.y - 62 * u, spw, 54 * u)
	_panel(spr, Color(0.07, 0.07, 0.10, 0.78), 12 * u)
	var sw: float = font_i.get_string_size(spd_s, HORIZONTAL_ALIGNMENT_LEFT, -1, ssz).x
	var nx := spr.position.x + 14 * u + dw - sw
	var sy := spr.position.y + 36 * u
	_text(Vector2(nx, sy), spd_s, ssz, Color.WHITE, font_i)
	_text(Vector2(spr.position.x + 20 * u + dw, sy), unit, int(10 * u), Color(1, 1, 1, 0.75), font_b)
	var segs := 16; var bx := spr.position.x + 12 * u; var segw := (spr.size.x - 24 * u) / segs; var by := spr.end.y - 11 * u
	var frac := clampf(info.spd / 200.0, 0.0, 1.0); var on := int(round(frac * segs))
	for k in segs:
		var c := Color(1, 1, 1, 0.14)
		if k < on: c = Color(1, 1, 1, 0.95).lerp(MAG.lightened(0.15), float(k) / segs) if k < segs - 3 else Color("f07a83")
		_panel(Rect2(bx + k * segw, by, segw - 2 * u, 4 * u), c, 1.2 * u)
	# --- tyre temperature: a small tag beside the speed plate while they're out of their window ---
	var tt0: float = P.tyre_t + P.tyre_wet_off()
	var ttag := ""; var tcol2 := Color.WHITE
	if tt0 < Car.TYRE_OK.x - 4.0: ttag = "TYRES COLD"; tcol2 = BLUE
	elif tt0 > Car.TYRE_OK.y + 6.0: ttag = "TYRES HOT"; tcol2 = BAD
	if float(P.brake_t) > 590.0: ttag = "BRAKES FADING" if P.brake_t > 660.0 else "BRAKES HOT"; tcol2 = Color("ff8a3a")
	tyre_a = move_toward(tyre_a, 1.0 if ttag != "" else 0.0, get_process_delta_time() * 3.0)
	if ttag != "": tyre_lbl = ttag; tyre_col = tcol2
	if tyre_a > 0.01:
		var tsz2 := int(10 * u)
		var tw2: float = font_b.get_string_size(tyre_lbl, HORIZONTAL_ALIGNMENT_LEFT, -1, tsz2).x
		var tr2 := Rect2(spr.position.x - tw2 - 34 * u, spr.position.y + 15 * u, tw2 + 26 * u, 24 * u)
		_panel(tr2, Color(0.07, 0.07, 0.10, 0.78 * tyre_a), 9 * u)
		_dot(Vector2(tr2.position.x + 10 * u, tr2.position.y + 12 * u), 3.5 * u, Color(tyre_col, tyre_a))
		_text(tr2.position + Vector2(17 * u, 16 * u), tyre_lbl, tsz2, Color(1, 1, 1, tyre_a), font_b)
	# --- slipstream: a dark tag over the speed plate, blue bar for how strong the tow is ---
	var tow_v: float = info.get("tow", 0.0)
	var tt := "SLIPSTREAM"
	if race.T.kind == "oval":
		# on an oval: how much the air is helping you, and the line you're part of (the longer, the quicker)
		var Pc = race.player
		tow_v = clampf(Pc.aero_k / 0.4, 0.0, 1.0)
		if Pc.train_n > 1: tt = ("LEADING LINE ×%d" if Pc.train_head == Pc else "DRAFT LINE ×%d") % Pc.train_n
	var ta := smoothstep(0.12, 0.35, tow_v)
	tow_a = move_toward(tow_a, ta, get_process_delta_time() * 5.0)
	if (race.caution != null and race.caution.is_on()) or race.player.pit != 0: tow_a = 0.0   # (no drafting under yellow, or on pit road)
	if tow_a > 0.01:
		var tsz := int(11 * u)
		var tws: float = font_i.get_string_size(tt, HORIZONTAL_ALIGNMENT_LEFT, -1, tsz).x
		var tr := Rect2(s.x / 2 - (tws + 30 * u) / 2, spr.position.y - 30 * u, tws + 30 * u, 24 * u)
		_panel(tr, Color(0.07, 0.07, 0.10, 0.78 * tow_a), 9 * u)
		_dot(Vector2(tr.position.x + 11 * u, tr.position.y + 10 * u), 3 * u, Color(BLUE, tow_a))
		_panel(Rect2(tr.position.x + 8 * u, tr.end.y - 6 * u, tr.size.x - 16 * u, 3 * u), Color(1, 1, 1, 0.12 * tow_a), 1.5 * u)
		_panel(Rect2(tr.position.x + 8 * u, tr.end.y - 6 * u, maxf(3 * u, (tr.size.x - 16 * u) * clampf(tow_v, 0, 1)), 3 * u), Color(BLUE, tow_a), 1.5 * u)
		_text(tr.position + Vector2(19 * u, 14 * u), tt, tsz, Color(1, 1, 1, tow_a), font_i)
	# --- steering wheel ---
	var swp: bool = Save.S.opt.get("swap", false)
	var wc := Vector2(s.x - 76 * u if swp else 76 * u, s.y - 72 * u); var R := 48 * u
	# floating stick: drawn where the thumb is; when nobody is steering, a faint ghost shows where it lives
	var st_t = null
	for k in touches: if touches[k].kind == "wheel": st_t = touches[k]
	var SR := STICK_R * u
	if st_t != null:
		var base := Vector2(st_t.x0, st_t.y0)   # touches are already in the safe-area space the HUD draws in
		draw_circle(base, SR, Color(0.17, 0.16, 0.21, 0.4))
		draw_arc(base, SR, 0, TAU, 48, Color(1, 1, 1, 0.7), 3 * u, true)
		draw_line(base - Vector2(SR, 0), base + Vector2(SR, 0), Color(1, 1, 1, 0.25), 2 * u, true)
		var kx: float = clampf(st_t.x - st_t.x0, -SR, SR)
		_dot(base + Vector2(kx, 0), 24 * u, MAG)
		_dot(base + Vector2(kx, 0), 9 * u, Color(1, 1, 1, 0.85))
	else:
		draw_arc(wc, SR, 0, TAU, 48, Color(1, 1, 1, 0.22), 2.5 * u, true)
		_dot(wc, 22 * u, Color(MAG, 0.35))
		_text_sh(wc + Vector2(-SR, -SR - 10 * u), "STEER", int(11 * u), Color(1, 1, 1, 0.6), font_i, HORIZONTAL_ALIGNMENT_CENTER, SR * 2)
	# --- pedals: slanted, gas lights up ---
	var gasr := Rect2(14 * u if swp else s.x - 86 * u, s.y - 114 * u, 72 * u, 98 * u)
	var bkr := Rect2(96 * u if swp else s.x - 164 * u, s.y - 84 * u, 70 * u, 68 * u)
	_slant(bkr, Color(BAD, 0.92) if brk else GLASS, 0.18)
	_text(bkr.position + Vector2(0, bkr.size.y / 2 + 5 * u), "BRAKE", int(12 * u), Color.WHITE, font_i, HORIZONTAL_ALIGNMENT_CENTER, bkr.size.x)
	_slant(gasr, MAG if gas else Color(MAG.darkened(0.2), 0.86), 0.14)
	var chev := gasr.position + Vector2(gasr.size.x / 2, gasr.size.y / 2 - 8 * u)
	draw_polyline(PackedVector2Array([chev + Vector2(-10, 6) * u, chev + Vector2(0, -4) * u, chev + Vector2(10, 6) * u]), Color.WHITE, 3.4 * u, true)
	_text(gasr.position + Vector2(0, gasr.size.y / 2 + 16 * u), "GAS", int(13 * u), Color.WHITE, font_i, HORIZONTAL_ALIGNMENT_CENTER, gasr.size.x)
	Q.add("h_ctrl", _sw)
	if race.pits != null: _draw_strategy(u, s, x0, y0)
	if race.caution != null: _draw_caution(u, s, x0, y0)
	if race.pits != null: _draw_pit_guide(u, s)
	# --- start: three lights and a big 3 · 2 · 1 · GO! ---
	var ty := (74.0 if race.T.kind == "rally" else (124.0 if race.T.kind == "oval" else 12.0)) * u   # (under the pace notes / spotter)
	if lights_vis:
		var lr := Rect2(s.x / 2 - 54 * u, 10 * u, 108 * u, 30 * u)
		_slant(lr, GLASS_HI)
		for k in 3:
			var on2 := lights_go or k < lights_n
			_dot(lr.position + Vector2((28 + k * 26) * u, 15 * u), 8.5 * u, (GOOD if lights_go else BAD) if on2 else Color(1, 1, 1, 0.15))
		ty = 48 * u
		var cd := "GO!" if lights_go else str(4 - lights_n) if lights_n >= 1 else ""
		if cd != "":
			var ph: float = fposmod(race.time, 1.0) if not lights_go else race.time
			var a2: float = clampf(1.0 - ph * 0.9, 0.0, 1.0) if not lights_go else clampf(1.0 - race.time / 1.2, 0.0, 1.0)
			# (big and solid, on a dark disc, clear above your car rather than over it)
			var csz := int(64 * u); var cc := Vector2(s.x / 2, s.y * 0.27)
			var dr := (46.0 if cd != "GO!" else 62.0) * u
			draw_circle(cc, dr, Color(0.1, 0.09, 0.14, 0.72 * maxf(a2, 0.35)))
			_text_sh(Vector2(0, cc.y + csz * 0.36), cd, csz, Color(GOOD if lights_go else Color.WHITE, maxf(a2, 0.35)), font_i, HORIZONTAL_ALIGNMENT_CENTER, s.x)
	_flush_text()   # overlays below draw over the base HUD, text included
	# --- coaching tip ---
	if _tut_visible():
		var tip: Array = TIPS[tut_step]
		var pulse := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 160.0)
		var tsz2 := int(15 * u); var tw2: float = font_b.get_string_size(tip[0], HORIZONTAL_ALIGNMENT_LEFT, -1, tsz2).x + 48 * u
		var tr2 := Rect2(s.x / 2 - tw2 / 2, s.y * 0.2, tw2, 38 * u)
		_slant(tr2, Color(0.17, 0.16, 0.21, 0.92), 0.25)
		_slant(Rect2(tr2.position.x + 6 * u, tr2.position.y, 10 * u, tr2.size.y), MAG, 0.25)
		_text(Vector2(tr2.position.x + 8 * u, tr2.position.y + 25 * u), tip[0], tsz2, Color.WHITE, font_b, HORIZONTAL_ALIGNMENT_CENTER, tw2 - 8 * u)
		var tgt := Rect2()
		match tip[1]:
			"gas": tgt = gasr
			"brake": tgt = bkr
			"wheel": tgt = Rect2(wc - Vector2(R, R), Vector2(R, R) * 2)
		if tgt.size.x > 0:
			var g := tgt.grow((6 + 6 * pulse) * u)
			draw_arc(g.get_center(), maxf(g.size.x, g.size.y) * 0.62, 0, TAU, 48, Color(YEL, 0.5 + 0.5 * pulse), 3.5 * u, true)
	# --- notifications: slanted pills, top centre, newest on top, max 2 ---
	var shown := 0
	var lap_up := lap_t < 1.8 and lap_txt != ""
	for t in toasts:
		if lap_up: break
		if shown >= 2: break
		shown += 1
		var acc: Color = [Color(1, 1, 1, 0.9), YEL, Color("e8a777"), BAD][clampi(t.lvl, 0, 3)]
		var tw: float = font_b.get_string_size(t.msg, HORIZONTAL_ALIGNMENT_LEFT, -1, int(12 * u)).x + 40 * u
		var a: float = clampf(t.t / 0.4, 0, 1)
		var tr := Rect2(s.x / 2 - tw / 2, ty, tw, 24 * u)
		_slant(tr, Color(GLASS_HI.r, GLASS_HI.g, GLASS_HI.b, GLASS_HI.a * a), 0.3)
		_slant(Rect2(tr.position.x + 5 * u, tr.position.y, 8 * u, tr.size.y), Color(acc, a), 0.3)
		_text(Vector2(tr.position.x + 8 * u, ty + 16.5 * u), t.msg, int(12 * u), Color(1, 1, 1, a), font_b, HORIZONTAL_ALIGNMENT_CENTER, tw)
		ty += 28 * u
	# --- lap call-out: LAP 2/3 · FINAL LAP sweeps across ---
	if lap_t < 1.8 and lap_txt != "":
		var e := minf(lap_t / 0.25, 1.0); var out := clampf((lap_t - 1.4) / 0.4, 0.0, 1.0)
		var lw: float = font_i.get_string_size(lap_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, int(30 * u)).x + 80 * u
		var lx := s.x / 2 - lw / 2 + (1.0 - e) * -60 * u + out * 60 * u
		var sub_on := lap_sub != ""
		var lr2 := Rect2(lx, s.y * 0.3, lw, (64 if sub_on else 50) * u)
		var fin := lap_txt == "FINAL LAP"
		_slant(lr2, Color(YEL if fin else MAG, (1.0 - out) * 0.95), 0.3)
		_text(Vector2(lr2.position.x, lr2.position.y + 36 * u), lap_txt, int(30 * u), Color(Color("16141d") if fin else Color.WHITE, 1.0 - out), font_i, HORIZONTAL_ALIGNMENT_CENTER, lw)
		if sub_on: _text(Vector2(lr2.position.x, lr2.position.y + 55 * u), lap_sub, int(12 * u), Color(Color("16141d") if fin else Color(1, 1, 1, 0.85), 1.0 - out), font_b, HORIZONTAL_ALIGNMENT_CENTER, lw)
	flash_t += get_process_delta_time()
	if flash_txt != "" and flash_t < 2.2 and banner_txt == "":
		var fa := clampf(flash_t / 0.12, 0.0, 1.0) * clampf((2.2 - flash_t) / 0.4, 0.0, 1.0)
		var fk := 1.0 + 0.12 * maxf(0.0, 1.0 - flash_t * 5.0)
		var fsz := int(28 * u * fk)
		var fw: float = font_i.get_string_size(flash_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x + 70 * u
		var fr := Rect2(s.x / 2 - fw / 2, maxf(s.y * 0.3, ty + 6 * u), fw, 54 * u * fk)
		_slant(fr, Color(flash_col, 0.92 * fa), 0.3)
		_text(Vector2(fr.position.x, fr.position.y + 37 * u * fk), flash_txt, fsz, Color(0.08, 0.08, 0.12, fa), font_i, HORIZONTAL_ALIGNMENT_CENTER, fw)
	if banner_txt != "":
		var bw2: float = font_i.get_string_size(banner_txt, HORIZONTAL_ALIGNMENT_LEFT, -1, int(26 * u)).x + 70 * u
		var brr := Rect2(s.x / 2 - bw2 / 2, s.y * (0.68 if race and race.player and race.player.wrecked else 0.34), bw2, 52 * u)   # a wreck: keep the blast in view
		_slant(brr, GLASS_HI, 0.3)
		_slant(Rect2(brr.position.x + 10 * u, brr.end.y - 6 * u, brr.size.x - 20 * u, 4 * u), MAG, 1.0)
		_text(Vector2(brr.position.x, brr.position.y + 35 * u), banner_txt.to_upper(), int(26 * u), Color.WHITE, font_i, HORIZONTAL_ALIGNMENT_CENTER, bw2)
	if paused_ui:
		_flush_text(); _draw_menu()
	elif dnf_ui:
		_flush_text(); _draw_dnf()

## out of the race (wrecked): the race carries on behind; you choose what's next, without leaving it
func dnf_menu(on: bool) -> void:
	dnf_ui = on; touches.clear(); banner_txt = ""; queue_redraw()

func _draw_dnf() -> void:
	var s := _sz(); var u := s.y / 390.0
	_fill(Rect2(Vector2.ZERO, s), Color(0.1, 0.09, 0.13, 0.45))
	var career: bool = race.cfg.mode == "career"
	var card := Rect2(s.x / 2 - 150 * u, s.y / 2 - 134 * u, 300 * u, 268 * u)
	_panel(card, Color(0.17, 0.16, 0.21, 0.96), 14 * u)
	_slant(Rect2(card.position.x + 24 * u, card.position.y + 46 * u, 80 * u, 5 * u), BAD, 0.6)
	_slant(Rect2(card.position.x + 108 * u, card.position.y + 46 * u, 22 * u, 5 * u), YEL, 0.6)
	_text(card.position + Vector2(24 * u, 38 * u), ("WRECKED" if race.trial else "WRECKED · DNF"), int(26 * u), Color.WHITE, font_i)
	_text(card.position + Vector2(24 * u, 66 * u), "The DNF counts and the damage stays unless you race again." if career else ("Your best lap so far is kept." if race.trial else "Your race is over."), int(10 * u), MUTE, font_b)
	menu_btns = [["RACE AGAIN", "restart"], ["RESULTS", "results"], ["MENU", "menu"]]
	for k in menu_btns.size():
		var br := Rect2(card.position.x + 24 * u, card.position.y + (82 + k * 60) * u, card.size.x - 48 * u, 48 * u)
		menu_btns[k].append(br)
		_slant(br, MAG if k == 0 else Color(0.26, 0.245, 0.31), 0.2)
		_text(br.position + Vector2(0, 32 * u), menu_btns[k][0], int(18 * u), Color.WHITE, font_i, HORIZONTAL_ALIGNMENT_CENTER, br.size.x)

# ---------------- pause menu ----------------
## Rally pace notes: the co-driver's next call at the top of the screen - which way, how fast (6 flat out .. 1 slow,
## or HAIRPIN), long / tightens / opens - with the distance to it, and the call after if it follows close behind
var _note_on := -1
const NOTE_SWEEP := [175.0, 125.0, 100.0, 80.0, 62.0, 46.0, 32.0]
func _note_arrow(c: Vector2, r: float, dir: int, g: int, col: Color, w: float) -> void:
	var sw := deg_to_rad(NOTE_SWEEP[clampi(g, 0, 6)])
	# an arc rising from the bottom of the icon and curving off to the side the corner goes
	var cc := c + Vector2(dir * r, r * 0.55)
	var a0 := PI if dir > 0 else 0.0
	var pts := PackedVector2Array()
	for k in 17:
		var t := float(k) / 16.0; var a := a0 - dir * sw * t
		pts.append(cc + Vector2(cos(a), -sin(a)) * r)
	# keep the shaft straight up into the bend
	pts.insert(0, pts[0] + Vector2(0, r * 0.5))
	draw_polyline(pts, col, w, true)
	var e := pts[pts.size() - 1]; var dvec := (e - pts[pts.size() - 2]).normalized(); var nv := Vector2(-dvec.y, dvec.x)
	draw_colored_polygon(PackedVector2Array([e + dvec * w * 1.6, e - dvec * w * 0.6 + nv * w * 1.5, e - dvec * w * 0.6 - nv * w * 1.5]), col)

func _draw_notes(u: float, s: Vector2) -> void:
	var notes: Array = race.T.pace_notes(); var P = race.player
	if notes.is_empty() or P.idx < 0 or P.finished: return
	var N: int = race.T.N; var ds: float = race.T.ds
	var best := -1; var bd := 1e9
	for k in notes.size():
		var d: int = (int(notes[k][0]) - P.idx + N) % N
		if d * ds < bd: bd = d * ds; best = k
	if best < 0 or bd > 170.0: return
	if best != _note_on:
		_note_on = best; Sound.play("click", 0.28, 1.35)
	var nt: Array = notes[best]
	var nx: Array = notes[(best + 1) % notes.size()]
	var gap: float = ((int(nx[0]) - int(nt[0]) + N) % N) * ds
	var w := (178.0 if gap < 60.0 else 128.0) * u
	var r := Rect2(s.x / 2 - w / 2, 10 * u, w, 58 * u)
	_slant(r, Color(0.12, 0.11, 0.16, 0.8))
	var dir: int = nt[1]; var g: int = nt[2]
	var col := Color.WHITE if g >= 3 else (YEL if g >= 1 else Color("f2727a"))
	_note_arrow(r.position + Vector2(30 * u, 30 * u), 11 * u, dir, g, col, 4.0 * u)
	var call: String = ("HAIRPIN " if g == 0 else "") + ("L" if dir < 0 else "R") + ("" if g == 0 else str(g))
	_text(r.position + Vector2(54 * u, 31 * u), call, int(24 * u), col, font_i)
	var mod: String = str(nt[3]).to_upper()
	_text(r.position + Vector2(55 * u, 48 * u), (mod + "  " if mod != "" else "") + "%d m" % int(round(bd / 10.0) * 10), int(10 * u), MUTE, font_b)
	if gap < 60.0:
		var c2 := Color(1, 1, 1, 0.75)
		_text(r.position + Vector2(w - 62 * u, 22 * u), "INTO", int(9 * u), MUTE, font_b)
		_note_arrow(r.position + Vector2(w - 48 * u, 38 * u), 7 * u, int(nx[1]), int(nx[2]), c2, 2.6 * u)
		_text(r.position + Vector2(w - 34 * u, 44 * u), ("L" if int(nx[1]) < 0 else "R") + ("H" if int(nx[2]) == 0 else str(nx[2])), int(15 * u), c2, font_i)

## Oval spotter: a little radar of the pack around you, top centre - the lanes, the cars in them a few lengths
## ahead and behind, and the call: CAR LEFT / CAR RIGHT in red while a lane beside you is taken, CLEAR when it isn't
var _radar := {}
## continuous distance along the track (laps included): sample index plus how far past that sample the car is
func _track_s(c) -> float:
	var T = race.T; var i: int = c.idx
	var fr: float = (c.ix - T.x[i]) * T.tx[i] + (c.iy - T.y[i]) * T.ty[i]
	return (float(c.laps) * T.N + i) * T.ds + fr

## the PIT button above the gas pedal, and (while a stop is set) the three service choices beside it
func _pit_rects(s: Vector2, u: float) -> Dictionary:
	var swp: bool = Save.S.opt.get("swap", false)
	var out := {}
	var pb := Rect2(s.x - 86 * u, s.y - 162 * u, 72 * u, 40 * u)
	out["pit"] = pb
	var P = race.player
	if P != null and P.pit_req and P.pit == 0:
		var x := pb.position.x - 8 * u
		for k in ["svcf", "svc2", "svc4"]:
			x -= 62 * u
			out[k] = Rect2(x, pb.position.y + 4 * u, 58 * u, 32 * u)
	if swp:
		for k in out:
			var r: Rect2 = out[k]; r.position.x = s.x - r.end.x; out[k] = r
	return out

## fuel and tyres (under the position plate), the PIT button, and the pit stop panel
func _draw_strategy(u: float, s: Vector2, x0: float, y0: float) -> void:
	var P = race.player; var pt: Pits = race.pits
	if P == null: return
	var fl := pt.fuel_laps(P); var left := pt.laps_left(P)
	var blink := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 140.0)
	var short := fl < left + 0.15 and fl < 1.2
	# PIT button and service choices
	var pr := _pit_rects(s, u)
	var pb: Rect2 = pr.pit
	if P.pit == 0 and not P.finished:
		var on: bool = P.pit_req
		var col := Color(YEL, 0.92) if on else (Color(BAD, 0.5 + 0.4 * blink) if short else GLASS_HI)
		_slant(pb, col, 0.14)
		_text(pb.position + Vector2(0, 17 * u), "PIT", int(14 * u), Color("1f2236") if on else Color.WHITE, font_i, HORIZONTAL_ALIGNMENT_CENTER, pb.size.x)
		_text(pb.position + Vector2(0, 31 * u), "THIS LAP" if on else "TAP TO SET", int(8 * u), Color("1f2236") if on else MUTE, font_b, HORIZONTAL_ALIGNMENT_CENTER, pb.size.x)
		if on:
			for k in [["svc4", "4 TYRES", "4"], ["svc2", "2 TYRES", "2"], ["svcf", "FUEL", "f"]]:
				if not pr.has(k[0]): continue
				var r: Rect2 = pr[k[0]]; var sel: bool = P.pit_svc == k[2]
				_slant(r, Color(Color.WHITE, 0.92) if sel else GLASS, 0.14)
				_text(r.position + Vector2(0, 20 * u), k[1], int(9 * u), Color("1f2236") if sel else Color.WHITE, font_b, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
	# on pit road: what's happening
	if P.pit != 0:
		var pr2 := Rect2(s.x / 2 - 130 * u, s.y - 128 * u, 260 * u, 58 * u)
		_panel(pr2, GLASS_HI, 10 * u)
		if P.pit == 2:
			var pg: Array = pt.progress(P)
			_text(pr2.position + Vector2(12 * u, 17 * u), "IN THE BOX", int(11 * u), YEL, font_i)
			_text(Vector2(pr2.position.x, pr2.position.y + 17 * u), "%.1fs" % pg[3], int(13 * u), Color.WHITE, font_i, HORIZONTAL_ALIGNMENT_RIGHT, pr2.size.x - 12 * u)
			var bars := [["FUEL", pg[1], GOOD]]
			if pg[2] >= 0.0: bars.append(["TYRES", pg[2], Color("7ec8ff")])
			for k in bars.size():
				var by := pr2.position.y + 28 * u + k * 12 * u
				_text(Vector2(pr2.position.x + 12 * u, by + 7 * u), bars[k][0], int(8 * u), MUTE, font_b)
				var bb := Rect2(pr2.position.x + 56 * u, by, pr2.size.x - 68 * u, 6 * u)
				_fill(bb, Color(1, 1, 1, 0.12)); _fill(Rect2(bb.position, Vector2(bb.size.x * float(bars[k][1]), bb.size.y)), bars[k][2])
		elif P.pit == 3:
			_text(pr2.position + Vector2(0, 24 * u), "PIT EXIT - GO!", int(15 * u), GOOD, font_i, HORIZONTAL_ALIGNMENT_CENTER, pr2.size.x)
			_text(pr2.position + Vector2(0, 42 * u), "on the limiter until the line", int(9 * u), MUTE, font_b, HORIZONTAL_ALIGNMENT_CENTER, pr2.size.x)
		else:
			_draw_pit_in(u, pr2, P, pt)
	# how the way in / the stop went, for a few seconds
	if P.pit_note != "" and race.time - P.pit_note_t < 3.0 and race.time >= P.pit_note_t and (P.pit != 0 or not P.pit_req):
		var na := clampf((3.0 - (race.time - P.pit_note_t)) / 0.4, 0.0, 1.0)
		var ncol: Color = [GOOD, YEL, BAD][clampi(P.pit_note_c, 0, 2)]
		var nsz := int(13 * u)
		var nw: float = font_i.get_string_size(P.pit_note, HORIZONTAL_ALIGNMENT_LEFT, -1, nsz).x
		var nr := Rect2(s.x / 2 - (nw + 36 * u) / 2, s.y - 164 * u, nw + 36 * u, 30 * u)
		_panel(nr, Color(0.07, 0.07, 0.1, 0.86 * na), 10 * u)
		_panel(Rect2(nr.position.x, nr.position.y, 5 * u, nr.size.y), Color(ncol, na), 2 * u)
		_text(nr.position + Vector2(0, 20 * u), P.pit_note, nsz, Color(ncol, na), font_i, HORIZONTAL_ALIGNMENT_CENTER, nr.size.x)

## pit road on the way in: the turn-in speed to get down to (and whether you're braking in time), then the
## stop: a gauge of the last 40 m to your box - your car, the marks, and where you'd stop if you braked hard now
func _draw_pit_in(u: float, pr2: Rect2, P: Car, pt: Pits) -> void:
	var r := pt.rel(P)
	if r > pt.lapm - 40.0: r -= pt.lapm
	var blink := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 90.0)
	var kmh := int(round(P.speed * 3.6))
	var x0 := pr2.position.x + 12 * u; var w := pr2.size.x - 24 * u
	if r < pt.RIN:
		# the way in
		var turn := 99.0
		var k := maxi(0, int(r))
		while k < pt.RIN: turn = minf(turn, pt.v_line(float(k))); k += 3
		var can := pt.v_can(r, Pits.BRK_DEC * 1.12)
		var msg := "ON TARGET"; var col := GOOD
		if P.pit_drift > 0.4: msg = "RUNNING WIDE!"; col = BAD
		elif P.speed > can + 1.0: msg = "TOO HOT - BRAKE!"; col = BAD
		elif P.speed > pt.v_can(r, Pits.BRK_DEC * 0.75): msg = "BRAKE!"; col = Color(YEL, 0.6 + 0.4 * blink)
		elif r < pt.brake_pt - 60.0: msg = "BRAKE AT THE 1 BOARD"; col = Color.WHITE
		_text(Vector2(x0, pr2.position.y + 18 * u), "PIT ENTRY", int(11 * u), YEL, font_i)
		_text(Vector2(x0, pr2.position.y + 18 * u), "%d  →  %d km/h" % [kmh, int(round(minf(turn, Pits.LIMIT * 1.0) * 3.6)) if r > pt.DIVE + pt.BRK else int(round(turn * 3.6))], int(12 * u), Color.WHITE, font_i, HORIZONTAL_ALIGNMENT_RIGHT, w)
		# speed bar: 0..220 km/h, the turn-in speed marked, the limit marked
		var bb := Rect2(x0, pr2.position.y + 25 * u, w, 7 * u)
		_panel(bb, Color(1, 1, 1, 0.12), 3 * u)
		var f := clampf(P.speed / 61.0, 0.0, 1.0)
		_panel(Rect2(bb.position, Vector2(maxf(bb.size.y, bb.size.x * f), bb.size.y)), col if col != Color.WHITE else Color(1, 1, 1, 0.8), 3 * u)
		for m in [[minf(turn, 61.0), Color.WHITE], [Pits.LIMIT, YEL]]:
			var mx := bb.position.x + bb.size.x * clampf(float(m[0]) / 61.0, 0.0, 1.0)
			_fill(Rect2(mx - 1 * u, bb.position.y - 3 * u, 2 * u, bb.size.y + 6 * u), m[1])
		_text(pr2.position + Vector2(0, 51 * u), msg, int(11 * u), col, font_b, HORIZONTAL_ALIGNMENT_CENTER, pr2.size.x)
		return
	var togo := P.pit_box - r
	if togo > 45.0:
		_text(Vector2(x0, pr2.position.y + 20 * u), "PIT LANE · 80 LIMITER", int(11 * u), YEL, font_i)
		_text(Vector2(x0, pr2.position.y + 20 * u), "box %d m" % int(togo), int(12 * u), Color.WHITE, font_i, HORIZONTAL_ALIGNMENT_RIGHT, w)
		_text(pr2.position + Vector2(0, 42 * u), "hold the gas - brake to stop on your marks", int(9 * u), MUTE, font_b, HORIZONTAL_ALIGNMENT_CENTER, pr2.size.x)
		return
	# the stop: the last 40 m, your marks at the right hand end
	_text(Vector2(x0, pr2.position.y + 16 * u), "STOP ON YOUR MARKS", int(11 * u), YEL, font_i)
	_text(Vector2(x0, pr2.position.y + 16 * u), "%.1f m" % maxf(0.0, togo), int(12 * u), Color.WHITE, font_i, HORIZONTAL_ALIGNMENT_RIGHT, w)
	var gb := Rect2(x0, pr2.position.y + 29 * u, w, 11 * u)
	_panel(gb, Color(1, 1, 1, 0.1), 4 * u)
	var span := 46.0   # metres shown: 40 before the box to 6 past it
	var mx0 := func(d: float) -> float: return gb.position.x + gb.size.x * clampf((40.0 - d) / span, 0.0, 1.0)
	# the marks: perfect, then the costly-but-ok band
	_fill(Rect2(mx0.call(2.0), gb.position.y, mx0.call(-2.0) - mx0.call(2.0), gb.size.y), Color(YEL, 0.35))
	_fill(Rect2(mx0.call(0.6), gb.position.y, mx0.call(-0.6) - mx0.call(0.6), gb.size.y), Color(GOOD, 0.85))
	_text(Vector2(mx0.call(0.0) - 20 * u, gb.position.y - 2 * u), "BOX", int(8 * u), GOOD, font_b, HORIZONTAL_ALIGNMENT_CENTER, 40 * u)
	# where a hard stop from here would end up
	var stop_d := P.speed * P.speed / (2.0 * 8.0)
	var gx: float = mx0.call(togo - stop_d)
	var good := absf(togo - stop_d) < 0.6
	_fill(Rect2(gx - 1.5 * u, gb.position.y - 3 * u, 3 * u, gb.size.y + 6 * u), Color(GOOD if good else Color.WHITE, 0.55 + 0.45 * blink if race.p_brk == false and togo - stop_d < 1.5 else 0.6))
	# your car
	var cx: float = mx0.call(togo)
	draw_colored_polygon(PackedVector2Array([Vector2(cx + 6 * u, gb.position.y + gb.size.y / 2), Vector2(cx - 5 * u, gb.position.y + 1 * u), Vector2(cx - 5 * u, gb.end.y - 1 * u)]), MAG.lightened(0.2))
	var tip := "BRAKE NOW!" if (not race.p_brk and togo - stop_d < 1.0 and togo > 0.5) else ("STOP!" if togo < 0.5 else ("braking..." if race.p_brk else "brake when the line hits green"))
	_text(pr2.position + Vector2(0, 53 * u), tip, int(10 * u), BAD if tip == "BRAKE NOW!" or tip == "STOP!" else MUTE, font_b, HORIZONTAL_ALIGNMENT_CENTER, pr2.size.x)

## under yellow: a caution plate under the gauges (what's happening, what's next), and a green flash at the restart
func _draw_caution(u: float, s: Vector2, x0: float, y0: float) -> void:
	var cz: Caution = race.caution
	var head := "CAUTION · SAFETY CAR" if cz.phase < 3 else ("CAUTION · PACE CAR IN" if cz.phase == 3 else "RESTART")
	var st: String = cz.status() if cz.is_on() else ""
	var cw := maxf(font_i.get_string_size(head, HORIZONTAL_ALIGNMENT_LEFT, -1, int(11 * u)).x, font_b.get_string_size(st, HORIZONTAL_ALIGNMENT_LEFT, -1, int(9 * u)).x)
	var r := Rect2(x0, left_y, maxf(186 * u, cw + 46 * u), 42 * u)
	if cz.is_on():
		var blink := 0.5 + 0.5 * sin(Time.get_ticks_msec() / 200.0)
		_slant(r, Color(YEL, 0.88 + 0.1 * blink), 0.14)
		# a little yellow flag
		var fp := r.position + Vector2(10 * u, 8 * u)
		_fill(Rect2(fp.x, fp.y, 2 * u, 24 * u), Color("1f2236"))
		var wv := sin(Time.get_ticks_msec() / 120.0) * 1.5 * u
		draw_colored_polygon(PackedVector2Array([fp + Vector2(2 * u, 0), fp + Vector2(17 * u, wv), fp + Vector2(17 * u, 11 * u + wv), fp + Vector2(2 * u, 11 * u)]), Color("ffe14d"))
		draw_polyline(PackedVector2Array([fp + Vector2(2 * u, 0), fp + Vector2(17 * u, wv), fp + Vector2(17 * u, 11 * u + wv), fp + Vector2(2 * u, 11 * u)]), Color("1f2236"), 1.2 * u, true)
		_text(r.position + Vector2(34 * u, 17 * u), head, int(11 * u), Color("1f2236"), font_i)
		_text(r.position + Vector2(34 * u, 33 * u), st, int(9 * u), Color(0.12, 0.13, 0.2, 0.9), font_b)
		# skip the slow laps (to 3 s before the green)
		if not race.ff and cz.t > Caution.TAKE and cz.green_in() > 5.0 and not race.player.wrecked:
			skip_r = Rect2(r.position.x, r.end.y + 6 * u, 186 * u, 32 * u)
			_panel(skip_r, GLASS_HI, 10 * u)
			_panel(Rect2(skip_r.position.x, skip_r.position.y, 4 * u, skip_r.size.y), YEL, 2 * u)
			_text(skip_r.position + Vector2(0, 21 * u), "SKIP TO RESTART  ››", int(11 * u), Color.WHITE, font_i, HORIZONTAL_ALIGNMENT_CENTER, skip_r.size.x)
		else: skip_r = Rect2()
		if race.ff:
			var fr := Rect2(r.position.x, r.end.y + 6 * u, r.size.x, 30 * u)
			_slant(fr, Color(0.1, 0.11, 0.16, 0.85), 0.14)
			_text(fr.position + Vector2(0, 20 * u), "SKIPPING  ›››", int(11 * u), Color(YEL, 0.6 + 0.4 * sin(Time.get_ticks_msec() / 90.0)), font_i, HORIZONTAL_ALIGNMENT_CENTER, fr.size.x)
	else: skip_r = Rect2()
	if not cz.is_on() and cz.green_t >= 0.0 and cz.green_t < 2.5:
		var a := clampf((2.5 - cz.green_t) / 0.6, 0.0, 1.0)
		_slant(r, Color(GOOD, 0.92 * a), 0.14)
		_text(r.position + Vector2(0, 26 * u), "GREEN FLAG", int(15 * u), Color(0.08, 0.2, 0.12, a), font_i, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)

## coming in to pit: how far to the entry, and whether you're in the lane for it (an arrow by your car if not)
func _draw_pit_guide(u: float, s: Vector2) -> void:
	var P = race.player; var T = race.T; var pt: Pits = race.pits
	if not P.pit_req or P.pit != 0 or P.finished or P.idx < 0 or P.pit_ahead > 650.0: return
	var d: float = P.pit_ahead
	var inz: bool = T.out_lat(P.lat_now) < 0.3 * T.hw
	var near: bool = d < 300.0
	# (solid and big: read at a glance with your thumbs busy)
	var r := Rect2(s.x / 2 - 132 * u, s.y - 160 * u, 264 * u, 62 * u)
	_panel(r, Color(0.08, 0.1, 0.12, 0.92), 12 * u)
	_fill(Rect2(r.position.x, r.position.y + 10 * u, 5 * u, r.size.y - 20 * u), GOOD)
	_text(r.position + Vector2(16 * u, 22 * u), "PIT ENTRY", int(13 * u), Color.WHITE, font_i)
	_text(Vector2(r.position.x, r.position.y + 24 * u), "%d m" % int(d), int(20 * u), GOOD, font_i, HORIZONTAL_ALIGNMENT_RIGHT, r.size.x - 16 * u)
	var bb := Rect2(r.position.x + 16 * u, r.position.y + 31 * u, r.size.x - 32 * u, 5 * u)
	_fill(bb, Color(1, 1, 1, 0.16)); _fill(Rect2(bb.position, Vector2(bb.size.x * clampf(1.0 - d / 650.0, 0, 1), bb.size.y)), GOOD)
	var msg := ""; var col := Color.WHITE
	if inz: msg = "IN LINE FOR PIT ROAD"; col = GOOD
	elif near: msg = "MOVING TO THE INSIDE" if race._side_clear(P, P.lat_now, float(T.turn_sg)) else "CAR ALONGSIDE - WAIT FOR THE GAP"; col = YEL
	else: msg = "STAY LOW FOR THE ENTRY"
	_text(r.position + Vector2(0, 53 * u), msg, int(11 * u), col, font_b, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
	# by the car: an arrow pointing down the track toward the inside while you're not in line yet
	var cam: Camera3D = race.camera
	if cam == null or inz or not near: return
	var g := global_position + so
	var n2 := Vector2(T.nx[P.idx], T.ny[P.idx]) * float(T.turn_sg)
	var w0 := Vector3(P.ix, P.vis_y + 0.4, P.iy); var w1 := Vector3(P.ix + n2.x * 5.0, P.vis_y + 0.4, P.iy + n2.y * 5.0)
	if cam.is_position_behind(w0) or cam.is_position_behind(w1): return
	var s0 := cam.unproject_position(w0) - g; var s1 := cam.unproject_position(w1) - g
	var dv := (s1 - s0).normalized(); var pv := Vector2(-dv.y, dv.x)
	var bob := (0.5 + 0.5 * sin(Time.get_ticks_msec() / 150.0)) * 6.0 * u
	var base := s0 + dv * (26 * u + bob)
	var tip := base + dv * 16 * u
	var poly := PackedVector2Array([tip, base + pv * 11 * u, base + pv * 4 * u, base - dv * 10 * u + pv * 4 * u, base - dv * 10 * u - pv * 4 * u, base - pv * 4 * u, base - pv * 11 * u])
	draw_colored_polygon(poly, Color(GOOD, 0.95))
	poly.append(tip)
	draw_polyline(poly, Color(0.05, 0.2, 0.1, 0.8), 1.5 * u, true)

const RADAR_M := 14.0   # metres from the centre to the rim

func _draw_spotter(u: float, s: Vector2) -> void:
	var P = race.player; var T = race.T
	if P.idx < 0 or P.finished: return
	var dt := get_process_delta_time()
	# a round proximity radar, true to scale in both directions: your car in the middle, everyone within ~22 m
	# around you, drawn as little cars pointing the way they're pointing
	var rad := 44.0 * u
	var c0 := Vector2(s.x / 2, 12 * u + rad)
	var k := rad / RADAR_M   # px per metre
	# disc: dark glass, a soft rim, two range rings and the lane-centre cross
	_dot(c0, rad + 2.0 * u, Color(1, 1, 1, 0.10))
	_dot(c0, rad, Color(0.07, 0.07, 0.10, 0.72))
	draw_arc(c0, rad * 0.5, 0, TAU, 48, Color(1, 1, 1, 0.07), 1.0 * u, true)
	draw_arc(c0, rad * 0.999, 0, TAU, 64, Color(1, 1, 1, 0.16), 1.2 * u, true)
	draw_line(c0 - Vector2(0, rad * 0.94), c0 + Vector2(0, rad * 0.94), Color(1, 1, 1, 0.05), 1.0 * u)
	draw_line(c0 - Vector2(rad * 0.94, 0), c0 + Vector2(rad * 0.94, 0), Color(1, 1, 1, 0.05), 1.0 * u)
	var myl: float = T.lateral_at(P.idx, P.ix, P.iy)
	var sm: float = _radar.get("myl", myl)
	sm = lerpf(sm, myl, minf(1.0, dt * 18.0)); _radar["myl"] = sm
	# the track's edges, so you can see how much room there is on each side
	for e: float in [-T.hw, T.hw]:
		var lx: float = (e - sm) * k
		if absf(lx) < rad - 2.0 * u:
			var hh := sqrt(rad * rad - lx * lx) - 2.0 * u
			draw_line(c0 + Vector2(lx, -hh), c0 + Vector2(lx, hh), Color(1, 1, 1, 0.22), 1.6 * u, true)
	var left := 0.0; var right := 0.0   # how alongside (0..1) the nearest car on each side is
	var sp: float = _track_s(P)
	var lapm: float = T.N * T.ds
	var tang := Vector2(T.tx[P.idx], T.ty[P.idx])
	var drawn := []
	for c in race.cars:
		if c == P or c.wrecked or c.idx < 0: continue
		# along the track (a car round the bend is where it really is), from the drawn positions (so it moves as
		# smoothly as the cars on screen); then a light ease so nothing twitches when the physics steps
		var dd: float = _track_s(c) - sp
		if dd > lapm / 2.0: dd -= lapm
		if dd < -lapm / 2.0: dd += lapm
		var dl: float = T.lateral_at(c.idx, c.ix, c.iy) - sm
		var tgt := Vector2(dl, dd)
		var cur: Vector2 = _radar.get(c, tgt)
		if cur.distance_to(tgt) > 8.0: cur = tgt
		cur = cur.lerp(tgt, minf(1.0, dt * 20.0)); _radar[c] = cur
		# alongside: overlapping you lengthwise (cars are 4.7 m) and in the next groove
		var ov := clampf((5.4 - absf(cur.y)) / 1.6, 0.0, 1.0)
		if ov > 0.0 and absf(cur.x) > 1.3 and absf(cur.x) < 6.0:
			var w := ov * clampf((6.0 - absf(cur.x)) / 2.0, 0.0, 1.0)
			if cur.x < 0: left = maxf(left, w)
			else: right = maxf(right, w)
		var pr := Vector2(cur.x, -cur.y) * k
		var dist := pr.length()
		if dist > rad - 3.0 * u: continue
		var t2 := Vector2(T.tx[c.idx], T.ty[c.idx])
		var ang := wrapf(c.ih - atan2(t2.y, t2.x), -PI, PI)
		drawn.append([pr, ang, c.color, clampf((rad - dist) / (6.0 * u), 0.0, 1.0)])
	# side warnings: a glowing band hugging the rim on the side a car is, amber when it's half alongside, red when
	# it's right there
	for side in 2:
		var w: float = left if side == 0 else right
		_radar["w%d" % side] = lerpf(float(_radar.get("w%d" % side, 0.0)), w, minf(1.0, dt * 12.0))
		var ws: float = _radar["w%d" % side]
		if ws < 0.02: continue
		var col := Color("f5b041").lerp(Color("f2545b"), clampf(ws * 1.4 - 0.3, 0.0, 1.0))
		var a0 := PI if side == 0 else 0.0
		var span := 0.62
		var pts := PackedVector2Array(); var cols := PackedColorArray()
		var nseg := 16
		for q in nseg + 1:
			var aa := a0 - span + 2.0 * span * q / nseg
			var fall := 1.0 - absf(float(q) / nseg * 2.0 - 1.0)
			pts.append(c0 + Vector2(cos(aa), sin(aa)) * rad); cols.append(Color(col, 0.9 * ws * (0.35 + 0.65 * fall)))
		for q in range(nseg, -1, -1):
			var aa := a0 - span + 2.0 * span * q / nseg
			pts.append(c0 + Vector2(cos(aa), sin(aa)) * (rad * 0.58)); cols.append(Color(col, 0.0))
		draw_polygon(pts, cols)
	for d in drawn: _radar_car(c0 + d[0], d[1], k, Color(d[2]).lerp(Color.WHITE, 0.15), d[3], false)
	_radar_car(c0, wrapf(P.ih - atan2(tang.y, tang.x), -PI, PI), k, Color.WHITE, 1.0, true)
	# the call, in a pill under the disc
	var lw := left > 0.25; var rw := right > 0.25
	var call := "CAR LEFT" if lw and not rw else ("CAR RIGHT" if rw and not lw else ("THREE WIDE" if lw and rw else "CLEAR"))
	var hot := lw or rw
	var pill := Rect2(c0.x - 34 * u, c0.y + rad + 4 * u, 68 * u, 15 * u)
	_panel(pill, Color("f2545b") if hot else Color(0.07, 0.07, 0.10, 0.6), 7.5 * u)
	_text(Vector2(pill.position.x, pill.end.y - 4 * u), call, int(10 * u), Color.WHITE if hot else Color(GOOD, 0.9), font_i, HORIZONTAL_ALIGNMENT_CENTER, pill.size.x)

## the radar car's outline and glass, built once per scale (in car-local units, nose up); each car is then drawn
## through a transform instead of rebuilding and rotating ~30 points every frame
var _rc_k := -1.0; var _rc_body := PackedVector2Array(); var _rc_glow := PackedVector2Array(); var _rc_loop := PackedVector2Array()
var _rc_g1 := PackedVector2Array(); var _rc_g2 := PackedVector2Array()
func _radar_shapes(k: float) -> void:
	if absf(k - _rc_k) < 1e-4: return
	_rc_k = k
	var w := 1.9 * k; var l := 4.7 * k; var rr := w * 0.42
	_rc_body = PackedVector2Array()
	for cq in [[Vector2(-w / 2 + rr, -l / 2 + rr), PI], [Vector2(w / 2 - rr, -l / 2 + rr), -PI / 2.0], [Vector2(w / 2 - rr, l / 2 - rr), 0.0], [Vector2(-w / 2 + rr, l / 2 - rr), PI / 2.0]]:
		for q in 5:
			var t: float = float(cq[1]) + PI / 2.0 * q / 4.0
			_rc_body.append((cq[0] as Vector2) + Vector2(cos(t), sin(t)) * rr)
	_rc_glow = PackedVector2Array()
	for v in _rc_body: _rc_glow.append(v * 1.35)
	_rc_loop = _rc_body.duplicate(); _rc_loop.append(_rc_body[0])
	_rc_g1 = PackedVector2Array([Vector2(-w * 0.36, -l * 0.20), Vector2(w * 0.36, -l * 0.20), Vector2(w * 0.30, -l * 0.05), Vector2(-w * 0.30, -l * 0.05)])
	_rc_g2 = PackedVector2Array([Vector2(-w * 0.32, l * 0.20), Vector2(w * 0.32, l * 0.20), Vector2(w * 0.36, l * 0.32), Vector2(-w * 0.36, l * 0.32)])

## a car on the radar, true to size (1.9 x 4.7 m): body, rounded nose and tail, dark glass front and back
func _radar_car(c: Vector2, ang: float, k: float, col: Color, a: float, me: bool) -> void:
	_radar_shapes(k)
	draw_set_transform_matrix(Transform2D(0.0, so) * Transform2D(ang, c))
	if me: draw_colored_polygon(_rc_glow, Color(MAG, 0.55))
	draw_colored_polygon(_rc_body, Color(col, a))
	var dark := Color(0.08, 0.08, 0.12, 0.85 * a)
	draw_colored_polygon(_rc_g1, dark); draw_colored_polygon(_rc_g2, dark)
	if me: draw_polyline(_rc_loop, MAG, 1.3 * (k / 1.8), true)
	draw_set_transform(so)

var menu_btns: Array = []
func pause_menu(on: bool) -> void:
	paused_ui = on; touches.clear(); queue_redraw()

func _draw_menu() -> void:
	var s := _sz(); var u := s.y / 390.0
	_fill(Rect2(Vector2.ZERO, s), Color(0.1, 0.09, 0.13, 0.6))
	var nb := 2 if race.cfg.mode == "career" else 3
	var card := Rect2(s.x / 2 - 140 * u, s.y / 2 - (104 + (nb - 2) * 29) * u, 280 * u, (208 + (nb - 2) * 58) * u)
	_panel(card, Color(0.17, 0.16, 0.21, 0.96), 14 * u)
	_slant(Rect2(card.position.x + 24 * u, card.position.y + 46 * u, 80 * u, 5 * u), MAG, 0.6)
	_slant(Rect2(card.position.x + 108 * u, card.position.y + 46 * u, 22 * u, 5 * u), YEL, 0.6)
	_text(card.position + Vector2(24 * u, 38 * u), "PAUSED", int(26 * u), Color.WHITE, font_i)
	var career: bool = race.cfg.mode == "career"
	_text(card.position + Vector2(24 * u, 66 * u), "Retiring counts as a DNF and keeps the damage." if career else ("Time trial: your best lap is kept." if race.trial else "Quick race: nothing carries over."), int(10 * u), MUTE, font_b)
	menu_btns = [["RESUME", "resume"], ["RETIRE", "retire"]] if career else [["RESUME", "resume"], ["RESTART", "restart"], ["QUIT", "quit"]]
	for k in menu_btns.size():
		var br := Rect2(card.position.x + 24 * u, card.position.y + (80 + k * 58) * u, card.size.x - 48 * u, 48 * u)
		menu_btns[k].append(br)
		_slant(br, MAG if k == 0 else Color(0.26, 0.245, 0.31), 0.2)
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
					"results": results_pressed.emit()
					"menu": menu_pressed.emit()

## On the grid, before and during the start lights: a bouncing YOU tag over the player's car and a pulsing ring
## round it on the tarmac, so you know which car is yours before the lights go out.
func _draw_you(u: float) -> void:
	if race.player == null or race.camera == null or race.time > 0.8 or race.trial: return
	var P = race.player; var cam: Camera3D = race.camera
	var a := clampf((race.time + 4.8) / 0.35, 0.0, 1.0) * clampf((0.8 - race.time) / 0.6, 0.0, 1.0)
	if a <= 0.01: return
	var tt: float = race.time + 4.8
	var g := global_position
	# ring on the ground: a projected circle, pulsing outwards
	var R0 := maxf(P.L2, 2.0) + 0.5
	for k in 2:
		var ph := fmod(tt * 0.9 + k * 0.5, 1.0)
		var rr := R0 * (0.85 + 0.4 * ph); var ra := a * (1.0 - ph) * 0.9
		var pts := PackedVector2Array()
		for i in 41:
			var th := TAU * i / 40.0
			var w := Vector3(P.ix + cos(th) * rr, 0.06, P.iy + sin(th) * rr)
			if cam.is_position_behind(w): return
			pts.append(cam.unproject_position(w) - g)
		draw_polyline(pts, Color(MAG.lightened(0.25), ra), 3.0 * u, true)
	# tag above the roof, bobbing
	var top := Vector3(P.ix, 1.8, P.iy)
	if cam.is_position_behind(top): return
	var sp := cam.unproject_position(top) - g + Vector2(0, -6 * u * absf(sin(tt * 5.0)))
	var txt := "YOU"; var fs := int(17 * u)
	var tw: float = font_i.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
	var r := Rect2(sp.x - tw / 2.0 - 14 * u, sp.y - 40 * u, tw + 28 * u, 26 * u)
	var mag := MAG; mag.a = a
	_slant(r, mag)
	var tip := Vector2(sp.x, sp.y)
	draw_colored_polygon(PackedVector2Array([tip, tip + Vector2(-9 * u, -14 * u), tip + Vector2(9 * u, -14 * u)]), mag)
	_text_sh(Vector2(r.position.x, r.position.y + 19 * u), txt, fs, Color(1, 1, 1, a), font_i, HORIZONTAL_ALIGNMENT_CENTER, r.size.x)
