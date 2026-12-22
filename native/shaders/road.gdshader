shader_type spatial;
// Tarmac: the strip's vertex colour (surface, racing line, paint) over real asphalt detail - aggregate grain,
// sealed cracks and stains - sampled in world space twice (two scales, one rotated) so it never visibly tiles,
// plus broad patches of older and newer surface. Paint lines get the grain too, like paint on real asphalt.
// (Race swaps in vertex_lighting on phones, like the other big flat surfaces.)
render_mode diffuse_burley, cull_disabled;
uniform sampler2D asph : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D blob : filter_linear_mipmap, repeat_enable;
uniform float scale = 0.105;       // texture repeats per metre
uniform float grain = 1.0;         // 0 = flat colour
uniform float patches = 0.16;      // broad light/dark resurfacing patches
uniform float rough = 0.78;
uniform float spec = 0.32;
varying vec2 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz; }
void fragment() {
	vec2 uv = wp * scale;
	vec3 t1 = texture(asph, uv).rgb;
	vec2 uv2 = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * uv * 0.41 + vec2(0.31, 0.77);
	vec3 t2 = texture(asph, uv2).rgb;
	vec3 d = (t1 * 0.62 + t2 * 0.38) * 2.0;
	float m = texture(blob, wp * 0.0045).r * 0.65 + texture(blob, wp * 0.017 + 0.5).r * 0.35;
	d = mix(vec3(1.0), d, grain) * (1.0 + patches * (m - 0.5) * 2.0);
	ALBEDO = COLOR.rgb * d;
	ROUGHNESS = rough + (t1.r - 0.5) * 0.2;
	SPECULAR = spec;
}
