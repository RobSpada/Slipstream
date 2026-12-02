shader_type spatial;
render_mode cull_disabled;
// Car paint / glass / chrome / trim / rubber in one material (per-vertex roughness+metalness+kind), with damage:
// dented geometry (dent.gdshaderinc), faceted crumple shading, scratches through primer to bare metal, cracked and
// shattered glass.
#include "res://shaders/dent.gdshaderinc"

uniform vec3 paint : source_color = vec3(0.78, 0.04, 0.86);
uniform float glass_dmg = 0.0;
// cel shading: hard light bands, a cool tinted shadow, a crisp highlight and a rim
uniform vec3 shade_tint : source_color = vec3(0.62, 0.58, 0.86);
uniform sampler2D scr_tex : hint_default_black, repeat_enable, filter_linear_mipmap;
uniform sampler2D crk_tex : hint_default_black, repeat_enable, filter_linear_mipmap;

varying vec3 v_op;
varying vec3 v_on;
varying float v_dmg;
varying float v_def;

void vertex() {
	vec3 base = VERTEX + part_off;
	float sc = 0.0;
	vec3 d = dent_apply(base, sc);
	VERTEX += d;
	v_op = base; v_on = NORMAL; v_dmg = min(sc, 1.0); v_def = clamp(length(d) * 22.0, 0.0, 1.0);
}

void fragment() {
	vec3 albedo = COLOR.rgb;
	float kind = UV2.x;
	float rough = UV.x;
	float metal = UV.y;
	if (kind > 0.5 && kind < 1.5) albedo *= paint;
	vec3 bw = pow(abs(normalize(v_on)), vec3(4.0));
	bw /= (bw.x + bw.y + bw.z + 1e-4);
	if (kind > 1.5) {
		float a = clamp(max(smoothstep(0.3, 0.95, v_dmg), kind > 2.5 ? glass_dmg : 0.0), 0.0, 1.0);
		if (a > 0.02) {
			vec3 p = v_op * 1.6;
			float c = texture(crk_tex, p.zy).r * bw.x + texture(crk_tex, p.xz).r * bw.y + texture(crk_tex, p.xy).r * bw.z;
			float ln = smoothstep(1.0 - a, 1.05 - a, c);
			float craze = smoothstep(0.7, 1.0, a);
			albedo = mix(albedo, vec3(0.7, 0.75, 0.8), max(ln * 0.9, craze * 0.4));
			rough = mix(rough, 0.55, max(ln, craze * 0.8));
			if (a > 0.93 && c < (a - 0.93) * 9.0) discard;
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
	ALBEDO = albedo;
	// cartoon paint: mostly flat colour, only chrome stays truly metallic
	// matte finish: paint and rubber are flat; chrome trim keeps a soft sheen, glass a little shine
	bool chrome = metal > 0.8 && kind < 0.5;
	bool glassy = kind > 1.5;
	ROUGHNESS = chrome ? max(rough, 0.45) : (glassy ? rough : 0.95);
	METALLIC = chrome ? metal * 0.8 : 0.0;
	SPECULAR = glassy ? 0.4 : (chrome ? 0.3 : 0.04);
	if (v_def > 0.01) {
		vec3 fn = normalize(cross(dFdx(VERTEX), dFdy(VERTEX)));
		if (dot(fn, NORMAL) < 0.0) fn = -fn;
		NORMAL = normalize(mix(NORMAL, fn, v_def));
	}
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
	// three tones: shadow / mid / lit, with a thin soft edge so the bands don't shimmer
	float b = smoothstep(-0.02, 0.04, ndl) * 0.45 + smoothstep(0.42, 0.48, ndl) * 0.55;
	vec3 lc = LIGHT_COLOR * ATTENUATION / PI;
	DIFFUSE_LIGHT += lc * mix(shade_tint * 0.42, vec3(0.9), b);
	// crisp cartoon highlight
	vec3 H = normalize(VIEW + LIGHT);
	// highlight only on glass and chrome (paint and tyres are matte)
	float sp = smoothstep(0.955, 0.965, dot(NORMAL, H)) * max(0.0, 0.8 - ROUGHNESS) * step(0.0, ndl);
	SPECULAR_LIGHT += lc * sp * 1.6;
	// rim light on the lit side of the silhouette
	float rim = smoothstep(0.6, 0.66, 1.0 - max(dot(NORMAL, VIEW), 0.0)) * smoothstep(0.0, 0.2, ndl);
	DIFFUSE_LIGHT += lc * rim * 0.45;
}
