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
		if f != null and f.get_32() == 0x534C4D31:
			var nv := f.get_32(); var ni := f.get_32()
			var P := f.get_buffer(nv * 12).to_float32_array(); var N := f.get_buffer(nv * 12).to_float32_array()
			var C := f.get_buffer(nv * 16).to_float32_array(); var I := f.get_buffer(ni * 4).to_int32_array()
			var V := PackedVector3Array(); V.resize(nv); var Nn := PackedVector3Array(); Nn.resize(nv); var Cc := PackedColorArray(); Cc.resize(nv)
			for i in nv:
				V[i] = Vector3(P[i * 3], P[i * 3 + 1], P[i * 3 + 2]); Nn[i] = Vector3(N[i * 3], N[i * 3 + 1], N[i * 3 + 2])
				Cc[i] = Color(C[i * 4], C[i * 4 + 1], C[i * 4 + 2], 1.0)
			out.resize(Mesh.ARRAY_MAX)
			out[Mesh.ARRAY_VERTEX] = V; out[Mesh.ARRAY_NORMAL] = Nn; out[Mesh.ARRAY_COLOR] = Cc; out[Mesh.ARRAY_INDEX] = I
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
