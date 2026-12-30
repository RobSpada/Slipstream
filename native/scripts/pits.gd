class_name Pits
extends RefCounted
## Oval race strategy: fuel, tyres and pit stops.
##
## A full tank lasts six and a half laps flat out on your own (running in a draft line stretches it a good way), and
## the tyres lose grip as they wear: worn out they hold about 16% less, so the car has to lift earlier for the
## turns. Pit road runs along the inside of the front stretch: a fast lane and a lane of boxes behind a low pit
## wall. A car that has asked to come in leaves the track at the pit entry (it has to be on the inside half of the
## track there), drives itself down pit road at the 80 km/h limit, stops in its box for the crew (fuel at a
## seventh of a tank a second, four tyres in 9.5 s or two in 5.5 s, both at once), then drives back out and
## rejoins at the bottom of the track past the pit exit. Rivals run the same rules and make their own calls:
## as late as they can on fuel, earlier for tyres if they're wearing out, a splash of fuel only near the end.

const LIMIT := 22.2            # pit road speed limit (m/s, 80 km/h)
# the way in: off the bottom of the track onto the apron at racing speed (out of everyone's way), a straight run
# down the apron to brake on, then the turn in to pit road - taken too hot, the car slides wide and misses it (or
# spins); over the line at the end of it faster than the limit and it's a speeding penalty
var DIVE := 90.0               # off the racing surface onto the apron
var BRK := 70.0                # the braking run along the apron
const BEND := 45.0             # the turn in to pit road
var RIN := 205.0               # metres from the pit entry (the commitment line) to the speed-limit line
const MU := 0.92               # grip for the turn in (the apron's flat: no banking to lean on)
const BRK_DEC := 9.5           # a good hard stop on the brakes (what the HUD and the boards are worked out from)
const A_AI := 9.0              # how hard rivals brake for it (everyone the same: nobody brakes early into anyone)
const BOX0 := 30.0             # first box, metres into the lane
const BOXG := 11.0             # box spacing
const ROUT := 95.0             # exit ramp back up to the track
const FUEL_S := 7.0            # seconds to fill an empty tank
const T4 := 9.5; const T2 := 5.5; const JACK := 1.6
const BURN_LAP := 0.85 / Car.FUEL_LAPS   # a typical lap's fuel (with some drafting), for estimates

var R: Race; var T: Track
var S0 := 0.0                  # pit entry, metres along the track
var lane_len := 0.0            # entry to the end of pit lane proper (where the exit ramp starts)
var total := 0.0               # entry to the end of the exit ramp
var isg := 1.0                 # the inside of the oval (lateral sign)
var FAST := 0.0; var BOX := 0.0; var WALL := 0.0; var APRON := 0.0
var vprof := PackedFloat32Array()   # the fastest the way in can be taken, every metre (the grip in its bends)
var venv := PackedFloat32Array()    # rivals' speed down it: braking in time for every bend and the limit line
var brake_pt := 0.0                 # where a car arriving flat out has to be braking (the "1" board)
var lapm := 0.0
var crew := {}                 # car -> its crew while stopped
var warned := {}               # player warnings already given this lap
var auto_player := false       # (tests: the player's car makes its own calls too)
static var skill_test := false # (tests: a bot drives your car but you - the test - work the pedals on pit road)

static var cur: Pits
func _init(race: Race) -> void:
	R = race; T = race.T; cur = self
	lapm = T.N * T.ds; isg = float(T.turn_sg)
	FAST = T.hw + 9.6; BOX = T.hw + 13.2; WALL = T.hw + 7.1; APRON = T.hw + 2.6
	var n := R.cars.size()
	# the front stretch (the straight through the start line)
	var kmax := 0.0
	for i in T.N: kmax = maxf(kmax, absf(T.curv_s(i)))
	var straight := func(i: int) -> bool: return absf(T.curv_s((i % T.N + T.N) % T.N)) < 0.5 * kmax
	var fa := 0; var fb := 0
	while straight.call(fa - 1) and fa > -T.N / 2: fa -= 1
	while straight.call(fb + 1) and fb < T.N / 2: fb += 1
	var mid := (fa + fb) * 0.5 * T.ds
	var slen := (fb - fa) * T.ds
	# a short oval's slower: less to brake off, a shorter way in
	if slen < 450.0: DIVE = 55.0; BRK = 35.0
	RIN = DIVE + BRK + BEND
	lane_len = RIN + BOX0 + BOXG * (n - 1) + 30.0
	total = lane_len + ROUT
	# pit road centred on it - but the way in always on the straight (diving off and braking in a turn, with the
	# field coming through it flat out behind, is how the pile-ups started); the boxes can run on round the turn
	var off := maxf(-total * 0.5 + 10.0, -slen * 0.5 + 6.0)
	S0 = wrapf(mid + off, 0.0, lapm)
	_profile()
	if Q.flag("pitsim"): print("PITLANE straight %.0f m, pit road %.0f m (lane %.0f), lap %.0f m, way in %.0f m, brake at %.0f" % [slen, total, lane_len, lapm, RIN, brake_pt])
	for k in n:
		var c: Car = R.cars[k]
		c.strat = true; c.fuel = 1.0; c.wear = 0.0
		c.fuel_rate = 1.0 / (Car.FUEL_LAPS * lapm); c.wear_rate = 1.0 / (14.0 * lapm)
		c.pit_box = RIN + BOX0 + BOXG * k

func arc(c: Car) -> float:
	if c.idx < 0: return 0.0
	return c.idx * T.ds + (c.x - T.x[c.idx]) * T.tx[c.idx] + (c.y - T.y[c.idx]) * T.ty[c.idx]

## metres past the pit entry (0 .. lap length)
func rel(c: Car) -> float:
	return wrapf(arc(c) - S0, 0.0, lapm)

## the line pit road follows (unsigned lateral, toward the inside), at r metres past the entry
func path_lat(r: float) -> float:
	if r < DIVE: return lerpf(T.hw - 1.8, APRON, _ease(r / DIVE))
	if r < DIVE + BRK: return APRON
	if r < RIN: return lerpf(APRON, FAST, _ease((r - DIVE - BRK) / BEND))
	if r < lane_len: return FAST
	return lerpf(FAST, T.hw - 2.2, smoothstep(lane_len, total, r))

static func _ease(t: float) -> float:
	t = clampf(t, 0.0, 1.0)
	return 0.5 - 0.5 * cos(PI * t)

## the way in, metre by metre: how fast its line can be held (track curve plus the line's own swerves), and the
## braking curve everyone follows down it
func _profile() -> void:
	var n := int(RIN) + 2
	vprof.resize(n); venv.resize(n)
	for k in n:
		var r := float(k)
		var i := int(wrapf(S0 + r, 0.0, lapm) / T.ds) % T.N
		var l0 := path_lat(r - 1.0); var l1 := path_lat(r); var l2 := path_lat(r + 1.0)
		var kap := T.curv_s(i) / maxf(0.2, 1.0 - T.curv_s(i) * isg * l1) + isg * (l0 - 2.0 * l1 + l2)
		vprof[k] = minf(99.0, sqrt(MU * Car.G / maxf(absf(kap), 1e-5)))
	vprof[n - 1] = minf(vprof[n - 1], LIMIT); vprof[n - 2] = minf(vprof[n - 2], LIMIT)
	var nx := vprof[n - 1]
	for k in range(n - 1, -1, -1):
		nx = minf(vprof[k], sqrt(nx * nx + 2.0 * A_AI))
		venv[k] = nx
	# where a car at a typical racing speed must be on the brakes (a fraction harder than the rivals brake)
	brake_pt = 0.0
	for k in n:
		if v_can(float(k), BRK_DEC) < 50.0: brake_pt = float(k); break

