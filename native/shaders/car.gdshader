shader_type spatial;
render_mode cull_disabled;
// Car paint / glass / chrome / trim / rubber in one material (per-vertex roughness+metalness+kind), with damage:
// dented geometry (dent.gdshaderinc), faceted crumple shading, scratches through primer to bare metal, cracked and
// shattered glass.
#include "res://shaders/dent.gdshaderinc"

uniform vec3 paint : source_color = vec3(0.78, 0.04, 0.86);
// livery: a pattern in a second colour, drawn in model space (x along the car, y up, z across)
uniform int livery = 0;
uniform vec3 paint2 : source_color = vec3(0.95, 0.95, 0.95);
uniform vec3 paint3 : source_color = vec3(1.0);   // accent: pinstripes and outlines on the newer liveries
// sponsor stickers (tex/sponsors.png: 2 x 4 patches): one big on the bonnet, one on each rear quarter and the boot
uniform sampler2D spon_tex : source_color, filter_linear_mipmap, repeat_disable;
uniform int spon_hood = -1;
uniform int spon_side = -1;
uniform float half_l = 2.1;
// where the side and boot sponsors go on this body (side: centre x, centre y, width, height; boot: centre x, length)
uniform vec4 spon_q = vec4(-99.0, 0.4, 0.4, 0.1);
uniform vec2 spon_bt = vec2(99.0, 0.2);
uniform float top_y = 1.3;
uniform vec3 chrome_tint : source_color = vec3(1.0);
uniform float glass_dmg = 0.0;
uniform float burnt = 0.0;     // burnt out after a fire: paint gone to soot, ash and rust, trim melted black
uniform float paint_sat = 1.0;
// panel lines (Blender cars): drawn on the paint, never floating. doors: x of the three shut lines + belt height;
// bonnet / boot: rear-or-front edge x, far end x, edge |z|; bumpers: seam x front, rear, seam height, sill height
uniform vec4 pl_doors = vec4(0.0); uniform vec4 pl_bon = vec4(0.0); uniform vec4 pl_boot = vec4(0.0); uniform vec4 pl_bump = vec4(0.0);
// door handles (x of the front and rear door's handle, belt-line y) and the fuel filler (x, y, radius; right side)
uniform vec3 pl_handle = vec3(99.0); uniform vec3 pl_fuel = vec3(99.0);
// cel shading: hard light bands, a cool tinted shadow, a crisp highlight and a rim
uniform vec3 shade_tint : source_color = vec3(0.8, 0.84, 0.95);   // the sky-blue fill in the shade (neutral, no cartoon violet)
uniform sampler2D scr_tex : hint_default_black, repeat_enable, filter_linear_mipmap;
uniform sampler2D crk_tex : hint_default_black, repeat_enable, filter_linear_mipmap;

// what car windows reflect (set per race from the sky): zenith, horizon, ground, and overall strength
global uniform vec3 glass_top;
uniform float fc0 = 0.11;   // the lacquer's face-on reflectance
global uniform vec3 glass_hor;
global uniform vec3 glass_gnd;
global uniform float glass_k;

varying vec3 v_op;
varying vec3 v_on;
varying float v_dmg;
varying float v_def;

void vertex() {
	vec3 base = VERTEX + part_off;
	float sc = 0.0;
	vec3 d = dent_apply(base, sc);
	VERTEX += d;
	if (part_hide != 0 && UV2.y > 0.5 && ((part_hide >> (int(UV2.y + 0.5) - 1)) & 1) != 0) VERTEX = vec3(0.0);
	v_op = base; v_on = NORMAL; v_dmg = min(sc, 1.0); v_def = clamp(length(d) * 22.0, 0.0, 1.0);
}

float tri(float t) { return abs(fract(t) - 0.5) * 4.0 - 1.0; }

// anti-aliased "inside" for a signed distance d (inside where d < 0)
float aa_in(float d) { float w = fwidth(d) * 0.8 + 1e-5; return 1.0 - smoothstep(-w, w, d); }

