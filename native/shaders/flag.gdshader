shader_type spatial;
// marshal flags: a wave runs down the cloth; custom.r = how hard it's being waved (1 = yellow flag, frantic)
render_mode diffuse_lambert_wrap, specular_disabled, cull_disabled;
varying vec3 col;

void vertex() {
	float k = INSTANCE_CUSTOM.r; float ph = INSTANCE_CUSTOM.g; float u = UV.x;
	float sp = mix(5.0, 15.0, step(0.5, k));
	VERTEX.z += sin(TIME * sp + ph - u * 5.0) * 0.16 * u * (0.5 + k);
	VERTEX.y += sin(TIME * sp * 0.5 + ph) * 0.12 * u * k;
	col = COLOR.rgb;
}

void fragment() {
	ALBEDO = col;
}
