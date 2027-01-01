shader_type spatial;
// the ground: vertex colour = broad colour drift (rgb) + the circuit's patch noise (a). The patch edge is cut per
// pixel from the smoothly interpolated noise, so snow, sand and red earth get crisp cartoon outlines instead of a
// blur, for one smoothstep. (Race swaps in vertex_lighting on phones, like the other big flat surfaces.)
render_mode diffuse_lambert_wrap, specular_disabled;

uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D patch_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D blob : filter_linear, repeat_enable;
// relief of the grass (a normal map from the grass texture): the sun picks out the clumps and the mown rows
uniform sampler2D tex_n : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float bump = 0.0;
uniform vec4 patch_col : source_color = vec4(1.0);
uniform float patch_t = 2.0;
uniform float patch_k = 0.0;
uniform float rim = 0.12;
// mown grass: broad light/dark stripes (0 = none)
uniform float mow = 0.0;
uniform float tex_mul = 1.0;
uniform float realism_sat = 0.8;   // natural colour: a little less saturated than the painted palette
uniform float realism_k = 0.9;
uniform float patch_mul = 1.0;   // real grass (mean 0.5): x2, sampled twice at two scales so it never tiles
// water (UV2.x = how watery, cut at water_t): a sandy shore, a foam line, shallows, deep water and drifting glints
uniform float water_t = 2.0;
uniform vec4 w_deep : source_color = vec4(0.18, 0.52, 0.78, 1.0);
uniform vec4 w_shallow : source_color = vec4(0.37, 0.82, 0.85, 1.0);
uniform vec4 w_beach : source_color = vec4(0.92, 0.85, 0.65, 1.0);
uniform vec4 w_glint : source_color = vec4(1.0);


// the art direction's palette for the landscape (one per track and time of day, set by the race): colours pulled
// into one family - greens toward sage and olive, nothing acid - so ground, verge and gravel sit together
global uniform vec4 pal;
vec3 palette(vec3 c) {
	float l = dot(c, vec3(0.3, 0.59, 0.11));
	return mix(vec3(l), c, pal.w) * pal.rgb;
}

void vertex() { TANGENT = vec3(1.0, 0.0, 0.0); BINORMAL = vec3(0.0, 0.0, 1.0); }

void fragment() {
	// the outline noise and the patch texture are only fetched where they can matter (both branches are
	// coherent over big areas, so most of the screen skips them)
	float a = COLOR.a;
	if (abs(a - patch_t) < 0.09) a += (texture(blob, UV * 0.55).r - 0.5) * 0.16;
	float k = smoothstep(patch_t, patch_t + 0.018, a) * patch_k;
	// a slightly darker band just outside each patch reads as its edge (wet sand, trodden snow, a grass lip)
	float edge = smoothstep(patch_t - 0.03, patch_t, a) * (1.0 - k);
	vec3 tx = texture(tex, UV).rgb;
	if (tex_mul > 1.0) tx = (tx * 0.6 + texture(tex, mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * UV * 0.37 + 0.21).rgb * 0.4) * tex_mul;
	vec3 base = COLOR.rgb * (1.0 - edge * rim * patch_k) * tx;
	// nature isn't one flat colour: broad lighter and darker drifts, and here and there a drier, yellower patch
	float mv = texture(blob, UV * 0.42 + vec2(0.13, 0.71)).r;
	float dry = smoothstep(0.62, 0.8, texture(blob, UV * 1.3 + vec2(0.57, 0.29)).r);
	base *= 0.9 + 0.2 * mv;
	// up close: clumps and grain (two finer scales of the same textures), and colour pulled toward a natural,
	// slightly olive tone instead of a painted green
	float fine = texture(tex, UV * 3.3 + vec2(0.31, 0.77)).g;
	float clump = texture(blob, UV * 4.1 + vec2(0.7, 0.2)).r;
	base *= 0.93 + 0.12 * fine * (0.7 + 0.6 * clump);
	base = mix(base, base * vec3(1.1, 1.03, 0.78), dry * 0.3);
	if (mow > 0.0) {
		// mown stripes: the light catches the grass laid one way, then the other - soft-edged, not painted on
		float st = dot(UV, vec2(0.8, 0.6)) * 1.7;
		float band = smoothstep(0.25, 0.75, abs(fract(st) - 0.5) * 2.0);
		base *= 1.0 + mow * (band * 2.0 - 1.0);
	}
	if (k > 0.0) base = mix(base, patch_col.rgb * texture(patch_tex, UV * 1.7).rgb * patch_mul, k);
	float wv = UV2.x;
	if (wv > water_t - 0.07) {
		wv += (texture(blob, UV * 0.4).r - 0.5) * 0.06;
		float sand = smoothstep(water_t - 0.055, water_t - 0.045, wv);
		base = mix(base, w_beach.rgb * texture(tex, UV * 0.7).rgb, sand);
		float kw = smoothstep(water_t, water_t + 0.006, wv);
		if (kw > 0.0) {
			float dpt = smoothstep(water_t, water_t + 0.12, wv);
			vec3 wc = mix(w_shallow.rgb, w_deep.rgb, dpt);
			float g1 = texture(blob, UV * 0.9 + vec2(TIME * 0.018, TIME * 0.007)).r;
			float g2 = texture(blob, UV * 1.4 - vec2(TIME * 0.011, -TIME * 0.015)).r;
			float glint = smoothstep(0.035, 0.0, abs(g1 + g2 - 1.0)) * (0.35 + 0.65 * dpt);
			float foam = smoothstep(0.016, 0.0, abs(wv - water_t - 0.012 - sin(TIME * 1.3 + UV.x * 3.0) * 0.004));
			wc = mix(wc, w_glint.rgb, max(glint * 0.55, foam * 0.85));
			base = mix(base, wc, kw);
		}
	}
	if (bump > 0.0) {
		NORMAL_MAP = texture(tex_n, UV).rgb * 0.6 + texture(tex_n, UV * 3.3 + vec2(0.31, 0.77)).rgb * 0.4;
		NORMAL_MAP_DEPTH = bump * (1.0 - k) * (1.0 - smoothstep(water_t - 0.06, water_t, wv));
	}
	ALBEDO = palette(base);
	ROUGHNESS = 0.95;
}
