class_name Geo
extends RefCounted
## Triangle-soup primitives (same parameterisation as three.js so the car ports 1:1) and a builder that turns
## tagged, coloured triangles into one ArrayMesh with crease-aware smooth normals.
## Per-vertex material channels: UV = (roughness, metalness), UV2.x = kind (0 generic, 1 paint, 2 glass, 3 windscreen).

const TAG_RM := { "p": [0.2, 0.1, 1], "t": [0.55, 0.0, 0], "g": [0.04, 0.35, 2], "w": [0.04, 0.35, 3], "c": [0.16, 1.0, 0],
	"r": [0.88, 0.0, 0], "m": [0.45, 0.6, 0], "s": [0.28, 0.35, 0], "k": [0.24, 0.36, 0] }   # k: wheel face (takes the rim colour)

static func M(x := 0.0, y := 0.0, z := 0.0, rx := 0.0, ry := 0.0, rz := 0.0, sx := 1.0, sy := 1.0, sz := 1.0) -> Transform3D:
	var b := Basis(Vector3.RIGHT, rx) * Basis(Vector3.UP, ry) * Basis(Vector3(0, 0, 1), rz) * Basis.from_scale(Vector3(sx, sy, sz))
	return Transform3D(b, Vector3(x, y, z))

static func xform(tris: PackedVector3Array, t: Transform3D) -> PackedVector3Array:
	var o := PackedVector3Array(); o.resize(tris.size())
	for i in tris.size(): o[i] = t * tris[i]
	return o

static func _grid_tris(grid: Array, nu: int, nv: int, out: PackedVector3Array, order_abd := true) -> void:
	for j in range(1, nv + 1):
		for i in range(1, nu + 1):
			var a: Vector3 = grid[j][i - 1]; var b: Vector3 = grid[j - 1][i - 1]; var c: Vector3 = grid[j - 1][i]; var d: Vector3 = grid[j][i]
			out.append(a); out.append(b); out.append(d); out.append(b); out.append(c); out.append(d)

## a box with softly rounded edges and corners (radius r), smooth-shaded: each face is a small grid pushed out
## from an inner box, so the edges roll over instead of meeting at a hard corner. n = grid steps per face.
static func rounded_box_mesh(size: Vector3, r: float, n := 4) -> ArrayMesh:
	var hs := size * 0.5
	if r < 0.0: r = minf(0.35, minf(size.x, minf(size.y, size.z)) * 0.28)   # default: a generous soft rounding
	r = minf(r, minf(hs.x, minf(hs.y, hs.z)) * 0.95); var inner := hs - Vector3(r, r, r)
	var V := PackedVector3Array(); var Nn := PackedVector3Array(); var I := PackedInt32Array()
	var faces := [[Vector3.RIGHT, Vector3.UP, Vector3.BACK], [Vector3.LEFT, Vector3.UP, Vector3.FORWARD], [Vector3.UP, Vector3.BACK, Vector3.RIGHT],
		[Vector3.DOWN, Vector3.FORWARD, Vector3.RIGHT], [Vector3.BACK, Vector3.UP, Vector3.LEFT], [Vector3.FORWARD, Vector3.UP, Vector3.RIGHT]]
	for f in faces:
		var nrm: Vector3 = f[0]; var ua: Vector3 = f[1]; var va: Vector3 = f[2]
		var base := V.size()
		for j in n + 1:
			for i in n + 1:
				# grid points bunched toward the edges, where the rounding happens
				var su := sin((float(i) / n - 0.5) * PI) ; var sv := sin((float(j) / n - 0.5) * PI)
				var p: Vector3 = nrm * hs + va * su * hs + ua * sv * hs
				var c := p.clamp(-inner, inner)
				var d := (p - c); var nn := d.normalized() if d.length_squared() > 1e-9 else nrm
				V.append(c + nn * r); Nn.append(nn)
		for j in n:
			for i in n:
				var a := base + j * (n + 1) + i
				I.append_array([a, a + 1, a + n + 2, a, a + n + 2, a + n + 1])
	# wind the triangles so the face normals point outward (Godot: clockwise front faces)
	for t in range(0, I.size(), 3):
		var fnv := (V[I[t + 1]] - V[I[t]]).cross(V[I[t + 2]] - V[I[t]])
		if fnv.dot(Nn[I[t]]) > 0.0: var tmp := I[t + 1]; I[t + 1] = I[t + 2]; I[t + 2] = tmp
	var arr := []; arr.resize(Mesh.ARRAY_MAX); arr[Mesh.ARRAY_VERTEX] = V; arr[Mesh.ARRAY_NORMAL] = Nn; arr[Mesh.ARRAY_INDEX] = I
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

