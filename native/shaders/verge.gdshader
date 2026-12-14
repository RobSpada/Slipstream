shader_type spatial;
// the grass between the track and the barriers: vertex colour x texture, with the same mown stripes as the ground
render_mode diffuse_lambert_wrap, specular_disabled, cull_disabled;
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
uniform float mow = 0.0;
varying vec2 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz / 24.0; }
void fragment() {
	vec3 base = COLOR.rgb * texture(tex, wp).rgb;
	if (mow > 0.0) {
		float st = dot(wp, vec2(0.8, 0.6)) * 1.7;
		float w = fwidth(st) * 1.2;
		float band = smoothstep(0.5 - w, 0.5 + w, abs(fract(st) - 0.5) * 2.0);
		base *= 1.0 + mow * (band * 2.0 - 1.0);
	}
	ALBEDO = base;
	ROUGHNESS = 0.95;
}
