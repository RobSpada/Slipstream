shader_type spatial;
render_mode cull_disabled;
// Race numbers and screen banner: follow the body's dents, fade slightly with damage.
#include "res://shaders/dent.gdshaderinc"

uniform sampler2D tex : source_color, filter_linear_mipmap;
uniform sampler2D tex2 : source_color, filter_linear_mipmap;   // the banner, merged into the same mesh (UV.x >= 1.5)
uniform float dim = 1.0;

void vertex() {
	float sc = 0.0;
	VERTEX += dent_apply(VERTEX + part_off, sc);
}

void fragment() {
	vec4 t = UV.x >= 1.5 ? texture(tex2, UV - vec2(2.0, 0.0)) : texture(tex, UV);
	if (t.a < 0.4) discard;
	ALBEDO = t.rgb * dim;
	ROUGHNESS = 0.45;
}