// the newer liveries (12+): base, main colour, accent - bolder, motorsport-style designs with pinstriped edges
vec3 liv_paint(vec3 p, vec3 n, vec3 c1, vec3 c2, vec3 c3) {
	float x = p.x / half_l, y = p.y / top_y, z = p.z / half_w;
	bool top = n.y > 0.35, side = abs(n.z) > 0.5;
	vec3 c = c1;
	if (livery == 12) {
		// swoosh: a band sweeping up from the front wheel to the tail along the sides, a V on the bonnet
		float yc = 0.30 + 0.34 * smoothstep(0.7, -0.9, x) + 0.05 * sin(x * 4.0);
		float d = abs(y - yc) - (0.05 + 0.05 * smoothstep(0.6, -0.8, x));
		if (side) { c = mix(c, c3, aa_in(abs(d) - 0.025)); c = mix(c, c2, aa_in(d)); }
		if (top && x > 0.3) { float dv = abs(abs(z) - (x - 0.3) * 1.4) - 0.12; c = mix(c, c3, aa_in(abs(dv) - 0.03)); c = mix(c, c2, aa_in(dv)); }
	} else if (livery == 13) {
		// le mans: a broad stripe nose to tail over the top, pinstripes either side, and a band low on the sides
		float d = abs(z) - 0.26;
		if (top || abs(n.x) > 0.5) { c = mix(c, c3, aa_in(abs(d - 0.06) - 0.025)); c = mix(c, c2, aa_in(d)); }
		if (side) c = mix(c, c2, aa_in(abs(y - 0.24) - 0.06));
	} else if (livery == 14) {
		// tricolore: three thin stripes along the flank, kicking up over the rear wheel, and over the bonnet
		float yk = 0.48 + 0.16 * smoothstep(-0.25, -0.75, x);
		if (side && x > -0.95) {
			float d0 = abs(y - yk);
			c = mix(c, c2, aa_in(abs(d0 - 0.075) - 0.028)); c = mix(c, c3, aa_in(d0 - 0.028));
		}
		if (top && y < 0.82) { float d1 = abs(z); c = mix(c, c2, aa_in(abs(d1 - 0.13) - 0.05)); c = mix(c, c3, aa_in(d1 - 0.05)); }
	} else if (livery == 15) {
		// touring two-tone: the back half in the main colour behind a raked slash, edged in the accent
		float d = x + 0.05 - (y - 0.5) * 0.55 + 0.12 * z * 0.0;
		c = mix(c, c3, aa_in(abs(d) - 0.05)); c = mix(c, c2, aa_in(d + 0.05));
		if (top && x > 0.35 && y < 0.82) c = mix(c, c2, aa_in(abs(z) - 0.45));
	} else if (livery == 16) {
		// speed fade: dots that grow toward the tail into a solid rear, an accent line where it goes solid
		if (side || top) {
			vec2 q = (side ? vec2(p.x, p.y) : vec2(p.x, p.z)) / 0.07;
			float r = 0.62 * smoothstep(0.35, -0.55, x);
			float dd = length(fract(q) - 0.5) - r;
			c = mix(c, c2, aa_in(dd));
			c = mix(c, c2, aa_in(x + 0.55));
			c = mix(c, c3, aa_in(abs(x + 0.55) - 0.012));
		}
	} else if (livery == 17) {
		// stock car: a big bonnet panel, rear quarters and boot in the main colour, all outlined in the accent
		float dh = max(0.35 - x, abs(z) - 0.62);
		float dr = -0.38 - x;
		float d = top ? min(dh, dr) : (side ? min(max(0.4 - x, y - 0.6), max(dr, y - 0.72)) : dr);
		c = mix(c, c3, aa_in(abs(d) - 0.03)); c = mix(c, c2, aa_in(d));
	} else if (livery == 18) {
		// chevrons: arrows pointing forward down the flanks and over the bonnet
		float u = side ? x * 3.2 + abs(y - 0.5) * 2.2 : x * 3.2 + abs(z) * 1.3;
		float band = abs(fract(u) - 0.5) - 0.17;
		float m = (side && abs(y - 0.5) < 0.22) || (top && y < 0.82) ? 1.0 : 0.0;
		c = mix(c, c2, aa_in(band) * m);
		if (side) c = mix(c, c3, aa_in(abs(abs(y - 0.5) - 0.23) - 0.015));
	} else if (livery == 19) {
		// shards: a field of sharp triangles breaking up toward the front, over a solid main-colour tail
		vec2 q = (side ? vec2(p.x, p.y) : vec2(p.x, p.z)) / 0.22;
		vec2 f = fract(q); float tri_d = (f.x + f.y) - 1.0;
		float h = fract(sin(dot(floor(q), vec2(12.9898, 78.233))) * 43758.5453);
		float k = smoothstep(0.5, -0.6, x);
		if ((side || top) && h < k) c = mix(c, c2, aa_in(tri_d * (h < 0.5 ? 1.0 : -1.0)));
		if (side || top) c = mix(c, c3, aa_in(abs(x + 0.7) - 0.012));
	}
	return c;
}

