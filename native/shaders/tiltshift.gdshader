shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, blend_mix;
// Miniature (tilt-shift) look for the clay diorama: things nearer or further than the car you're following go
// soft, as if a macro lens were looking at a model on a table. One full-screen pass, reading the depth and a
// mipmapped copy of the frame.
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform sampler2D scr : hint_screen_texture, filter_linear_mipmap, repeat_disable;
uniform float focus = 50.0;     // metres to the sharp plane (the followed car)
uniform float range = 0.1;     // depth band kept sharp, as a fraction of focus
uniform float strength = 3.6;   // blur at the far top of the screen, in mip levels
varying vec4 v_rz; varying vec4 v_rw;
void vertex() { POSITION = vec4(VERTEX.xy, 0.5, 1.0); }
void fragment() {
	vec2 uv = SCREEN_UV;
	float d = texture(depth_tex, uv).r;
	mat4 ip = INV_PROJECTION_MATRIX;
	vec4 RZ = vec4(ip[0][2], ip[1][2], ip[2][2], ip[3][2]); vec4 RW = vec4(ip[0][3], ip[1][3], ip[2][3], ip[3][3]);
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec4 n = vec4(vec3(uv, d) * 2.0 - 1.0, 1.0);
#else
	vec4 n = vec4(uv * 2.0 - 1.0, d, 1.0);
#endif
	float z = -dot(RZ, n) / dot(RW, n);
	float k = clamp((abs(z - focus) / focus - range) / (1.0 - range), 0.0, 1.0);
	k = k * k * (3.0 - 2.0 * k);
	if (z < focus) k *= 0.55;   // the near edge blurs less than the far one
	float lod = k * strength;
	vec2 px = 1.0 / VIEWPORT_SIZE * exp2(lod) * 0.6;
	vec3 c = textureLod(scr, uv, lod).rgb * 0.4
		+ (textureLod(scr, uv + vec2(px.x, px.y), lod).rgb + textureLod(scr, uv + vec2(-px.x, px.y), lod).rgb
		+ textureLod(scr, uv + vec2(px.x, -px.y), lod).rgb + textureLod(scr, uv + vec2(-px.x, -px.y), lod).rgb) * 0.15;
	ALBEDO = c;
	ALPHA = clamp(k * 1.4, 0.0, 1.0);
}
