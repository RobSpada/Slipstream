// GPU-simulated billboard particles. Each instance is written once at spawn: origin (transform), size scale
// (basis length), velocity + birth time (custom data), colour + lifetime (colour). The vertex shader integrates
// drag, gravity and a ground stop analytically, then grows and fades the sprite.
uniform sampler2D tex : source_color, filter_linear;
uniform float now = 0.0;
uniform float gravity = 0.0;      // m/s², positive = falls
uniform float drag = 0.0;         // 1/s
uniform float s0 = 1.0;           // base size (m)
uniform float grow = 0.0;         // extra size over life
uniform float a0 = 1.0;           // base alpha
uniform float fade_in = 12.0;
uniform bool stick = false;       // stop on the ground (glass, sparks)
uniform bool cartoon = false;     // solid cartoon puffs (smoke, dust) instead of soft mist (rain spray)
varying vec4 v_col;
varying float v_t;

void vertex() {
	vec3 p0 = MODEL_MATRIX[3].xyz;
	float sz = length(MODEL_MATRIX[0].xyz);
	float age = now - INSTANCE_CUSTOM.w;
	float life = max(COLOR.a, 1e-3);
	float t = age / life;
	vec3 v = INSTANCE_CUSTOM.xyz;
	if (t < 0.0 || t > 1.0) {
		POSITION = vec4(2.0, 2.0, 2.0, 1.0);
	} else {
		float ae = age;
		if (stick && gravity > 0.0) {
			float hy = p0.y - 0.04;
			float th = (v.y + sqrt(max(v.y * v.y + 2.0 * gravity * hy, 0.0))) / gravity;
			ae = min(age, th);
		}
		vec3 disp = drag > 0.0 ? v * (1.0 - exp(-drag * ae)) / drag : v * ae;
		disp.y -= 0.5 * gravity * ae * ae;
		vec3 wp = p0 + disp;
		wp.y = max(wp.y, 0.04);
		float size = sz * s0 * (1.0 + grow * t);
		wp += (INV_VIEW_MATRIX[0].xyz * VERTEX.x + INV_VIEW_MATRIX[1].xyz * VERTEX.y) * size;
		POSITION = PROJECTION_MATRIX * VIEW_MATRIX * vec4(wp, 1.0);
		float al = a0 * pow(1.0 - t, 1.3) * min(1.0, t * fade_in);
		v_col = vec4(COLOR.rgb, al); v_t = t;
	}
}

void fragment() {
	float m = texture(tex, UV).a;
#ifdef ADDITIVE
	ALBEDO = v_col.rgb * m * v_col.a;
	ALPHA = 1.0;
#else
	if (!cartoon) {
		ALBEDO = v_col.rgb;
		ALPHA = m * v_col.a;
	} else {
	// cartoon puff: a solid bumpy cloud blob with an ink rim and a highlight, that shrinks away instead of
	// turning into soft fog
	vec2 q = UV * 2.0 - 1.0;
	float r = length(q);
	float ang = atan(q.y, q.x);
	float edge = (0.78 + 0.07 * sin(ang * 5.0 + v_col.r * 9.0) + 0.04 * sin(ang * 9.0 + 1.7)) * (1.0 - 0.45 * v_t * v_t);
	float body = 1.0 - smoothstep(edge - 0.05, edge, r);
	if (body < 0.02) discard;
	float rim = smoothstep(edge - 0.16, edge - 0.1, r);
	float hi = 1.0 - smoothstep(0.18, 0.24, length(q - vec2(-0.28, -0.3)));
	vec3 c = v_col.rgb * mix(1.0, 0.72, rim);
	c = mix(c, vec3(1.0), hi * 0.35 * (1.0 - rim));
	ALBEDO = c;
	ALPHA = body * clamp(v_col.a * 1.8, 0.0, 0.9);
	}
#endif
}
