class_name Pacer
extends RefCounted
## Adaptive difficulty. Measures how fast the player really drives - every 40 m of track and every completed lap,
## as a fraction of the track's ideal (grip-limit) speed - and sets each rival's pace around that, spread over
## ~20% of the field, so the player always has someone to chase and someone to fend off. The estimate is kept
## between races (and saved), so the next race starts at the right level.

const SAVE := "user://pace2.cfg"   # (v2: the first version under-measured, so its saved value is ignored)
const SPREAD := 0.06              # fastest to slowest rival: about +/-3% around the player - a close field
const CLOSE := 35.0               # metres: rivals this near the player just race; further away they close up
static var memory := -1.0

var T: Track; var player: Car; var ais: Array
var ref := PackedFloat32Array()   # ideal speed at every track sample
var ref_lap := 0.0                # ideal lap time
var est := 0.8                    # player pace estimate (1.0 = ideal lap)
var bias := 1.0                   # field centre relative to the player (tier: a touch below or above)
var slots := []                   # per rival: its place in the spread, -0.5 .. +0.5
var start_prog := 0; var laps_seen := 0
var sec := PackedFloat32Array()   # per 40 m section of track: the pace the player has shown there (-1 = not yet)
var prior := 0.7
var _seg_sec := 0
var _held := 0.0; var _lap_held := 0.0; var _lap_t := 0.0
var _lp := -1; var _rt := 0.0; var _st := 0.0; var _segs := 0; var _tick := 0.0

func _init(t: Track, p: Car, a: Array) -> void:
	T = t; player = p; ais = a.duplicate(); start_prog = p.prog
	_build_ref()
	if memory < 0: _load()
	var sk := 0.0
	for ai in ais: sk += ai.skill
	sk = sk / maxf(1, ais.size())
	# tier sets where the field sits around the player: Club Cup slightly behind, Masters slightly ahead
	# (rivals lose ~3% to each other in traffic, so the centre sits a touch above the player's own pace)
	bias = clampf(1.01 + (sk - 0.86) * 0.25, 0.99, 1.04)
	est = memory if memory > 0 else 0.76
	prior = est
	sec.resize(int(ceil(T.N * T.ds / 40.0)) + 1); sec.fill(-1.0)
	# spread the rivals evenly across the band, the higher-skilled ones at the quick end
	var order := ais.duplicate(); order.sort_custom(func(a, b): return a.skill < b.skill)
	for ai in ais:
		var k := order.find(ai)
		ai.slot = (float(k) / maxf(1, ais.size() - 1)) - 0.5 if ais.size() > 1 else 0.0
	apply(true)

func _build_ref() -> void:
	var N := T.N; ref.resize(N)
	for i in N:
		var R := T.lineR[i]; var s := 30.0
		for it in 5: s = minf(95.0, sqrt(player.lat_mu(s) * T.gk(i) * D.G * R))
		ref[i] = s
	if T.kind == "oval":
		var vt := player.top_speed()
		for i in N: ref[i] = minf(ref[i], vt * 0.98)
	var dec := player.lat_mu(15) * D.G * 0.85
	for p in 2:
		for i in range(N - 1, -1, -1):
			var nx := ref[(i + 1) % N]
			ref[i] = minf(ref[i], sqrt(nx * nx + 2.0 * dec * T.ds))
	ref_lap = 0.0
	for i in N: ref_lap += T.ds / ref[i]

