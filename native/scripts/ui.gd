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

# ---------------- touch drag scrolling ----------------
# Lists scroll by dragging anywhere on them, buttons included: a press only becomes a tap if the finger hasn't moved;
# once it moves past a few pixels the list scrolls (with momentum) and the button press is cancelled.
var _ds: ScrollContainer = null; var _d0 := Vector2(); var _dv0 := 0.0; var _dragging := false
var _fling: ScrollContainer = null; var _fv := 0.0; var _last_y := 0.0; var _last_t := 0

func _scroll_at(p: Vector2) -> ScrollContainer:
	if not visible or not is_visible_in_tree(): return null
	for n in find_children("*", "ScrollContainer", true, false):
		var sc := n as ScrollContainer
		if sc.is_visible_in_tree() and sc.get_global_rect().has_point(p) and sc.get_v_scroll_bar().max_value > sc.size.y + 1.0: return sc
	return null

func _input(e: InputEvent) -> void:
	var pressed := false; var released := false; var moved := false; var pos := Vector2()
	if e is InputEventScreenTouch and (e as InputEventScreenTouch).index == 0:
		pos = (e as InputEventScreenTouch).position; pressed = e.pressed; released = not e.pressed
	elif e is InputEventScreenDrag and (e as InputEventScreenDrag).index == 0:
		pos = (e as InputEventScreenDrag).position; moved = true
	elif e is InputEventMouseButton and (e as InputEventMouseButton).button_index == MOUSE_BUTTON_LEFT and not DisplayServer.is_touchscreen_available():
		pos = (e as InputEventMouseButton).position; pressed = e.pressed; released = not e.pressed
	elif e is InputEventMouseMotion and _ds != null and not DisplayServer.is_touchscreen_available():
		pos = (e as InputEventMouseMotion).position; moved = true
	else:
		return
	if pressed:
		_fling = null; _fv = 0.0
		_ds = _scroll_at(pos); _d0 = pos; _dragging = false
		if _ds: _dv0 = _ds.scroll_vertical; _last_y = pos.y; _last_t = Time.get_ticks_msec()
	elif moved and _ds:
		var dy := pos.y - _d0.y
		if not _dragging and absf(dy) > 10.0:
			_dragging = true; _d0 = pos; _dv0 = _ds.scroll_vertical
			_ds.propagate_notification(NOTIFICATION_SCROLL_BEGIN)
		if _dragging:
			_ds.scroll_vertical = int(round(_dv0 - (pos.y - _d0.y)))
			var t := Time.get_ticks_msec(); var dt := maxf(1.0, float(t - _last_t)) / 1000.0
			_fv = lerpf(_fv, -(pos.y - _last_y) / dt, 0.5); _last_y = pos.y; _last_t = t
			get_viewport().set_input_as_handled()
	elif released and _ds:
		if _dragging:
			get_viewport().set_input_as_handled()
			if Time.get_ticks_msec() - _last_t < 80: _fling = _ds
			else: _fv = 0.0
		_ds = null; _dragging = false

func _process(dt: float) -> void:
	if _fling == null: return
	if not is_instance_valid(_fling) or absf(_fv) < 20.0: _fling = null; return
	_fling.scroll_vertical = int(round(_fling.scroll_vertical + _fv * dt))
	_fv *= pow(0.04, dt)

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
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

func layout(title: String, back: String, short_stage := false) -> VBoxContainer:
	clear_screen()
	if main_ref: main_ref.showroom.menu_side = true
	var root := MarginContainer.new(); root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for m in ["left", "right", "top", "bottom"]: root.add_theme_constant_override("margin_" + m, 18)
	add_child(root)
	var row := hbox(18); root.add_child(row)
	var left := VBoxContainer.new(); left.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(left)
	var top := hbox(12); left.add_child(top)
	if back != "":
		var bb := btn("‹", func(): go(back), "", false, 30); bb.custom_minimum_size = Vector2(56, 56); top.add_child(bb)
	top.add_child(lbl(title, 34, INK, fi))
	var sp := Control.new(); sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL; top.add_child(sp)
	panel = PanelContainer.new(); panel.custom_minimum_size = Vector2(560, 0); panel.size_flags_vertical = Control.SIZE_EXPAND_FILL; row.add_child(panel)
	var sc := ScrollContainer.new(); sc.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED; panel.add_child(sc)
	body = VBoxContainer.new(); body.size_flags_horizontal = Control.SIZE_EXPAND_FILL; body.add_theme_constant_override("separation", 10); sc.add_child(body)
	var cash := lbl(D.money(Save.S.money), 22, INK, fi); cash.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	body.add_child(cash)
	return body

