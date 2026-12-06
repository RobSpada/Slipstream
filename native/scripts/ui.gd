extends Control
## Menus: title, garage (paint, condition & repairs, upgrades, buy/drive cars), career tiers, championship,
## quick race setup and results. The 3D showroom shows through on the left.

signal start_race(cfg: Dictionary)

const MAG := Color("C80ADC")
const INK := Color("15171b")
const MUTED := Color("6b7178")
var theme_: Theme
var fb: FontVariation; var fi: FontVariation; var fr: FontVariation
var q := { "track": "harbour", "laps": 3, "lvl": 0, "wx": "clear", "tm": "day" }
var screen := ""
var panel: PanelContainer; var body: VBoxContainer
var main_ref
var title_col: Control

## is this screen point on the menu (so a drag there must not spin the showroom car)?
func blocks(p: Vector2) -> bool:
	for n in [panel, title_col]:
		if n != null and is_instance_valid(n) and n.is_visible_in_tree() and n.get_global_rect().has_point(p): return true
	for c in get_children():
		if c is ColorRect and c.is_visible_in_tree(): return true      # a confirm dialog is up
	return false

## menus sit inside the safe area (clear of the notch / Dynamic Island and the home indicator)
func _fit_safe() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	var r := Safe.rect(self); var vr := get_viewport_rect().size
	offset_left = r.position.x; offset_top = r.position.y; offset_right = r.end.x - vr.x; offset_bottom = r.end.y - vr.y

func _ready() -> void:
	_fit_safe(); get_viewport().size_changed.connect(_fit_safe)
	apply_options.call_deferred()
	var base: Font = load("res://fonts/Saira.ttf"); var it: Font = load("res://fonts/Saira-Italic.ttf")
	fr = FontVariation.new(); fr.base_font = base; fr.variation_opentype = { TextServerManager.get_primary_interface().name_to_tag("wght"): 500 }
	fb = FontVariation.new(); fb.base_font = base; fb.variation_opentype = { TextServerManager.get_primary_interface().name_to_tag("wght"): 700 }
	fi = FontVariation.new(); fi.base_font = it; fi.variation_opentype = { TextServerManager.get_primary_interface().name_to_tag("wght"): 800 }
	theme_ = Theme.new(); theme_.default_font = fr; theme_.default_font_size = 18
	var sb := func(c: Color, rad := 14, pad := 12) -> StyleBoxFlat:
		var s := StyleBoxFlat.new(); s.bg_color = c; s.set_corner_radius_all(rad); s.content_margin_left = pad; s.content_margin_right = pad; s.content_margin_top = pad * 0.6; s.content_margin_bottom = pad * 0.6; return s
	theme_.set_stylebox("normal", "Button", sb.call(Color("eef0f3")))
	theme_.set_stylebox("hover", "Button", sb.call(Color("e3e6ea")))
	theme_.set_stylebox("pressed", "Button", sb.call(Color("d6dade")))
	theme_.set_stylebox("disabled", "Button", sb.call(Color("f3f4f6")))
	theme_.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	theme_.set_color("font_color", "Button", INK); theme_.set_color("font_disabled_color", "Button", Color("aab0b7"))
	theme_.set_color("font_hover_color", "Button", INK); theme_.set_color("font_pressed_color", "Button", INK)
	theme_.set_font("font", "Button", fb)
	theme_.set_color("font_color", "Label", INK)
	theme_.set_stylebox("panel", "PanelContainer", sb.call(Color(1, 1, 1, 0.95), 22, 18))
	theme = theme_

# ---------------- widgets ----------------
func clear_screen() -> void:
	for c in get_children(): c.queue_free()

func lbl(t: String, sz := 18, col := INK, f: Font = null, wrap := false) -> Label:
	var l := Label.new(); l.text = t; l.add_theme_font_size_override("font_size", sz); l.add_theme_color_override("font_color", col)
	if f: l.add_theme_font_override("font", f)
	if wrap: l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return l

func btn(t: String, cb: Callable, kind := "", disabled := false, sz := 18) -> Button:
	var b := Button.new(); b.text = t; b.disabled = disabled; b.add_theme_font_size_override("font_size", sz)
	if kind == "primary":
		for st in ["normal", "hover", "pressed"]:
			var s: StyleBoxFlat = theme_.get_stylebox(st, "Button").duplicate(); s.bg_color = MAG.darkened(0.08 if st == "pressed" else 0.0); b.add_theme_stylebox_override(st, s)
		b.add_theme_color_override("font_color", Color.WHITE); b.add_theme_color_override("font_hover_color", Color.WHITE); b.add_theme_color_override("font_pressed_color", Color.WHITE)
	elif kind == "dark":
		for st in ["normal", "hover", "pressed"]:
			var s: StyleBoxFlat = theme_.get_stylebox(st, "Button").duplicate(); s.bg_color = Color("1d1f24"); b.add_theme_stylebox_override(st, s)
		b.add_theme_color_override("font_color", Color.WHITE); b.add_theme_color_override("font_hover_color", Color.WHITE); b.add_theme_color_override("font_pressed_color", Color.WHITE)
	elif kind == "link":
		for st in ["normal", "hover", "pressed"]: b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
		b.add_theme_color_override("font_color", MUTED)
	b.pressed.connect(func():
		Haptics.tick(8); Sound.click(); cb.call())
	return b

func big(t: String, cb: Callable, primary := false, disabled := false) -> Button:
	var b := btn(t, cb, "primary" if primary else "", disabled, 24); b.custom_minimum_size = Vector2(0, 64)
	b.add_theme_font_override("font", fi); return b

## level pips drawn as shapes (the menu font has no circle glyphs)
func pips(n: int, total: int) -> Control:
	var c := Control.new(); c.custom_minimum_size = Vector2(total * 15, 14); c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.draw.connect(func():
		for k in total:
			var ctr := Vector2(6 + k * 15, 7)
			if k < n: c.draw_circle(ctr, 5.5, MAG)
			else: c.draw_arc(ctr, 4.8, 0, TAU, 20, MAG, 1.6, true))
	return c

func hbox(sep := 10) -> HBoxContainer:
	var h := HBoxContainer.new(); h.add_theme_constant_override("separation", sep); return h

func meter(name: String, v: float, col := MAG, pct := "") -> Control:
	var h := hbox(10)
	var l := lbl(name, 15, MUTED); l.custom_minimum_size = Vector2(150, 0); h.add_child(l)
	var bar := Control.new(); bar.custom_minimum_size = Vector2(0, 10); bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL; bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.draw.connect(func():
		var sb := StyleBoxFlat.new(); sb.bg_color = Color("e7e9ed"); sb.set_corner_radius_all(5); bar.draw_style_box(sb, Rect2(Vector2.ZERO, bar.size))
		var sf := StyleBoxFlat.new(); sf.bg_color = col; sf.set_corner_radius_all(5); bar.draw_style_box(sf, Rect2(Vector2.ZERO, Vector2(bar.size.x * clampf(v, 0.04, 1), bar.size.y))))
	h.add_child(bar)
	if pct != "": h.add_child(lbl(pct, 14, MUTED))
	return h

