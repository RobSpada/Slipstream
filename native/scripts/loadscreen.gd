class_name LoadScreen
extends Control
## Full-screen loading card shown while a race is being built: track name and outline, the conditions, a slanted
## progress bar and what is being built right now. Drawn over everything (its own CanvasLayer) and faded out when
## the race is ready.

const MAG := Color("c25bd6")   # orchid accent: the game's magenta, a little calmer
const MAG_HI := Color("d47ee4")
const INK := Color("f7f3ec")
const MUTED := Color("a3a9c2")
const BG := Color("1b1f33")
const SK := 0.0   # upright (calm look)

var title := ""; var sub := ""; var what := ""
var target := 0.0; var shown := 0.0
var outline := PackedVector2Array()
var font_b: FontVariation; var font_i: FontVariation
var t := 0.0; var fading := false

static func open(parent: Node, cfg: Dictionary) -> LoadScreen:
	var layer := CanvasLayer.new(); layer.layer = 90; parent.add_child(layer)
	var ls := LoadScreen.new(); layer.add_child(ls)
	var def: Dictionary = D.track_by_id(cfg.trackId)
	ls.title = String(def.get("name", "")).to_upper()
	var W := D.conditions(cfg.get("time", "day"), cfg.get("weather", "clear"))
	var mode := { "career": "CHAMPIONSHIP ROUND", "trial": "TIME TRIAL", "daily": "DAILY CHALLENGE" }.get(cfg.get("mode", ""), "QUICK RACE")
	ls.sub = mode + "  ·  " + String(W.get("name", "")).to_upper()
	var tr := Track.new(def)
	for i in range(0, tr.N, maxi(1, tr.N / 160)): ls.outline.append(Vector2(tr.x[i], tr.y[i]))
	return ls

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP
	process_mode = Node.PROCESS_MODE_ALWAYS
	var tag := TextServerManager.get_primary_interface().name_to_tag("wght")
	font_b = FontVariation.new(); font_b.base_font = load("res://fonts/Saira.ttf"); font_b.variation_opentype = { tag: 700 }
	font_i = FontVariation.new(); font_i.base_font = load("res://fonts/Saira.ttf"); font_i.variation_opentype = { tag: 720 }

func progress(f: float, w: String) -> void:
	target = maxf(target, f); what = w; shown = maxf(shown, target - 0.12)
	queue_redraw()

## fade out and remove the whole layer
func close() -> void:
	fading = true
	var tw := create_tween(); tw.tween_property(self, "modulate:a", 0.0, 0.3)
	tw.tween_callback(func(): get_parent().queue_free())

func _process(dt: float) -> void:
	t += dt; shown = move_toward(shown, target, dt * 1.5); queue_redraw()

func _draw() -> void:
	var vs := size
	draw_rect(Rect2(Vector2.ZERO, vs), BG)
	# diagonal speed stripes in the background
	for k in 9:
		var x0 := fmod(k * 260.0 + t * 40.0, vs.x + 600.0) - 300.0
		var c := Color(MAG.r, MAG.g, MAG.b, 0.05 if k % 2 == 0 else 0.03)
		draw_colored_polygon(PackedVector2Array([Vector2(x0, vs.y), Vector2(x0 + 70, vs.y), Vector2(x0 + 70 + vs.y * 0.45, 0), Vector2(x0 + vs.y * 0.45, 0)]), c)
	var cx := vs.x * 0.5
	# track outline, fitted into a box above the title, drawn up to the build progress
	if outline.size() > 2:
		var bmin := outline[0]; var bmax := outline[0]
		for p in outline: bmin = bmin.min(p); bmax = bmax.max(p)
		var box := Rect2(cx - vs.y * 0.34, vs.y * 0.08, vs.y * 0.68, vs.y * 0.34)
		var sc := minf(box.size.x / maxf(bmax.x - bmin.x, 1.0), box.size.y / maxf(bmax.y - bmin.y, 1.0))
		var off := box.get_center() - (bmin + bmax) * 0.5 * sc
		var pts := PackedVector2Array()
		for p in outline: pts.append(p * sc + off)
		pts.append(pts[0])
		draw_polyline(pts, Color(1, 1, 1, 0.12), 7.0, true)
		var n := int(round(shown * (pts.size() - 1)))
		if n >= 1: draw_polyline(pts.slice(0, n + 1), MAG_HI, 5.0, true)
		if n >= 1: draw_circle(pts[n], 7.0, INK)
	var ty := vs.y * 0.56
	_text_c(title, font_i, 46, Vector2(cx, ty), INK)
	_text_c(sub, font_b, 18, Vector2(cx, ty + 34), MUTED)
	# slanted progress bar
	var bw := minf(vs.x * 0.56, 620.0); var bh := 18.0; var bx := cx - bw / 2.0; var by := ty + 72.0
	var sk := bh * SK * 2.0
	draw_colored_polygon(PackedVector2Array([Vector2(bx + sk, by), Vector2(bx + bw + sk, by), Vector2(bx + bw, by + bh), Vector2(bx, by + bh)]), Color(1, 1, 1, 0.08))
	var fw := bw * clampf(shown, 0.0, 1.0)
	if fw > 1.0:
		draw_colored_polygon(PackedVector2Array([Vector2(bx + sk, by), Vector2(bx + fw + sk, by), Vector2(bx + fw, by + bh), Vector2(bx, by + bh)]), MAG)
		# a moving glint on the filled part
		var gx := bx + fmod(t * 260.0, maxf(fw, 1.0))
		draw_colored_polygon(PackedVector2Array([Vector2(gx + sk, by), Vector2(gx + 26 + sk, by), Vector2(gx + 26, by + bh), Vector2(gx, by + bh)]), Color(1, 1, 1, 0.22))
	var dots := ".".repeat(1 + int(t * 3.0) % 3)
	draw_string(font_b, Vector2(bx, by + bh + 30), (what.to_upper() + dots) if shown < 0.999 else "READY", HORIZONTAL_ALIGNMENT_LEFT, -1, 16, MUTED)
	draw_string(font_i, Vector2(bx + bw - 80, by + bh + 30), "%d%%" % int(round(shown * 100.0)), HORIZONTAL_ALIGNMENT_RIGHT, 80, 20, INK)

func _text_c(s: String, f: Font, sz: int, at: Vector2, col: Color) -> void:
	var w := f.get_string_size(s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
	draw_string(f, Vector2(at.x - w / 2.0 + 2, at.y + 2), s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, Color(0, 0, 0, 0.5))
	draw_string(f, Vector2(at.x - w / 2.0, at.y), s, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, col)