func h4(t: String) -> void:
	var l := lbl(t.to_upper(), 13, MUTED, fb); body.add_child(l)

func go(where: String) -> void:
	call(where)

# ---------------- screens ----------------
func title() -> void:
	screen = "title"; clear_screen()
	if main_ref: main_ref.showroom.menu_side = false
	var root := MarginContainer.new(); root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for m in ["left", "right", "top", "bottom"]: root.add_theme_constant_override("margin_" + m, 28)
	add_child(root)
	var row := hbox(0); root.add_child(row)
	var sp := Control.new(); sp.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(sp)
	var col := VBoxContainer.new(); col.custom_minimum_size = Vector2(470, 0); col.alignment = BoxContainer.ALIGNMENT_CENTER; col.add_theme_constant_override("separation", 12); row.add_child(col)
	var logo := hbox(0); logo.alignment = BoxContainer.ALIGNMENT_CENTER
	logo.add_child(lbl("SLIP", 72, MAG, fi)); logo.add_child(lbl("STREAM", 72, INK, fi)); col.add_child(logo)
	col.add_child(big("Career", career, true)); col.add_child(big("Quick race", quick)); col.add_child(big("Garage", garage))
	if Save.S.champ != null:
		var ch: Dictionary = Save.S.champ
		var h := lbl("Championship in progress: %s, round %d" % [D.TIERS[ch.tier].name, ch.round + 1], 15, MUTED); h.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER; col.add_child(h)
	var r := hbox(14); r.alignment = BoxContainer.ALIGNMENT_CENTER; col.add_child(r)
	r.add_child(lbl(D.money(Save.S.money), 20, INK, fi))
	r.add_child(btn("Sound off" if Save.S.muted else "Sound on", func():
		Save.S.muted = not Save.S.muted; Sound.set_muted(Save.S.muted); Save.save(); title(), "link"))
	r.add_child(btn("Haptics on" if Save.S.get("haptics", true) else "Haptics off", func():
		Save.S.haptics = not Save.S.get("haptics", true); Haptics.on = Save.S.haptics; Save.save(); title(), "link"))
	r.add_child(btn("Reset save", func(): confirm("Erase all career progress, cars and money?", func():
		Save.reset(); main_ref.refresh_show(); title()), "link"))