## the rounded box as plain triangles (same winding as box()), for the Builder; the radius defaults to a soft
## bevel scaled to the box (up to 12 cm)
static var _rb_cache := {}
static func rbox(w: float, h: float, d: float, r := -1.0) -> PackedVector3Array:
	if r < 0.0: r = minf(0.35, minf(w, minf(h, d)) * 0.28)   # soft look: a generous rounding
	var key := Vector4(w, h, d, r)
	if _rb_cache.has(key): return _rb_cache[key]
	var a: Array = rounded_box_mesh(Vector3(w, h, d), r, 3).surface_get_arrays(0)
	var V: PackedVector3Array = a[Mesh.ARRAY_VERTEX]; var I: PackedInt32Array = a[Mesh.ARRAY_INDEX]
	var o := PackedVector3Array()
	for t in range(0, I.size(), 3): o.append(V[I[t]]); o.append(V[I[t + 2]]); o.append(V[I[t + 1]])
	_rb_cache[key] = o
	return o

static func box(w: float, h: float, d: float) -> PackedVector3Array:
	var x := w / 2; var y := h / 2; var z := d / 2
	var v := [Vector3(-x, -y, -z), Vector3(x, -y, -z), Vector3(x, y, -z), Vector3(-x, y, -z), Vector3(-x, -y, z), Vector3(x, -y, z), Vector3(x, y, z), Vector3(-x, y, z)]
	var f := [[4, 5, 6, 7], [1, 0, 3, 2], [5, 1, 2, 6], [0, 4, 7, 3], [7, 6, 2, 3], [0, 1, 5, 4]]
	var o := PackedVector3Array()
	for q in f:
		o.append(v[q[0]]); o.append(v[q[1]]); o.append(v[q[2]]); o.append(v[q[0]]); o.append(v[q[2]]); o.append(v[q[3]])
	return o

static func cylinder(rt: float, rb: float, h: float, seg: int, open := false, t0 := 0.0, tl := TAU) -> PackedVector3Array:
	var o := PackedVector3Array(); var hh := h / 2
	for i in seg:
		var a0 := t0 + tl * i / seg; var a1 := t0 + tl * (i + 1) / seg
		var T0 := Vector3(rt * sin(a0), hh, rt * cos(a0)); var T1 := Vector3(rt * sin(a1), hh, rt * cos(a1))
		var B0 := Vector3(rb * sin(a0), -hh, rb * cos(a0)); var B1 := Vector3(rb * sin(a1), -hh, rb * cos(a1))
		o.append(T0); o.append(B0); o.append(T1); o.append(B0); o.append(B1); o.append(T1)
		if not open:
			if rt > 0: o.append(T0); o.append(T1); o.append(Vector3(0, hh, 0))
			if rb > 0: o.append(B1); o.append(B0); o.append(Vector3(0, -hh, 0))
	return o

static func sphere(r: float, ws: int, hs: int, p0 := 0.0, pl := TAU, th0 := 0.0, thl := PI) -> PackedVector3Array:
	var g := []
	for iy in hs + 1:
		var row := []; var v := float(iy) / hs
		for ix in ws + 1:
			var u := float(ix) / ws
			row.append(Vector3(-r * cos(p0 + u * pl) * sin(th0 + v * thl), r * cos(th0 + v * thl), r * sin(p0 + u * pl) * sin(th0 + v * thl)))
		g.append(row)
	var o := PackedVector3Array()
	for iy in hs:
		for ix in ws:
			var a: Vector3 = g[iy][ix + 1]; var b: Vector3 = g[iy][ix]; var c: Vector3 = g[iy + 1][ix]; var d: Vector3 = g[iy + 1][ix + 1]
			if iy != 0 or th0 > 0: o.append(a); o.append(b); o.append(d)
			if iy != hs - 1 or th0 + thl < PI - 1e-6: o.append(b); o.append(c); o.append(d)
	return o

static func torus(R: float, r: float, rs: int, ts: int, arc := TAU) -> PackedVector3Array:
	var g := []
	for j in rs + 1:
		var row := []
		for i in ts + 1:
			var u := float(i) / ts * arc; var v := float(j) / rs * TAU
			row.append(Vector3((R + r * cos(v)) * cos(u), (R + r * cos(v)) * sin(u), r * sin(v)))
		g.append(row)
	var o := PackedVector3Array()
	_grid_tris(g, ts, rs, o)
	return o

