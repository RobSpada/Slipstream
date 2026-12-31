extends Node
## Test harness (only active with command-line user args): screenshots of menus, auto-driven races, crash tests
## and frame-time benchmarks. Usage: godot --path . -- --shot=title | --race=harbour,day,rain,12 | --crash | --bench=...

var main
var args := {}
var argv := PackedStringArray()

func _ready() -> void:
	for a in argv:
		var kv := a.trim_prefix("--").split("=")
		args[kv[0]] = kv[1] if kv.size() > 1 else ""
	await get_tree().create_timer(0.5).timeout
	if args.has("wallcheck"): await _wallcheck()
	elif args.has("styleframe"): await _styleframe(args.styleframe)
	elif args.has("startseq"): await _startseq(args.startseq)
	elif args.has("genlods"): await _genlods()
	elif args.has("iconcar"): await _iconcar(args.iconcar)
	elif args.has("shot"): await _shot_menu(args.shot)
	elif args.has("race"): await _race(args.race)
	elif args.has("live"): await _live(args.live)
	elif args.has("overview"): await _overview(args.overview)
	elif args.has("camtest"): await _camtest(args.camtest)
	elif args.has("scenery"): await _scenery(args.scenery)
	elif args.has("brake"): await _brake_test()
	elif args.has("pausequit"): await _pausequit(args.pausequit)
	elif args.has("pace"): await _pace(args.pace)
	elif args.has("gantry"): await _gantry(args.gantry)
	elif args.has("spin"): await _spin()
	elif args.has("livery"): await _livery()
	elif args.has("prog"): await _prog()
	elif args.has("soak"):
		await _soak(args.soak)
	elif args.has("dnfflow"):
		await _dnfflow(args.dnfflow)
	elif args.has("audiocap"):
		await _audiocap(args.audiocap)
		await _frames(5)
		if argv.has("--orphans"): print_orphan_nodes()
	elif args.has("leak"):
		await _frames(5); var o0: int = Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
		for k in 3:
			main.showroom.refresh(true); await _frames(3)
		var o1: int = Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
		var grid := []
		for k in 8: grid.append({ "name": D.DRIVERS[k], "carId": "kestrel", "color": D.AI_COLORS[k], "up": {}, "skill": 0.85 })
		grid.insert(4, { "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null })
		await main._on_start({ "mode": "quick", "trackId": "harbour", "laps": 2, "grid": grid, "weather": "clear", "time": "day" })
		await _frames(5)
		var o2: int = Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
		main._cleanup(); main._back_to_menu(); await _frames(5)
		var o3: int = Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
		print("LEAK start=%d after 3 showroom refreshes=%d during race=%d after race cleanup=%d" % [o0, o1, o2, o3])
		var seen := {}
		for id in Node.get_orphan_node_ids():
			var n = instance_from_id(id)
			if n is MeshInstance3D:
				var key := "%s mat=%s meta=%s" % [str(n.mesh.get_class() if n.mesh else null) + "/" + (n.mesh.resource_name if n.mesh else ""), str(n.material_override.get_class() if n.material_override else "-") + ("/" + n.material_override.shader.resource_path.get_file() if n.material_override is ShaderMaterial else ""), str(n.get_meta_list())]
				seen[key] = seen.get(key, 0) + 1
		for k in seen: print("  ORPHAN x", seen[k], " ", k)
	elif args.has("careersoak"):
		# a whole championship per tier, through standings and payouts
		var tis: Array = [0, 3] if str(args.careersoak) in ["", "true"] else Array(str(args.careersoak).split(",")).map(func(v): return int(v))
		for ti in tis:
			Save.reset(); Save.S.opt.tut = true; Save.S.money = 50000
			if str(args.careersoak) in ["", "true"]: Save.S.unlocked = 3
			main.ui.new_champ(ti)
			var guard := 0
			while Save.S.champ != null and guard < 8:
				guard += 1
				var rnd: int = Save.S.champ.round; var trk: String = D.TIERS[ti].rounds[rnd].track
				var m0: int = Save.S.money
				main.ui.race_champ(); await _frames(3)
				var wt := 0
				while (main.race == null or not main.race.active) and wt < 3000: await get_tree().process_frame; wt += 1
				var R: Race = main.race; R.active = false
				var bot := AIDriver.new(R.player, R.T, 0.9); bot.set_pace(0.74, true); R.ais.append(bot)
				var steps := 0; var ok := false
				while steps < 60 * 600:
					R._update(1.0 / 60.0); steps += 1
					if R.done and R.end_timer <= 0.05:
						R.active = true; R.finish_race(); await _frames(3); ok = true; break
					if steps % 600 == 0: await get_tree().process_frame
					if steps % 1800 == 0 and argv.has("--csdbg"):
						var cz = R.caution; var ld: Car = R.order()[0]
						print("  CS t=%.0f lead %s laps %d/%d | you laps %d spd %.1f pit %d towed %s | cz %s" % [R.time, ld.name, ld.laps, R.cfg.laps, R.player.laps, R.player.speed, R.player.pit, str(R.player.towed), ("ph%d pc%d t%.0f %s" % [cz.phase, cz.pc_state, cz.t_phase, cz.status()]) if cz != null else "-"])
				print("CAREER tier %d round %d (%s): %s, money %+d, xp level %d" % [ti, rnd + 1, trk, "ok" if ok else "DID NOT FINISH", Save.S.money - m0, Progress.level()])
				if argv.has("--rshot") and rnd == 0: await _frames(20); await _snap("results_career")
				if not ok: print("  player laps=%d/%d idx=%d spd=%.1f wrecked=%s finished=%s t=%.1f lat=%.1f" % [R.player.laps, R.cfg.laps, R.player.idx, R.player.speed, R.player.wrecked, R.player.finished, R.time, R.T.lateral_at(R.player.idx, R.player.x, R.player.y)])
				if not ok: break
			print("CAREER tier %d done: champ cleared=%s unlocked=%d unl=%s won=%s" % [ti, str(Save.S.champ == null), Save.S.unlocked, JSON.stringify(Save.S.get("unl", {})), JSON.stringify(Save.S.won)])
	elif args.has("carline"):
		# every car in the showroom, one shot each: /tmp/g_car_<id>.png
		Save.S.opt.tut = true
		var only: Array = str(args.carline).split(",") if str(args.carline) not in ["", "true"] else []
		for cs in D.CARS:
			if not only.is_empty() and not only.has(cs.id): continue
			if not Save.S.cars.has(cs.id): Save.S.cars[cs.id] = { "up": Save.fresh_up(), "dmg": null, "paint": "C80ADC" }
			Save.S.cars[cs.id].dmg = null
			Save.S.current = cs.id; main.refresh_show(); main.ui.title(); main.ui_layer.visible = false
			var sr = main.showroom; sr.set_process(false)
			for v in [[0.75, "a"], [PI / 2.0, "s"], [-2.3, "r"]]:
				sr.cam.h_offset = 0.0; sr.cam.position = Vector3(cos(v[0]) * 6.4, 1.6, sin(v[0]) * 6.4); sr.cam.look_at(Vector3(0, 0.6, 0), Vector3.UP)
				await _frames(20); await _snap("car_%s_%s" % [cs.id, v[1]])
		get_tree().quit()
	elif args.has("carinspect"):
		# close look at each car's geometry: /tmp/g_ci_<id>_<view>.png, grey paint so the forms read
		Save.S.opt.tut = true
		var only: Array = str(args.carinspect).split(",") if str(args.carinspect) not in ["", "true"] else []
		var paint: String = str(args.get("paint", "A9AFB8"))
		for cs in D.CARS:
			if not only.is_empty() and not only.has(cs.id): continue
			if not Save.S.cars.has(cs.id): Save.S.cars[cs.id] = { "up": Save.fresh_up(), "dmg": null, "paint": paint }
			Save.S.cars[cs.id].dmg = null; Save.S.cars[cs.id].paint = paint
			Save.S.current = cs.id; main.refresh_show(); main.ui.title(); main.ui_layer.visible = false
			var sr = main.showroom; sr.set_process(false); sr.cam.h_offset = 0.0; sr.cam.fov = 50.0
			var L2: float = cs.len / 2.0; var a: float = cs.wb * 0.53; var b: float = cs.wb * 0.47
			var views := [["side", Vector3(0, 0.9, 4.3), Vector3(0, 0.62, 0)], ["front", Vector3(4.0, 1.0, 0), Vector3(0, 0.6, 0)], ["rear", Vector3(-4.0, 1.1, 0), Vector3(0, 0.6, 0)],
				["fq", Vector3(3.2, 1.5, 2.9), Vector3(0, 0.55, 0)], ["rq", Vector3(-3.2, 1.5, 2.9), Vector3(0, 0.55, 0)], ["top", Vector3(0.01, 5.0, 0.3), Vector3(0, 0.5, 0)],
				["archF", Vector3(a + 0.5, 0.55, 2.0), Vector3(a, 0.42, 0.85)], ["archR", Vector3(-b - 0.5, 0.55, 2.0), Vector3(-b, 0.42, 0.85)],
				["nose", Vector3(L2 + 1.6, 0.75, 1.2), Vector3(L2 - 0.15, 0.42, 0.25)], ["tail", Vector3(-L2 - 1.6, 1.0, 1.2), Vector3(-L2 + 0.15, 0.62, 0.25)],
				["wing", Vector3(-L2 - 0.9, 1.75, 1.6), Vector3(-L2 + 0.4, 1.0, 0.3)], ["wingS", Vector3(-L2 + 0.5, 1.15, 2.2), Vector3(-L2 + 0.4, 0.95, 0.5)]]
			var vonly: Array = str(args.get("views", "")).split(",") if args.has("views") else []
			for v in views:
				if not vonly.is_empty() and not vonly.has(v[0]): continue
				sr.cam.position = v[1]; sr.cam.look_at(v[2], Vector3.UP)
				await _frames(12); await _snap("ci_%s_%s" % [cs.id, v[0]])
		get_tree().quit()
	elif args.has("qualtest"):
		Save.reset(); Save.S.opt.tut = true; Save.S.money = 50000
		var ti := int(args.qualtest) if str(args.qualtest) not in ["", "true"] else 0
		main.ui.new_champ(ti); main.ui.champ(ti); await _frames(20); await _snap("champ_pre")
		main.ui.qualify_go(); await _frames(3)
		var wt := 0
		while (main.race == null or not main.race.active) and wt < 3000: await get_tree().process_frame; wt += 1
		var R: Race = main.race; R.active = false
		var bot := AIDriver.new(R.player, R.T, 0.9); bot.set_pace(0.8, true); R.ais.append(bot)
		var steps := 0
		while steps < 60 * 400:
			R._update(1.0 / 60.0); steps += 1
			if R.done and R.end_timer <= 0.05: break
			if steps % 600 == 0: await get_tree().process_frame
		print("QUAL run_best %.2f laps %d time %.1f laptimes %s qtimes %s" % [R.run_best, R.player.laps, R.time, str(R.lap_times), str(R.cfg.qtimes)])
		R.active = true; R.finish_race(); await _frames(30); await _snap("qual_res")
		print("QUAL grid ", Save.S.champ.next.qgrid)
		main.ui.champ(ti); await _frames(20); await _snap("champ_post")
	elif args.has("tutshot"):
		Save.S.opt.tut = false; main.ui.welcomed = false; main.ui.title(); await _frames(20); await _snap("welcome")
	elif args.has("settings"):
		main.ui.settings(); await _frames(20); await _snap("settings")
		main.ui._show_page(1); await _frames(10); await _snap("settings2")
		Save.S.opt.swap = true; Save.S.opt.mph = true
	elif args.has("savetest"):
		Save.S.money = 12345; Save.save(); Save.S.money = 1; Save.save()
		var f := FileAccess.open(Save.PATH, FileAccess.WRITE); f.store_string("{corrupt"); f.close()
		Save.load_save(); print("SAVETEST money after corrupting the main save = ", Save.S.money, " ver=", Save.S.ver)
		Save.S.money = 777; Save.save(); Save.load_save(); print("SAVETEST roundtrip = ", Save.S.money)
	elif args.has("tow"): await _towtest()
	elif args.has("wakes"):
		for st in ([9] if argv.has("--one") else range(1, 10)):
			Race.wake_style = st; shot_tag = "_%d" % st
			await _towtest()
	elif args.has("pacecal"): await _pacecal(args.pacecal)
	elif args.has("adapt"): await _adapt(args.adapt)
	elif args.has("sbs"): await _sbs()
	elif args.has("boom"): await _boom()
	elif args.has("boomshot"): await _boomshot(args.boomshot)
	elif args.has("slowpass"): await _slowpass()
	elif args.has("pileup"): await _pileup(args["pileup"])
	elif args.has("crash"): await _crash()
	elif args.has("store"): await _store(args.store)
	elif args.has("meshstat"): _meshstat()
	elif args.has("handling"): _handling()
	elif args.has("packstat"): await _packstat(args.packstat)
	elif args.has("rigdbg"): await _rigdbg()
	elif args.has("puffs"): await _puffs()
	elif args.has("reftimes"): await _reftimes()
	elif args.has("liveries"): await _liveries()
	elif args.has("trialflow"): await _trialflow()
	elif args.has("trialstart"): await _trialstart()
	elif args.has("perftest"):
		var pt = preload("res://scripts/perftest.gd").new(); main.add_child(pt); pt.start(main)
		while is_instance_valid(pt): await _frames(10)
		await _frames(20); await _snap("perftest")
	elif args.has("normals"):
		var m: ArrayMesh = CarModel.get_model(D.CARS[0]).body
		var arr := Geo.unweld(m.surface_get_arrays(0)); var P: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]; var Nn: PackedVector3Array = arr[Mesh.ARRAY_NORMAL]
		var good := 0; var bad := 0; var flip := 0
		for f in range(0, mini(P.size(), 30000), 3):
			var fn := (P[f + 2] - P[f]).cross(P[f + 1] - P[f]).normalized()
			for k in 3:
				var d := fn.dot(Nn[f + k])
				if d > 0.7: good += 1
				elif d < -0.7: flip += 1
				else: bad += 1
		var B := Geo.Builder.new(); B.add(Geo.sphere(1.0, 16, 10), Color.WHITE, "p")
		var N2 := Geo.smooth_normals(B.pos, 40.0); var g2 := 0; var o2 := 0
		for f in range(0, B.pos.size(), 3):
			var fn := (B.pos[f + 1] - B.pos[f]).cross(B.pos[f + 2] - B.pos[f]).normalized()
			for k in 3:
				if absf(fn.dot(N2[f + k])) > 0.7: g2 += 1
				else: o2 += 1
		print("RAW sphere good=%d off=%d" % [g2, o2])
		var bm := B.build(); var a2 := Geo.unweld(bm.surface_get_arrays(0)); var P3: PackedVector3Array = a2[Mesh.ARRAY_VERTEX]; var N3: PackedVector3Array = a2[Mesh.ARRAY_NORMAL]
		var g3 := 0; var o3 := 0
		for f in range(0, P3.size(), 3):
			var fn := (P3[f + 2] - P3[f]).cross(P3[f + 1] - P3[f]).normalized()
			for k in 3:
				if absf(fn.dot(N3[f + k])) > 0.7: g3 += 1
				else: o3 += 1
		print("BUILT sphere good=%d off=%d n=%d" % [g3, o3, P3.size()])
		print("NORMALS good=%d flipped=%d off=%d total=%d fmt=%d" % [good, flip, bad, P.size(), m.surface_get_format(0)])
	elif args.has("noshadow"):
		for n in main.showroom.get_children():
			if n is DirectionalLight3D: n.shadow_enabled = false
		await _frames(10); await _snap("noshadow")
	get_tree().quit()

## App Store screenshots of the menus with a clean, styled mid-career save (run with an isolated XDG_DATA_HOME)
func _store(which: String) -> void:
	var S: Dictionary = Save.S
	S.money = 48250; S.level = 22; S.xp = 620; S.unlocked = 2; S.opt.tut = true
	S.cars = { "vale": { "up": Save.fresh_up(), "dmg": null, "paint": "C80ADC",
		"style": { "liv": 7, "p2": "ffd23a", "rim": "ffc23a", "txt": "ffd23a", "glow": "38d8ff" } },
		"kestrel": { "up": Save.fresh_up(), "dmg": null, "paint": "C80ADC" } }
	S.current = "vale"
	for it in Progress.COS: if int(it.get("lvl", 99)) <= 22: S.cos.append(it.id)
	main.ui.welcomed = true
	main.refresh_show()
	match which:
		"title": main.ui.title()
		"garage": main.ui.garage()
		"style": main.ui.style_screen()
		"career": main.ui.career()
		"settings": main.ui.settings()
		"trials": main.ui.trials()
		"challenges": main.ui.challenges()
		"champ": main.ui.champ(0)
		"challenges": main.ui.challenges()
	await _frames(40)
	await _snap("store_" + which)

## the liveries on the player's car in the garage, one shot each (run with an isolated XDG_DATA_HOME)
func _liveries() -> void:
	var S: Dictionary = Save.S; main.ui.welcomed = true
	var combos := [[12, "C80ADC", "ffd23a", 3, 0], [13, "1150b0", "f2f2f2", 0, 1], [14, "f4f4f4", "1150b0", 1, 4], [15, "202228", "f06a1c", 5, 2],
		[16, "f2b705", "1d4fa8", 7, 6], [17, "d7302b", "f4f4f4", 4, 1], [18, "1f9d55", "f4f4f4", 6, 3], [19, "6b3fc4", "1aa3b8", 2, 5]]
	for cb in combos:
		S.cars = { "kestrel": { "up": Save.fresh_up(), "dmg": null, "paint": cb[1], "style": { "liv": cb[0], "p2": cb[2], "rim": "ffffff", "txt": "ffffff", "glow": "", "sh": cb[3], "ss": cb[4] } } }
		S.current = "kestrel"
		main.refresh_show(); main.ui.garage()
		await _frames(30); await _snap("liv_%d" % cb[0])
	get_tree().quit()

func _snap(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	img.save_png("/tmp/g_%s.png" % name)
	print("SHOT /tmp/g_%s.png" % name)

func _frames(n: int) -> void:
	for i in n: await get_tree().process_frame

func _shot_menu(which: String) -> void:
	match which:
		"garage": main.ui.gtab = "car"; main.ui.garage()
		"garage_setup": main.ui.gtab = "setup"; main.ui.garage()
		"garage_repair": main.ui.gtab = "repair"; main.ui.garage()
		"garage_up": main.ui.gtab = "upgrades"; main.ui.garage()
		"champ":
			if Save.S.champ == null: main.ui.new_champ(0)
			main.ui.champ(Save.S.champ.tier)
		"quick": main.ui.quick()
		"style_paint": main.ui.st_tab = "paint"; main.ui.style_screen()
		"style_liv":
			main.ui.st_tab = "livery"; main.ui.style_screen(); await _frames(5)
			main.ui._st_preview({ "key": "liv", "val": 19, "name": "Shards", "it": Progress.item("l_shards") })
		"style_spon": main.ui.st_tab = "sponsors"; main.ui.style_screen()
		"style_wheels":
			main.ui.st_tab = "wheels"; main.ui.style_screen(); await _frames(5)
			main.ui._st_preview({ "key": "rim", "val": "ffc23a", "name": "Gold", "it": Progress.item("r_gold") })
		"quick_rally": main.ui.q.kind = "rally"; main.ui.q.track = "rally_forest"; main.ui.q.laps = 2; main.ui.quick()
		"quick_oval": main.ui.q.kind = "oval"; main.ui.q.track = "oval_speedway"; main.ui.q.laps = 10; main.ui.quick()
		"career_rally": main.ui.ckind = "rally"; main.ui.screen_kind_fresh = false; main.ui.career()
		"trials_oval": main.ui.tkind = "oval"; main.ui.tsel = "oval_bowl"; main.ui.trials()
		"career": main.ui.career()
		"title": main.ui.title()
		"settings": main.ui.settings()
		"trials": main.ui.trials()
		"challenges": main.ui.challenges()
		"style": main.ui.style_screen()
		"sideref":
			# orthographic side view of the Kestrel on white, nose to the left (for overlaying reference photos)
			main.ui.clear_screen(); var sr = main.showroom
			Save.S.cars["kestrel"] = { "up": Save.fresh_up(), "dmg": null, "paint": "C80ADC" }; Save.S.current = "kestrel"
			sr.refresh(true); sr.set_process(false)
			for n in sr.get_children():
				if n is MeshInstance3D or n is CPUParticles3D or n is MultiMeshInstance3D or n is Label3D: n.visible = false
			sr.podium_n.visible = false
			var env: Environment = sr.get_node("WorldEnvironment").environment if sr.has_node("WorldEnvironment") else null
			for n in sr.get_children():
				if n is WorldEnvironment: env = n.environment
			if env: env.background_mode = Environment.BG_COLOR; env.background_color = Color(1, 1, 1); env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
			var cam: Camera3D = sr.cam; cam.h_offset = 0.0
			cam.projection = Camera3D.PROJECTION_ORTHOGONAL; cam.size = 3.0
			cam.position = Vector3(0, 0.7, -12); cam.look_at(Vector3(0, 0.7, 0), Vector3.UP)
			print("SIDEREF a=%.4f b=%.4f r=%.4f L2=%.4f" % [sr.car.a, sr.car.b, sr.car.r, sr.car.L2])
			await _frames(8); await _snap("sideref")
		"refsrv":
			# render server for reference-photo matching: the Kestrel alone on white; reads camera requests from
			# /tmp/refcam/req.txt ("fov px py pz tx ty tz out.png" per line, or "quit"), writes each image, then "done"
			main.ui.clear_screen(); var sr = main.showroom
			Save.S.cars["kestrel"] = { "up": Save.fresh_up(), "dmg": null, "paint": "C80ADC" }; Save.S.current = "kestrel"
			sr.refresh(true); sr.set_process(false)
			for n in sr.get_children():
				if n is MeshInstance3D or n is CPUParticles3D or n is MultiMeshInstance3D or n is Label3D: n.visible = false
			sr.podium_n.visible = false
			for n in sr.get_children():
				if n is WorldEnvironment:
					n.environment.background_mode = Environment.BG_COLOR; n.environment.background_color = Color(1, 1, 1); n.environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
			var cam: Camera3D = sr.cam; cam.h_offset = 0.0; cam.v_offset = 0.0; cam.near = 0.05
			sr.car.root.transform = Transform3D.IDENTITY
			print("REFSRV root ", sr.car.root.global_transform, " body ", sr.car.body.transform, " L2 ", sr.car.L2, " W2 ", sr.car.W2)
			var RD := OS.get_environment("REFCAM_DIR") if OS.get_environment("REFCAM_DIR") != "" else "/tmp/refcam"
			DirAccess.make_dir_recursive_absolute(RD)
			var t0 := Time.get_ticks_msec()
			while Time.get_ticks_msec() - t0 < 900000:
				var txt := FileAccess.get_file_as_string(RD + "/req.txt")
				if txt.strip_edges() == "":
					await _frames(2); continue
				DirAccess.remove_absolute(RD + "/req.txt")
				if txt.strip_edges() == "quit": break
				for line in txt.strip_edges().split("\n"):
					var f := line.split(" ", false)
					if f[0] == "car":
						if not Save.S.cars.has(f[1]): Save.S.cars[f[1]] = { "up": Save.fresh_up(), "dmg": null, "paint": "C80ADC" }
						Save.S.current = f[1]; sr.refresh(true); sr.set_process(false); sr.car.root.transform = Transform3D.IDENTITY
						await _frames(3); continue
					cam.fov = float(f[0]); cam.position = Vector3(float(f[1]), float(f[2]), float(f[3]))
					cam.look_at(Vector3(float(f[4]), float(f[5]), float(f[6])), Vector3.UP)
					for wn in sr.car.wheel_nodes: wn.steer.visible = not (f.size() > 8 and f[8] == "nw")
					await _frames(2); await RenderingServer.frame_post_draw
					get_viewport().get_texture().get_image().save_png(f[7])
				var fa := FileAccess.open(RD + "/done.txt", FileAccess.WRITE); fa.store_string("ok"); fa.close()
			get_tree().quit(); return
		"loading":
			# the loading card, caught mid-build, then the grid once it's up
			main.ui.q = { "track": "coastal", "laps": 3, "lvl": 1, "wx": "clear", "tm": "day" }
			main.ui.quick(); await _frames(2)
			var gridL := [{ "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null }]
			for k in 5: gridL.append({ "name": D.DRIVERS[k], "carId": "vale", "color": D.AI_COLORS[k], "up": {}, "skill": 0.9 })
			main._on_start({ "mode": "quick", "trackId": "coastal", "laps": 3, "grid": gridL, "weather": "clear", "time": "day" })
			var shots := 0
			for f in 400:
				await get_tree().process_frame
				if f in [3, 9, 16] : await _snap("loading%d" % shots); shots += 1
				if main.race and main.race.active: break
			for f in 50: await get_tree().process_frame
			await _snap("loading_grid")
			get_tree().quit(); return
		"stick":
			# the floating steering stick: a thumb goes down mid-left and pushes right while the car drives
			var gridS := [{ "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null }]
			for k in 3: gridS.append({ "name": D.DRIVERS[k], "carId": "vale", "color": D.AI_COLORS[k], "up": {}, "skill": 0.9 })
			Save.S.opt.tut = true
			await main._on_start({ "mode": "quick", "trackId": "harbour", "laps": 3, "grid": gridS, "weather": "clear", "time": "day" })
			for f in 60: await get_tree().process_frame
			await _snap("stick_idle")
			var vs := get_viewport().get_visible_rect().size
			var p0 := Vector2(vs.x * 0.2, vs.y * 0.62)
			var ev := InputEventScreenTouch.new(); ev.index = 0; ev.position = p0; ev.pressed = true; Input.parse_input_event(ev)
			var g := InputEventScreenTouch.new(); g.index = 1; g.position = Vector2(vs.x * 0.94, vs.y * 0.85); g.pressed = true; Input.parse_input_event(g)
			for f in 20:
				var d := InputEventScreenDrag.new(); d.index = 0; d.position = p0 + Vector2(f * 3.0, 0); Input.parse_input_event(d)
				await get_tree().process_frame
			print("STICK steer=%.2f" % main.race.hud.steer if "hud" in main.race else "?")
			await _snap("stick_push")
			get_tree().quit(); return
		"carangles":
			main.ui.clear_screen(); main.showroom.menu_side = false
			for k in 4:
				main.showroom.ang = [0.6, PI / 2.0, PI, 0.6 + 1.5 * PI][k]; main.showroom.vel = 0.0
				await _frames(6); await _snap("carangle%d" % k)
		"podium":
			main.ui.title(); main.showroom.podium(1)
	await _frames(40)
	for n in main.ui.get_children(): _dump(n, 0)
	if main.ui.body:
		print("UI size ", main.ui.size, " pages ", main.ui.pages.size())
		for c in main.ui.body.get_children(): print("  body ", c.get_class(), " vis=", c.visible, " min=", (c as Control).get_combined_minimum_size())
		print("  pin min ", main.ui.pinbox.get_combined_minimum_size(), " nav ", main.ui.nav.visible)
		print("  panel min ", main.ui.panel.get_combined_minimum_size(), " body min ", main.ui.body.get_combined_minimum_size(), " body size ", main.ui.body.size)
		var lft = main.ui.panel.get_parent().get_child(0)
		print("  left min ", lft.get_combined_minimum_size())
		for c in main.ui.get_children(): print("  ui child ", c.get_class(), " pos ", c.position, " size ", c.size, " min ", c.get_combined_minimum_size(), " anch ", [c.anchor_left, c.anchor_top, c.anchor_right, c.anchor_bottom], " offs ", [c.offset_left, c.offset_top, c.offset_right, c.offset_bottom])
		for c in lft.get_children(): print("    left ", c.get_class(), " ", c.get_combined_minimum_size())
	await _snap(which)

func _dump(n: Node, d: int) -> void:
	if d > 3: return
	if n is Control: print("  ".repeat(d), n.get_class(), " ", (n as Control).get_global_rect())
	for c in n.get_children(): _dump(c, d + 1)

func _race(spec: String) -> void:
	var p := spec.split(","); var trk := p[0]; var tod := p[1] if p.size() > 1 else "day"; var wx := p[2] if p.size() > 2 else "clear"
	var secs := float(p[3]) if p.size() > 3 else 12.0
	main.ui.q = { "track": trk, "laps": 3, "lvl": 1, "wx": wx, "tm": tod }
	if argv.has("--tut"): Save.S.opt.tut = false
	for a in argv:
		if a.begins_with("--zoom="): Save.S.zoom = int(a.substr(7))
	main.ui.quick()
	await _frames(2)
	var grid := []
	var names := D.DRIVERS.duplicate(); var cols := D.AI_COLORS.duplicate()
	for k in 8: grid.append({ "name": names[k], "carId": ["kestrel", "vale"][k % 2], "color": cols[k], "up": {}, "skill": 0.85 + k * 0.01 })
	grid.insert(4, { "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null, "style": { "liv": 7, "p2": "ffd23a", "rim": "ffc23a", "txt": "ffd23a", "glow": "38d8ff" } })
	var tb := Time.get_ticks_msec()
	await main._on_start({ "mode": "quick", "trackId": trk, "laps": 3, "grid": grid, "weather": wx, "time": tod })
	print("BUILD %d ms" % (Time.get_ticks_msec() - tb))
	var R: Race = main.race
	R.ais.append(AIDriver.new(R.player, R.T, 0.9))
	var t0 := Time.get_ticks_usec(); var n := 0
	var steps := int(secs * 60)
	for i in steps:
		R._update(1.0 / 60.0); n += 1
	var sim_ms := (Time.get_ticks_usec() - t0) / 1000.0 / n
	R.cx = R.player.x; R.cy = R.player.y
	var tr := Time.get_ticks_usec()
	for i in 30:
		R._draw(1.0 / 60.0); await get_tree().process_frame
	var fr_ms := (Time.get_ticks_usec() - tr) / 1000.0 / 30
	var dm := []
	for c in R.cars: dm.append("%.2f" % c.dmg.zone.f)
	print("PRIMS %d DRAWS %d PROPS %d LOGOS %d" % [RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME), RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), R.prop_count, R.logo_count])
	if argv.has("--tris"):
		var rows := []
		var walk := func(n: Node, f: Callable) -> void:
			for ch in n.get_children(): f.call(ch, f)
			var tri := 0; var inst := 1; var nm := str(n.get_path()).get_file()
			if n is MeshInstance3D and n.mesh != null and n.visible:
				for sidx in n.mesh.get_surface_count():
					var a2 = n.mesh.surface_get_arrays(sidx)
					tri += (a2[Mesh.ARRAY_INDEX].size() if a2[Mesh.ARRAY_INDEX] != null else a2[Mesh.ARRAY_VERTEX].size()) / 3
				rows.append([tri, nm + " shadow=" + str(n.cast_shadow) + " par=" + str(n.get_parent().name)])
			elif n is MultiMeshInstance3D and n.multimesh != null and n.multimesh.mesh != null:
				var m: Mesh = n.multimesh.mesh
				for sidx in m.get_surface_count():
					var a2 = m.surface_get_arrays(sidx)
					tri += (a2[Mesh.ARRAY_INDEX].size() if a2[Mesh.ARRAY_INDEX] != null else a2[Mesh.ARRAY_VERTEX].size()) / 3
				rows.append([tri * n.multimesh.instance_count, "MM %s x%d tri=%d shadow=%s" % [m.resource_name, n.multimesh.instance_count, tri, str(n.cast_shadow)]])
		walk.call(main.race, walk)
		rows.sort_custom(func(a3, b3): return a3[0] > b3[0])
		var tot := 0
		for r in rows: tot += r[0]
		print("TRIS total=%d" % tot)
		var P: Car = main.race.player
		var cnt := {}
		var walk2 := func(n: Node, f: Callable) -> void:
			for ch in n.get_children(): f.call(ch, f)
			if n is GeometryInstance3D and n.is_visible_in_tree():
				var k := n.get_class() + ("/" + str(n.mesh.get_class()) if n is MeshInstance3D and n.mesh else "")
				cnt[k] = cnt.get(k, 0) + 1
		walk2.call(P.root, walk2)
		print("CARNODES ", cnt)
		var cam: Camera3D = main.race.camera
		var cats := {}
		for gn in main.race.get_children():
			if not (gn is GeometryInstance3D) or not gn.visible: continue
			var aabb: AABB = gn.get_aabb(); var gx: Transform3D = gn.global_transform
			var wa: AABB = gx * aabb
			var vis := false
			for k in 8:
				if cam.is_position_in_frustum(wa.get_endpoint(k)): vis = true; break
			if not vis and cam.is_position_in_frustum(wa.get_center()): vis = true
			var key: String = gn.get_class() + ":" + (str(gn.multimesh.mesh.get_class()) if gn is MultiMeshInstance3D and gn.multimesh else (str(gn.mesh.get_class()) if gn is MeshInstance3D and gn.mesh else "?")) + ":" + (gn.material_override.get_class() if gn.material_override else "-")
			if not cats.has(key): cats[key] = [0, 0]
			cats[key][0] += 1
			if vis: cats[key][1] += 1
		for k in cats: print("   SCN ", k, " total=", cats[k][0], " in_view~", cats[k][1])
		var c2: Car = main.race.ais[0].car
		var walk3 := func(n: Node, f: Callable, d: int) -> void:
			if n is MeshInstance3D and n.is_visible_in_tree() and n.mesh != null:
				var tri := 0
				for si in n.mesh.get_surface_count():
					var a2 = n.mesh.surface_get_arrays(si); tri += (a2[Mesh.ARRAY_INDEX].size() if a2[Mesh.ARRAY_INDEX] != null else a2[Mesh.ARRAY_VERTEX].size()) / 3
				print("   ", "  ".repeat(d), n.name, "<", n.get_parent().name, " tri=", tri, " mat=", (n.material_override.get_class() if n.material_override else "surf"), " shadow=", n.cast_shadow)
			for ch in n.get_children(): f.call(ch, f, d + 1)
		walk3.call(c2.root, walk3, 0)
		for r in rows.slice(0, 14): print("  ", r[0], " ", r[1])
	print("PERF draws=%d objs=%d proc=%.2fms phys=%.2fms nodes=%d" % [RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_OBJECTS_IN_FRAME), Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0, Performance.get_monitor(Performance.OBJECT_NODE_COUNT)])
	print("RACE %s sim=%.2fms/frame frame=%.1fms laps=%d pos=%d debris=%d zoneF=%s verts=%d" % [spec, sim_ms, fr_ms, R.player.laps, R.order().find(R.player) + 1, R.fx.debris_list.size(), ",".join(dm),
		RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME)])
	await _snap("race_%s_%s_%s" % [trk, tod, wx])
	if args.has("party"):
		R.life.celebrate(); R.life.flock_t = 0.0
		await get_tree().create_timer(1.6).timeout
		await _snap("party_%s" % trk)
	if args.has("props"):
		R.active = false
		for k in R.prop_seen:
			var at: Vector2 = R.prop_seen[k]
			if k == "landmark":
				R.camera.position = Vector3(at.x, 45, at.y + 14 + 25); R.camera.look_at(Vector3(at.x, 0, at.y + 14), Vector3.UP)
				await _frames(3); await _snap("prop_%s_%s_far" % [trk, k])
			R.camera.position = Vector3(at.x + 9, 13, at.y + 12); R.camera.look_at(Vector3(at.x, 2.5, at.y), Vector3.UP)
			if k == "landmark": R.camera.position = Vector3(at.x + 14, 22, at.y + 34); R.camera.look_at(Vector3(at.x, 8, at.y), Vector3.UP)
			await _frames(3); await _snap("prop_%s_%s" % [trk, k])
	if args.has("close"):
		var P: Car = R.player; R.active = false
		R.camera.position = Vector3(P.ix + 6, 4, P.iy + 7); R.camera.look_at(Vector3(P.ix, 0.6, P.iy), Vector3.UP)
		await _frames(3); await _snap("race_close_%s_%s" % [tod, wx])
		var f := Vector3(cos(P.hd), 0, sin(P.hd))
		R.camera.position = Vector3(P.ix, 22, P.iy) + f * 4.0 - Vector3(0, 0, -0.01); R.camera.look_at(Vector3(P.ix, 0, P.iy) + f * 4.0, Vector3(f.x, 0, f.z))
		await _frames(3); await _snap("race_top_%s_%s" % [tod, wx])

## achieved pace (fraction of the ideal lap) of AIs locked at a given target pace
func _pacecal(spec: String) -> void:
	var p := spec.split(","); var trk := p[0]
	var runs := []
	for tp: float in ([0.4, 0.5] if args.has("one") else AIDriver.CAL_T):
		for rep in 2: runs.append(tp)
	for tp: float in runs:
		var grid := []
		for k in int(p[1]) if p.size() > 1 else 8: grid.append({ "name": D.DRIVERS[k], "carId": "kestrel", "color": D.AI_COLORS[k], "up": {}, "skill": 0.88 })
		grid.append({ "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null })
		await main._on_start({ "mode": "quick", "trackId": trk, "laps": 20, "grid": grid, "weather": "clear", "time": "day" })
		var R: Race = main.race; R.active = false
		var pc: Pacer = R.pacer; R.pacer = null
		for ai in R.ais: ai._set_t(tp); ai.pace = tp; ai.diag = { "x": 0.0 }
		var cum := PackedFloat32Array(); cum.resize(R.T.N + 1)
		for i in R.T.N: cum[i + 1] = cum[i] + R.T.ds / pc.ref[i]
		var rt := func(pr: int) -> float: return floorf(float(pr) / R.T.N) * pc.ref_lap + cum[posmod(pr, R.T.N)]
		for f in 60 * 13: R._update(1.0 / 60.0)
		var p0 := []
		for ai in R.ais: p0.append(ai.car.prog)
		for f in 60 * 80: R._update(1.0 / 60.0)
		var rs := []; var wr := 0
		for k in R.ais.size():
			var c: Car = R.ais[k].car
			if c.wrecked: wr += 1; continue
			rs.append((rt.call(c.prog) - rt.call(p0[k])) / 80.0)
		rs.sort()
		var avg := 0.0
		for v in rs: avg += v
		for ai in R.ais: print("  DIAG ", JSON.stringify(ai.diag.keys().map(func(k): return "%s=%.1f" % [k, ai.diag[k]])), " spd=%.2f lk=%.2f le=%.2f bk=%.2f" % [ai.spd, ai.line_k, ai.line_eff, ai.brake_k])
		print("CAL %s target=%.2f achieved avg=%.3f min=%.3f max=%.3f wrecked=%d" % [trk, tp, avg / maxf(1, rs.size()), rs[0], rs[rs.size() - 1], wr])
		main.race.queue_free(); main.race = null; await _frames(2)

## a simulated player driving at a fixed pace: where do the rivals end up?
func _adapt(spec: String) -> void:
	var p := spec.split(","); var trk := p[0]; var pp := float(p[1]); var lvl := int(p[2]) if p.size() > 2 else 0
	Pacer.memory = float(p[3]) if p.size() > 3 else 0.70
	var t: Dictionary = D.TIERS[lvl]
	var grid := []
	for k in 8: grid.append({ "name": D.DRIVERS[k], "carId": "kestrel", "color": D.AI_COLORS[k], "up": {}, "skill": t.skill[0] + (t.skill[1] - t.skill[0]) * k / 7.0 })
	grid.insert(4, { "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null })
	await main._on_start({ "mode": "quick", "trackId": trk, "laps": 4, "grid": grid, "weather": "clear", "time": "day" })
	var R: Race = main.race; R.active = false
	var bot := AIDriver.new(R.player, R.T, 0.9); bot.set_pace(pp, true); R.ais.append(bot)
	for s in 60 * 400:
		R._update(1.0 / 60.0)
		if s % (60 * 30) == 0 and s > 0:
			var o := R.order(); var lead: Car = o[0]
			print("t=%3ds est=%.3f P%d gaps=[%s]" % [s / 60, R.pacer.est, o.find(R.player) + 1,
				",".join(o.map(func(c): return "%+.0f" % ((c.prog - R.player.prog) * R.T.ds)))])
		if R.player.finished: break
	var o := R.order()
	for ai in R.pacer.ais: print("  AI %s slot=%+.2f pace=%.3f nudge=%+.3f spd=%.3f thr=%.2f lk=%.2f wrecked=%s stuckrev=%.1f zone=%.2f" % [ai.car.name, ai.slot, ai.pace, ai.nudge, ai.spd, ai.thr_cap, ai.line_k, ai.car.wrecked, ai.rev_t, ai.car.dmg.zone.f])
	print("ADAPT %s player=%.2f finished P%d est=%.3f laps=%s" % [trk, pp, o.find(R.player) + 1, R.pacer.est, ",".join(R.lap_times.map(func(x): return "%.1f" % x))])

func _drag(a: Vector2, b: Vector2) -> void:
	var t := InputEventScreenTouch.new(); t.index = 0; t.position = a; t.pressed = true; Input.parse_input_event(t)
	await _frames(1)
	for k in 10:
		var d := InputEventScreenDrag.new(); d.index = 0; d.position = a.lerp(b, (k + 1) / 10.0); d.relative = (b - a) / 10.0; d.velocity = (b - a) * 6.0
		Input.parse_input_event(d); await _frames(1)
	var u := InputEventScreenTouch.new(); u.index = 0; u.position = b; u.pressed = false; Input.parse_input_event(u)
	await _frames(1)

var shot_tag := ""
func _towtest() -> void:
	for with_lead in [false, true]:
		var grid := [{ "name": "Lead", "carId": "kestrel", "color": "1f6feb", "up": {}, "skill": 0.9 },
			{ "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null }]
		await main._on_start({ "mode": "quick", "trackId": "parco", "laps": 3, "grid": grid, "weather": "clear", "time": "day" })
		var R: Race = main.race; R.active = false; R.pacer = null
		var T: Track = R.T
		# longest straight
		var best := 0; var bl := 0; var run := 0
		for i in T.N * 2:
			if absf(T.curv[i % T.N]) < 1.0 / 400.0: run += 1
			else: run = 0
			if run > bl: bl = run; best = (i - run + 1) % T.N
		var i0 := best + 5
		var lead: Car = R.ais[0].car; var P := R.player
		var place := func(c: Car, i: int) -> void:
			i = i % T.N; var p := T.P(i, 0.0)
			c.x = p.x; c.y = p.y; c.hd = atan2(T.P(i + 1, 0).y - p.y, T.P(i + 1, 0).x - p.x); c.w = 0
			c.vx = cos(c.hd) * 30.0; c.vy = sin(c.hd) * 30.0; c.idx = i % T.N
		place.call(P, i0)
		place.call(lead, i0 + int(20.0 / T.ds) if with_lead else i0 + int(300 / T.ds))
		R.time = 10.0
		var mx := 0.0
		for f in 300:
			for c: Car in [lead, P]: c.throttle = 1.0; c.brake = 0.0; c.steer_in = 0.0
			R._tow(1.0 / 60.0)
			for c: Car in [lead, P]: c.step(1.0 / 60.0, T)
			mx = maxf(mx, P.tow)
			if with_lead and f == 50:
				R.active = true; R.paused = true
				for k in 3:
					R._draw(1.0 / 60.0); await _frames(1)
				R._trail(); main.hud.info.tow = P.tow; main.hud.info.spd = int(P.speed * 3.6); main.hud.queue_redraw(); await _frames(2)
				await _snap("tow_game" + shot_tag)
				R.active = false; R.paused = false
			if f % 60 == 59: print("  t=%ds gap=%.1fm player=%.1f lead=%.1f tow=%.2f" % [(f + 1) / 60, Vector2(lead.x - P.x, lead.y - P.y).length(), P.speed * 3.6, lead.speed * 3.6, P.tow])
		print("TOW lead=%s straight=%.0fm player=%.1f km/h lead=%.1f km/h gap=%.1fm max_tow=%.2f" % [with_lead, bl * T.ds, P.speed * 3.6, lead.speed * 3.6, (lead.prog - P.prog) * T.ds, mx])
		main.race.queue_free(); main.race = null; await _frames(2)

func _prog() -> void:
	Save.reset(); Save.S.money = 9000; Save.S.level = 7; Save.S.xp = 900
	Progress.refresh()
	# a race that ticks several challenges
	var s := { "grid": 7, "pos": 1, "dnf": false, "overtakes": 9, "clean": 3, "laps": 3, "fastest": true, "track": Save.S.ch.daily[0].track,
		"weather": "rain", "time": "night", "mode": "quick", "field": 9, "dmg": 0.01, "hits": 0 }
	var rep := Progress.award(s)
	print("PROG xp=%d levels=%s challenges=%s money=%d level=%d" % [rep.xp, JSON.stringify(rep.levels), JSON.stringify(rep.challenges), Save.S.money, Progress.level()])
	var res := [{ "name": "You", "isPlayer": true, "carName": "Kestrel 1.6", "color": "C80ADC", "dnf": false, "pos": 1, "time": 140.2 }]
	for k in 8: res.append({ "name": D.DRIVERS[k], "isPlayer": false, "carName": "Kestrel 1.6", "color": D.AI_COLORS[k], "dnf": false, "pos": k + 2, "time": 141.0 + k })
	var out := { "results": res, "playerPos": 1, "dnf": false, "best": 45.1, "dmg": null, "report": { "lost": [], "list": [] }, "rep": rep }
	main.ui.title(); await _frames(20); await _snap("p_title")
	main.ui.results(out, { "mode": "quick", "cash": 1050 }); await _frames(20); await _snap("p_results")
	main.ui.style_screen(); await _frames(20); await _snap("p_style")
	main.ui._show_page(1); await _frames(10); await _snap("p_style2")
	main.ui.challenges(); await _frames(20); await _snap("p_chal")

func _livery() -> void:
	var sr = main.showroom; main.ui_layer.visible = false; sr.set_process(false)
	var c: Dictionary = Save.S.cars[Save.S.current]
	var rims := ["ffffff", "2a2a30", "ffc23a", "e23cf0"]
	for lv in 12:
		c.paint = ["C80ADC", "1f6feb", "e5484d", "16a36a"][lv % 4]
		c.style = { "liv": lv, "p2": ["f2f2f2", "ffd23a", "222831", "f2f2f2"][lv % 4], "rim": rims[lv % 4], "txt": ["ffffff", "ffd23a", "f05cff", "5ce1ff"][lv % 4], "glow": ["", "e23cf0", "38d8ff", "ff8a1c"][lv % 4] }
		sr.refresh(true)
		sr.cam.h_offset = 0; sr.cam.position = Vector3(4.2, 2.6, 4.6); sr.cam.look_at(Vector3(0, 0.5, 0), Vector3.UP)
		await _frames(4); await _snap("liv_%02d" % lv)

func _spin() -> void:
	var sr = main.showroom
	for scr in ["title", "garage", "quick"]:
		main.ui.call(scr); await _frames(4)
		var a0: float = sr.ang
		await _drag(Vector2(150, 420), Vector2(650, 430))
		var a1: float = sr.ang
		await _drag(Vector2(1300, 300), Vector2(1600, 310))     # on the menu panel / title column
		var a2: float = sr.ang
		print("SPIN %s open-area turn=%.2f  panel turn=%.2f vel=%.2f" % [scr, a1 - a0, a2 - a1, sr.vel])
	await _frames(60)
	print("SPIN idle vel after 1s=%.2f" % sr.vel)

## QA: full races (bot player) through to the results screen; reports stuck cars, unfinished races, timings
func _soak(spec: String) -> void:
	var p := spec.split(","); var tracks: Array = p[0].split("+"); var conds := [["day", "clear"], ["night", "rain"]]
	for trk in tracks:
		for cd in conds:
			Save.S.opt.tut = true
			var grid := []
			for k in 8: grid.append({ "name": D.DRIVERS[k], "carId": ["kestrel", "vale", "kestrel", "vale"][k % 4], "color": D.AI_COLORS[k], "up": {}, "skill": 0.85 })
			grid.insert(4, { "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null })
			await main._on_start({ "mode": "quick", "trackId": trk, "laps": 2, "grid": grid, "weather": cd[1], "time": cd[0] })
			var R: Race = main.race; R.active = false
			var bot := AIDriver.new(R.player, R.T, 0.9); bot.set_pace(0.72, true); R.ais.append(bot)
			var stuck := {}; var worst_stuck := 0.0; var steps := 0; var t0 := Time.get_ticks_msec()
			var done := false
			while steps < 60 * 400:
				R._update(1.0 / 60.0); steps += 1
				if R.done and R.end_timer <= 0.05:
					R.active = true; R.finish_race(); await _frames(2); done = true; break
				if steps % 30 == 0:
					for c: Car in R.cars:
						if c.finished or c.wrecked or c.retired or R.time < 3: stuck[c] = 0.0; continue
						stuck[c] = (stuck.get(c, 0.0) + 0.5) if c.speed < 1.0 else 0.0
						worst_stuck = maxf(worst_stuck, stuck[c])
						if stuck[c] == 8.0: print("  STUCK %s t=%.0f idx=%d lat=%.1f hw=%.1f eng=%.2f thr=%.2f brk=%.2f rev=%s lost=%s wheels_off=%d hd_vs_trk=%.2f grass=%s pit=%d pt=%.1f req=%s fin=%s ret=%s" % [c.name, R.time, c.idx, R.T.lateral_at(c.idx, c.x, c.y), R.T.hw, c.dmg.engine, c.throttle, c.brake, str(c.reverse), str(c.lost), c.dmg.wheels.filter(func(w): return w.off).size(), wrapf(c.hd - atan2(R.T.ty[c.idx], R.T.tx[c.idx]), -PI, PI), str(c.wheels.any(func(w): return w.grass or w.gravel)), c.pit, c.pit_t, str(c.pit_req), str(c.finished), str(c.retired)])
				if steps % 600 == 0: await get_tree().process_frame
				if main.race == null or not is_instance_valid(R) or R.is_queued_for_deletion():
					done = true; break
			var scr: String = main.ui.screen
			if not done: print("  dbg time=%.1f player laps=%d finished=%s prog=%d fin_cars=%d" % [R.time, R.player.laps, R.player.finished, R.player.prog, R.cars.filter(func(c): return c.finished).size()])
			print("SOAK %s %s/%s: %s in %.0fs sim, worst stuck %.1fs, screen=%s, wall %.1fs" % [trk, cd[0], cd[1], "FINISHED" if done else "DID NOT FINISH", steps / 60.0, worst_stuck, scr, (Time.get_ticks_msec() - t0) / 1000.0])
			if not done and main.race != null:
				main._cleanup(); main._back_to_menu()
			await _frames(3)

## QA: a quick race played in real time where the player's car is wrecked: what the game does next
func _dnfflow(spec: String) -> void:
	var p := spec.split(",")
	if argv.has("--fresh"): Save.reset()
	Save.S.opt.tut = true
	var grid := []
	for k in 7: grid.append({ "name": D.DRIVERS[k], "carId": "kestrel", "color": D.AI_COLORS[k], "up": {}, "skill": 0.85 })
	grid.insert(3, { "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null })
	var mode := p[2] if p.size() > 2 else "quick"
	if mode.begins_with("career"):
		Save.S.money = 50000
		var ti := int(mode.split(":")[1]) if mode.contains(":") else 0
		main.ui.new_champ(ti); main.ui.race_champ(); await _frames(3)
		var wt := 0
		while (main.race == null or not main.race.active) and wt < 3000: await get_tree().process_frame; wt += 1
	else: await main._on_start({ "mode": mode, "trackId": p[0], "laps": 3, "grid": grid, "weather": "clear", "time": "day" })
	var R: Race = main.race
	var bot := AIDriver.new(R.player, R.T, 0.9); bot.set_pace(0.8, true); R.ais.append(bot)
	var t0 := Time.get_ticks_msec(); var wrecked := false
	# fast-forward to the crash (stepping by hand), then let the game run on its own from there
	R.active = false
	while R.time < 4.5: R._update(1.0 / 60.0)
	R.active = true
	while Time.get_ticks_msec() - t0 < 150000:
		await get_tree().process_frame
		if main.race == null: break
		if not wrecked and R.time > 4.0:
			wrecked = true
			if p.size() > 1 and p[1] == "explode": R.player.explode(); R.player.recompute()
			else: R.player.dmg.engine = 0.0; R.player.recompute()
			print("DNF forced at race t=%.1f wrecked=%s" % [R.time, R.player.wrecked])
		if Time.get_ticks_msec() % 3000 < 20: print("  t=%.1f done=%s end_timer=%.2f active=%s paused=%s tree_paused=%s" % [R.time, R.done, R.end_timer, R.active, R.paused, get_tree().paused])
		if wrecked and is_instance_valid(main.hud) and main.hud.dnf_ui and not has_meta("dnf_card"):
			set_meta("dnf_card", true); await _frames(5); await _snap("dnf_card")
			var act := "menu" if argv.has("--dnfmenu") else ("restart" if argv.has("--dnfagain") else "results")
			print("DNF card up at t=%.1f, pressing %s" % [R.time, act])
			var bi := ["restart", "results", "menu"].find(act)
			if argv.has("--dnftap") and main.hud.menu_btns.size() > bi and main.hud.menu_btns[bi].size() > 2: await _tap((main.hud.menu_btns[bi][2] as Rect2).get_center())
			else: main.hud.emit_signal({ "menu": "menu_pressed", "restart": "restart_pressed", "results": "results_pressed" }[act])
			await _frames(5)
			if act == "restart":
				var wt2 := 0
				while (main.race == null or not main.race.active) and wt2 < 3000: await get_tree().process_frame; wt2 += 1
				print("DNF again: new race=%s mode=%s track=%s" % [main.race != null, main.race.cfg.mode if main.race else "-", main.race.cfg.trackId if main.race else "-"])
				break
	await _frames(30)
	print("DNF after: race=%s screen=%s tree_paused=%s ui_visible=%s" % [main.race != null, main.ui.screen, get_tree().paused, main.ui_layer.visible])
	await _snap("dnf_after")
	if argv.has("--dnfnext"):
		print("DNF next: showroom refresh"); main.showroom.refresh(true); await _frames(10)
		print("DNF next: title"); main.ui.title(); await _frames(20); await _snap("dnf_title")
		print("DNF next: garage"); main.ui.garage(); await _frames(20); await _snap("dnf_garage")

## real-time race with a bot driving the player, for capturing the in-game sound with --write-movie
func _audiocap(spec: String) -> void:
	var p := spec.split(","); var secs := float(p[2]) if p.size() > 2 else 40.0
	Save.S.opt.tut = true
	var grid := []
	for k in 5: grid.append({ "name": D.DRIVERS[k], "carId": ["vale", "strata", "halcyon", "apex", "kestrel"][k], "color": D.AI_COLORS[k], "up": {}, "skill": 0.9 })
	grid.insert(5, { "name": "You", "isPlayer": true, "carId": p[1] if p.size() > 1 else "kestrel", "color": "C80ADC", "up": {}, "dmg": null })
	await main._on_start({ "mode": "quick", "trackId": p[0], "laps": 3, "grid": grid, "weather": "clear", "time": "day" })
	var R: Race = main.race
	var bot := AIDriver.new(R.player, R.T, 0.95); bot.set_pace(0.9, true); R.ais.append(bot)
	var t0 := Time.get_ticks_msec()
	for f in int(secs * 30): await get_tree().process_frame
	get_tree().quit()

func _gantry(trk: String) -> void:
	main.ui.q = { "track": trk, "laps": 3, "lvl": 1, "wx": "clear", "tm": "day" }
	main.ui.quick(); await _frames(2)
	var grid := []
	for k in 6: grid.append({ "name": D.DRIVERS[k], "carId": ["kestrel", "vale"][k % 2], "color": D.AI_COLORS[k], "up": {}, "skill": 0.9 })
	grid.insert(3, { "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null })
	await main._on_start({ "mode": "quick", "trackId": trk, "laps": 3, "grid": grid, "weather": "clear", "time": "day" })
	var R: Race = main.race
	print("BOARDS ", trk, " ", R.boards_at.size())
	R.time = -1.0
	for i in 20: R._draw(1.0 / 60.0); await get_tree().process_frame
	R.time = -1.0; R._draw(0.0)
	await _snap("gantry_game_" + trk)
	R.active = false
	var T: Track = R.T
	var a := T.P(T.N - int(26 / T.ds), 0.0); var b := T.P(0, 0.0)
	R.time = -1.0; R._start_lights()
	R.camera.position = Vector3(a.x, 7.0, a.y); R.camera.look_at(Vector3(b.x, 7.5, b.y), Vector3.UP)
	await _frames(3); await _snap("gantry_" + trk)
	if R.boards_at.size() > 0:
		var bi: int = R.boards_at[0]
		var d := T.P(bi + int(75 / T.ds), 0.0)
		var d3 := Vector3(d.x, 0.0, d.y)
		R.camera.position = d3 + Vector3(0, 70, 38); R.camera.look_at(d3, Vector3.UP)
		await _frames(3); await _snap("boards_" + trk)

## a car fired into the barrier at ~110 km/h: it should blow apart (snapshots just after)
## close-up stills of a blown-up car (car id, track, low)
func _boomshot(spec: String) -> void:
	var p := spec.split(",")
	var grid := [{ "name": "You", "isPlayer": true, "carId": p[0], "color": "C80ADC", "up": {}, "dmg": null }]
	await main._on_start({ "mode": "quick", "trackId": p[1] if p.size() > 1 else "oval_speedway", "laps": 3, "grid": grid, "weather": "clear", "time": "day" })
	var R: Race = main.race; R.active = false
	while R.time < 0.5: R._update(1.0 / 60.0)
	var P: Car = R.player
	P.explode(0.8, 0.3); P.recompute(); P.sync_visuals()
	for k in int(60 * float(p[2] if p.size() > 2 else "3.0")): R._update(1.0 / 60.0)
	R.zoom = 0; R.cam_mul = float(p[3]) if p.size() > 3 else 0.3; main.hud.visible = false
	if argv.has("--nosmoke") and Fx.i: Fx.i.visible = false
	for k in 20: R._draw(1.0 / 60.0); await get_tree().process_frame
	await _snap("boomshot1")
	P.hd += 2.2; P.sync_visuals()
	for k in 6: R._draw(1.0 / 60.0); await get_tree().process_frame
	await _snap("boomshot2")
	get_tree().quit()

func _boom() -> void:
	var grid := [{ "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null },
		{ "name": D.DRIVERS[0], "carId": "vale", "color": D.AI_COLORS[0], "up": {}, "skill": 0.9 }]
	await main._on_start({ "mode": "quick", "trackId": "harbour", "laps": 3, "grid": grid, "weather": "clear", "time": "day" })
	var R: Race = main.race; R.test_gas = true; R.test_steer = 0.0
	while R.time < 1.0: await get_tree().process_frame
	var P: Car = R.player
	# aim straight at the outside barrier
	var i: int = P.idx
	var tg := Vector2(R.T.x[(i + 1) % R.T.N] - R.T.x[i], R.T.y[(i + 1) % R.T.N] - R.T.y[i]).normalized()
	var side := Vector2(-tg.y, tg.x)
	P.hd = atan2(side.y, side.x); P.vx = side.x * 31.0; P.vy = side.y * 31.0
	R.zoom = 0
	var t1 := R.time + 0.62
	var worst := 0; var wt := 0.0; var lt := Time.get_ticks_usec(); var ex_at := -1.0
	while R.time < t1:
		await get_tree().process_frame
		var nt := Time.get_ticks_usec(); if nt - lt > worst: worst = nt - lt; wt = R.time
		if P.exploded and ex_at < 0: ex_at = R.time; print("BOOM explosion frame %.0f ms" % ((nt - lt) / 1000.0))
		lt = nt
	R.test_gas = false
	await _snap("boom")
	lt = Time.get_ticks_usec()
	t1 = R.time + 2.2
	while R.time < t1:
		await get_tree().process_frame
		var nt := Time.get_ticks_usec(); if nt - lt > worst: worst = nt - lt; wt = R.time
		if P.exploded and ex_at < 0: ex_at = R.time
		lt = nt
	print("BOOM worst frame %.0f ms at t=%.2f (exploded at %.2f)" % [worst / 1000.0, wt, ex_at])
	print("BOOM exploded=%s wrecked=%s parts_left=%d" % [P.exploded, P.wrecked, P.dmg.parts.values().filter(func(v): return v > 0).size()])
	await _snap("boom2")
	get_tree().quit()

## a rival behind a player who lifts off: it should go round, not sit behind
func _slowpass() -> void:
	var grid := [{ "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null },
		{ "name": D.DRIVERS[0], "carId": "kestrel", "color": D.AI_COLORS[0], "up": {}, "skill": 0.9 }]
	await main._on_start({ "mode": "quick", "trackId": "sands", "laps": 3, "grid": grid, "weather": "clear", "time": "day" })
	var R: Race = main.race; R.test_gas = true; R.test_steer = 0.0
	var P: Car = R.player; var o: Car = R.cars[1] if R.cars[0] == P else R.cars[0]
	while R.time < 2.0: await get_tree().process_frame
	var f := Vector2(cos(P.hd), sin(P.hd))
	o.x = P.x - f.x * 14.0; o.y = P.y - f.y * 14.0; o.hd = P.hd; o.vx = P.vx; o.vy = P.vy
	R.test_gas = false   # lift off: the player slows down
	var t1 := R.time + 8.0; var passed_at := -1.0
	while R.time < t1:
		await get_tree().process_frame
		var d := Vector2(o.x - P.x, o.y - P.y).dot(Vector2(cos(P.hd), sin(P.hd)))
		if passed_at < 0 and d > 5.0: passed_at = R.time
	print("SLOWPASS player %.0f km/h, rival %.0f km/h, passed after %s, contacts %d" % [P.speed * 3.6, o.speed * 3.6, ("%.1f s" % (passed_at - 2.0)) if passed_at > 0 else "NEVER", P.hits])
	get_tree().quit()

## side-by-side assist: player and a rival run alongside (about half a metre apart); the player steers gently
## toward the rival (an unintended drift), then firmly (a deliberate move), with the assist on and off
func _sbs() -> void:
	for case in [[0.3, true], [0.3, false], [0.95, true], [-0.3, true]]:
		Save.S.opt.sideassist = case[1]
		var grid := [{ "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null },
			{ "name": D.DRIVERS[0], "carId": "kestrel", "color": D.AI_COLORS[0], "up": {}, "skill": 0.9 }]
		await main._on_start({ "mode": "quick", "trackId": "sands", "laps": 3, "grid": grid, "weather": "clear", "time": "day" })
		var R: Race = main.race; R.test_gas = true; R.test_steer = 0.0
		while R.time < 3.0: await get_tree().process_frame
		var P: Car = R.player; var o: Car = R.cars[1] if R.cars[0] == P else R.cars[0]
		var f := Vector2(cos(P.hd), sin(P.hd)); var n := Vector2(-f.y, f.x)
		# the rival right alongside, on the side the player will steer toward (positive steer turns toward +n)
		o.x = P.x + n.x * 2.25; o.y = P.y + n.y * 2.25; o.hd = P.hd; o.vx = P.vx; o.vy = P.vy
		var h0: int = P.hits; R.assist_events = 0
		R.test_steer = case[0]
		var t1 := R.time + 2.4; var t0: float = R.time
		while R.time < t1:
			await get_tree().process_frame
			# thumb slips: short nudges toward the rival (a firm 0.95 stays held - that one is deliberate)
			if absf(case[0]) < 0.9: R.test_steer = case[0] if fmod(R.time - t0, 0.8) < 0.4 else 0.0
			if OS.get_cmdline_user_args().has("--trace"):
				var rv := Vector2(o.vx - P.vx, o.vy - P.vy)
				print("  t=%.2f gap=%.2f closing=%.2f steer=%.2f assist=%.2f hits=%d ohd=%.3f phd=%.3f" % [R.time, absf(Vector2(o.x - P.x, o.y - P.y).dot(n)) - P.W2 - o.W2, -rv.dot(n), P.steer_in, R.assist_on, P.hits, o.hd, P.hd])
		print("SBS steer=%.2f assist=%s -> contacts=%d assist_frames=%d gap_now=%.2f" % [case[0], case[1], P.hits - h0, R.assist_events,
			absf(Vector2(o.x - P.x, o.y - P.y).dot(n)) - P.W2 - o.W2])
		main.race.queue_free(); main.race = null
		await get_tree().process_frame
	Save.S.opt.sideassist = true
	get_tree().quit()

## a pile-up: after the start every car is thrown at the same spot and they keep grinding into each other;
## prints where the frame time goes (the phone profile when run with --low)
func _pileup(trk: String) -> void:
	Q.prof = true
	var grid := []
	for k in 8: grid.append({ "name": D.DRIVERS[k], "carId": D.CARS[k % 5].id, "color": D.AI_COLORS[k], "up": {}, "skill": 0.9 })
	grid.insert(4, { "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null })
	await main._on_start({ "mode": "quick", "trackId": trk, "laps": 3, "grid": grid, "weather": "clear", "time": "day" })
	var R: Race = main.race; R.govern = false
	R.ais.append(AIDriver.new(R.player, R.T, 0.9))
	while R.time < 2.5: await get_tree().process_frame
	Q.ft.clear(); Q._acc.clear(); Q._frames = 0; Q._t0 = 0
	var t_end := Time.get_ticks_msec() + 9000; var throws := 0; var mx_s := 0; var mx_p := 0.0
	var j0 := (R.player.idx + 40) % R.T.N
	while Time.get_ticks_msec() < t_end:
		if throws % 25 == 0:
			# throw everyone at the point 40 m ahead of the player, from all sides
			var cx: float = R.T.x[j0]; var cy: float = R.T.y[j0]
			for k in R.cars.size():
				var c: Car = R.cars[k]; var ang := TAU * k / R.cars.size()
				c.x = cx + cos(ang) * 9.0; c.y = cy + sin(ang) * 9.0; c.hd = ang + PI
				c.vx = -cos(ang) * 16.0; c.vy = -sin(ang) * 16.0
		throws += 1
		await get_tree().process_frame
		mx_s = maxi(mx_s, R.last_script_us); mx_p = maxf(mx_p, Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0)
	var hits := 0; var dents := 0
	for c in R.cars: hits += c.hits; dents += c.dmg.dents.size()
	print("PILEUP hits=%d dents=%d debris=%d max_script=%.1fms max_physics=%.1fms" % [hits, dents, R.fx.debris_list.size(), mx_s / 1000.0, mx_p])
	print(Q.frame_report())
	get_tree().quit()

func _crash() -> void:
	var sr = main.showroom
	var c: Car = sr.car
	c.dmg.parts.bonnet = 1.0
	c.impact(c.L2 + 0.1, -0.5, -1, 0.15, 13, "car")
	c.impact(c.L2 + 0.1, 0.4, -1, -0.1, 9, "wall")
	c.impact(0.2, c.W2 + 0.1, 0, -1, 11, "car")
	c.impact(-c.L2 - 0.1, 0.5, 1, 0, 8, "car")
	sr.set_process(false); main.ui_layer.visible = false
	for v in [["front", Vector3(4.0, 1.6, -3.6), Vector3(0.6, 0.4, 0)], ["side", Vector3(0.6, 1.2, 6.5), Vector3(0.2, 0.6, 0)], ["top", Vector3(3.4, 2.6, 1.6), Vector3(1.1, 0.5, 0)]]:
		sr.cam.h_offset = 0; sr.cam.position = v[1]; sr.cam.look_at(v[2], Vector3.UP)
		await _frames(4); await _snap("crash_" + v[0])

func _live(spec: String) -> void:
	var p := spec.split(","); var trk := p[0]; var tod := p[1] if p.size() > 1 else "day"; var wx := p[2] if p.size() > 2 else "clear"
	var secs := float(p[3]) if p.size() > 3 else 20.0
	Q.prof = true
	var grid := []
	var names := D.DRIVERS.duplicate(); var cols := D.AI_COLORS.duplicate()
	for k in 8: grid.append({ "name": names[k], "carId": ["kestrel", "vale"][k % 2], "color": cols[k], "up": {}, "skill": 0.85 + k * 0.01 })
	grid.insert(4, { "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null })
	await main._on_start({ "mode": "quick", "trackId": trk, "laps": 3, "grid": grid, "weather": wx, "time": tod })
	var R: Race = main.race
	R.ais.append(AIDriver.new(R.player, R.T, 0.9))
	Q.ft.clear()
	var ahead_sum := 0.0; var ahead_n := 0; var t_end := Time.get_ticks_msec() + int(secs * 1000)
	while Time.get_ticks_msec() < t_end:
		await get_tree().process_frame
		var P := R.player
		if P.speed > 15 and R.time > 3:
			var j := (P.idx + int(30.0 / R.T.ds)) % R.T.N
			var fwd := Vector2(R.T.lx[j] - P.x, R.T.ly[j] - P.y).normalized()
			ahead_sum += Vector2(R.cx - P.x, R.cy - P.y).dot(fwd); ahead_n += 1
	print("CAMERA_AHEAD avg_m=%.1f samples=%d (positive = camera centre is ahead of the car, towards the road 30 m on)" % [ahead_sum / maxf(1, ahead_n), ahead_n])
	var cnt := {}
	for n in R.find_children("*", "GeometryInstance3D", true, false):
		var g := n as GeometryInstance3D
		if not g.is_visible_in_tree(): continue
		var par := g.get_parent(); var key: String = g.get_class() + ":" + (par.name if par != R else "race")
		if par is Node3D and par.get_parent() is Node3D and par.get_parent() != R: key = g.get_class() + ":car-ish"
		cnt[key] = cnt.get(key, 0) + 1
	print("GEOM ", cnt)
	print(Q.frame_report())
	print("LIVEDONE pos=%d laps=%d" % [R.order().find(R.player) + 1, R.player.laps])

func _overview(trk: String) -> void:
	var grid := []
	for k in 8: grid.append({ "name": D.DRIVERS[k], "carId": "kestrel", "color": D.AI_COLORS[k], "up": {}, "skill": 0.9 })
	grid.insert(4, { "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null })
	await main._on_start({ "mode": "quick", "trackId": trk, "laps": 3, "grid": grid, "weather": "clear", "time": "day" })
	var R: Race = main.race; R.active = false
	main.hud_layer.visible = false
	var b: Rect2 = R.T.bounds
	var cam := Camera3D.new(); cam.projection = Camera3D.PROJECTION_ORTHOGONAL; cam.size = maxf(b.size.x, b.size.y * 2.16) * 1.08
	cam.far = 2000; R.add_child(cam); cam.position = Vector3(b.get_center().x, 600, b.get_center().y); cam.rotation = Vector3(-PI / 2, 0, 0); cam.make_current()
	for n in R.find_children("*", "Light3D", true, false): if n is DirectionalLight3D: (n as DirectionalLight3D).shadow_enabled = false
	R.env.fog_enabled = false
	await _frames(6)
	await _snap("ov_" + trk)
	# zoomed tiles: find points where scenery may intrude, print suspicious spots
	var bad := []
	for i in range(0, R.T.N, 2):
		for j in range(0, R.T.N, 2):
			var di: int = abs(i - j); di = mini(di, R.T.N - di)
			if di < 40: continue
			var d := Vector2(R.T.x[i] - R.T.x[j], R.T.y[i] - R.T.y[j]).length()
			if d < D.WALL * 2 + 2: bad.append([i, j, d])
	print("CLOSE_SECTIONS ", trk, " n=", bad.size(), " sample=", bad.slice(0, 6))
	var tight := []
	for i in R.T.N:
		if absf(R.T.curv[i]) > 1.0 / (D.WALL + 0.5): tight.append(i)
	var mk := 0.0
	for v in R.T.curv: mk = maxf(mk, absf(v))
	print("TIGHT ", trk, " n=", tight.size(), " minR=", 1.0 / mk)

func _camtest(trk: String) -> void:
	var grid := []
	for k in 8: grid.append({ "name": D.DRIVERS[k], "carId": "kestrel", "color": D.AI_COLORS[k], "up": {}, "skill": 0.9 })
	grid.insert(4, { "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null })
	await main._on_start({ "mode": "quick", "trackId": trk, "laps": 3, "grid": grid, "weather": "clear", "time": "day" })
	var R: Race = main.race; R.active = false
	R.ais.append(AIDriver.new(R.player, R.T, 0.9))
	var s_all := 0.0; var s_corner := 0.0; var n_all := 0; var n_corner := 0; var behind := 0
	var scr_sum := 0.0; var scr_n := 0; var scr_bad := 0; var worst := 0.0; var edge_min := 1.0; var near_edge := 0; var under_ctrl := 0
	for f in 60 * 70:
		R._update(1.0 / 60.0); R._draw(1.0 / 60.0)
		var P := R.player
		if P.speed > 15 and R.time > 3:
			var j := (P.idx + int(30.0 / R.T.ds)) % R.T.N
			var fwd := Vector2(R.T.lx[j] - P.x, R.T.ly[j] - P.y).normalized()
			var d := Vector2(R.cx - P.x, R.cy - P.y).dot(fwd)
			s_all += d; n_all += 1
			if d < 0: behind += 1
			var kmax := 0.0
			for o in range(10, 30): kmax = maxf(kmax, absf(R.T.curv[(P.idx + o) % R.T.N]))
			if kmax > 1.0 / 60.0: s_corner += d; n_corner += 1
			if kmax > 1.0 / 45.0 and f > 1500 and not args.has("_snapped"):
				args["_snapped"] = true
				for k2 in 3: await get_tree().process_frame
				await _snap("cam_corner")
			# screen space: where is the car vs the screen centre, along the on-screen direction of travel?
			var vs: Vector2 = R.get_viewport().get_visible_rect().size
			var cp := R.camera.unproject_position(Vector3(P.x, 0.5, P.y)); var ap := R.camera.unproject_position(Vector3(R.T.lx[j], 0, R.T.ly[j]))
			var dirs := (ap - cp).normalized()
			# how much road is visible ahead of the car along that direction, as a fraction of the screen
			var tmax := INF
			if absf(dirs.x) > 1e-4: tmax = minf(tmax, ((vs.x if dirs.x > 0 else 0.0) - cp.x) / dirs.x)
			if absf(dirs.y) > 1e-4: tmax = minf(tmax, ((vs.y if dirs.y > 0 else 0.0) - cp.y) / dirs.y)
			var tback := INF
			if absf(dirs.x) > 1e-4: tback = minf(tback, ((0.0 if dirs.x > 0 else vs.x) - cp.x) / -dirs.x)
			if absf(dirs.y) > 1e-4: tback = minf(tback, ((0.0 if dirs.y > 0 else vs.y) - cp.y) / -dirs.y)
			var frac := tmax / maxf(1.0, tmax + tback)
			scr_sum += frac; scr_n += 1
			if frac < 0.5: scr_bad += 1
			worst = maxf(worst, 1.0 - frac)
			var nx2 := cp.x / vs.x; var ny2 := cp.y / vs.y
			edge_min = minf(edge_min, minf(minf(nx2, 1.0 - nx2), minf(ny2, 1.0 - ny2)))
			if nx2 < 0.15 or nx2 > 0.85 or ny2 < 0.15 or ny2 > 0.85: near_edge += 1
			# controls: wheel bottom-left, pedals bottom-right (with a margin for the thumb)
			var u2 := vs.y / 390.0
			if (cp.x < 150 * u2 and cp.y > vs.y - 150 * u2) or (cp.x > vs.x - 190 * u2 and cp.y > vs.y - 140 * u2): under_ctrl += 1
	print("CAR_ON_SCREEN closest_to_edge=%.0f%% frames_within_15%%_of_edge=%d/%d frames_under_controls=%d" % [edge_min * 100, near_edge, scr_n, under_ctrl])
	print("SCREEN ahead_share avg=%.2f frames_more_behind_than_ahead=%d/%d worst_behind_share=%.2f" % [scr_sum / maxf(1, scr_n), scr_bad, scr_n, worst])
	print("CAMERA_AHEAD all=%.1fm corners=%.1fm behind_frames=%d/%d laps=%d" % [s_all / maxf(1, n_all), s_corner / maxf(1, n_corner), behind, n_all, R.player.laps])

func _pace(spec: String) -> void:
	# AI pace: distance covered by Club Cup rivals in 90 s of racing (no rendering needed)
	var p := spec.split(","); var trk := p[0]; var lvl := int(p[1]) if p.size() > 1 else 0
	var t: Dictionary = D.TIERS[lvl]
	var up := { "engine": t.aiUp, "tyres": t.aiUp, "brakes": t.aiUp, "aero": t.aiUp, "chassis": t.aiUp }
	var grid := []
	for k in 8: grid.append({ "name": D.DRIVERS[k], "carId": t.ai[k % t.ai.size()], "color": D.AI_COLORS[k], "up": up, "skill": t.skill[0] + (t.skill[1] - t.skill[0]) * k / 7.0 })
	grid.insert(4, { "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null })
	await main._on_start({ "mode": "quick", "trackId": trk, "laps": 9, "grid": grid, "weather": "clear", "time": "day" })
	var R: Race = main.race; R.active = false
	for f in 60 * 93: R._update(1.0 / 60.0)
	var dist := []
	for c in R.cars:
		if not c.is_player: dist.append(c.prog * R.T.ds)
	dist.sort()
	var avg := 0.0
	for d in dist: avg += d
	avg /= dist.size()
	var wr := 0; var st := 0
	for c in R.cars:
		if c.wrecked: wr += 1
		elif not c.is_player and c.speed < 2: st += 1
	print("WRECKS %d stopped %d" % [wr, st])
	print("PACE %s tier=%d avg_ai_m=%.0f best_ai_m=%.0f avg_speed_kmh=%.1f lap_m=%.0f" % [trk, lvl, avg, dist[dist.size() - 1], avg / 90.0 * 3.6, R.T.length])

func _scenery(trk: String) -> void:
	var grid := []
	for k in 8: grid.append({ "name": D.DRIVERS[k], "carId": "kestrel", "color": D.AI_COLORS[k], "up": {}, "skill": 0.9 })
	grid.insert(4, { "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null })
	await main._on_start({ "mode": "quick", "trackId": trk, "laps": 3, "grid": grid, "weather": "clear", "time": "day" })
	var R: Race = main.race; R.active = false; main.hud_layer.visible = false
	var i := int(R.T.N * 0.4); var p := R.T.P(i, 0)
	var cam := Camera3D.new(); cam.fov = 50; cam.far = 1500; R.add_child(cam)
	var n := Vector2(R.T.nx[i], R.T.ny[i])
	cam.position = Vector3(p.x + n.x * 60, 55, p.y + n.y * 60); cam.look_at(Vector3(p.x - n.x * 40, 0, p.y - n.y * 40), Vector3.UP); cam.make_current(); Ink.attach(cam)
	await _frames(6)
	await _snap("scenery_" + trk)

func _brake_test() -> void:
	var grid := [{ "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null }]
	await main._on_start({ "mode": "quick", "trackId": "harbour", "laps": 3, "grid": grid, "weather": "clear", "time": "day" })
	var R: Race = main.race; R.active = false
	var P := R.player
	for st: float in [0.0, 0.5, 1.0]:
		P.x = R.T.x[0]; P.y = R.T.y[0]; P.hd = atan2(R.T.ty[0], R.T.tx[0]); P.w = 0.0
		P.vx = cos(P.hd) * 33.3; P.vy = sin(P.hd) * 33.3
		P.throttle = 0.0; P.brake = 1.0; P.steer_in = st
		var dist := 0.0; var locked_frames := 0; var frames := 0; var yaw := 0.0; var h0 := P.hd
		while (frames < 2 or P.speed > 1.0) and frames < 1200:
			var ox := P.x; var oy := P.y
			P.step(1.0 / 120.0, R.T); frames += 1
			dist += Vector2(P.x - ox, P.y - oy).length()
			if P.slip >= 0.74: locked_frames += 1
		print("BRAKE steer=%.1f stop_dist=%.1fm time=%.2fs locked=%d%% heading_change=%.0fdeg" % [st, dist, frames / 120.0, 100 * locked_frames / maxi(1, frames), rad_to_deg(angle_difference(h0, P.hd))])

func _tap(pos: Vector2) -> void:
	var e := InputEventScreenTouch.new(); e.index = 0; e.position = pos; e.pressed = true
	if is_instance_valid(main.hud): main.hud._gui_input(e)
	await get_tree().process_frame
	var r := InputEventScreenTouch.new(); r.index = 0; r.position = pos; r.pressed = false
	if is_instance_valid(main.hud): main.hud._gui_input(r)
	await get_tree().process_frame; await get_tree().process_frame

func _pausequit(mode: String) -> void:
	var grid := []
	for k in 3: grid.append({ "name": D.DRIVERS[k], "carId": "kestrel", "color": D.AI_COLORS[k], "up": {}, "skill": 0.9 })
	grid.append({ "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null })
	if mode == "career":
		main.ui.new_champ(0); main.ui.race_champ()   # the real path: a championship round
		await _frames(3)
		var wt := 0
		while (main.race == null or not main.race.active) and wt < 3000: await get_tree().process_frame; wt += 1
	else:
		await main._on_start({ "mode": mode, "trackId": "harbour", "laps": 3, "grid": grid, "weather": "clear", "time": "day" })
	await _frames(20)
	var s: Vector2 = main.hud.size; var u := s.y / 390.0
	print("PQ hud size ", s, " paused_ui=", main.hud.paused_ui, " done=", main.race.done, " wrecked=", main.race.player.wrecked, " t=", main.race.time, " eng=", main.race.player.dmg.engine)
	await _tap(Vector2(s.x - 26 * u, 28 * u))
	await _frames(3)
	print("PQ after pause tap: paused_ui=", main.hud.paused_ui, " tree_paused=", get_tree().paused, " btns=", main.hud.menu_btns)
	await _snap("pq_menu")
	if main.hud.menu_btns.size() > 1 and main.hud.menu_btns[1].size() > 2:
		var r: Rect2 = main.hud.menu_btns[1][2]
		await _tap(r.get_center())
	await _frames(10)
	print("PQ after quit tap: race=", main.race, " ui_visible=", main.ui_layer.visible, " screen=", main.ui.screen, " tree_paused=", get_tree().paused)
	await _snap("pq_after")

## vertex counts of the car meshes (after welding) and how long building them takes
func _meshstat() -> void:
	for sp in D.CARS:
		var t0 := Time.get_ticks_msec()
		CarModel._cache.erase(sp.id)
		var m: Dictionary = CarModel.get_model(sp)
		var ms := Time.get_ticks_msec() - t0
		var a: Array = m.body.surface_get_arrays(0)
		var nv: int = (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size(); var ni: int = (a[Mesh.ARRAY_INDEX] as PackedInt32Array).size() if a[Mesh.ARRAY_INDEX] != null else nv
		print("MESH %s body verts=%d tris=%d build=%dms" % [sp.id, nv, ni / 3, ms])
		var tc := func(mm) -> int:
			if mm == null or not (mm is Mesh): return 0
			var t := 0
			for si in mm.get_surface_count():
				var aa: Array = mm.surface_get_arrays(si)
				t += ((aa[Mesh.ARRAY_INDEX] as PackedInt32Array).size() if aa[Mesh.ARRAY_INDEX] != null else (aa[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
			return t
		var row := []
		for k in m.parts: row.append("%s=%d" % [k, tc.call(m.parts[k])])
		for k in m.lamps: row.append("L%s=%d" % [k, tc.call(m.lamps[k])])
		for k in ["mech", "wheel", "brake", "decal", "proxy", "outline"]: if m.has(k): row.append("%s=%d" % [k, tc.call(m[k])])
		print("   ", " ".join(row))

## handling check: a car at speed, full throttle, steering stepped in; how far it slides and how quickly it settles
func _handling() -> void:
	for pl in [false, true]:
		for st in [0.5, 0.8, 0.95, 1.0]:
			var c := Car.new(D.car_by_id("kestrel"), { "name": "t", "isPlayer": pl, "color": "C80ADC", "up": {}, "dmg": null, "num": 1, "style": null })
			c.vx = 32.0; c.hd = 0.0; c.throttle = 1.0; c.steer_boost = 1.15 if pl else 1.0
			if argv.has("--loose"):
				c.weather_grip = 0.8; c.vx = 26.0
				if pl: c.loose = 0.6
			var h := 1.0 / 120.0; var max_side := 0.0; var t_turn := -1.0; var head0 := 0.0; var spd_end := 0.0; var side_end := 0.0
			for i in 360:
				c.steer_in = st if i < 240 else 0.0
				c.step(h, null)
				var lvy: float = absf(-c.vx * sin(c.hd) + c.vy * cos(c.hd))
				max_side = maxf(max_side, lvy)
				if i == 239: head0 = atan2(c.vy, c.vx); spd_end = c.speed; side_end = lvy
			print("HANDLING %s steer=%.1f path_turned_2s=%.0fdeg speed=%.1f max_slide=%.2fm/s slide_at_2s=%.2f slide_after_release=%.2f" % ["player" if pl else "old  ", st, rad_to_deg(head0), spd_end, max_side, side_end, absf(-c.vx * sin(c.hd) + c.vy * cos(c.hd))])

func _rigdbg() -> void:
	main.ui.q = { "track": "docklands", "laps": 3, "lvl": 1, "wx": "clear", "tm": "night" }
	var grid := []
	for k in 2: grid.append({ "name": D.DRIVERS[k], "carId": "kestrel", "color": D.AI_COLORS[k], "up": {}, "skill": 0.9 })
	await main._on_start({ "mode": "quick", "trackId": "docklands", "laps": 3, "grid": grid + [{ "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null }], "weather": "clear", "time": "night" })
	await _frames(5)
	var c: Car = main.race.cars[0]
	var mi: MeshInstance3D = c.rig.mi
	var a: Array = mi.mesh.surface_get_arrays(0)
	var u2: PackedVector2Array = a[Mesh.ARRAY_TEX_UV2]
	var seen := {}
	for v in u2: seen[int(floor(v.x / 4.0 + 0.5))] = seen.get(int(floor(v.x / 4.0 + 0.5)), 0) + 1
	print("RIG groups ", seen, " first ", u2.slice(0, 8), " visible=", mi.visible, " state=", c.rig.state)
	for k in ["head", "tail", "beam", "head_col", "tail_col"]: print("RIG ", k, "=", (c.rig.mat as ShaderMaterial).get_shader_parameter(k))
	for cc in main.race.cars:
		cc.rig.state = ["x"]
	await _frames(2)
	for cc in main.race.cars:
		(cc.rig.mat as ShaderMaterial).set_shader_parameter("tail", Vector4(1, 1, 6, 6)); cc.rig.state = [1, 1, 6, true, true]
	main.race.active = false
	await _frames(3)
	await _snap("rigdbg")
	for cc in main.race.cars: cc.rig.mi.visible = false
	await _frames(3)
	await _snap("rigdbg_off")
	await _frames(5)
	print("STATICDRAWS ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_DRAW_CALLS_IN_FRAME), " prims ", RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_TOTAL_PRIMITIVES_IN_FRAME))

func _puffs() -> void:
	await main._on_start({ "mode": "quick", "trackId": "harbour", "laps": 3, "grid": [{ "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null }], "weather": "clear", "time": "day" })
	await _frames(30)
	var R: Race = main.race; var P: Car = R.player
	for f in 40:
		for k in 3:
			R.fx.puff(P.x - 3 + randf() * 2, P.y + (randf() - 0.5) * 3, 0.4, k == 0, 0, 0)
			R.fx.dust(P.x + 3 + randf() * 2, P.y + (randf() - 0.5) * 3, 0, 0)
		await _frames(1)
	await _snap("puffs")

## reference laps for the time-trial medals: a fast AI driver in each car on each track (dry, day, no upgrades),
## driving the player's own handling. Prints a REF table for trial.gd.
func _reftimes() -> void:
	var cars_ids: Array = D.CARS.map(func(c): return c.id)
	var only := str(args.get("reftimes", ""))
	var out := []
	for t in D.TRACKS:
		if only != "" and only != "true" and not only.split(",").has(t.id): continue
		for cid in cars_ids:
			var g := [{ "name": "You", "isPlayer": true, "carId": cid, "color": "C80ADC", "up": {}, "dmg": null }]
			await main._on_start({ "mode": "trial", "trackId": t.id, "laps": 3, "grid": g, "weather": "clear", "time": "day", "targets": [], "pb": 0.0 })
			var R: Race = main.race
			R.ais.append(AIDriver.new(R.player, R.T, 1.0))
			var steps := 0
			var t0 := Time.get_ticks_msec()
			while R.active and not R.player.finished and steps < 60 * 400:
				R._update(1.0 / 60.0); steps += 1
			var bl: float = R.run_best
			out.append('"%s/%s": %.2f' % [t.id, cid, bl])
			print("REFLAP %s %s %.2f laps=%s" % [t.id, cid, bl, str(R.lap_times)])
			main._cleanup(); main._back_to_menu()
			await _frames(2)
	print("REFTABLE {" + ", ".join(out) + "}")

## time trial end to end: run 1 sets a best lap (AI-driven), run 2 races its ghost; screenshots of the ghost and
## the gap on the HUD, and of the results screen
func _trialflow() -> void:
	Save.S.current = "kestrel"
	for run in 2:
		main.ui._trial_go("harbour")
		await _frames(2)
		var R: Race = main.race
		R.ais.append(AIDriver.new(R.player, R.T, 0.95 if run == 0 else 0.9))
		var steps := 0
		while R.active and not R.player.finished and steps < 60 * 300:
			R._update(1.0 / 60.0); steps += 1
			if run == 1 and R.player.laps == 1 and R.time - R.lap_start > 20.0 and steps % 30 == 0:
				R._draw(1.0 / 60.0); break
		if run == 1:
			R.cx = R.player.x; R.cy = R.player.y; R.cvx = 0; R.cvy = 0; R.svx = 0; R.svy = 0; R.look_x = 0; R.look_y = 0
			R.lap_start = R.time - (R._gh_k - 8) * Trial.GHOST_DT   # (test only) pull the ghost alongside to look at it
			for k in 30: R._draw(1.0 / 60.0)   # camera onto the car after the fast-forward
			await _frames(4)
			print("TRIALHUD delta=%.2f has=%s ghost_vis=%s pb=%.2f ghost=%s player=(%.1f,%.1f) aabb=%s" % [R.delta, R.has_delta, R.ghost_car.visible, float(R.cfg.get("pb", 0.0)), R.ghost_car.global_position, R.player.x, R.player.y, R.ghost_car.get_aabb()])
			R.trial = false   # (test only) freeze the ghost next to the car to look at it
			R.ghost_car.visible = true; R.ghost_car.transform = Transform3D(Basis(Vector3.UP, -R.player.hd), Vector3(R.player.x + 3.0, 0, R.player.y + 3.0))
			await _frames(3)
			await _snap("trial_ghost")
			R.trial = true
			while R.active and not R.player.finished and steps < 60 * 400:
				R._update(1.0 / 60.0); steps += 1
		R.finish_race()
		await _frames(6)
		print("TRIALRUN %d best=%.2f pb=%.2f medal=%d money=%d" % [run, R.run_best if is_instance_valid(R) else -1.0, Trial.best("harbour"), Trial.medal("harbour"), Save.S.money])
		await _snap("trial_results_%d" % run)
	main.ui.trials(); await _frames(4); await _snap("trial_menu")
	main.ui.daily_race(); await _frames(4); await _snap("daily_menu")
	main.ui.title(); await _frames(4); await _snap("title_new")

func _trialstart() -> void:
	main.ui._trial_go("harbour")
	await _frames(40)
	print("CAM ", main.race.camera.global_position, " cur=", main.race.camera.current, " vpcam=", get_viewport().get_camera_3d())
	await _snap("trial_start")

## app-icon renders: the real car alone on a transparent background, at a few angles.
## --iconcar=yaw,elev,dist,paint,liv[,fov]   -> /tmp/ic_<yaw>_<elev>_<liv>.png (2048², alpha)
func _iconcar(spec: String) -> void:
	main.ui.visible = false; main.showroom.visible = false
	var p := spec.split(",")
	var yaw := float(p[0]); var elev := float(p[1]); var dist := float(p[2]); var paint := p[3]; var liv := int(p[4])
	var fov := float(p[5]) if p.size() > 5 else 24.0
	var vp := SubViewport.new(); vp.size = Vector2i(2048, 2048); vp.transparent_bg = true; vp.own_world_3d = true
	vp.msaa_3d = Viewport.MSAA_4X; vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS; add_child(vp)
	var w := Node3D.new(); vp.add_child(w)
	var we := WorldEnvironment.new(); var env := Environment.new(); we.environment = env; w.add_child(we)
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR; env.ambient_light_color = Color(0.7, 0.72, 0.92); env.ambient_light_energy = float(OS.get_environment("ICAMB")) if OS.get_environment("ICAMB") != "" else 0.3
	env.tonemap_mode = Environment.TONE_MAPPER_ACES; env.tonemap_exposure = 0.9
	var key := DirectionalLight3D.new(); key.light_energy = float(OS.get_environment("ICKEY")) if OS.get_environment("ICKEY") != "" else 2.0; key.light_color = Color(1.0, 0.95, 0.88); key.shadow_enabled = false
	key.look_at_from_position(Vector3(float(p[6]) if p.size() > 6 else -4.0, 9, float(p[7]) if p.size() > 7 else 3.0), Vector3.ZERO, Vector3.UP); w.add_child(key)
	var rim := DirectionalLight3D.new(); rim.light_energy = 0.8; rim.light_color = Color(0.85, 0.8, 1.0)
	rim.look_at_from_position(Vector3(5, 3, -6), Vector3.ZERO, Vector3.UP); w.add_child(rim)
	var st := { "liv": liv, "p2": "f6f0e4", "rim": "f6f0e4", "txt": "f6f0e4", "glow": "c25bd6" } if liv > 0 else {}
	var car := Car.new(D.car_by_id("kestrel"), { "name": "You", "color": paint, "up": {}, "dmg": null, "style": st })
	car.build_visual(w, load("res://tex/scratch.png"), load("res://tex/crack.png"), load("res://tex/num_1.png"), load("res://tex/banner.png"))
	if OS.get_environment("ICGROUND") != "":
		key.shadow_enabled = true; key.directional_shadow_max_distance = 40.0
		var mk := func(sz: Vector3, at: Vector3, col: String) -> void:
			var m := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = sz; m.mesh = bm
			var sm := StandardMaterial3D.new(); sm.albedo_color = Color.html(col) * float(OS.get_environment("ICGK") if OS.get_environment("ICGK") != "" else "0.4"); sm.roughness = 0.95; sm.metallic_specular = 0.0; m.material_override = sm
			m.position = at; w.add_child(m)
		mk.call(Vector3(200, 0.1, 9.0), Vector3(0, -0.05, 0), "6f6b7a")
		mk.call(Vector3(200, 0.1, 200), Vector3(0, -0.07, 0), "7d9a66")
		for i in range(-60, 60):
			for sd in [-1, 1]:
				mk.call(Vector3(1.2, 0.08, 0.7), Vector3(i * 1.2 + 0.6, -0.01, sd * 4.85), "e0786c" if i % 2 == 0 else "f6f0e4")
		for i in range(-20, 20):
			mk.call(Vector3(2.0, 0.02, 0.14), Vector3(i * 5.0, 0.0, 0), "f6f0e4")
	car.lights_on = OS.get_environment("ICLIGHTS") != ""; car.night = car.lights_on
	car.render(1.0)
	var cam := Camera3D.new(); cam.fov = fov; w.add_child(cam)
	var a := deg_to_rad(yaw); var e := deg_to_rad(elev)
	cam.position = Vector3(cos(a) * cos(e), sin(e), sin(a) * cos(e)) * dist + Vector3(0, 0.45, 0)
	cam.look_at(Vector3(0, 0.45, 0), Vector3.UP); cam.make_current()
	await _frames(12); await RenderingServer.frame_post_draw
	var img := vp.get_texture().get_image()
	var out := "/tmp/ic_%s_%s_%s_%d.png" % [p[0], p[1], paint, liv]
	img.save_png(out); print("SHOT ", out)
	get_tree().quit()

## writes models/lod_*.bin for every car: body, merged one-draw body, four-wheel set (run in the editor binary)
func _genlods() -> void:
	main.ui.visible = false
	var w := Node3D.new(); add_child(w)
	for spec in D.CARS:
		var car := Car.new(spec, { "name": "x", "color": "C80ADC", "up": {}, "dmg": null, "style": {} })
		car.in_race = true
		car.model = CarModel.get_model(spec); var m: Dictionary = car.model
		print("LOD ", Lod.generate(m.body, spec.id + "_body"))
		print("LOD ", Lod.generate(car._merge_mesh(), spec.id + "_merged"))
		print("LOD ", Lod.generate(car._wheels4_mesh(), spec.id + "_wheels4"))
		print("LOD ", Lod.generate(m.wheel, spec.id + "_wheel"))
	get_tree().quit()

## the first seconds after the lights: snapshots of the whole pack
func _startseq(trk: String) -> void:
	var grid := []
	for k in 8: grid.append({ "name": D.DRIVERS[k], "carId": D.CARS[k % 5].id, "color": D.AI_COLORS[k], "up": {}, "skill": 0.75 + 0.03 * k })
	grid.insert(4, { "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null })
	await main._on_start({ "mode": "quick", "trackId": trk, "laps": 3, "grid": grid, "weather": "clear", "time": "day" })
	var R: Race = main.race; R.zoom = 2
	R.ais.append(AIDriver.new(R.player, R.T, 0.85))
	var marks := [0.6, 1.6, 2.8, 4.5]; var mi := 0
	var hits0 := 0
	while mi < marks.size():
		R._update(1.0 / 60.0)
		if R.time >= marks[mi]:
			R.cx = R.player.x; R.cy = R.player.y
			for i in 6:
				R._draw(1.0 / 60.0); await get_tree().process_frame
			var h := 0
			for c in R.cars: h += c.hits
			print("START t=%.1f hits=%d" % [R.time, h])
			await _snap("start_%d" % mi); mi += 1
	get_tree().quit()

## one race moment for look comparisons: --styleframe=trk,tod,wx,secs,zoom -> /tmp/g_sf_<trk>_<tod>_<wx>.png
func _styleframe(spec: String) -> void:
	var p := spec.split(",")
	var grid := []
	var nsf: int = D.rivals_for(String(D.track_by_id(p[0]).get("kind", "road")))
	for k in nsf: grid.append({ "name": D.DRIVERS[k], "carId": ["kestrel", "vale"][k % 2], "color": D.AI_COLORS[k], "up": {}, "skill": 0.8 + 0.01 * k })
	grid.insert(9 if nsf > 8 else 5, { "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null })
	await main._on_start({ "mode": "quick", "trackId": p[0], "laps": 3, "grid": grid, "weather": p[2], "time": p[1] })
	var R: Race = main.race; R.zoom = int(p[4])
	if p.size() > 6: R.cam_mul = float(p[6])
	var sfb := AIDriver.new(R.player, R.T, 0.95); R.ais.append(sfb)
	if R.T.kind == "oval": sfb.set_pace(0.95, true)
	if argv.has("--hurt"):
		R.player.dmg.zone.f = 0.35; R.player.dmg.zone.l = 0.15; R.player.dmg.engine = 0.82; R.player.dmg.wheels[1].hp = 0.6
	var pshot := -1
	for a3 in argv: if a3.begins_with("--pitshot="): pshot = int(a3.substr(10))
	if pshot >= 0 and R.pits != null:
		R.player.pit_req = true; R.player.pit_svc = "4"
		for k in 4: R.cars[(k * 3 + 1) % R.cars.size()].pit_req = true
	var czshot := -1
	for a4 in argv: if a4.begins_with("--czshot="): czshot = int(a4.substr(9))
	if czshot >= 0 and R.caution != null:
		while R.time < float(p[3]): R._update(1.0 / 60.0)
		var od4 := R.order(); var vc4: Car = od4[mini(5, od4.size() - 1)]
		if vc4.is_player: vc4 = od4[mini(6, od4.size() - 1)]
		vc4.dmg.engine = 0.0; vc4.wrecked = true
		var cz4: Caution = R.caution
		while R.time < 600.0 and not (cz4.phase >= czshot and cz4.t_phase > (1.0 if czshot != 1 else 3.0) and (czshot != 2 or cz4.pc_state == 2)): R._update(1.0 / 60.0)
		print("CZSHOT phase %d pc %d t %.1f" % [cz4.phase, cz4.pc_state, R.time])
		if argv.has("--pcview"): R.player = cz4.pc; R.paused = true
	if argv.has("--wallhit") and R.pits != null:
		# fire the player at the pit wall from the track side and from pit road: it must never get through
		while R.time < float(p[3]): R._update(1.0 / 60.0)
		for side: float in [-1.0, 1.0]:
			var Pw := R.player; var pt: Pits = R.pits
			var bi := int(wrapf(pt.S0 + pt.RIN + 60.0, 0.0, R.T.N * R.T.ds) / R.T.ds) % R.T.N
			var q := R.T.P(bi, pt.isg * (pt.WALL + side * 3.0))
			var th := atan2(R.T.ty[bi], R.T.tx[bi]); var into := -side * pt.isg
			var tn := Vector2(R.T.nx[bi], R.T.ny[bi]) * into
			var dv := (Vector2(R.T.tx[bi], R.T.ty[bi]) * cos(0.45) + tn * sin(0.45)).normalized()
			Pw.x = q.x; Pw.y = q.y; Pw.px = q.x; Pw.py = q.y; Pw.hd = atan2(dv.y, dv.x); Pw.phd = Pw.hd
			Pw.vx = dv.x * 55.0; Pw.vy = dv.y * 55.0; Pw.idx = bi; Pw.spin_t = 0.0
			var worst := -99.0
			for k in 120:
				R._update(1.0 / 60.0)
				var lq: float = pt.isg * R.T.lateral_at(Pw.idx, Pw.x, Pw.y)
				worst = maxf(worst, (lq - pt.WALL) * -side)
			print("WALLHIT from %s: deepest past the wall line %.2f m (car half width %.2f), wall hits %d" % ["track" if side < 0 else "pit road", worst, Pw.W2, Pw.wall_hits])
	if argv.has("--dmgshot"):
		# grind the player's car along the outside wall at oval speed, then a proper hit: look at what's left
		while R.time < float(p[3]): R._update(1.0 / 60.0)
		var Pd := R.player
		for k in 240:
			var bi := Pd.idx
			var osg := -R.T.turn_sg
			var lq := osg * R.T.lateral_at(bi, Pd.x, Pd.y)
			var tg := Vector2(R.T.tx[bi], R.T.ty[bi]); var nn := Vector2(R.T.nx[bi], R.T.ny[bi]) * osg
			var dv := (tg + nn * 0.035).normalized()
			if k == 0:
				var q := R.T.P(bi, osg * (R.T.wall(bi, osg) - 1.2))
				Pd.x = q.x; Pd.y = q.y
			Pd.hd = atan2(dv.y, dv.x); Pd.vx = dv.x * 52.0; Pd.vy = dv.y * 52.0; Pd.w = 0.0; Pd.spin_t = 0.0
			R._update(1.0 / 60.0)
		print("DMG after scrape: dents %d parts %s wheels %s" % [Pd.dmg.dents.size(), str(Pd.dmg.parts), str(Pd.rub_w)])
		var t6 := R.time
		while R.time < t6 + 1.5: R._update(1.0 / 60.0)
		R.paused = true
	if argv.has("--spinshot"):
		while R.time < float(p[3]): R._update(1.0 / 60.0)
		var P5 := R.player; P5.w += 2.6; P5.spin_t = 1.0
		var t5 := R.time
		var msl := 0.0; var lostn := 0
		while R.time < t5 + 2.2:
			R._update(1.0 / 60.0)
			for W6 in P5.wheels: msl = maxf(msl, W6.slip)
			if P5.lost: lostn += 1
		print("SPIN maxslip %.2f lost frames %d" % [msl, lostn])
		print("SKIDS live %d done %d old %d" % [R.fx.skid_live.size(), R.fx.skid_done.size(), R.fx.skid_old.size()])
		for rb in R.fx.skid_live.slice(0, 3): print("  rib pts %d mi %s first %s" % [rb.pts.size(), str(rb.mi), str(rb.pts[0])])
		R.paused = true
	var pnear := argv.has("--pitnear")
	if pnear and R.pits != null:
		R.player.pit_req = true
		while R.time < 400.0 and (R.time < float(p[3]) or not (R.player.pit_ahead < 170.0 and R.player.pit_ahead > 120.0)): R._update(1.0 / 60.0)
		var Pz := R.player
		if R.caution != null: print("PITNEAR cz phase %d t %.0f count %d pit %d req %s laps %d/%d" % [R.caution.phase, R.caution.t, R.caution.count, Pz.pit, str(Pz.pit_req), Pz.laps, R.cfg.laps])
		print("PITNEAR lat %.1f isg %d n (%.2f %.2f) t (%.2f %.2f) ahead %.0f hw %.1f" % [Pz.lat_now, R.T.turn_sg, R.T.nx[Pz.idx], R.T.ny[Pz.idx], R.T.tx[Pz.idx], R.T.ty[Pz.idx], Pz.pit_ahead, R.T.hw])
	var pat := -1.0
	for a5 in argv: if a5.begins_with("--pitat="): pat = float(a5.substr(8))
	var at_ok := func() -> bool:
		if pat < 0.0: return true
		var rr: float = R.pits.rel(R.player)
		if rr > R.pits.lapm - 40.0: rr -= R.pits.lapm
		return R.player.pit == 1 and rr >= pat
	while R.time < float(p[3]) or (pshot >= 0 and R.time < 400.0 and not (R.player.pit == pshot and (pshot != 2 or R.player.pit_t > 3.0) and at_ok.call())): R._update(1.0 / 60.0)
	if argv.has("--progs"):
		for c in R.order(): print("PROG %s prog=%d laps=%d idx=%d spd=%.0f fwd=%.0f hd=%.2f thd=%.2f" % [c.name, c.prog, c.laps, c.idx, c.speed, c.fwd_speed, c.hd, atan2(R.T.ty[c.idx], R.T.tx[c.idx])])
	if p.size() > 5 and (p[5] == "pitin" or p[5] == "pitout" or p[5] == "corner" or p[5] == "pitlane"):
		# park the player somewhere to look at: the pit entry, the pit exit, or the middle of the tightest turn
		var bi2 := 0; var la2 := 0.0
		if p[5] == "corner":
			for i in R.T.N: if absf(R.T.curv[i]) > absf(R.T.curv[bi2]): bi2 = i
		elif R.pits != null:
			var rr := 25.0 if p[5] == "pitin" else (R.pits.RIN + 20.0 if p[5] == "pitlane" else R.pits.lane_len + 50.0)
			bi2 = int(wrapf(R.pits.S0 + rr, 0.0, R.T.N * R.T.ds) / R.T.ds) % R.T.N; la2 = R.T.turn_sg * R.T.hw * 0.4
		var q2 := R.T.P(bi2, la2)
		R.player.x = q2.x; R.player.y = q2.y; R.player.px = q2.x; R.player.py = q2.y; R.player.vx = 0; R.player.vy = 0
		R.player.hd = atan2(R.T.ty[bi2], R.T.tx[bi2]); R.player.phd = R.player.hd; R.player.idx = bi2
		R.paused = true
		for i in 10:
			R._draw(1.0 / 60.0); await get_tree().process_frame
	if p.size() > 5 and p[5] == "kerb":   # park the player on the tightest corner's apex, to look at the kerbs
		var bi := 0
		for i in R.T.N: if absf(R.T.curv[i]) > absf(R.T.curv[bi]): bi = i
		var q := R.T.P(bi, 0.0)
		R.player.x = q.x; R.player.y = q.y; R.player.ix = q.x; R.player.iy = q.y; R.player.vx = 0; R.player.vy = 0
		R.player.hd = R.T.yaw(bi)
		R.paused = true
		for i in 10:
			R._draw(1.0 / 60.0); await get_tree().process_frame
	for i in 10:
		if not R.paused: R._update(1.0 / 60.0)
		R._draw(1.0 / 60.0); await get_tree().process_frame
	if argv.has("--shdbg"): print("SHDBG sundir ", -R.sun.global_transform.basis.z, " perf ", Q.perf, " res ", get_viewport().scaling_3d_scale, " sun shadow ", R.sun.shadow_enabled, " dist ", R.sun.directional_shadow_max_distance, " q ", R.qlvl, " cam ", R.camera.global_position, " car ", Vector2(R.player.x, R.player.y))
	R.paused = true
	for i in 3: await get_tree().process_frame
	await _snap("sf_%s_%s_%s" % [p[0], p[1], p[2]])
	get_tree().quit()

## every circuit: count barrier self-crossings / crossings between barriers (should be 0)
func _wallcheck() -> void:
	for td in D.TRACKS:
		var T := Track.new(td)
		var segs := []
		for sgi in 2:
			var sg := 1.0 if sgi == 0 else -1.0
			for i in T.N:
				segs.append([T.P(i, sg * T.wall(i, sg)), T.P(i + 1, sg * T.wall((i + 1) % T.N, sg)), sgi, i])
		var hits := 0
		for p in segs.size():
			for q in range(p + 1, segs.size()):
				var A: Array = segs[p]; var B: Array = segs[q]
				if A[2] == B[2]:
					var di: int = absi(int(A[3]) - int(B[3])); di = mini(di, T.N - di)
					if di <= 1: continue
				if ((A[0] as Vector2) - B[0]).length() > 20.0: continue
				if Track._seg_hit(A[0], A[1], B[0], B[1]): hits += 1
		var mn := 99.0
		for i in T.N: mn = minf(mn, minf(T.wp[i], T.wn[i]))
		# corners: tightest radius the barrier line turns through (over 3 steps, so sampling noise doesn't count)
		var minr := 999.0; var wi := 0; var ws := 0
		for sgi in 2:
			var sg := 1.0 if sgi == 0 else -1.0
			for i in T.N:
				var a: Vector2 = T.P(i, sg * T.wall(i, sg)); var b: Vector2 = T.P(i + 3, sg * T.wall((i + 3) % T.N, sg)); var c: Vector2 = T.P(i + 6, sg * T.wall((i + 6) % T.N, sg))
				var d1 := (b - a).length(); var d2 := (c - b).length(); var d3 := (c - a).length()
				var cr := absf((b - a).cross(c - a))
				var r := d1 * d2 * d3 / (2.0 * cr) if cr > 1e-6 else 999.0
				if (b - a).dot(c - b) < 0.0: r = 0.0   # folds back on itself
				if r < minr: minr = r; wi = i + 3; ws = int(sg)
		print("WALLS %s crossings=%d min_off=%.1f min_radius=%.1fm @%d side %d" % [td.id, hits, mn, minr, wi, ws])
	get_tree().quit()


## oval pack racing numbers: how much of the time cars run in a draft, how often they change lanes, contact, and
## the player driving by lane flicks only (no bot): a flick every few seconds, alternating sides
func _packstat(trk: String) -> void:
	var grid := []
	var names := D.DRIVERS.duplicate(); var cols := D.AI_COLORS.duplicate()
	for k in (0 if argv.has("--solo") else (1 if argv.has("--duo") else (3 if argv.has("--trio") else 19))): grid.append({ "name": names[k], "carId": "kestrel", "color": cols[k % cols.size()], "up": {}, "skill": 0.82 + (k % 10) * 0.015 })
	grid.insert(0 if argv.has("--leader") else mini(9, grid.size()), { "name": "You", "isPlayer": true, "carId": "kestrel", "color": "C80ADC", "up": {}, "dmg": null })
	var plaps := 30; var psecs := 90
	for av in argv:
		if av.begins_with("--plaps="): plaps = int(av.substr(8))
		if av.begins_with("--psecs="): psecs = int(av.substr(8))
	await main._on_start({ "mode": "quick", "trackId": trk, "laps": plaps, "grid": grid, "weather": "clear", "time": "day" })
	var R: Race = main.race; R.active = false
	var pbot := AIDriver.new(R.player, R.T, 0.9)
	if argv.has("--ovalinfo"):
		var Ls := R.T.lanes(); var ln := "OVALINFO %s top %.0f km/h, len %.0f m | corner min per lane:" % [trk, R.player.top_speed() * 3.6, R.T.N * R.T.ds]
		for k in Ls.size():
			var mn := 1e9
			for v in (pbot.lane_prof[k] as PackedFloat32Array): mn = minf(mn, v)
			ln += " %.1f:%.0f" % [Ls[k], mn * 3.6]
		var mnw := 1e9; var mxw := 0.0
		for i in R.T.N: mnw = minf(mnw, R.T.wall(i, R.T.turn_sg)); mxw = maxf(mxw, R.T.wall(i, R.T.turn_sg))
		ln += " | inner wall %.1f..%.1f hw %.1f" % [mnw, mxw, R.T.hw]
		print(ln); get_tree().quit(); return
	if argv.has("--botpack"): R.ais.append(pbot)
	else: R.test_gas = true
	if argv.has("--pitsim") and R.pits != null: R.pits.auto_player = true
	var stops := {}; var dry := {}; var minfuel := {}; var pstate := {}
	var lanes := {}; var changes := 0; var draft_t := 0.0; var samples := 0; var hits0 := 0
	for c in R.cars: hits0 += c.hits; lanes[c] = -1
	var smart_t := 0.0; var smart_tgt := 0.0; var upd_us := 0; var first_pass := -1.0
	var steps := 0; var flick := 0.0; var fl_dir := 1.0; var p_changes := 0; var last_pl := -1
	var err_turn := 0.0; var n_turn := 0; var n_big := 0
	var err_sum := 0.0; var err_n := 0; var err_max := 0.0; var ai_lane := {}; var ai_moves := 0
	var czat := []
	for av in argv: if av.begins_with("--czat="): for v in av.substr(7).split(","): czat.append(int(v))
	while steps < 60 * psecs:
		var t := steps / 60.0
		R.test_steer = 99.0
		# (forced yellows, to test restarts)
		if czat.has(steps / 60) and steps % 60 == 0 and R.caution != null and R.caution.phase == 0:
			R.caution._caution(R.order()[5], "test"); print("  FORCED caution t=%.0f" % t)
		if argv.has("--spintest"):
			var vic: Car = R.order()[6] if R.order().size() > 6 else R.player
			if steps == 25 * 60:
				vic.w += 2.2; vic.spin_t = 1.0; print("  SPIN kick %s spd %.0f" % [vic.name, vic.speed * 3.6])
				set_meta("vic", vic); set_meta("h0", vic.hd); set_meta("hp", vic.hd); set_meta("rot", 0.0)
			if has_meta("vic") and steps % 15 == 0:
				var v2: Car = get_meta("vic")
				set_meta("rot", float(get_meta("rot")) + wrapf(v2.hd - float(get_meta("hp")), -PI, PI)); set_meta("hp", v2.hd)
				if steps < 25 * 60 + 60 * 40 and (steps < 25 * 60 + 60 * 8 or steps % 60 == 0):
					var th := atan2(R.T.ty[v2.idx], R.T.tx[v2.idx])
					print("  spin t=%.2f spd %.0f rot %.0f deg  vs-track %.0f  lost %s lat %.1f w %.2f" % [t, v2.speed * 3.6, rad_to_deg(float(get_meta("rot"))), rad_to_deg(wrapf(v2.hd - th, -PI, PI)), str(v2.lost), v2.lat_now, v2.w])
		if argv.has("--leader") or argv.has("--human"):
			# a decent driver: holds the gas, lifts/brakes for a turn it can't take flat at its height on the banking
			var P3: Car = R.player
			if P3.idx >= 0:
				var jj := (P3.idx + 3) % R.T.N
				var lim: float = (pbot.lane_prof[R.T.lane_near(P3.lat_now)] as PackedFloat32Array)[jj] * sqrt(1.0 + 0.45 * P3.aero_k) * 1.01
				R.test_pedal = Vector2(1.0, 0.0) if P3.speed < lim else (Vector2(0.0, 0.0) if P3.speed < lim + 2.0 else Vector2(0.0, 0.5))
		if argv.has("--block") and steps % 6 == 0 and t > 6.0:
			# a human defending: back to the inside, but move over on whoever's coming up alongside behind
			var P4: Car = R.player; var Ls2 := R.T.lanes(); var want := Ls2[0] if R.T.turn_sg < 0 else Ls2[Ls2.size() - 1]
			var lapm2 := R.T.N * R.T.ds
			for o: Car in R.cars:
				if o == P4 or o.wrecked: continue
				var dd := wrapf((o.prog - P4.prog) * R.T.ds, -lapm2 / 2.0, lapm2 / 2.0)
				if dd < -3.0 and dd > -18.0 and o.speed > P4.speed + 0.5 and absf(o.lat_now - P4.lat_now) > 2.0 and absf(o.lat_now - P4.lat_now) < 7.0:
					want = clampf(o.lat_now, -R.T.hw + 1.4, R.T.hw - 1.4); break
			R.p_lane_lat = move_toward(R.p_lane_lat, want, 6.5 * 0.1)
		if argv.has("--leader"):
			if steps % 300 == 0:
				var od := R.order(); var ln := "  leader t=%.0f pos %d spd %.0f lat %.1f ak %.2f |" % [t, od.find(R.player) + 1, R.player.speed * 3.6, R.player.lat_now, R.player.aero_k]
				for q in mini(6, od.size()):
					var cq: Car = od[q]
					ln += " %s gap%.0f lat%.1f v%.0f ak%.2f tn%d;" % [("P" if cq.is_player else str(q + 1)), (R.player.prog - cq.prog) * R.T.ds, cq.lat_now, cq.speed * 3.6, cq.aero_k, cq.train_n]
				print(ln)
			if first_pass < 0 and t > 8.0 and R.order().find(R.player) > 0: first_pass = t; print("  leader passed at t=%.1f" % t)
			var ld0: Car = R.order()[0]
			if ld0 == R.player: set_meta("p1t", float(get_meta("p1t", 0.0)) + 1.0 / 60.0)
			set_meta("tt", float(get_meta("tt", 0.0)) + 1.0 / 60.0)
			if t > 8.0 and has_meta("ld") and get_meta("ld") != ld0: set_meta("ldchg", int(get_meta("ldchg", 0)) + 1)
			set_meta("ld", ld0)
			if t > 8.0 and int(t * 60.0) % 60 == 0:
				var od := R.order(); var sg := ""
				for q in od: sg += "%s," % q.name.substr(0, 2)
				if has_meta("od_prev"):
					var pv: Array = get_meta("od_prev"); var sw := 0
					for q in od.size(): if q < pv.size() and pv[q] != od[q]: sw += 1
					set_meta("swaps", int(get_meta("swaps", 0)) + sw)
				set_meta("od_prev", od)
				for q in od:
					if q.train_n > 1:
						var rk := "akl" if q.train_head == q else "akf"
						set_meta(rk, float(get_meta(rk, 0.0)) + q.aero_k); set_meta(rk + "n", int(get_meta(rk + "n", 0)) + 1)
			if t > 8.0:
				set_meta("lead_n", int(get_meta("lead_n", 0)) + 1)
				if R.order().find(R.player) == 0: set_meta("lead_p1", int(get_meta("lead_p1", 0)) + 1)
				set_meta("lead_pos", int(get_meta("lead_pos", 0)) + R.order().find(R.player) + 1)
		# the player: a flick held 0.2 s every 5 s, alternating
		var st := 0.0
		if argv.has("--smart") and t > 6.0:
			# a sensible human: sit in the draft; when it's holding you up, pull out into clear air beside it
			var Pp: Car = R.player; var myl: float = R.T.lateral_at(Pp.idx, Pp.x, Pp.y)
			var ahead_c: Car = null; var ad := 1e9
			for c4 in R.cars:
				if c4 == Pp: continue
				var g4: float = (c4.prog - Pp.prog) * R.T.ds
				if g4 > 2 and g4 < 25 and absf(R.T.lateral_at(c4.idx, c4.x, c4.y) - myl) < 2.0 and g4 < ad: ad = g4; ahead_c = c4
			if ahead_c != null and ad < 9.0 and smart_t <= 0.0:
				for sd: float in [1.0, -1.0]:
					var tl := myl + sd * 4.0
					if absf(tl) > R.T.hw - 1.3: continue
					var clear := true
					for c4 in R.cars:
						if c4 == Pp: continue
						var g5: float = (c4.prog - Pp.prog) * R.T.ds
						if g5 > -9 and g5 < 7 and absf(R.T.lateral_at(c4.idx, c4.x, c4.y) - tl) < 2.4: clear = false
					if clear: smart_tgt = tl; smart_t = 3.0; break
			smart_t -= 1.0 / 60.0
			if smart_t > 0.0: st = clampf((smart_tgt - R.p_lane_lat) * 0.6, -1.0, 1.0)
			elif ahead_c != null: st = clampf((R.T.lateral_at(ahead_c.idx, ahead_c.x, ahead_c.y) - R.p_lane_lat) * 0.4, -0.6, 0.6)
			else:
				# nobody to draft in this line: drift over behind the nearest car up the road
				var nb: Car = null; var nd := 1e9
				for c4 in R.cars:
					if c4 == Pp: continue
					var g6: float = (c4.prog - Pp.prog) * R.T.ds
					if g6 > 6 and g6 < 60 and g6 < nd: nd = g6; nb = c4
				if nb != null: st = clampf((R.T.lateral_at(nb.idx, nb.x, nb.y) - R.p_lane_lat) * 0.3, -0.5, 0.5)
		if argv.has("--flick"):
			if t > 6.0 and fmod(t, 5.0) < 0.5: st = fl_dir * 0.8
			elif t > 6.0 and fmod(t, 5.0) < 0.55: fl_dir = -fl_dir
		if (steps % 600 == 0 or (steps < 720 and steps % 120 == 0)) and not argv.has("--botpack"):
			var Pp: Car = R.player; var best := 1e9; var bc: Car = null
			for c4 in R.cars:
				if c4 == Pp: continue
				var g4: float = (c4.prog - Pp.prog) * R.T.ds
				if g4 > 0 and g4 < best: best = g4; bc = c4
			var avg := 0.0
			for c4 in R.cars: avg += c4.speed
			print("  t=%3.0f pos %d  spd %.0f km/h  pack avg %.0f  ahead %s m (it does %.0f)  tow %.2f  ab %.1f" % [t, R.order().find(Pp) + 1, Pp.speed * 3.6, avg / R.cars.size() * 3.6, str(int(best)) if bc else "-", bc.speed * 3.6 if bc else 0.0, Pp.tow, Pp.aero_brake])
		R.test_steer = st if st != 0.0 else 0.0
		if steps == 60 and argv.has("--lowfuel") and R.pits != null:
			# everyone short of fuel at once: the whole field comes down pit road within a lap or two
			for c6: Car in R.cars: c6.fuel = randf_range(0.2, 0.34)
		if argv.has("--spread") and steps % (15 * 60) == 0 and steps > 0:
			var od8 := R.order().filter(func(c): return not c.wrecked and c.pit == 0)
			if od8.size() > 1:
				var lead8: Car = od8[0]
				var gaps := []
				for c8: Car in od8: gaps.append(int((lead8.prog - c8.prog) * R.T.ds))
				if argv.has("--spdbg"):
					var ln8 := ""
					for c8: Car in od8: ln8 += "%s %.0fm a%.2f v%.1f vtf? | " % [c8.name.substr(0, 3), (lead8.prog - c8.prog) * R.T.ds, c8.aero_k, c8.speed]
					print("  SPD " + ln8)
				print("  SPREAD t=%d: last %d m back, within 100 m: %d/%d  gaps %s" % [steps / 60, gaps[-1], gaps.filter(func(g): return g < 100).size(), od8.size(), str(gaps)])
		var psk := ""
		for a9 in argv: if a9.begins_with("--pitskill="): psk = a9.substr(11)
		if psk != "" and R.pits != null:
			Pits.skill_test = true
			var P9 := R.player; var pt9: Pits = R.pits
			if steps == 20 * 60: P9.pit_req = true; P9.pit_svc = "f"; print("  PITSKILL %s: pit called" % psk)
			if P9.pit == 1:
				var r9 := pt9.rel(P9)
				if r9 > pt9.lapm - 40.0: r9 -= pt9.lapm
				var brk := false
				if r9 < pt9.RIN:
					if psk == "good": brk = P9.speed > pt9.v_can(r9, 8.5)
					elif psk == "early": brk = P9.speed > pt9.v_can(r9, 3.0)
					elif psk == "bitlate": brk = P9.speed > pt9.v_can(r9, 13.0)
					elif psk == "late": brk = r9 > pt9.DIVE + 40.0 and P9.speed > pt9.v_can(r9, 8.5)
				else:
					var left9 := P9.pit_box - r9
					var off := 0.0 if psk == "good" or psk == "none" else (2.0 if psk == "late" else -2.5)
					brk = left9 < 45.0 and P9.speed * P9.speed / (2.0 * 8.0) >= left9 + off - 0.3
				R.test_pedal = Vector2(0.0 if brk else 1.0, 1.0 if brk else 0.0)
				if steps % 15 == 0: print("  PS r=%.0f v=%.1f line=%.1f drift=%.2f brk=%s thr=%.1f br=%.1f gr=%d lost=%s" % [r9, P9.speed, pt9.v_line(r9) if r9 < pt9.RIN else 0.0, P9.pit_drift, str(brk), P9.throttle, P9.brake, P9.wheels.filter(func(w): return w.grass).size(), str(P9.lost)])
			else: R.test_pedal = Vector2(-1, -1)
			if P9.pit_note_t > float(get_meta("psn", -1.0)): set_meta("psn", P9.pit_note_t); print("  PSNOTE t=%.1f %s (pen %.1f, stop err %.1f)" % [R.time, P9.pit_note, P9.pit_pen, P9.pit_stop_err])
		if argv.has("--rsdbg") and R.caution != null and R.caution.green_t >= 0.0 and R.caution.green_t < 20.0 and steps % 30 == 0:
			var yl := []; var ln := ""
			for c8: Car in R.order():
				if c8.yielding: yl.append(c8.name.substr(0, 4))
				var dr8 = AIDriver.by_car.get(c8)
				ln += "%s%.0f/%.0f%s%s%s " % [c8.name.substr(0, 2), c8.lat_now, c8.speed, "L" if c8.lost else "", "s" if c8.spin_t > 0.0 else "", ("k%d>%.0f" % [dr8.lane_k, dr8.lane_lat]) if dr8 != null else ""]
			print("  RS g=%.1f yield %s | %s" % [R.caution.green_t, str(yl), ln])
		for av2 in argv:
			if av2.begins_with("--wreckat=") and steps == int(float(av2.substr(10)) * 60):
				var od2 := R.order(); var vc: Car = od2[mini(8, od2.size() - 1)]
				if vc.is_player: vc = od2[mini(9, od2.size() - 1)]
				vc.dmg.engine = 0.0; vc.wrecked = true; vc.w += 1.5
				print("  WRECK forced: %s lat %.1f spd %.0f" % [vc.name, vc.lat_now, vc.speed * 3.6])
			if av2.begins_with("--spinat=") and steps == int(float(av2.substr(9)) * 60):
				# a big spin mid-pack, nobody wrecked: race control should still call it
				var od5 := R.order(); var sc: Car = od5[mini(6, od5.size() - 1)]
				if sc.is_player: sc = od5[mini(7, od5.size() - 1)]
				sc.w += 4.0; sc.spin_t = 1.0
				print("  SPIN forced: %s spd %.0f" % [sc.name, sc.speed * 3.6])
			if av2.begins_with("--cripple=") and steps == int(6.0 * 60):
				var od3 := R.order()
				for q in int(av2.substr(10)):
					var cc: Car = od3[mini(3 + q * 4, od3.size() - 1)]
					if argv.has("--crippleyou") and q == 0: cc = R.player
					cc.dmg.wheels[1].punct = true; cc.recompute(); print("  CRIPPLED %s" % cc.name)
		var _h0 := 0
		for c5 in R.cars: _h0 += c5.hits
		if argv.has("--holdin") and R.player.pit == 0:
			# the player holds the bottom line all race (what you did): never moves for anyone
			var ik9 := 0 if R.T.turn_sg < 0 else R.T.lanes().size() - 1
			pbot.lane_k = ik9; pbot.lane_t = 5.0
		var _u0 := Time.get_ticks_usec(); R._update(1.0 / 60.0); upd_us += Time.get_ticks_usec() - _u0; steps += 1
		if argv.has("--skipcz") and R.caution != null and R.caution.is_on() and R.caution.t > Caution.TAKE + 1.0 and not R.ff and not has_meta("skipped%d" % R.caution.count):
			set_meta("skipped%d" % R.caution.count, true)
			if argv.has("--rsdbg"):
				for c7: Car in R.cars: print("   pre %s wr%d tw%d lost%d spin%.2f v%.0f pit%d ctl%d act%d" % [c7.name.substr(0, 4), int(c7.wrecked), int(c7.towed), int(c7.lost), c7.spin_t, c7.speed, c7.pit, int(R.caution.controls(c7)), int(R.caution._active(c7))])
			R.skip_caution()
			if argv.has("--rsdbg"):
				for c7: Car in R.cars: print("   post %s wr%d tw%d lost%d spin%.2f v%.0f lat%.1f ctl%d" % [c7.name.substr(0, 4), int(c7.wrecked), int(c7.towed), int(c7.lost), c7.spin_t, c7.speed, c7.lat_now, int(R.caution.controls(c7))])
			print("  SKIP pressed at t=%.1f -> phase %d green in %.1f s" % [R.time, R.caution.phase, R.caution.green_in()])
		if R.ff:
			var ffw := R.ff
			R._fast_forward(1.0 / 60.0)
			if ffw and not R.ff: print("  SKIP ended at t=%.1f phase %d green in %.1f s" % [R.time, R.caution.phase, R.caution.green_in()])
		if R.caution != null:
			var cz: Caution = R.caution
			var _h1 := 0
			for c5 in R.cars: _h1 += c5.hits
			if cz.is_on(): set_meta("cz_hits", int(get_meta("cz_hits", 0)) + _h1 - _h0)
			if cz.is_on() and cz.t > 6.0: set_meta("cz_hits_l", int(get_meta("cz_hits_l", 0)) + _h1 - _h0)
			if cz.is_on() and cz.t > Caution.TAKE + 1.0:
				for c8: Car in R.cars:
					if c8.wrecked and not c8.has_meta("wr_seen"): c8.set_meta("wr_seen", true); print("  t=%.1f WRECK UNDER YELLOW %s pit %d spd %.0f" % [t, c8.name, c8.pit, c8.speed * 3.6]); set_meta("cz_wr", int(get_meta("cz_wr", 0)) + 1)
			for c8: Car in R.cars:
				if c8.wrecked: c8.set_meta("wr_seen", true)
			if cz.is_on() and argv.has("--czform") and steps % 300 == 0:
				var ln := "  FORM t=%.0f ph%d ref %.0f V %.0f | " % [cz.t, cz.phase, cz.ref, cz.V * 3.6]
				for i9 in cz.seq.size():
					var c9: Car = cz.seq[i9]
					ln += "%d%s:L%d lat%.1f e%.0f v%.0f  " % [i9, ("P" if c9 == R.player else ("y" if c9.yielding else "")), int(cz.lane_of.get(c9, -1)), c9.lat_now, cz.behind(c9) - cz.slot_b(i9), c9.speed * 3.6]
				print(ln)
			if cz.is_on() and argv.has("--czdbg"):
				for c7: Car in R.cars:
					if c7.hits != int(c7.get_meta("h_was", c7.hits)) and int(get_meta("czp", 0)) < 60 and cz.t > 6.0:
						set_meta("czp", int(get_meta("czp", 0)) + 1)
						var ln7 := 0 if cz.lanes[0].has(c7) else (1 if cz.lanes[1].has(c7) else -1)
						var sl7: int = cz.lanes[ln7].find(c7) if ln7 >= 0 else -1
						var pre := ""
						if sl7 > 0:
							var o7: Car = cz.lanes[ln7][sl7 - 1]
							pre = "pre %s d %.1f v %.0f lat %.1f" % [o7.name, cz.behind(c7) - cz.behind(o7), o7.speed * 3.6, o7.lat_now]
						print("     HIT t=%.1f ph%d %s spd %.0f lat %.1f behind %.0f lane %d slot %d pit %d sv %.0f thr %.2f brk %.2f | %s" % [t, cz.phase, c7.name, c7.speed * 3.6, c7.lat_now, cz.behind(c7), ln7, sl7, c7.pit, float(cz.sc_speed.get(c7, 0.0)) * 3.6, c7.throttle, c7.brake, pre])
					c7.set_meta("h_was", c7.hits)
				if steps % 240 == 0:
					var worst: Car = null; var we := -1.0
					for i5 in cz.seq.size():
						var c6: Car = cz.seq[i5]
						var e6 := absf(cz.behind(c6) - cz.slot_b(i5))
						if e6 > we: we = e6; worst = c6
					if worst != null: print("     WORST %s err %.0f spd %.1f lat %.1f stuck %.1f facing %.2f thr %.2f brk %.2f lost %s spin %.2f" % [worst.name, we, worst.speed, worst.lat_now, float(cz.stuck.get(worst, 0.0)), absf(wrapf(worst.hd - atan2(R.T.ty[worst.idx], R.T.tx[worst.idx]), -PI, PI)), worst.throttle, worst.brake, str(worst.lost), worst.spin_t])
			if cz.phase == 1 and int(get_meta("cz_ph", 0)) == 0:
				set_meta("cz_y", cz.seq.duplicate()); set_meta("cz_pitted", [])
			if cz.is_on():
				var pl8: Array = get_meta("cz_pitted", [])
				for c8: Car in R.cars:
					if (c8.pit != 0 or c8.wrecked or float(cz.turn_t.get(c8, 0.0)) > 0.0) and not pl8.has(c8): pl8.append(c8)
				set_meta("cz_pitted", pl8)
			if cz.phase == 0 and int(get_meta("cz_ph", 0)) == 4:
				# who moved up under yellow? (only among cars that stayed out and never spun)
				var y: Array = get_meta("cz_y", []); var pl9: Array = get_meta("cz_pitted", [])
				var clean := y.filter(func(q): return not pl9.has(q))
				var now := cz.seq.filter(func(q): return clean.has(q))
				var gains := 0
				for q in now:
					if now.find(q) < clean.find(q) - 0: pass
				for a9 in clean.size():
					for b9 in range(a9 + 1, clean.size()):
						if now.has(clean[a9]) and now.has(clean[b9]) and now.find(clean[b9]) < now.find(clean[a9]): gains += 1
				var od9 := R.order()
				print("  ORDER at green: %s" % " ".join(od9.slice(0, 12).map(func(q): return q.name.substr(0, 4))))
				print("  ORDER yellow:   %s" % " ".join(y.slice(0, 12).map(func(q): return q.name.substr(0, 4))))
				print("  SEQ yellow: %s" % " ".join(clean.map(func(q): return q.name.substr(0, 4))))
				print("  SEQ green:  %s" % " ".join(now.map(func(q): return q.name.substr(0, 4))))
				print("  PASSES under yellow among cars that stayed out: %d (pitted/spun %d)" % [gains, pl9.size()])
			if cz.phase != int(get_meta("cz_ph", 0)):
				print("  t=%.1f CAUTION phase %d -> %d (pc %d) laps %d" % [t, int(get_meta("cz_ph", 0)), cz.phase, cz.pc_state, R.cfg.laps])
				set_meta("cz_ph", cz.phase)
			if cz.is_on() and steps % 120 == 0:
				var emax := 0.0; var nl := 0; var wr := 0
				for i5 in cz.seq.size():
					var c6: Car = cz.seq[i5]; nl += 1
					emax = maxf(emax, absf(cz.behind(c6) - cz.slot_b(i5)))
				for c6 in R.cars: if c6.wrecked and not c6.towed: wr += 1
				var Pq: Car = R.player
				if cz.phase == 4 and cz.seq.size() > 0: print("     ph4 lead %s rel %.0f spd %.1f thr %.2f brk %.2f rev %s turn %.1f lat %.1f behind %.0f" % [cz.seq[0].name, R.pits.rel(cz.seq[0]), cz.seq[0].speed, cz.seq[0].throttle, cz.seq[0].brake, str(cz.seq[0].reverse), float(cz.turn_t.get(cz.seq[0], 0.0)), cz.seq[0].lat_now, cz.behind(cz.seq[0])])
				print("     cz ph%d pc%d lines %d/%d maxerr %.0f wrecks %d | you lane %d spd %.0f behind %.0f pit %d" % [cz.phase, cz.pc_state, cz.lanes[0].size(), cz.lanes[1].size(), emax, wr, 0 if cz.lanes[0].has(Pq) else (1 if cz.lanes[1].has(Pq) else -1), Pq.speed * 3.6, cz.behind(Pq), Pq.pit])
		if R.pits != null and steps % 600 == 0:
			var Pp: Car = R.player
			print("  t=%.0f YOU lap %d pit %d req %s r %.0f lat %.1f spd %.0f fuel %.2f wear %.2f" % [t, Pp.laps, Pp.pit, str(Pp.pit_req), R.pits.rel(Pp), Pp.lat_now, Pp.speed * 3.6, Pp.fuel, Pp.wear])
			print("     box %.0f | " % Pp.pit_box, " ".join(R.cars.filter(func(q): return q.pit != 0).map(func(q): return "%s p%d r%.0f b%.0f lat%.1f v%.1f t%.1f/%.1f" % [q.name.substr(0, 4), q.pit, R.pits.rel(q), q.pit_box, q.lat_now, q.speed, q.pit_t, q.pit_need])))
		if R.pits != null:
			for c3: Car in R.cars:
				if int(pstate.get(c3, 0)) != 2 and c3.pit == 2: stops[c3] = int(stops.get(c3, 0)) + 1; print("  t=%.0f PIT %s lap %d svc %s fuel %.2f wear %.2f stop %.1fs" % [t, c3.name, c3.laps, c3.pit_svc, c3.fuel, c3.wear, c3.pit_need])
				pstate[c3] = c3.pit
				minfuel[c3] = minf(float(minfuel.get(c3, 1.0)), c3.fuel)
				if c3.fuel <= 0.0 and not dry.has(c3): dry[c3] = t; print("  t=%.0f DRY %s lap %d" % [t, c3.name, c3.laps])
		if steps == 8 * 60:
			hits0 = 0
			for c in R.cars: hits0 += c.hits
		if steps % 30 == 0 and t > 4.0 and argv.has("--solo"):
			var P2: Car = R.player
			print("  solo t=%.1f lat=%.2f tgt=%.2f spd=%.0f curv=%.4f slip=%.2f steer=%.2f lane=%d" % [t, R.T.lateral_at(P2.idx, P2.x, P2.y), R.p_lane_lat, P2.speed * 3.6, R.T.curv[P2.idx], P2.slip, P2.steer_in, R.p_lane])
		if argv.has("--dump") and steps % 120 == 0 and t > 8.0 and t < 30.0:
			var rows := []
			for ai in R.ais:
				var c3: Car = ai.car
				rows.append([c3.prog, "%s k%d tgt%.1f lat%.1f v%.0f tow%.1f ab%.1f" % [c3.name.substr(0, 4), ai.lane_k, ai.lane_lat, R.T.lateral_at(c3.idx, c3.x, c3.y), c3.speed, c3.tow, c3.aero_brake]])
			rows.sort_custom(func(a3, b3): return a3[0] > b3[0])
			print("t=%.0f " % t, " | ".join(rows.map(func(q): return q[1])))
		if steps % 30 == 0 and t > 8.0:
			for ai in R.ais:
				if ai.lane_k >= 0 and not ai.car.is_player:
					var c2: Car = ai.car
					var e2: float = absf(R.T.lateral_at(c2.idx, c2.x, c2.y) - ai.lane_lat)
					err_sum += e2; err_n += 1; err_max = maxf(err_max, e2)
					if absf(R.T.curv[c2.idx]) > 0.004: err_turn += e2; n_turn += 1
					if e2 > 3.0 and n_big < 6: n_big += 1; print("  big err %.1f lane_lat %.1f lat %.1f spd %.0f curv %.4f spin %.2f wrecked %s" % [e2, ai.lane_lat, R.T.lateral_at(c2.idx, c2.x, c2.y), c2.speed, R.T.curv[c2.idx], c2.spin_t, c2.wrecked])
					if ai.lane_k != ai_lane.get(ai, -1) and ai_lane.has(ai): ai_moves += 1
					ai_lane[ai] = ai.lane_k
			for c in R.cars:
				if c.wrecked: continue
				var lk: int = R.T.lane_near(R.T.lateral_at(c.idx, c.x, c.y))
				if lanes[c] >= 0 and lk != lanes[c]: changes += 1
				lanes[c] = lk
				samples += 1
				if c.tow > 0.3: draft_t += 1
				if absf(R.T.curv[c.idx]) < 0.002 and c.pit == 0 and not c.wrecked:
					var key := "fast_p" if c.is_player else "fast_a"
					var k2 := "clean" if c.aero_k < 0.04 else "draft"
					set_meta(key + k2, float(get_meta(key + k2, 0.0)) + c.speed); set_meta(key + k2 + "n", int(get_meta(key + k2 + "n", 0)) + 1)
			if R.p_lane != last_pl: p_changes += 1; last_pl = R.p_lane
		if steps % 600 == 0: await get_tree().process_frame
	var hits := 0; var wrecks := 0
	for c in R.cars:
		hits += c.hits
		if c.wrecked: wrecks += 1
	print("PACK %s update %.2f ms per step" % [trk, upd_us / 1000.0 / maxf(1, steps)])
	for k3 in ["clean", "draft"]:
		var pn := maxi(1, int(get_meta("fast_p" + k3 + "n", 0))); var an := maxi(1, int(get_meta("fast_a" + k3 + "n", 0)))
		print("SPEED %s straights %s: you %.1f km/h (%d) rivals %.1f km/h (%d)" % [trk, k3, float(get_meta("fast_p" + k3, 0.0)) / pn * 3.6, pn, float(get_meta("fast_a" + k3, 0.0)) / an * 3.6, an])
	var aps := R.ais.filter(func(a): return not a.car.is_player).map(func(a): return "%.3f/%.2f" % [a.car.ai_power, a.nudge])
	print("DRAFT you led %.0f%% of the time" % [100.0 * float(get_meta("p1t", 0.0)) / maxf(1.0, float(get_meta("tt", 1.0)))])
	print("DRAFT lead changes %d, position swaps %d, aero leader %.3f follower %.3f" % [int(get_meta("ldchg", 0)), int(get_meta("swaps", 0)), float(get_meta("akl", 0.0)) / maxi(1, int(get_meta("akln", 0))), float(get_meta("akf", 0.0)) / maxi(1, int(get_meta("akfn", 0)))])
	print("SPEED power/nudge: %s | your top %.1f, rival top %.1f" % [" ".join(aps.slice(0, 8)), R.player.top_speed() * 3.6, R.ais[0].car.top_speed() * 3.6 if not R.ais[0].car.is_player else 0.0])
	var lapsum := 0
	for cq3: Car in R.cars: lapsum += maxi(1, cq3.laps)
	print("MOVES %s: %d lane changes, %.2f per car per lap (race %d laps)" % [trk, AIDriver.moves, float(AIDriver.moves) / maxf(1.0, float(lapsum)), AIDriver.race_laps])
	print("MOVESRC %s  by lap %s" % [str(AIDriver.srcs), str(AIDriver.by_lap)])
	var lostp := 0; var dsum := 0
	for c9: Car in R.cars:
		dsum += c9.dmg.dents.size()
		for k9 in c9.dmg.parts: if c9.dmg.parts[k9] <= 0.0: lostp += 1
	print("DAMAGE %s: parts lost %d (%.1f a car), dents %.1f a car, tyres cut by fenders %d" % [trk, lostp, lostp / float(R.cars.size()), dsum / float(R.cars.size()), R.cars.filter(func(q): return q.rub_t.any(func(v): return v > 9.0)).size()])
	if R.caution != null: print("CAUTIONS %s: %d, hits under yellow %d (%d after the first 6 s), wrecks under yellow %d, laps now %d, towed %d" % [trk, R.caution.count, int(get_meta("cz_hits", 0)), int(get_meta("cz_hits_l", 0)), int(get_meta("cz_wr", 0)), R.cfg.laps, R.cars.filter(func(q): return q.towed).size()])
	if R.pits != null:
		var od := R.order(); var ln := "PITS %s:" % trk
		for q in od.size():
			var cq: Car = od[q]
			ln += " %d.%s[%dst f%.2f w%.2f%s]" % [q + 1, cq.name.substr(0, 4), int(stops.get(cq, 0)), cq.fuel, cq.wear, " DRY" if dry.has(cq) else ""]
		print(ln)
		var nst := 0
		for cq2 in stops: nst += int(stops[cq2])
		print("PITROAD %s: %d stops, %d knocks on pit road, %d by cars heading for it" % [trk, nst, Car.pit_hits, Car.req_hits])
	if has_meta("lead_n"): print("LEADER %s: in P1 %.0f%% of the time, average position %.1f, finished P%d" % [trk, 100.0 * int(get_meta("lead_p1", 0)) / maxf(1, int(get_meta("lead_n"))), float(get_meta("lead_pos")) / maxf(1, int(get_meta("lead_n"))), R.order().find(R.player) + 1])
	print("PACK %s lane error avg %.2f (turns %.2f) max %.2f m, AI lane decisions %d" % [trk, err_sum / maxf(1, err_n), err_turn / maxf(1, n_turn), err_max, ai_moves])
	print("PACK %s: in a draft %.0f%% of the time, lane changes %d (per car-minute %.2f), hits %d, wrecked %d, player lane moves %d laps %d pos %d spd %.0f" % [trk, 100.0 * draft_t / maxf(1, samples), changes, changes / (R.cars.size() * 82.0 / 60.0), hits - hits0, wrecks, p_changes, R.player.laps, R.order().find(R.player) + 1, R.player.speed * 3.6])
	main._cleanup(); main._back_to_menu()
