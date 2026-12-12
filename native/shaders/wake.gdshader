shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled;
// Slipstream wake behind the leading car: UV.x = 0 far end .. 1 at the leader's tail, along its heading.
// style: 1 chevrons, 2 air ribbons, 3 heat shimmer, 4 particle stream, 5 vacuum cone, 6 neon lanes,
//        7 comic whoosh, 8 tether beam, 9 breeze (soft cloud puffs)
uniform int style = 1;
uniform float strength = 1.0;
uniform float len = 20.0;
uniform float width = 1.7;
uniform float lead_x = 1.5; uniform float lead_len = 4.1; uniform float lead_hw = 0.85;
uniform float fol_x = 12.0; uniform float fol_len = 4.1; uniform float fol_y = 0.0;
uniform vec3 col : source_color = vec3(0.25, 0.62, 1.0);

float band(float d, float w, float soft) { return 1.0 - smoothstep(w, w + soft, abs(d)); }
float hash(float n) { return fract(sin(n * 91.345) * 47453.53); }
float h2(vec2 p) { return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453); }
float vnoise(vec2 p) {
	vec2 i = floor(p), f = fract(p); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(h2(i), h2(i + vec2(1, 0)), f.x), mix(h2(i + vec2(0, 1)), h2(i + vec2(1, 1)), f.x), f.y);
}

