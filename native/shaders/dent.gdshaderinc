// Sheet-metal damage evaluated on the GPU. Every impact is stored as one "dent" (position, depth, radius, push
// direction, paint-scuff strength, seed) in car space; vertices are pushed back as a stiff plate with the excess
// length buckling into sharp folds, plus small crumple facets. Parts pass their mounting offset so their dents line
// up with the body's.
uniform int dent_n = 0;
uniform vec4 dA[32];   // x, z, depth, radius
uniform vec4 dB[32];   // push dir x, push dir z, scuff, seed
uniform vec3 part_off = vec3(0.0);
uniform int part_hide = 0;   // merged body: parts (bit = UV2.y - 1) now drawn on their own, collapsed out of it
uniform float buckle = 0.7;
uniform float half_w = 0.86;

float dh(vec3 p, float s) { return fract(sin(dot(p, vec3(127.1, 311.7, 74.7)) + s) * 43758.5453); }

vec3 dent_apply(vec3 base, inout float scuff) {
	vec3 d = vec3(0.0);
	for (int k = 0; k < 32; k++) {
		if (k >= dent_n) break;
		vec4 a = dA[k]; vec4 b = dB[k];
		float dist = length(base.xz - a.xy);
		if (dist >= a.w) continue;
		float q = dist / a.w;
		float plate = clamp((1.0 - q) / 0.45, 0.0, 1.0);
		float y = base.y;
		float hf = clamp(1.1 - abs(y - 0.5) * 0.8, 0.3, 1.1);
		float f = plate * hf;
		float hs = clamp(1.3 - abs(y - 0.48) * 1.5, 0.12, 1.0);
		scuff += b.z * 0.75 * plate * plate * hs * (0.8 + 0.4 * dh(base, b.w + 3.0));
		float depth = a.z;
		if (depth <= 0.0) continue;
		float ux = b.x, uz = b.y, axial = abs(ux);
		float lam = 0.17 + mod(b.w, 7.0) * 0.006;
		float u = (base.x - a.x) * ux + (base.z - a.y) * uz;
		float tri = 1.0 - abs(2.0 * fract(u / lam) - 1.0);
		vec3 o = vec3(ux * depth * f, 0.0, uz * depth * f);
		if (y > 0.62 && axial > 0.35) o.y += depth * buckle * 0.45 * axial * plate * (0.2 + 0.8 * tri) * (0.85 + 0.3 * dh(base, b.w));
		else o.y -= depth * f * 0.06;
		if (axial > 0.45 && abs(base.z) > half_w * 0.7 && y < 0.98) o.z += sign(base.z) * depth * 0.32 * f * (tri * 2.0 - 1.0);
		if (axial < 0.45 && abs(base.z) > half_w * 0.7) o.x += depth * 0.18 * f * (tri * 2.0 - 1.0) * (ux >= 0.0 ? 1.0 : -1.0);
		float jit = depth * f * 0.035;
		o += (vec3(dh(base, b.w), dh(base, b.w + 1.0) * 0.6, dh(base, b.w + 2.0)) - vec3(0.5, 0.3, 0.5)) * jit;
		d += o;
	}
	float m = length(d.xz);
	if (m > 0.38) d.xz *= 0.38 / m;
	d.y = clamp(d.y, -0.1, 0.12);
	return d;
}