func v_line(r: float) -> float: return vprof[clampi(int(r), 0, vprof.size() - 1)]
func v_env(r: float) -> float: return venv[clampi(int(r), 0, venv.size() - 1)]
## how fast you could still be going here and make the turn in, braking hard (for the HUD: when to brake)
func v_can(r: float, dec: float) -> float:
	var best := 99.0
	var k := clampi(int(r), 0, vprof.size() - 1)
	while k < vprof.size():
		best = minf(best, sqrt(vprof[k] * vprof[k] + 2.0 * dec * maxf(0.0, k - r)))
		k += 2
	return best

func laps_left(c: Car) -> float:
	return float(R.cfg.laps) - float(c.prog) / T.N

func fuel_laps(c: Car) -> float:
	return c.fuel / BURN_LAP

## once per frame: AI calls, the player's warnings, entering pit road
func frame(dt: float) -> void:
	for c: Car in R.cars:
		if c.finished or c.wrecked or c.retired: continue
		if c.pit == 0:
			var r := rel(c)
			c.pit_ahead = wrapf(S0 - arc(c), 0.0, lapm) if c.pit_req else 1e9
			if (not c.is_player or auto_player) and c.laps != c.pit_lap:
				var ahead := wrapf(S0 - arc(c), 0.0, lapm)
				# (called in good time to get down to the bottom through a pack: further out on a long track)
				if ahead > 260.0 and ahead < maxf(520.0, 0.4 * lapm):
					c.pit_lap = c.laps
					_ai_call(c)
			c.pit_wait = false
			if c.pit_req and r < 36.0 and c.speed > 3.0 and r >= 0.0 and laps_left(c) > 0.05:
				var inside := T.out_lat(c.lat_now) < (0.3 if c.is_player else 0.15) * T.hw
				# (one at a time: a car already turning in right beside or just ahead keeps the way)
				var clear := true
				for o: Car in R.cars:
					# (a car already on the way in within a few lengths ahead or alongside: wait for the gap behind it)
					# (alongside one already on its way in: wait - drop in behind it; a car or two ahead is fine, the gap
					# opens on the brakes)
					if o != c and o.pit == 1 and absf(wrapf(rel(o) - r, -lapm * 0.5, lapm * 0.5)) < 7.0: clear = false; break
				if inside and clear: _enter(c)
				elif r < 30.0: c.pit_wait = not clear   # (still time to dive in: lift and tuck in behind)
				elif not c.is_player:
					if Q.flag("pitsim") and not warned.has("m" + c.name + str(c.laps)): warned["m" + c.name + str(c.laps)] = true; print("  MISS %s lap %d lat %.1f fuel %.2f" % [c.name, c.laps, c.lat_now, c.fuel])
				elif not warned.has("miss%d" % c.laps):
					warned["miss%d" % c.laps] = true; R.hud.toast("Missed the pit entry - be on the inside by the PIT IN line", 2)
		elif c.pit == 2:
			_service(c, dt)
	_crews(dt)
	_guide(dt)
	if R.player != null: _player_calls()

func _player_calls() -> void:
	var P := R.player
	if P.pit != 0 or P.finished: return
	var fl := fuel_laps(P); var left := laps_left(P)
	if fl >= left + 0.2: return
	var key := ""
	if fl < 1.7: key = "box"
	elif fl < 2.7: key = "low"
	if key == "" or warned.has(key + str(P.laps)): return
	warned[key + str(P.laps)] = true
	if key == "box": R.hud.toast("Fuel for %.1f laps - box this lap! Tap PIT" % fl if not P.pit_req else "Box this lap - pit is set, stay on the inside", 3)
	else: R.hud.toast("Fuel for %.1f laps - plan your stop" % fl, 1)

## a rival's call, a few hundred metres before the pit entry
func _ai_call(c: Car) -> void:
	var left := laps_left(c); var fl := fuel_laps(c)
	if left < 0.6: return
	# (in with enough left to go round once more if the entry's missed)
	var margin: float = 2.2 + (hash(c.name) % 40) / 100.0
	var need_fuel := fl < left + 0.15 and fl < margin
	var need_tyres := c.wear > 0.74 and left > 3.0 and fl < left + 1.0
	if not (need_fuel or need_tyres): return
	c.pit_req = true
	if Q.flag("pitsim"): print("  CALL %s lap %d fuel %.2f (%.1f laps) wear %.2f left %.1f" % [c.name, c.laps, c.fuel, fl, c.wear, left])
	if left < 2.6: c.pit_svc = "f"
	else: c.pit_svc = "2" if (hash(c.name + str(c.laps)) % 10) < 3 else "4"

func _enter(c: Car) -> void:
	c.pit = 1; c.pit_t = 0.0; c.pit_pen = 0.0; c.pit_drift = 0.0; c.pit_hot = 0.0; c.pit_lined = false
	# (a rival's stop isn't perfect either: it lands within a metre or so of its marks)
	c.pit_aim = 0.0 if c.is_player else randf_range(-1.0, 1.0) * 0.7
	_crew_on(c)
	if c.is_player:
		Sound.click()