static func lathe(pts: Array, seg: int) -> PackedVector3Array:
	var g := []
	for i in seg + 1:
		var phi := TAU * i / seg; var row := []
		for p in pts: row.append(Vector3(p.x * sin(phi), p.y, p.x * cos(phi)))
		g.append(row)
	var o := PackedVector3Array()
	for i in seg:
		for j in pts.size() - 1:
			var a: Vector3 = g[i][j]; var b: Vector3 = g[i + 1][j]; var c: Vector3 = g[i + 1][j + 1]; var d: Vector3 = g[i][j + 1]
			o.append(a); o.append(b); o.append(d); o.append(c); o.append(d); o.append(b)
	return o

static func circle(r: float, seg: int) -> PackedVector3Array:
	var o := PackedVector3Array()
	for i in seg:
		var a0 := TAU * i / seg; var a1 := TAU * (i + 1) / seg
		o.append(Vector3(r * cos(a0), r * sin(a0), 0)); o.append(Vector3(r * cos(a1), r * sin(a1), 0)); o.append(Vector3.ZERO)
	return o

## cylinder between two points (struts, shafts, pipes)
static func cyl_between(p0: Vector3, p1: Vector3, r0: float, r1 := -1.0, seg := 7) -> PackedVector3Array:
	if r1 < 0: r1 = r0
	var d := p1 - p0; var l := d.length()
	var g := cylinder(r1, r0, l, seg)
	var q := Quaternion(Vector3.UP, d.normalized()) if absf(d.normalized().dot(Vector3.UP)) < 0.9999 else (Quaternion.IDENTITY if d.y > 0 else Quaternion(Vector3.RIGHT, PI))
	return xform(g, Transform3D(Basis(q), (p0 + p1) * 0.5))

## coil spring wound around the segment p0 -> p1
static func coil(p0: Vector3, p1: Vector3, R: float, wire: float, turns: int) -> PackedVector3Array:
	var d := p1 - p0; var L := d.length(); var n := turns * 8; var rad := 4
	var g := []
	for i in n + 1:
		var t := float(i) / n; var th := t * turns * TAU
		var c := Vector3(cos(th) * R, t * L, sin(th) * R)
		var T := Vector3(-sin(th) * R * turns * TAU, L, cos(th) * R * turns * TAU).normalized()
		var Nn := Vector3(cos(th), 0, sin(th)); var Bn := T.cross(Nn).normalized(); Nn = Bn.cross(T)
		var row := []
		for k in rad + 1:
			var ph := TAU * k / rad
			row.append(c + (Nn * cos(ph) + Bn * sin(ph)) * wire)
		g.append(row)
	var o := PackedVector3Array()
	for i in range(1, n + 1):
		for k in range(1, rad + 1):
			var a: Vector3 = g[i][k - 1]; var b: Vector3 = g[i - 1][k - 1]; var c2: Vector3 = g[i - 1][k]; var dd: Vector3 = g[i][k]
			o.append(a); o.append(b); o.append(dd); o.append(b); o.append(c2); o.append(dd)
	var dn := d.normalized()
	var q := Quaternion(Vector3.UP, dn) if absf(dn.dot(Vector3.UP)) < 0.9999 else Quaternion.IDENTITY
	return xform(o, Transform3D(Basis(q), p0))

## loft closed rings of points (sections ordered by x) into a surface with end caps
static func loft(rings: Array) -> PackedVector3Array:
	var o := PackedVector3Array(); var K: int = rings[0].size()
	for s in rings.size() - 1:
		var A: Array = rings[s]; var Bn: Array = rings[s + 1]
		for k in K:
			var k1 := (k + 1) % K
			o.append(A[k]); o.append(Bn[k]); o.append(Bn[k1]); o.append(A[k]); o.append(Bn[k1]); o.append(A[k1])
	for e in [[rings[0], -1.0], [rings[rings.size() - 1], 1.0]]:
		var ring: Array = e[0]; var dir: float = e[1]; var c := Vector3.ZERO
		for p in ring: c += p / K
		for k in K:
			var p: Vector3 = ring[k]; var q: Vector3 = ring[(k + 1) % K]
			var nxv := (p.y - c.y) * (q.z - c.z) - (p.z - c.z) * (q.y - c.y)
			if nxv * dir >= 0: o.append(c); o.append(p); o.append(q)
			else: o.append(c); o.append(q); o.append(p)
	return o

