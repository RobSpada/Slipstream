extends Control
## Menus: title, garage (paint, condition & repairs, upgrades, buy/drive cars), career tiers, championship,
## quick race setup and results. The 3D showroom shows through on the left.

signal start_race(cfg: Dictionary)

# ---- the look: dark "pit wall" glass, magenta for what you press, yellow for money and highlights, slanted
# buttons and bold italic type (racing livery, not a settings app)
const MAG := Color("c25bd6")   # orchid accent: the game's magenta, a little calmer
const MAG_HI := Color("d47ee4")
const INK := Color("f7f3ec")
const MUTED := Color("a3a9c2")
const YEL := Color("f6c453")
const GOOD := Color("62d49b")
const BAD := Color("f2727a")
const WARN := Color("f4a25a")
const CARD := Color("262c45")
const CARD_HI := Color("313a5c")
const BG := Color(0.105, 0.12, 0.2, 0.93)   # deep dusk navy
const SK := 0.0   # slant of buttons and plates (none: the calm look is upright and rounded)
var theme_: Theme
var fb: FontVariation; var fi: FontVariation; var fr: FontVariation; var fcap: FontVariation
var q := { "track": "harbour", "laps": 3, "lvl": 0, "wx": "clear", "tm": "day", "kind": "road" }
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
	var base: Font = load("res://fonts/Saira.ttf")
	var tag := func(k: String) -> int: return TextServerManager.get_primary_interface().name_to_tag(k)
	fr = FontVariation.new(); fr.base_font = base; fr.variation_opentype = { tag.call("wght"): 500 }
	fb = FontVariation.new(); fb.base_font = base; fb.variation_opentype = { tag.call("wght"): 700 }
	fi = FontVariation.new(); fi.base_font = base; fi.variation_opentype = { tag.call("wght"): 720 }   # upright display face
	fcap = FontVariation.new(); fcap.base_font = base; fcap.variation_opentype = { tag.call("wght"): 700 }; fcap.spacing_glyph = 2
	theme_ = Theme.new(); theme_.default_font = fr; theme_.default_font_size = 18
	theme_.set_stylebox("normal", "Button", _sb(CARD, 12, 14, SK, Color(0, 0, 0, 0.35)))
	theme_.set_stylebox("hover", "Button", _sb(CARD_HI, 12, 14, SK, Color(0, 0, 0, 0.35)))
	theme_.set_stylebox("pressed", "Button", _sb(CARD_HI.lightened(0.08), 12, 14, SK, Color(0, 0, 0, 0.0)))
	theme_.set_stylebox("disabled", "Button", _sb(Color("20253b"), 12, 14, SK))
	theme_.set_stylebox("focus", "Button", StyleBoxEmpty.new())
	theme_.set_color("font_color", "Button", INK); theme_.set_color("font_disabled_color", "Button", Color("666d88"))
	theme_.set_color("font_hover_color", "Button", INK); theme_.set_color("font_pressed_color", "Button", INK)
	theme_.set_font("font", "Button", fb)
	theme_.set_color("font_color", "Label", INK)
	theme_.set_stylebox("panel", "PanelContainer", _sb(BG, 14, 20))
	theme = theme_

