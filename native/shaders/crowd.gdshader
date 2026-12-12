shader_type spatial;
// the grandstand crowd: each person bobs on their own beat; near the player's car (and everyone at the finish)
// they jump up and down with their arms in the air
render_mode diffuse_lambert_wrap, specular_disabled;

uniform vec2 cheer_at = vec2(100000.0);
uniform float cheer_all = 0.0;
varying float head;
varying vec3 col;

void vertex() {
	vec3 o = MODEL_MATRIX[3].xyz;
	float ph = fract(sin(dot(o.xz, vec2(12.9898, 78.233))) * 43758.5453);
	float ex = max(smoothstep(48.0, 14.0, length(o.xz - cheer_at)), cheer_all);
	head = step(0.2, VERTEX.y);
	if (abs(VERTEX.x) > 0.25 && VERTEX.y > 0.05) VERTEX.y += ex * 0.38;
	float bob = 0.05 * max(0.0, sin(TIME * (1.5 + ph) + ph * 6.28));
	float jump = ex * 0.36 * abs(sin(TIME * (6.0 + ph * 2.0) + ph * 6.28));
	VERTEX.y += bob + jump;
	vec3 c = COLOR.rgb;   // the palette is sRGB: same conversion the old material did
	col = mix(pow((c + vec3(0.055)) / vec3(1.055), vec3(2.4)), c / vec3(12.92), lessThan(c, vec3(0.04045)));
}

void fragment() {
	ALBEDO = mix(col, vec3(0.85, 0.55, 0.38), head);
}