## pit road, driven for the car (called every physics step, after the drivers have had their say)
func control(c: Car, h: float) -> void:
	var r := rel(c)
	if r > lapm - 40.0: r -= lapm   # (just behind the entry line still)
	var lat := path_lat(r); var vt := 99.0
	var bx := c.pit_box
	# (you drive it in: brake for the turn in, stop on your marks - unless a test bot is driving your car)
	var mine := c.is_player and not auto_player and (not AIDriver.by_car.has(c) or skill_test)
	match c.pit:
		1:
			if r < RIN:
				# the way in. Rivals ride the braking curve; you brake yourself. Too fast for the line here and the car
				# slides wide of it - a little and you scrub it back, a lot and you're past pit road, way too much and
				# it spins
				vt = v_env(r)
				var ratio := c.speed / maxf(1.0, v_line(r))
				if mine:
					c.pit_hot = maxf(c.pit_hot, ratio)
					if ratio > 1.05: c.pit_drift += (ratio - 1.05) * 24.0 * h
					elif ratio < 0.98: c.pit_drift = maxf(0.0, c.pit_drift - 1.2 * h)
					lat -= c.pit_drift
					if ratio > 1.45 and r > DIVE: _abort(c, true); return
					if c.pit_drift > 3.0: _abort(c, false); return
			else:
				if not c.pit_lined:
					c.pit_lined = true
					if mine:
						var kmh := c.speed * 3.6
						if c.speed > LIMIT + 1.4:
							c.pit_pen += 5.0; c.pit_note = "SPEEDING  %d km/h  +5 s" % int(kmh); c.pit_note_c = 2
						elif c.pit_hot > 1.12: c.pit_note = "SCRAPPY ENTRY - ran wide"; c.pit_note_c = 1
						elif c.speed < LIMIT - 4.0: c.pit_note = "TOO CAUTIOUS - slow onto pit road"; c.pit_note_c = 1
						else: c.pit_note = "CLEAN ENTRY"; c.pit_note_c = 0
						c.pit_note_t = R.time
				vt = LIMIT
			# (swing in only once past the box before: a car parked there is never in the way)
			if r > bx - 10.0: lat = lerpf(FAST, BOX, smoothstep(bx - 10.0, bx - 1.5, r))
			# boxed in somehow (a car stopped right in the way)? stop where it is and get serviced there
			c.pit_t = c.pit_t + h if c.speed < 0.6 and r > bx - 14.0 else 0.0
			var aim := bx + c.pit_aim
			if not mine and r > bx - 40.0: vt = minf(vt, sqrt(2.0 * 3.2 * maxf(0.0, aim - r - 0.4)) + 0.25)
			# into the box square: the last few metres are placed, not left to the steering
			if r > bx - 10.0 and c.idx >= 0:
				var lnow := T.lateral_at(c.idx, c.x, c.y); var lwant := isg * lat
				var dl := clampf(lwant - lnow, -3.0 * h, 3.0 * h)
				c.x += T.nx[c.idx] * dl; c.y += T.ny[c.idx] * dl
			var stop := false
			if mine:
				# your marks: stopped close to them (a little short or long costs the crew time), or sailed past
				if r > bx + 4.5: stop = true
				elif c.speed < 0.5 and r > bx - 9.0: stop = true
			else:
				stop = (r >= aim - 0.9 and c.speed < 2.5) or r > bx + 4.0
			if stop or c.pit_t > 2.5:
				var err := r - bx
				c.pit_stop_err = err
				var miss := absf(err)
				var pen := 0.0
				if err > 4.5: pen = 4.0   # (over the marks: the crew drag it back)
				elif miss > 0.6: pen = (miss - 0.6) * 0.9
				c.pit_pen += pen
				if mine:
					if err > 4.5: c.pit_note = "OVERSHOT THE BOX  +4.0 s"; c.pit_note_c = 2
					elif miss <= 0.6:
						c.pit_note = "PERFECT STOP"; c.pit_note_c = 0
						if c.is_player: R.perfect_stops += 1
					else: c.pit_note = "%.1f m %s  +%.1f s" % [miss, "LONG" if err > 0.0 else "SHORT", pen]; c.pit_note_c = 1 if pen < 1.5 else 2
					c.pit_note_t = R.time
				c.vx = 0.0; c.vy = 0.0; c.w = 0.0
				c.pit = 2; c.pit_t = 0.0; _start_service(c)
				return
		2:
			c.vx = 0.0; c.vy = 0.0; c.w = 0.0; c.throttle = 0.0; c.brake = 1.0; c.steer_in = 0.0
			# settled square in the box (as the jacks go up), not left wherever the stop happened to end
			if c.idx >= 0 and c.pit_t < 1.2:
				var q := T.P(c.idx, isg * BOX); var k := minf(1.0, h * 5.0)
				c.x = lerpf(c.x, q.x, k); c.y = lerpf(c.y, q.y, k)
				c.hd = lerp_angle(c.hd, atan2(T.ty[c.idx], T.tx[c.idx]), k)
			return
		3:
			if r < bx + 16.0: lat = lerpf(BOX, FAST, smoothstep(bx, bx + 16.0, r))
			vt = LIMIT if r < lane_len + 8.0 else 99.0
			if r >= total:
				c.pit = 0; c.pit_req = false
				if c.is_player: R.p_lane = -1; R.hud.toast("Back out - go!", 0)
				else: _ai_rejoin(c)
				return
	# where pit road bends (on a short oval it runs round the turns, tight on the inside): no faster than the tyres
	# can hold on the flat, braking in time for what's coming
	if c.pit != 2:
		for k in 9:
			var dd := k * 6.0
			var ii := (c.idx + int(dd / T.ds)) % T.N
			var kk := absf(T.curv[ii])
			if kk < 0.0005: continue
			var rr := maxf(8.0, 1.0 / kk - path_lat(r + dd))
			var vl := sqrt(0.7 * Car.G * rr)
			vt = minf(vt, sqrt(vl * vl + 2.0 * 6.0 * dd))
	# the way in is single file: hang back a few lengths behind the car ahead (everyone brakes on the same curve, so
	# a gap kept is a gap that stays), and one that's ended up alongside lets the other go and keeps its own line
	if c.pit == 1 and r < RIN + 10.0:
		var mylat := isg * T.lateral_at(c.idx, c.x, c.y)
		for o: Car in R.cars:
			if o == c or o.pit != 1: continue
			var ro := rel(o)
			if ro > lapm - 40.0: ro -= lapm
			var d := ro - r
			if d < -8.0 or d > 40.0: continue
			var olat := isg * T.lateral_at(o.idx, o.x, o.y)
			var beside := absf(d) < 6.0 and absf(olat - mylat) > 1.3
			# (the one behind gives way; dead level, the player keeps it, else a fixed pecking order - never both)
			var i_yield := d > 0.5 or (absf(d) <= 0.5 and (o.is_player or (not c.is_player and c.name > o.name)))
			if mine or not i_yield: continue
			if beside:
				vt = minf(vt, maxf(0.0, o.speed - 3.0))
				lat = mylat
			elif d > 0.0:
				vt = minf(vt, maxf(0.0, o.speed + (d - 13.0) * 0.8 - maxf(0.0, c.speed - o.speed) * 0.4))
	# give way to whoever's in front on pit road
	for o: Car in R.cars:
		if o == c or o.pit == 0: continue
		if o.pit == 2 and absf(T.lateral_at(o.idx, o.x, o.y) - isg * lat) > 2.6: continue   # (parked in its box, off the lane)
		var d := rel(o) - r
		if d > lapm * 0.5: d -= lapm
		# single file on the way in (two cars arriving side by side: the one a nose behind lets the other go)
		var file := r < RIN + 10.0 and o.pit == 1 and rel(o) < RIN + 30.0
		if d > 0.0 and d < 16.0 and (file or absf(T.lateral_at(o.idx, o.x, o.y) - isg * lat) < 2.4):
			vt = minf(vt, o.speed + maxf(0.0, d - 7.0) * 0.8)
	# back onto the track: give way to anyone coming along it (a gap, not a nudge into their side)
	if c.pit == 3 and r > lane_len + ROUT * 0.35:
		var myl := T.lateral_at(c.idx, c.x, c.y)
		for o: Car in R.cars:
			if o == c or o.pit != 0 or o.towed or o.idx < 0: continue
			var d2 := wrapf(arc(o) - arc(c), -lapm * 0.5, lapm * 0.5)
			if absf(o.lat_now - myl) > 3.4: continue
			if d2 > 0.0 and d2 < 12.0: vt = minf(vt, o.speed + (d2 - 7.0) * 0.6)
			elif d2 <= 0.0 and d2 > -60.0 and (-d2 < 7.0 or -d2 / maxf(0.5, o.speed - c.speed) < 1.3): vt = minf(vt, 3.0)
	c.steer_in = AIDriver.lane_steer(c, T, isg * lat)
	# (pit road is driven for the car: a light hand keeps it on its line round the tight inside of the turns)
	if c.idx >= 0 and r > 0.0 and c.spin_t <= 0.0:
		var lnow2 := T.lateral_at(c.idx, c.x, c.y)
		var lr := 3.0 if r < RIN else 1.5   # (off the racing surface promptly: never braking down the inside lane)
		if not mine and c.pit != 2: lr = 7.0
		var dl2 := clampf(isg * lat - lnow2, -lr * h, lr * h)
		c.x += T.nx[c.idx] * dl2; c.y += T.ny[c.idx] * dl2
		# rivals ride pit road on rails: pointed along their line, no slides (a slide into the next car was a crash)
		if not mine and c.pit != 2:
			var slope := (path_lat(r + 2.0) - path_lat(r - 2.0)) / 4.0 * isg
			var ph := atan2(T.ty[c.idx], T.tx[c.idx]) + atan(slope + (isg * lat - lnow2) * 0.08)
			var k6 := minf(1.0, h * 8.0)
			c.hd = lerp_angle(c.hd, ph, k6); c.w *= 1.0 - k6
			var sp := Vector2(c.vx, c.vy).length()
			var vdir := Vector2(cos(c.hd), sin(c.hd))
			var v2 := Vector2(c.vx, c.vy).lerp(vdir * sp, k6)
			c.vx = v2.x; c.vy = v2.y
	if Q.flag("pitdbg") and c.pit == 1 and r < RIN and int(R.time * 120.0) % 30 == 0:
		var gd := 99.0; var gv := 0.0
		for o in R.cars:
			if o == c or o.pit != 1: continue
			var dd := wrapf(rel(o) - r, -lapm * 0.5, lapm * 0.5)
			if dd > -1.0 and dd < gd: gd = dd; gv = o.speed
		print("  PD %s r=%.0f v=%.1f vt=%.1f env=%.1f line=%.1f thr=%.2f br=%.2f ahead %.1f m @%.1f lat %.1f" % [c.name.substr(0, 5), r, c.speed, vt, v_env(r), v_line(r), c.throttle, c.brake, gd, gv, isg * T.lateral_at(c.idx, c.x, c.y) - T.hw])
	if mine and c.pit == 1 and (r < RIN or r > bx - 45.0):
		# your feet: on the way in it's your braking; down to the box the limiter holds 80 if you stay on the gas,
		# the brake is yours to stop on the marks
		if R.p_brk: c.throttle = 0.0; c.brake = 1.0
		elif R.p_gas:
			var cap := LIMIT if r >= RIN else 99.0
			if c.speed < cap - 0.6: c.throttle = 1.0; c.brake = 0.0
			elif c.speed > cap + 0.8: c.throttle = 0.0; c.brake = 0.5
			else: c.throttle = 0.3; c.brake = 0.0
		else: c.throttle = 0.0; c.brake = 0.0
		if r >= RIN and c.speed > LIMIT + 0.5: c.throttle = 0.0; c.brake = maxf(c.brake, 0.6)   # (the limiter)
		return
	if c.speed < vt - 0.6: c.throttle = clampf((vt - c.speed) / 4.0, 0.25, 1.0); c.brake = 0.0
	elif c.speed > vt + 0.8: c.throttle = 0.0; c.brake = clampf((c.speed - vt) / 4.0, 0.15, 1.0)
	else: c.throttle = 0.3; c.brake = 0.0

