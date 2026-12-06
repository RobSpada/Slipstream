shader_type spatial;
// the ground: vertex colour = broad colour drift (rgb) + the circuit's patch noise (a). The patch edge is cut per
// pixel from the smoothly interpolated noise, so snow, sand and red earth get crisp cartoon outlines instead of a
// blur, for one smoothstep. (Race swaps in vertex_lighting on phones, like the other big flat surfaces.)
render_mode diffuse_toon, specular_disabled;

uniform sampler2D tex : source_color, filter_linear, repeat_enable;
uniform sampler2D patch_tex : source_color, filter_linear, repeat_enable;
uniform sampler2D blob : filter_linear, repeat_enable;
uniform vec4 patch_col : source_color = vec4(1.0);
uniform float patch_t = 2.0;
uniform float patch_k = 0.0;
uniform float rim = 0.12;

void fragment() {
	// the outline noise and the patch texture are only fetched where they can matter (both branches are
	// coherent over big areas, so most of the screen skips them)
	float a = COLOR.a;
	if (abs(a - patch_t) < 0.09) a += (texture(blob, UV * 0.55).r - 0.5) * 0.16;
	float k = smoothstep(patch_t, patch_t + 0.018, a) * patch_k;
	// a slightly darker band just outside each patch reads as its edge (wet sand, trodden snow, a grass lip)
	float edge = smoothstep(patch_t - 0.03, patch_t, a) * (1.0 - k);
	vec3 base = COLOR.rgb * (1.0 - edge * rim * patch_k) * texture(tex, UV).rgb;
	if (k > 0.0) base = mix(base, patch_col.rgb * texture(patch_tex, UV * 1.7).rgb, k);
	ALBEDO = base;
	ROUGHNESS = 0.95;
}
