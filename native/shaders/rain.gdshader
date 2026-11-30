shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// GPU rain: thousands of wind-slanted streaks wrapped around the camera focus. Each drop is a quad whose vertex
// carries its seed (VERTEX.xyz + COLOR.r) and corner (UV: x = side, y = 0 head / 1 tail).
uniform float now = 0.0;
uniform vec2 focus = vec2(0.0);
uniform vec3 box = vec3(96.0, 42.0, 76.0);
uniform vec2 wind = vec2(3.5, 1.2);
uniform vec3 col : source_color = vec3(0.87, 0.9, 0.93);
uniform float amount = 0.42;
uniform float width = 0.025;
varying float va;

void vertex() {
	vec4 sd = vec4(VERTEX, COLOR.r);
	float sp = 24.0 + sd.w * 12.0;
	float y = mod(sd.z * box.y - now * sp, box.y);
	vec2 p = focus + (fract(sd.xy - focus / box.xz) - 0.5) * box.xz;
	float ed = length((p - focus) / (box.xz * 0.5));
	p += wind * (y / sp);
	vec3 head = vec3(p.x, y, p.y);
	vec3 dir = vec3(-wind.x, sp, -wind.y) * 0.03;
	vec3 wp = head + dir * UV.y;
	vec3 side = normalize(cross(normalize(dir), normalize(CAMERA_POSITION_WORLD - head)));
	wp += side * (UV.x - 0.5) * width;
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(wp, 1.0);
	va = (1.0 - UV.y * 0.85) * amount * (0.45 + 0.55 * sd.w) * smoothstep(0.0, 1.5, y) * (1.0 - smoothstep(0.75, 1.0, ed));
}

void fragment() {
	ALBEDO = col;
	ALPHA = va * (1.0 - abs(UV.x - 0.5) * 1.6);
}
