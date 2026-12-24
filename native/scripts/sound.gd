extends Node
## Audio: mix bus (glue compressor -> limiter, reverb send), engines built from real dyno and track recordings
## (ten RPM layers each for load and overrun, pitch-flattened and looped; equal-power crossfades), a virtual
## 6-speed box with ignition-cut upshifts and a rev limiter, real exhaust pops on the overrun, tyre scrub and
## squeal, surface layers (gravel, grass, kerbs), rival engines as 3D sources with Doppler, ambience and one-shots.
## Autoload "Sound". Recordings: freesound.org, all CC0 (dezoris, editboy23, Ears68, audible-edge, OBXJohn,
## squareal, magnuswaker, qubodup, modusmogulus, mrmccormack).

const RPMS := [1000, 1500, 2100, 2800, 3500, 4200, 5000, 5800, 6600, 7500]
const ENG := {
	"kestrel": { "idle": 950.0, "red": 7600.0, "ratios": [3.4, 2.3, 1.7, 1.3, 1.05, 0.88], "crackle": 0.6 },
	"vale": { "idle": 850.0, "red": 7200.0, "ratios": [3.3, 2.2, 1.6, 1.25, 1.0, 0.82], "crackle": 0.5 },
	"strata": { "idle": 900.0, "red": 7800.0, "ratios": [3.2, 2.15, 1.6, 1.25, 1.0, 0.84], "crackle": 0.8 },
	"halcyon": { "idle": 900.0, "red": 7000.0, "ratios": [3.1, 2.1, 1.55, 1.2, 0.98, 0.8], "crackle": 0.7, "turbo": true },
	"apex": { "idle": 800.0, "red": 7400.0, "ratios": [3.0, 2.05, 1.5, 1.18, 0.96, 0.78], "crackle": 1.0 },
}

var muted := false
var streams := {}
var bus_sfx := 0; var bus_eng := 0
var player_layers: Array = []     # [rpm_index][on/off] players
var env := {}
var pool: Array[AudioStreamPlayer] = []; var pool_k := 0
var gear := 1; var rpm := 1000.0; var shift_t := 0.0; var crackle_t := 0.0; var prev_thr := 0.0
var wob := 0.0; var wob_v := 0.0
var talk := 0.0     # the spotter is on the radio: everything else dips (set by the spotter while it speaks)
var load_s := 0.0; var lim_t := 0.0; var lim_cut := false; var duck := 0.0; var bov_t := 0.0
var cur_spec := ""

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_setup_buses()
	for f in DirAccess.get_files_at("res://audio"):
		var nm := f.trim_suffix(".import")
		if not nm.ends_with(".wav"): continue
		var s = load("res://audio/" + nm)
		if s: streams[nm.trim_suffix(".wav")] = s
	for k in streams:
		var s = streams[k]
		if s is AudioStreamWAV and (k.begins_with("eng_") or k.begins_with("amb_") or k in ["squeal", "scrub", "road", "road_real", "gravel", "wind", "rain", "scrape", "rumble", "turbo", "crowd"]):
			s.loop_mode = AudioStreamWAV.LOOP_FORWARD; s.loop_begin = 0; s.loop_end = int(s.get_length() * s.mix_rate) - 1
	for k in ["road", "road_real", "wind", "squeal", "scrub", "scrape", "rumble", "gravel", "grass", "rain", "turbo", "amb", "crowd"]:
		var p := AudioStreamPlayer.new(); p.bus = "SFX"; p.stream = streams.get("gravel" if k == "grass" else k); p.volume_db = -80; add_child(p); env[k] = p
	for i in 16:
		var p := AudioStreamPlayer.new(); p.bus = "SFX"; add_child(p); pool.append(p)
	for i in RPMS.size():
		var pair := []
		for tag in ["on", "off"]:
			var p := AudioStreamPlayer.new(); p.bus = "Engine"; p.volume_db = -80; add_child(p); pair.append(p)
		player_layers.append(pair)

