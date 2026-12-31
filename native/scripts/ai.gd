class_name AIDriver
extends RefCounted
## AI: follows its own version of the K1999 racing line with Stanley-style path tracking (line curvature
## feed-forward + heading and lateral correction), corner speeds from real grip, overtaking, side-by-side spacing
## and stuck recovery. Every driver has a personality - how much of the ideal line they use, early or late apex,
## braking point, a slow wander so no two laps are identical, how keen they are to pass, and how long they hold
## their grid lane before settling onto their line. Overall pace comes from the Pacer (adaptive difficulty).

var car: Car; var T: Track; var skill: float
var base: float; var offset: float; var want: float
var strand_t := 0.0   # (oval) how long it has been crawling about off the racing surface
var stuck := 0.0; var rev_t := 0.0; var rev_steer := 0.0; var fails := 0; var free_t := 0.0; var rev_at := Vector2.ZERO
var rescue: Callable   # (set by the race: lift a hopelessly stuck car back onto the track, out of sight)
var dbg_t := 0.0; var dbg_p: Car
var follow_t := 0.0   # moving over behind the car in front as part of a line: no second thoughts meanwhile
var pit_ok: Callable   # (set by the race: may this car be called in to pit road now)
var _rs := 0.0; var noise := 0.0; var noise_t := 0.0
var profile := PackedFloat32Array(); var li := -1
# personality
var line_k := 1.0        # 1 = full ideal line, lower = tidier, more central line
var apex := 0            # samples: + late apex, - early apex
var brake_k := 0.85      # braking effort used for the braking points
var wander_a := 0.3; var wander_f := 0.08; var wander_ph := 0.0
var risky_t := 0.0       # oval: a lane change on a car it hasn't cleared, and it isn't looking
var bold := 1.0          # keenness to pass (speed margin it needs) and how tight it squeezes by
static var race_laps := 0
## rivals' setup for the track: long gears and less wing on an oval, more wing and short gears on a twisty stage
static func ai_setup(T: Track) -> Dictionary:
	if T.kind == "oval": return { "gear": 0.75, "aero": 0.3, "bias": 0.56, "press": 0.55 }
	if T.kind == "rally": return { "gear": 0.3, "aero": 0.6, "bias": 0.5, "press": 0.45 }
	return { "gear": 0.5, "aero": 0.55, "bias": 0.55, "press": 0.5 }   # the race distance (ovals: how hard rivals race depends on how much of it is left)
static var moves := 0       # (tests: lane changes made)
static var srcs := {}
static var by_lap := {}
func _src(n: int) -> void: srcs[n] = int(srcs.get(n, 0)) + 1
var _lk_prev := -1
var moving := false     # (a move it decided on is under way - not just still finding its line off the grid)
var abort_cd := 0.0     # a move just called off: no second thoughts for a moment

## how hard to race for position, 0..1: early on rivals settle into lines and ride them (moving about costs the
## draft and gets you nowhere) - the moves come as the end nears, and the last laps are flat-out racing
func urge() -> float:
	if race_laps <= 0: return 0.6
	if Q.flag("urge1"): return 1.0
	var left := race_laps - car.laps
	var fin := maxi(1, int(round(race_laps * 0.25)))
	if left <= fin: return 1.0
	return lerpf(0.12, 0.5, smoothstep(0.0, float(race_laps - fin), float(car.laps)))
# start: hold the grid lane, then drift onto the line over `settle` metres
var lane := 0.0; var settle := 400.0; var start_prog := 0
# pace: speed scale on the grip-limit profile and a throttle ceiling, set by the Pacer
var line_eff := 1.0
var diag := {}
var slot := 0.0; var nudge := 0.0; var pace := 0.8; var spd := 0.85; var thr_cap := 1.0

static var by_car := {}   # car -> its driver (so a line can move together)

func _init(c: Car, t: Track, sk: float) -> void:
	car = c; T = t; skill = sk; by_car[c] = self
	var R := RandomNumberGenerator.new(); R.randomize()
	line_k = R.randf_range(0.55, 1.0)
	apex = R.randi_range(-3, 3)
	brake_k = R.randf_range(0.82, 1.0)
	wander_a = R.randf_range(0.2, 0.75); wander_f = R.randf_range(0.04, 0.11); wander_ph = R.randf() * TAU
	bold = R.randf_range(0.6, 1.4)
	base = R.randf_range(-0.5, 0.5)
	settle = R.randf_range(250.0, 650.0)
	var i := car.idx
	lane = T.lateral_at(i, car.x, car.y) - T.line[i] * line_k - base
	start_prog = car.prog; offset = base + lane; want = offset
	_build_profile()
	set_pace(0.8 - 0.1 * (0.9 - skill), true)

## pace = target lap speed as a fraction of the ideal lap. Corner speeds scale with it, and slower drivers
## also hold back on the straights.
func set_pace(p: float, force := false) -> void:
	p = clampf(p, 0.45, 1.05)
	if not force and absf(p - pace) < 0.002: return
	pace = p
	_set_t(_t_for(p))

