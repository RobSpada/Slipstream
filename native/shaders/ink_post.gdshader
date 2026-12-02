shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, blend_mix;
// Comic ink pass, drawn as a full-screen quad in front of the camera. It reads the depth of every pixel and inks:
//  - silhouettes (an object standing in front of something further away): a bolder line
//  - creases (any place the surface bends: panel edges, wheel arches, box corners, kerbs): a fine line
// Lines thin out and fade with distance so busy far-away areas don't turn into black noise.
uniform sampler2D depth_tex : hint_depth_texture, filter_nearest, repeat_disable;
uniform vec4 ink : source_color = vec4(0.2, 0.15, 0.32, 0.92);
// atmosphere, folded into the same full-screen pass: a time-of-day tint wash and a soft vignette
uniform vec4 tint : source_color = vec4(1.0, 0.95, 0.85, 0.0);
uniform float vig = 0.0;
uniform vec3 vig_col : source_color = vec3(0.08, 0.05, 0.14);
uniform float sil_px = 1.5;        // silhouette sampling distance (line ~2x this wide)
uniform float sil_gap = 0.011;     // relative depth jump that counts as a silhouette
uniform float crease = 0.35;       // how sharp a bend must be to get a line (lower = more lines)
uniform float crease_alpha = 0.6;
uniform float fade_near = 40.0;
uniform float fade_far = 170.0;
uniform float crease_near = 45.0;
uniform float crease_far = 80.0;

void vertex() {
	POSITION = vec4(VERTEX.xy, 0.5, 1.0);
}

float lin(vec2 uv, mat4 ip) {
	float d = texture(depth_tex, uv).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec3 ndc = vec3(uv, d) * 2.0 - 1.0;
#else
	vec3 ndc = vec3(uv * 2.0 - 1.0, d);
#endif
	vec4 v = ip * vec4(ndc, 1.0);
	return -v.z / v.w;
}

void fragment() {
	vec2 px = 1.0 / VIEWPORT_SIZE;
	vec2 uv = SCREEN_UV;
	mat4 ip = INV_PROJECTION_MATRIX;
	float c = lin(uv, ip);
	// atmosphere layer under the ink
	vec2 dv = (uv - 0.5) * vec2(1.0, 0.8);
	float v = vig * smoothstep(0.32, 0.78, length(dv) * 1.25);
	float ba = tint.a + v * (1.0 - tint.a);
	vec3 bc = ba > 0.0 ? (tint.rgb * tint.a * (1.0 - v) + vig_col * v) / ba : vec3(0.0);
	bool far_ = c > fade_far * 1.5;
	// fine creases: second difference of 1/z (zero on any flat surface, seen from any angle)
	float ic = 1.0 / c;
	float r1 = lin(uv + vec2(px.x, 0.0), ip), l1 = lin(uv - vec2(px.x, 0.0), ip);
	float u1 = lin(uv + vec2(0.0, px.y), ip), d1 = lin(uv - vec2(0.0, px.y), ip);
	// 1/z is exactly linear across any flat surface, so its second difference measures bending; dividing by the
	// slope makes the test independent of distance and viewing angle
	float sx = abs(1.0 / r1 + 1.0 / l1 - 2.0 * ic), gx = abs(1.0 / r1 - 1.0 / l1) * 0.5;
	float sy = abs(1.0 / u1 + 1.0 / d1 - 2.0 * ic), gy = abs(1.0 / u1 - 1.0 / d1) * 0.5;
	float floor_ = ic * 0.0025;
	float bend = max(sx / (gx + floor_), sy / (gy + floor_));
	float cr = smoothstep(crease, crease * 2.0, bend);
	// bold silhouettes: a real jump in depth a little way off
	vec2 o = px * sil_px;
	float rs = lin(uv + vec2(o.x, 0.0), ip), ls = lin(uv - vec2(o.x, 0.0), ip);
	float us = lin(uv + vec2(0.0, o.y), ip), ds = lin(uv - vec2(0.0, o.y), ip);
	float j = max(max(abs(rs - c) / min(rs, c), abs(ls - c) / min(ls, c)), max(abs(us - c) / min(us, c), abs(ds - c) / min(ds, c)));
	float ja = max(max(abs(rs - c), abs(ls - c)), max(abs(us - c), abs(ds - c)));
	// a real gap only: the track's layered surfaces (a few cm apart) and far-away grazing ground don't count
	float sil = smoothstep(sil_gap, sil_gap * 2.0, j) * smoothstep(0.25, 0.5, ja);
	float fade = 1.0 - smoothstep(fade_near, fade_far, c);
	// fine lines go first with distance (busy far-away detail stays clean), bold silhouettes last longer
	float cfade = 1.0 - smoothstep(crease_near, crease_far, c);
	float a = far_ ? 0.0 : max(sil * fade, cr * crease_alpha * cfade) * ink.a;
	float fa = a + ba * (1.0 - a);
	if (fa < 0.004) discard;
	ALBEDO = (ink.rgb * a + bc * ba * (1.0 - a)) / fa;
	ALPHA = fa;
}
