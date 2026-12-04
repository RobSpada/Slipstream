class_name Safe
extends RefCounted
## The part of the screen clear of the notch / Dynamic Island and the home indicator, in canvas coordinates.
## (Everywhere but a native iPhone build this is simply the whole screen.)

static func rect(ci: CanvasItem) -> Rect2:
	var vr := ci.get_viewport_rect().size
	var full := Rect2(Vector2.ZERO, vr)
	if not OS.has_feature("ios") and not OS.get_cmdline_user_args().has("--fakenotch"): return full
	var ws := Vector2(DisplayServer.window_get_size())
	var sa := Rect2(DisplayServer.get_display_safe_area())
	if OS.get_cmdline_user_args().has("--fakenotch"):
		# test: an iPhone 15-like landscape inset (59 pt each side, 21 pt bottom) on a 852x393 pt screen
		var k0 := ws / Vector2(852, 393)
		sa = Rect2(Vector2(59, 0) * k0, Vector2(852 - 118, 393 - 21) * k0)
	if ws.x <= 0 or sa.size.x <= 0: return full
	var k := vr / ws
	var r := Rect2(sa.position * k, sa.size * k).intersection(full)
	return r if r.size.x > vr.x * 0.6 else full
