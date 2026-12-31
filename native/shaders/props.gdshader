shader_type spatial;
// trackside props: every kind lives in one mesh; this instance's kind (custom data .r * 16) keeps its own
// vertices and folds every other kind's to a point, so they draw nothing. Foliage sways a little in the wind.
render_mode diffuse_lambert_wrap, specular_disabled;

void vertex() {
	float want = floor(INSTANCE_CUSTOM.r * 16.0 + 0.5);
	if (abs(UV2.x - want) > 0.5) {
		VERTEX = vec3(0.0);
	} else if (UV2.y > 0.0) {
		vec2 o = MODEL_MATRIX[3].xz;
		float t = TIME * 1.3 + o.x * 0.07 + o.y * 0.05;
		VERTEX.xz += vec2(sin(t), cos(t * 0.8) * 0.6) * UV2.y;
	}
}


// the landscape palette (see ground.gdshader): props share it, so rocks, bushes and hay sit in the same family
global uniform vec4 pal;

void fragment() {
	float pl = dot(COLOR.rgb, vec3(0.3, 0.59, 0.11));
	ALBEDO = mix(vec3(pl), COLOR.rgb, pal.w) * pal.rgb;
	ROUGHNESS = 1.0;
}