## blew the way in: back out on the apron (pit still called, try again next time by), or round in a spin
func _abort(c: Car, spun: bool) -> void:
	c.pit = 0; c.pit_t = 0.0; c.pit_drift = 0.0
	_crew_off(c)
	if spun:
		c.lost = true; c.spin_t = 1.0; c.w += -isg * 3.2
		c.pit_note = "SPUN IT ON THE WAY IN"
	else: c.pit_note = "TOO FAST - MISSED PIT ROAD"
	c.pit_note_c = 2; c.pit_note_t = R.time
	if c.is_player:
		R.p_lane = -1
		R.hud.toast(c.pit_note + " - box next lap", 3)
		Haptics.pulse(3, 30)

func _ai_rejoin(c: Car) -> void:
	for ai in R.ais:
		if ai.car == c: ai.lane_k = -1

## the caution skip: a stop that would have been made over the skipped laps is done at once
func complete_now(c: Car) -> void:
	var left := maxf(0.0, laps_left(c) - 0.3)
	c.fuel = clampf((left + 0.6) * BURN_LAP, c.fuel, 1.0)
	if c.pit_rad:
		c.dmg.cool = 1.0; c.dmg.engine = maxf(float(c.dmg.engine), 0.62); c.eng_t = minf(c.eng_t, 96.0); c.pit_rad = false; c.recompute()
	if c.pit_svc != "f":
		c.wear = 0.0 if c.pit_svc == "4" else c.wear * 0.45
		if c.pit_svc == "4": c.tyre_t = 55.0   # (new tyres go on cold)
		for w in c.dmg.wheels:
			if w.punct and not w.off: w.punct = false; w.hp = maxf(w.hp, 0.8)
		c.recompute()
	_crew_off(c)
	c.pit = 0; c.pit_req = false; c.pit_t = 0.0
	if c.is_player: R.p_lane = -1
	else: _ai_rejoin(c)

func _start_service(c: Car) -> void:
	var left := maxf(0.0, laps_left(c) - 0.3)
	c.pit_fuel_to = clampf((left + 0.6) * BURN_LAP, c.fuel, 1.0)
	var tt := 0.0
	if c.pit_svc == "4": tt = T4
	elif c.pit_svc == "2": tt = T2
	# a holed radiator: the crew tape it up and top up the water (a few seconds more)
	var rad := 0.0
	if float(c.dmg.get("cool", 1.0)) < 0.9 or c.eng_t > 110.0: rad = 3.5
	c.pit_need = JACK + maxf((c.pit_fuel_to - c.fuel) * FUEL_S, tt) + c.pit_pen + rad
	c.pit_rad = rad > 0.0
	if not crew.has(c) or (crew[c] as Node3D).has_meta("off_t") or (crew[c] as Node3D).get_meta("svc") != c.pit_svc: _crew_on(c)
	var n: Node3D = crew[c]
	n.set_meta("bi", c.idx); n.set_meta("ctr", T.P(c.idx, isg * BOX))
	if c.is_player: Sound.click()

func _service(c: Car, dt: float) -> void:
	c.pit_t += dt
	var fuel_rate := 1.0 / FUEL_S
	if c.pit_t > JACK * 0.5: c.fuel = minf(c.pit_fuel_to, c.fuel + fuel_rate * dt)
	var tt := T4 if c.pit_svc == "4" else (T2 if c.pit_svc == "2" else 0.0)
	if tt > 0.0 and c.pit_t >= JACK * 0.5 + tt and c.wear > 0.0:
		c.wear = 0.0 if c.pit_svc == "4" else c.wear * 0.45
	if crew.has(c): _crew_anim(c)
	# leave when done, once the fast lane behind is clear
	if c.pit_t >= c.pit_need:
		# out into the fast lane once it's clear behind (cars still coming down it), but never wait for ever
		var r := rel(c)
		if c.pit_t < c.pit_need + 3.0:
			for o: Car in R.cars:
				if o == c or not (o.pit == 1 or o.pit == 3) or o.speed < 2.0: continue
				var d := r - rel(o)
				if d > 0.0 and d < 14.0 and absf(absf(T.lateral_at(o.idx, o.x, o.y)) - FAST) < 2.2: return
		c.fuel = c.pit_fuel_to
		if c.pit_rad:
			c.dmg.cool = 1.0; c.dmg.engine = maxf(float(c.dmg.engine), 0.62); c.eng_t = minf(c.eng_t, 96.0); c.pit_rad = false; c.recompute()
		if c.pit_svc == "4": c.tyre_t = 55.0   # (new tyres go on cold)
		c.pit = 3; _crew_off(c)
		if c.is_player: R.hud.toast("GO GO GO", 0); Haptics.pulse(2, 20)

