class_name Q
## Graphics quality profile. The browser build (WebGL, single-threaded) gets a lighter profile; the native app keeps
## full quality.
static var low := OS.has_feature("web") or OS.get_cmdline_user_args().has("--low")   # (--low: test the phone profile)
static var res_lo := 0.9 if low else 0.6
static var res_hi := 0.9 if low else 1.0

## the browser canvas runs at the screen's full pixel density (up to 3x) so text and HUD are crisp; the 3D scene
## renders at ~2.7 pixels per point when the phone keeps up, and steps down (to ~2) if it doesn't
static var dpr := 1.0
static var perf := false      # Settings > Graphics > Performance (older phones): lower 3D resolution, lighter scenery

static func apply(vp: Viewport) -> void:
	if not low:
		vp.scaling_3d_scale = 0.75 if perf else 1.0
		return
	if Engine.has_singleton("JavaScriptBridge") or OS.has_feature("web"):
		var v = JavaScriptBridge.eval("Math.min(window.devicePixelRatio || 1, 3)", true)
		if v != null: dpr = maxf(1.0, float(v))
	# sharpness is not negotiable: 3D at ~2.7 px/pt, never below ~2.4
	res_hi = clampf((2.1 if perf else 2.7) / dpr, 0.6, 1.0); res_lo = clampf((1.8 if perf else 2.4) / dpr, 0.55, 1.0)
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = res_hi
	RenderingServer.directional_shadow_atlas_set_size(1024, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD)
	RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD)

# ---- lightweight profiler: prints a breakdown to the console every few seconds (browser build, or --perf) ----
static var prof := OS.has_feature("web") or OS.get_cmdline_user_args().has("--perf")
static var _acc := {}; static var _frames := 0; static var _t0 := 0

static func t() -> int:
	return Time.get_ticks_usec()

static func add(key: String, since: int) -> void:
	if not prof: return
	_acc[key] = _acc.get(key, 0) + (Time.get_ticks_usec() - since)

static func frame() -> void:
	if not prof: return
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