## make a label's text shrink (never below min_px) until it fits the width its container gives it
func fit(l: Label, min_px := 9) -> Label:
	l.clip_text = true
	var f0: int = l.get_theme_font_size("font_size")
	l.set_meta("fs0", f0)
	var refit := func():
		if not is_instance_valid(l) or l.size.x < 4: return
		var f: Font = l.get_theme_font("font"); var sz: int = l.get_meta("fs0")
		while sz > min_px and f.get_string_size(l.text, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x > l.size.x - 1:
			sz -= 1
		if sz != l.get_theme_font_size("font_size"): l.add_theme_font_size_override("font_size", sz)
	l.resized.connect(refit); refit.call_deferred()
	return l

## the same for a button's own text (its width comes from the layout, not from the text)
func fit_btn(b: Button, min_px := 11) -> Button:
	b.clip_text = true
	b.set_meta("fs0", b.get_theme_font_size("font_size"))
	var refit := func():
		if not is_instance_valid(b) or b.size.x < 4: return
		var sb: StyleBox = b.get_theme_stylebox("normal"); var room: float = b.size.x - sb.get_margin(SIDE_LEFT) - sb.get_margin(SIDE_RIGHT)
		var f: Font = b.get_theme_font("font"); var sz: int = b.get_meta("fs0")
		while sz > min_px and f.get_string_size(b.text, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x > room:
			sz -= 1
		if sz != b.get_theme_font_size("font_size"): b.add_theme_font_size_override("font_size", sz)
	b.resized.connect(refit); refit.call_deferred()
	return b

## a flat box: colour, corner radius, padding, slant, and an optional darker bottom edge (a pressable lip)
func _sb(c: Color, rad := 6, pad := 12, skew := 0.0, lip := Color(0, 0, 0, 0)) -> StyleBoxFlat:
	var s := StyleBoxFlat.new(); s.bg_color = c; s.set_corner_radius_all(rad); s.skew = Vector2(skew, 0)
	s.content_margin_left = pad + absf(skew) * 20; s.content_margin_right = pad + absf(skew) * 20; s.content_margin_top = pad * 0.6; s.content_margin_bottom = pad * 0.6
	if lip.a > 0: s.border_width_bottom = 3; s.border_color = lip
	s.anti_aliasing = true
	return s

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
	match kind:
		"primary":
			b.add_theme_stylebox_override("normal", _sb(MAG, 12, 14, SK, MAG.darkened(0.4)))
			b.add_theme_stylebox_override("hover", _sb(MAG_HI, 12, 14, SK, MAG.darkened(0.4)))
			b.add_theme_stylebox_override("pressed", _sb(MAG.darkened(0.12), 12, 14, SK))
			for k in ["font_color", "font_hover_color", "font_pressed_color"]: b.add_theme_color_override(k, Color.WHITE)
		"dark":
			for st in ["normal", "hover", "pressed"]: b.add_theme_stylebox_override(st, _sb(Color("20253b") if st != "pressed" else Color("2a3150"), 12, 14, SK))
		"yellow":
			b.add_theme_stylebox_override("normal", _sb(YEL, 12, 14, SK, YEL.darkened(0.4))); b.add_theme_stylebox_override("hover", _sb(YEL.lightened(0.1), 12, 14, SK))
			b.add_theme_stylebox_override("pressed", _sb(YEL.darkened(0.1), 12, 14, SK))
			for k in ["font_color", "font_hover_color", "font_pressed_color"]: b.add_theme_color_override(k, Color("1f2236"))
		"link":
			for st in ["normal", "hover", "pressed"]: b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
			b.add_theme_color_override("font_color", MUTED)
	b.pressed.connect(func():
		Haptics.tick(8); Sound.click(); cb.call())
	return b

func big(t: String, cb: Callable, primary := false, disabled := false) -> Button:
	var b := btn(t.to_upper(), cb, "primary" if primary else "", disabled, 22); b.custom_minimum_size = Vector2(0, 60)
	b.add_theme_font_override("font", fi); fit_btn(b, 13); return b

## a rich button: icon, title and a line under it (title screen tiles, career cards)
func tile(icon: String, title_s: String, sub: String, cb: Callable, kind := "", h := 80.0, tsz := 22) -> Button:
	var b := btn("", cb, kind, false, 16); b.custom_minimum_size = Vector2(0, h)
	var m := MarginContainer.new(); _fill_parent(m); m.mouse_filter = Control.MOUSE_FILTER_IGNORE
	m.add_theme_constant_override("margin_left", int(16 + h * SK * 0.5)); m.add_theme_constant_override("margin_right", int(12 + h * SK * 0.5))
	b.add_child(m)
	var row := hbox(10); row.mouse_filter = Control.MOUSE_FILTER_IGNORE; m.add_child(row)
	if icon != "": row.add_child(Icon.make(icon, Color.WHITE if kind == "primary" else YEL, minf(h * 0.36, 36)))
	var v := VBoxContainer.new(); v.alignment = BoxContainer.ALIGNMENT_CENTER; v.size_flags_horizontal = Control.SIZE_EXPAND_FILL; v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.add_theme_constant_override("separation", 0); row.add_child(v)
	var tl := lbl(title_s.to_upper(), tsz, Color.WHITE, fi); tl.mouse_filter = Control.MOUSE_FILTER_IGNORE; v.add_child(fit(tl, 11))
	if sub != "":
		var sl := lbl(sub, 13, Color(1, 1, 1, 0.78) if kind == "primary" else MUTED, fb); sl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_child(fit(sl, 9))
	b.set_meta("row", row)
	return b

## level pips drawn as shapes (the menu font has no circle glyphs)
func pips(n: int, total: int) -> Control:
	var c := Control.new(); c.custom_minimum_size = Vector2(total * 15, 14); c.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	c.draw.connect(func():
		for k in total:
			var x := 2 + k * 15
			var q := PackedVector2Array([Vector2(x + 4, 1), Vector2(x + 13, 1), Vector2(x + 9, 13), Vector2(x, 13)])
			c.draw_colored_polygon(q, YEL if k < n else Color(1, 1, 1, 0.12)))
	return c

func hbox(sep := 10) -> HBoxContainer:
	var h := HBoxContainer.new(); h.add_theme_constant_override("separation", sep); return h

func meter(name: String, v: float, col := MAG, pct := "") -> Control:
	var h := hbox(10)
	if name != "":
		var l := lbl(name, 15, MUTED); l.custom_minimum_size = Vector2(150, 0); h.add_child(l)
	h.add_child(segbar(v, col))
	if pct != "": h.add_child(lbl(pct, 14, INK, fb))
	return h

## a segmented, slanted bar (like a rev counter)
func segbar(v: float, col := MAG, segs := 20, hgt := 12.0) -> Control:
	var bar := Control.new(); bar.custom_minimum_size = Vector2(0, hgt); bar.size_flags_horizontal = Control.SIZE_EXPAND_FILL; bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bar.draw.connect(func():
		var w := bar.size.x / segs; var on := int(round(clampf(v, 0, 1) * segs))
		if v > 0.01: on = maxi(on, 1)
		for k in segs:
			var x := k * w; var sl := hgt * 0.35
			var q := PackedVector2Array([Vector2(x + sl, 0), Vector2(x + w - 2, 0), Vector2(x + w - 2 - sl, hgt), Vector2(x, hgt)])
			bar.draw_colored_polygon(q, col if k < on else Color(1, 1, 1, 0.1)))
	return bar

# ---------------- paged panel ----------------
# Menus never scroll: after a screen is built its content is measured and split into pages that fit the panel,
# with Back / Next underneath. Headings stay with what follows them; the screen's main action is pinned below the
# pages so it is always on screen.
var pinbox: VBoxContainer; var nav: HBoxContainer; var nav_lbl: Label; var nav_prev: Button; var nav_next: Button
var pages: Array = []; var page_i := 0; var _layout_id := 0; var _last_screen := ""
var page_of := {}
var top_extra: Control = null   # something placed above the paged body (Paint & style's tabs)

var scroll: ScrollContainer
var scroll_of := {}

func layout(title: String, back: String, short_stage := false) -> VBoxContainer:
	clear_screen()
	if main_ref: main_ref.showroom.menu_side = true; main_ref.showroom.podium(0)
	var fresh := screen != _last_screen
	top_extra = null
	if fresh: page_of[screen] = 0
	if screen != "style_screen": _st_clear_preview()
	_last_screen = screen; _layout_id += 1
	_veil(0.4)
	var root := MarginContainer.new(); _fill_parent(root)
	for m in ["left", "right", "top", "bottom"]: root.add_theme_constant_override("margin_" + m, 18)
	add_child(root)
	if fresh: _enter(root)
	var row := hbox(18); root.add_child(row)
	var left := VBoxContainer.new(); left.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(left)
	var top := hbox(14); left.add_child(top)
	if back != "":
		var bb := btn("", func(): go(back), "dark", false, 20); bb.custom_minimum_size = Vector2(60, 56)
		var ic := Icon.make("back", Color.WHITE, 26); ic.set_anchors_and_offsets_preset(Control.PRESET_CENTER); ic.position -= Vector2(13, 13); bb.add_child(ic)
		top.add_child(bb)
	var tp := PanelContainer.new(); tp.add_theme_stylebox_override("panel", _sb(Color(0.105, 0.12, 0.2, 0.88), 12, 16, SK)); tp.size_flags_vertical = Control.SIZE_SHRINK_CENTER; top.add_child(tp)
	var tv := VBoxContainer.new(); tv.add_theme_constant_override("separation", 0); tp.add_child(tv)
	tv.add_child(lbl(title.to_upper(), 30, Color.WHITE, fi))
	tv.add_child(_slash(110))
	var sp := Control.new(); sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL; left.add_child(sp); sp.size_flags_vertical = Control.SIZE_EXPAND_FILL
	left.add_child(_wallet())
	panel = PanelContainer.new(); panel.custom_minimum_size = Vector2(580, 0); panel.size_flags_vertical = Control.SIZE_EXPAND_FILL; row.add_child(panel)
	var pv := VBoxContainer.new(); pv.add_theme_constant_override("separation", 10); panel.add_child(pv)
	body = VBoxContainer.new(); body.size_flags_horizontal = Control.SIZE_EXPAND_FILL; body.size_flags_vertical = Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation", 10)
	if Q.flag("scroll"):
		# (test only) one long scrolled list instead of Back / Next pages
		scroll = ScrollContainer.new(); scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL; scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
		scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED; scroll.scroll_deadzone = 12
		pv.add_child(scroll); scroll.add_child(body)
	else:
		body.clip_contents = true; pv.add_child(body)
	pinbox = VBoxContainer.new(); pinbox.add_theme_constant_override("separation", 8); pv.add_child(pinbox)
	nav = hbox(10); nav.visible = false; pv.add_child(nav)
	nav_prev = btn("‹  Back", func(): _show_page(page_i - 1), "dark", false, 17); nav_prev.custom_minimum_size = Vector2(130, 50); nav.add_child(nav_prev)
	nav_lbl = lbl("", 15, MUTED, fb); nav_lbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; nav_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL; nav.add_child(nav_lbl)
	nav_next = btn("Next  ›", func(): _show_page(page_i + 1), "", false, 17); nav_next.custom_minimum_size = Vector2(130, 50); nav.add_child(nav_next)
	body.modulate.a = 0.0; pinbox.modulate.a = 0.0
	_paginate.call_deferred(_layout_id)
	return body

## anchor to the whole screen with no offsets (set_anchors_and_offsets_preset on a node not yet in the tree
## sizes it to its minimum, which pushed the bottom of tall screens off the bottom edge)
func _fill_parent(c: Control) -> void:
	c.anchor_left = 0; c.anchor_top = 0; c.anchor_right = 1; c.anchor_bottom = 1
	c.offset_left = 0; c.offset_top = 0; c.offset_right = 0; c.offset_bottom = 0

## the brand slash under a screen title: a long magenta stroke and a short yellow one
func _slash(w: float) -> Control:
	var c := Control.new(); c.custom_minimum_size = Vector2(w, 7); c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	c.draw.connect(func():
		c.draw_colored_polygon(PackedVector2Array([Vector2(3, 0), Vector2(w * 0.72, 0), Vector2(w * 0.72 - 3, 6), Vector2(0, 6)]), MAG)
		c.draw_colored_polygon(PackedVector2Array([Vector2(w * 0.78 + 3, 0), Vector2(w, 0), Vector2(w - 3, 6), Vector2(w * 0.78, 6)]), YEL))
	return c

## money and level, bottom left of every screen
func _wallet() -> Control:
	var pc := PanelContainer.new(); pc.add_theme_stylebox_override("panel", _sb(Color(0.105, 0.12, 0.2, 0.85), 12, 12, SK)); pc.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	var h := hbox(10); pc.add_child(h)
	h.add_child(_plate("LV %d" % Progress.level(), MAG, 18))
	h.add_child(Icon.make("coin", YEL, 22))
	h.add_child(lbl(D.money(Save.S.money), 24, YEL, fi))
	return pc

## a slanted coloured plate with white italic text (level, positions, badges)
func _plate(t: String, c: Color, sz := 18, txt := Color.WHITE) -> Control:
	var l := lbl(t, sz, txt, fi); l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	var pc := PanelContainer.new(); pc.add_theme_stylebox_override("panel", _sb(c, 10, 10, SK)); pc.add_child(l); pc.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return pc

## a dark gradient over the right of the screen so the menu reads cleanly over the garage
func _veil(from: float) -> void:
	var veil := TextureRect.new(); var gt := GradientTexture2D.new(); var gg := Gradient.new()
	var dk := Color(0.04, 0.035, 0.06)
	gg.set_color(0, Color(dk, 0.0)); gg.set_color(1, Color(dk, 0.82)); gg.add_point(0.4, Color(dk, 0.55))
	gt.gradient = gg; gt.width = 256; gt.height = 4; veil.texture = gt; veil.stretch_mode = TextureRect.STRETCH_SCALE
	veil.set_anchors_preset(Control.PRESET_FULL_RECT); veil.anchor_left = from; veil.offset_left = 0; veil.offset_right = 0; veil.offset_top = -60; veil.offset_bottom = 60
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(veil)

## screens slide in from the right and fade up (a quarter of a second, eased)
func _enter(root: Control) -> void:
	# (offsets, not position: setting position on an anchored control re-fits its size)
	root.modulate.a = 0.0; root.offset_left = 36.0; root.offset_right = 36.0
	Sound.whoosh()
	var tw := create_tween().set_parallel(true).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)
	tw.tween_property(root, "modulate:a", 1.0, 0.22); tw.tween_property(root, "offset_left", 0.0, 0.28); tw.tween_property(root, "offset_right", 0.0, 0.28)

func pin(n: Control) -> Control:
	n.set_meta("pin", true); return n

func _paginate(id: int) -> void:
	for k in 3: await get_tree().process_frame
	if id != _layout_id or not is_instance_valid(body): return
	for c in body.get_children():
		if c.has_meta("pin"): c.reparent(pinbox)
	await get_tree().process_frame
	if id != _layout_id or not is_instance_valid(body): return
	if Q.flag("scroll"):
		# one long list: everything on the screen, scrolled; where it left off is kept for when you come back
		nav.visible = false
		scroll.scroll_vertical = int(scroll_of.get(screen, 0))
		if not scroll.get_v_scroll_bar().value_changed.is_connected(_remember_scroll): scroll.get_v_scroll_bar().value_changed.connect(_remember_scroll)
		body.modulate.a = 1.0; pinbox.modulate.a = 1.0
		return
	if id != _layout_id or not is_instance_valid(body): return
	var sb := panel.get_theme_stylebox("panel")
	var avail := size.y - 36.0 - (sb.get_minimum_size().y if sb else 0.0) - 20.0
	if pinbox.get_child_count() > 0: avail -= pinbox.get_combined_minimum_size().y + 10.0
	if is_instance_valid(top_extra) and top_extra.is_inside_tree(): avail -= top_extra.get_combined_minimum_size().y + 10.0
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

func _remember_scroll(v: float) -> void: scroll_of[screen] = v

func _show_page(i: int) -> void:
	if pages.is_empty(): return
	page_i = clampi(i, 0, pages.size() - 1); page_of[screen] = page_i
	for k in pages.size():
		for c in pages[k]: (c as Control).visible = k == page_i
	nav.visible = pages.size() > 1
	nav_lbl.text = "%d / %d" % [page_i + 1, pages.size()]
	nav_prev.disabled = page_i == 0; nav_next.disabled = page_i >= pages.size() - 1

func h4(t: String) -> void:
	var h := hbox(8); h.set_meta("hdr", true)
	var bar := ColorRect.new(); bar.color = MAG; bar.custom_minimum_size = Vector2(4, 14); bar.size_flags_vertical = Control.SIZE_SHRINK_CENTER; h.add_child(bar)
	h.add_child(lbl(t.to_upper(), 13, MUTED, fcap))
	body.add_child(h)

func go(where: String) -> void:
	call(where)

# ---------------- screens ----------------
func title() -> void:
	screen = "title"; clear_screen(); screen_kind_fresh = true
	if main_ref: main_ref.showroom.menu_side = false; main_ref.showroom.podium(0)
	_veil(0.36)
	var root := MarginContainer.new(); _fill_parent(root)
	for m in ["left", "right", "top", "bottom"]: root.add_theme_constant_override("margin_" + m, 26)
	add_child(root); _enter(root)
	var row := hbox(0); root.add_child(row)
	var sp := Control.new(); sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(sp)
	var col := VBoxContainer.new(); col.custom_minimum_size = Vector2(560, 0); col.alignment = BoxContainer.ALIGNMENT_CENTER; col.add_theme_constant_override("separation", 10); row.add_child(col)
	title_col = col
	# logo
	col.add_child(_wordmark("res://tex/wordmark.png", 560))
	# you: level, XP, streak, money
	var me := hbox(12); col.add_child(me)
	var lv := Progress.level()
	me.add_child(_plate("LV %d" % lv, MAG, 18))
	if lv < Progress.MAX_LEVEL:
		var xv := VBoxContainer.new(); xv.size_flags_horizontal = Control.SIZE_EXPAND_FILL; xv.add_theme_constant_override("separation", 2); me.add_child(xv)
		xv.add_child(lbl("%d / %d XP" % [Progress.xp(), Progress.need(lv)], 12, MUTED, fb))
		xv.add_child(segbar(float(Progress.xp()) / Progress.need(lv), MAG, 24, 9))
	else:
		var s2 := Control.new(); s2.size_flags_horizontal = Control.SIZE_EXPAND_FILL; me.add_child(s2)
	var st: Dictionary = Save.S.get("streak", {})
	if int(st.get("n", 0)) > 1 and (st.get("day", "") == Progress.day_key() or st.get("day", "") == Progress.day_key(-1)):
		me.add_child(Icon.make("flame", WARN, 20)); me.add_child(lbl(str(st.n), 18, WARN, fi))
	me.add_child(Icon.make("coin", YEL, 20)); me.add_child(lbl(D.money(Save.S.money), 22, YEL, fi))
	# career: the next thing to do, front and centre
	var sub := "Four championships · start with the Club Cup"
	if Save.S.champ != null:
		var ch: Dictionary = Save.S.champ; var t: Dictionary = D.TIERS[ch.tier]
		sub = "%s · round %d of %d · %s" % [t.name, ch.round + 1, t.rounds.size(), D.track_by_id(t.rounds[ch.round].track).name]
	elif Save.S.unlocked > 0: sub = "Next up: " + D.TIERS[Save.S.unlocked].name
	var cb0 := tile("trophy", "Career", sub + "  ·  Road · Rally · Oval", career, "primary", 92, 30)
	var chev := Icon.make("next", Color.WHITE, 28); (cb0.get_meta("row") as HBoxContainer).add_child(chev)
	col.add_child(cb0)
	var qr := hbox(10); col.add_child(qr)
	var dst := Trial.daily_state()
	for e in [["flag", "Quick race", "Any track", quick], ["clock", "Time trial", "Beat your ghost", trials], ["cal", "Daily", "Done today" if dst.paid else "New today", daily_race]]:
		var b0 := tile(e[0], e[1], e[2], e[3], "", 78, 19); b0.size_flags_horizontal = Control.SIZE_EXPAND_FILL; qr.add_child(b0)
		if e[1] == "Daily" and not dst.paid:
			var dotc := Control.new(); dotc.custom_minimum_size = Vector2(12, 12); dotc.mouse_filter = Control.MOUSE_FILTER_IGNORE
			dotc.draw.connect(func(): dotc.draw_circle(Vector2(6, 6), 6, YEL))
			dotc.set_anchors_preset(Control.PRESET_TOP_RIGHT); dotc.position = Vector2(-22, 10); b0.add_child(dotc)
	var gr := hbox(10); col.add_child(gr)
	Progress.refresh()
	var nd := 0
	for c in Save.S.ch.daily + Save.S.ch.weekly: if c.done: nd += 1
	var gb := tile("wrench", "Garage", D.car_by_id(Save.S.current).name, garage, "", 70, 19); gb.size_flags_horizontal = Control.SIZE_EXPAND_FILL; gr.add_child(gb)
	var cbt := tile("target", "Challenges", "%d of 6 done" % nd, challenges, "", 70, 19); cbt.size_flags_horizontal = Control.SIZE_EXPAND_FILL; gr.add_child(cbt)
	var sb := btn("", settings, "dark"); sb.custom_minimum_size = Vector2(70, 70)
	var gi := Icon.make("gear", MUTED, 30); gi.set_anchors_and_offsets_preset(Control.PRESET_CENTER); gi.position -= Vector2(15, 15); sb.add_child(gi)
	gr.add_child(sb)
	if not bool(Save.S.opt.get("tut", false)) and not welcomed:
		welcomed = true; _welcome.call_deferred()

var welcomed := false
## the game's name logo (tools/icon/wordmark.py), sized to a width
func _wordmark(path: String, w: float) -> TextureRect:
	var tr := TextureRect.new(); tr.texture = load(path)
	tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE; tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	var ts: Vector2 = tr.texture.get_size(); tr.custom_minimum_size = Vector2(w, w * ts.y / ts.x)
	tr.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	return tr

## first launch: a short welcome that leads straight into a coached first race
func _welcome() -> void:
	var dim := ColorRect.new(); dim.color = Color(0, 0, 0, 0.6); _fill_parent(dim); add_child(dim)
	var cc := CenterContainer.new(); _fill_parent(cc); dim.add_child(cc)
	var pc := PanelContainer.new(); pc.add_theme_stylebox_override("panel", _sb(Color("1d2236"), 16, 30)); cc.add_child(pc)
	var v := VBoxContainer.new(); v.add_theme_constant_override("separation", 12); v.custom_minimum_size = Vector2(540, 0); pc.add_child(v)
	v.add_child(lbl("WELCOME TO", 22, MUTED, fi)); v.add_child(_wordmark("res://tex/wordmark_plain.png", 420))
	v.add_child(_slash(140))
	v.add_child(lbl("Race touring cars, earn money and XP, upgrade and style your car, and climb four championships. Your first race comes with a few quick tips.", 17, MUTED, null, true))
	var h := hbox(10); v.add_child(h)
	var go_b := btn("START FIRST RACE", func(): dim.queue_free(); quick(), "primary", false, 20); go_b.add_theme_font_override("font", fi); go_b.custom_minimum_size = Vector2(0, 56); go_b.size_flags_horizontal = Control.SIZE_EXPAND_FILL; h.add_child(go_b)
	h.add_child(btn("Later", func(): dim.queue_free(), "dark", false, 16))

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
	_opt_row("Layout", ["Stick left", "Stick right"], [false, true], o.get("swap", false), func(v): o.swap = v)
	_opt_row("Side-by-side assist", ["On", "Off"], [true, false], o.get("sideassist", true), func(v): o.sideassist = v)
	_opt_row("Haptics", ["On", "Off"], [true, false], Save.S.get("haptics", true), func(v): Save.S.haptics = v)
	h4("Sound")
	_opt_row("Music", ["Off", "Low", "Medium", "High"], [0.0, 0.35, 0.7, 1.0], o.get("music", 0.7), func(v): o.music = v)
	_opt_row("Oval spotter voice", ["Off", "Low", "Medium", "High"], [0.0, 0.45, 0.85, 1.2], o.get("spotter", 0.85), func(v): o.spotter = v)
	_opt_row("Effects", ["Off", "Low", "Medium", "High"], [0.0, 0.4, 0.7, 1.0], o.get("sfx", 1.0), func(v): o.sfx = v)
	h4("Display")
	_opt_row("Speed", ["km/h", "mph"], [false, true], o.get("mph", false), func(v): o.mph = v)
	_opt_row("Graphics", ["Best", "Performance"], [false, true], o.get("perf", false), func(v): o.perf = v; o.qauto3 = 0)
	_opt_row("Slipstream trail", Race.WAKE_NAMES.slice(1), range(1, 10), int(Save.S.get("wake", 9)), func(v): Save.S.wake = v)
	_opt_row("Frame rate counter", ["Off", "On"], [false, true], o.get("fps", false), func(v): o.fps = v)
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
		g.add_child(lbl("%.1f ms" % r.avg, 15, INK if r == rows[0] else (GOOD if r.avg < base * 0.85 else INK)))
		g.add_child(lbl("%d" % int(round(1000.0 / maxf(r.avg, 0.1))), 15, INK))
		g.add_child(lbl("%d%%" % int(round(r.slow)), 15, INK))
		g.add_child(lbl("%.1f ms" % r.script, 15, INK))
	body.add_child(lbl("Frame = average time per frame (16.7 ms = smooth 60 fps). Slow = frames over 20 ms. Logic = the game's own code per frame. Take a screenshot of this screen.", 12, MUTED, null, true))

func confirm(msg: String, yes: Callable, yes_txt := "Erase") -> void:
	var dim := ColorRect.new(); dim.color = Color(0, 0, 0, 0.6); _fill_parent(dim); add_child(dim)
	var cc := CenterContainer.new(); _fill_parent(cc); dim.add_child(cc)
	var p := PanelContainer.new(); p.custom_minimum_size = Vector2(460, 0); p.add_theme_stylebox_override("panel", _sb(Color("1d2236"), 16, 26)); cc.add_child(p)
	var v := VBoxContainer.new(); v.add_theme_constant_override("separation", 16); p.add_child(v)
	v.add_child(lbl(msg, 19, INK, null, true))
	var h := hbox(10); v.add_child(h)
	var cn := btn("Cancel", func(): dim.queue_free(), "dark"); cn.size_flags_horizontal = Control.SIZE_EXPAND_FILL; h.add_child(cn)
	var d := btn(yes_txt, func():
		dim.queue_free(); yes.call(), "primary"); d.size_flags_horizontal = Control.SIZE_EXPAND_FILL; h.add_child(d)

func condition_block(id: String) -> void:
	var c: Dictionary = Save.S.cars[id]; var d = c.dmg
	if d == null:
		body.add_child(lbl("Condition: perfect", 17, GOOD, fb)); return
	var s := Car.summary(d); var qq := Save.repair_quote(id); var tot: int = qq.body + qq.wheels + qq.mech
	var dc := func(v: float) -> Color: return GOOD if v < 0.2 else (YEL if v < 0.5 else (WARN if v < 0.8 else BAD))
	var drive := Save.driveable(d)
	if not drive: body.add_child(lbl("Not driveable. Repair the engine or wheels before racing.", 15, BAD, fb, true))
	var after := func(): main_ref.refresh_show(); go(screen)
	# the main action first: fix everything in one tap
	if tot > 0:
		var ra := btn("Repair all · " + D.money(tot), func():
			Save.do_repair(Save.S.current, "all"); Sound.buy(); after.call(), "primary", Save.S.money < tot, 17)
		ra.custom_minimum_size = Vector2(0, 50); body.add_child(ra)
	if not drive and Save.S.money < qq.mech + qq.wheels:
		body.add_child(btn("Insurance patch-up · free", func(): Save.patch_up(Save.S.current); after.call(), "", false, 15))
	# one row per system: its health and its own repair button
	var rep := Save.damage_report(d, D.car_by_id(id))
	for e in [["body", "Body & aero", s.body], ["wheels", "Wheels & suspension", s.wheel], ["mech", "Engine & steering", s.mech]]:
		var row := hbox(10); body.add_child(row)
		var m := meter(e[1], 1.0 - e[2], dc.call(e[2]), "%d%%" % int(round((1.0 - e[2]) * 100))); m.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(m)
		var q: int = qq[e[0]]
		var rb := btn(D.money(q) if q > 0 else "OK", func():
			Save.do_repair(Save.S.current, e[0]); Sound.buy(); after.call(), "", q <= 0 or Save.S.money < q, 14)
		rb.custom_minimum_size = Vector2(110, 40); row.add_child(rb)
	# the details, compact: what is gone, and what is hurt
	if rep.lost.size() > 0:
		h4("Missing parts")
		body.add_child(lbl(", ".join(rep.lost), 14, MUTED, null, true))
	if rep.list.size() > 0:
		h4("Damage")
		for it in rep.list: body.add_child(lbl("• " + it, 14, MUTED, null, true))

# ---------------- progression ----------------
func level_bar() -> Control:
	var h := hbox(12)
	var lv := Progress.level()
	h.add_child(_plate("LV %d" % lv, MAG, 18))
	if lv < Progress.MAX_LEVEL:
		var xv := VBoxContainer.new(); xv.size_flags_horizontal = Control.SIZE_EXPAND_FILL; xv.add_theme_constant_override("separation", 2); h.add_child(xv)
		xv.add_child(lbl("%d / %d XP" % [Progress.xp(), Progress.need(lv)], 12, MUTED, fb))
		xv.add_child(segbar(float(Progress.xp()) / Progress.need(lv), MAG, 24, 9))
	return h

func _swatch(col: String, sel: bool, locked_txt: String, cb: Callable) -> Button:
	var sw := Button.new(); sw.custom_minimum_size = Vector2(48, 48)
	var s := StyleBoxFlat.new(); s.bg_color = Color.html(col) if col != "" else Color("343c5c"); s.set_corner_radius_all(10); s.anti_aliasing = true
	if sel:
		s.border_color = Color.WHITE; s.set_border_width_all(3); s.expand_margin_left = 2; s.expand_margin_right = 2; s.expand_margin_top = 2; s.expand_margin_bottom = 2
	if locked_txt != "":
		s.bg_color = s.bg_color.lerp(Color("1d2236"), 0.6)
		sw.text = locked_txt; sw.add_theme_font_size_override("font_size", 11); sw.add_theme_font_override("font", fb)
		for k in ["font_color", "font_hover_color", "font_pressed_color"]: sw.add_theme_color_override(k, INK)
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
			Save.S.money -= it.price; Sound.buy(); Progress.grant(it.id); style_msg = ""; apply.call(), "Buy")
		return
	style_screen()