## subdivide ring segments consistently across rings so lofts stay watertight
static func densify(rings: Array, step: float, skip: Callable, measure: Array = []) -> Array:
	var K: int = rings[0].size(); var nseg := []
	var src: Array = measure if measure.size() > 0 else rings
	for k in K:
		var mx := 0.0
		for R in src: mx = maxf(mx, (R[(k + 1) % K] as Vector3).distance_to(R[k]))
		nseg.append(1 if skip.call(k, K) else maxi(1, ceili(mx / step)))
	var out := []
	for R in rings:
		var o := []
		for k in K:
			var p: Vector3 = R[k]; var q: Vector3 = R[(k + 1) % K]
			for j in nseg[k]: o.append(p.lerp(q, float(j) / nseg[k]))
		out.append(o)
	return out

# ---------------- builder ----------------
class Builder:
	var pos := PackedVector3Array()
	var col := PackedColorArray()
	var rm := PackedVector2Array()
	var kind := PackedVector2Array()
	var uv := PackedVector2Array()
	var has_uv := false

	func add(tris: PackedVector3Array, color: Color, tag := "t", t := Transform3D.IDENTITY) -> Builder:
		var r: Array = Geo.TAG_RM.get(tag, Geo.TAG_RM.t)
		var c := color if tag != "p" else color   # paint vertices carry a shade multiplier; the hue comes from the material
		var lc := Color(c.r, c.g, c.b, 1.0)
		for p in tris:
			pos.append(t * p); col.append(lc); rm.append(Vector2(r[0], r[1])); kind.append(Vector2(r[2], 0))
		return self

	func add_uv(tris: PackedVector3Array, uvs: PackedVector2Array, color: Color, tag := "t") -> Builder:
		has_uv = true
		return add(tris, color, tag)

	func box(w: float, h: float, d: float, x: float, y: float, z: float, color: Color, tag := "t", rx := 0.0, ry := 0.0, rz := 0.0) -> Builder:
		return add(Geo.box(w, h, d), color, tag, Geo.M(x, y, z, rx, ry, rz))

	## pivot: subtract so the mesh's origin sits at its mounting point
	func build(pivot := Vector3.ZERO, crease := 40.0) -> ArrayMesh:
		var n := pos.size()
		var P := PackedVector3Array(); P.resize(n)
		for i in n: P[i] = pos[i] - pivot
		var N := Geo.smooth_normals(P, crease)
		# Godot treats clockwise as front-facing: flip each triangle (normals were computed from the original order)
		for f in range(0, n, 3):
			var t := P[f + 1]; P[f + 1] = P[f + 2]; P[f + 2] = t
			var tn := N[f + 1]; N[f + 1] = N[f + 2]; N[f + 2] = tn
			var tc := col[f + 1]; col[f + 1] = col[f + 2]; col[f + 2] = tc
			var tr := rm[f + 1]; rm[f + 1] = rm[f + 2]; rm[f + 2] = tr
			var tk := kind[f + 1]; kind[f + 1] = kind[f + 2]; kind[f + 2] = tk
		var arr := []; arr.resize(Mesh.ARRAY_MAX)
		arr[Mesh.ARRAY_VERTEX] = P; arr[Mesh.ARRAY_NORMAL] = N; arr[Mesh.ARRAY_COLOR] = col
		arr[Mesh.ARRAY_TEX_UV] = rm; arr[Mesh.ARRAY_TEX_UV2] = kind
		var m := ArrayMesh.new()
		m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, Geo.weld(arr))
		return m

## share identical vertices through an index buffer: the same triangles, but each corner is shaded once instead
## of once per triangle touching it (smooth panels share every vertex between ~6 triangles), so the GPU runs the
## vertex shader (dents and all) 3-5x less often. Only exact duplicates merge, so the look is unchanged.
static func weld(arr: Array) -> Array:
	var P: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var N: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
	var C = arr[Mesh.ARRAY_COLOR]; var U = arr[Mesh.ARRAY_TEX_UV]; var U2 = arr[Mesh.ARRAY_TEX_UV2]
	var n := P.size()
	var map := {}
	var P2 := PackedVector3Array(); var N2 := PackedVector3Array(); var C2 := PackedColorArray(); var Ua := PackedVector2Array(); var Ub := PackedVector2Array()
	var I := PackedInt32Array(); I.resize(n)
	for i in n:
		var key := [P[i], N[i], C[i] if C != null else null, U[i] if U != null else null, U2[i] if U2 != null else null]
		var j: int = map.get(key, -1)
		if j < 0:
			j = P2.size(); map[key] = j
			P2.append(P[i]); N2.append(N[i])
			if C != null: C2.append(C[i])
			if U != null: Ua.append(U[i])
			if U2 != null: Ub.append(U2[i])
		I[i] = j
	var out := []; out.resize(Mesh.ARRAY_MAX)
	out[Mesh.ARRAY_VERTEX] = P2; out[Mesh.ARRAY_NORMAL] = N2; out[Mesh.ARRAY_INDEX] = I
	if C != null: out[Mesh.ARRAY_COLOR] = C2
	if U != null: out[Mesh.ARRAY_TEX_UV] = Ua
	if U2 != null: out[Mesh.ARRAY_TEX_UV2] = Ub
	return out