# ---------------- paged panel ----------------
# Menus never scroll: after a screen is built its content is measured and split into pages that fit the panel,
# with Back / Next underneath. Headings stay with what follows them; the screen's main action is pinned below the
# pages so it is always on screen.
var pinbox: VBoxContainer; var nav: HBoxContainer; var nav_lbl: Label; var nav_prev: Button; var nav_next: Button
var pages: Array = []; var page_i := 0; var _layout_id := 0; var _last_screen := ""
var page_of := {}

func layout(title: String, back: String, short_stage := false) -> VBoxContainer:
	clear_screen()
	if main_ref: main_ref.showroom.menu_side = true
	if screen != _last_screen: page_of[screen] = 0
	_last_screen = screen; _layout_id += 1
	var root := MarginContainer.new(); root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for m in ["left", "right", "top", "bottom"]: root.add_theme_constant_override("margin_" + m, 18)
	add_child(root)
	_enter(root)
	if main_ref: main_ref.showroom.podium(0)
	var row := hbox(18); root.add_child(row)
	var left := VBoxContainer.new(); left.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(left)
	var top := hbox(12); left.add_child(top)
	if back != "":
		var bb := btn("‹", func(): go(back), "", false, 30); bb.custom_minimum_size = Vector2(56, 56); top.add_child(bb)
	top.add_child(lbl(title, 34, INK, fi))
	var sp := Control.new(); sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL; left.add_child(sp); sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	var cash := lbl(D.money(Save.S.money), 24, INK, fi); left.add_child(cash)
	panel = PanelContainer.new(); panel.custom_minimum_size = Vector2(560, 0); panel.size_flags_vertical = Control.SIZE_EXPAND_FILL; row.add_child(panel)
	var pv := VBoxContainer.new(); pv.add_theme_constant_override("separation", 10); panel.add_child(pv)
	body = VBoxContainer.new(); body.size_flags_horizontal = Control.SIZE_EXPAND_FILL; body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10); body.clip_contents = true; pv.add_child(body)
	pinbox = VBoxContainer.new(); pinbox.add_theme_constant_override("separation", 8); pv.add_child(pinbox)
	nav = hbox(10); nav.visible = false; pv.add_child(nav)
	nav_prev = btn("‹  Back", func(): _show_page(page_i - 1), "", false, 17); nav_prev.custom_minimum_size = Vector2(130, 50); nav.add_child(nav_prev)
	nav_lbl = lbl("", 15, MUTED, fb); nav_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; nav_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL; nav.add_child(nav_lbl)
	nav_next = btn("Next  ›", func(): _show_page(page_i + 1), "dark", false, 17); nav_next.custom_minimum_size = Vector2(130, 50); nav.add_child(nav_next)
	body.modulate.a = 0.0; pinbox.modulate.a = 0.0
	_paginate.call_deferred(_layout_id)
	return body

## screens slide in from the right and fade up (a quarter of a second, eased)
func _enter(root: Control) -> void:
	root.modulate.a = 0.0; root.position.x = 36.0
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(root, "modulate:a", 1.0, 0.22); tw.tween_property(root, "position:x", 0.0, 0.28)

func pin(n: Control) -> Control:
	n.set_meta("pin", true); return n

func _paginate(id: int) -> void:
	for k in 3: await get_tree().process_frame
	if id != _layout_id or not is_instance_valid(body): return
	for c in body.get_children():
		if c.has_meta("pin"): c.reparent(pinbox)
	await get_tree().process_frame
	if id != _layout_id or not is_instance_valid(body): return
	var sb := panel.get_theme_stylebox("panel")
	var avail := size.y - 36.0 - (sb.get_minimum_size().y if sb else 0.0) - 20.0
	if pinbox.get_child_count() > 0: avail -= pinbox.get_combined_minimum_size().y + 10.0
	var items := body.get_children()
	var total := 0.0
	for c in items: total += (c as Control).get_combined_minimum_size().y + 10.0
	if total > avail: avail -= 60.0   # room for the Back / Next bar
	pages = []; var cur: Array = []; var h := 0.0
	for c in items:
		var ch := (c as Control).get_combined_minimum_size().y
		if cur.size() > 0 and h + ch > avail:
			var carry: Array = []
			while cur.size() > 1 and (cur[cur.size() - 1] as Node).has_meta("hdr"): carry.push_front(cur.pop_back())
			pages.append(cur); cur = carry; h = 0.0
			for k in carry: h += (k as Control).get_combined_minimum_size().y + 10.0
		cur.append(c); h += ch + 10.0
	if cur.size() > 0: pages.append(cur)
	if pages.is_empty(): pages = [[]]
	_show_page(clampi(page_of.get(screen, 0), 0, pages.size() - 1))
	body.modulate.a = 1.0; pinbox.modulate.a = 1.0

func _show_page(i: int) -> void:
	if pages.is_empty(): return
	page_i = clampi(i, 0, pages.size() - 1); page_of[screen] = page_i
	for k in pages.size():
		for c in pages[k]: (c as Control).visible = k == page_i
	nav.visible = pages.size() > 1
	nav_lbl.text = "%d / %d" % [page_i + 1, pages.size()]
	nav_prev.disabled = page_i == 0; nav_next.disabled = page_i >= pages.size() - 1

func h4(t: String) -> void:
	var l := lbl(t.to_upper(), 13, MUTED, fb); l.set_meta("hdr", true); body.add_child(l)

func go(where: String) -> void:
	call(where)

# ---------------- screens ----------------
func title() -> void:
	screen = "title"; clear_screen()
	if main_ref: main_ref.showroom.menu_side = false; main_ref.showroom.podium(0)
	var root := MarginContainer.new(); root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for m in ["left", "right", "top", "bottom"]: root.add_theme_constant_override("margin_" + m, 28)
	# a soft light veil behind the title column, so the menu reads cleanly over the garage
	var veil := TextureRect.new(); var gt := GradientTexture2D.new(); var gg := Gradient.new()
	gg.set_color(0, Color(0.97, 0.96, 0.99, 0.0)); gg.set_color(1, Color(0.97, 0.96, 0.99, 0.88)); gg.add_point(0.35, Color(0.97, 0.96, 0.99, 0.55))
	gt.gradient = gg; gt.width = 256; gt.height = 4; veil.texture = gt; veil.stretch_mode = TextureRect.STRETCH_SCALE
	veil.set_anchors_preset(Control.PRESET_FULL_RECT); veil.anchor_left = 0.42; veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(veil); move_child(veil, 0)
	add_child(root); _enter(root)
	var row := hbox(0); root.add_child(row)
	var sp := Control.new(); sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(sp)
	var col := VBoxContainer.new(); col.custom_minimum_size = Vector2(470, 0); col.alignment = BoxContainer.ALIGNMENT_CENTER; col.add_theme_constant_override("separation", 12); row.add_child(col)
	title_col = col
	var logo := hbox(0); logo.alignment = BoxContainer.ALIGNMENT_CENTER
	logo.add_child(lbl("SLIP", 72, MAG, fi)); logo.add_child(lbl("STREAM", 72, INK, fi)); col.add_child(logo)
	col.add_child(level_bar())
	col.add_child(big("Career", career, true))
	var qr := hbox(10); col.add_child(qr)
	for e in [["Quick race", quick], ["Time trial", trials]]:
		var b0 := big(e[0], e[1]); b0.size_flags_horizontal = Control.SIZE_EXPAND_FILL; qr.add_child(b0)
	var dst := Trial.daily_state()
	var dbt := big("Daily race" + ("  ✓" if dst.paid else ""), daily_race); dbt.size_flags_horizontal = Control.SIZE_EXPAND_FILL; qr.add_child(dbt)
	if not dst.paid: dbt.add_theme_color_override("font_color", MAG)
	var gr := hbox(10); col.add_child(gr)
	var gb := big("Garage", garage); gb.size_flags_horizontal = Control.SIZE_EXPAND_FILL; gr.add_child(gb)
	Progress.refresh()
	var nd := 0
	for c in Save.S.ch.daily + Save.S.ch.weekly: if c.done: nd += 1
	var cb := big("Challenges %d/6" % nd, challenges); cb.size_flags_horizontal = Control.SIZE_EXPAND_FILL; gr.add_child(cb)
	if Save.S.champ != null:
		var ch: Dictionary = Save.S.champ
		var h := lbl("Championship in progress: %s, round %d" % [D.TIERS[ch.tier].name, ch.round + 1], 15, MUTED); h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; col.add_child(h)
	var r := hbox(14); r.alignment = BoxContainer.ALIGNMENT_CENTER; col.add_child(r)
	r.add_child(lbl(D.money(Save.S.money), 20, INK, fi))
	r.add_child(btn("Settings", settings, "link"))
	if not bool(Save.S.opt.get("tut", false)) and not welcomed:
		welcomed = true; _welcome.call_deferred()