## ---------------- Paint & style ----------------
## Tabs along the top (Paint, Livery, Sponsors, Wheels, Extras). Tapping anything tries it on the car straight away -
## owned or not - so nothing is ever bought blind. The bar at the bottom says what you're looking at and what it
## takes: Equip, Buy & equip (with the price), or what unlocks it. "Back to my look" drops the preview.
var st_tab := "paint"
var st_pv := {}   # what's being tried on: { "key": "paint" or a style key, "val": ..., "it": cosmetic item or {} }

func _st_entries(tab: String) -> Array:
	# every option on a tab, as { key, val, name, it (cosmetic item or {}), col (swatch) or spon (sponsor index) }
	var out := []
	match tab:
		"paint":
			for p in D.PAINTS: out.append({ "key": "paint", "val": p, "name": "Paint", "it": {}, "col": p })
			for it in Progress.COS.filter(func(x): return x.cat == "paint"): out.append({ "key": "paint", "val": it.val, "name": it.name, "it": it, "col": it.val })
		"livery":
			for it in Progress.COS.filter(func(x): return x.cat == "livery"): out.append({ "key": "liv", "val": it.val, "name": it.name, "it": it })
		"p2":
			for p in D.PAINTS: out.append({ "key": "p2", "val": p, "name": "Livery colour", "it": {}, "col": p })
			for it in Progress.COS.filter(func(x): return x.cat == "paint"): out.append({ "key": "p2", "val": it.val, "name": it.name, "it": it, "col": it.val })
		"sh", "ss":
			for k in range(-1, Progress.SPONSORS.size()): out.append({ "key": tab, "val": k, "name": "None" if k < 0 else Progress.SPONSORS[k], "it": {}, "spon": k })
		"rims", "lettering", "glow":
			var key: String = { "rims": "rim", "lettering": "txt", "glow": "glow" }[tab]
			for it in Progress.COS.filter(func(x): return x.cat == tab): out.append({ "key": key, "val": it.val, "name": it.name, "it": it, "col": it.val })
	return out

