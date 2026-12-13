shader_type spatial;
render_mode cull_disabled;
// All four lamp lenses of a car in one draw: UV.x holds the lamp index (0..3); brightness and tint per lamp.
uniform vec4 energy = vec4(0.0);
uniform vec3 tint0 : source_color = vec3(1.0);
uniform vec3 tint1 : source_color = vec3(1.0);
uniform vec3 tint2 : source_color = vec3(1.0);
uniform vec3 tint3 : source_color = vec3(1.0);

uniform vec4 gone = vec4(0.0);   // a lamp now drawn on its own (broken off): collapsed out of this draw

void vertex() {
	int i = int(UV.x + 0.5);
	float g = i == 0 ? gone.x : (i == 1 ? gone.y : (i == 2 ? gone.z : gone.w));
	if (g > 0.5) VERTEX = vec3(0.0);
}

void fragment() {
	int i = int(UV.x + 0.5);
	vec3 t = i == 0 ? tint0 : (i == 1 ? tint1 : (i == 2 ? tint2 : tint3));
	float e = i == 0 ? energy.x : (i == 1 ? energy.y : (i == 2 ? energy.z : energy.w));
	ALBEDO = COLOR.rgb * t * 0.7;   // unlit lenses read as pale glass, not dark holes
	ROUGHNESS = 0.1;
	METALLIC = 0.0;
	EMISSION = COLOR.rgb * t * e;
}