var welcomed := false
## first launch: a short welcome that leads straight into a coached first race
func _welcome() -> void:
	var dim := ColorRect.new(); dim.color = Color(0, 0, 0, 0.5); dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); add_child(dim)
	var cc := CenterContainer.new(); cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); dim.add_child(cc)
	var pc := PanelContainer.new(); var sb := StyleBoxFlat.new(); sb.bg_color = Color.WHITE; sb.set_corner_radius_all(22)
	sb.content_margin_left = 30; sb.content_margin_right = 30; sb.content_margin_top = 24; sb.content_margin_bottom = 24
	pc.add_theme_stylebox_override("panel", sb); cc.add_child(pc)
	var v := VBoxContainer.new(); v.add_theme_constant_override("separation", 12); v.custom_minimum_size = Vector2(520, 0); pc.add_child(v)
	v.add_child(lbl("Welcome to Slipstream", 28, INK, fi))
	v.add_child(lbl("Race touring cars, earn money and XP, upgrade and style your car, and climb four championship tiers. Your first race comes with a few quick tips.", 17, MUTED, null, true))
	var h := hbox(10); v.add_child(h)
	var go_b := btn("Start first race", func(): dim.queue_free(); quick(), "primary", false, 18); go_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL; h.add_child(go_b)
	h.add_child(btn("Later", func(): dim.queue_free(), "", false, 16))

# ---------------- settings ----------------
const VERSION := "1.0"
const PRIVACY_URL := "https://robspada.github.io/Slipstream/privacy.html"

func _opt_row(title_s: String, labels: Array, values: Array, cur, setter: Callable) -> void:
	var box := VBoxContainer.new(); box.add_theme_constant_override("separation", 6); body.add_child(box)   # (pages never split a row)
	box.add_child(lbl(title_s, 15, MUTED, fb))
	var f := HFlowContainer.new(); f.add_theme_constant_override("h_separation", 8); f.add_theme_constant_override("v_separation", 8); box.add_child(f)
	for k in labels.size():
		var v = values[k]
		var on: bool = (absf(float(cur) - float(v)) < 0.01) if (v is float or v is int) and not (v is bool) else (cur == v)
		f.add_child(btn(labels[k], func():
			Haptics.tick(6); setter.call(v); Save.save(); apply_options(); settings(), "primary" if on else "", false, 15))

## push the saved options into the running game
func apply_options() -> void:
	var o: Dictionary = Save.S.opt
	Haptics.on = Save.S.get("haptics", true)
	Sound.set_volumes(float(o.get("sfx", 1.0)), float(o.get("music", 0.7)))
	Q.perf = bool(o.get("perf", false)); Q.apply(get_viewport())

func settings() -> void:
	screen = "settings"; layout("Settings", "title")
	var o: Dictionary = Save.S.opt
	h4("Controls")
	_opt_row("Steering sensitivity", ["Low", "Normal", "High", "Max"], [0.8, 1.0, 1.2, 1.4], o.get("steer", 1.0), func(v): o.steer = v)
	_opt_row("Layout", ["Wheel left", "Wheel right"], [false, true], o.get("swap", false), func(v): o.swap = v)
	_opt_row("Haptics", ["On", "Off"], [true, false], Save.S.get("haptics", true), func(v): Save.S.haptics = v)
	h4("Sound")
	_opt_row("Music", ["Off", "Low", "Medium", "High"], [0.0, 0.35, 0.7, 1.0], o.get("music", 0.7), func(v): o.music = v)
	_opt_row("Effects", ["Off", "Low", "Medium", "High"], [0.0, 0.4, 0.7, 1.0], o.get("sfx", 1.0), func(v): o.sfx = v)
	h4("Display")
	_opt_row("Speed", ["km/h", "mph"], [false, true], o.get("mph", false), func(v): o.mph = v)
	_opt_row("Graphics", ["Best", "Performance"], [false, true], o.get("perf", false), func(v): o.perf = v; o.qauto = 0)
	_opt_row("Slipstream trail", Race.WAKE_NAMES.slice(1), range(1, 9), int(Save.S.get("wake", 3)), func(v): Save.S.wake = v)
	h4("Other")
	var f := HFlowContainer.new(); f.add_theme_constant_override("h_separation", 8); f.add_theme_constant_override("v_separation", 8); body.add_child(f)
	f.add_child(btn("Replay tutorial", func(): o.tut = false; Save.save(); title(), "", false, 15))
	f.add_child(btn("Privacy policy", func(): OS.shell_open(PRIVACY_URL), "", false, 15))
	f.add_child(btn("Reset progress", func(): confirm("Erase all career progress, cars, money and unlocks?", func():
		Save.reset(); apply_options(); main_ref.refresh_show(); title()), "", false, 15))
	f.add_child(btn("Performance test", func(): confirm("A 60-second race drives itself while parts of the picture switch off one by one, then shows how long each frame took on this phone. Hands off until it finishes.", func():
		var pt = preload("res://scripts/perftest.gd").new(); main_ref.add_child(pt); pt.start(main_ref), "Start"), "", false, 15))
	body.add_child(lbl("Slipstream %s · build %s · Rebel Sector" % [VERSION, Q.build_id()], 13, MUTED))

