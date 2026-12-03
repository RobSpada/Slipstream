shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Slipstream wake: a band of air from the car ahead (uv.x = 1) back to the towed car (uv.x = 0), with chevrons
// streaming toward the follower
uniform float strength = 1.0;
uniform float len = 20.0;
uniform vec3 col : source_color = vec3(0.25, 0.62, 1.0);
void fragment() {
	float x = UV.x * len;                          // metres from the follower's nose
	float y = abs(UV.y - 0.5) * 2.0;               // 0 centre .. 1 edge
	float edge = 1.0 - smoothstep(0.55, 1.0, y);
	float ends = smoothstep(0.0, 2.0, x) * smoothstep(0.0, 3.0, len - x);
	// chevrons pointing at the follower, flowing toward it
	float ch = fract((x - y * 1.4) / 2.6 + TIME * 3.2);
	float chev = smoothstep(0.0, 0.12, ch) * (1.0 - smoothstep(0.28, 0.45, ch));
	float body = 0.3 + 0.7 * chev;
	ALBEDO = mix(col, vec3(0.85, 0.95, 1.0), chev * 0.5);
	ALPHA = strength * edge * ends * body * 0.9;
}