## called every physics step while the race is running
func step(dt: float, race_time: float, cars: Array) -> void:
	var P := player
	# the launch and the first-corner scrum say little about pace: start measuring once the field has spread out
	if race_time < 8.0 or (P.prog - start_prog) * T.ds < 300.0 or P.finished or P.retired or P.wrecked:
		_lp = -1; return
	if _lp < 0 or P.prog < _lp or P.prog - _lp > 40:
		_lp = P.prog; _rt = 0.0; _st = 0.0; _held = 0.0; _seg_sec = int(posmod(_lp, T.N) * T.ds / 40.0); return
	while _lp < P.prog:
		_lp += 1; _rt += T.ds / ref[(_lp % T.N + T.N) % T.N]
	_st += dt; _lap_t += dt
	# stuck behind someone? that's the traffic's pace, not the player's
	var my_lat := T.lateral_at(P.idx, P.x, P.y)
	for c in cars:
		if c == P: continue
		var dd: int = c.prog - P.prog
		if dd > 0 and dd * T.ds < 14.0 and absf(T.lateral_at(c.idx, c.x, c.y) - my_lat) < 2.6 and P.speed < c.speed + 1.0:
			_held += dt; _lap_held += dt; break
	if _rt * ref[(_lp % T.N + T.N) % T.N] >= 40.0 and _st > 0:
		if _held > _st * 0.5:
			_rt = 0.0; _st = 0.0; _held = 0.0; _seg_sec = int(posmod(_lp, T.N) * T.ds / 40.0); return
		# one 40 m segment: a spin costs something but can't wreck the estimate
		var r := clampf(_rt / _st, 0.45, 1.05)
		_segs += 1
		# each section is compared only with itself: a better run counts at once, a worse one pulls it down a
		# third of the way (a spin or a scruffy lap costs something, one bad moment doesn't define the driver)
		var o := sec[_seg_sec]
		sec[_seg_sec] = r if o < 0 else (r if r > o else lerpf(o, r, 0.12))
		var n := 0; var sm := 0.0
		for v in sec:
			if v > 0: n += 1; sm += v
		var cover := float(n) / sec.size()
		est = lerpf(prior, sm / n, smoothstep(0.0, 0.5, cover))
		_rt = 0.0; _st = 0.0; _held = 0.0; _seg_sec = int(posmod(_lp, T.N) * T.ds / 40.0)
	_tick += dt
	if _tick > 0.5:
		_tick = 0.0; _gaps(cars); apply(false)

func lap_done(lap_time: float) -> void:
	laps_seen += 1
	var held := _lap_held / maxf(_lap_t, 1.0); _lap_held = 0.0; _lap_t = 0.0
	# lap 1 includes the standing start, and a lap spent mostly behind someone is the traffic's lap time
	if lap_time <= 0 or laps_seen < 2 or held > 0.3: return
	# a clean lap faster than the section picture lifts every section a little toward it
	var r := clampf(ref_lap / lap_time, 0.45, 1.05)
	if r > est:
		for k in sec.size():
			if sec[k] > 0: sec[k] = lerpf(sec[k], sec[k] * r / est, 0.5)
		est = lerpf(est, r, 0.5)
	memory = est; _save()

## rivals never slow down for the player; one left far behind pushes harder (up to 8%) to get back into the fight
## close racing: a rival more than CLOSE metres from the player works its way back toward the fight - one behind
## pushes, one ahead stops extending (up to 12% either way), growing with the gap. Rivals near the player race
## at full pace and never lift because the player is alongside.
func _gaps(_cars: Array) -> void:
	for ai in ais:
		var g: float = (ai.car.prog - player.prog) * T.ds
		var want := 0.0
		# (only a car properly dropped - well out of the fight - gets a little extra, and never enough to fly past)
		if g < -60.0: want = minf(0.08, (-g - 60.0) / 600.0)
		elif g > CLOSE: want = -minf(0.12, (g - CLOSE) / 400.0)
		ai.nudge = lerpf(ai.nudge, want, 0.35)

func apply(force: bool) -> void:
	for ai in ais:
		ai.set_pace(est * (bias + ai.nudge + ai.slot * SPREAD), force)

func _save() -> void:
	var cf := ConfigFile.new(); cf.set_value("pace", "est", est); cf.save(SAVE)

func _load() -> void:
	var cf := ConfigFile.new()
	if cf.load(SAVE) == OK: memory = float(cf.get_value("pace", "est", -1.0))
