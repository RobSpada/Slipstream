shader_type spatial;
// Tarmac: the strip's vertex colour (surface, racing line, paint) over real asphalt detail - aggregate grain,
// sealed cracks and stains - sampled in world space twice (two scales, one rotated) so it never visibly tiles,
// plus broad patches of older and newer surface, rubber laid down where the cars run, and glints off the stone
// in the aggregate. In the wet: darker, glossier tarmac with standing water in the dips that mirrors the sky,
// and rain rings dancing on the puddles. Paint lines get the grain too, like paint on real asphalt.
// (Race swaps in vertex_lighting on phones, like the other big flat surfaces.)
render_mode diffuse_burley, cull_disabled;
uniform sampler2D asph : source_color, filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D blob : filter_linear_mipmap, repeat_enable;
uniform float scale = 0.07;        // texture repeats per metre (a texel ~1.4 cm: about one screen pixel)
uniform float grain = 1.0;         // 0 = flat colour
uniform float patches = 0.05;      // very broad light/dark resurfacing patches
uniform float rough = 0.78;
uniform float spec = 0.32;
uniform float rubber = 0.0;        // how much rubber the racing line carries (dark, slightly glossy)
uniform float wet = 0.0;           // 0 dry .. 1 soaked
uniform float puddles = 0.5;       // how much of the wet surface is standing water
global uniform vec3 glass_top;
global uniform vec3 glass_hor;
global uniform float glass_k;
varying vec2 wp;
void vertex() { wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xz; }

void fragment() {
	vec2 uv = wp * scale;
	vec3 t1 = texture(asph, uv).rgb;
	// a second sample at nearly the same scale, rotated, hides the tile repeat without blurring the grain
	vec2 uv2 = mat2(vec2(0.8, 0.6), vec2(-0.6, 0.8)) * uv * 0.93 + vec2(0.31, 0.77);
	vec3 t2 = texture(asph, uv2).rgb;
	vec3 d = (t1 * 0.6 + t2 * 0.4) * 2.0;
	float m = texture(blob, wp * 0.003).r;
	float m2 = texture(blob, wp * 0.021 + vec2(0.37, 0.11)).r;
	d = mix(vec3(1.0), d, grain) * (1.0 + patches * (m - 0.5) * 2.0);
	vec3 col = COLOR.rgb * d;
	// rubber (the racing-line strip's material): the line's colour is a touch darker already; here it gets the streaky, uneven
	// black of real rubber laid down, and a little gloss
	float rb = rubber * (0.6 + 0.8 * m2);
	col *= 1.0 - rb * 0.05;
	float r0 = rough + (t1.r - 0.5) * 0.2 - rb * 0.04;
	// the stone in the aggregate catches the light: tiny glints where the grain is brightest
	float sparkle = smoothstep(0.62, 0.72, t1.g * 0.6 + t2.g * 0.4) * grain;
	float sp = spec + sparkle * 0.4;
	if (wet > 0.0) {
		// soaked: tarmac goes dark and glossy; the dips (low-frequency noise) hold standing water - a mirror
		// for the sky (the environment's reflection does the rest), its edges soft
		float pd = smoothstep(0.62 - puddles * 0.2, 0.7 - puddles * 0.2, m2 * 0.7 + m * 0.3) * wet;
		col *= mix(1.0, 0.62, wet);
		col = mix(col, col * 0.55, pd);
		r0 = mix(r0, 0.32, wet);
		r0 = mix(r0, 0.04, pd);
		sp = mix(sp, 0.55, wet);
		sp = mix(sp, 0.9, pd);
		// standing water mirrors the sky (the same sky the car glass reflects), brightest where it's deepest;
		// the wind riffles it so the sheen shimmers a little
		float sh = 0.8 + 0.2 * texture(blob, wp * 0.09 + vec2(TIME * 0.05, TIME * 0.03)).r;
		vec3 sky = mix(glass_hor, glass_top, 0.35);
		EMISSION = sky * pd * 0.2 * sh * glass_k;
	}
	ALBEDO = col;
	ROUGHNESS = clamp(r0, 0.02, 1.0);
	SPECULAR = sp;
}
