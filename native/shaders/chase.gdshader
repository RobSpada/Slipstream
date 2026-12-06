shader_type spatial;
// the turntable's rim: bulbs of light chasing round
render_mode unshaded;
void fragment() {
	float a = atan(NODE_POSITION_WORLD.z - (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).z, NODE_POSITION_WORLD.x - (INV_VIEW_MATRIX * vec4(VERTEX, 1.0)).x);
	float k = smoothstep(0.55, 0.9, sin(a * 24.0 - TIME * 4.0) * 0.5 + 0.5);
	ALBEDO = mix(vec3(0.35, 0.02, 0.4), vec3(1.6, 0.4, 1.9), k);
}