## calibrated with a lone car in clear air: control setting t (CAL_T) -> real lap pace (CAL_P)
## (averaged over 4 runs on two tracks; above t = 1 the hidden headroom carries it to ~0.93 of the ideal lap)
const CAL_T := [0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1.0, 1.15, 1.3, 1.45, 1.6, 1.8, 2.1, 2.4]
const CAL_P := [0.442, 0.459, 0.549, 0.627, 0.694, 0.761, 0.788, 0.796, 0.826, 0.872, 0.912, 0.931, 0.963, 0.991, 1.033]
static func _t_for(p: float) -> float:
	if p <= CAL_P[0]: return CAL_T[0]
	for k in range(1, CAL_P.size()):
		if p <= CAL_P[k]: return lerpf(CAL_T[k - 1], CAL_T[k], (p - CAL_P[k - 1]) / maxf(CAL_P[k] - CAL_P[k - 1], 1e-4))
	return CAL_T[CAL_T.size() - 1]

func _set_t(t: float) -> void:
	# past the car's own limit (t > 1) a rival gets hidden headroom - more power, a little more grip - so it can
	# still match a fast player in an upgraded car
	var x := maxf(0.0, t - 1.0)
	# (headroom is mostly grip - braking later, carrying more through the turns - and only a sliver of power:
	# a rival that simply out-drags you down every straight feels like a cheat, and is one)
	car.ai_power = 1.0 + minf(0.05, x * 0.25); car.ai_grip = 1.0 + minf(0.3, x * 0.45)
	# (not on an oval: there the pack runs flat out on equal engines, and the pace is set by the speed cap and
	# the draft - hidden power there made rivals launch away and then come back like a train)
	if T.kind == "oval": car.ai_power = 1.0 + minf(0.02, x * 0.06); car.ai_grip = 1.0 + x * 0.05
	var s := t / 0.9
	spd = clampf(s, 0.42, 1.03 * sqrt(car.ai_grip))   # corners: never crawling; the quickest right at the grip limit
	thr_cap = clampf(1.0 - (0.95 - s) * 1.0, 0.3, 1.0)
	# quick drivers use (nearly) the whole line; their own style still shows, just less
	line_eff = lerpf(line_k, 1.0, clampf((t - 0.7) / 0.35, 0.0, 1.0) * 0.8)

func _tgt(i: int) -> float:
	return T.line[(i + apex + T.N) % T.N] * line_eff

func _build_profile() -> void:
	var N := T.N; profile.resize(N)
	# grip-limit speeds on the line; the Pacer scales them (spd), so the braking curve is effort-limited too
	var tighter := 0.9 + 0.1 * line_k          # a tidier line is a tighter line: a bit slower through the turn
	for i in N:
		var R := T.lineR[i] * tighter; var s := 30.0
		for it in 5: s = minf(95.0, sqrt(car.lat_mu(s) * T.gk(i) * D.G * R))
		profile[i] = s
	var dec := car.lat_mu(15) * D.G * brake_k
	for p in 2:
		for i in range(N - 1, -1, -1):
			var nx := profile[(i + 1) % N]
			profile[i] = minf(profile[i], sqrt(nx * nx + 2.0 * dec * T.ds))
	if T.kind == "oval":
		# each lane has its own radius through the turns: the bottom lane is tighter and slower than the top
		lane_prof.clear()
		var Ls := T.lanes()
		for k in Ls.size():
			var pr := PackedFloat32Array(); pr.resize(N)
			for i in N:
				var kk := T.curv_s(i)
				var R := 1e5 if absf(kk) < 1e-5 else maxf(8.0, 1.0 / absf(kk) - Ls[k] * signf(kk))
				var s := 30.0
				for it in 5: s = minf(95.0, sqrt(car.lat_mu(s) * T.gk_at(i, Ls[k]) * D.G * R))
				pr[i] = s
			for p in 2:
				for i in range(N - 1, -1, -1):
					var nx := pr[(i + 1) % N]
					pr[i] = minf(pr[i], sqrt(nx * nx + 2.0 * dec * T.ds))
			lane_prof.append(pr)

