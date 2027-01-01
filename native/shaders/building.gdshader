shader_type spatial;
// trackside buildings: the instance colour is the render, and the walls get storeys of windows - glass that
// holds a cool reflection of the sky, a lit pane here and there at night, a plinth at the foot and a band of
// shade under the roof line - so the blocks read as buildings with scale instead of plain toy boxes.
render_mode diffuse_lambert_wrap;
uniform float night = 0.0;
global uniform vec3 glass_top;
global uniform vec3 glass_hor;
varying vec3 wpos; varying vec3 wn; varying float top_y; varying vec3 lp;
void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	wn = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
	top_y = (MODEL_MATRIX * vec4(0.0, 0.5, 0.0, 1.0)).y;
	// position along the building's own walls, in metres (the blocks are turned every which way)
	lp = VERTEX * vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	lp.y = abs(NORMAL.x) > abs(NORMAL.z) ? 1.0 : 0.0;
}
float h21(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
void fragment() {
	vec3 c = COLOR.rgb;
	float emit = 0.0; float rough = 0.9; float spec = 0.2; vec3 gl = vec3(0.0);
	if (abs(wn.y) < 0.5) {
		// along the wall: the world axis it runs along
		float u = lp.y > 0.5 ? lp.z : lp.x;
		float fy = (wpos.y - 1.2) / 3.2; float fu = u / 2.6;
		vec2 cell = vec2(floor(fu), floor(fy));
		vec2 f = fract(vec2(fu, fy));
		float win = step(0.18, f.x) * step(f.x, 0.82) * step(0.22, f.y) * step(f.y, 0.78);
		win *= step(0.0, fy) * step(wpos.y, top_y - 1.1);
		if (win > 0.0) {
			float r = h21(cell + floor(wpos.xz * 0.02) * 7.0);
			gl = mix(glass_hor, glass_top, 0.4 + 0.5 * f.y) * 0.55 + vec3(0.03, 0.05, 0.08);
			c = mix(c * 0.25, gl, 0.85);
			rough = 0.12; spec = 0.6;
			if (night > 0.0 && r > 0.55) { emit = night * (0.7 + 0.6 * r); c = vec3(1.0, 0.82, 0.5) * 0.4; }
		}
		// a darker plinth at street level and a shadow band under the eaves
		c *= 1.0 - 0.22 * (1.0 - smoothstep(0.0, 0.9, wpos.y));
		c *= 1.0 - 0.25 * smoothstep(top_y - 0.9, top_y - 0.1, wpos.y);
	}
	ALBEDO = c; ROUGHNESS = rough; SPECULAR = spec;
	EMISSION = emit * vec3(1.0, 0.8, 0.45);
}
