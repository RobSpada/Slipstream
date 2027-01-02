shader_type spatial;
render_mode unshaded, depth_test_disabled, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, blend_mix;
// Comic ink pass, drawn as a full-screen quad in front of the camera. It reads the depth of every pixel and inks:
//  - silhouettes (an object standing in front of something further away): a bolder line
//  - creases (any place the surface bends: panel edges, wheel arches, box corners, kerbs): a fine line
// Lines thin out and fade with distance so busy far-away areas don't turn into black noise.
uniform int ao_rings = 2;   // phones: one ring (4 depth reads, not 8) - the look is the same from the chase cam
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
// phones: reuse the 4 silhouette taps for the crease test too (5 depth reads a pixel instead of 9)
uniform bool fast = false;
uniform bool creases = true;       // fine crease lines (off on phones that are struggling: silhouettes stay)
// realism: ambient occlusion from the same depth buffer instead of ink lines - creases and corners (under and
// round the cars, the foot of the walls, between the stands) darken softly. Each pair of opposite taps is
// compared with the centre: a flat surface at any angle gives zero, only a real hollow counts.
uniform float ao_k = 0.0;
uniform float ao_m = 0.9;          // radius in metres
uniform vec3 ao_col : source_color = vec3(0.02, 0.025, 0.04);
// drifting cloud shadows, folded into this pass (no extra full-screen layer): ground position from depth
uniform sampler2D clouds : filter_linear_mipmap, repeat_enable;
uniform float cloud_k = 0.0;
uniform float cloud_scale = 220.0;
uniform vec2 wind = vec2(3.2, 1.4);

varying vec3 v_ray;   // view-space direction through this pixel, scaled to z = -1 (for the cloud shadows)

void vertex() {
	POSITION = vec4(VERTEX.xy, 0.5, 1.0);
	vec4 r = INV_PROJECTION_MATRIX * vec4(VERTEX.xy, 1.0, 1.0);
	v_ray = r.xyz / r.w; v_ray /= -v_ray.z;
}

// view distance of the surface at uv: only the z and w rows of the inverse projection are needed
float lin(vec2 uv, vec4 RZ, vec4 RW) {
	float d = texture(depth_tex, uv).r;
#if CURRENT_RENDERER == RENDERER_COMPATIBILITY
	vec4 n = vec4(vec3(uv, d) * 2.0 - 1.0, 1.0);
#else
	vec4 n = vec4(uv * 2.0 - 1.0, d, 1.0);
#endif
	return -dot(RZ, n) / dot(RW, n);
}