func update(dt: float, cars: Array, race_time: float) -> void:
	var c := car; var N := T.N
	if c.wrecked:
		c.throttle = 0; c.brake = 1; c.steer_in = 0; return
	var sp := c.speed; var i := c.idx
	# (stood in the pit box being serviced is not stuck: no backing up out of it - the race drives it on pit road)
	if c.pit != 0:
		rev_t = 0.0; stuck = 0.0; c.reverse = false
	if rev_t > 0:
		rev_t -= dt; c.reverse = true; c.throttle = 0.7; c.brake = 0; c.steer_in = -rev_steer
		if rev_t <= 0.0:
			# did backing up get it anywhere? if not, the next try goes the other way
			var moved := Vector2(c.x - rev_at.x, c.y - rev_at.y).length()
			if moved < 1.0: fails += 1
			else: fails = maxi(0, fails - 1)
		return
	c.reverse = false
	if sp > 6.0: free_t += dt
	if free_t > 3.0: fails = 0; free_t = 0.0
	var fx := cos(c.hd); var fy := sin(c.hd)
	var along := fx * T.tx[i] + fy * T.ty[i]
	if race_time > 2 and sp < 1.2: stuck += dt
	else: stuck = maxf(0.0, stuck - dt * 0.5)
	if stuck > 1.4 or (along < -0.3 and sp < 5 and race_time > 2):
		stuck = 0; free_t = 0.0
		# wedged for good (a dozen tries, ~20 s): put back on the track - but only well away from the player's view
		if fails >= 10 and rescue.is_valid() and rescue.call(c): fails = 0; return
		rev_t = 1.4 + 0.3 * float(fails % 3); rev_at = Vector2(c.x, c.y)
		rev_steer = 1.0 if (fx * T.ty[i] - fy * T.tx[i]) > 0 else -1.0
		if fails % 2 == 1: rev_steer = -rev_steer
		return
	if T.kind == "oval":
		_update_oval(dt, cars); return
	# traffic
	var blocker = null; var bd := 1e9; var push := 0.0; var yield_to := false
	var my_lat := T.lateral_at(i, c.x, c.y)
	for o in cars:
		if o == c: continue
		var dd: float = o.prog - c.prog
		if dd > N / 2.0: dd -= N
		if dd < -N / 2.0: dd += N
		dd *= T.ds
		if dd < -6 or dd > 30: continue
		var o_lat := T.lateral_at(o.idx, o.x, o.y); var gap := my_lat - o_lat
		if absf(dd) < 6 and absf(gap) < 2.7:
			push += signf(gap if gap != 0 else (1.0 if c.prog % 2 == 1 else -1.0)) * (2.7 - absf(gap))
			if dd > 1 and not o.is_player: yield_to = true   # (a rival never backs off for the player)
		if dd > 0 and absf(gap) < 3.0 and dd < bd:
			bd = dd; blocker = { "o": o, "lat": o_lat, "dd": dd }
	# the line this driver wants: their own version of the ideal, a slow wander, and early in the race
	# whatever's left of their grid lane
	var gone := (c.prog - start_prog) * T.ds
	var lane_w := 1.0 - smoothstep(0.0, settle, gone)
	var vt_here: float = profile[(i + 2) % N] * spd
	var mine := base + wander_a * sin(race_time * wander_f * TAU + wander_ph) + lane * lane_w
	# go round it when it's no quicker than us (a car that has slowed right down: always)
	if blocker != null and (sp > blocker.o.speed - bold or blocker.o.wrecked or blocker.o.speed < vt_here * 0.8):
		var lim := T.hw - 1.3; var ol: float = blocker.lat
		var side := -1.0 if ol > _tgt(i) else 1.0
		var gapw := 3.6 - 0.4 * bold
		var tgt := ol + side * gapw
		if absf(tgt) > lim: tgt = ol - side * gapw
		want = clampf(tgt, -lim, lim) - _tgt(i)
	else: want = mine
	want += push * 1.2
	offset += clampf(want - offset, -2.5 * dt, 2.5 * dt)
	# path tracking on the line itself
	if li < 0: li = i
	var bd2 := 1e18; var best := li
	for k in range(-6, 11):
		var q := (li + k + N) % N; var d2 := (T.lx[q] - c.x) * (T.lx[q] - c.x) + (T.ly[q] - c.y) * (T.ly[q] - c.y)
		if d2 < bd2:
			bd2 = d2; best = q
	li = i if bd2 > 400 else best
	var lat := clampf(_tgt(li) + offset, -(T.hw - 1.1), T.hw - 1.1)
	var tx := T.x[li] + T.nx[li] * lat; var ty := T.y[li] + T.ny[li] * lat
	var lhd := T.lhd[(li + int(round(sp * 0.08 / T.ds))) % N]
	var e := (tx - c.x) * -sin(lhd) + (ty - c.y) * cos(lhd)
	var he := wrapf(lhd + atan(2.4 * e / (sp + 6)) - c.hd, -PI, PI)
	var kff := T.lineK[(li + int(round(sp * 0.22 / T.ds))) % N]
	var want_yaw := maxf(c.fwd_speed, 2.0) * kff + 3.2 * he
	noise_t -= dt
	if noise_t < 0:
		noise_t = 0.4 + randf(); noise = (randf() - 0.5) * (1.0 - skill) * 0.9
	var vxL := c.vx * fx + c.vy * fy; var vyL := -c.vx * fy + c.vy * fx
	var beta := atan2(vyL, absf(vxL)) if sp > 4 else 0.0
	var grip_yaw := c.lat_mu(sp) * D.G / maxf(sp, 1.0) * 1.1
	c.steer_in = clampf(clampf(want_yaw, -grip_yaw, grip_yaw) / maxf(c.max_yaw(sp), 0.05) + noise, -1, 1)
	# speed
	var vt := profile[(i + 2) % N] * spd
	for wv in c.dmg.wheels:
		if wv.punct:
			vt *= 0.85; break
	vt *= 0.9 + 0.1 * c.steer_mul
	# don't run into the car ahead - but only while it is actually in the way: once this driver has moved out
	# beside it (about a car width across) it is free to go by, instead of sitting behind a slow car forever
	if blocker != null and blocker.dd < 22 and absf(my_lat - float(blocker.lat)) < 2.1:
		vt = minf(vt, blocker.o.speed + maxf(0.0, blocker.dd - 6) * 0.8)
	if yield_to: vt *= 0.97
	var kn := T.lineK[i]; var err_out := -(my_lat - (_tgt(i) + offset)) * signf(kn if kn != 0 else 1.0)
	if absf(kn) > 1.0 / 200 and err_out > 0.6: vt *= 1.0 - minf(0.25, (err_out - 0.6) * 0.12)
	if not diag.is_empty():
		var key := "brake" if sp > vt + 1.2 else ("full" if sp < vt - 1.0 and c.throttle >= thr_cap * 0.99 else ("held" if sp < vt - 1.0 else "cruise"))
		diag[key] = diag.get(key, 0.0) + dt
		if absf(T.lineK[i]) > 1.0 / 60.0: diag["corner_ratio"] = diag.get("corner_ratio", 0.0) + dt * sp / maxf(vt, 1.0); diag["corner_t"] = diag.get("corner_t", 0.0) + dt
		if absf(beta) > 0.14: diag["beta"] = diag.get("beta", 0.0) + dt
		if c.slip > 0.6: diag["slip"] = diag.get("slip", 0.0) + dt
		if err_out > 0.6 and absf(kn) > 1.0 / 200: diag["wide"] = diag.get("wide", 0.0) + dt
	if sp < vt:
		c.throttle = (0.3 if absf(beta) > 0.14 else (0.55 if c.slip > 0.6 else 1.0)) * thr_cap; c.brake = 0
	elif sp > vt + 1.2:
		c.throttle = 0; c.brake = clampf((sp - vt) / 6.0, 0.2, 1)
	else:
		c.throttle = 0.35; c.brake = 0


