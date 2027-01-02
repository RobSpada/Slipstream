class_name Ink
## Full-screen comic ink pass: a quad parented to the camera that draws lines on every edge (see ink_post.gdshader).

static var _mat: ShaderMaterial

static func attach(cam: Camera3D, night := false, tint := Color(1, 1, 1, 0), vig := 0.0, clouds := 0.0) -> MeshInstance3D:
	if _mat == null:
		_mat = ShaderMaterial.new(); _mat.shader = preload("res://shaders/ink_post.gdshader")
		_mat.render_priority = 100
	var m: ShaderMaterial = _mat.duplicate()
	# soft look: only a gentle dusky-plum silhouette around things; no fine crease lines (they traced every facet
	# and made rounded shapes look chiselled)
	# realism: no ink lines; soft ambient occlusion in the creases instead
	m.set_shader_parameter("ink", Color(0, 0, 0, 0))
	m.set_shader_parameter("ao_k", 0.0 if Q.flag("noao") else (0.5 if night else 0.62))
	if Q.flag("aoboost"): m.set_shader_parameter("ao_k", 4.0); m.set_shader_parameter("ao_col", Color(1, 0, 0))
	m.set_shader_parameter("creases", false)
	m.set_shader_parameter("tint", tint); m.set_shader_parameter("vig", vig)
	m.set_shader_parameter("fast", Q.low); m.set_shader_parameter("ao_rings", 1 if Q.low else 2)
	m.set_shader_parameter("cloud_k", clouds)
	if clouds > 0: m.set_shader_parameter("clouds", load("res://tex/clouds.png"))
	# lines keep the same look at any resolution: tuned at 780 px of 3D height
	var vp := cam.get_viewport()
	if vp != null:
		var h := float(DisplayServer.window_get_size().y) * (vp.scaling_3d_scale if Q.low else 1.0)
		m.set_shader_parameter("sil_px", clampf(1.25 * h / 780.0, 1.0, 3.0))
	var q := MeshInstance3D.new(); var qm := QuadMesh.new(); qm.size = Vector2(2, 2); q.mesh = qm
	q.material_override = m; q.extra_cull_margin = 16384.0
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; q.position = Vector3(0, 0, -1)
	q.name = "Ink"
	cam.add_child(q)
	return q