## Browser build: a sound is handed to Web Audio (decoded and copied over) the first time it plays, which can
## stall that frame - the first crash, the first tyre squeal. Hand everything a race can play over while it
## loads instead: the engines of the cars in it and every effect.
var _registered := {}
func prepare(car_ids: Array) -> void:
	if not OS.has_feature("web") or not AudioServer.has_method("register_stream_as_sample"): return
	for k in streams:
		if _registered.has(k): continue
		var is_eng: bool = k.begins_with("eng_")
		if is_eng and not car_ids.any(func(id): return k.begins_with("eng_%s_" % id)): continue
		var st: AudioStream = streams[k]
		if not AudioServer.is_stream_registered_as_sample(st): AudioServer.register_stream_as_sample(st)
		_registered[k] = true

func _bus(nm: String) -> int:
	var i := AudioServer.get_bus_index(nm)
	if i < 0:
		AudioServer.add_bus(); i = AudioServer.bus_count - 1; AudioServer.set_bus_name(i, nm); AudioServer.set_bus_send(i, "Master")
	return i

func _setup_buses() -> void:
	var master := AudioServer.get_bus_index("Master")
	var lim := AudioEffectHardLimiter.new(); lim.ceiling_db = -0.8
	var comp := AudioEffectCompressor.new(); comp.threshold = -18; comp.ratio = 3.5; comp.attack_us = 4000; comp.release_ms = 220
	if not Q.low: AudioServer.add_bus_effect(master, comp)
	AudioServer.add_bus_effect(master, lim)
	# the buses live in default_bus_layout.tres: the browser build only routes sounds through buses that exist at start-up
	bus_sfx = _bus("SFX")
	var rv := AudioEffectReverb.new(); rv.room_size = 0.55; rv.damping = 0.6; rv.wet = 0.12; rv.dry = 1.0
	if not Q.low: AudioServer.add_bus_effect(bus_sfx, rv)
	bus_eng = _bus("Engine")
	var eq := AudioEffectEQ6.new(); eq.set_band_gain_db(0, 4.0); eq.set_band_gain_db(1, 2.0)
	if not Q.low: AudioServer.add_bus_effect(bus_eng, eq)

var bus_music := -1
# ---- music: menu and race loops, crossfaded ----
var mus: Array[AudioStreamPlayer] = []; var mus_cur := ""; var mus_i := 0
func _music_bus() -> void:
	if bus_music >= 0: return
	bus_music = _bus("Music")

func music(which: String) -> void:
	if which == mus_cur: return
	mus_cur = which; _music_bus()
	if mus.is_empty():
		for k in 2:
			var p := AudioStreamPlayer.new(); p.bus = "Music"; p.volume_db = -80; add_child(p); mus.append(p)
	var old := mus[mus_i]; mus_i = 1 - mus_i; var nw := mus[mus_i]
	var tw := create_tween().set_parallel(true)
	if old.playing: tw.tween_property(old, "volume_db", -60.0, 1.2)
	tw.chain().tween_callback(old.stop)
	if which == "": return
	var st: AudioStream = load("res://audio/music_%s.ogg" % which)
	if st is AudioStreamOggVorbis: st.loop = true
	nw.stream = st; nw.volume_db = -40.0; nw.play()
	create_tween().tween_property(nw, "volume_db", -6.0 if which == "race" else -4.0, 1.5)

func set_volumes(sfx: float, music: float) -> void:
	for b in ["SFX", "Engine"]:
		var i := AudioServer.get_bus_index(b)
		if i >= 0: AudioServer.set_bus_volume_db(i, linear_to_db(maxf(sfx, 0.0001))); AudioServer.set_bus_mute(i, sfx <= 0.001)
	_music_bus()
	AudioServer.set_bus_volume_db(bus_music, linear_to_db(maxf(music * 0.8, 0.0001))); AudioServer.set_bus_mute(bus_music, music <= 0.001)
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), false)

## quiet while the race fast-forwards (the caution skip): engines and effects off, then back as they were
func ff_quiet(on: bool) -> void:
	var sfx: float = float(Save.S.opt.get("sfx", 1.0))
	for b in ["SFX", "Engine"]:
		var i := AudioServer.get_bus_index(b)
		if i >= 0: AudioServer.set_bus_mute(i, on or sfx <= 0.001)

func set_muted(m: bool) -> void:
	muted = m
	AudioServer.set_bus_mute(AudioServer.get_bus_index("Master"), m)

