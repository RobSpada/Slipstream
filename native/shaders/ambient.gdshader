shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Ambient particles wrapped around the camera focus, all moved on the GPU (like the rain): snowflakes in the
// Alps, drifting sand in the desert, falling leaves in the forest, fireflies on warm nights. Each one is a quad
// whose vertex carries its seed (VERTEX.xyz + COLOR.r) and corner (UV).
uniform vec2 focus = vec2(0.0);
uniform vec3 box = vec3(90.0, 30.0, 70.0);
uniform vec3 vel = vec3(1.0, -1.5, 0.4);     // m/s
uniform float wobble = 1.0;                  // side-to-side drift (m)
uniform float size = 0.12;                   // m
uniform float stretch = 1.0;                 // > 1: streaks along the motion (sand)
uniform float y0 = 0.0;                      // lowest height
uniform vec3 col : source_color = vec3(1.0);
uniform vec3 col2 : source_color = vec3(1.0);
uniform float amount = 0.8;
uniform bool blink = false;                  // fireflies
uniform bool spin = false;                   // leaves turn as they fall
varying float va;
varying vec3 vc;

void vertex() {
	vec4 sd = vec4(VERTEX, COLOR.r);
	float t = TIME * (0.75 + sd.w * 0.5);
	vec3 p0 = sd.xyz * box + vel * t;
	vec3 p = vec3(fract((p0.x - focus.x) / box.x) - 0.5, fract(p0.y / box.y), fract((p0.z - focus.y) / box.z) - 0.5) * box;
	p.x += focus.x + sin(t * 1.3 + sd.w * 40.0) * wobble;
	p.z += focus.y + cos(t * 1.1 + sd.x * 40.0) * wobble * 0.6;
	p.y += y0;
	vec3 cam = CAMERA_POSITION_WORLD;
	vec3 fwd = normalize(cam - p);
	vec3 rgt = normalize(cross(vec3(0.0, 1.0, 0.0), fwd));
	vec3 up = cross(fwd, rgt);
	vec2 c = UV - 0.5;
	if (spin) {
		float a = t * (2.0 + sd.w * 3.0) + sd.z * 10.0;
		c = mat2(vec2(cos(a), sin(a)), vec2(-sin(a), cos(a))) * c * vec2(1.0, 0.45 + 0.55 * abs(sin(a * 0.7)));
	}
	vec3 wp;
	if (stretch > 1.0) {
		vec3 d = normalize(vel);
		vec3 sd2 = normalize(cross(d, fwd));
		wp = p + d * c.x * size * stretch + sd2 * c.y * size;
	} else {
		wp = p + (rgt * c.x + up * c.y) * size * (0.7 + sd.w * 0.6);
	}
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(wp, 1.0);
	float ed = length((p.xz - focus) / (box.xz * 0.5));
	va = amount * (1.0 - smoothstep(0.7, 1.0, ed)) * smoothstep(0.0, 0.08, p.y / box.y - y0 / box.y + 0.08);
	if (blink) va *= smoothstep(0.55, 1.0, sin(TIME * (1.5 + sd.w * 2.0) + sd.x * 30.0));
	vc = mix(col, col2, fract(sd.w * 7.13));
}

void fragment() {
	float r = length(UV - 0.5) * 2.0;
	ALBEDO = vc;
	ALPHA = va * (1.0 - smoothstep(0.55, 1.0, r));
}
