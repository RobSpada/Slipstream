shader_type spatial;
render_mode unshaded, depth_draw_never, cull_disabled, shadows_disabled;
// Raindrop splash rings on the ground: each quad respawns at a new random spot every cycle and expands as it fades.
uniform float now = 0.0;
uniform vec2 focus = vec2(0.0);
uniform vec2 box = vec2(70.0, 52.0);
uniform vec3 col : source_color = vec3(0.78, 0.82, 0.86);
uniform float amount = 0.38;
varying float vt;
varying vec2 vuv;

void vertex() {
	vec3 sd = VERTEX;
	float c = now * 1.7 + sd.z;
	float t = fract(c);
	float cyc = floor(c);
	vec2 jitter = vec2(fract(sin(cyc * 12.99 + sd.x * 78.2) * 437.5), fract(sin(cyc * 39.35 + sd.y * 11.1) * 246.3)) * 0.13;
	vec2 p = focus + (fract(sd.xy + jitter - focus / box) - 0.5) * box;
	float s = 0.1 + t * 0.55;
	vec3 wp = vec3(p.x + (UV.x - 0.5) * s, 0.045, p.y + (UV.y - 0.5) * s);
	POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(wp, 1.0);
	vt = t; vuv = UV;
}

void fragment() {
	float d = length(vuv - 0.5) * 2.0;
	float ring = smoothstep(0.16, 0.0, abs(d - 0.78)) + smoothstep(0.3, 0.0, d) * (1.0 - smoothstep(0.0, 0.2, vt)) * 0.8;
	float a = ring * (1.0 - vt) * amount;
	if (a < 0.004) discard;
	ALBEDO = col;
	ALPHA = a;
}