## In the browser every volume or pitch change is a call out to Web Audio; changes too small to hear are skipped
func _vp(p, vol: float, pitch: float) -> void:
	if absf(p.volume_db - vol) > 0.2: p.volume_db = vol
	if absf(p.pitch_scale - pitch) > 0.003: p.pitch_scale = pitch

func _db(v: float) -> float:
	return linear_to_db(maxf(v, 0.00001))

# ---------- engine model ----------
func _set_spec(id: String) -> void:
	if cur_spec == id: return
	cur_spec = id
	for i in RPMS.size():
		player_layers[i][0].stream = streams.get("eng_%s_%d_on" % [id, i]); player_layers[i][1].stream = streams.get("eng_%s_%d_off" % [id, i])
		for p in player_layers[i]: p.stream_paused = false; p.play()
	gear = 1; rpm = ENG[id].idle

## rpm from speed through a virtual 6-speed box (upshift near the limiter, downshift on the way down)
func _gearbox(E: Dictionary, spd: float, thr: float, dt: float) -> float:
	var ratios: Array = E.ratios
	var wheel_rpm: float = absf(spd) / 0.31 / TAU * 60.0 * 3.9
	var r: float = wheel_rpm * ratios[gear - 1]
	if r > E.red * 0.97 and gear < 6 and thr > 0.3:
		gear += 1; shift_t = 0.11
		play("shift_%d" % randi_range(0, 2), 0.28, randf_range(0.95, 1.05))
		if E.get("turbo", false): bov_t = 0.0; play("bov", 0.32, randf_range(0.95, 1.05))
		elif randf() < 0.6 * E.crackle: play("pop_%d" % randi_range(0, 5), 0.35, randf_range(0.9, 1.1))
	elif r < E.red * 0.42 and gear > 1:
		gear -= 1; shift_t = 0.07
		play("shift_%d" % randi_range(0, 2), 0.18, randf_range(1.0, 1.1))
	r = maxf(E.idle + thr * 900.0 * (1.0 if spd < 2 else 0.0), wheel_rpm * ratios[gear - 1])
	return minf(r, E.red * 1.01)

