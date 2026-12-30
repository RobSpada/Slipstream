shader_type spatial;
render_mode unshaded, blend_add, depth_draw_never, cull_disabled, shadows_disabled, fog_disabled, skip_vertex_transform;
// A car's whole light rig in one draw: headlamp and tail-lamp glows (camera-facing) and the headlight pools on the
// road. UV2.x of each vertex = group * 4 + the glow corner's x offset (normals are stored compressed and vertex
// colours may be colour-converted, so neither can carry an id); the car switches the lights with the uniforms below.
// 0/1 = head glow left/right, 2/3 = tail glow left/right, 4/5 = beam pool left/right,
// 6/7 = tail-lamp reflection streak on a wet road left/right (lies flat, always runs down the screen)
uniform sampler2D tex : source_color, filter_linear_mipmap;
uniform sampler2D tex2 : source_color, filter_linear_mipmap;   // reflection streak
// (all vec4: mixing vec2 and vec4 uniforms here read back shifted values on some GL drivers)
uniform vec4 head = vec4(0.0);      // alpha per side (0 = off) in x, y
uniform vec4 tail = vec4(0.0);      // alpha L, R, size L, R
uniform vec4 beam = vec4(0.0);      // on per side in x, y
uniform vec4 refl = vec4(0.0);      // reflection alpha per side in x, y
uniform vec4 refl_col = vec4(1.0, 0.15, 0.06, 1.0);
uniform vec4 head_col = vec4(1.0, 0.95, 0.85, 1.0);
uniform vec4 tail_col = vec4(1.0, 0.12, 0.06, 1.0);
uniform vec4 beam_col = vec4(1.0, 0.93, 0.78, 0.5);
// banked turns: the track is a bowl that curves up ahead of the car, so the pools bend up with it (x = rise per
// metre squared, y = where the pools start, in the car's frame, z = a lift clear of the faceted banking) instead of
// running into the tarmac
uniform vec4 bend = vec4(0.0);

varying vec4 v_col;
varying float v_refl;

void vertex() {
	int g = int(floor(UV2.x / 4.0 + 0.5));
	vec2 corner = vec2(UV2.x - float(g) * 4.0, UV2.y);
	float gf = float(g);
	float r = mod(gf, 2.0);                                  // 0 = left, 1 = right
	float isH = 1.0 - step(1.5, gf), isR = step(5.5, gf), isB = step(3.5, gf) - isR, isT = 1.0 - isH - isB - isR;
	float on = isH * mix(head.x, head.y, r) + isT * mix(tail.x, tail.y, r) + isB * mix(beam.x, beam.y, r) + isR * mix(refl.x, refl.y, r);
	float sz = mix(1.0, mix(tail.z, tail.w, r), isT);
	vec3 col = head_col.rgb * isH + tail_col.rgb * isT + beam_col.rgb * isB + refl_col.rgb * isR;
	v_refl = isR;
	float a = on * mix(1.0, beam_col.a * COLOR.a, isB);
	v_col = vec4(col, a);
	vec3 lv = VERTEX;
	if (isB > 0.5) { float d = max(lv.x - bend.y, 0.0); lv.y += bend.x * d * d + bend.z * smoothstep(0.0, 3.0, d); }
	vec4 wp = MODEL_MATRIX * vec4(lv, 1.0);
	if (isR > 0.5) {
		// reflection: flat on the road, along the world's z axis whichever way the car points
		wp.xyz = vec3(wp.x + corner.x, 0.04, wp.z + corner.y);
	} else if (isB < 0.5) {
		// glow: a quad facing the camera, offset to its corner in metres
		wp.xyz += INV_VIEW_MATRIX[0].xyz * corner.x * sz + INV_VIEW_MATRIX[1].xyz * corner.y * sz;
	}
	VERTEX = (VIEW_MATRIX * wp).xyz;
	if (on <= 0.0) VERTEX = vec3(0.0, 0.0, 10.0);   // off: collapse behind the camera, nothing is drawn
}

void fragment() {
	vec4 t = v_refl > 0.5 ? texture(tex2, UV) : texture(tex, UV);
	ALBEDO = t.rgb * v_col.rgb;
	ALPHA = t.a * v_col.a;
}
