shader_type spatial;
// loose surfaces (gravel traps, stage roads): vertex colour x a world-space texture, with its own relief (a
// normal map made from the texture) so each pebble catches the sun and throws a little shade, and broad
// lighter / darker drifts where the stones are raked, washed or piled so a trap isn't one flat sheet.
render_mode diffuse_lambert_wrap, specular_disabled, cull_disabled;
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
uniform sampler2D tex_n : hint_normal, filter_linear_mipmap, repeat_enable;
uniform sampler2D blob : filter_linear, repeat_enable;
uniform float bump = 1.0;
uniform float drift = 0.16;
global uniform vec4 pal;
void vertex() { TANGENT = vec3(1.0, 0.0, 0.0); BINORMAL = vec3(0.0, 0.0, 1.0); }
void fragment() {
	vec2 uv = UV;
	vec2 uv2 = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * uv * 0.61 + vec2(0.29, 0.53);
	vec3 t = texture(tex, uv).rgb * 0.65 + texture(tex, uv2).rgb * 0.35;
	float m = texture(blob, uv * 0.11).r; float m2 = texture(blob, uv * 0.37 + 0.4).r;
	vec3 c = COLOR.rgb * t * (1.0 + drift * (m - 0.5) * 2.0);
	c = mix(c, c * vec3(1.06, 1.0, 0.9), smoothstep(0.55, 0.8, m2) * 0.5);   // warmer, drier drifts
	float l = dot(c, vec3(0.3, 0.59, 0.11));
	ALBEDO = mix(vec3(l), c, pal.w) * pal.rgb;
	NORMAL_MAP = texture(tex_n, uv).rgb * 0.65 + texture(tex_n, uv2).rgb * 0.35;
	NORMAL_MAP_DEPTH = bump;
	ROUGHNESS = 0.95;
}