## results of Settings > Performance test: one screenshot of this tells where the frame time goes on this phone
func perf_results(rows: Array, info: Dictionary) -> void:
	screen = "perf_results"; layout("Performance", "settings")
	body.add_child(lbl("Build %s · %s · 3D %.0f%% · %s" % [info.build, info.screen, info.res3d * 100.0, info.gpu], 13, MUTED, null, true))
	var g := GridContainer.new(); g.columns = 5; g.add_theme_constant_override("h_separation", 18); g.add_theme_constant_override("v_separation", 6); body.add_child(g)
	for h in ["Test", "Frame", "fps", "Slow", "Logic"]: g.add_child(lbl(h, 13, MUTED, fb))
	var base: float = rows[0].avg if rows.size() > 0 else 1.0
	for r in rows:
		g.add_child(lbl(r.name, 15, INK, fb))
		g.add_child(lbl("%.1f ms" % r.avg, 15, INK if r == rows[0] else (Color("16a36a") if r.avg < base * 0.85 else INK)))
		g.add_child(lbl("%d" % int(round(1000.0 / maxf(r.avg, 0.1))), 15, INK))
		g.add_child(lbl("%d%%" % int(round(r.slow)), 15, INK))
		g.add_child(lbl("%.1f ms" % r.script, 15, INK))
	body.add_child(lbl("Frame = average time per frame (16.7 ms = smooth 60 fps). Slow = frames over 20 ms. Logic = the game's own code per frame. Take a screenshot of this screen.", 12, MUTED, null, true))

func confirm(msg: String, yes: Callable, yes_txt := "Erase") -> void:
	var dim := ColorRect.new(); dim.color = Color(0, 0, 0, 0.5); dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); add_child(dim)
	var cc := CenterContainer.new(); cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); dim.add_child(cc)
	var p := PanelContainer.new(); p.custom_minimum_size = Vector2(440, 0); cc.add_child(p)
	var v := VBoxContainer.new(); v.add_theme_constant_override("separation", 16); p.add_child(v)
	v.add_child(lbl(msg, 20, INK, null, true))
	var h := hbox(10); v.add_child(h)
	h.add_child(btn("Cancel", func(): dim.queue_free()))
	var d := btn(yes_txt, func():
		dim.queue_free(); yes.call(), "dark"); h.add_child(d)

func condition_block(id: String) -> void:
	var c: Dictionary = Save.S.cars[id]; var d = c.dmg
	if d == null:
		body.add_child(lbl("Condition: perfect", 17, Color("16a36a"), fb)); return
	var s := Car.summary(d); var qq := Save.repair_quote(id); var tot: int = qq.body + qq.wheels + qq.mech
	var dc := func(v: float) -> Color: return Color("2ecc71") if v < 0.2 else (Color("f1c40f") if v < 0.5 else (Color("e67e22") if v < 0.8 else Color("e74c3c")))
	for e in [["Body & aero", s.body], ["Wheels & suspension", s.wheel], ["Engine & steering", s.mech]]:
		body.add_child(meter(e[0], 1.0 - e[1], dc.call(e[1]), "%d%%" % int(round((1.0 - e[1]) * 100))))
	var rep := Save.damage_report(d, D.car_by_id(id))
	for it in rep.lost: body.add_child(lbl("• " + it + " missing", 15, MUTED))
	for it in rep.list: body.add_child(lbl("• " + it, 15, MUTED))
	var drive := Save.driveable(d)
	if not drive: body.add_child(lbl("Not driveable. Repair the engine or wheels before racing.", 15, Color("e5484d"), fb, true))
	var fx := HFlowContainer.new(); fx.add_theme_constant_override("h_separation", 8); fx.add_theme_constant_override("v_separation", 8); body.add_child(fx)
	var after := func(): main_ref.refresh_show(); go(screen)
	for e in [["body", "Body"], ["wheels", "Wheels"], ["mech", "Mechanical"]]:
		if qq[e[0]] > 0: fx.add_child(btn("%s · %s" % [e[1], D.money(qq[e[0]])], func():
			Save.do_repair(Save.S.current, e[0]); after.call(), "", Save.S.money < qq[e[0]], 15))
	if tot > 0: fx.add_child(btn("Repair all · " + D.money(tot), func():
		Save.do_repair(Save.S.current, "all"); after.call(), "primary", Save.S.money < tot, 15))
	if not drive and Save.S.money < qq.mech + qq.wheels: fx.add_child(btn("Insurance patch-up · free", func():
		Save.patch_up(Save.S.current); after.call(), "", false, 15))

# ---------------- progression ----------------
func level_bar() -> Control:
	var v := VBoxContainer.new(); v.add_theme_constant_override("separation", 4)
	var h := hbox(10); v.add_child(h)
	var lv := Progress.level()
	h.add_child(lbl("LEVEL %d" % lv, 20, MAG, fi))
	var st: Dictionary = Save.S.get("streak", {})
	var sp := Control.new(); sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL; h.add_child(sp)
	if int(st.get("n", 0)) > 1 and (st.get("day", "") == Progress.day_key() or st.get("day", "") == Progress.day_key(-1)):
		h.add_child(lbl("%d-day streak" % st.n, 15, Color("e8590c"), fb))
	if lv < Progress.MAX_LEVEL:
		v.add_child(meter("%d / %d XP" % [Progress.xp(), Progress.need(lv)], float(Progress.xp()) / Progress.need(lv)))
	return v

func _swatch(col: String, sel: bool, locked_txt: String, cb: Callable) -> Button:
	var sw := Button.new(); sw.custom_minimum_size = Vector2(46, 46)
	var s := StyleBoxFlat.new(); s.bg_color = Color.html(col) if col != "" else Color("e7e9ed"); s.set_corner_radius_all(23)
	if sel:
		s.border_color = INK; s.set_border_width_all(3)
	if locked_txt != "":
		s.bg_color = s.bg_color.lerp(Color("d8dbe0"), 0.55)
		sw.text = locked_txt; sw.add_theme_font_size_override("font_size", 11); sw.add_theme_font_override("font", fb)
		sw.add_theme_color_override("font_color", INK); sw.add_theme_color_override("font_hover_color", INK); sw.add_theme_color_override("font_pressed_color", INK)
	elif col == "":
		sw.text = "Off"; sw.add_theme_font_size_override("font_size", 12)
	for st in ["normal", "hover", "pressed"]: sw.add_theme_stylebox_override(st, s)
	sw.pressed.connect(func(): Haptics.tick(8); cb.call())
	return sw

func _lock_txt(it: Dictionary) -> String:
	if Progress.owned(it.id): return ""
	if it.src == "lvl": return "Lv%d" % it.lvl
	if it.src == "shop": return "$" + (str(int(it.price / 1000)) + "k" if it.price >= 1000 else str(it.price))
	return "WK"

var style_msg := ""
func _try_item(it: Dictionary, apply: Callable) -> void:
	if Progress.owned(it.id):
		style_msg = ""; apply.call(); return
	if it.src == "lvl": style_msg = "%s unlocks at level %d." % [it.name, it.lvl]
	elif it.src == "weekly": style_msg = "%s is a weekly challenge reward." % it.name
	elif Save.S.money < it.price: style_msg = "%s costs %s." % [it.name, D.money(it.price)]
	else:
		confirm("Buy %s (%s) for %s?" % [it.name, Progress.cat_name(it.cat), D.money(it.price)], func():
			Save.S.money -= it.price; Progress.grant(it.id); style_msg = ""; apply.call(), "Buy")
		return
	style_screen()

