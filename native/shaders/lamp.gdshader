shader_type spatial;
render_mode cull_disabled;
// Head/tail lamp lenses: glassy when off, HDR emissive when lit (drives the bloom).
uniform vec3 tint : source_color = vec3(1.0);
uniform float energy = 0.0;

void fragment() {
	ALBEDO = COLOR.rgb * tint * 0.7;   // unlit lenses read as pale glass
	ROUGHNESS = 0.1;
	METALLIC = 0.0;
	EMISSION = COLOR.rgb * tint * energy;
}
