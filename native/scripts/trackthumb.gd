class_name TrackThumb
extends Control
## A circuit's outline (smoothed from its control points), drawn as a thick line with an ink edge, the start
## marked with a small chequer. Used on the track cards and the HUD-style previews.

static var _cache := {}
var track_id := ""
var col := Color.WHITE
var ink := Color(0, 0, 0, 0.55)
var width := 3.0

static func make(id: String, c := Color.WHITE, w := 3.0) -> TrackThumb:
	var t := TrackThumb.new(); t.track_id = id; t.col = c; t.width = w; t.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return t

static func outline(id: String) -> PackedVector2Array:
	if _cache.has(id): return _cache[id]
	var P: Array = D.track_by_id(id).pts; var n := P.size(); var o := PackedVector2Array()
	for i in n:
		var p0 := Vector2(P[(i - 1 + n) % n][0], P[(i - 1 + n) % n][1]); var p1 := Vector2(P[i][0], P[i][1])
		var p2 := Vector2(P[(i + 1) % n][0], P[(i + 1) % n][1]); var p3 := Vector2(P[(i + 2) % n][0], P[(i + 2) % n][1])
		for k in 6:
			var t := k / 6.0; var t2 := t * t; var t3 := t2 * t
			o.append(0.5 * ((2.0 * p1) + (-p0 + p2) * t + (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2 + (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3))
	o.append(o[0])
	_cache[id] = o
	return o

func _draw() -> void:
	var pts := outline(track_id)
	var mn := Vector2(INF, INF); var mx := Vector2(-INF, -INF)
	for p in pts: mn = mn.min(p); mx = mx.max(p)
	var pad := width * 2.0 + 2.0
	var sc := minf((size.x - pad * 2) / maxf(mx.x - mn.x, 1.0), (size.y - pad * 2) / maxf(mx.y - mn.y, 1.0))
	var off := (size - (mx - mn) * sc) * 0.5
	var q := PackedVector2Array()
	for p in pts: q.append(off + (p - mn) * sc)
	draw_polyline(q, ink, width + 3.0, true)
	draw_polyline(q, col, width, true)
	# the start line
	var a := q[0]; var b := q[1]; var d := (b - a).normalized(); var nrm := Vector2(-d.y, d.x)
	for k in 4:
		draw_line(a + nrm * (k - 1.5) * width * 0.9, a + nrm * (k - 0.5) * width * 0.9, Color.WHITE if k % 2 == 0 else Color(0.1, 0.1, 0.12), width * 1.1)