# ======================================================================= ovals
## Pack racing: every driver holds a lane and sits in the draft of the car ahead in it, nose to tail. When the
## line it's in is holding it up it looks for a gap in a lane alongside - only one that is clear beside and just
## behind - and pulls out to start (or join) another line; caught mid-move by a car arriving there, it goes back.
var lane_k := -1; var lane_lat := 0.0; var lane_t := 0.0; var run_t := 0.0
var lane_prof: Array = []   # per lane: grip-limit speed round the oval
var lane_jit := 0.0         # this driver's own groove inside a lane (lines never look ruled)
static var oval_vtop := 60.0  # the player's car flat out: rivals' straight-line pace is set against it
const DRAFT_GAP := 7.2    # centre to centre, about a metre and a half between bumpers

func _gap_m(o: Car) -> float:
	var dd: float = o.prog - car.prog
	if dd > T.N / 2.0: dd -= T.N
	if dd < -T.N / 2.0: dd += T.N
	return dd * T.ds

## no car in lane k from `back` metres behind to `fwd` metres ahead of us
## the car right behind (tucked in, same line) moves over with us, and the one behind it, ...
func _bring(c: Car, from_k: int, to_k: int, cars: Array, depth: int) -> void:
	if depth <= 0: return
	var L := T.lanes()
	var best: Car = null; var bd := 15.0
	for o: Car in cars:
		if o == c or o.is_player or o.wrecked or o.pit != 0 or o.yielding: continue
		var d := wrapf((c.idx - o.idx) * T.ds, -T.N * T.ds * 0.5, T.N * T.ds * 0.5)
		if d > 3.0 and d < bd and absf(o.lat_now - L[from_k]) < 1.8: best = o; bd = d
	if best == null or not by_car.has(best): return
	var dr: AIDriver = by_car[best]
	if dr.lane_k != from_k: return
	# (room for it there, the car it follows apart - a line move is one car after another into the same gap)
	if not dr.lane_free(to_k, cars, -6.0, 3.5, false, c): return
	dr.lane_k = to_k; dr.lane_t = randf_range(4.0, 6.0); dr.run_t = 2.0; dr.follow_t = 2.5; best.run_hold = 7.0
	if Q.flag("passdbg"): print("   BRING %s -> lane %d (behind %s by %.1f)" % [best.name, to_k, c.name, bd]); dr.dbg_t = 6.0; dr.dbg_p = R_player(cars)
	dr._bring(best, from_k, to_k, cars, depth - 1)

static func R_player(cars: Array) -> Car:
	for o: Car in cars: if o.is_player: return o
	return null

var _km := -1.0
func _kmax() -> float:
	if _km < 0.0:
		_km = 0.0
		for j in T.N: _km = maxf(_km, absf(T.curv_s(j)))
	return _km

func lane_free(k: int, cars: Array, back: float, fwd: float, pred := true, skip: Car = null) -> bool:
	var L := T.lanes()
	var mid := (L[k] + car.lat_now) * 0.5
	for o: Car in cars:
		if o == car or o == skip or (o.wrecked and absf(o.lat_now) > T.hw + 1.0): continue   # (a wreck on the track is in the way)
		var dd := _gap_m(o)
		# (the gap a move takes ~1.5 s to make: a quicker car coming up that lane needs more room behind, a slower
		# one in it ahead is reached sooner - most of the side-swipes were moves into a gap that closed mid-move)
		var cl := (o.speed - car.speed) if pred else 0.0
		var b2 := back - maxf(0.0, cl) * 1.5
		var f2 := fwd + maxf(0.0, -cl) * 1.2
		if dd < b2 or dd > f2: continue
		if absf(o.lat_now - L[k]) < 2.4 or absf(o.lane_tgt - L[k]) < 1.6: return false
		if absf(dd) < 5.5 and absf(o.lat_now - mid) < 1.9: return false   # (someone in the way across)
	return true

## the nearest car ahead in lane k: [distance, car] (distance 1e9 when the lane is open)
func lane_ahead(k: int, cars: Array) -> Array:
	var L := T.lanes(); var bd := 1e9; var bo = null
	for o: Car in cars:
		if o == car or (o.wrecked and absf(o.lat_now) > T.hw + 1.0): continue   # (a wreck on the track is in the way)
		var dd := _gap_m(o)
		if dd <= 1.5 or dd > 80.0: continue
		if absf(o.lat_now - L[k]) < 2.0 and dd < bd: bd = dd; bo = o
	return [bd, bo]