## 0..1 how far through the stop (for the HUD), fuel and tyres separately
func progress(c: Car) -> Array:
	var tt := T4 if c.pit_svc == "4" else (T2 if c.pit_svc == "2" else 0.0)
	var ft := maxf(0.01, (c.pit_fuel_to - c.fuel) * FUEL_S + maxf(0.0, c.pit_t - JACK * 0.5))
	return [clampf(c.pit_t / maxf(c.pit_need, 0.01), 0.0, 1.0), clampf((c.pit_t - JACK * 0.5) / maxf(ft, 0.01), 0.0, 1.0) if c.pit_t > 0.0 else 0.0,
		(clampf((c.pit_t - JACK * 0.5) / tt, 0.0, 1.0) if tt > 0.0 else -1.0), maxf(0.0, c.pit_need - c.pit_t)]

# ---------------- crew ----------------
# Six in each crew, in the team's colours: two tyre changers with air guns, two carriers with the new tyres, the
# jack man and the fueller - plus the crew chief's STOP board over the box. They wait on the infield side, run
# out as the car stops, do the outside tyres, run round the car to the inside ones, and get clear for the go.
static var _fig_cache := {}
static func _figure(suit: Color, pose: String) -> ArrayMesh:
	var key := suit.to_html() + pose
	if _fig_cache.has(key): return _fig_cache[key]
	var b := Geo.Builder.new()
	var helm := Color(0.95, 0.95, 0.95); var dark := Color(0.13, 0.13, 0.15); var glove := Color(0.1, 0.1, 0.1)
	var boot := Color(0.12, 0.12, 0.12); var sh := suit.darkened(0.25)
	var crouch := pose == "gun" or pose == "jack"
	if crouch:
		for z in [-0.13, 0.13]:
			b.add(Geo.cyl_between(Vector3(-0.08, 0.55, z), Vector3(0.28, 0.5, z * 1.15), 0.085), sh)
			b.add(Geo.cyl_between(Vector3(0.28, 0.5, z * 1.15), Vector3(0.2, 0.05, z * 1.15), 0.075), sh)
			b.box(0.26, 0.1, 0.12, 0.26, 0.05, z * 1.15, boot)
		b.add(Geo.rbox(0.34, 0.56, 0.44, 0.08), suit, "t", Geo.M(0.06, 0.82, 0, 0, 0, -0.75))
		b.add(Geo.sphere(0.155, 8, 6), helm, "t", Geo.M(0.36, 1.08, 0))
		b.box(0.05, 0.1, 0.22, 0.49, 1.07, 0, dark)
		for z in [-0.2, 0.2]:
			b.add(Geo.cyl_between(Vector3(0.18, 1.0, z), Vector3(0.58, 0.68, z * 0.5), 0.06), suit)
			b.add(Geo.sphere(0.06, 5, 4), glove, "t", Geo.M(0.6, 0.67, z * 0.5))
		if pose == "gun":
			b.add(Geo.cyl_between(Vector3(0.55, 0.68, 0), Vector3(0.86, 0.62, 0), 0.055), dark)
			b.add(Geo.cyl_between(Vector3(0.5, 0.7, 0), Vector3(0.2, 0.3, -0.35), 0.02), Color(0.9, 0.7, 0.1))   # the air hose
		else:
			b.add(Geo.cyl_between(Vector3(0.6, 0.66, 0), Vector3(1.3, 0.12, 0), 0.045), Color(0.8, 0.15, 0.15))
			b.box(0.36, 0.12, 0.3, 1.3, 0.08, 0, dark)
	else:
		for z in [-0.11, 0.11]:
			b.add(Geo.rbox(0.19, 0.82, 0.19, 0.06), sh, "t", Geo.M(0, 0.41, z))
			b.box(0.28, 0.1, 0.14, 0.04, 0.05, z, boot)
		b.add(Geo.rbox(0.3, 0.64, 0.46, 0.09), suit, "t", Geo.M(0, 1.14, 0))
		b.box(0.31, 0.06, 0.47, 0, 0.95, 0, sh)   # belt
		b.add(Geo.sphere(0.155, 8, 6), helm, "t", Geo.M(0.02, 1.62, 0))
		b.box(0.05, 0.1, 0.22, 0.15, 1.61, 0, dark)
		var hands := [Vector3(0.32, 1.0, -0.18), Vector3(0.32, 1.0, 0.18)]
		if pose == "fuel": hands = [Vector3(0.36, 1.3, -0.12), Vector3(0.42, 0.95, 0.1)]
		elif pose == "board": hands = [Vector3(0.22, 1.5, 0.2), Vector3(0.05, 0.85, -0.25)]
		elif pose == "tyre": hands = [Vector3(0.4, 0.95, -0.2), Vector3(0.4, 0.95, 0.2)]
		for k in 2:
			var z := -0.26 if k == 0 else 0.26
			b.add(Geo.cyl_between(Vector3(0, 1.36, z), hands[k], 0.06), suit)
			b.add(Geo.sphere(0.06, 5, 4), glove, "t", Geo.M(hands[k].x, hands[k].y, hands[k].z))
		if pose == "fuel":
			# the dump can, tipped into the filler
			b.add(Geo.rbox(0.5, 0.34, 0.26, 0.05), Color(0.75, 0.12, 0.1), "t", Geo.M(0.5, 1.15, 0, 0, 0, -0.55))
			b.add(Geo.cyl_between(Vector3(0.7, 1.0, 0), Vector3(0.95, 0.72, 0), 0.05), dark)
		elif pose == "board":
			b.add(Geo.cyl_between(Vector3(0.22, 1.5, 0.2), Vector3(0.6, 2.5, 0.2), 0.025), Color(0.8, 0.8, 0.8))
			b.add(Geo.cylinder(0.34, 0.34, 0.04, 14), Color(0.9, 0.15, 0.12), "t", Geo.M(0.62, 2.55, 0.2))
		elif pose == "tyre":
			b.add(Geo.torus(0.3, 0.11, 14, 6), dark, "t", Geo.M(0.48, 0.95, 0, 0, 0, PI / 2))
			b.add(Geo.cylinder(0.2, 0.2, 0.14, 10), Color(0.7, 0.7, 0.72), "t", Geo.M(0.48, 0.95, 0, 0, 0, PI / 2))
	var m := b.build()
	_fig_cache[key] = m
	return m