void fragment() {
	vec2 px = 1.0 / VIEWPORT_SIZE;
	vec2 uv = SCREEN_UV;
	mat4 ip = INV_PROJECTION_MATRIX;
	vec4 RZ = vec4(ip[0][2], ip[1][2], ip[2][2], ip[3][2]); vec4 RW = vec4(ip[0][3], ip[1][3], ip[2][3], ip[3][3]);
	float c = lin(uv, RZ, RW);
	// ---- atmosphere under the ink: cloud shadow, then the time-of-day tint, then the vignette
	float ba = 0.0; vec3 bc = vec3(0.0);
	if (cloud_k > 0.0) {
		// the surface's position from the depth already read: along this pixel's view ray, c metres deep
		vec2 wxz = (INV_VIEW_MATRIX * vec4(v_ray * c, 1.0)).xz;
		vec2 p = (wxz + wind * TIME) / cloud_scale;
		float n = texture(clouds, p).r * 0.7 + texture(clouds, p * 2.3 + 0.37).r * 0.3;
		ba = cloud_k * smoothstep(0.5, 0.66, n); bc = vec3(0.06, 0.07, 0.14);
	}
	vec2 dv = (uv - 0.5) * vec2(1.0, 0.8);
	float v = vig * smoothstep(0.32, 0.78, length(dv) * 1.25);
	float ta = tint.a; float na = ta + ba * (1.0 - ta);
	bc = na > 0.0 ? (tint.rgb * ta + bc * ba * (1.0 - ta)) / na : bc; ba = na;
	na = v + ba * (1.0 - v);
	bc = na > 0.0 ? (vig_col * v + bc * ba * (1.0 - v)) / na : bc; ba = na;
	bool far_ = c > fade_far * 1.5;
	if (ao_k > 0.0 && c < 140.0) {
		float rp = clamp(ao_m * PROJECTION_MATRIX[1][1] * VIEWPORT_SIZE.y * 0.5 / c, 1.5, 36.0);
		float occ = 0.0;
		for (int ring = 0; ring < ao_rings; ring++) {
			float rr = rp * (ring == 0 ? 1.0 : 2.1);
			vec2 a1 = (ring == 0 ? vec2(1.0, 0.0) : vec2(0.7071, 0.7071)) * rr * px;
			vec2 a2 = vec2(-a1.y, a1.x);
			float s1 = lin(uv + a1, RZ, RW), s2 = lin(uv - a1, RZ, RW);
			float s3 = lin(uv + a2, RZ, RW), s4 = lin(uv - a2, RZ, RW);
			float h1 = c - 0.5 * (s1 + s2), h2 = c - 0.5 * (s3 + s4);
			// (a hollow up to ~3 m deep counts - a car, a wall, a stand step; past that it's just something far behind)
			occ += clamp(h1 / 0.45, 0.0, 1.0) * (1.0 - smoothstep(3.0, 6.0, max(c - s1, c - s2)));
			occ += clamp(h2 / 0.45, 0.0, 1.0) * (1.0 - smoothstep(3.0, 6.0, max(c - s3, c - s4)));
		}
		float ao = clamp(occ * (ao_rings > 1 ? 0.25 : 0.5), 0.0, 1.0) * ao_k * (1.0 - smoothstep(90.0, 140.0, c));
		na = ao + ba * (1.0 - ao);
		bc = na > 0.0 ? (ao_col * ao + bc * ba * (1.0 - ao)) / na : bc; ba = na;
	}
	float a = 0.0;
	if (ink.a > 0.0) {
	// ---- bold silhouettes: a real jump in depth a little way off
	vec2 o = px * sil_px;
	float rs = lin(uv + vec2(o.x, 0.0), RZ, RW), ls = lin(uv - vec2(o.x, 0.0), RZ, RW);
	float us = lin(uv + vec2(0.0, o.y), RZ, RW), ds = lin(uv - vec2(0.0, o.y), RZ, RW);
	float j = max(max(abs(rs - c) / min(rs, c), abs(ls - c) / min(ls, c)), max(abs(us - c) / min(us, c), abs(ds - c) / min(ds, c)));
	float ja = max(max(abs(rs - c), abs(ls - c)), max(abs(us - c), abs(ds - c)));
	// a real gap only: the track's layered surfaces (a few cm apart) and far-away grazing ground don't count
	float sil = smoothstep(sil_gap, sil_gap * 2.0, j) * smoothstep(0.25, 0.5, ja);
	// ---- fine creases: second difference of 1/z (zero on any flat surface, seen from any angle); dividing by the
	// slope makes the test independent of distance and viewing angle
	float r1 = rs, l1 = ls, u1 = us, d1 = ds;
	if (!fast) {
		r1 = lin(uv + vec2(px.x, 0.0), RZ, RW); l1 = lin(uv - vec2(px.x, 0.0), RZ, RW);
		u1 = lin(uv + vec2(0.0, px.y), RZ, RW); d1 = lin(uv - vec2(0.0, px.y), RZ, RW);
	}
	float cr = 0.0;
	if (creases) {
	float ic = 1.0 / c;
	float sx = abs(1.0 / r1 + 1.0 / l1 - 2.0 * ic), gx = abs(1.0 / r1 - 1.0 / l1) * 0.5;
	float sy = abs(1.0 / u1 + 1.0 / d1 - 2.0 * ic), gy = abs(1.0 / u1 - 1.0 / d1) * 0.5;
	float floor_ = ic * 0.0025;
	float bend = max(sx / (gx + floor_), sy / (gy + floor_));
	cr = smoothstep(crease, crease * 2.0, bend);
	}
	float fade = 1.0 - smoothstep(fade_near, fade_far, c);
	// fine lines go first with distance (busy far-away detail stays clean), bold silhouettes last longer
	float cfade = 1.0 - smoothstep(crease_near, crease_far, c);
	a = far_ ? 0.0 : max(sil * fade, cr * crease_alpha * cfade) * ink.a;
	}
	float fa = a + ba * (1.0 - a);
	// (no discard for empty pixels: on phone GPUs a discard in a full-screen pass costs more than blending zero)
	ALBEDO = fa > 0.0 ? (ink.rgb * a + bc * ba * (1.0 - a)) / fa : vec3(0.0);
	ALPHA = fa;
}