## steering that holds a lateral position on an oval: follow the centre line's own heading and bend
static func lane_steer(c: Car, T: Track, lat: float) -> float:
	var sp := c.speed; var i := c.idx; var N := T.N
	var la := (i + int(round(sp * 0.08 / T.ds))) % N
	var thd := atan2(T.ty[la], T.tx[la])
	var px := T.x[i] + T.nx[i] * lat; var py := T.y[i] + T.ny[i] * lat
	var e := (px - c.x) * -sin(thd) + (py - c.y) * cos(thd)
	# steer on the direction the car is actually travelling, not where its nose points: a car cornering hard on the
	# banking runs a few degrees of slip, and chasing its nose would let it creep up the track
	var course := atan2(c.vy, c.vx) if sp > 5.0 else c.hd
	var he := wrapf(thd + atan(3.6 * e / (sp + 6.0)) - course, -PI, PI)
	var kff := T.curv[(i + int(round(sp * 0.2 / T.ds))) % N]
	var want_yaw := maxf(c.fwd_speed, 2.0) * kff + 3.0 * he
	var grip_yaw := c.lat_mu(sp) * c.bank_gk * D.G / maxf(sp, 1.0) * 1.1
	return clampf(clampf(want_yaw, -grip_yaw, grip_yaw) / maxf(c.max_yaw(sp), 0.05), -1.0, 1.0)