static var _tyre_mesh: ArrayMesh
static func _tyre_stack() -> ArrayMesh:
	if _tyre_mesh != null: return _tyre_mesh
	var b := Geo.Builder.new()
	for k in 2:
		b.add(Geo.torus(0.3, 0.12, 14, 6), Color(0.12, 0.12, 0.13), "t", Geo.M(0, 0.12 + k * 0.25, 0))
		b.add(Geo.cylinder(0.2, 0.2, 0.2, 10), Color(0.62, 0.62, 0.64), "t", Geo.M(0, 0.12 + k * 0.25, 0))
	_tyre_mesh = b.build()
	return _tyre_mesh

func _crew_on(c: Car) -> void:
	if crew.has(c): (crew[c] as Node3D).queue_free()
	var n := Node3D.new(); R.add_child(n)
	var bi := int(wrapf(S0 + c.pit_box, 0.0, lapm) / T.ds) % T.N
	n.set_meta("bi", bi); n.set_meta("ctr", T.P(bi, isg * BOX))   # (the box; moved to the car once it's stopped)
	n.set_meta("svc", c.pit_svc)
	var suit := Color.html(c.color)
	var mat := R.vc_mat(null, 0.8)
	var roles := ["gunF", "gunR", "carF", "carR", "jack", "fuel", "chief"]
	for k in roles.size():
		var role: String = roles[k]
		var pose := "stand"
		match role:
			"gunF", "gunR": pose = "gun"
			"carF", "carR": pose = "tyre"
			"jack": pose = "jack"
			"fuel": pose = "fuel"
			"chief": pose = "board"
		var mi := MeshInstance3D.new(); mi.mesh = _figure(suit if role != "chief" else Color(0.92, 0.92, 0.9), pose); mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.set_meta("role", role)
		n.add_child(mi)
	# the new tyres waiting by the box (and the old ones afterwards)
	if c.pit_svc != "f":
		for k in (2 if c.pit_svc == "4" else 1):
			var t := MeshInstance3D.new(); t.mesh = _tyre_stack(); t.material_override = mat
			t.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			t.set_meta("role", "stack%d" % k); n.add_child(t)
	crew[c] = n
	_crew_anim(c)

## where everyone is, from the car's own frame: f along the car, l toward the infield (the crew's side)
func _crew_anim(c: Car) -> void:
	var n: Node3D = crew[c]
	var bi: int = n.get_meta("bi")
	var fx := Vector2(T.tx[bi], T.ty[bi]); var nx := Vector2(T.nx[bi], T.ny[bi]) * isg
	var t := c.pit_t if c.pit == 2 else (0.0 if c.pit == 1 else c.pit_need + 1.0 + float(n.get_meta("off_t", 0.0)))
	var wx := c.L2 * 0.6; var side := c.W2 + 0.55
	var wait_l := side + 1.9                                # lined up on the infield side, ready
	var run := JACK * 0.5                                   # over the wall and to the car
	var tt := T4 if c.pit_svc == "4" else (T2 if c.pit_svc == "2" else 0.0)
	var t_end := run + tt                                   # tyres done
	var swap := run + tt * 0.5                              # (four tyres: round to the inside half way)
	var ctr: Vector2 = n.get_meta("ctr")
	for mi: MeshInstance3D in n.get_children():
		var role: String = mi.get_meta("role")
		var f := 0.0; var l := wait_l; var bob := 0.0
		var fwd := role.ends_with("F")
		var wf := wx if fwd else -wx
		var a := clampf(t / run, 0.0, 1.0)                  # run-out progress
		match role:
			"gunF", "gunR", "carF", "carR":
				if tt <= 0.0:
					f = wf * 0.6; l = wait_l
				else:
					var lout := -side if role.begins_with("gun") else -side - 0.8
					var lin := side if role.begins_with("gun") else side + 0.8
					var four := c.pit_svc == "4"
					if t < run:
						# round the end of the car to the outside wheels
						f = lerpf(wf * 0.6, wf + signf(wf) * (c.L2 * 0.45 + 0.7), smoothstep(0.0, 0.5, a))
						l = lerpf(wait_l, lout, smoothstep(0.35, 1.0, a))
						if a >= 1.0: f = wf
					elif four and t >= swap and t < swap + 0.7:
						var q := (t - swap) / 0.7
						var ext := wf + signf(wf) * (c.L2 * 0.45 + 0.7)
						f = lerpf(wf, ext, sin(q * PI)); l = lerpf(lout, lin, smoothstep(0.1, 0.9, q))
					elif t < t_end:
						f = wf; l = lout if not (four and t >= swap) else lin
						if role.begins_with("gun"): bob = 0.04 * sin(t * 40.0)
					else:
						var q2 := clampf((t - t_end) / 0.8, 0.0, 1.0)
						var lfrom := lin if four else lout
						f = lerpf(wf, wf * 0.6, q2); l = lerpf(lfrom, wait_l, q2)
						if not four: f = lerpf(wf, wf + signf(wf) * (c.L2 * 0.45 + 0.7), sin(q2 * PI) * 0.8)
					# turn to face the wheel they're working on
					var to_car := (ctr + fx * wf + nx * (signf(l) * c.W2)) - (ctr + fx * f + nx * l)
					if to_car.length() > 0.05 and t < t_end and t > run * 0.9: mi.rotation.y = -atan2(to_car.y, to_car.x)
					else: mi.rotation.y = -atan2(fx.y, fx.x) if l > 0.0 else -atan2(-nx.y, -nx.x)
					var w := ctr + fx * f + nx * l
					mi.position = Vector3(w.x, bob, w.y)
					continue
			"jack":
				var lj := -side - 0.2
				if c.pit_svc == "4" and t >= swap: lj = side + 0.2
				if t < run: f = lerpf(c.L2 + 0.6, 0.15, a); l = lerpf(wait_l, lj, a)
				elif c.pit_svc == "4" and t >= swap and t < swap + 0.7:
					var q := (t - swap) / 0.7
					f = lerpf(0.15, c.L2 + 0.8, sin(q * PI)); l = lerpf(-side - 0.2, side + 0.2, q)
				elif t < c.pit_need: f = 0.15; l = lj
				else: f = c.L2 + 0.6; l = wait_l
				var w := ctr + fx * f + nx * l
				mi.position = Vector3(w.x, 0.0, w.y)
				var to := -nx * signf(l)
				mi.rotation.y = -atan2(to.y, to.x)
				continue
			"fuel":
				var filling := t > run and c.fuel < c.pit_fuel_to - 0.001
				f = -c.L2 * 0.55; l = side + 0.15 if filling or t < c.pit_need else wait_l
				if t < run: l = lerpf(wait_l, side + 0.15, a)
				var w := ctr + fx * f + nx * l
				mi.position = Vector3(w.x, 0.0, w.y)
				mi.rotation.y = -atan2(-nx.y, -nx.x)
				continue
			"chief":
				# the STOP board held out over the box until the car can go
				f = c.L2 + 1.0; l = wait_l - 0.6
				var w := ctr + fx * f + nx * l
				mi.position = Vector3(w.x, 0.0 if t < c.pit_need else -0.9, w.y)
				mi.rotation.y = -atan2(-nx.y, -nx.x)
				continue
			_:
				# tyre stacks against the infield side of the box
				var sk := 0 if role == "stack0" else 1
				var w := ctr + fx * ((wx + 0.8) if sk == 0 else (-wx - 0.8)) + nx * (wait_l + 0.5)
				mi.position = Vector3(w.x, 0.0, w.y)
				continue

