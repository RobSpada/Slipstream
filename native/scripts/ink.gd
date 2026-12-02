class_name Ink
## Full-screen comic ink pass: a quad parented to the camera that draws lines on every edge (see ink_post.gdshader).

static var _mat: ShaderMaterial

static func attach(cam: Camera3D, night := false) -> MeshInstance3D:
	if _mat == null:
		_mat = ShaderMaterial.new(); _mat.shader = preload("res://shaders/ink_post.gdshader")
		_mat.render_priority = 100
	var m := _mat
	if night:
		m = _mat.duplicate(); m.set_shader_parameter("ink", Color(0.02, 0.02, 0.05, 1.0))
	var q := MeshInstance3D.new(); var qm := QuadMesh.new(); qm.size = Vector2(2, 2); q.mesh = qm
	q.material_override = m; q.extra_cull_margin = 16384.0
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; q.position = Vector3(0, 0, -1)
	q.name = "Ink"
	cam.add_child(q)
	return q
