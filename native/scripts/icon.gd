class_name Icon
extends Control
## Small vector icons for the menus (the font has no symbols): drawn with lines and polygons, any colour, any size.

var kind := ""
var col := Color.WHITE

static func make(k: String, c := Color.WHITE, px := 26.0) -> Icon:
	var i := Icon.new(); i.kind = k; i.col = c; i.custom_minimum_size = Vector2(px, px)
	i.mouse_filter = Control.MOUSE_FILTER_IGNORE; i.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	return i

func _draw() -> void:
	var s := minf(size.x, size.y); var o := (size - Vector2(s, s)) * 0.5
	var P := func(x: float, y: float) -> Vector2: return o + Vector2(x, y) * s
	var w := maxf(1.6, s * 0.09)
	match kind:
		"flag":   # chequered flag on a pole
			draw_line(P.call(0.18, 0.08), P.call(0.18, 0.95), col, w, true)
			for r in 3:
				for c in 4:
					if (r + c) % 2 == 0:
						var a: Vector2 = P.call(0.24 + c * 0.17, 0.1 + r * 0.15)
						draw_rect(Rect2(a, Vector2(0.17, 0.15) * s), col)
			draw_rect(Rect2(P.call(0.24, 0.1), Vector2(0.68, 0.45) * s), col, false, w * 0.6)
		"clock":  # stopwatch
			var c0: Vector2 = P.call(0.5, 0.56)
			draw_arc(c0, s * 0.36, 0, TAU, 32, col, w, true)
			draw_line(c0, c0 + Vector2(0, -0.24) * s, col, w, true); draw_line(c0, c0 + Vector2(0.16, 0.06) * s, col, w, true)
			draw_rect(Rect2(P.call(0.42, 0.06), Vector2(0.16, 0.1) * s), col)
		"cal":    # calendar
			draw_rect(Rect2(P.call(0.1, 0.18), Vector2(0.8, 0.72) * s), col, false, w)
			draw_rect(Rect2(P.call(0.1, 0.18), Vector2(0.8, 0.18) * s), col)
			draw_line(P.call(0.3, 0.06), P.call(0.3, 0.26), col, w, true); draw_line(P.call(0.7, 0.06), P.call(0.7, 0.26), col, w, true)
			for r in 2:
				for c in 3: draw_rect(Rect2(P.call(0.2 + c * 0.22, 0.48 + r * 0.2), Vector2(0.12, 0.1) * s), col)
		"wrench":
			draw_line(P.call(0.22, 0.82), P.call(0.62, 0.42), col, w * 1.8, true)
			draw_arc(P.call(0.7, 0.32), s * 0.17, -2.4, 2.0, 16, col, w * 1.4, true)
		"trophy":
			var cup := PackedVector2Array([P.call(0.24, 0.12), P.call(0.76, 0.12), P.call(0.7, 0.42), P.call(0.58, 0.56), P.call(0.42, 0.56), P.call(0.3, 0.42)])
			draw_colored_polygon(cup, col)
			draw_arc(P.call(0.24, 0.27), s * 0.13, PI * 0.5, PI * 1.5, 10, col, w, true); draw_arc(P.call(0.76, 0.27), s * 0.13, -PI * 0.5, PI * 0.5, 10, col, w, true)
			draw_rect(Rect2(P.call(0.45, 0.56), Vector2(0.1, 0.18) * s), col); draw_rect(Rect2(P.call(0.3, 0.74), Vector2(0.4, 0.12) * s), col)
		"gear":
			var c0: Vector2 = P.call(0.5, 0.5)
			for k in 8:
				var a := k * TAU / 8
				draw_line(c0 + Vector2(cos(a), sin(a)) * s * 0.26, c0 + Vector2(cos(a), sin(a)) * s * 0.44, col, w * 1.7)
			draw_arc(c0, s * 0.28, 0, TAU, 24, col, w * 1.6, true)
			draw_arc(c0, s * 0.1, 0, TAU, 16, col, w, true)
		"target":
			var c0: Vector2 = P.call(0.5, 0.5)
			draw_arc(c0, s * 0.4, 0, TAU, 28, col, w, true); draw_arc(c0, s * 0.22, 0, TAU, 20, col, w, true)
			draw_circle(c0, s * 0.07, col)
		"car":
			var body := PackedVector2Array([P.call(0.06, 0.66), P.call(0.1, 0.48), P.call(0.3, 0.42), P.call(0.42, 0.26), P.call(0.7, 0.26), P.call(0.84, 0.44), P.call(0.95, 0.5), P.call(0.95, 0.66)])
			draw_colored_polygon(body, col)
			draw_circle(P.call(0.28, 0.68), s * 0.11, col); draw_circle(P.call(0.76, 0.68), s * 0.11, col)
		"lock":
			draw_rect(Rect2(P.call(0.22, 0.46), Vector2(0.56, 0.44) * s), col)
			draw_arc(P.call(0.5, 0.44), s * 0.19, PI, TAU, 14, col, w * 1.3, true)
			draw_line(P.call(0.31, 0.44), P.call(0.31, 0.5), col, w * 1.3); draw_line(P.call(0.69, 0.44), P.call(0.69, 0.5), col, w * 1.3)
		"tick":
			draw_polyline(PackedVector2Array([P.call(0.18, 0.52), P.call(0.42, 0.76), P.call(0.84, 0.26)]), col, w * 1.7, true)
		"cross":
			draw_line(P.call(0.24, 0.24), P.call(0.76, 0.76), col, w * 1.6, true); draw_line(P.call(0.76, 0.24), P.call(0.24, 0.76), col, w * 1.6, true)
		"dot":
			draw_arc(P.call(0.5, 0.5), s * 0.24, 0, TAU, 20, col, w * 1.2, true)
		"play":
			draw_colored_polygon(PackedVector2Array([P.call(0.3, 0.18), P.call(0.82, 0.5), P.call(0.3, 0.82)]), col)
		"back":
			draw_polyline(PackedVector2Array([P.call(0.62, 0.2), P.call(0.32, 0.5), P.call(0.62, 0.8)]), col, w * 1.6, true)
		"next":
			draw_polyline(PackedVector2Array([P.call(0.38, 0.2), P.call(0.68, 0.5), P.call(0.38, 0.8)]), col, w * 1.6, true)
		"coin":
			draw_circle(P.call(0.5, 0.5), s * 0.4, col)
			draw_arc(P.call(0.5, 0.5), s * 0.27, 0, TAU, 20, Color(0, 0, 0, 0.35), w, true)
		"flame":
			draw_colored_polygon(PackedVector2Array([P.call(0.5, 0.06), P.call(0.74, 0.4), P.call(0.8, 0.66), P.call(0.66, 0.9), P.call(0.34, 0.9), P.call(0.2, 0.66), P.call(0.3, 0.42), P.call(0.42, 0.52)]), col)
		"sun":
			var c0: Vector2 = P.call(0.5, 0.5)
			draw_circle(c0, s * 0.2, col)
			for k in 8:
				var a := k * TAU / 8
				draw_line(c0 + Vector2(cos(a), sin(a)) * s * 0.3, c0 + Vector2(cos(a), sin(a)) * s * 0.44, col, w, true)
		"moon":
			draw_circle(P.call(0.46, 0.5), s * 0.36, col)
			draw_circle(P.call(0.62, 0.4), s * 0.3, Color(0.11, 0.1, 0.16))
		"rain":
			draw_colored_polygon(PackedVector2Array([P.call(0.14, 0.52), P.call(0.24, 0.32), P.call(0.42, 0.26), P.call(0.56, 0.14), P.call(0.76, 0.22), P.call(0.86, 0.4), P.call(0.86, 0.52)]), col)
			for k in 3: draw_line(P.call(0.28 + k * 0.2, 0.64), P.call(0.22 + k * 0.2, 0.86), col, w, true)
		"cloud":
			draw_circle(P.call(0.36, 0.56), s * 0.2, col); draw_circle(P.call(0.58, 0.44), s * 0.25, col); draw_circle(P.call(0.76, 0.6), s * 0.16, col)
			draw_rect(Rect2(P.call(0.2, 0.56), Vector2(0.6, 0.2) * s), col)
		"dusk":
			draw_arc(P.call(0.5, 0.66), s * 0.26, PI, TAU, 16, col, w * 1.4, true)
			draw_line(P.call(0.08, 0.68), P.call(0.92, 0.68), col, w, true)
			for k in 5:
				var a := PI + (k + 0.5) * PI / 5
				draw_line(P.call(0.5, 0.66) + Vector2(cos(a), sin(a)) * s * 0.34, P.call(0.5, 0.66) + Vector2(cos(a), sin(a)) * s * 0.44, col, w, true)
		"road":   # a circuit's winding tarmac: an S of road with a dashed centre line
			var L := PackedVector2Array(); var Rr := PackedVector2Array(); var C := PackedVector2Array()
			for k in 13:
				var t := float(k) / 12.0; var y := 0.92 - t * 0.84; var x := 0.5 + sin(t * PI * 1.6 - 0.4) * 0.2
				L.append(P.call(x - 0.14, y)); Rr.append(P.call(x + 0.14, y)); C.append(P.call(x, y))
			draw_polyline(L, col, w, true); draw_polyline(Rr, col, w, true)
			for k in range(0, 12, 3): draw_line(C[k], C[k + 1], col, w * 0.7, true)
		"rally":  # a gravel stage: a road through the trees, throwing up dust
			draw_colored_polygon(PackedVector2Array([P.call(0.72, 0.1), P.call(0.9, 0.46), P.call(0.54, 0.46)]), col)
			draw_line(P.call(0.72, 0.46), P.call(0.72, 0.56), col, w, true)
			var R2 := PackedVector2Array()
			for k in 11:
				var t := float(k) / 10.0
				R2.append(P.call(0.12 + t * 0.6, 0.9 - t * 0.3 - sin(t * PI) * 0.18))
			draw_polyline(R2, col, w * 1.6, true)
			for q in [Vector2(0.14, 0.62), Vector2(0.26, 0.54), Vector2(0.2, 0.42)]: draw_circle(P.call(q.x, q.y), s * 0.055, col)
		"oval":   # an oval track: a banked ring
			var O := PackedVector2Array(); var I := PackedVector2Array()
			for k in 33:
				var a := TAU * k / 32.0
				O.append(P.call(0.5 + cos(a) * 0.42, 0.5 + sin(a) * 0.28)); I.append(P.call(0.5 + cos(a) * 0.25, 0.5 + sin(a) * 0.12))
			draw_polyline(O, col, w * 1.2, true); draw_polyline(I, col, w * 0.8, true)
		"dice":
			draw_rect(Rect2(P.call(0.14, 0.14), Vector2(0.72, 0.72) * s), col, false, w)
			for q in [Vector2(0.32, 0.32), Vector2(0.5, 0.5), Vector2(0.68, 0.68)]: draw_circle(P.call(q.x, q.y), s * 0.07, col)