## the car's away: the crew stands back for a moment, then heads off (the node goes)
func _crew_off(c: Car) -> void:
	if crew.has(c): (crew[c] as Node3D).set_meta("off_t", 0.001)

func _crews(dt: float) -> void:
	for c: Car in crew.keys():
		var n: Node3D = crew[c]
		if not n.has_meta("off_t"):
			if c.pit == 1: _crew_anim(c)   # (waiting for their car)
			elif c.pit != 2: n.set_meta("off_t", 0.001)   # (wrecked on the way in...)
			continue
		var ot: float = n.get_meta("off_t") + dt
		n.set_meta("off_t", ot)
		if ot > 2.5 or c.pit != 3: n.queue_free(); crew.erase(c)
		else: _crew_anim(c)

# ---------------- pit road, drawn ----------------
func build(road_mat: Material, dim: float) -> void:
	var tar := Color(0.22, 0.22, 0.225) * dim; tar.a = 1.0
	var white := Color(0.93, 0.93, 0.9) * dim; white.a = 1.0
	var yel := Color(0.96, 0.8, 0.3) * dim; yel.a = 1.0
	var at_r := func(i: int) -> float: return wrapf(i * T.ds - S0, 0.0, lapm)
	# the tarmac: the whole width of both lanes along pit lane, the width of the path on the ramps
	R.strip(func(i):
		var r: float = at_r.call(i)
		if r > total + 6.0: return null
		var lo := T.hw + 7.5; var hi := T.hw + 15.0
		var pl := path_lat(r)
		# (the ramps run unbroken from the track's edge, across the apron, into pit lane)
		if r < RIN:
			lo = maxf(T.hw - 0.05, pl - 3.4); hi = maxf(lo + 0.5, pl + 3.4 + 2.0 * smoothstep(RIN * 0.5, RIN, r))
		elif r >= lane_len:
			lo = maxf(T.hw - 0.05, pl - 3.4); hi = maxf(lo + 0.5, pl + 3.4)
		if hi <= T.hw + 0.3: return null
		return [T.P(i, isg * lo), T.P(i, isg * hi), tar, 0.024], road_mat)
	# white edge lines down both sides of the ramps
	for e2: float in [-3.4, 3.4]:
		R.strip(func(i):
			var r: float = at_r.call(i)
			if not ((r > 2.0 and r < RIN) or (r > lane_len and r < total - 2.0)): return null
			var pl2 := path_lat(r)
			var w2 := pl2 + e2 + (2.0 * smoothstep(RIN * 0.5, RIN, r) if (e2 > 0.0 and r < RIN) else 0.0)
			if w2 < T.hw + 0.1: return null
			return [T.P(i, isg * (w2 - 0.12)), T.P(i, isg * (w2 + 0.12)), white, 0.027], road_mat)
	# lane line between the fast lane and the boxes, and the speed-limit lines across the lane at each end
	R.strip(func(i):
		var r: float = at_r.call(i)
		if r < RIN + 4.0 or r > lane_len - 4.0: return null
		return [T.P(i, isg * (T.hw + 11.3)), T.P(i, isg * (T.hw + 11.5)), white, 0.026], road_mat)
	var B := Geo.Builder.new()
	for rr: float in [RIN, lane_len + 10.0]:
		var i := int(wrapf(S0 + rr, 0.0, lapm) / T.ds) % T.N
		var pa := T.P(i, isg * (T.hw + 5.5)); var pb := T.P(i, isg * (T.hw + 15.0)); var mid := (pa + pb) * 0.5
		var yaw := atan2(pb.y - pa.y, pb.x - pa.x)
		B.box(pa.distance_to(pb), 0.01, 0.5, mid.x, 0.03, mid.y, yel, "t", 0, -yaw, 0)
	# box outlines: a line between each box
	for k in R.cars.size() + 1:
		var rb: float = RIN + BOX0 + BOXG * (k - 0.5)
		var i := int(wrapf(S0 + rb, 0.0, lapm) / T.ds) % T.N
		var pa := T.P(i, isg * (T.hw + 11.5)); var pb := T.P(i, isg * (T.hw + 15.0)); var mid := (pa + pb) * 0.5
		var yaw := atan2(pb.y - pa.y, pb.x - pa.x)
		B.box(pa.distance_to(pb), 0.01, 0.16, mid.x, 0.03, mid.y, white, "t", 0, -yaw, 0)
	# the pit wall: low concrete between the apron and pit road, a coloured cap
	var wcol := Color(0.86, 0.86, 0.84) * dim; wcol.a = 1.0
	var cap := Color(0.85, 0.2, 0.25) * dim; cap.a = 1.0
	var rr2 := RIN + 6.0
	while rr2 < lane_len - 6.0:
		var i0 := int(wrapf(S0 + rr2, 0.0, lapm) / T.ds) % T.N; var i1 := (i0 + maxi(1, int(6.0 / T.ds))) % T.N
		var p0 := T.P(i0, isg * WALL); var p1 := T.P(i1, isg * WALL); var mid := (p0 + p1) * 0.5
		var yaw := atan2(p1.y - p0.y, p1.x - p0.x)
		B.box(p0.distance_to(p1) + 0.05, 0.95, 0.4, mid.x, 0.475, mid.y, wcol, "t", 0, -yaw, 0)
		B.box(p0.distance_to(p1) + 0.05, 0.12, 0.44, mid.x, 1.0, mid.y, cap, "t", 0, -yaw, 0)
		rr2 += 6.0
	# your box: its stop line picked out in yellow, with a bar each side of it
	if R.player != null:
		var rb2: float = R.player.pit_box
		var i2 := int(wrapf(S0 + rb2, 0.0, lapm) / T.ds) % T.N
		var pa2 := T.P(i2, isg * (T.hw + 11.6)); var pb2 := T.P(i2, isg * (T.hw + 14.9)); var mid2 := (pa2 + pb2) * 0.5
		var yaw2 := atan2(pb2.y - pa2.y, pb2.x - pa2.x)
		B.box(pa2.distance_to(pb2), 0.012, 0.35, mid2.x, 0.034, mid2.y, yel, "t", 0, -yaw2, 0)
	# brake boards down the apron: 3 - 2 - 1, on the brakes by the 1 (from flat out), a line across at each
	for e3 in [[brake_pt - 50.0, 0.55], [brake_pt - 25.0, 0.55], [brake_pt, 1.0]]:
		var rr3: float = e3[0]
		if rr3 < DIVE * 0.6: continue
		var i3 := int(wrapf(S0 + rr3, 0.0, lapm) / T.ds) % T.N
		var pa3 := T.P(i3, isg * (APRON - 2.6)); var pb3 := T.P(i3, isg * (APRON + 2.6)); var mid3 := (pa3 + pb3) * 0.5
		var yaw3 := atan2(pb3.y - pa3.y, pb3.x - pa3.x)
		B.box(pa3.distance_to(pb3), 0.012, float(e3[1]), mid3.x, 0.034, mid3.y, white if rr3 < brake_pt else yel, "t", 0, -yaw3, 0)
	var mi := MeshInstance3D.new(); mi.mesh = B.build(); mi.material_override = R.vc_mat(null, 0.85); R.add_child(mi)
	_build_guide()
	# PIT IN / PIT OUT painted on the road
	# (heavy letters, laid so they read the right way up on screen: the camera never turns)
	var fv := FontVariation.new(); fv.base_font = load("res://fonts/Saira.ttf"); fv.variation_embolden = 1.1
	var marks := [[RIN + 14.0, "PIT IN", FAST], [lane_len - 2.0, "PIT OUT", FAST]]
	for k3 in 3:
		var rr4: float = brake_pt - 50.0 + 25.0 * k3
		if rr4 >= DIVE * 0.6: marks.append([rr4 + 7.0, str(3 - k3), APRON])
	for e in marks:
		var i := int(wrapf(S0 + float(e[0]), 0.0, lapm) / T.ds) % T.N
		var p := T.P(i, isg * float(e[2]))
		var lb := Label3D.new(); lb.text = e[1]; lb.font = fv; lb.font_size = 128; lb.pixel_size = 0.02; lb.modulate = Color(0.97, 0.97, 0.95, 0.9) * dim
		lb.outline_size = 0; lb.position = Vector3(p.x, 0.045, p.y)
		var tg := Vector2(T.tx[i], T.ty[i])
		if absf(tg.x) < 0.55: tg = Vector2(1, 0)   # (a lane running up the screen: the words go across it)
		elif tg.x < 0.0: tg = -tg
		lb.rotation = Vector3(-PI / 2, -atan2(tg.y, tg.x), 0)
		lb.shaded = false; lb.double_sided = true; lb.alpha_cut = Label3D.ALPHA_CUT_DISABLED
		R.add_child(lb)

