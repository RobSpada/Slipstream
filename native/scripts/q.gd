class_name Q
## Graphics quality profile. The browser build (WebGL, single-threaded) gets a lighter profile; the native app keeps
## full quality.
static var low := OS.has_feature("web")
static var res_lo := 0.5 if low else 0.6
static var res_hi := 0.8 if low else 1.0

static func apply(vp: Viewport) -> void:
	if not low: return
	vp.msaa_3d = Viewport.MSAA_DISABLED
	vp.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	vp.scaling_3d_mode = Viewport.SCALING_3D_MODE_BILINEAR
	vp.scaling_3d_scale = 0.7
	RenderingServer.directional_shadow_atlas_set_size(1024, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD)
	RenderingServer.positional_soft_shadow_filter_set_quality(RenderingServer.SHADOW_QUALITY_HARD)