func confirm(msg: String, yes: Callable) -> void:
	var dim := ColorRect.new(); dim.color = Color(0, 0, 0, 0.5); dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); add_child(dim)
	var cc := CenterContainer.new(); cc.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT); dim.add_child(cc)
	var p := PanelContainer.new(); p.custom_minimum_size = Vector2(440, 0); cc.add_child(p)
	var v := VBoxContainer.new(); v.add_theme_constant_override("separation", 16); p.add_child(v)
	v.add_child(lbl(msg, 20, INK, null, true))
	var h := hbox(10); v.add_child(h)
	h.add_child(btn("Cancel", func(): dim.queue_free()))
	var d := btn("Erase", func():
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

func garage() -> void:
	screen = "garage"; layout("Garage", "title")
	var id: String = Save.S.current; var c: Dictionary = Save.S.cars[id]; var spec := D.car_by_id(id)
	var th := hbox(10); th.add_child(lbl(spec.name, 26, INK, fi)); th.add_child(lbl(spec.cls, 15, MUTED)); body.add_child(th)
	var pr := hbox(8); body.add_child(pr)
	for p in D.PAINTS:
		var sw := Button.new(); sw.custom_minimum_size = Vector2(44, 44)
		var s := StyleBoxFlat.new(); s.bg_color = Color.html(p); s.set_corner_radius_all(22)
		if p == c.paint:
			s.border_color = INK; s.set_border_width_all(3)
		for st in ["normal", "hover", "pressed"]: sw.add_theme_stylebox_override(st, s)
		sw.pressed.connect(func():
			Haptics.tick(8); c.paint = p; Save.save(); main_ref.refresh_show(); garage())
		pr.add_child(sw)
	condition_block(id)
	h4("Performance")
	for st in Save.car_stats(id, c.up): body.add_child(meter(st[0], st[1]))
	h4("Upgrades")
	for u in D.UPGRADES:
		var lv: int = c.up[u.id]; var cost := Save.up_cost(id, lv); var mx := lv >= D.MAX_UP
		var row := hbox(10); body.add_child(row)
		var col := VBoxContainer.new(); col.size_flags_horizontal = Control.SIZE_EXPAND_FILL; row.add_child(col)
		var t := hbox(8); t.add_child(lbl(u.name, 17, INK, fb)); t.add_child(lbl(("●".repeat(lv)) + ("○".repeat(D.MAX_UP - lv)), 15, MAG)); col.add_child(t)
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
		body.add_child(lbl(("✓ " if done else ("▸ " if nxt else "   ")) + "%s · %d laps" % [D.track_by_id(r.track).name, r.laps], 17, MAG if nxt else (MUTED if done else INK), fb))
	if in_this:
		h4("Standings"); standings(ch)
	h4("Your car"); condition_block(id)
	if other:
		body.add_child(lbl("You're mid-way through %s." % D.TIERS[ch.tier].name, 15, Color("e5484d"), fb))
		body.add_child(btn("Abandon it and start this one", func():
			Save.S.champ = null; Save.save(); champ(ti)))
	else:
		body.add_child(big("Race round %d" % (ch.round + 1) if in_this else "Start championship", func():
			if not in_this: new_champ(ti)
			race_champ(), true, not Save.driveable(Save.S.cars[id].dmg)))

func race_champ() -> void:
	var ch: Dictionary = Save.S.champ; var t: Dictionary = D.TIERS[ch.tier]; var rd: Dictionary = t.rounds[ch.round]; var c: Dictionary = Save.S.cars[Save.S.current]
	var me := { "name": "You", "isPlayer": true, "carId": Save.S.current, "color": c.paint, "up": c.up, "dmg": c.dmg }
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
	var head := hbox(14); body.add_child(head)
	head.add_child(lbl("DNF" if out.dnf else "P%d" % out.playerPos, 54, MAG, fi))
	var hv := VBoxContainer.new(); head.add_child(hv)
	if out.best != null: hv.add_child(lbl("Best lap " + D.fmt_time(out.best), 16, MUTED))
	if info.mode == "career": hv.add_child(lbl("No prize money" if out.dnf else "+" + D.money(info.earned), 20, INK, fb))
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
	var act := hbox(10); body.add_child(act)
	if info.mode == "career":
		var nb := big("Next round" if Save.S.champ != null else "Career", func():
			if Save.S.champ != null: champ(Save.S.champ.tier)
			else: career(), true); nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL; act.add_child(nb)
		var gb := big("Garage", garage); gb.size_flags_horizontal = Control.SIZE_EXPAND_FILL; act.add_child(gb)
	else:
		var nb := big("Race again", quick, true); nb.size_flags_horizontal = Control.SIZE_EXPAND_FILL; act.add_child(nb)
		var mb := big("Menu", title); mb.size_flags_horizontal = Control.SIZE_EXPAND_FILL; act.add_child(mb)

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
	body.add_child(big("Race", func():
		var t: Dictionary = D.TIERS[q.lvl]; var c: Dictionary = Save.S.cars[Save.S.current]
		var up := { "engine": t.aiUp, "tyres": t.aiUp, "brakes": t.aiUp, "aero": t.aiUp, "chassis": t.aiUp }
		var names := D.DRIVERS.duplicate(); names.shuffle(); var cols := D.AI_COLORS.duplicate(); cols.shuffle()
		var grid := []
		for k in 8: grid.append({ "name": names[k], "carId": t.ai[randi() % t.ai.size()], "color": cols[k], "up": up, "skill": t.skill[0] + randf() * (t.skill[1] - t.skill[0]) })
		grid.insert(4, { "name": "You", "isPlayer": true, "carId": Save.S.current, "color": c.paint, "up": c.up, "dmg": null })
		start_race.emit({ "mode": "quick", "trackId": q.track, "laps": q.laps, "grid": grid,
			"weather": D.random_weather() if q.wx == "random" else q.wx, "time": D.random_time() if q.tm == "random" else q.tm }), true))
