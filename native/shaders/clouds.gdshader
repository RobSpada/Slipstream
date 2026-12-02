shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Cloud shadows: a sheet high above the track that darkens everything under the passing clouds (cars included)
uniform sampler2D clouds : filter_linear_mipmap, repeat_enable;
uniform float strength = 0.22;
uniform float inv_exp = 1.0;    // the renderer applies scene exposure to this sheet too: undo it so clear sky = x1
uniform float scale = 220.0;
uniform vec2 wind = vec2(3.2, 1.4);
varying vec2 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz; }
void fragment() {
	vec2 p = (wp + wind * TIME) / scale;
	float n = texture(clouds, p).r * 0.7 + texture(clouds, p * 2.3 + 0.37).r * 0.3;
	float sh = smoothstep(0.5, 0.66, n);
	// a cool, see-through shade: only darkens where there is a cloud, never touches the rest of the frame
	ALBEDO = vec3(0.06, 0.07, 0.14);
	ALPHA = strength * sh;
}