# ---------------- the pit wall is solid ----------------
## a car on either side of the pit wall stays on its side: the corners are pushed back out with the same bounce,
## scrape and damage as any wall (and its two ends are solid too)
func wall_collide(c: Car, h: float) -> void:
	if c.idx < 0 or c.towed: return
	var w0 := RIN + 6.0; var w1 := lane_len - 6.0
	var r := rel(c)
	if r < w0 - 4.0 or r > w1 + 4.0: return
	var lc := isg * T.lateral_at(c.idx, c.x, c.y)   # (measured toward the infield)
	if absf(lc - WALL) > c.L2 + 1.0: return
	var side := 1.0 if lc > WALL else -1.0          # pit road side, or track side
	var cs := cos(c.hd); var sn := sin(c.hd)
	for q in [[c.L2, c.W2], [c.L2, -c.W2], [-c.L2, -c.W2], [-c.L2, c.W2], [0.0, c.W2], [0.0, -c.W2]]:
		var wx: float = c.x + cs * q[0] - sn * q[1]; var wy: float = c.y + sn * q[0] + cs * q[1]
		var i := T.nearest_idx(wx, wy, c.idx, 6)
		var rq := wrapf(i * T.ds - S0, 0.0, lapm)
		var lq := isg * T.lateral_at(i, wx, wy)
		var half := 0.2
		if rq >= w0 and rq <= w1:
			var pen := (WALL + half - lq) if side > 0.0 else (lq - (WALL - half))
			if pen > 0.0 and pen < 2.5:
				var nx := T.nx[i] * isg * side; var ny := T.ny[i] * isg * side
				Car.wall_hit(c, wx, wy, nx, ny, pen, h)
		elif absf(lq - WALL) < half + 0.05:
			# the wall's end, head on
			var de := w0 - rq if rq < w0 else rq - w1
			if de < 0.6:
				var fx := T.tx[i] * (-1.0 if rq < w0 else 1.0); var fy := T.ty[i] * (-1.0 if rq < w0 else 1.0)
				Car.wall_hit(c, wx, wy, fx, fy, 0.6 - de, h)

# ---------------- the way in, lit up while you're coming in ----------------
var guide: MeshInstance3D
var guide_mat: ShaderMaterial
const GUIDE_SH := """
shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;
uniform float t;
uniform float a = 1.0;
void fragment() {
	// a chase of light running in toward pit road
	float k = fract(UV.x * 0.5 - t * 1.6);
	float pulse = smoothstep(0.7, 1.0, k);
	ALBEDO = mix(vec3(0.2, 0.92, 0.4), vec3(0.9, 1.0, 0.9), pulse * 0.6);
	ALPHA = a * (0.62 + 0.38 * pulse) * COLOR.a;
}
"""

## chevrons along the line to take: down to the inside, then into pit road (shown once you've asked to pit)
func _build_guide() -> void:
	var V := PackedVector3Array(); var U := PackedVector2Array(); var C := PackedColorArray()
	var d := -250.0; var n := 0
	while d < DIVE:
		var lat := lerpf(T.hw * 0.5, T.hw - 2.2, smoothstep(-200.0, -40.0, d)) if d < 0.0 else path_lat(d)
		var fi := wrapf(S0 + d, 0.0, lapm) / T.ds; var i := int(fi) % T.N
		var f := Vector2(T.tx[i], T.ty[i]); var nn := Vector2(T.nx[i], T.ny[i]) * isg
		# heading along the path (it bends in toward pit road)
		var lat2 := lerpf(T.hw * 0.5, T.hw - 2.2, smoothstep(-200.0, -40.0, d + 2.0)) if d + 2.0 < 0.0 else path_lat(d + 2.0)
		var dir := (f * 2.0 + nn * (lat2 - lat)).normalized(); var side := Vector2(-dir.y, dir.x)
		var c := T.P(i, isg * lat)
		var y := T.surf_h(fi, isg * lat) + 0.07
		var w := 1.9; var dep := 1.8; var th := 0.8
		# a chevron: two bars meeting at the tip, pointing the way
		for sg: float in [-1.0, 1.0]:
			var tip: Vector2 = c + dir * dep * 0.5
			var back: Vector2 = c - dir * dep * 0.5 + side * sg * w
			var q := [tip, tip - dir * th, back - dir * th, back]
			for tri in [[0, 1, 2], [0, 2, 3]]:
				for k in tri:
					var pv: Vector2 = q[k]
					V.append(Vector3(pv.x, y, pv.y)); U.append(Vector2(float(n), 0.0)); C.append(Color(1, 1, 1, 0.9))
		n += 1
		d += 9.0
	var arr := []; arr.resize(Mesh.ARRAY_MAX); arr[Mesh.ARRAY_VERTEX] = V; arr[Mesh.ARRAY_TEX_UV] = U; arr[Mesh.ARRAY_COLOR] = C
	var m := ArrayMesh.new(); m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr)
	guide_mat = ShaderMaterial.new(); var sh := Shader.new(); sh.code = GUIDE_SH; guide_mat.shader = sh
	guide = MeshInstance3D.new(); guide.mesh = m; guide.material_override = guide_mat
	guide.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; guide.visible = false
	R.add_child(guide)

func _guide(dt: float) -> void:
	if guide == null: return
	var P := R.player
	var on := P != null and P.pit_req and P.pit == 0 and not P.finished and P.pit_ahead < 700.0
	guide.visible = on
	if on: guide_mat.set_shader_parameter("t", R.time)