## engine/tyre/wind mix: refreshed ~30 times a second (every audio change is a call out to Web Audio in the
## browser; 30 Hz is still smooth to the ear)
var _snd_acc := 0.0
func update(race, dt: float) -> void:
	var P = race.player
	if P == null: return
	_snd_acc += dt
	if _snd_acc < 0.03: return
	dt = _snd_acc; _snd_acc = 0.0
	_set_spec(P.spec.id)
	var E: Dictionary = ENG[P.spec.id]
	var thr: float = P.throttle * (0.0 if P.wrecked else 1.0)
	shift_t -= dt
	var target := _gearbox(E, P.fwd_speed, thr, dt)
	rpm += (target - rpm) * minf(1.0, dt * (16.0 if shift_t > 0 else 9.0))
	# load follows the pedal with a short attack and a slightly slower release (the intake and exhaust settle);
	# an upshift cuts the ignition for a beat
	var want := thr * (0.0 if shift_t > 0 else 1.0)
	# (driven for you under the pace car the pedal works in small corrections: heard as-is that flipped the engine
	# between its on-load and overrun recordings several times a second - a loopy, fluttering drone. There it's
	# smoothed right out, like a driver holding a steady part-throttle.)
	var auto: bool = race.caution != null and race.caution.controls(P)
	load_s += (want - load_s) * minf(1.0, dt * ((1.6 if want > load_s else 1.2) if auto else (14.0 if want > load_s else 8.0)))
	# a little life in a steady note: the revs drift a fraction (a real engine never holds dead still) so the short
	# recorded loops don't repeat bar for bar at a constant speed
	wob_v += (randf() * 2.0 - 1.0) * dt * 0.06 - wob_v * dt * 1.5
	wob = clampf(wob + wob_v * dt, -0.012, 0.012) * (1.0 - dt * 0.4)
	# rev limiter: fuel cut chattering at ~16 Hz when held against the redline
	lim_t -= dt
	if rpm > E.red * 0.985 and thr > 0.6:
		if lim_t <= 0.0: lim_cut = not lim_cut; lim_t = 1.0 / 32.0
	else: lim_cut = false
	var load := load_s * (0.3 if lim_cut else 1.0)
	if lim_cut: rpm -= 60.0
	# crossfade the two nearest RPM layers, pitch each to the actual rpm
	var pos := 0.0
	for i in RPMS.size() - 1:
		if rpm >= RPMS[i] and rpm <= RPMS[i + 1]: pos = i + (rpm - RPMS[i]) / (RPMS[i + 1] - RPMS[i])
	if rpm > RPMS[RPMS.size() - 1]: pos = RPMS.size() - 1
	var eng_vol := 0.9 * (0.35 if P.dmg.engine < 0.3 and randf() < 0.1 else 1.0) * (1.0 - 0.5 * talk)
	talk = maxf(0.0, talk - dt * 2.5)
	for i in RPMS.size():
		# equal-power crossfade between the two nearest layers, so the level doesn't dip between them
		var wgt: float = cos(clampf(absf(pos - i), 0.0, 1.0) * PI * 0.5)
		var pitch: float = clampf(rpm * (1.0 + wob) / RPMS[i], 0.5, 2.0)
		for j in 2:
			var p: AudioStreamPlayer = player_layers[i][j]
			# off-throttle: the overrun recordings are quieter than the on-load ones, so they get lifted - the engine
			# must stay clearly audible coasting and braking (also under rain and road noise)
			var lv: float = wgt * (sqrt(load) if j == 0 else sqrt(1.0 - load) * 1.25) * eng_vol
			# silent layers are only turned right down, never paused: in the browser (Safari especially) a paused
			# Web Audio sample doesn't always come back, which left the engine silent on or off the gas
			if lv < 0.003:
				if p.volume_db > -79.0: p.volume_db = -80.0
				continue
			if not p.playing: p.play()
			_vp(p, _db(lv), pitch)
	# overrun crackle: lifting off at high rpm pops through the exhaust
	crackle_t -= dt
	if prev_thr > 0.5 and thr < 0.2 and rpm > E.red * 0.55: crackle_t = 0.6
	if crackle_t > 0 and randf() < dt * 14.0 * E.crackle:
		play("pop_%d" % randi_range(0, 5), 0.3 + randf() * 0.35, randf_range(0.88, 1.12))
		if randf() < 0.35 and Fx.i: Fx.i.flame(P)
	prev_thr = thr
	if E.get("turbo", false):
		env.turbo.volume_db = _db(load * (rpm / E.red) * 0.18); env.turbo.pitch_scale = 0.7 + rpm / E.red * 0.8
		if not env.turbo.playing: env.turbo.play()
	var spd: float = P.speed; var s01: float = clampf(spd / 60.0, 0, 1)
	var wet: float = 1.0 if race.W.wet else 0.0
	duck = maxf(0.0, duck - dt * 1.5)
	_loop("road", s01 * (0.22 + wet * 0.1), 0.7 + s01 * 0.8 + wet * 0.12)
	_loop("road_real", s01 * 0.3, 0.8 + s01 * 0.45)
	_loop("wind", s01 * s01 * 0.4 + P.tow * 0.12, 0.8 + s01 * 0.5 + P.tow * 0.1)   # the tow is a soft whoosh, never louder than the engine
	# tyres: a light scrub as they start to slide, the full squeal as they let go (pitch rises with slip and load)
	var sl: float = clampf(P.slip, 0, 1) * clampf(spd / 10.0, 0, 1) * (0.0 if P.reverse else 1.0)
	var dry := 1.0 - wet * 0.65
	var on_tar := 1.0
	for W in P.wheels:
		if W.gravel or W.grass: on_tar -= 0.25
	_loop("scrub", smoothstep(0.08, 0.35, sl) * (1.0 - smoothstep(0.45, 0.8, sl) * 0.6) * 0.35 * dry * on_tar, 0.95 + sl * 0.15)
	_loop("squeal", smoothstep(0.3, 0.75, sl) * 0.6 * dry * on_tar, 0.92 + sl * 0.14 + s01 * 0.05)
	_loop("scrape", clampf(P.scrape / 20.0, 0, 1) * 0.5, 0.8 + clampf(P.scrape / 30.0, 0, 1) * 0.5)
	var ng := 0; var nr := 0
	for W in P.wheels:
		if W.gravel: ng += 1
		elif W.grass: nr += 1
	_loop("gravel", ng / 4.0 * clampf(spd / 8.0, 0, 1) * 0.9, 0.75 + s01 * 0.5)
	_loop("grass", nr / 4.0 * clampf(spd / 8.0, 0, 1) * 0.35, 0.55 + s01 * 0.25)
	# kerbs: one thump per stripe, so the rate follows the speed
	var kb: float = race.kerb_on / 4.0 if "kerb_on" in race else 0.0
	_loop("rumble", clampf(kb * 1.6, 0, 1) * clampf(spd / 12.0, 0, 1) * 0.75, clampf(spd / 24.0, 0.5, 2.4))
	_loop("rain", wet * 0.2, 1.0)   # a soft bed under the engine, not over it
	# the place: a landscape bed under everything, and the grandstand crowd swelling as you pass
	_loop("amb", (0.12 if wet > 0.0 else 0.26) * (1.0 - duck * 0.6), 1.0)
	var cd := 1e9
	for st: Vector2 in race.stands: cd = minf(cd, st.distance_to(Vector2(P.x, P.y)))
	var cheer_k: float = race.life.cheer_all if race.life else 0.0
	_loop("crowd", clampf(0.55 / (1.0 + pow(cd / 28.0, 2)) + cheer_k * 0.35, 0.0, 0.7) * (1.0 - duck * 0.5), 1.0)
	# rivals: 3D sources on the nearest cars (browser build: only the 3 closest)
	var near_lim := 60.0
	if Q.low:
		var ds: Array = []
		for c in race.cars:
			if c != P: ds.append(Vector2(c.x - P.x, c.y - P.y).length())
		ds.sort()
		near_lim = minf(45.0, ds[mini(2, ds.size() - 1)] + 0.01) if ds.size() > 0 else 45.0
	for c in race.cars:
		if c == P or c.root == null: continue
		var src: AudioStreamPlayer3D = c.root.get_node_or_null("eng")
		if src == null: continue
		var d := Vector2(c.x - P.x, c.y - P.y).length()
		if d > near_lim:
			if src.playing: src.stop()
			continue
		var Ec: Dictionary = ENG[c.spec.id]
		var r: float = clampf(Ec.idle + absf(c.fwd_speed) / 75.0 * (Ec.red - Ec.idle) * 1.4, Ec.idle, Ec.red)
		var bi := 0
		for i in RPMS.size(): if absf(RPMS[i] - r) < absf(RPMS[bi] - r): bi = i
		# on/off load with a wide gap (no flicker between recordings on small pedal corrections), each car a touch
		# detuned from the next (a field at the same speed under yellow otherwise droned in unison)
		var on: bool = src.get_meta("on", true)
		if on and c.throttle < 0.2: on = false
		elif not on and c.throttle > 0.55: on = true
		src.set_meta("on", on)
		if not src.has_meta("det"): src.set_meta("det", randf_range(0.965, 1.035))
		var key := "eng_%s_%d_%s" % [c.spec.id, bi, "on" if on else "off"]
		if src.get_meta("key", "") != key:
			var pp := src.get_playback_position() if src.playing else randf() * 0.5
			src.stream = streams.get(key); src.set_meta("key", key); src.play(pp)
		_vp(src, (-3.0 if on else -8.0) - 6.0 * talk, clampf(r * float(src.get_meta("det")) / RPMS[bi], 0.5, 2.0))