func style_screen() -> void:
	screen = "style_screen"; layout("Style", "garage")
	var c: Dictionary = Save.S.cars[Save.S.current]; var sty := Progress.style_of(c)
	var save_sty := func(k: String, v) -> void:
		sty[k] = v; c.style = sty; Save.save(); main_ref.refresh_show(); style_screen()
	if style_msg != "": body.add_child(lbl(style_msg, 15, Color("e8590c"), fb, true))
	var flow := func() -> HFlowContainer:
		var f := HFlowContainer.new(); f.add_theme_constant_override("h_separation", 8); f.add_theme_constant_override("v_separation", 8); body.add_child(f); return f
	h4("Paint")
	var f: HFlowContainer = flow.call()
	for p in D.PAINTS:
		f.add_child(_swatch(p, p == c.paint, "", func():
			style_msg = ""; c.paint = p; Save.save(); main_ref.refresh_show(); style_screen()))
	for it in Progress.COS.filter(func(x): return x.cat == "paint"):
		f.add_child(_swatch(it.val, it.val == c.paint, _lock_txt(it), func(): _try_item(it, func():
			c.paint = it.val; Save.save(); main_ref.refresh_show(); style_screen())))
	h4("Livery")
	f = flow.call()
	for it in Progress.COS.filter(func(x): return x.cat == "livery"):
		var lt := _lock_txt(it)
		f.add_child(btn(it.name + ("  ·  " + lt if lt != "" else ""), func(): _try_item(it, func(): save_sty.call("liv", it.val)),
			"primary" if int(sty.liv) == it.val else "", false, 15))
	if int(sty.liv) != 0:
		h4("Livery colour")
		f = flow.call()
		for p in Progress.paints():
			f.add_child(_swatch(p, p == sty.p2, "", func(): style_msg = ""; save_sty.call("p2", p)))
	for e in [["rims", "Wheels", "rim"], ["lettering", "Tyre lettering", "txt"], ["glow", "Underglow", "glow"]]:
		h4(e[1])
		f = flow.call()
		for it in Progress.COS.filter(func(x): return x.cat == e[0]):
			f.add_child(_swatch(it.val, it.val == sty[e[2]], _lock_txt(it), func(): _try_item(it, func(): save_sty.call(e[2], it.val))))
	body.add_child(lbl("Lv = unlocks at that level · $ = buy · WK = weekly challenge reward", 13, MUTED, null, true))

func challenges() -> void:
	screen = "challenges"; layout("Challenges", "title")
	Progress.refresh()
	var st: Dictionary = Save.S.get("streak", {})
	if int(st.get("n", 0)) > 0: body.add_child(lbl("Daily streak: %d day%s · first race each day pays a bonus" % [st.n, "" if st.n == 1 else "s"], 15, Color("e8590c"), fb, true))
	for grp in [["daily", "Today", false], ["weekly", "This week (resets Monday)", true]]:
		h4(grp[1])
		for c in Save.S.ch[grp[0]]:
			var v := VBoxContainer.new(); v.add_theme_constant_override("separation", 2); body.add_child(v)
			var h := hbox(8); v.add_child(h)
			var t := lbl(("Done · " if c.done else "") + c.txt, 16, Color("16a36a") if c.done else INK, fb, true); t.size_flags_horizontal = Control.SIZE_EXPAND_FILL; h.add_child(t)
			var rw := Progress.weekly_reward() if grp[2] else Progress.daily_reward(c)
			h.add_child(lbl(D.money(rw.cash) + " · %d XP" % rw.xp + (" · item" if rw.get("item", false) else ""), 13, MUTED))
			if c.n > 1 and not c.done: v.add_child(meter("", float(c.prog) / c.n, MAG, "%d/%d" % [c.prog, c.n]))

func rewards_block(rep: Dictionary, cash: int) -> void:
	h4("Rewards")
	if cash > 0: body.add_child(lbl("Prize money  +" + D.money(cash), 16, INK, fb))
	if rep.streak > 0: body.add_child(lbl("Day %d streak bonus  +%s" % [rep.streak, D.money(rep.streak_cash)], 16, Color("e8590c"), fb))
	var xl := []
	for l in rep.xp_lines: xl.append(l[0] + (" +%d" % l[1] if l[1] > 0 else ""))
	body.add_child(lbl("+%d XP   " % rep.xp + " · ".join(xl), 15, MUTED, null, true))
	for c in rep.challenges:
		body.add_child(lbl("Challenge done: %s  +%s, +%d XP%s" % [c.txt, D.money(c.cash), c.xp, ("  · unlocked " + c.item) if c.item != "" else ""], 15, Color("16a36a"), fb, true))
	for L in rep.levels:
		body.add_child(lbl("LEVEL %d!  +%s%s" % [L.lv, D.money(L.cash), ("  · unlocked " + ", ".join(L.items)) if not L.items.is_empty() else ""], 17, MAG, fi, true))
	body.add_child(level_bar())

func garage() -> void:
	screen = "garage"; style_msg = ""; layout("Garage", "title")
	var id: String = Save.S.current; var c: Dictionary = Save.S.cars[id]; var spec := D.car_by_id(id)
	var th := hbox(10); th.add_child(lbl(spec.name, 26, INK, fi)); th.add_child(lbl(spec.cls, 15, MUTED)); body.add_child(th)
	var stb := btn("Paint & style  ›", style_screen, "primary", false, 17); stb.custom_minimum_size = Vector2(0, 50); body.add_child(stb)
	condition_block(id)
	h4("Performance")
	for st in Save.car_stats(id, c.up): body.add_child(meter(st[0], st[1]))
	h4("Upgrades")
	for u in D.UPGRADES:
		var lv: int = c.up[u.id]; var cost := Save.up_cost(id, lv); var mx := lv >= D.MAX_UP
		var row := hbox(10); body.add_child(row)
		var col := VBoxContainer.new(); col.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(col)
		var t := hbox(8); t.add_child(lbl(u.name, 17, INK, fb)); t.add_child(pips(lv, D.MAX_UP)); col.add_child(t)
		col.add_child(lbl(u.desc, 13, MUTED))
		row.add_child(btn("Maxed" if mx else D.money(cost), func():
			if Save.S.money >= cost and c.up[u.id] < D.MAX_UP:
				Save.S.money -= cost; c.up[u.id] += 1; Save.save(); garage(), "", mx or Save.S.money < cost, 15))
	h4("Showroom")
	for cs in D.CARS:
		var own: bool = Save.S.cars.has(cs.id); var cur: bool = cs.id == id
		var row := hbox(10); body.add_child(row)
		var col := VBoxContainer.new(); col.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(col)
		col.add_child(lbl(cs.name, 17, INK, fb))
		col.add_child(lbl("%s · %d kW · %s" % [cs.cls, cs.power, "AWD" if cs.drive == "A" else ("FWD" if cs.drive == "F" else "RWD")], 13, MUTED))
		if cur: row.add_child(lbl("Driving", 15, MAG, fb))
		elif own: row.add_child(btn("Drive", func():
			Save.S.current = cs.id; Save.save(); main_ref.refresh_show(); garage(), "", false, 15))
		else: row.add_child(btn(D.money(cs.price), func():
			if Save.S.money >= cs.price:
				Save.S.money -= cs.price; Save.S.cars[cs.id] = { "up": Save.fresh_up(), "dmg": null, "paint": c.paint }; Save.S.current = cs.id; Save.save(); main_ref.refresh_show(); garage(), "primary", Save.S.money < cs.price, 15))

