shader_type spatial;
// a bird: the wing tips flap (each bird on its own beat)
render_mode diffuse_lambert_wrap, specular_disabled, cull_disabled;

void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	float ph = fract(sin(dot(o.xz, vec2(12.9898, 78.233))) * 43758.5453) * 6.28;
	VERTEX.y += sin(TIME * 9.0 + ph) * 0.55 * abs(VERTEX.z);
}

void fragment() {
	ALBEDO = COLOR.rgb;
}