## the look as saved, and the look with the preview on top
func _st_saved(key: String):
	var c: Dictionary = Save.S.cars[Save.S.current]
	return c.paint if key == "paint" else Progress.style_of(c).get(key)

func _st_owned(e: Dictionary) -> bool:
	return (e.it as Dictionary).is_empty() or Progress.owned(e.it.id)

func _st_preview(e: Dictionary) -> void:
	st_pv = e
	var sr = main_ref.showroom
	sr.pv = {} if _st_saved(e.key) == e.val else { e.key: e.val }
	sr.refresh(); style_screen()

func _st_clear_preview() -> void:
	st_pv = {}
	if main_ref and main_ref.showroom.pv.size() > 0: main_ref.showroom.pv = {}; main_ref.showroom.refresh()

func _st_apply(e: Dictionary) -> void:
	var c: Dictionary = Save.S.cars[Save.S.current]
	if e.key == "paint": c.paint = e.val
	else:
		var sty := Progress.style_of(c); sty[e.key] = e.val; c.style = sty
	Save.save(); main_ref.showroom.pv = {}; main_ref.refresh_show()
	style_screen()

## a card: a swatch (or sponsor sticker, or livery colours), the name, and a tag saying what it is to you
func _st_card(e: Dictionary, w: float) -> Button:
	var equipped: bool = _st_saved(e.key) == e.val
	var trying: bool = not st_pv.is_empty() and st_pv.key == e.key and st_pv.val == e.val
	var owned := _st_owned(e)
	var b := Button.new(); b.custom_minimum_size = Vector2(w, 62); b.focus_mode = Control.FOCUS_NONE
	var sb := _sb(CARD_HI if trying else CARD, 12, 8)
	if trying: sb.border_color = Color.WHITE; sb.set_border_width_all(3)
	elif equipped: sb.border_color = MAG; sb.set_border_width_all(3)
	for stn in ["normal", "hover", "pressed"]: b.add_theme_stylebox_override(stn, sb)
	b.pressed.connect(func(): Haptics.tick(8); Sound.click(); _st_preview(e))
	var v := VBoxContainer.new(); _fill_parent(v); v.offset_left = 7; v.offset_right = -7; v.offset_top = 7; v.offset_bottom = -5
	v.add_theme_constant_override("separation", 3); v.mouse_filter = Control.MOUSE_FILTER_IGNORE; b.add_child(v)
	# the picture
	var pic := Control.new(); pic.custom_minimum_size = Vector2(0, 24); pic.mouse_filter = Control.MOUSE_FILTER_IGNORE; v.add_child(pic)
	var c: Dictionary = Save.S.cars[Save.S.current]
	pic.draw.connect(func():
		var r := Rect2(Vector2.ZERO, pic.size)
		if e.has("spon"):
			if int(e.spon) < 0:
				pic.draw_rect(r.grow(-6), Color(1, 1, 1, 0.08)); pic.draw_string(fb, Vector2(0, r.size.y * 0.66), "None", HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 14, MUTED)
			else:
				var tex: Texture2D = load("res://tex/sponsors.png"); var k := int(e.spon)
				var src := Rect2((k % 2) * 512 + 10, (k / 2) * 128 + 10, 492, 108)
				var hh := minf(r.size.y, r.size.x / 4.55); pic.draw_texture_rect_region(tex, Rect2(0, (r.size.y - hh) / 2, r.size.x, hh), src)
		elif e.key == "liv":
			# the paint with the livery's colour sweeping across, so the colours you'd get are on the card
			var pc := Color.html(c.paint); var p2 := Color.html(Progress.style_of(c).p2)
			pic.draw_rect(r, pc)
			if int(e.val) != 0:
				pic.draw_colored_polygon(PackedVector2Array([Vector2(r.size.x * 0.45, 0), Vector2(r.size.x * 0.75, 0), Vector2(r.size.x * 0.55, r.size.y), Vector2(r.size.x * 0.25, r.size.y)]), p2)
		elif e.has("col"):
			if str(e.col) == "": pic.draw_rect(r.grow(-6), Color(1, 1, 1, 0.08)); pic.draw_string(fb, Vector2(0, r.size.y * 0.66), "Off", HORIZONTAL_ALIGNMENT_CENTER, r.size.x, 14, MUTED)
			else:
				var col := Color.html(e.col)
				var sw := StyleBoxFlat.new(); sw.bg_color = col; sw.set_corner_radius_all(8); sw.anti_aliasing = true
				pic.draw_style_box(sw, r))
	# name and tag
	var row := hbox(6); row.mouse_filter = Control.MOUSE_FILTER_IGNORE; v.add_child(row)
	var nm := lbl(e.name if e.key != "paint" and e.key != "p2" or not (e.it as Dictionary).is_empty() else "", 13, INK, fb); nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	nm.clip_text = true; nm.mouse_filter = Control.MOUSE_FILTER_IGNORE; row.add_child(nm)
	var tag := ""; var tc := MUTED
	if equipped: tag = "ON"; tc = MAG
	elif owned: tag = ""
	elif e.it.src == "shop": tag = D.money(e.it.price); tc = YEL
	elif e.it.src == "lvl": tag = "Lv %d" % e.it.lvl
	else: tag = "Weekly"
	if tag != "":
		var tl := lbl(tag, 12, tc, fb); tl.mouse_filter = Control.MOUSE_FILTER_IGNORE; row.add_child(tl)
	return b

func style_screen() -> void:
	screen = "style_screen"; layout("Paint & style", "garage")
	var c: Dictionary = Save.S.cars[Save.S.current]; var sty := Progress.style_of(c)
	# tabs
	var tabs := [["paint", "Paint"], ["livery", "Livery"], ["sponsors", "Sponsors"], ["wheels", "Wheels"], ["extras", "Extras"]]
	var tb := hbox(8); var pv_box: Node = body.get_parent(); pv_box.add_child(tb); pv_box.move_child(tb, 0); top_extra = tb
	for t in tabs:
		var on: bool = st_tab == t[0]; var tid: String = t[0]
		var bt := btn(t[1], func(): st_tab = tid; _st_clear_preview(); style_screen(), "primary" if on else "dark", false, 15)
		bt.custom_minimum_size = Vector2(0, 44); bt.size_flags_horizontal = Control.SIZE_EXPAND_FILL; tb.add_child(bt)
	var cols := 4; var cw := (580.0 - 40.0 - (cols - 1) * 8.0) / cols
	var grid_of := func(title: String, tab_id: String) -> void:
		h4(title)
		var row: HBoxContainer = null; var n := 0
		for e in _st_entries(tab_id):
			if n % cols == 0: row = hbox(8); body.add_child(row)
			row.add_child(_st_card(e, cw)); n += 1
	match st_tab:
		"paint": grid_of.call("Body colour", "paint")
		"livery":
			grid_of.call("Design", "livery")
			var liv_now := int(main_ref.showroom.pv.get("liv", sty.liv))
			if liv_now != 0: grid_of.call("Livery colour", "p2")
		"sponsors":
			grid_of.call("Bonnet sponsor", "sh")
			grid_of.call("Side and boot sponsor", "ss")
		"wheels": grid_of.call("Wheel colour", "rims")
		"extras":
			grid_of.call("Tyre lettering", "lettering")
			grid_of.call("Underglow", "glow")
	# the bar: what you're trying, and what it takes
	var bar := PanelContainer.new(); bar.add_theme_stylebox_override("panel", _sb(Color(0.08, 0.09, 0.15, 0.95), 12, 12)); body.add_child(pin(bar))
	var bh := hbox(12); bar.add_child(bh)
	var info := VBoxContainer.new(); info.size_flags_horizontal = Control.SIZE_EXPAND_FILL; info.add_theme_constant_override("separation", 0); bh.add_child(info)
	if st_pv.is_empty():
		info.add_child(lbl("Tap anything to try it on your car", 16, INK, fb))
		info.add_child(lbl("Nothing is bought or changed until you choose to.", 13, MUTED, null, true))
	else:
		var e := st_pv; var equipped: bool = _st_saved(e.key) == e.val; var owned := _st_owned(e)
		var what: String = { "paint": "Paint", "liv": "Livery", "p2": "Livery colour", "sh": "Bonnet sponsor", "ss": "Side sponsor", "rim": "Wheels", "txt": "Tyre lettering", "glow": "Underglow" }.get(e.key, "")
		info.add_child(lbl(("%s · %s" % [what, e.name]) if e.name != what else what, 16, INK, fb))
		var act: Button
		if equipped:
			info.add_child(lbl("On your car now.", 13, GOOD))
		elif owned:
			info.add_child(lbl("Yours - previewing on the car.", 13, MUTED))
			act = btn("Equip", func(): _st_apply(e), "primary", false, 17)
		elif e.it.src == "shop":
			var can: bool = Save.S.money >= int(e.it.price)
			info.add_child(lbl("Previewing - costs %s%s" % [D.money(e.it.price), "" if can else " (you have %s)" % D.money(Save.S.money)], 13, YEL if can else WARN, null, true))
			act = btn("Buy & equip  %s" % D.money(e.it.price), func():
				confirm("Buy %s (%s) for %s?" % [e.name, what, D.money(e.it.price)], func():
					Save.S.money -= int(e.it.price); Sound.buy(); Progress.grant(e.it.id); _st_apply(e), "Buy"), "primary", not can, 17)
		elif e.it.src == "lvl":
			info.add_child(lbl("Previewing - unlocks at level %d (you're level %d)." % [e.it.lvl, Progress.level()], 13, WARN, null, true))
		else:
			info.add_child(lbl("Previewing - earn it from a weekly challenge.", 13, WARN, null, true))
		if act: act.custom_minimum_size = Vector2(190, 52); bh.add_child(act)
		var rb := btn("Back to my look", func(): _st_clear_preview(); style_screen(), "dark", false, 14); rb.custom_minimum_size = Vector2(0, 52); bh.add_child(rb)