func career() -> void:
	screen = "career"; layout("Career", "title")
	for i in D.TIERS.size():
		var t: Dictionary = D.TIERS[i]; var locked: bool = i > Save.S.unlocked
		var in_prog: bool = Save.S.champ != null and Save.S.champ.tier == i; var won = Save.S.won.get(str(i))
		var status := "Locked — finish top 3 in the previous series" if locked else ("In progress · round %d of %d" % [Save.S.champ.round + 1, t.rounds.size()] if in_prog else ("Best finish: P%d" % won if won else "Open"))
		var names := []
		for r in t.rounds: names.append(D.track_by_id(r.track).name)
		var b := Button.new(); b.disabled = locked; b.custom_minimum_size = Vector2(0, 104); b.alignment = HORIZONTAL_ALIGNMENT_LEFT
		b.text = "%d   %s\n     %s\n     %s   ·   %s per win" % [i + 1, t.name, " · ".join(names), status, D.money(D.PRIZES[0] * t.mult)]
		b.add_theme_font_size_override("font_size", 16)
		if in_prog:
			var s: StyleBoxFlat = theme_.get_stylebox("normal", "Button").duplicate(); s.border_color = MAG; s.set_border_width_all(2); b.add_theme_stylebox_override("normal", s)
		var ti := i
		b.pressed.connect(func():
			Haptics.tick(8); Sound.click(); champ(ti))
		body.add_child(b)

func new_champ(ti: int) -> void:
	var t: Dictionary = D.TIERS[ti]; var names := D.DRIVERS.duplicate(); names.shuffle(); names = names.slice(0, 8)
	var cols := D.AI_COLORS.duplicate(); cols.shuffle()
	var up := { "engine": t.aiUp, "tyres": t.aiUp, "brakes": t.aiUp, "aero": t.aiUp, "chassis": t.aiUp }
	var drivers := []; var pts := { "You": 0 }
	for k in names.size():
		drivers.append({ "name": names[k], "carId": t.ai[k % t.ai.size()], "color": cols[k % cols.size()], "skill": t.skill[0] + randf() * (t.skill[1] - t.skill[0]), "up": up })
		pts[names[k]] = 0
	Save.S.champ = { "tier": ti, "round": 0, "drivers": drivers, "pts": pts }; Save.save()

func standings(ch: Dictionary) -> void:
	var rows := []
	for n in ch.pts: rows.append([n, ch.pts[n]])
	rows.sort_custom(func(a, b): return a[1] > b[1])
	for k in rows.size():
		var r := hbox(10); body.add_child(r)
		var me: bool = rows[k][0] == "You"
		r.add_child(lbl(str(k + 1), 16, MAG if me else MUTED, fb)); var n := lbl(rows[k][0], 16, INK, fb if me else null); n.size_flags_horizontal = Control.SIZE_EXPAND_FILL; r.add_child(n)
		r.add_child(lbl(str(rows[k][1]), 16, INK, fb))

var cur_tier := 0
func champ_screen() -> void: champ(cur_tier)

func champ(ti: int) -> void:
	cur_tier = ti; screen = "champ_screen"
	var t: Dictionary = D.TIERS[ti]; layout(t.name, "career")
	var ch = Save.S.champ; var in_this: bool = ch != null and ch.tier == ti; var other: bool = ch != null and ch.tier != ti
	var id: String = Save.S.current
	body.add_child(lbl("Points: %s. Top 3 overall unlocks the next series. Damage carries between races." % " · ".join(D.POINTS.map(func(p): return str(p))), 14, MUTED, null, true))
	var ai_names := []
	for a in t.ai: ai_names.append(D.car_by_id(a).name)
	body.add_child(lbl("Rivals drive the %s. You're in the %s." % [" and ".join(ai_names), D.car_by_id(id).name], 14, MUTED, null, true))
	for k in t.rounds.size():
		var r: Dictionary = t.rounds[k]
		var done: bool = in_this and k < ch.round; var nxt: bool = in_this and k == ch.round
		body.add_child(lbl(("Done · " if done else ("Next › " if nxt else "")) + "%s · %d laps" % [D.track_by_id(r.track).name, r.laps], 17, MAG if nxt else (MUTED if done else INK), fb))
	if in_this:
		h4("Standings"); standings(ch)
	h4("Your car"); condition_block(id)
	if other:
		body.add_child(lbl("You're mid-way through %s." % D.TIERS[ch.tier].name, 15, Color("e5484d"), fb))
		body.add_child(btn("Abandon it and start this one", func():
			Save.S.champ = null; Save.save(); champ(ti)))
	else:
		body.add_child(pin(big("Race round %d" % (ch.round + 1) if in_this else "Start championship", func():
			if not in_this: new_champ(ti)
			race_champ(), true, not Save.driveable(Save.S.cars[id].dmg))))

func race_champ() -> void:
	var ch: Dictionary = Save.S.champ; var t: Dictionary = D.TIERS[ch.tier]; var rd: Dictionary = t.rounds[ch.round]; var c: Dictionary = Save.S.cars[Save.S.current]
	var me := { "name": "You", "isPlayer": true, "carId": Save.S.current, "color": c.paint, "up": c.up, "dmg": c.dmg, "style": Progress.style_of(Save.S.cars[Save.S.current]) }
	var ais := []
	for d in ch.drivers: ais.append(d.duplicate())
	var order: Array
	if ch.round == 0:
		ais.shuffle(); order = ais; order.insert(4, me)
	else:
		order = ais + [me]; order.sort_custom(func(a, b): return ch.pts[a.name] < ch.pts[b.name])
	start_race.emit({ "mode": "career", "trackId": rd.track, "laps": rd.laps, "grid": order, "weather": D.random_weather(), "time": D.random_time() })

func after_champ(out: Dictionary) -> void:
	var ch: Dictionary = Save.S.champ; var t: Dictionary = D.TIERS[ch.tier]; var c: Dictionary = Save.S.cars[Save.S.current]
	c.dmg = out.dmg
	var qq := Save.repair_quote(Save.S.current)
	if qq.body + qq.wheels + qq.mech == 0 and (out.dmg.dents as Array).is_empty(): c.dmg = null
	var earned := 0.0
	for r in out.results:
		if not r.dnf: ch.pts["You" if r.isPlayer else r.name] += D.POINTS[r.pos - 1]
	if not out.dnf: earned = D.PRIZES[out.playerPos - 1] * t.mult
	Save.S.money += earned; ch.round += 1
	var finale = null
	if ch.round >= t.rounds.size():
		var st := []
		for n in ch.pts: st.append([n, ch.pts[n]])
		st.sort_custom(func(a, b): return a[1] > b[1])
		var place := 1
		for k in st.size(): if st[k][0] == "You": place = k + 1
		var bonus: int = t.bonus[place - 1] if place <= 3 else 0; Save.S.money += bonus
		var key := str(ch.tier)
		if not Save.S.won.has(key) or place < Save.S.won[key]: Save.S.won[key] = place
		var unlock: bool = place <= 3 and ch.tier == Save.S.unlocked and Save.S.unlocked < D.TIERS.size() - 1
		if unlock: Save.S.unlocked += 1
		finale = { "place": place, "bonus": bonus, "unlock": unlock, "ch": ch.duplicate(true) }
		Save.S.champ = null
	Save.save()
	results(out, { "earned": earned, "mode": "career", "finale": finale, "tier": t })

