shader_type spatial;
// the grass between the track and the barriers: vertex colour x texture, with the same mown stripes as the ground
render_mode diffuse_lambert_wrap, specular_disabled, cull_disabled;
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
uniform float mow = 0.0;
uniform sampler2D blob : filter_linear, repeat_enable;
uniform float tex_mul = 1.0;
uniform sampler2D tex_n : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float bump = 0.0;   // real grass (mean 0.5): x2, sampled twice at two scales so it never tiles
varying vec2 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz / 24.0; TANGENT = vec3(1.0, 0.0, 0.0); BINORMAL = vec3(0.0, 0.0, 1.0); }

// the art direction's palette for the landscape (one per track and time of day, set by the race): colours pulled
// into one family - greens toward sage and olive, nothing acid - so ground, verge and gravel sit together
global uniform vec4 pal;
vec3 palette(vec3 c) {
	float l = dot(c, vec3(0.3, 0.59, 0.11));
	return mix(vec3(l), c, pal.w) * pal.rgb;
}

void fragment() {
	vec3 tx = texture(tex, UV).rgb;
	if (tex_mul > 1.0) tx = (texture(tex, wp).rgb * 0.6 + texture(tex, mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * wp * 0.37 + 0.21).rgb * 0.4) * tex_mul;
	vec3 base = COLOR.rgb * tx;
	float mv = texture(blob, wp * 0.42 + vec2(0.13, 0.71)).r;
	float dry = smoothstep(0.62, 0.8, texture(blob, wp * 1.3 + vec2(0.57, 0.29)).r);
	base *= 0.9 + 0.2 * mv;
	base = mix(base, base * vec3(1.1, 1.03, 0.78), dry * 0.3);
	if (mow > 0.0) {
		float st = dot(wp, vec2(0.8, 0.6)) * 1.7;
		float band = smoothstep(0.25, 0.75, abs(fract(st) - 0.5) * 2.0);
		base *= 1.0 + mow * (band * 2.0 - 1.0);
	}
	if (bump > 0.0) {
		NORMAL_MAP = texture(tex_n, wp).rgb * 0.6 + texture(tex_n, wp * 3.3 + vec2(0.31, 0.77)).rgb * 0.4;
		NORMAL_MAP_DEPTH = bump;
	}
	ALBEDO = palette(base);
	ROUGHNESS = 0.95;
}
