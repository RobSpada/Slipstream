shader_type sky;
// Gradient sky with a soft sun and (at night) stars; also the source of ambient light and reflections.
uniform vec3 top : source_color = vec3(0.25, 0.56, 0.85);
uniform vec3 hor : source_color = vec3(0.85, 0.92, 0.96);
uniform vec3 gnd : source_color = vec3(0.3, 0.33, 0.28);
uniform vec3 sun_col : source_color = vec3(1.0, 0.94, 0.85);
uniform float sun_e = 1.0;
uniform float stars = 0.0;
uniform float flash = 0.0;
uniform vec3 spots[8];
uniform int spot_n = 0;
uniform float spot_e = 0.0;

float hash(vec3 p) { return fract(sin(dot(p, vec3(12.9898, 78.233, 37.719))) * 43758.5453); }

void sky() {
	float y = EYEDIR.y;
	vec3 c = y > 0.0 ? mix(hor, top, pow(clamp(y * 1.6, 0.0, 1.0), 0.7)) : mix(hor * 0.7, gnd, pow(min(1.0, -y * 3.0), 0.5));
	if (LIGHT0_ENABLED) {
		float d = max(dot(EYEDIR, LIGHT0_DIRECTION), 0.0);
		c += sun_col * (pow(d, 900.0) * 6.0 + pow(d, 12.0) * 0.18) * sun_e;
	}
	for (int k = 0; k < 8; k++) {
		if (k >= spot_n) break;
		c += vec3(1.0, 0.92, 0.78) * pow(max(dot(EYEDIR, spots[k]), 0.0), 600.0) * spot_e;
	}
	if (stars > 0.0 && y > 0.05) {
		vec3 p = floor(EYEDIR * 380.0);
		float h = hash(p);
		c += vec3(step(0.9975, h) * stars * (0.6 + 0.4 * hash(p + 1.0)));
	}
	c += vec3(0.8, 0.85, 1.0) * flash * 1.4;
	COLOR = c;
}
