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
uniform float half_l = 2.1;
uniform float top_y = 1.3;
uniform vec3 chrome_tint : source_color = vec3(1.0);
uniform float glass_dmg = 0.0;
uniform float paint_sat = 1.0;
// panel lines (Blender cars): drawn on the paint, never floating. doors: x of the three shut lines + belt height;
// bonnet / boot: rear-or-front edge x, far end x, edge |z|; bumpers: seam x front, rear, seam height, sill height
uniform vec4 pl_doors = vec4(0.0); uniform vec4 pl_bon = vec4(0.0); uniform vec4 pl_boot = vec4(0.0); uniform vec4 pl_bump = vec4(0.0);
// cel shading: hard light bands, a cool tinted shadow, a crisp highlight and a rim
uniform vec3 shade_tint : source_color = vec3(0.62, 0.58, 0.86);
uniform sampler2D scr_tex : hint_default_black, repeat_enable, filter_linear_mipmap;
uniform sampler2D crk_tex : hint_default_black, repeat_enable, filter_linear_mipmap;

// what car windows reflect (set per race from the sky): zenith, horizon, ground, and overall strength
global uniform vec3 glass_top;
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

void fragment() {
	vec3 albedo = COLOR.rgb;
	float kind = UV2.x;
	float rough = UV.x;
	float metal = UV.y;
	if (kind > 0.5 && kind < 1.5) albedo *= mix(paint, paint2, liv_mask(v_op, normalize(v_on)));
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
		albedo = mix(albedo, albedo * 0.3, l * 0.8);
	}
	if (kind < 0.5 && metal > 0.8) albedo *= chrome_tint;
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
	if (kind > 1.5) {
		float a = clamp(max(smoothstep(0.3, 0.95, v_dmg), kind > 2.5 ? glass_dmg : 0.0), 0.0, 1.0);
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
	// there), so the rounded shape reads even from the race camera
	albedo *= mix(0.68, 1.0, smoothstep(0.22, 0.8, v_op.y)) * mix(0.85, 1.0, smoothstep(-0.2, 0.4, v_on.y));
	ALBEDO = albedo;
	// cartoon paint: mostly flat colour, only chrome stays truly metallic
	// matte finish: paint and rubber are flat; chrome trim keeps a soft sheen, glass a little shine
	bool chrome = metal > 0.8 && kind < 0.5;
	bool glassy = kind > 1.5;
	// realistic: glossy paint that picks up the sky and the sun, matte rubber and trim
	bool painted = kind > 0.5 && kind < 1.5;
	ROUGHNESS = chrome ? max(rough, 0.35) : (window ? 0.15 : (glassy ? rough : (painted ? 0.38 : 0.9)));
	METALLIC = chrome ? metal * 0.85 : 0.0;
	SPECULAR = window ? 0.0 : (glassy ? 0.5 : (chrome ? 0.4 : (painted ? 0.5 : 0.06)));
	EMISSION = glass_refl * glass_k;
	if (v_def > 0.01) {
		vec3 fn = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
		if (dot(fn, NORMAL) < 0.0) fn = -fn;
		NORMAL = normalize(mix(NORMAL, fn, v_def));
	}
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	// soft, rounded shading: one long smooth gradient from shade to light (no hard cartoon bands)
	float b = smoothstep(-0.35, 0.75, ndl);
	// shadow maps alias badly on panels lit at a grazing angle (the car's flat sides under a high sun turned into a
	// saw-toothed dark band), so shadows fade out there; the toon band already darkens those faces
	float att = mix(1.0, ATTENUATION, smoothstep(0.22, 0.45, ndl) * (ROUGHNESS < 0.2 ? 0.3 : 1.0));   // glass: only a hint of shadow (the roof's shadow on the screen aliased into a saw-tooth)
	vec3 lc = LIGHT_COLOR * att / PI;
	DIFFUSE_LIGHT += lc * mix(shade_tint * 0.42, vec3(0.9), b);
	// crisp cartoon highlight
	vec3 H = normalize(VIEW + LIGHT);
	// highlight only on glass and chrome (paint and tyres are matte)
	// windows (roughness 0.15) get a small, tight glint: a flat screen catching the sun must not turn white all over
	bool win = ROUGHNESS < 0.2;
	float sp = smoothstep(win ? 0.985 : 0.88, win ? 0.998 : 0.99, dot(NORMAL, H)) * max(0.0, 0.8 - ROUGHNESS) * (win ? 0.6 : 1.0) * smoothstep(0.0, 0.2, ndl);
	SPECULAR_LIGHT += lc * sp * 1.1;
	// rim light on the lit side of the silhouette
	float rim = smoothstep(0.45, 0.85, 1.0 - max(dot(NORMAL, VIEW), 0.0)) * smoothstep(-0.1, 0.4, ndl);
	DIFFUSE_LIGHT += lc * rim * 0.35;
}
