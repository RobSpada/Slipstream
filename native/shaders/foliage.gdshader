shader_type spatial;
// tree crowns: the clump shapes carry the form; this gives them a surface of leaves - a texture of overlapping
// leaves laid on in the crown's own space (it stays put as the tree sways), with each leaf's relief catching the
// sun and the gaps between them falling into shade - so a crown reads as foliage, not a smooth green blob.
render_mode diffuse_lambert_wrap, specular_disabled;
uniform sampler2D leaves : filter_linear_mipmap, repeat_enable;
uniform sampler2D leaves_n : hint_normal, filter_linear_mipmap, repeat_enable;
uniform float scale = 0.9;   // leaf texture repeats per metre of crown
uniform float bump = 0.9;
global uniform vec4 pal;
varying vec3 op; varying vec3 on;
void vertex() {
	// object space, scaled by the instance so a big tree gets the same size leaves as a small one
	vec3 sc = vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
	op = VERTEX * sc + MODEL_MATRIX[3].xyz * 0.37; on = NORMAL;
	TANGENT = vec3(1.0, 0.0, 0.0); BINORMAL = vec3(0.0, 0.0, 1.0);
}
void fragment() {
	// top-down projection for the crown tops (what the race camera sees), side projections blended in on the flanks
	vec3 w = pow(abs(normalize(on)), vec3(3.0)); w /= (w.x + w.y + w.z);
	vec3 p = op * scale;
	vec4 ty = texture(leaves, p.xz), tx = texture(leaves, p.zy), tz = texture(leaves, p.xy);
	vec4 t = ty * w.y + tx * w.x + tz * w.z;
	float leaf = t.r;
	vec3 c = pow(COLOR.rgb, vec3(2.2));   // (the colours are sRGB, as the old material read them)
	// shaded gaps deep in the foliage, brighter, slightly yellower leaf faces where they stand proud
	// richer, deeper greens than the old flat crowns (they read pale and minty in sunlight)
	float cl = dot(c, vec3(0.3, 0.59, 0.11)); c = max(mix(vec3(cl), c, 1.35), vec3(0.0)) * 0.78;
	vec3 col = c * mix(0.3, 1.25, leaf);
	col = mix(col, col * vec3(1.08, 1.06, 0.82), smoothstep(0.55, 0.9, t.g) * 0.5);
	float l = dot(col, vec3(0.3, 0.59, 0.11));
	ALBEDO = mix(vec3(l), col, pal.w) * pal.rgb;
	NORMAL_MAP = texture(leaves_n, p.xz).rgb;
	NORMAL_MAP_DEPTH = bump * w.y;
	ROUGHNESS = 0.9;
	// a little light comes through the leaves on the shaded side
	BACKLIGHT = c * 0.25;
}
