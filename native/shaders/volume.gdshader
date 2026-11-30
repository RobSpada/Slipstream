shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, fog_disabled;
// Soft light shaft: bright at the source, fading with distance and towards the silhouette.
uniform vec3 col : source_color = vec3(1.0, 0.94, 0.85);
uniform float k = 0.1;
varying float vh;

void vertex() {
	vh = UV.y;
}

void fragment() {
	float e = pow(abs(dot(normalize(NORMAL), normalize(VIEW))), 1.6);
	float a = k * e * pow(1.0 - vh, 1.4);
	ALBEDO = col * a;
	ALPHA = 1.0;
}