func challenges() -> void:
	screen = "challenges"; layout("Challenges", "title")
	Progress.refresh()
	var st: Dictionary = Save.S.get("streak", {})
	if int(st.get("n", 0)) > 0: body.add_child(lbl("Daily streak: %d day%s · first race each day pays a bonus" % [st.n, "" if st.n == 1 else "s"], 15, WARN, fb, true))
	for grp in [["daily", "Today", false], ["weekly", "This week (resets Monday)", true]]:
		h4(grp[1])
		for c in Save.S.ch[grp[0]]:
			var v := VBoxContainer.new(); v.add_theme_constant_override("separation", 2); body.add_child(v)
			var h := hbox(8); v.add_child(h)
			var t := lbl(("Done · " if c.done else "") + c.txt, 16, GOOD if c.done else INK, fb, true); t.size_flags_horizontal = Control.SIZE_EXPAND_FILL; h.add_child(t)
			var rw := Progress.weekly_reward() if grp[2] else Progress.daily_reward(c)
			h.add_child(lbl(D.money(rw.cash) + " · %d XP" % rw.xp + (" · item" if rw.get("item", false) else ""), 13, MUTED))
			if c.n > 1 and not c.done: v.add_child(meter("", float(c.prog) / c.n, MAG, "%d/%d" % [c.prog, c.n]))

func rewards_block(rep: Dictionary, cash: int) -> void:
	h4("Rewards")
	var f := HFlowContainer.new(); f.add_theme_constant_override("h_separation", 8); f.add_theme_constant_override("v_separation", 8); body.add_child(f)
	if cash > 0: f.add_child(_plate("+" + D.money(cash), YEL, 16, Color("1f2236")))
	f.add_child(_plate("+%d XP" % rep.xp, MAG, 16))
	if rep.streak > 0: f.add_child(_plate("Day %d streak +%s" % [rep.streak, D.money(rep.streak_cash)], WARN, 14))
	var xl := []
	for l in rep.xp_lines: xl.append(l[0] + (" +%d" % l[1] if l[1] > 0 else ""))
	body.add_child(lbl(" · ".join(xl), 13, MUTED, null, true))
	for c in rep.challenges:
		body.add_child(lbl("Challenge done: %s  +%s, +%d XP%s" % [c.txt, D.money(c.cash), c.xp, ("  · unlocked " + c.item) if c.item != "" else ""], 15, GOOD, fb, true))
	if not rep.levels.is_empty(): get_tree().create_timer(0.5).timeout.connect(Sound.level_up)
	for L in rep.levels:
		body.add_child(lbl("LEVEL %d!  +%s%s" % [L.lv, D.money(L.cash), ("  · unlocked " + ", ".join(L.items)) if not L.items.is_empty() else ""], 18, MAG_HI, fi, true))
	body.add_child(level_bar())

var gtab := "car"
const SETUP_ROWS := [
	["gear", "Gearing", "Short · quicker off the corners", "Long · higher top speed"],
	["aero", "Downforce", "Low · less drag, faster straights", "High · more grip in the turns"],
	["bias", "Brake bias", "Rear · turns in on the brakes", "Front · stable, pushes on"],
	["press", "Tyre pressure", "Low · more grip, more heat & wear", "High · less grip, lasts longer"],
]
const SETUP_PRESETS := [
	["Balanced", { "gear": 0.5, "aero": 0.5, "bias": 0.55, "press": 0.5 }],
	["Oval", { "gear": 0.75, "aero": 0.25, "bias": 0.55, "press": 0.5 }],
	["Twisty", { "gear": 0.25, "aero": 0.75, "bias": 0.5, "press": 0.5 }],
	["Wet", { "gear": 0.5, "aero": 1.0, "bias": 0.6, "press": 0.25 }],
]

func car_setup(id: String) -> Dictionary:
	var c: Dictionary = Save.S.cars[id]
	if not c.has("setup") or not (c.setup is Dictionary): c["setup"] = (SETUP_PRESETS[0][1] as Dictionary).duplicate()
	return c.setup

func garage() -> void:
	screen = "garage"; style_msg = ""; layout("Garage", "title")
	var id: String = Save.S.current; var c: Dictionary = Save.S.cars[id]; var spec := D.car_by_id(id)
	var th := hbox(10); th.add_child(lbl(spec.name, 26, INK, fi)); th.add_child(lbl(spec.cls, 15, MUTED)); body.add_child(th)
	# tabs: one job per page - nothing buried under a long list
	var dmg_on: bool = c.dmg != null and Save.repair_quote(id).body + Save.repair_quote(id).wheels + Save.repair_quote(id).mech > 0
	chips([["car", "Car"], ["repair", "Repair" + (" •" if dmg_on else "")], ["upgrades", "Upgrades"], ["setup", "Setup"], ["cars", "Showroom"]], gtab, func(t): gtab = t; scroll_of[screen] = 0; page_of[screen] = 0; garage())
	match gtab:
		"car":
			var stb := btn("Paint & style  ›", style_screen, "primary", false, 17); stb.custom_minimum_size = Vector2(0, 50); body.add_child(stb)
			h4("Performance")
			for st in Save.car_stats(id, c.up): body.add_child(meter(st[0], st[1]))
			h4("Condition")
			if c.dmg == null: body.add_child(lbl("Perfect - ready to race", 17, GOOD, fb))
			else:
				var sm := Car.summary(c.dmg)
				var dc := func(v: float) -> Color: return GOOD if v < 0.2 else (YEL if v < 0.5 else (WARN if v < 0.8 else BAD))
				for e in [["Body & aero", sm.body], ["Wheels & suspension", sm.wheel], ["Engine & steering", sm.mech]]:
					body.add_child(meter(e[0], 1.0 - e[1], dc.call(e[1]), "%d%%" % int(round((1.0 - e[1]) * 100))))
				if dmg_on:
					var rb := btn("Go to repairs  ›", func(): gtab = "repair"; garage(), "", false, 16); rb.custom_minimum_size = Vector2(0, 46); body.add_child(rb)
			h4("Setup")
			var su := car_setup(id)
			body.add_child(lbl(_setup_summary(su), 14, MUTED, null, true))
		"repair": condition_block(id)
		"upgrades":
			body.add_child(lbl("Rivals fit the same parts as you, so every race stays a fair fight.", 13, MUTED, null, true))
			for u in D.UPGRADES:
				var lv: int = c.up[u.id]; var cost := Save.up_cost(id, lv); var mx := lv >= D.MAX_UP
				var row := hbox(10); body.add_child(row)
				var col := VBoxContainer.new(); col.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(col)
				var t := hbox(8); t.add_child(lbl(u.name, 17, INK, fb)); t.add_child(pips(lv, D.MAX_UP)); col.add_child(t)
				col.add_child(lbl(u.desc, 13, MUTED))
				row.add_child(btn("Maxed" if mx else D.money(cost), func():
					if Save.S.money >= cost and c.up[u.id] < D.MAX_UP:
						Save.S.money -= cost; Sound.buy(); c.up[u.id] += 1; Save.save(); garage(), "", mx or Save.S.money < cost, 15))
		"setup": _setup_tab(id)
		"cars":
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
						Save.S.money -= cs.price; Sound.buy(); Save.S.cars[cs.id] = { "up": Save.fresh_up(), "dmg": null, "paint": c.paint }; Save.S.current = cs.id; Save.save(); main_ref.refresh_show(); garage(), "primary", Save.S.money < cs.price, 15))

func _setup_summary(su: Dictionary) -> String:
	var gname := func(v: float, a: String, b: String) -> String: return a if v < 0.4 else (b if v > 0.6 else "medium")
	return "Gears %s · downforce %s · brakes %d%% front · tyres %s" % [gname.call(su.gear, "short", "long"), gname.call(su.aero, "low", "high"), int(round(su.bias * 100)), gname.call(su.press, "soft", "hard")]

## the car's setup: four settings in five steps each, presets, and a word on what suits what
func _setup_tab(id: String) -> void:
	var su := car_setup(id)
	body.add_child(lbl("Tune the car for the track. Rivals set their cars up for each circuit too.", 13, MUTED, null, true))
	h4("Presets")
	var pre := []
	for p in SETUP_PRESETS: pre.append([p[0], p[0]])
	var curp := ""
	for p in SETUP_PRESETS:
		var same := true
		for k in p[1]: if absf(float(p[1][k]) - float(su.get(k, 0.5))) > 0.01: same = false
		if same: curp = p[0]
	chips(pre, curp, func(nm):
		for p in SETUP_PRESETS: if p[0] == nm: Save.S.cars[id].setup = (p[1] as Dictionary).duplicate()
		Sound.click(); Save.save(); garage())
	for r in SETUP_ROWS:
		h4(r[1])
		var row := hbox(6); body.add_child(row)
		var steps := [0.0, 0.25, 0.5, 0.75, 1.0] if r[0] != "bias" else [0.4, 0.475, 0.55, 0.625, 0.7]
		var v: float = su.get(r[0], 0.5)
		for k in steps.size():
			var sv: float = steps[k]
			var on := absf(sv - v) < 0.02
			var b := btn(str(k + 1) if r[0] != "bias" else "%d%%" % int(round(sv * 100)), func():
				Save.S.cars[id].setup[r[0]] = sv; Sound.click(); Save.save(); garage(), "primary" if on else "dark", false, 15)
			b.custom_minimum_size = Vector2(0, 42); b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(b)
		var ends := hbox(10); body.add_child(ends)
		var l1 := lbl(r[2], 12, MUTED); l1.size_flags_horizontal = Control.SIZE_EXPAND_FILL; ends.add_child(l1)
		var l2 := lbl(r[3], 12, MUTED); l2.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT; ends.add_child(l2)
	h4("Tips")
	for t in ["Ovals: long gears and low downforce - the draft does the rest.", "Twisty circuits and rally stages: short gears, more downforce.",
		"Rain: high downforce, softer tyres, a touch more front brake.", "Tyres too hot? Raise the pressure. Too cold? Lower it."]:
		body.add_child(lbl("• " + t, 13, MUTED, null, true))

## each game type has its own ladder of series: how far up it the player is (0 = only the first series open)
func _unl(kind: String) -> int:
	if kind == "road": return int(Save.S.unlocked)
	return int(Save.S.get("unl", {}).get(kind, 0))
func _set_unl(kind: String, v: int) -> void:
	if kind == "road": Save.S.unlocked = v; return
	var u: Dictionary = Save.S.get("unl", {}); u[kind] = v; Save.S.unl = u
func _tier_kind(ti: int) -> String: return D.TIERS[ti].get("kind", "road")
func _tier_rank(ti: int) -> int: return D.tiers_of(_tier_kind(ti)).find(ti)

## Road · Rally · Oval
func kind_chips(cur: String, cb: Callable) -> void:
	var opts := []
	for k in D.KINDS: opts.append([k.id, k.name, k.icon])
	chips(opts, cur, cb)

