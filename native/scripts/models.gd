class_name Models
## Scenery models built in Blender (tools/blender/build_models.py): soft metaball foliage, bevelled and subdivided
## shapes, ambient occlusion baked into the vertex colours. Stored as tiny raw files (models/<name>.bin) and read
## straight into mesh arrays - no import step.

static var _cache := {}

## the model's mesh arrays (Mesh.ARRAY_* layout), or an empty array if there is no such model
static func arrays(name: String) -> Array:
	if _cache.has(name): return _cache[name]
	var path := "res://models/%s.bin" % name
	var out := []
	if FileAccess.file_exists(path):
		var f := FileAccess.open(path, FileAccess.READ)
		var magic := f.get_32() if f != null else 0
		if magic == 0x534C4D31 or magic == 0x534C4D32:
			var nv := f.get_32(); var ni := f.get_32()
			var P := f.get_buffer(nv * 12).to_float32_array(); var N := f.get_buffer(nv * 12).to_float32_array()
			var C := f.get_buffer(nv * 16).to_float32_array()
			# SLM2 (cars): UV = roughness/metalness (or decal UVs), UV2.x = material kind
			var UV := PackedFloat32Array(); var UV2 := PackedFloat32Array()
			if magic == 0x534C4D32: UV = f.get_buffer(nv * 8).to_float32_array(); UV2 = f.get_buffer(nv * 8).to_float32_array()
			var I := f.get_buffer(ni * 4).to_int32_array()
			var V := PackedVector3Array(); V.resize(nv); var Nn := PackedVector3Array(); Nn.resize(nv); var Cc := PackedColorArray(); Cc.resize(nv)
			for i in nv:
				V[i] = Vector3(P[i * 3], P[i * 3 + 1], P[i * 3 + 2]); Nn[i] = Vector3(N[i * 3], N[i * 3 + 1], N[i * 3 + 2])
				Cc[i] = Color(C[i * 4], C[i * 4 + 1], C[i * 4 + 2], C[i * 4 + 3])
			out.resize(Mesh.ARRAY_MAX)
			out[Mesh.ARRAY_VERTEX] = V; out[Mesh.ARRAY_NORMAL] = Nn; out[Mesh.ARRAY_COLOR] = Cc; out[Mesh.ARRAY_INDEX] = I
			if magic == 0x534C4D32:
				var u1 := PackedVector2Array(); u1.resize(nv); var u2 := PackedVector2Array(); u2.resize(nv)
				for i in nv: u1[i] = Vector2(UV[i * 2], UV[i * 2 + 1]); u2[i] = Vector2(UV2[i * 2], UV2[i * 2 + 1])
				out[Mesh.ARRAY_TEX_UV] = u1; out[Mesh.ARRAY_TEX_UV2] = u2
	_cache[name] = out
	return out

## the first of the names that exists (e.g. "rock_desert", then "rock_default", then "rock")
static func pick(names: Array) -> Array:
	for n in names:
		var a := arrays(n)
		if not a.is_empty(): return a
	return []

static func mesh(name: String) -> ArrayMesh:
	var a := arrays(name)
	if a.is_empty(): return null
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
	return m

## a car built in Blender (tools/blender/build_cars.py): its meshes, part pivots and the panel lines, or {} if none
static func car(id: String) -> Dictionary:
	var dir := "res://models/car_%s/" % id
	if not FileAccess.file_exists(dir + "meta.json"): return {}
	var meta = JSON.parse_string(FileAccess.get_file_as_string(dir + "meta.json"))
	if meta == null: return {}
	var out := { "meta": meta, "body": mesh("car_%s/body" % id), "parts": {}, "home": {}, "lamps": {},
		"decal": mesh("car_%s/decal" % id), "banner": mesh("car_%s/banner" % id) }
	for k in ["bonnet", "bumperF", "bumperR", "spoiler", "mirrorL", "mirrorR", "lightFL", "lightFR"]:
		var m := mesh("car_%s/%s" % [id, k])
		if m: out.parts[k] = m
	for k in ["lightFL", "lightFR", "lightRL", "lightRR"]:
		var m := mesh("car_%s/lamp_%s" % [id, k])
		if m: out.lamps[k] = m
	for k in meta.pivots:
		var p: Array = meta.pivots[k]; out.home[k] = Vector3(p[0], p[1], p[2])
	return out