## the plain triangle list of a surface (expands an index buffer)
static func unweld(a: Array) -> Array:
	var I = a[Mesh.ARRAY_INDEX]
	if I == null or (I as PackedInt32Array).is_empty(): return a
	var out := []; out.resize(Mesh.ARRAY_MAX)
	for k in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]:
		var src = a[k]
		if src == null: continue
		var dst = src.duplicate(); dst.resize(I.size())
		for i in I.size(): dst[i] = src[I[i]]
		out[k] = dst
	return out

## crease-aware smooth normals: coincident vertices share a normal only across soft edges
static func smooth_normals(P: PackedVector3Array, crease_deg: float) -> PackedVector3Array:
	var n := P.size()
	var fn := PackedVector3Array(); fn.resize(n)
	for f in range(0, n, 3):
		var nn := (P[f + 1] - P[f]).cross(P[f + 2] - P[f])
		nn = nn.normalized() if nn.length_squared() > 1e-20 else Vector3.UP
		fn[f] = nn; fn[f + 1] = nn; fn[f + 2] = nn
	var groups := {}
	for i in n:
		var p := P[i]
		var key := Vector3i(roundi(p.x * 500), roundi(p.y * 500), roundi(p.z * 500))
		if groups.has(key): (groups[key] as Array).append(i)
		else: groups[key] = [i]
	var out := PackedVector3Array(); out.resize(n)
	var ct := cos(deg_to_rad(crease_deg))
	for key in groups:
		var g: Array = groups[key]
		if g.size() == 1:
			out[g[0]] = fn[g[0]]; continue
		for i in g:
			var s := Vector3.ZERO; var fi := fn[i]
			for j in g:
				if fi.dot(fn[j]) > ct: s += fn[j]
			out[i] = s.normalized() if s.length_squared() > 0 else fi
	return out

## Outline shell for an inverted-hull ink line: same triangles, but every vertex gets the average normal of all
## vertices at that position (no hard edges), so pushing along it never opens cracks.
static func outline_mesh(src: ArrayMesh, panels_only := false) -> ArrayMesh:
	var a := Geo.unweld(src.surface_get_arrays(0))
	var P: PackedVector3Array = a[Mesh.ARRAY_VERTEX]; var N: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	if panels_only:
		# keep only paint and glass triangles: thin trim (antenna, wipers, handles) would turn into thick black sticks
		var K: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2]
		var P2 := PackedVector3Array(); var N1 := PackedVector3Array()
		for f in range(0, P.size(), 3):
			if K[f].x > 0.5:
				for o in 3: P2.append(P[f + o]); N1.append(N[f + o])
		P = P2; N = N1
	var acc := {}
	for i in P.size():
		var p := P[i]; var key := Vector3i(roundi(p.x * 400), roundi(p.y * 400), roundi(p.z * 400))
		acc[key] = acc.get(key, Vector3.ZERO) + N[i]
	var N2 := PackedVector3Array(); N2.resize(P.size())
	for i in P.size():
		var p := P[i]; var v: Vector3 = acc[Vector3i(roundi(p.x * 400), roundi(p.y * 400), roundi(p.z * 400))]
		N2[i] = v.normalized() if v.length_squared() > 1e-8 else N[i]
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = P; arr[Mesh.ARRAY_NORMAL] = N2
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	return m

## cuts a mesh into pieces: every triangle goes to the piece cell_of(centroid) names. Returns { key: ArrayMesh }.
static func split_cells(mesh: Mesh, cell_of: Callable) -> Dictionary:
	var parts := {}
	for si in mesh.get_surface_count():
		var a := unweld(mesh.surface_get_arrays(si))
		var V: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
		var keys := [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL, Mesh.ARRAY_COLOR, Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]
		for t in range(0, V.size() - 2, 3):
			var c: Variant = cell_of.call((V[t] + V[t + 1] + V[t + 2]) / 3.0)
			if not parts.has(c):
				var arr := []; arr.resize(Mesh.ARRAY_MAX)
				for k in keys:
					if a[k] != null: arr[k] = a[k].duplicate(); arr[k].resize(0)
				parts[c] = arr
			var dst: Array = parts[c]
			for k in keys:
				if a[k] == null: continue
				for j in 3: dst[k].append(a[k][t + j])
	var out := {}
	for c in parts:
		var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, parts[c]); out[c] = m
	return out
