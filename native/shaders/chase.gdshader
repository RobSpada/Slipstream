shader_type spatial;
// the turntable's rim: bulbs of light chasing round
render_mode unshaded;
varying vec3 lp;
void vertex() { lp = VERTEX; }
void fragment() {
	float a = atan(lp.z, lp.x);
	float k = smoothstep(0.55, 0.9, sin(a * 24.0 - TIME * 4.0) * 0.5 + 0.5);
	ALBEDO = mix(vec3(0.3, 0.02, 0.36), vec3(1.6, 0.4, 1.9), k);
}