func _loop(k: String, v: float, pitch: float) -> void:
	var p: AudioStreamPlayer = env[k]
	if p.stream == null: return
	v *= 1.0 - 0.45 * talk
	if v < 0.002:
		if p.volume_db > -79.0: p.volume_db = -80.0   # turned down, not paused (see the engine layers)
		return
	if p.stream_paused: p.stream_paused = false
	if not p.playing: p.play()
	_vp(p, lerpf(p.volume_db, _db(v), 0.2), pitch)

func attach_rival(car) -> void:
	var src := AudioStreamPlayer3D.new(); src.name = "eng"; src.bus = "Engine"; src.unit_size = 6.0; src.max_distance = 70.0
	src.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP; src.attenuation_filter_cutoff_hz = 20500.0 if Q.low else 6000.0
	car.root.add_child(src)

func silence() -> void:
	# stopped rather than paused: they restart cleanly (see the engine layers)
	for pr in player_layers:
		for p in pr: p.volume_db = -80; p.stream_paused = false; p.stop()
	for k in env: env[k].volume_db = -80; env[k].stream_paused = false; env[k].stop()
	cur_spec = ""

func stop_all() -> void:
	silence()
	for pr in player_layers:
		for p in pr: p.stop()
	for k in env: env[k].stop()

# ---------- one-shots ----------
func play(k: String, vol := 1.0, pitch := 1.0) -> void:
	if muted or not streams.has(k) or vol < 0.01: return
	var p := pool[pool_k]; pool_k = (pool_k + 1) % pool.size()
	p.stream = streams[k]; p.volume_db = _db(vol); p.pitch_scale = pitch; p.play()