func results(out: Dictionary, info: Dictionary) -> void:
	screen = "title"; layout("Results", "")
	if main_ref: main_ref.showroom.podium(0 if out.dnf else int(out.playerPos))
	var head := hbox(14); body.add_child(head)
	head.add_child(lbl("DNF" if out.dnf else "P%d" % out.playerPos, 54, MAG, fi))
	var hv := VBoxContainer.new(); head.add_child(hv)
	if out.best != null: hv.add_child(lbl("Best lap " + D.fmt_time(out.best), 16, MUTED))
	if info.mode == "career": hv.add_child(lbl("No prize money" if out.dnf else "+" + D.money(info.earned), 20, INK, fb))
	if out.has("rep"): rewards_block(out.rep, int(info.get("cash", 0)))
	for r in out.results:
		var row := hbox(10); body.add_child(row)
		row.add_child(lbl("DNF" if r.dnf else str(r.pos), 16, MAG if r.isPlayer else MUTED, fb))
		var dot := ColorRect.new(); dot.color = Color.html(r.color); dot.custom_minimum_size = Vector2(12, 12); dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER; row.add_child(dot)
		var n := lbl(("You" if r.isPlayer else r.name) + "  ", 16, INK, fb if r.isPlayer else null); row.add_child(n)
		var cn := lbl(r.carName, 13, MUTED); cn.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(cn)
		row.add_child(lbl(D.fmt_time(r.time) if r.time != null else ("" if r.dnf else "+lap"), 15, INK))
		if info.mode == "career": row.add_child(lbl(str(0 if r.dnf else D.POINTS[r.pos - 1]), 15, MAG, fb))
	h4("Damage this race")
	var rep: Dictionary = out.report
	var items: Array = rep.lost.map(func(l): return l + " torn off") + rep.list
	if items.is_empty(): body.add_child(lbl("Clean race, not a scratch that matters.", 15, MUTED))
	for it in items: body.add_child(lbl("• " + it, 15, MUTED))
	body.add_child(lbl("Damage carries over. Repair in the garage." if info.mode == "career" else "Quick race: damage and results are not kept.", 14, MUTED))
	if info.get("finale") != null:
		var f: Dictionary = info.finale
		h4("%s — final standings: P%d" % [info.tier.name, f.place])
		if f.bonus: body.add_child(lbl("Championship bonus " + D.money(f.bonus), 16, INK, fb))
		if f.unlock: body.add_child(lbl("New series unlocked: " + D.TIERS[Save.S.unlocked].name, 16, Color("16a36a"), fb))
		elif f.place > 3: body.add_child(lbl("Finish top 3 to unlock the next series.", 15, MUTED))
		standings(f.ch)
	var act := hbox(10); body.add_child(pin(act))
	if info.mode == "career":
		var nb := big("Next round" if Save.S.champ != null else "Career", func():
			if Save.S.champ != null: champ(Save.S.champ.tier)
			else: career(), true); nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL; act.add_child(nb)
		var gb := big("Garage", garage); gb.size_flags_horizontal = Control.SIZE_EXPAND_FILL; act.add_child(gb)
	else:
		var nb := big("Race again", main_ref.retry, true); nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL; act.add_child(nb)
		var cb2 := big("Change race", quick); cb2.size_flags_horizontal = Control.SIZE_EXPAND_FILL; act.add_child(cb2)
		var mb := big("Menu", title); mb.size_flags_horizontal = Control.SIZE_EXPAND_FILL; act.add_child(mb)

# ---------------- time trials and the daily race ----------------
var tsel := "harbour"

func _you() -> Dictionary:
	var c: Dictionary = Save.S.cars[Save.S.current]
	return { "name": "You", "isPlayer": true, "carId": Save.S.current, "color": c.paint, "up": c.up, "dmg": null, "style": Progress.style_of(c) }

func _medal_lbl(m: int, sz := 15) -> Label:
	return lbl(Trial.MEDALS[m] if m > 0 else "No medal", sz, Color.html(Trial.MEDAL_COL[m]) if m > 0 else MUTED, fb)

func trials() -> void:
	screen = "trials"; layout("Time trial", "title")
	body.add_child(lbl("Three laps alone, timed from the line. Race the ghost of your best lap and earn bronze, silver and gold on every track.", 15, MUTED, null, true))
	h4("Track")
	var f := HFlowContainer.new(); f.add_theme_constant_override("h_separation", 8); f.add_theme_constant_override("v_separation", 8); body.add_child(f)
	for t in D.TRACKS:
		var m := Trial.medal(t.id)
		var b := btn(t.name + ("  " + ["", "●", "●●", "●●●"][m] if m > 0 else ""), func(): tsel = t.id; trials(), "primary" if t.id == tsel else "", false, 15)
		if m > 0 and t.id != tsel: b.add_theme_color_override("font_color", Color.html(Trial.MEDAL_COL[m]))
		f.add_child(b)
	var tg := Trial.targets(tsel, Save.S.current)
	var pb := Trial.best(tsel); var m := Trial.medal(tsel)
	h4("%s in your %s" % [D.track_by_id(tsel).name, D.car_by_id(Save.S.current).name])
	var g := GridContainer.new(); g.columns = 3; g.add_theme_constant_override("h_separation", 22); body.add_child(g)
	for k in [3, 2, 1]:
		g.add_child(lbl(Trial.MEDALS[k], 15, Color.html(Trial.MEDAL_COL[k]), fb))
		g.add_child(lbl(D.fmt_time(tg[k - 1]), 15, INK))
		g.add_child(lbl(("+" + D.money(Trial.MEDAL_CASH[k])) if m < k else "won", 14, MUTED))
	var pr := hbox(12); body.add_child(pr)
	pr.add_child(lbl("Your best  " + (D.fmt_time(pb) if pb > 0 else "—"), 16, INK, fb)); pr.add_child(_medal_lbl(m))
	body.add_child(pin(big("Start", func():
		var tid := tsel
		main_ref.again = func(): _trial_go(tid)
		_trial_go(tid), true)))

func _trial_go(tid: String) -> void:
	var rec := Trial.rec(tid)
	start_race.emit({ "mode": "trial", "trackId": tid, "laps": 3, "grid": [_you()], "weather": "clear", "time": "day",
		"targets": Trial.targets(tid, Save.S.current), "pb": Trial.best(tid), "ghost": rec.get("ghost", PackedFloat32Array()), "ghost_car": rec.get("car", "") })