// a sponsor sticker: patch id in the 2 x 4 atlas, uv over the patch
vec4 spon(int id, vec2 uv) {
	if (id < 0 || uv.x < 0.0 || uv.y < 0.0 || uv.x > 1.0 || uv.y > 1.0) return vec4(0.0);
	vec2 cell = vec2(float(id % 2), float(id / 2));
	return texture(spon_tex, (cell + uv) / vec2(2.0, 4.0));
}

float liv_mask(vec3 p, vec3 n) {
	if (livery == 0) return 0.0;
	float x = p.x / half_l, y = p.y / top_y, z = p.z / half_w;
	bool top = n.y > 0.35, side = abs(n.z) > 0.5, ends = abs(n.x) > 0.5;
	if (livery == 1) return ((top || ends) && abs(abs(z) - 0.2) < 0.075) ? 1.0 : 0.0;
	if (livery == 2) return ((top || ends) && abs(z) < 0.16) ? 1.0 : 0.0;
	if (livery == 3) return y < 0.47 ? 1.0 : 0.0;
	if (livery == 4) return (side && abs(y - 0.5) < 0.035 && abs(x) < 0.92) ? 1.0 : 0.0;
	if (livery == 5) return x > 0.12 + (y - 0.5) * 0.7 ? 1.0 : 0.0;
	if (livery == 6) return (top && y > 0.8) ? mod(floor(p.x / 0.16) + floor(p.z / 0.16), 2.0) : 0.0;
	if (livery == 7) {
		float u = side ? p.y * 9.0 : p.z * 9.0;
		float f = 0.5 + 0.5 * sin(u * 1.7) * sin(u * 0.9 + 1.3);
		return (x > 0.05 + 0.6 * f && y < 0.85) ? 1.0 : 0.0;
	}
	if (livery == 8) return (side && abs(y - (0.52 + 0.07 * tri(x * 3.0))) < 0.035 && abs(x) < 0.9) ? 1.0 : 0.0;
	if (livery == 9) {
		if (!side) return 0.0;
		vec2 q = vec2(p.x, p.y) / 0.085;
		float r = 0.46 * smoothstep(0.1, -0.85, x);
		return length(fract(q) - 0.5) < r ? 1.0 : 0.0;
	}
	if (livery == 10) return (abs(x - 0.05) < 0.11 || abs(x + 0.55) < 0.05) ? 1.0 : 0.0;
	if (livery == 11) {
		if (!(side || top)) return 0.0;
		float s = sin(p.x * 9.0 + sin(p.y * 7.0 + p.z * 3.0) * 1.3 + abs(p.z) * 2.0);
		return s > 0.72 - 0.25 * abs(x) ? 1.0 : 0.0;
	}
	return 0.0;
}