void fragment() {
	float x = UV.x * len;                         // metres from the follower's nose
	float yc = (UV.y - 0.5) * width;              // metres from the centre line
	float y = abs(UV.y - 0.5) * 2.0;              // 0 centre .. 1 edge
	// fades out softly toward the far end, gently in right at the tail
	float ends = pow(clamp(x / len, 0.0, 1.0), 1.5) * smoothstep(0.0, 1.0, len - x);
	float flow = TIME * 9.0;                      // air moving back toward the follower (m/s, visual)
	vec3 c = col; float a = 0.0;

	if (style == 1) {          // chevrons
		float edge = 1.0 - smoothstep(0.55, 1.0, y);
		float ch = fract((x - y * 1.4) / 2.6 + TIME * 3.2);
		float chev = smoothstep(0.0, 0.12, ch) * (1.0 - smoothstep(0.28, 0.45, ch));
		c = mix(col, vec3(0.85, 0.95, 1.0), chev * 0.5);
		a = edge * (0.3 + 0.7 * chev) * 0.9;
	} else if (style == 2) {   // air ribbons: three wavy streamlines
		for (int k = 0; k < 3; k++) {
			float o = (float(k) - 1.0) * width * 0.3;
			float wv = sin((x + flow) * 0.55 + float(k) * 2.1) * 0.18 * smoothstep(0.0, 8.0, x);
			float l = band(yc - o - wv, 0.075, 0.06);
			float dash = smoothstep(0.1, 0.3, fract((x + flow) / 5.0 + float(k) * 0.33));
			a = max(a, l * (0.45 + 0.55 * dash));
		}
		c = mix(col, vec3(1.0), 0.35);
	} else if (style == 3) {   // heat shimmer: rippling arrows of light and shade pointing at the car in front,
		                           // flowing toward it
		float edge = 1.0 - smoothstep(0.3, 1.0, y);
		float r = sin((x + abs(yc) * 1.3 - flow * 0.7) * 2.2 + sin(yc * 5.0 + TIME * 4.0) * 0.35);
		c = mix(vec3(0.15, 0.2, 0.3), vec3(1.0, 0.98, 0.92), r * 0.5 + 0.5);
		a = edge * (0.12 + 0.16 * abs(r));
	} else if (style == 4) {   // particle stream: glowing dots rushing back
		float cell = 1.1;
		float xi = floor((x + flow * 1.3) / cell);
		for (int k = -1; k <= 1; k++) {
			float id = xi + float(k);
			float px = id * cell - flow * 1.3 + hash(id) * cell;
			float py = (hash(id + 7.3) - 0.5) * width * 0.8;
			float d = length(vec2(x - px, yc - py));
			float s = 0.13 + 0.1 * hash(id + 2.1);
			a = max(a, (1.0 - smoothstep(s, s + 0.05, d)) * 0.95 + (1.0 - smoothstep(s, s + 0.35, d)) * 0.3);
		}
		c = mix(col, vec3(1.0), 0.3);
	} else if (style == 5) {   // vacuum cone: narrow at the leader, opening toward the follower
		float u = 1.0 - UV.x;                              // 1 at follower
		float half_w = mix(0.18, 0.5, u);                  // fraction of width
		float inside = 1.0 - smoothstep(half_w - 0.04, half_w, abs(UV.y - 0.5));
		float rim = band(abs(UV.y - 0.5) - half_w + 0.02, 0.012, 0.02);
		float pulse = 0.5 + 0.5 * sin((x + flow) * 0.9);
		c = mix(col, vec3(1.0), rim);
		a = inside * (0.18 + 0.12 * pulse) + rim * 0.85;
	} else if (style == 6) {   // neon lanes: two dashed glowing rails, arcade style
		float d1 = band(yc - width * 0.32, 0.06, 0.1); float d2 = band(yc + width * 0.32, 0.06, 0.1);
		float dash = step(0.45, fract((x + flow * 1.4) / 1.8));
		float glow1 = band(yc - width * 0.32, 0.02, 0.35); float glow2 = band(yc + width * 0.32, 0.02, 0.35);
		c = mix(vec3(1.0, 0.25, 0.85), vec3(1.0), max(d1, d2) * dash * 0.6);
		a = max(max(d1, d2) * dash, max(glow1, glow2) * 0.35);
	} else if (style == 7) {   // comic whoosh: bold white swoosh lines with ink edges
		for (int k = 0; k < 4; k++) {
			float o = (float(k) - 1.5) * width * 0.24;
			float ph = fract((x + flow * 1.2) / 9.0 + hash(float(k)) );
			float seg = smoothstep(0.0, 0.1, ph) * (1.0 - smoothstep(0.55, 0.7, ph));
			float curve = sin(ph * 3.14159) * 0.12;
			float d = abs(yc - o - curve);
			float core = 1.0 - smoothstep(0.08, 0.095, d);
			float inkl = 1.0 - smoothstep(0.13, 0.145, d);
			if (seg > 0.01) {
				if (core * seg > 0.5) { c = vec3(1.0); a = max(a, 0.95 * seg); }
				else if (inkl * seg > 0.5) { c = vec3(0.12, 0.1, 0.22); a = max(a, 0.9 * seg); }
			}
		}
	} else if (style == 9) {   // airflow: the air the leader punches through, in the leader's frame
		// xb: metres back from the front edge (just ahead of the leader's nose); yc: metres to the side
		float xb = (1.0 - UV.x) * len;
		float nose = lead_x, tail = lead_x + lead_len;
		// how far the flow is pushed out round the leader: rises at its nose, holds along its flanks, then closes
		// into the wake behind it
		float e1 = smoothstep(nose - 1.2, nose + 0.5, xb) * (1.0 - smoothstep(tail - 0.3, tail + 4.5, xb));
		float wake = smoothstep(tail, tail + 7.0, xb);
		// and round the follower - only gently: it's in the leader's wake (that's the benefit)
		float e2 = smoothstep(fol_x - 1.4, fol_x + 0.3, xb) * (1.0 - smoothstep(fol_x + fol_len - 0.4, fol_x + fol_len + 2.5, xb));
		a = 0.0;
		for (int k = 0; k < 6; k++) {
			float b = (k < 3 ? -1.0 : 1.0) * (0.3 + float(k % 3) * 0.42);
			float y = b + sign(b) * (lead_hw + 0.12) * e1 * (1.0 - abs(b) * 0.35);
			y = mix(y, b * 0.78, wake * (1.0 - e1));
			float d = y - fol_y;
			y += sign(d) * lead_hw * 0.55 * e2 * max(0.0, 1.0 - abs(d) / 1.9);
			float line = 1.0 - smoothstep(0.035, 0.085, abs(yc - y));
			// dashes travelling backward: the air streaming past, relative to the leader
			float ph = fract((xb - TIME * 13.0) / 2.6 + float(k) * 0.37);
			float dash = smoothstep(0.0, 0.12, ph) * (1.0 - smoothstep(0.3, 0.75, ph));
			float fade = (1.0 - smoothstep(fol_x + fol_len + 0.5, len, xb)) * (0.55 + 0.45 * (1.0 - float(k % 3) / 2.0));
			a = max(a, line * (0.25 + 0.75 * dash) * fade);
		}
		// the calm pocket behind the leader where the follower rides: a faint, gently stirring haze
		vec2 q = vec2((xb - TIME * 6.0) / 2.8, yc / 0.9);
		float n = vnoise(q) * 0.7 + vnoise(q * 2.0 + 3.7) * 0.3;
		float pocket = smoothstep(tail - 0.5, tail + 1.5, xb) * (1.0 - smoothstep(fol_x + fol_len, fol_x + fol_len + 3.0, xb)) * (1.0 - smoothstep(lead_hw * 0.5, lead_hw * 1.15, abs(yc)));
		a = max(a, pocket * (0.08 + 0.14 * smoothstep(0.4, 0.7, n)));
		c = vec3(0.9, 0.96, 1.0);
		a *= 0.85;
	} else {                   // tether beam: a thin glowing line with pulses travelling down it
		float core = band(yc, 0.07, 0.05);
		float glow = band(yc, 0.0, 0.6);
		float p = fract((x + flow * 1.6) / 4.0);
		float pulse = smoothstep(0.0, 0.08, p) * (1.0 - smoothstep(0.08, 0.3, p));
		c = mix(col, vec3(1.0), core * 0.8 + pulse * 0.5);
		a = core * 0.95 + glow * (0.3 + 0.6 * pulse);
	}
	ALBEDO = c;
	ALPHA = clamp(a, 0.0, 1.0) * strength * (style == 9 ? 1.0 : ends);
}
