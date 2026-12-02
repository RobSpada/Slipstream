shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque, shadows_disabled;
// Ink outline for scenery drawn as a second MultiMesh pass (inverted hull). mode 0 pushes along the normal (round
// shapes: tree crowns, cones, tyres); mode 1 pushes away from the centre (boxes: buildings, stands), which keeps
// box corners closed.
uniform vec4 ink : source_color = vec4(0.10, 0.08, 0.16, 1.0);
uniform float width = 0.08;
uniform int mode = 0;

uniform float px = 2.0;

void vertex() {
	vec3 dir3 = mode == 1 ? normalize(VERTEX) : normalize(NORMAL);
	// screen-space thickness: a steady ink line at any distance (width caps it for objects far away)
	vec4 clip = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	vec2 d = (PROJECTION_MATRIX * vec4(mat3(MODELVIEW_MATRIX) * dir3, 0.0)).xy;
	float l = length(d);
	if (l > 1e-5) clip.xy += d / l * px * 2.0 / VIEWPORT_SIZE * clip.w;
	POSITION = clip;
}

void fragment() {
	ALBEDO = ink.rgb;
}