float h31(vec3 p) { p = fract(p * 0.3183099 + vec3(0.71, 0.113, 0.419)); p *= 17.0; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
float vnoise(vec3 x) {
	vec3 i = floor(x); vec3 f = fract(x); f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(h31(i), h31(i + vec3(1, 0, 0)), f.x), mix(h31(i + vec3(0, 1, 0)), h31(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(h31(i + vec3(0, 0, 1)), h31(i + vec3(1, 0, 1)), f.x), mix(h31(i + vec3(0, 1, 1)), h31(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void fragment() {
	vec3 albedo = COLOR.rgb;
	float kind = UV2.x;
	float rough = UV.x;
	float metal = UV.y;
	if (kind > 0.5 && kind < 1.5) {
		vec3 nn0 = normalize(v_on);
		vec3 pc = livery >= 12 ? liv_paint(v_op, nn0, paint, paint2, paint3) : mix(paint, paint2, liv_mask(v_op, nn0));
		// sponsors, on the paint: bonnet (read from the driver's seat), rear quarters (read from outside), boot lid
		vec3 p = v_op;
		vec4 st = vec4(0.0);
		if (nn0.y > 0.35 && p.y < top_y * 0.84) {
			// (bonnet: reads from in front of the car, like the real thing)
			if (p.x > half_l * 0.3) st = spon(spon_hood, vec2((half_w * 0.58 - p.z) / (half_w * 1.16), (p.x - half_l * 0.62 + half_w * 0.145) / (half_w * 0.29)));
			else if (spon_bt.x < 90.0 && p.x < spon_bt.x + spon_bt.y) st = spon(spon_side, vec2((p.z + spon_bt.y * 2.0) / (spon_bt.y * 4.0), (spon_bt.x + spon_bt.y * 0.5 - p.x) / spon_bt.y));
		} else if (abs(nn0.z) > 0.6) {
			float sg = sign(p.z);
			st = spon(spon_side, vec2(sg * (p.x - spon_q.x) / spon_q.z + 0.5, (spon_q.y - p.y) / spon_q.w + 0.5));
		}
		pc = mix(pc, st.rgb, st.a);
		albedo *= pc;
	}
	if (pl_doors.w > 0.0 && kind > 0.5 && kind < 1.5) {
		vec3 p = v_op; vec3 nn = normalize(v_on);
		float l = 0.0; float hw = 0.0035;
		float fx = fwidth(p.x) * 1.2 + 1e-4, fy = fwidth(p.y) * 1.2 + 1e-4, fz = fwidth(p.z) * 1.2 + 1e-4;
		if (abs(nn.z) > 0.4 && p.y > pl_bump.w && p.y < pl_doors.w) {
			for (int i = 0; i < 3; i++) l = max(l, 1.0 - smoothstep(hw, hw + fx, abs(p.x - pl_doors[i])));
		}
		if (nn.y > 0.35) {
			if (p.x > pl_bon.x - 0.02 && p.x < pl_bon.y) {
				l = max(l, 1.0 - smoothstep(hw, hw + fx, abs(p.x - pl_bon.x)));
				if (p.x > pl_bon.x) l = max(l, 1.0 - smoothstep(hw, hw + fz, abs(abs(p.z) - pl_bon.z)));
			}
			if (p.x < pl_boot.x + 0.02 && p.x > pl_boot.y) {
				l = max(l, 1.0 - smoothstep(hw, hw + fx, abs(p.x - pl_boot.x)));
				if (p.x < pl_boot.x) l = max(l, 1.0 - smoothstep(hw, hw + fz, abs(abs(p.z) - pl_boot.z)));
			}
		}
		if (p.y < pl_bump.z + 0.005) {
			l = max(l, 1.0 - smoothstep(hw, hw + fx, abs(p.x - pl_bump.x)));
			l = max(l, 1.0 - smoothstep(hw, hw + fx, abs(p.x - pl_bump.y)));
		}
		if (p.x > pl_bump.x || p.x < pl_bump.y) l = max(l, 1.0 - smoothstep(hw, hw + fy, abs(p.y - pl_bump.z)));
		// a real-looking gap: a dark groove, its edges rolled over so they catch a little light
		float e = 0.0;
		if (l < 0.99) {
			float ew = hw * 2.6;
			if (abs(nn.z) > 0.4 && p.y > pl_bump.w && p.y < pl_doors.w)
				for (int i = 0; i < 3; i++) { float d = abs(p.x - pl_doors[i]); e = max(e, smoothstep(hw, hw + fx, d) * (1.0 - smoothstep(ew - fx, ew, d))); }
		}
		// door handles: a recessed pull with a lit top lip; the fuel filler: a round flap outline on the right
		if (abs(nn.z) > 0.5) {
			for (int i = 0; i < 2; i++) {
				float hx = (i == 0) ? pl_handle.x : pl_handle.y;
				vec2 q = vec2(p.x - hx, p.y - pl_handle.z);
				vec2 bq = abs(q) - vec2(0.055, 0.011);
				float dd = length(max(bq, 0.0)) + min(max(bq.x, bq.y), 0.0) - 0.006;
				l = max(l, (1.0 - smoothstep(-fx, fx, dd)) * 0.85);
				e = max(e, (1.0 - smoothstep(0.0, 0.004, abs(dd + 0.001))) * step(0.0, q.y));
			}
			if (p.z > 0.0) {
				float df = abs(length(vec2(p.x - pl_fuel.x, p.y - pl_fuel.y)) - pl_fuel.z);
				l = max(l, 1.0 - smoothstep(hw * 0.8, hw * 0.8 + fx, df));
			}
		}
		albedo = mix(albedo, albedo * 0.16, l * 0.92);
		albedo *= 1.0 + 0.22 * e;
	}
	if (kind < 0.5 && (metal > 0.8 || abs(metal - 0.36) < 0.004)) albedo *= chrome_tint;   // chrome, and the wheel faces
	vec3 bw = pow(abs(normalize(v_on)), vec3(4.0));
	bw /= (bw.x + bw.y + bw.z + 1e-4);
	vec3 glass_refl = vec3(0.0);
	// windows (windscreen and the rest of the glass); coloured lamp lenses keep their own look
	float cmax = max(COLOR.r, max(COLOR.g, COLOR.b)), cmin = min(COLOR.r, min(COLOR.g, COLOR.b));
	bool window = kind > 1.5 && cmax - cmin < 0.2 && cmax < 0.5;
	if (window) {
		// Car windows: deep tinted glass with a clean painted-sky reflection, the same on every phone and PC
		// (the engine's tiny blurry sky probe smeared white blobs across the glass). The reflection follows the
		// real reflected view ray, so it slides across the screen as the car turns, brighter at grazing angles.
		vec3 rw = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz;
		float ndv = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		float fres = mix(0.16, 0.5, pow(1.0 - ndv, 2.5));
		vec3 sky = mix(glass_hor, glass_top, smoothstep(0.0, 0.75, rw.y));
		sky = mix(glass_gnd, sky * vec3(0.85, 0.92, 1.05), smoothstep(-0.7, 0.05, rw.y));
		// two soft bands, like a cloud bank / building edge passing over the glass
		float s = rw.x * 0.8 + rw.z * 0.6;
		float band = smoothstep(0.05, 0.03, abs(s - 0.18)) * 0.5 + smoothstep(0.018, 0.008, abs(s - 0.3)) * 0.45;
		sky += glass_hor * band * smoothstep(-0.3, 0.3, rw.y);
		glass_refl = sky * fres;
		albedo = vec3(0.04, 0.05, 0.065);
	}
#ifdef HOLES
	// (a burnt-out car only, its own copy of this shader: the glass is gone and you see in)
	if (kind > 1.5 && burnt > 0.5) discard;
#endif
	if (kind > 1.5) {
		float a = clamp(max(max(smoothstep(0.3, 0.95, v_dmg), kind > 2.5 ? glass_dmg : 0.0), burnt), 0.0, 1.0);
		if (a > 0.02) {
			vec3 p = v_op * 1.6;
			float c = texture(crk_tex, p.zy).r * bw.x + texture(crk_tex, p.xz).r * bw.y + texture(crk_tex, p.xy).r * bw.z;
			float ln = smoothstep(1.0 - a, 1.05 - a, c);
			float craze = smoothstep(0.7, 1.0, a);
			albedo = mix(albedo, vec3(0.7, 0.75, 0.8), max(ln * 0.9, craze * 0.4));
			glass_refl *= 1.0 - max(ln, craze * 0.6);
			rough = mix(rough, 0.55, max(ln, craze * 0.8));
			// glass knocked out: the hole reads dark (cabin shadow). Not a discard: any discard in this shader
			// would stop phone GPUs skipping hidden car pixels for every car, every frame
			if (a > 0.93 && c < (a - 0.93) * 9.0) { albedo = vec3(0.05, 0.05, 0.07); rough = 1.0; glass_refl = vec3(0.0); }

		}
	} else if (v_dmg > 0.01) {
		vec3 p = v_op * 1.15;
		float s = texture(scr_tex, p.zy).r * bw.x + texture(scr_tex, p.xz).r * bw.y + texture(scr_tex, p.xy).r * bw.z;
		float k = clamp(v_dmg, 0.0, 1.0);
		float pk = kind > 0.5 ? 1.0 : 0.4;
		float primer = smoothstep(1.0 - k * 0.6, 1.08 - k * 0.6, s) * pk * smoothstep(0.35, 0.8, k);
		float bare = smoothstep(1.0 - k * 0.55, 1.03 - k * 0.55, s) * pk;
		albedo = mix(albedo, vec3(0.36, 0.37, 0.37), primer * 0.8);
		albedo = mix(albedo, vec3(0.62, 0.63, 0.65), bare);
		rough = mix(mix(rough, 0.75, primer), 0.3, bare);
		metal = mix(metal, 1.0, bare);
	}
	// the cars carry the colour: paint a touch richer than the soft world around it, so they read clearly
	albedo = max(mix(vec3(dot(albedo, vec3(0.3, 0.59, 0.11))), albedo, paint_sat), vec3(0.0));
	// soft occlusion: the body darkens gently toward the sills and underneath (light from the sky can't reach
	// clearcoat: the paint's lacquer mirrors the sky like the glass does (weak face-on, strong at grazing angles,
	// Schlick), so roofs and bonnets carry a real sky sheen and sides darken toward the ground reflection
	if (kind > 0.5 && kind < 1.5 && !window) {
		vec3 rw2 = (INV_VIEW_MATRIX * vec4(reflect(-VIEW, NORMAL), 0.0)).xyz;
		float ndv2 = clamp(dot(NORMAL, VIEW), 0.0, 1.0);
		float fc = fc0 + (1.0 - fc0) * pow(1.0 - ndv2, 5.0);
		vec3 sk = mix(glass_hor, glass_top, smoothstep(0.0, 0.75, rw2.y));
		sk = mix(glass_gnd, sk, smoothstep(-0.5, 0.1, rw2.y));
		float s2 = rw2.x * 0.8 + rw2.z * 0.6;
		sk += glass_hor * (smoothstep(0.06, 0.03, abs(s2 - 0.18)) * 0.35) * smoothstep(-0.3, 0.3, rw2.y);
		// a broad soft-box of sky straight overhead (what a photographer's car shot has across the roof and bonnet)
		// and a thin bright horizon line where the panels turn down - the lacquer reads as deep, glossy paint
		float zen = smoothstep(0.82, 0.97, rw2.y);
		sk += glass_top * zen * 0.9;
		sk += glass_hor * smoothstep(0.035, 0.0, abs(rw2.y - 0.06)) * 0.6;
		glass_refl += sk * fc * 0.95;
		albedo *= 1.0 - fc * 0.55;
	}
	// there), so the rounded shape reads even from the race camera
	albedo *= mix(0.68, 1.0, smoothstep(0.22, 0.8, v_op.y)) * mix(0.85, 1.0, smoothstep(-0.2, 0.4, v_on.y));
	if (burnt > 0.0 && kind < 1.5) {
		// a burnt-out shell: the paint burnt off to dull charcoal grey-black, flaking grey-white ash on the top
		// surfaces, orange-brown rust blooming on the panels where the metal got hottest, blistered paint left
		// only round the far ends
		vec3 q = v_op;
		float n1 = vnoise(q * 5.5) * 0.6 + vnoise(q * 13.0) * 0.4;
		float n2 = vnoise(q * 8.5 + 7.1) * 0.6 + vnoise(q * 21.0 + 3.3) * 0.4;
		float n3 = vnoise(q * 45.0 + 1.7);
		float hot = clamp(1.0 - abs(v_op.x) / max(half_l, 0.5), 0.0, 1.0);
		float up = smoothstep(0.3, 0.9, normalize(v_on).y);
		float low = 1.0 - smoothstep(0.25, 0.75, v_op.y / max(top_y, 0.5));
		vec3 bc = vec3(0.17, 0.155, 0.14) * (0.8 + 0.4 * n3);                                          // heat-blued, oxidised bare steel
		bc = mix(bc, vec3(0.27, 0.15, 0.085) * (0.85 + 0.3 * n3), smoothstep(0.48, 0.74, n1) * 0.7); // rust
		bc = mix(bc, vec3(0.44, 0.43, 0.41) * (0.85 + 0.25 * n3), smoothstep(0.55, 0.82, n2) * (0.15 + 0.6 * up));   // white ash
		bc = mix(bc, vec3(0.03), clamp(smoothstep(0.45, 0.8, 1.0 - n2) * (0.45 + 0.55 * low), 0.0, 0.92));          // soot
		vec3 g0 = vec3(dot(albedo, vec3(0.3, 0.59, 0.11)));
		vec3 ghost = mix(g0, albedo, 0.45) * 0.4 * (0.8 + 0.3 * n3);                                  // blistered paint at the very ends
		bc = mix(bc, ghost, smoothstep(0.85, 1.0, 1.0 - hot) * smoothstep(0.45, 0.7, n2) * 0.4);
		if (kind < 0.5) bc = vec3(0.04, 0.04, 0.04) * (0.8 + 0.4 * n3);           // rubber and plastic trim: melted black
		albedo = mix(albedo, bc, burnt);
		glass_refl *= 1.0 - burnt;
		rough = mix(rough, 0.92, burnt); metal = mix(metal, 0.0, burnt);
	}
	// the inside of the shell (seen through a missing bonnet or a blown-out window): bare dark metal, never paint
	if (!FRONT_FACING) {
		albedo = burnt > 0.0 ? vec3(0.03) : vec3(0.11, 0.11, 0.115) * (kind > 1.5 ? 0.0 : 1.0);
		glass_refl = vec3(0.0); rough = 0.9; metal = 0.0;
	}
	ALBEDO = albedo;
	// cartoon paint: mostly flat colour, only chrome stays truly metallic
	// matte finish: paint and rubber are flat; chrome trim keeps a soft sheen, glass a little shine
	bool chrome = metal > 0.8 && kind < 0.5;
	bool glassy = kind > 1.5;
	// realistic: glossy paint that picks up the sky and the sun, matte rubber and trim
	bool painted = kind > 0.5 && kind < 1.5;
	ROUGHNESS = chrome ? max(rough, 0.3) : (window ? 0.15 : (glassy ? rough : (painted ? 0.22 : 0.9)));
	if (burnt > 0.0 || !FRONT_FACING) ROUGHNESS = max(ROUGHNESS, rough);
	METALLIC = chrome ? metal * 0.85 : 0.0;
	SPECULAR = window ? 0.0 : (glassy ? 0.5 : (chrome ? 0.4 : (painted ? 0.5 : 0.06)));
	if (burnt > 0.5 || !FRONT_FACING) SPECULAR = 0.08;
	EMISSION = glass_refl * glass_k;
	if (v_def > 0.01) {
		vec3 fn = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
		if (dot(fn, NORMAL) < 0.0) fn = -fn;
		NORMAL = normalize(mix(NORMAL, fn, v_def));
	}
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	// soft wrap diffuse (rounded panels shade smoothly), the shade side filled with a little sky blue
	float b = clamp((ndl + 0.2) / 1.2, 0.0, 1.0);
	// shadow maps alias badly on panels lit at a grazing angle (the car's flat sides under a high sun turned into a
	// saw-toothed dark band), so shadows fade out there
	float att = mix(1.0, ATTENUATION, smoothstep(0.22, 0.45, ndl) * (ROUGHNESS < 0.2 ? 0.3 : 1.0));   // glass: only a hint of shadow (the roof's shadow on the screen aliased into a saw-tooth)
	vec3 lc = LIGHT_COLOR * att / PI;
	DIFFUSE_LIGHT += lc * mix(shade_tint * 0.18, vec3(1.0), b * b * (3.0 - 2.0 * b));
	vec3 H = normalize(VIEW + LIGHT);
	bool win = ROUGHNESS < 0.2;
	if (win) {
		// windows: a small, tight glint (a flat screen catching the sun must not turn white all over)
		float sp = smoothstep(0.985, 0.998, dot(NORMAL, H)) * 0.39 * smoothstep(0.0, 0.2, ndl);
		SPECULAR_LIGHT += lc * sp * 1.1;
	} else {
		// paint, chrome, rubber: a GGX highlight (sharp on the lacquer, broad and faint on the tyres)
		float ndh = max(dot(NORMAL, H), 0.0);
		float r = clamp(ROUGHNESS, 0.12, 1.0); float a2 = r * r * r * r;
		float dd = ndh * ndh * (a2 - 1.0) + 1.0;
		float D = a2 / (PI * dd * dd);
		float vdh = max(dot(VIEW, H), 0.0);
		float F = 0.04 + 0.96 * pow(1.0 - vdh, 5.0);
		float k = ROUGHNESS > 0.8 ? 0.15 : 1.0;
		SPECULAR_LIGHT += LIGHT_COLOR * att * min(D, 60.0) * F * 0.25 * k * max(ndl, 0.0);
	}
	// rim light on the lit side of the silhouette
	float rim = smoothstep(0.45, 0.85, 1.0 - max(dot(NORMAL, VIEW), 0.0)) * smoothstep(-0.1, 0.4, ndl);
	DIFFUSE_LIGHT += lc * rim * 0.2;
}
