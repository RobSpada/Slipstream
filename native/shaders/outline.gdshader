shader_type spatial;
render_mode unshaded, cull_front, depth_draw_opaque, shadows_disabled;
// Cartoon ink outline (inverted hull). The mesh carries welded smooth normals so the shell has no cracks, and it
// follows the same GPU dents as the body so the outline crumples with it.
#include "res://shaders/dent.gdshaderinc"

uniform vec4 ink : source_color = vec4(0.10, 0.07, 0.16, 1.0);
uniform float px = 2.6;          // line thickness in screen pixels (same racing or in the garage)
uniform float max_w = 0.09;      // never thicker than this in metres (far away cars)

void vertex() {
	vec3 base = VERTEX + part_off;
	float sc = 0.0;
	VERTEX += dent_apply(base, sc);
	vec4 clip = PROJECTION_MATRIX * (MODELVIEW_MATRIX * vec4(VERTEX, 1.0));
	vec3 nv = normalize(mat3(MODELVIEW_MATRIX) * NORMAL);
	vec2 dir = (PROJECTION_MATRIX * vec4(nv, 0.0)).xy;
	float l = length(dir);
	if (l > 1e-5) {
		vec2 off = dir / l * px * 2.0 / VIEWPORT_SIZE * clip.w;
		// cap in world terms so distant cars don't get bloated outlines
		float wpm = length(PROJECTION_MATRIX[0].xyz) / max(clip.w, 1e-3) * VIEWPORT_SIZE.x * 0.5;   // pixels per metre
		off *= min(1.0, max_w * wpm / px);
		clip.xy += off;
	}
	POSITION = clip;
}

void fragment() {
	ALBEDO = ink.rgb;
}
