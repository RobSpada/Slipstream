class_name Q
## Graphics quality profile. The browser build (WebGL, single-threaded) gets a lighter profile; the native app keeps
## full quality.
static var low := OS.has_feature("web") or OS.get_cmdline_user_args().has("--low")   # (--low: test the phone profile)
static var res_lo := 0.9 if low else 0.6
static var res_hi := 0.9 if low else 1.0

## the browser canvas runs at the screen's full pixel density (up to 3x) so text and HUD are crisp; the 3D scene
## renders at ~2.7 pixels per point when the phone keeps up, and steps down (to ~2) if it doesn't
static var dpr := 1.0
## test flags: command-line user args, or ?t=--flag in the browser build (set by main.gd)
static var argv := OS.get_cmdline_user_args()
static func flag(name: String) -> bool:
	return argv.has("--" + name)
static var perf := false      # Settings > Graphics > Performance (older phones): lower 3D resolution, lighter scenery

static func apply(vp: Viewport) -> void:
	if not low:
		vp.scaling_3d_scale = 0.75 if perf else 1.0
		return
	if Engine.has_singleton("JavaScriptBridge") or OS.has_feature("web"):
		var v = JavaScriptBridge.eval("Math.min(window.devicePixelRatio || 1, 3)", true)
		if v != null: dpr = maxf(1.0, float(v))
	# full native sharpness (3D at the screen's own pixel density, up to 3x); Performance keeps ~2.4 px/pt
	res_hi = clampf((2.4 if perf else 3.0) / dpr, 0.6, 1.0); res_lo = res_hi
	# 2x MSAA: clean edges on the cars, walls and lines (cheap on phone GPUs, which resolve it on-chip)
	vp.msaa_3d = Viewport.MSAA_DISABLED if perf or flag("nomsaa") else Viewport.MSAA_2X
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = res_hi
	RenderingServer.directional_shadow_atlas_set_size(2048, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_SOFT_LOW)
	RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD)

# ---- lightweight profiler: prints a breakdown to the console every few seconds (browser build, or --perf) ----
static var prof := OS.has_feature("web") or OS.get_cmdline_user_args().has("--perf")
static var _acc := {}; static var _frames := 0; static var _t0 := 0

static func t() -> int:
	return Time.get_ticks_usec()

static func add(key: String, since: int) -> void:
	if not prof: return
	_acc[key] = _acc.get(key, 0) + (Time.get_ticks_usec() - since)

static var ft := PackedFloat32Array(); static var _last_us := 0
static func frame() -> void:
	if not prof: return
	var us := Time.get_ticks_usec()
	if _last_us > 0 and ft.size() < 20000: ft.append((us - _last_us) / 1000.0)
	_last_us = us
	_frames += 1
	var now := Time.get_ticks_msec()
	if _t0 == 0: _t0 = now; return
	if now - _t0 < 3000: return
	var secs := (now - _t0) / 1000.0
	var parts := []
	for k in _acc: parts.append("%s=%.2f" % [k, _acc[k] / 1000.0 / _frames])
	print("PERFLIVE fps=%.1f %s draws=%d objs=%d scale=%.2f" % [_frames / secs, " ".join(parts),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME),
		Engine.get_main_loop().root.scaling_3d_scale])
	_acc.clear(); _frames = 0; _t0 = now

## frame-time distribution since ft was cleared: smoothness is about the slow frames, not the average
static func frame_report() -> String:
	if ft.size() < 10: return "FRAMES n=%d" % ft.size()
	var a := ft.duplicate(); a.sort()
	var n := a.size(); var tot := 0.0
	for v in a: tot += v
	var over := func(lim: float) -> int:
		var k := 0
		for v in a: if v > lim: k += 1
		return k
	return "FRAMES n=%d avg=%.2fms p50=%.2f p90=%.2f p99=%.2f max=%.1f >20ms=%d >33ms=%d >50ms=%d" % [n, tot / n, a[n / 2], a[n * 9 / 10], a[n * 99 / 100], a[n - 1], over.call(20.0), over.call(33.4), over.call(50.0)]

## the web build's id (stamped into the page by the deploy), so a screenshot says which build was running
static func build_id() -> String:
	if OS.has_feature("web"):
		var v = JavaScriptBridge.eval("window.__SLIP_BUILD || ''", true)
		if v is String and v != "" and not v.contains("BUILD"): return v
	return "dev"