var ckind := "road"
func career() -> void:
	screen = "career"; layout("Career", "title")
	if Save.S.champ != null and screen_kind_fresh: ckind = _tier_kind(Save.S.champ.tier)
	screen_kind_fresh = false
	kind_chips(ckind, func(v): ckind = v; career())
	var lst: Array = D.tiers_of(ckind)
	for rank in lst.size():
		var i: int = lst[rank]
		var t: Dictionary = D.TIERS[i]; var locked: bool = rank > _unl(ckind)
		var in_prog: bool = Save.S.champ != null and Save.S.champ.tier == i; var won = Save.S.won.get(str(i))
		var status := "Locked · finish top 3 in the series before" if locked else ("Round %d of %d" % [Save.S.champ.round + 1, t.rounds.size()] if in_prog else ("Best finish P%d" % won if won else "Open"))
		var names := []
		for r in t.rounds: names.append(D.track_by_id(r.track).name)
		var ti := i
		var b := btn("", func(): champ(ti), "", locked, 16); b.custom_minimum_size = Vector2(0, 96)
		if in_prog:
			var sbx := _sb(CARD_HI, 12, 14, SK); sbx.border_color = MAG; sbx.set_border_width_all(3)
			b.add_theme_stylebox_override("normal", sbx); b.add_theme_stylebox_override("hover", sbx)
		var m := MarginContainer.new(); _fill_parent(m); m.mouse_filter = Control.MOUSE_FILTER_IGNORE
		for k in ["left", "right"]: m.add_theme_constant_override("margin_" + k, 24)
		b.add_child(m)
		var row := hbox(16); row.mouse_filter = Control.MOUSE_FILTER_IGNORE; m.add_child(row)
		var num := lbl(str(rank + 1), 46, (MAG if not locked else Color("4a4658")), fi); num.custom_minimum_size = Vector2(40, 0); num.mouse_filter = Control.MOUSE_FILTER_IGNORE; row.add_child(num)
		var v := VBoxContainer.new(); v.alignment = BoxContainer.ALIGNMENT_CENTER; v.size_flags_horizontal = Control.SIZE_EXPAND_FILL; v.mouse_filter = Control.MOUSE_FILTER_IGNORE
		v.add_theme_constant_override("separation", 0); row.add_child(v)
		v.add_child(lbl(t.name.to_upper(), 22, Color.WHITE if not locked else MUTED, fi))
		var tl := lbl(" · ".join(names), 13, MUTED, fb); v.add_child(fit(tl, 10))
		var sr := hbox(14); v.add_child(sr)
		sr.add_child(lbl(status, 13, (MAG_HI if in_prog else (GOOD if won else MUTED)), fb))
		sr.add_child(lbl(D.money(D.PRIZES[0] * t.mult) + " a win", 13, YEL if not locked else MUTED, fb))
		for c in v.get_children(): if c is Control: (c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		for c in sr.get_children(): (c as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
		if locked: row.add_child(Icon.make("lock", MUTED, 26))
		else: row.add_child(Icon.make("next", Color.WHITE, 24))
		body.add_child(b)

var screen_kind_fresh := true

func new_champ(ti: int) -> void:
	var t: Dictionary = D.TIERS[ti]; var names := D.DRIVERS.duplicate(); names.shuffle(); names = names.slice(0, D.rivals_for(t.get("kind", "road")))
	var cols := D.AI_COLORS.duplicate(); cols.shuffle()
	var up := { "engine": t.aiUp, "tyres": t.aiUp, "brakes": t.aiUp, "aero": t.aiUp, "chassis": t.aiUp }
	var drivers := []; var pts := { "You": 0 }
	for k in names.size():
		drivers.append({ "name": names[k], "carId": t.ai[k % t.ai.size()], "color": cols[k % cols.size()], "skill": t.skill[0] + randf() * (t.skill[1] - t.skill[0]), "up": up })
		pts[names[k]] = 0
	Save.S.champ = { "tier": ti, "round": 0, "drivers": drivers, "pts": pts, "seed": randi() }
	# the rival: the quickest of them, and a touch quicker still - someone to beat all season
	var rv := Progress.rival_of(Save.S.champ)
	for d in drivers: if d.name == rv: d.skill = minf(1.0, float(d.skill) + 0.03)
	Save.save()

func standings(ch: Dictionary) -> void:
	var rows := []
	for n in ch.pts: rows.append([n, ch.pts[n]])
	rows.sort_custom(func(a, b): return a[1] > b[1])
	for k in rows.size():
		var me: bool = rows[k][0] == "You"
		var card := PanelContainer.new(); card.add_theme_stylebox_override("panel", _sb(MAG.darkened(0.25) if me else Color(1, 1, 1, 0.04), 12, 10, SK)); body.add_child(card)
		var r := hbox(10); card.add_child(r)
		var pl := lbl(str(k + 1), 16, Color.WHITE if me else (YEL if k == 0 else MUTED), fi); pl.custom_minimum_size = Vector2(26, 0); r.add_child(pl)
		var n := lbl(("YOU" if me else rows[k][0]), 16, Color.WHITE, fi if me else fb); n.size_flags_horizontal = Control.SIZE_EXPAND_FILL; r.add_child(n)
		r.add_child(lbl(str(rows[k][1]) + " pts", 15, YEL, fi))

var cur_tier := 0
func champ_screen() -> void: champ(cur_tier)

func champ(ti: int) -> void:
	cur_tier = ti; screen = "champ_screen"
	var t: Dictionary = D.TIERS[ti]; layout(t.name, "career")
	var ch = Save.S.champ; var in_this: bool = ch != null and ch.tier == ti; var other: bool = ch != null and ch.tier != ti
	var id: String = Save.S.current
	if in_this:
		var rd: Dictionary = t.rounds[ch.round]; var trk := D.track_by_id(rd.track)
		var pl := Progress.round_plan(ch, trk.get("kind", "road") == "oval"); var rv := Progress.rival_of(ch)
		h4("Next: round %d · %s" % [ch.round + 1, trk.name])
		body.add_child(lbl("%s · %s" % [_tod_name(pl.time), _wx_name(pl.weather)], 16, INK, fb))
		var du: Array = ch.get("duel", [0, 0])
		body.add_child(lbl("Rival: %s · %d pts · duel %d – %d" % [rv, ch.pts.get(rv, 0), du[0], du[1]], 15, MAG_HI, fb))
		var qd: bool = pl.has("qgrid")
		if kind_is_rally(t): pass
		elif qd: body.add_child(lbl("Qualified P%d%s" % [(pl.qgrid as Array).find("You") + 1, (" · " + D.fmt_time(pl.qlap)) if float(pl.get("qlap", 0.0)) > 0.0 else ""], 15, GOOD, fb))
		else: body.add_child(lbl("Qualify for a better grid slot - or skip it and start in reverse points order.", 14, MUTED, null, true))
		h4("Sponsor objectives")
		for oid in pl.obj: body.add_child(_obj_row(Progress.obj_text(oid, rv), Progress.obj_bonus(oid, D.PRIZES[0] * t.mult), null))
		h4("Standings"); standings(ch)
	h4("Your car"); condition_block(id)
	h4("About this series")
	body.add_child(lbl("Points: %s. Top 3 overall unlocks the next series. Damage carries between races." % " · ".join(D.POINTS.map(func(p): return str(p))), 14, MUTED, null, true))
	if t.get("kind", "road") != "road": body.add_child(lbl(D.kind_info(t.kind).blurb, 14, MUTED, null, true))
	var ai_names := []
	for a in t.ai: ai_names.append(D.car_by_id(a).name)
	body.add_child(lbl("Rivals drive the %s. You're in the %s." % [" and ".join(ai_names), D.car_by_id(id).name], 14, MUTED, null, true))
	h4("Rounds")
	for k in t.rounds.size():
		var r: Dictionary = t.rounds[k]
		var done: bool = in_this and k < ch.round; var nxt: bool = in_this and k == ch.round
		var unit: String = D.kind_info(t.get("kind", "road")).unit
		body.add_child(lbl(("Done · " if done else ("Next › " if nxt else "")) + "%s · %d %s" % [D.track_by_id(r.track).name, r.laps, unit if r.laps != 1 else unit.trim_suffix("s")], 17, MAG if nxt else (MUTED if done else INK), fb))

	if other:
		body.add_child(lbl("You're mid-way through %s." % D.TIERS[ch.tier].name, 15, BAD, fb))
		body.add_child(btn("Abandon it and start this one", func():
			Save.S.champ = null; Save.save(); champ(ti)))
	else:
		var can: bool = Save.driveable(Save.S.cars[id].dmg)
		var act := hbox(10)
		var pl2 = ch.get("next") if in_this else null
		var qdone: bool = pl2 is Dictionary and pl2.has("qgrid")
		if in_this and t.get("kind", "road") != "rally" and not qdone:
			var qb := big("Qualify", qualify_go, false, not can); qb.size_flags_horizontal = Control.SIZE_EXPAND_FILL; act.add_child(qb)
		var rb := big(("Race round %d" % (ch.round + 1)) if in_this else "Start championship", func():
			if not in_this: new_champ(ti)
			race_champ(), true, not can)
		rb.size_flags_horizontal = Control.SIZE_EXPAND_FILL; act.add_child(rb)
		body.add_child(pin(act))

func kind_is_rally(t: Dictionary) -> bool: return t.get("kind", "road") == "rally"
func _tod_name(t: String) -> String: return { "day": "Midday", "morning": "Morning", "dusk": "Dusk", "night": "Night" }.get(t, t.capitalize())
func _wx_name(w: String) -> String: return { "clear": "clear skies", "overcast": "overcast", "rain": "rain - wet track" }.get(w, w)

## one sponsor objective: a tick (met), a cross (missed) or a dot (still to race), the task, the bonus
func _obj_row(text: String, cash: int, ok) -> Control:
	var h := hbox(10)
	var col: Color = MUTED if ok == null else (GOOD if ok else BAD)
	h.add_child(Icon.make("dot" if ok == null else ("tick" if ok else "cross"), col, 20))
	var tl := lbl(text, 15, INK if ok != false else MUTED, fb); tl.size_flags_horizontal = Control.SIZE_EXPAND_FILL; h.add_child(tl)
	h.add_child(lbl(("+" if ok != false else "") + D.money(cash), 15, YEL if ok != false else MUTED, fi))
	return h

## career qualifying: two laps alone (an out-lap and a flying lap - the best one counts); the rivals' times come
## from the reference lap for their car, their skill and their upgrades, so the grid is set by how quick you were
func _qual_times(ch: Dictionary, rd: Dictionary, pl: Dictionary) -> Dictionary:
	if pl.has("qrivals"): return pl.qrivals
	var t: Dictionary = D.TIERS[ch.tier]; var out := {}
	var rng := RandomNumberGenerator.new(); rng.seed = hash(str(ch.get("seed", 0)) + "q" + str(ch.round))
	for d in ch.drivers:
		var ref := Trial.ref_time(rd.track, d.carId) * (1.07 if pl.weather == "rain" else 1.0) * (1.02 if pl.time == "night" else 1.0)
		out[d.name] = ref * (1.15 - 0.17 * float(d.skill)) * (1.0 - 0.012 * float(t.aiUp)) * (1.0 + rng.randf_range(-0.015, 0.015))
	pl["qrivals"] = out
	return out

func qualify_go() -> void:
	var ch: Dictionary = Save.S.champ; var t: Dictionary = D.TIERS[ch.tier]; var rd: Dictionary = t.rounds[ch.round]
	var pl := Progress.round_plan(ch, D.track_by_id(rd.track).get("kind", "road") == "oval")
	var qt := _qual_times(ch, rd, pl); Save.save()
	var times: Array = qt.values(); times.sort()
	var me := _you(); me.dmg = Save.S.cars[Save.S.current].dmg
	if main_ref: main_ref.again = qualify_go
	start_race.emit({ "mode": "qualy", "trackId": rd.track, "laps": 2, "grid": [me], "weather": pl.weather, "time": pl.time, "qtimes": times, "pb": 0.0 })

func after_qualy(cfg: Dictionary, out: Dictionary, home := false) -> void:
	var ch = Save.S.champ
	if ch == null: title(); return
	Save.S.cars[Save.S.current].dmg = out.dmg
	var qq := Save.repair_quote(Save.S.current)
	if qq.body + qq.wheels + qq.mech == 0 and (out.dmg.dents as Array).is_empty(): Save.S.cars[Save.S.current].dmg = null
	var lap: float = out.get("run_best", 0.0)
	var pl: Dictionary = ch.next
	var rows := []
	for n in pl.qrivals: rows.append([n, float(pl.qrivals[n])])
	rows.append(["You", lap if lap > 0.0 else 9999.0])
	rows.sort_custom(func(a, b): return a[1] < b[1])
	var grid := []
	for r in rows: grid.append(r[0])
	pl["qgrid"] = grid; pl["qlap"] = lap
	Save.save()
	if home: champ(ch.tier); return
	screen = "title"; layout("Qualifying", "")
	var gp := grid.find("You") + 1
	var head := hbox(18); body.add_child(head)
	head.add_child(_plate("P%d" % gp, MAG if gp > 3 else YEL, 56, Color.WHITE if gp > 3 else Color("1f2236")))
	var hv := VBoxContainer.new(); hv.alignment = BoxContainer.ALIGNMENT_CENTER; head.add_child(hv)
	hv.add_child(lbl("POLE POSITION!" if gp == 1 else "YOU START P%d" % gp, 22, Color.WHITE, fi))
	hv.add_child(lbl(("Best lap " + D.fmt_time(lap)) if lap > 0.0 else "No lap set - you start at the back", 15, MUTED, fb))
	h4("Grid")
	var pole: float = rows[0][1]
	for k in rows.size():
		var me: bool = rows[k][0] == "You"
		var card := PanelContainer.new(); card.add_theme_stylebox_override("panel", _sb(MAG.darkened(0.25) if me else Color(1, 1, 1, 0.04), 12, 8, SK)); body.add_child(card)
		var r := hbox(10); card.add_child(r)
		var pn := lbl(str(k + 1), 16, Color.WHITE if me else MUTED, fi); pn.custom_minimum_size = Vector2(26, 0); r.add_child(pn)
		var nm := lbl("YOU" if me else rows[k][0], 16, Color.WHITE, fi if me else fb); nm.size_flags_horizontal = Control.SIZE_EXPAND_FILL; r.add_child(nm)
		var tv: float = rows[k][1]
		r.add_child(lbl("—" if tv > 9000.0 else (D.fmt_time(tv) if k == 0 else "+%.3f" % (tv - pole)), 15, INK, fb))
	var act := hbox(10); body.add_child(pin(act))
	var nb := big("Race round %d" % (ch.round + 1), race_champ, true); nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL; act.add_child(nb)
	var gb := big("Garage", garage); gb.size_flags_horizontal = Control.SIZE_EXPAND_FILL; act.add_child(gb)

func race_champ() -> void:
	if Save.S.champ == null: title(); return
	if main_ref: main_ref.again = race_champ   # (race again = this round over, from the car as it was)
	# (a car that can't be driven doesn't go out: it would be a DNF on the grid)
	if not Save.driveable(Save.S.cars[Save.S.current].dmg): garage(); return
	var ch: Dictionary = Save.S.champ; var t: Dictionary = D.TIERS[ch.tier]; var rd: Dictionary = t.rounds[ch.round]; var c: Dictionary = Save.S.cars[Save.S.current]
	var me := { "name": "You", "isPlayer": true, "carId": Save.S.current, "color": c.paint, "up": c.up, "dmg": c.dmg, "style": Progress.style_of(Save.S.cars[Save.S.current]), "setup": car_setup(Save.S.current) }
	var ais := []
	for d in ch.drivers: ais.append(d.duplicate())
	var order: Array
	var qpl = ch.get("next")
	if qpl is Dictionary and int(qpl.get("round", -1)) == int(ch.round) and qpl.has("qgrid"):
		# qualified: the grid as it was set
		var by := { "You": me }
		for a in ais: by[a.name] = a
		order = []
		for n in qpl.qgrid: if by.has(n): order.append(by[n])
		for a in ais: if not order.has(a): order.append(a)
	elif ch.round == 0:
		ais.shuffle(); order = ais; order.insert(mini(4 if ais.size() < 12 else 9, order.size()), me)
	else:
		order = ais + [me]; order.sort_custom(func(a, b): return ch.pts[a.name] < ch.pts[b.name])
	var pl := Progress.round_plan(ch, D.track_by_id(rd.track).get("kind", "road") == "oval"); Save.save()
	start_race.emit({ "mode": "career", "trackId": rd.track, "laps": rd.laps, "grid": order, "weather": pl.weather, "time": pl.time, "rival": Progress.rival_of(ch) })

func after_champ(out: Dictionary, show := true) -> bool:
	var ch: Dictionary = Save.S.champ; var t: Dictionary = D.TIERS[ch.tier]; var c: Dictionary = Save.S.cars[Save.S.current]
	c.dmg = out.dmg
	var qq := Save.repair_quote(Save.S.current)
	if qq.body + qq.wheels + qq.mech == 0 and (out.dmg.dents as Array).is_empty(): c.dmg = null
	var earned := 0.0
	for r in out.results:
		if not r.dnf: ch.pts["You" if r.isPlayer else r.name] += D.points_for(r.pos)
	if not out.dnf: earned = (D.PRIZES[out.playerPos - 1] if out.playerPos <= D.PRIZES.size() else 100) * t.mult
	# sponsor objectives for this round
	var objs := []
	var pl = ch.get("next")
	if pl is Dictionary and int(pl.get("round", -1)) == int(ch.round) and out.has("stats"):
		var rv := Progress.rival_of(ch)
		for id in pl.obj:
			var ok := Progress.obj_met(id, out.stats, out, rv); var cash := Progress.obj_bonus(id, D.PRIZES[0] * t.mult)
			objs.append({ "text": Progress.obj_text(id, rv), "ok": ok, "cash": cash })
			if ok: earned += cash
	# the season duel: who finished ahead, race by race
	var rvn := Progress.rival_of(ch)
	if not ch.has("duel"): ch["duel"] = [0, 0]
	for r in out.results:
		if r.name == rvn:
			if Progress.obj_met("rival", out.stats if out.has("stats") else { "pos": out.playerPos }, out, rvn): ch.duel[0] += 1
			else: ch.duel[1] += 1
	if Q.flag("objdbg"): print("OBJ ", JSON.stringify(objs), " duel ", ch.duel, " rival ", rvn, " stats ", JSON.stringify(out.get("stats", {})))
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
		var kd := _tier_kind(ch.tier); var rk := _tier_rank(ch.tier); var ladder: Array = D.tiers_of(kd)
		var unlock: bool = place <= 3 and rk == _unl(kd) and rk < ladder.size() - 1
		if unlock: _set_unl(kd, rk + 1)
		finale = { "place": place, "bonus": bonus, "unlock": unlock, "next": D.TIERS[ladder[mini(rk + 1, ladder.size() - 1)]].name, "ch": ch.duplicate(true) }
		Save.S.champ = null
	Save.save()
	if show or finale != null: results(out, { "earned": earned, "mode": "career", "finale": finale, "tier": t, "objs": objs, "rival": rvn, "duel": ch.get("duel", [0, 0]) }); return true
	return false

func results(out: Dictionary, info: Dictionary) -> void:
	screen = "title"; layout("Results", "")
	if main_ref: main_ref.showroom.podium(0 if out.dnf else int(out.playerPos))
	var head := hbox(18); body.add_child(head)
	var pos_s := "DNF" if out.dnf else "P%d" % out.playerPos
	head.add_child(_plate(pos_s, BAD if out.dnf else (MAG if out.playerPos > 3 else [YEL, Color("d8dde6"), Color("d8a57e")][out.playerPos - 1]), 56, Color.WHITE if out.dnf or out.playerPos > 3 else Color("1f2236")))
	var hv := VBoxContainer.new(); hv.alignment = BoxContainer.ALIGNMENT_CENTER; head.add_child(hv)
	hv.add_child(lbl(("RETIRED" if out.dnf else (["WINNER!", "SECOND", "THIRD"][out.playerPos - 1] if out.playerPos <= 3 else "FINISHED")), 22, Color.WHITE, fi))
	if out.best != null: hv.add_child(lbl("Best lap " + D.fmt_time(out.best), 15, MUTED, fb))
	if info.mode == "career": hv.add_child(lbl("No prize money" if out.dnf else "+" + D.money(info.earned), 22, YEL, fi))
	# the race in numbers: where you started, places made, passes, laps led, damage
	if out.has("stats"):
		var st: Dictionary = out.stats
		var f := HFlowContainer.new(); f.add_theme_constant_override("h_separation", 8); f.add_theme_constant_override("v_separation", 8); body.add_child(f)
		var gain: int = int(st.grid) - int(st.pos)
		var chips_s := [["Started P%d" % int(st.grid), INK]]
		if not out.dnf: chips_s.append([("+%d places" % gain) if gain > 0 else (("%d places" % gain) if gain < 0 else "Held position"), GOOD if gain > 0 else (BAD if gain < 0 else INK)])
		chips_s.append(["%d overtakes" % int(st.overtakes), INK])
		if int(st.get("led", 0)) > 0: chips_s.append(["Led %d lap%s" % [int(st.led), "" if int(st.led) == 1 else "s"], YEL])
		if bool(st.fastest): chips_s.append(["Fastest lap", Color("c58cff")])
		if int(st.get("perfect", 0)) > 0: chips_s.append(["Perfect stop", GOOD])
		chips_s.append(["Damage %d%%" % int(round(float(st.dmg) * 100)), GOOD if float(st.dmg) < 0.15 else (YEL if float(st.dmg) < 0.4 else BAD)])
		for cs in chips_s:
			var pc := PanelContainer.new(); pc.add_theme_stylebox_override("panel", _sb(Color(1, 1, 1, 0.06), 10, 8, SK)); f.add_child(pc)
			pc.add_child(lbl(cs[0], 14, cs[1], fb))
	if info.get("objs", []).size() > 0:
		h4("Sponsor objectives")
		for o in info.objs: body.add_child(_obj_row(o.text, o.cash, o.ok))
		var du: Array = info.get("duel", [0, 0])
		body.add_child(lbl("Season duel with %s: you %d – %d" % [info.rival, du[0], du[1]], 14, MUTED, fb))
	h4("Classification")
	for r in out.results:
		var me: bool = r.isPlayer
		var card := PanelContainer.new(); card.add_theme_stylebox_override("panel", _sb(MAG.darkened(0.25) if me else Color(1, 1, 1, 0.04), 12, 10, SK))
		body.add_child(card)
		var row := hbox(10); card.add_child(row)
		var pl := lbl("—" if r.dnf else str(r.pos), 17, Color.WHITE if me else (YEL if r.pos == 1 and not r.dnf else MUTED), fi); pl.custom_minimum_size = Vector2(26, 0); row.add_child(pl)
		var dot := ColorRect.new(); dot.color = Color.html(r.color); dot.custom_minimum_size = Vector2(5, 18); dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER; row.add_child(dot)
		row.add_child(lbl(("YOU" if me else r.name), 16, Color.WHITE, fi if me else fb))
		var cn := lbl(r.carName, 13, Color(1, 1, 1, 0.6) if me else MUTED); cn.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(cn)
		row.add_child(lbl(D.fmt_time(r.time) if r.time != null else ("DNF" if r.dnf else ("Running" if out.dnf else "+1 lap")), 15, INK, fb))
		if info.mode == "career":
			var pt := lbl(str(0 if r.dnf else D.points_for(r.pos)), 15, YEL, fi); pt.custom_minimum_size = Vector2(30, 0); pt.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT; row.add_child(pt)
	if out.has("rep"): rewards_block(out.rep, int(info.get("cash", 0)))
	h4("Damage this race")
	var rep: Dictionary = out.report
	var items: Array = rep.lost.map(func(l): return l + " torn off") + rep.list
	if items.is_empty(): body.add_child(lbl("Clean race, not a scratch that matters.", 15, GOOD, fb))
	for it in items: body.add_child(lbl("• " + it, 15, MUTED))
	body.add_child(lbl("Damage carries over. Repair in the garage." if info.mode == "career" else "Quick race: damage isn't kept.", 14, MUTED))
	if info.get("finale") != null:
		var f: Dictionary = info.finale
		h4("%s · final standings: P%d" % [info.tier.name, f.place])
		if f.bonus: body.add_child(lbl("Championship bonus +" + D.money(f.bonus), 17, YEL, fi))
		if f.unlock: body.add_child(lbl("New series unlocked: " + str(f.get("next", "")), 17, GOOD, fi))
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
	return { "name": "You", "isPlayer": true, "carId": Save.S.current, "color": c.paint, "up": c.up, "dmg": null, "style": Progress.style_of(c), "setup": car_setup(Save.S.current) }

func _medal_lbl(m: int, sz := 15) -> Label:
	return lbl(Trial.MEDALS[m] if m > 0 else "No medal", sz, Color.html(Trial.MEDAL_COL[m]) if m > 0 else MUTED, fb)

var tkind := "road"
func trials() -> void:
	screen = "trials"; layout("Time trial", "title")
	body.add_child(lbl("Three laps alone, timed from the line. Race the ghost of your best lap for bronze, silver and gold.", 15, MUTED, null, true))
	kind_chips(tkind, func(v):
		if v != tkind: tkind = v; tsel = D.tracks_of(v)[0].id
		trials())
	if D.track_by_id(tsel).get("kind", "road") != tkind: tsel = D.tracks_of(tkind)[0].id
	h4("Track")
	var badges := {}
	for t in D.TRACKS:
		var mm := Trial.medal(t.id)
		if mm > 0: badges[t.id] = [["", "●", "●●", "●●●"][mm], Color.html(Trial.MEDAL_COL[mm])]
	track_grid(tsel, func(v): tsel = v; trials(), badges, tkind)
	var tg := Trial.targets(tsel, Save.S.current)
	var pb := Trial.best(tsel); var m := Trial.medal(tsel)
	h4("%s · your %s" % [D.track_by_id(tsel).name, D.car_by_id(Save.S.current).name])
	var g := GridContainer.new(); g.columns = 3; g.add_theme_constant_override("h_separation", 22); body.add_child(g)
	for k in [3, 2, 1]:
		g.add_child(lbl(Trial.MEDALS[k], 16, Color.html(Trial.MEDAL_COL[k]), fi))
		g.add_child(lbl(D.fmt_time(tg[k - 1]), 16, INK, fb))
		g.add_child(lbl(("+" + D.money(Trial.MEDAL_CASH[k])) if m < k else "won", 14, YEL if m < k else MUTED, fb))
	var pr := hbox(12); body.add_child(pr)
	pr.add_child(lbl("YOUR BEST", 13, MUTED, fcap)); pr.add_child(lbl(D.fmt_time(pb) if pb > 0 else "—", 20, Color.WHITE, fi)); pr.add_child(_medal_lbl(m))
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
	r.add_child(lbl("Reward collected" if st.paid else "Not beaten yet", 15, GOOD if st.paid else MUTED, fb))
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
		if r.pb: hv.add_child(lbl("New personal best!" + (" (%.2f faster)" % (r.pb_before - lap) if r.pb_before > 0 else ""), 17, GOOD, fb))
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

var chips_w := 540.0   # the width chips lay out in (the panel's content width; less beside an opt_row label)
func chips(opts: Array, cur, cb: Callable) -> void:
	# rows laid out here, for the panel's width (a flow container has no width yet when the pages are measured, and
	# its minimum height then is every chip stacked on its own row - that pushed half the settings onto page 2)
	var f := VBoxContainer.new(); f.add_theme_constant_override("separation", 8); body.add_child(f)
	var row: HBoxContainer = null; var x := 0.0
	for o in opts:
		var on: bool = o[0] == cur
		var b := btn("" if o.size() > 2 else o[1], func(): cb.call(o[0]), "primary" if on else "", false, 15)
		b.custom_minimum_size = Vector2(0, 44)
		if o.size() > 2:
			# icon and name side by side, laid out (not an icon dropped on top of centred text)
			var cc := CenterContainer.new(); _fill_parent(cc); cc.mouse_filter = Control.MOUSE_FILTER_IGNORE; b.add_child(cc)
			var hb := hbox(8); hb.mouse_filter = Control.MOUSE_FILTER_IGNORE; cc.add_child(hb)
			hb.add_child(Icon.make(o[2], Color.WHITE if on else YEL, 18))
			var tl := lbl(o[1], 15, Color.WHITE if on else Color(1, 1, 1, 0.92), fb); tl.mouse_filter = Control.MOUSE_FILTER_IGNORE; hb.add_child(tl)
			b.custom_minimum_size.x = 18 + 8 + fb.get_string_size(o[1], HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 44
		var bw: float = maxf(b.custom_minimum_size.x, fb.get_string_size(str(o[1]), HORIZONTAL_ALIGNMENT_LEFT, -1, 15).x + 36.0)
		if row == null or (x > 0.0 and x + bw > chips_w):
			row = HBoxContainer.new(); row.add_theme_constant_override("separation", 8); f.add_child(row); x = 0.0
		row.add_child(b); x += bw + 8.0

## a setting on one line: its name on the left, the choices beside it
func opt_row(name: String, opts: Array, cur, cb: Callable) -> void:
	var h := hbox(12); body.add_child(h)
	var l := lbl(name, 15, MUTED, fb); l.custom_minimum_size = Vector2(96, 44); l.vertical_alignment = VERTICAL_ALIGNMENT_CENTER; l.size_flags_vertical = Control.SIZE_SHRINK_BEGIN; h.add_child(l)
	var hold := VBoxContainer.new(); hold.size_flags_horizontal = Control.SIZE_EXPAND_FILL; h.add_child(hold)
	var keep := body; body = hold; chips_w = 540.0 - 108.0
	chips(opts, cur, cb)
	body = keep; chips_w = 540.0

## a circuit as a card: its outline, its name, an optional badge (medals); selected = magenta frame
func track_card(t: Dictionary, sel: bool, cb: Callable, badge := "", badge_col := YEL) -> Button:
	var b := Button.new(); b.custom_minimum_size = Vector2(104, 92); b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	var nb := _sb(CARD_HI if sel else CARD, 10, 6); if sel: nb.border_color = MAG; nb.set_border_width_all(3)
	for st in ["normal", "hover", "pressed"]: b.add_theme_stylebox_override(st, nb)
	b.pressed.connect(func(): Haptics.tick(6); Sound.click(); cb.call())
	var v := VBoxContainer.new(); _fill_parent(v); v.offset_left = 6; v.offset_right = -6; v.offset_top = 6; v.offset_bottom = -4
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE; v.add_theme_constant_override("separation", 2); b.add_child(v)
	var th := TrackThumb.make(t.id, Color.WHITE if sel else Color(1, 1, 1, 0.75), 2.6); th.size_flags_vertical = Control.SIZE_EXPAND_FILL; v.add_child(th)
	var nm := lbl(t.name, 11, Color.WHITE if sel else MUTED, fb); nm.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	nm.mouse_filter = Control.MOUSE_FILTER_IGNORE; v.add_child(fit(nm, 8))
	if badge != "":
		var bl := lbl(badge, 11, badge_col, fb); bl.position = Vector2(8, 4); bl.mouse_filter = Control.MOUSE_FILTER_IGNORE; b.add_child(bl)
	return b

func track_grid(cur: String, cb: Callable, badges := {}, kind := "road") -> void:
	var g := GridContainer.new(); g.columns = 5; g.add_theme_constant_override("h_separation", 8); g.add_theme_constant_override("v_separation", 8); body.add_child(g)
	for t in D.tracks_of(kind):
		var bd: Array = badges.get(t.id, ["", YEL])
		g.add_child(track_card(t, t.id == cur, func(): cb.call(t.id), bd[0], bd[1]))

func quick() -> void:
	screen = "quick"; layout("Quick race", "title")
	if not q.has("kind"): q.kind = D.track_by_id(q.track).get("kind", "road")
	kind_chips(q.kind, func(v):
		if v != q.kind:
			q.kind = v; q.track = D.tracks_of(v)[0].id; q.laps = D.kind_info(v).def
		quick())
	var KI: Dictionary = D.kind_info(q.kind)
	body.add_child(lbl(KI.blurb, 14, MUTED, null, true))
	if D.track_by_id(q.track).get("kind", "road") != q.kind: q.track = D.tracks_of(q.kind)[0].id
	if not (KI.laps as Array).has(q.laps): q.laps = KI.def
	h4("Track")
	track_grid(q.track, func(v): q.track = v; quick(), {}, q.kind)
	var lopts := []
	for n in KI.laps: lopts.append([n, "%d %s" % [n, KI.unit if n != 1 else str(KI.unit).trim_suffix("s")]])
	h4("Race")
	opt_row("Length", lopts, q.laps, func(v): q.laps = v; quick())
	var tiers := []
	for i in D.tiers_of("road"):
		var tn: String = D.TIERS[i].name
		tiers.append([i, { "Club Cup": "Club", "Regional Series": "Regional", "National Touring": "National", "Slipstream Masters": "Masters" }.get(tn, tn)])
	opt_row("Rivals", tiers, q.lvl, func(v): q.lvl = v; quick())
	var ticon := { "day": "sun", "dusk": "dusk", "night": "moon" }
	var tods := []
	for k in D.TOD: tods.append([k, D.TOD[k].name, ticon.get(k, "sun")])
	tods.append(["random", "Random", "dice"])
	opt_row("Time", tods, q.tm, func(v): q.tm = v; quick())
	var wicon := { "clear": "sun", "overcast": "cloud", "rain": "rain" }
	var wxs := []
	for k in D.WX: wxs.append([k, D.WX[k].name, wicon.get(k, "cloud")])
	wxs.append(["random", "Random", "dice"])
	opt_row("Weather", wxs, q.wx, func(v): q.wx = v; quick())
	body.add_child(lbl("Setup: " + _setup_summary(car_setup(Save.S.current)) + " (change it in the garage)", 13, MUTED, null, true))
	body.add_child(lbl("Your %s, fresh. %s rivals%s. Damage doesn't carry over." % [D.car_by_id(Save.S.current).name, "Nineteen" if q.kind == "oval" else "Eight", " (as ghosts)" if q.kind == "rally" else ""], 14, MUTED, null, true))
	body.add_child(pin(big("Start race", func():
		main_ref.again = _quick_go; _quick_go(), true)))

func _quick_go() -> void:
		var t: Dictionary = D.TIERS[q.lvl]; var c: Dictionary = Save.S.cars[Save.S.current]
		var up := { "engine": t.aiUp, "tyres": t.aiUp, "brakes": t.aiUp, "aero": t.aiUp, "chassis": t.aiUp }
		var names := D.DRIVERS.duplicate(); names.shuffle(); var cols := D.AI_COLORS.duplicate(); cols.shuffle()
		var grid := []
		var nr := D.rivals_for(q.get("kind", "road"))
		for k in nr: grid.append({ "name": names[k], "carId": t.ai[randi() % t.ai.size()], "color": cols[k % cols.size()], "up": up, "skill": t.skill[0] + randf() * (t.skill[1] - t.skill[0]) })
		grid.insert(4 if nr < 12 else 9, { "name": "You", "isPlayer": true, "carId": Save.S.current, "color": c.paint, "up": c.up, "dmg": null, "style": Progress.style_of(Save.S.cars[Save.S.current]), "setup": car_setup(Save.S.current) })
		start_race.emit({ "mode": "quick", "trackId": q.track, "laps": q.laps, "grid": grid,
			"weather": D.random_weather() if q.wx == "random" else q.wx, "time": D.random_time() if q.tm == "random" else q.tm })