var _race: Node = null
func near(car) -> float:
	if _race == null or not is_instance_valid(_race): _race = get_tree().get_first_node_in_group("race")
	var R = _race
	if car == null or R == null or R.player == null or car.is_player: return 1.0
	var d := Vector2(car.x - R.player.x, car.y - R.player.y).length()
	return 1.0 / (1.0 + pow(d / 14.0, 2))

var _crash_ms := -1000; var _crash_loud := 0.0
func crash(sev: float, car) -> void:
	if sev < 0.6: return
	var k := near(car)
	if k < 0.04: return
	var s: float = minf(sev, 16.0) / 16.0
	# a pile-up reports many contacts a frame (both cars of every pair): one crash sound per ~90 ms, unless a
	# clearly bigger hit comes in. Each sound start costs real time on phones, and stacked copies just sound muddy.
	var now := Time.get_ticks_msec(); var loud := s * k
	if now - _crash_ms < 90 and loud < _crash_loud * 1.5: return
	_crash_ms = now; _crash_loud = loud
	var tier := 0 if s < 0.25 else (1 if s < 0.6 else 2)
	play("crash_%d" % tier, (0.25 + s * 0.45) * k, randf_range(0.92, 1.08))
	play("crash_real_%d" % tier, (0.4 + s * 0.6) * k, randf_range(0.94, 1.06))
	if car == null or car.is_player: duck = maxf(duck, 0.4 + s * 0.6)

func explosion(car) -> void:
	var v := near(car)
	play("thunder_near", 1.0 * v, randf_range(1.55, 1.8))   # a close thunderclap, pitched up: a sharp bang
	play("crash_2", 1.0 * v, 0.85)
	play("glass", 0.7 * v, 0.9)
func glass(car) -> void: play("glass", 0.8 * near(car), randf_range(0.95, 1.05))
func pop(car) -> void: play("pop", 0.9 * near(car))
func firework() -> void: play("firework", 0.5, randf_range(0.85, 1.15))
func cheer() -> void: play("cheer", 0.75)
func clank(car) -> void: play("clank", 0.8 * near(car))
func thunder(dist: float) -> void: play("thunder_near" if dist < 0.45 else "thunder_far", 1.0 - dist * 0.5)
func beep(go: bool) -> void: play("beep_go" if go else "beep", 0.6)
func lap() -> void: play("lap", 0.6)
func click() -> void: play("click", 0.5)

# ---- the place, and the moments that deserve a sound ----
const AMB := { "park": "park", "italy": "park", "hills": "park", "city": "city", "coast": "coast", "isle": "coast",
	"alpine": "alpine", "desert": "desert", "forest": "forest", "tropic": "tropic" }
func begin_race(biome: String) -> void:
	env.amb.stream = streams.get("amb_" + AMB.get(biome, "park")); env.amb.stop()
	env.crowd.stream = streams.get("crowd"); env.crowd.stop()
func whoosh() -> void: play("ui_whoosh", 0.22, randf_range(0.95, 1.08))
func buy() -> void: play("ui_buy", 0.55)
func level_up() -> void: play("ui_level", 0.6)
func error() -> void: play("ui_error", 0.4)
func final_lap() -> void: play("race_final", 0.55)
func win() -> void: play("race_win", 0.6)
func pass_blip() -> void: play("race_pass", 0.3)
