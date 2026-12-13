class_name Lod
## Distance LODs for the procedural car meshes. The simplified index lists are made once, offline, in the editor
## (tester --genlods, which has the mesh simplifier) and stored in models/lod_<key>.bin. At run time the same
## procedural mesh is rebuilt with those index lists attached, so the engine draws far-away cars with fewer
## triangles. If the car shape changes and the vertex count no longer matches, the file is ignored.

static func apply(mesh: ArrayMesh, key: String) -> ArrayMesh:
	var path := "res://models/lod_%s.bin" % key
	if mesh == null or not FileAccess.file_exists(path): return mesh
	var f := FileAccess.open(path, FileAccess.READ)
	var n := f.get_32(); var raw := f.get_buffer(f.get_length() - 4)
	var d: Variant = bytes_to_var(raw.decompress(n, FileAccess.COMPRESSION_ZSTD))
	if typeof(d) != TYPE_DICTIONARY or int(d.get("surfaces", -1)) != mesh.get_surface_count(): return mesh
	var out := ArrayMesh.new()
	for si in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(si)
		var S: Dictionary = d.lods[si]
		if int(S.nv) != (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(): return mesh
		var lods := {}
		for e in S.levels: lods[float(e[0])] = e[1]
		out.add_surface_from_arrays(mesh.surface_get_primitive_type(si), arr, [], lods)
		if mesh.surface_get_material(si): out.surface_set_material(si, mesh.surface_get_material(si))
	return out

## editor only: simplify and save
static func generate(mesh: ArrayMesh, key: String) -> String:
	var res := { "surfaces": mesh.get_surface_count(), "lods": [] }
	var note := ""
	for si in mesh.get_surface_count():
		var arr := mesh.surface_get_arrays(si)
		var im := ImporterMesh.new(); im.add_surface(Mesh.PRIMITIVE_TRIANGLES, arr)
		im.generate_lods(25, 60, [])
		var a2 := im.get_surface_arrays(0)
		var nv := (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
		if (a2[Mesh.ARRAY_VERTEX] as PackedVector3Array).size() != nv: return "%s: simplifier changed vertices, skipped" % key
		var levels := []
		for i in im.get_surface_lod_count(0): levels.append([im.get_surface_lod_size(0, i), im.get_surface_lod_indices(0, i)])
		res.lods.append({ "nv": nv, "levels": levels })
		note += " s%d:%d->%s" % [si, (arr[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3, ",".join(levels.map(func(e): return str(e[1].size() / 3)))]
	var raw := var_to_bytes(res)
	var f := FileAccess.open("res://models/lod_%s.bin" % key, FileAccess.WRITE); f.store_32(raw.size()); f.store_buffer(raw.compress(FileAccess.COMPRESSION_ZSTD)); f.close()
	return key + note