func _update_oval(dt: float, cars: Array) -> void:
	var c := car; var i := c.idx; var N := T.N; var L := T.lanes()
	if c.pit != 0: return   # (on pit road the race drives the car)
	var my_lat := T.lateral_at(i, c.x, c.y)
	# knocked down off the track (onto the apron, pit road, the infield) and crawling: after a few seconds it's put
	# back on the track out of the player's sight - left there it wandered pit road in the way of every stop
	if absf(my_lat) > T.hw + 2.0 and c.speed < 9.0:
		strand_t += dt
		if strand_t > 6.0 and rescue.is_valid() and rescue.call(c): strand_t = 0.0; lane_k = -1; return
	else: strand_t = maxf(0.0, strand_t - dt)
	var ur := urge()
	if lane_k < 0: lane_k = T.lane_near(my_lat); lane_lat = my_lat; lane_t = randf_range(4.0, 8.0); lane_jit = randf_range(-0.35, 0.35)
	var a := lane_ahead(lane_k, cars)
	# the slower of the lane we're in and the lane we're heading for
	var lp: PackedFloat32Array = lane_prof[lane_k]; var lq: PackedFloat32Array = lane_prof[T.lane_near(my_lat)]
	# (never past the grip limit in a turn: a rival over it just slides up into the wall)
	var vt_free: float = minf(lp[(i + 2) % N], lq[(i + 2) % N]) * minf(spd, 0.995) * sqrt((1.0 + 0.45 * c.aero_k + 0.35 * c.catch_k) * c.tyre_grip())
	# straight-line pace follows the pacer too (on an oval it's flat out most of the way, so power decides):
	# a rival can't simply outrun the player's car, the draft is what makes the difference
	# (never quite the player's own clean-air top speed: a player alone can hang on to the pack, and in the draft
	# can catch it - rivals gain on each other through the draft and their line choice, not raw speed)
	# ... but a line working together in the draft does reel in a car on its own out front
	# with the speed the air lets this car carry (its draft, its train): a long line does go faster
	# (the same engine as yours: a rival on its own is as quick as you on your own, give or take a per cent -
	# the draft is all the difference, and a line of them is a lot quicker than one car)
	vt_free = minf(vt_free, oval_vtop * clampf(0.99 + 0.012 * (slot - 0.5) + 0.01 * nudge, 0.975, 1.0) * pow(1.0 / ((1.0 - c.aero_k) * c.lane_drag(T)), 1.0 / 3.0))
	# (cooking the engine: rivals back off to bring the temperature down rather than blow it)
	if c.eng_t > 118.0: vt_free *= lerpf(1.0, 0.85, clampf((c.eng_t - 118.0) / 10.0, 0.0, 1.0))
	var vt := vt_free
	if a[1] != null and a[0] < 45.0:
		var o: Car = a[1]
		vt = minf(vt, o.speed + (float(a[0]) - DRAFT_GAP) * 0.6)
	# trouble ahead: a car spinning, wrecked or suddenly slow, anywhere across the track - steer for the far side
	# of it and, if it's in our path, stand on the brakes (the reason a crash in front of you is survivable)
	var hz_d := 1e9; var hz_lat := 0.0; var hz_v := 0.0
	for o: Car in cars:
		if o == c: continue
		var hd := _gap_m(o)
		if hd < 1.0 or hd > 75.0 or hd > hz_d: continue
		if absf(o.lat_now) > T.hw + 1.0: continue
		# (a car giving way down at the bottom is out of the way: a hazard only to whoever's in the bottom lane)
		if o.yielding and o.spin_t <= 0.05 and not o.wrecked and absf(L[lane_k] - o.lat_now) > 2.8: continue
		if o.spin_t > 0.05 or o.wrecked or o.speed < c.speed * 0.72:
			hz_d = hd; hz_lat = o.lat_now; hz_v = o.speed
	# (only if it's in my lane: a lane that's clear of it is kept - no swapping about for one that's "a bit
	# better" every moment as the car moves across)
	if hz_d < 75.0 and absf(L[lane_k] - hz_lat) < 2.8:
		var bestk := lane_k; var bestv := -1e9
		# the nearest lane that's clear of it - not the furthest one away: a whole pack scattering across the
		# track for one slow car is a bigger accident than the car
		for k2 in L.size():
			var sc := -absf(L[k2] - my_lat) - (20.0 if absf(L[k2] - hz_lat) < 2.8 else 0.0)
			if not lane_free(k2, cars, -4.0, 5.0) and k2 != lane_k: sc -= 6.0
			if sc > bestv: bestv = sc; bestk = k2
		if bestk != lane_k: lane_k = bestk; lane_t = 2.5; _src(379)
		if absf(my_lat - hz_lat) < 2.8 or absf(lane_lat - hz_lat) < 2.8:
			vt = minf(vt, hz_v + sqrt(2.0 * 9.0 * maxf(0.0, hz_d - 7.0)))
	var held: bool = a[1] != null and a[0] < 24.0 and vt_free > (a[1] as Car).speed + 0.6
	# nobody pushes the player along out front: stuck behind you, a rival goes for a way round
	if a[1] != null and (a[1] as Car).is_player and float(a[0]) < 30.0: held = true
	lane_t -= dt
	if dbg_t > 0.0:
		dbg_t -= dt
		if fmod(dbg_t, 0.5) < dt:
			print("   RUN %s gap %.1f lat %.1f/%.1f v %.1f/%.1f aero %.2f/%.2f train %d/%d" % [c.name, _gap_m(dbg_p), c.lat_now, dbg_p.lat_now, c.speed, dbg_p.speed, c.aero_k, dbg_p.aero_k, c.train_n, dbg_p.train_n])
	var settled := absf(lane_lat - L[lane_k] - lane_jit) < 0.25
	# --- being lapped (or too damaged to race): a quicker car coming up behind - get down to the inside line and
	# stay there, a touch off the pace, until it's by. No racing it, no blocking, no pulling out.
	var ik := 0 if T.turn_sg < 0 else L.size() - 1
	var yielding := false
	var crip: bool = c.top_speed() < oval_vtop * 0.93 or c.dmg.wheels.any(func(w): return w.punct or w.off)
	# (limping - a flat, a wheel gone, no power: it pits at once and nurses the car round at the bottom meanwhile;
	# at racing speed a car on a flat slid up into everyone alongside)
	if crip:
		yielding = true
		if not c.pit_req and pit_ok.is_valid() and pit_ok.call(c): c.pit_req = true
		vt = minf(vt, vt_free * 0.82)
	for o: Car in cars:
		if o == c or o.wrecked or o.pit != 0 or o.finished: continue
		var db := -_gap_m(o)              # how far behind us it is
		if db < 0.0 or db > 90.0: continue
		var lapping: bool = o.prog > c.prog + T.N * 0.5
		if lapping or (crip and o.speed > c.speed + 2.0):
			yielding = true; break
	if yielding:
		run_t = 0.6; lane_t = maxf(lane_t, 1.0)
		if lane_k != ik:
			var nk3 := lane_k + signi(ik - lane_k)
			if lane_free(nk3, cars, -6.0, 5.0): lane_k = nk3; _src(413)
		elif settled: vt *= 0.985
	held = held and not yielding
	c.yielding = yielding
	# --- a car getting out of the way ahead in my line (lapped, or limping): don't sit on its bumper and don't
	# squeeze by on the inside - take the next line up, as soon as it's clear
	if not yielding and a[1] != null and (a[1] as Car).yielding and float(a[0]) < 70.0:
		var up := lane_k - signi(ik - lane_k) if lane_k == ik else lane_k
		if up != lane_k and up >= 0 and up < L.size():
			if lane_free(up, cars, -9.0, 8.0): lane_k = up; lane_t = randf_range(2.0, 3.0); _src(422)
			else: vt = minf(vt, (a[1] as Car).speed + (float(a[0]) - 9.0) * 0.5)
	# --- working together: a draft line moves as one. The car ahead in my line pulls out to pass - go with it,
	# right on its bumper (a line that splits up when it pulls out loses the run it built)
	if settled and not yielding and hz_d >= 75.0 and a[1] != null and float(a[0]) < 16.0:
		var lead: Car = a[1]
		var lk := T.lane_near(lead.lane_tgt) if absf(lead.lane_tgt) < 50.0 else lane_k
		# (only when it's a real run - the car ahead pulled out to pass - not every time it shifts about)
		if lk != lane_k and lead.run_hold > 0.0 and absf(lead.lane_tgt - L[lane_k]) > 2.0 and lane_free(lk, cars, -6.0, float(a[0]) - 4.0) and randf() < dt * 6.0 * (0.6 + 0.4 * bold):
			lane_k = lk; lane_t = randf_range(1.5, 3.0); _src(430)
	# --- blocking: leading my line and a quicker run is coming up the next lane - move over and shut the door
	if settled and not yielding and hz_d >= 75.0 and (a[1] == null or float(a[0]) > 26.0) and lane_t < 1.2:
		for sd in [-1, 1]:
			var nk: int = lane_k + sd
			if nk < 0 or nk >= L.size(): continue
			var threat = null; var tgap := 0.0
			for o: Car in cars:
				if o == c or o.wrecked: continue
				var dd := _gap_m(o)
				if dd > -26.0 and dd < -7.0 and absf(o.lat_now - L[nk]) < 1.6 and o.speed > c.speed + 1.5 and o.train_n >= 2:
					threat = o; tgap = -dd
			if threat != null and ur > 0.6 and lane_free(nk, cars, -8.0, 6.0) and randf() < dt * 0.8 * bold * ur:
				lane_k = nk; lane_t = randf_range(2.0, 3.5); _src(443); break
	# --- the line: rivals run in as few lines as they can, as long as they can - in a train, nose to tail, nobody
	# weaving. A car only pulls out when it has the run on the car in front (it's closing, it's right on it), and
	# then for a lane that's open or going quicker; the car behind it, its backup, goes with it (above) and the two
	# make a new line - quick if it gathers more cars, slow and soon back in if not. A car out on its own in clean
	# air goes and joins the nearest line, the longest one in reach.
	# (a run on the car ahead is used when it comes, not at the next routine look round: checked every half second)
	run_t -= dt
	# (the run is the speed the draft would give it in clean air, not the speed it's held to tucked in behind: a car
	# sitting in the tow is pinned to the speed of the car in front, so "is it already quicker" never came true and
	# a line of rivals just followed the leader round)
	var run_on: bool = held and a[1] != null and float(a[0]) < 16.0 and vt_free > (a[1] as Car).speed + 0.8
	# (a restart: everyone holds the line they lined up in until the field has strung out a bit - no diving about
	# in a pack that's still two-wide and nose to tail)
	# (held through the first turns too: the field still nose to tail and two-wide, braking together)
	var restart: bool = Car.cz_ref != null and Car.cz_ref.green_t >= 0.0 and (Car.cz_ref.green_t < 9.0 or (Car.cz_ref.green_t < 24.0 and absf(T.curv_s(i)) > 0.35 * _kmax()))
	# (and the line moves come back one car at a time, not the whole field at the same instant)
	if restart: run_on = false; lane_t = maxf(lane_t, maxf(0.0, 9.0 - Car.cz_ref.green_t) + 0.5 + 4.0 * fposmod(float(c.name.hash() % 997) * 0.618, 1.0))
	# (early in the race a run has to be a big one to be worth pulling out of the line for)
	var need := lerpf(2.6, 0.8, ur)
	run_on = run_on and vt_free > (a[1] as Car).speed + need if run_on else false
	if run_on and run_t <= 0.0 and ur > 0.45: lane_t = 0.0; run_t = 1.2
	if lane_t <= 0.0 and settled and c.speed > 15.0:
		lane_t = randf_range(2.5, 5.0) / bold * lerpf(3.0, 1.0, ur)
		var closing: bool = a[1] != null and float(a[0]) < 16.0 and vt_free > (a[1] as Car).speed + need
		var want_move := held and closing and randf() < 0.6 * bold * lerpf(0.08, 1.0, ur)
		if Q.flag("passdbg") and a[1] != null and (a[1] as Car).is_player and float(a[0]) < 20.0:
			print("PASSDBG %s gap %.1f vfree %.1f lead %.1f me %.1f held %s closing %s want %s" % [c.name, float(a[0]), vt_free, (a[1] as Car).speed, c.speed, str(held), str(closing), str(want_move)])
		var alone: bool = a[1] == null or float(a[0]) > (45.0 if ur > 0.6 else 70.0)
		if not want_move and alone:
			# count the cars just up the road in each lane in reach, and slot in at the back of the biggest line
			var best_k := -1; var best_n := 0
			for sd in [-1, 1, -2, 2]:
				var nk: int = lane_k + sd
				if nk < 0 or nk >= L.size(): continue
				if absi(sd) == 2 and not lane_free(lane_k + signi(sd), cars, -9.0, 9.0): continue
				var na := lane_ahead(nk, cars)
				# (a line near enough to actually tuck in behind - not one 70 m up the road)
				if na[1] == null or float(na[0]) < 7.0 or float(na[0]) > 40.0: continue
				if not lane_free(nk, cars, -10.0, float(na[0]) - 6.0): continue
				var tn: int = (na[1] as Car).train_n + 1 - absi(sd) / 2
				if tn > best_n: best_n = tn; best_k = nk
			if best_k >= 0 and best_n >= 3: lane_k = lane_k + signi(best_k - lane_k); lane_t = randf_range(6.0, 10.0); _src(484)
		if want_move:
			var best_k := -1; var best_s := -1e9
			for sd in [-1, 1]:
				var nk: int = lane_k + sd
				if nk < 0 or nk >= L.size(): continue
				# (now and then a rival moves over on a car it hasn't quite cleared - that's how the big ones start)
				var risky := randf() < 0.012 * (1.25 - skill) * bold
				if not lane_free(nk, cars, -4.0 if risky else -11.0, 8.0):
					if Q.flag("passdbg") and a[1] != null and (a[1] as Car).is_player: print("   PASSDBG %s lane %d not free" % [c.name, nk])
					continue
				var na := lane_ahead(nk, cars)
				if Q.flag("passdbg") and a[1] != null and (a[1] as Car).is_player: print("   PASSDBG %s lane %d ahead %s" % [c.name, nk, str(na)])
				# worth it: open air, or a line further up the road and going quicker than ours
				var sc := 0.0
				if na[1] == null: sc = 2.0
				elif float(na[0]) > float(a[0]) + 8.0 and (na[1] as Car).speed > (a[1] as Car).speed - 0.3: sc = 1.0 + 0.2 * (na[1] as Car).train_n
				elif (na[1] as Car).speed > (a[1] as Car).speed + 0.8: sc = 1.0 + 0.2 * (na[1] as Car).train_n
				else: continue
				if sc > best_s:
					best_s = sc; best_k = nk
					if risky and not lane_free(nk, cars, -9.0, 7.0): risky_t = 1.6
			if best_k >= 0:
				var from_k := lane_k
				lane_k = best_k; lane_t = randf_range(3.0, 6.0) / bold; _src(508)
				# a run is made as a line: the cars tucked in behind go with it, so the new line has its push
				# (one car on its own out of the draft just stalled alongside the leader and fell back in)
				_bring(c, from_k, best_k, cars, 4)
				if a[1] != null and float(a[0]) < 16.0: c.run_hold = 7.0
				if Q.flag("passdbg") and a[1] != null and (a[1] as Car).is_player: dbg_t = 8.0; dbg_p = a[1]
	# cleared the car on the inside (or nobody there): back down toward the bottom line - it's the shortest way
	# round, and the outside line only ever pays while it's passing
	var dn_k := lane_k + signi(ik - lane_k)
	if not yielding and not c.pit_req and settled and lane_t <= 0.0 and lane_k != ik and hz_d >= 75.0 and c.train_n <= 1 and lane_free(dn_k, cars, -7.0, 22.0):
		lane_k = dn_k; lane_t = randf_range(2.5, 4.0); _src(518)
	# mid-move and somebody is suddenly there alongside: back to the lane we came from
	risky_t -= dt
	# (only for real: someone actually alongside, not just a car we're catching up there)
	follow_t -= dt
	# (once per move, then it's committed to where it went back to - flicking between the two lanes as the car in
	# the way came and went was the constant weaving)
	abort_cd -= dt
	if settled: moving = false
	if moving and not settled and risky_t <= 0.0 and follow_t <= 0.0 and abort_cd <= 0.0 and not lane_free(lane_k, cars, -5.0, 4.5, false):
		lane_k = T.lane_near(my_lat - (L[lane_k] - my_lat) * 0.6)
		abort_cd = 3.0; lane_t = maxf(lane_t, 3.0); moving = false; _src(524)
	if lane_k != _lk_prev:
		if _lk_prev >= 0:
			moving = true
			moves += 1
			by_lap[c.laps] = int(by_lap.get(c.laps, 0)) + 1
		_lk_prev = lane_k
	# coming in to pit: get down to the inside lane in good time for the pit entry
	if c.pit_req:
		ik = 0 if T.turn_sg < 0 else L.size() - 1
		if lane_k != ik:
			var nk2 := lane_k + signi(ik - lane_k)
			# close to the entry: squeeze down into any gap, and lift to drop in behind if there isn't one
			var late := c.pit_ahead < 480.0
			# (a proper gap, not a squeeze: the move's made in good time - and if there's no gap, lift for one)
			if lane_free(nk2, cars, -5.0, 4.5): lane_k = nk2; _src(536)
			elif late: vt *= 0.93
	if c.pit_wait: vt *= 0.85
	# (giving way: right down at the bottom of the track, below the inside line)
	var lane_aim: float = L[lane_k] + lane_jit
	if yielding and lane_k == ik: lane_aim = float(T.turn_sg) * (T.hw - 1.6)
	lane_lat = move_toward(lane_lat, lane_aim, (5.0 if hz_d < 75.0 else 2.0) * dt)
	# (others see where it's going the moment it decides, not only once it's half-way over: two cars from the two
	# lines both taking the open lane between them was the restart pile-up)
	c.lane_tgt = lane_aim
	# door to door: give a car alongside its room
	var aim := lane_lat
	for o: Car in cars:
		if o == c or o.wrecked: continue
		var dd := _gap_m(o)
		if absf(dd) > 4.8: continue   # overlapping, side by side
		var dl := o.lat_now - my_lat
		if absf(dl) > 0.8 and absf(dl) < 3.4: aim -= signf(dl) * (3.4 - absf(dl)) * (0.25 if risky_t > 0.0 else lerpf(0.95, 0.6, clampf((bold - 0.6) / 0.8, 0.0, 1.0)))
	noise_t -= dt
	if noise_t < 0:
		noise_t = 0.4 + randf(); noise = (randf() - 0.5) * (1.0 - skill) * 0.25
	aim = clampf(aim, -T.hw + 1.6, T.hw - 1.6)
	c.steer_in = clampf(lane_steer(c, T, aim) + noise, -1.0, 1.0)
	if c.speed < vt:
		c.throttle = thr_cap; c.brake = 0.0
	elif c.speed > vt + 1.5:
		c.throttle = 0.0; c.brake = clampf((c.speed - vt) / (4.0 if (a[1] != null and float(a[0]) < 16.0) else 8.0), 0.1, 1.0 if hz_d < 75.0 else 0.8)
	else:
		c.throttle = 0.4; c.brake = 0.0