func daily_race() -> void:
	screen = "daily"; layout("Daily race", "title")
	var d := Trial.daily(); var st := Trial.daily_state()
	var tg := Trial.targets(d.track, Save.S.current, d.weather, d.time)
	body.add_child(lbl("A new challenge every day, the same for every driver.", 15, MUTED, null, true))
	body.add_child(lbl("%s · %s · %s" % [d.name, D.TOD[d.time].name, D.WX[d.weather].name], 24, INK, fi))
	body.add_child(lbl("Set a lap under %s for %s and %d XP. Three laps per run, as many runs as you like." % [D.fmt_time(tg[1]), D.money(d.cash), d.xp], 17, INK, fb, true))
	var r := hbox(14); body.add_child(r)
	r.add_child(lbl("Today's best  " + (D.fmt_time(st.best) if st.best > 0 else "—"), 16, INK))
	r.add_child(lbl("Reward collected" if st.paid else "Not beaten yet", 15, Color("16a36a") if st.paid else MUTED, fb))
	body.add_child(lbl("Your %s, fresh. Come back tomorrow for a new track." % D.car_by_id(Save.S.current).name, 14, MUTED, null, true))
	body.add_child(pin(big("Race", func():
		main_ref.again = _daily_go
		_daily_go(), true)))

func _daily_go() -> void:
	var d := Trial.daily(); var rec := Trial.rec("daily:" + d.key)
	start_race.emit({ "mode": "daily", "trackId": d.track, "laps": 3, "grid": [_you()], "weather": d.weather, "time": d.time, "daily": d,
		"targets": Trial.targets(d.track, Save.S.current, d.weather, d.time), "pb": float(rec.get("best", 0.0)), "ghost": rec.get("ghost", PackedFloat32Array()), "ghost_car": rec.get("car", "") })

func trial_results(out: Dictionary, info: Dictionary) -> void:
	screen = "title"; layout("Daily race" if info.mode == "daily" else "Time trial", "")
	var r: Dictionary = info.rec; var lap: float = info.lap; var tg: Array = info.targets
	var head := hbox(16); body.add_child(head)
	head.add_child(lbl(D.fmt_time(lap) if lap > 0 else "No lap", 48, MAG, fi))
	var hv := VBoxContainer.new(); head.add_child(hv)
	if lap > 0:
		if r.pb: hv.add_child(lbl("New personal best!" + (" (%.2f faster)" % (r.pb_before - lap) if r.pb_before > 0 else ""), 17, Color("16a36a"), fb))
		elif r.pb_before > 0: hv.add_child(lbl("Best %s (+%.2f)" % [D.fmt_time(r.pb_before), lap - r.pb_before], 16, MUTED))
		var got := Trial.medal_of(lap, tg)
		hv.add_child(_medal_lbl(got, 18))
	if info.mode == "daily":
		var d: Dictionary = info.daily
		if info.daily_paid: body.add_child(lbl("Daily race beaten: +%s and %d XP" % [D.money(d.cash), d.xp], 17, INK, fb))
		elif Trial.daily_state().paid: body.add_child(lbl("Today's reward is already collected. New track tomorrow.", 15, MUTED, null, true))
		else: body.add_child(lbl("Target %s: %s to go." % [D.fmt_time(tg[1]), ("%.2fs" % (lap - tg[1])) if lap > 0 else "set a lap"], 16, INK, null, true))
	else:
		var g := GridContainer.new(); g.columns = 2; g.add_theme_constant_override("h_separation", 22); body.add_child(g)
		for k in [3, 2, 1]:
			g.add_child(lbl(Trial.MEDALS[k], 15, Color.html(Trial.MEDAL_COL[k]), fb)); g.add_child(lbl(D.fmt_time(tg[k - 1]), 15, INK))
		if r.cash > 0: body.add_child(lbl("New medal: +" + D.money(r.cash), 17, INK, fb))
	if out.has("rep"): rewards_block(out.rep, 0)
	var act := hbox(10); body.add_child(pin(act))
	var nb := big("Try again", main_ref.retry, true); nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL; act.add_child(nb)
	var tb := big("Tracks" if info.mode == "trial" else "Menu", trials if info.mode == "trial" else title); tb.size_flags_horizontal = Control.SIZE_EXPAND_FILL; act.add_child(tb)

func chips(opts: Array, cur, cb: Callable) -> void:
	var f := HFlowContainer.new(); f.add_theme_constant_override("h_separation", 8); f.add_theme_constant_override("v_separation", 8); body.add_child(f)
	for o in opts:
		var b := btn(o[1], func(): cb.call(o[0]), "primary" if o[0] == cur else "", false, 15)
		f.add_child(b)

func quick() -> void:
	screen = "quick"; layout("Quick race", "title")
	h4("Track"); chips(D.TRACKS.map(func(t): return [t.id, t.name]), q.track, func(v):
		q.track = v; quick())
	h4("Length"); chips([[2, "2 laps"], [3, "3 laps"], [5, "5 laps"]], q.laps, func(v):
		q.laps = v; quick())
	var tiers := []
	for i in D.TIERS.size(): tiers.append([i, D.TIERS[i].name])
	h4("Rivals"); chips(tiers, q.lvl, func(v):
		q.lvl = v; quick())
	var tods := []
	for k in D.TOD: tods.append([k, D.TOD[k].name])
	tods.append(["random", "Random"])
	h4("Time of day"); chips(tods, q.tm, func(v):
		q.tm = v; quick())
	var wxs := []
	for k in D.WX: wxs.append([k, D.WX[k].name])
	wxs.append(["random", "Random"])
	h4("Weather"); chips(wxs, q.wx, func(v):
		q.wx = v; quick())
	body.add_child(lbl("You drive your %s in fresh condition. 8 AI rivals. Damage doesn't carry over." % D.car_by_id(Save.S.current).name, 14, MUTED, null, true))
	body.add_child(pin(big("Race", func():
		main_ref.again = _quick_go; _quick_go(), true)))

func _quick_go() -> void:
		var t: Dictionary = D.TIERS[q.lvl]; var c: Dictionary = Save.S.cars[Save.S.current]
		var up := { "engine": t.aiUp, "tyres": t.aiUp, "brakes": t.aiUp, "aero": t.aiUp, "chassis": t.aiUp }
		var names := D.DRIVERS.duplicate(); names.shuffle(); var cols := D.AI_COLORS.duplicate(); cols.shuffle()
		var grid := []
		for k in 8: grid.append({ "name": names[k], "carId": t.ai[randi() % t.ai.size()], "color": cols[k], "up": up, "skill": t.skill[0] + randf() * (t.skill[1] - t.skill[0]) })
		grid.insert(4, { "name": "You", "isPlayer": true, "carId": Save.S.current, "color": c.paint, "up": c.up, "dmg": null, "style": Progress.style_of(Save.S.cars[Save.S.current]) })
		start_race.emit({ "mode": "quick", "trackId": q.track, "laps": q.laps, "grid": grid,
			"weather": D.random_weather() if q.wx == "random" else q.wx, "time": D.random_time() if q.tm == "random" else q.tm })
