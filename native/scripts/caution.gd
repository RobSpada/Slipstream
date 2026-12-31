class_name Caution
extends RefCounted
## Oval cautions: the safety car.
##
## A car wrecked, or stopped on the racing surface, brings out the yellow. The field slows at once and holds
## position (no passing under yellow): every car, yours included, is driven for you until the restart. The pace
## car waits at the end of pit lane; it pulls out as the field comes round and the cars line up two by two
## behind it, the faster ones closing up from behind. Pit road opens once it's out. Wrecks are towed away as soon
## as nobody's near them (a car just stalled is put back at the tail of the line), and when the track is clear
## and the field is lined up the lights on the pace car go out: "pace car in this lap". It peels off into pit
## road, the leader holds the pace to the restart point and the green flag drops - a rolling start. A race never
## ends under yellow: if a caution runs into the last laps, the distance is extended for a two-lap dash.

const ROWG := 11.0             # metres between rows
const PC_GAP := 24.0           # the front row, behind the pace car
const GREEN_BEFORE := 45.0     # the green flag: this far before the start line
const TAKE := 2.5              # seconds after the yellow before the cars are driven for you (first: get through the wreck)

var R: Race; var T: Track; var pits: Pits
var lapm := 0.0; var isg := 1.0
var phase := 0                 # 0 green · 1 yellow (pace car not out yet) · 2 behind the pace car · 3 pace car in this lap · 4 restart
var t := 0.0                   # seconds in this caution
var t_phase := 0.0
var count := 0                 # cautions so far
var cool := -1.0               # (no new caution for a moment after a restart)
var lap_dirty := false         # the player's current lap ran under yellow (the pacer ignores it)
var V := 28.0                  # pace speed
var ref := 0.0                 # the formation's front point (arc metres, unwrapped) - the pace car once it's out
var seq: Array = []            # the running order under yellow - frozen when it came out; nobody moves up in it
var lane_of := {}              # car -> 0 inside / 1 outside line (by position: odd places inside, even outside)
var lanes := [[], []]          # the two lines (from seq and lane_of, in order)
var lat_of := PackedFloat32Array([0.0, 0.0])   # their lateral positions
var stop_t := {}               # car -> seconds stopped on the track
var spun_t := {}               # car -> seconds sideways / backwards on the track
var slow_t := {}               # car -> seconds crawling on the track
var seq_i := {}                # place in the order, per car (this step)
var flagged := {}              # cars that have brought out a yellow for crawling already (once is enough)
var dmg_ref := {}
var hit_n := {}; var hit_at := {}  # car -> its hit count, and when it last went up              # car -> its damage a moment ago (a sudden rise is a crash)
var tow_t := {}                # wreck -> seconds since the caution came out for it
var called := {}               # car -> the caution it's already made its pit call in
var stuck := {}                # car -> seconds going nowhere under yellow
var inv_t := {}                # car -> seconds it has been well up the road of the car before it in the order
var slowc := {}                # car -> true: too damaged to run at pace - it rides on the apron, out of everyone's way
var lag_t := {}                # car -> seconds it has failed to make the speed asked of it
var turn_t := {}               # car -> seconds left of turning itself round
var hold := {}                 # car -> its steered line (eases across, never jumps)
var lined_t := 0.0
var extended := false
var green_t := -1.0            # seconds since the last green (for the HUD flash)
var sc_speed := {}             # car -> smoothed target speed
var prof := PackedFloat32Array()

# the pace car: a car of the field's own make, driven along a path (it's never in a collision)
var pc: Car
var pc_state := 0              # 0 parked · 1 pulling out · 2 on track · 3 heading in · 4 parked again
var pc_r := 0.0                # metres past the pit entry while it's on pit road
var pc_v := 0.0
var park_r := 0.0
var bar: Array = []            # light-bar materials (left, right)

func _init(race: Race) -> void:
	Car.cz_ref = self
	R = race; T = race.T; pits = race.pits
	lapm = T.N * T.ds; isg = float(T.turn_sg)
	var vtop := R.player.top_speed()
	V = clampf(vtop * 0.55, 24.0, 44.0)
	var inner := isg * minf(T.hw * 0.42, T.hw - 2.6)
	lat_of = PackedFloat32Array([inner, inner - isg * 4.1])
	# a speed the cars can hold anywhere round the lap without sliding (tighter turns cap it)
	prof.resize(T.N)
	for i in T.N:
		var rr := T.lineR[i]; var s := 30.0
		for it in 4: s = minf(95.0, sqrt(R.player.lat_mu(s) * T.gk(i) * D.G * rr))
		prof[i] = s * 0.8
	park_r = pits.lane_len - 6.0 if pits != null else 0.0
	_build_pace_car()

# ---------------------------------------------------------------- the pace car
func _build_pace_car() -> void:
	var spec := D.car_by_id(R.player.spec.id)
	var sty := { "liv": 14, "p2": "ffd23a", "rim": "2a2a30", "txt": "1b1d24", "glow": "", "sh": -1, "ss": -1 }
	pc = Car.new(spec, { "name": "Pace car", "isPlayer": false, "color": "f4f4f4", "up": {}, "dmg": null, "num": 0, "style": sty })
	pc.build_visual(R, R.tx_("scratch"), R.tx_("crack"), R.tx_("num_pace"), R.tx_("banner"))
	if T.banked(): pc.bank_T = T
	pc.lights_on = R.W.lights; pc.night = R.W.night; pc.dark = R.W.dark
	# the light bar across the roof: amber either side of a white centre, flashing under yellow
	var B := Geo.Builder.new()
	B.add(Geo.rbox(0.42, 0.14, pc.W2 * 1.56, 0.05), Color(0.12, 0.12, 0.14), "t", Geo.M(-pc.L2 * 0.1, pc.top_y + 0.08, 0))
	var base := MeshInstance3D.new(); base.mesh = B.build(); base.material_override = R.vc_mat(null, 0.6); pc.body.add_child(base)
	for k in 2:
		var m := StandardMaterial3D.new(); m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.albedo_color = Color(0.45, 0.3, 0.05)
		var lb := MeshInstance3D.new(); var bm := BoxMesh.new(); bm.size = Vector3(0.36, 0.17, pc.W2 * 0.7)
		lb.mesh = bm; lb.material_override = m; lb.position = Vector3(-pc.L2 * 0.1, pc.top_y + 0.21, (pc.W2 * 0.37) * (1.0 if k == 0 else -1.0))
		lb.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		pc.body.add_child(lb); bar.append(m)
	_place_pc(park_r, true)

## put the pace car r metres past the pit entry on pit road (or anywhere: the arc is unwrapped elsewhere)
func _place_pc(r: float, snap := false) -> void:
	var a := pits.S0 + r if pits != null else ref
	var lat := isg * pits.BOX if r <= pits.lane_len - 4.0 else isg * pits.path_lat(r)
	if pc_state == 1:
		# pulling out of its spot: box lane across to the exit ramp's line
		lat = isg * lerpf(pits.BOX, pits.path_lat(r), smoothstep(park_r, park_r + 22.0, r))
	elif pc_state == 3:
		lat = isg * pits.path_lat(r) if r < pits.lane_len - 30.0 else isg * lerpf(pits.FAST, pits.BOX, smoothstep(pits.lane_len - 30.0, park_r, r))
	_pc_at(a, lat, snap)

func _pc_at(a: float, lat: float, snap := false) -> void:
	var fi := wrapf(a, 0.0, lapm) / T.ds; var i := int(fi) % T.N; var j := (i + 1) % T.N; var f := fi - floorf(fi)
	var p := T.P(i, lat).lerp(T.P(j, lat), f)
	var nh := atan2(T.ty[i], T.tx[i])
	pc.px = p.x if snap else pc.x; pc.py = p.y if snap else pc.y; pc.phd = nh if snap else pc.hd
	# heading: along the path it's driving (so it turns into and out of pit road)
	var mv := Vector2(p.x - pc.x, p.y - pc.y)
	pc.x = p.x; pc.y = p.y; pc.idx = i
	pc.hd = atan2(mv.y, mv.x) if (not snap and mv.length() > 0.02) else nh
	pc.speed = pc_v; pc.vx = cos(pc.hd) * pc_v; pc.vy = sin(pc.hd) * pc_v
	for W in pc.wheels: W.spin += pc_v * (1.0 / 120.0) / 0.33

func _ref_pos() -> Vector2:
	var fi := wrapf(ref, 0.0, lapm) / T.ds; var i := int(fi) % T.N
	return T.P(i, (lat_of[0] + lat_of[1]) * 0.5)

# ---------------------------------------------------------------- per frame
func is_on() -> bool: return phase != 0
## the field is being driven round behind the pace car (past the first moments, when everyone is still racing)
func formation() -> bool: return phase != 0 and t > TAKE

## the speed the formation runs at: brisk while it's still gathering (no pace car yet), the pace behind it, and a
## little quicker on the last lap before the restart (cautions are a breather, not a wait)
func pace() -> float:
	if phase == 1 and pc_state == 0: return V * 1.3
	if phase == 3: return V * 1.3
	return V

## the race drives this car this step (it's in the formation)
func controls(c: Car) -> bool:
	return phase != 0 and t > TAKE and c.pit == 0 and _active(c)

func _active(c: Car) -> bool:
	return not (c.finished or c.wrecked or c.retired or c.towed) and c.idx >= 0

func arc(c: Car) -> float:
	return pits.arc(c) if pits != null else c.idx * T.ds

## metres behind the front of the formation (-15% .. 85% of a lap: a car that has got a little ahead of the front
## point is just ahead, not a whole lap back - on a short bowl a full field fills most of the lap, and the wrap
## had cars racing round to "catch up" through the field, or waiting for a car that was really behind them)
func behind(c: Car) -> float:
	return wrapf(ref - arc(c), -lapm * 0.15, lapm * 0.85)

## how far o is up the road from c (+ ahead, - behind), the short way round
func _ahead(c: Car, o: Car) -> float:
	return wrapf(arc(o) - arc(c), -lapm * 0.5, lapm * 0.5)

func frame(dt: float) -> void:
	if green_t >= 0.0: green_t += dt
	var flash := int(Time.get_ticks_msec() / 260) % 2
	for k in bar.size():
		var lit := pc_state in [1, 2] and phase in [1, 2]
		(bar[k] as StandardMaterial3D).albedo_color = (Color(1.0, 0.72, 0.12) * 1.6 if (lit and flash == k) else Color(0.45, 0.3, 0.05))
	# (damage is tracked all the time - under yellow too - so the dents from the last crash aren't taken for a new
	# one the moment the green flies)
	for c: Car in R.cars:
		var dv := _dmg(c)
		dmg_ref[c] = move_toward(float(dmg_ref.get(c, dv)), dv, dt * (0.05 if phase == 0 else 10.0))
	if phase == 0:
		cool -= dt
		_watch(dt)
		return
	var t0 := t
	t += dt; t_phase += dt
	if t0 <= TAKE and t > TAKE: _form()
	_tow(dt)
	if t > TAKE: _line_up(dt)
	_extend()
	_pit_calls()
	match phase:
		1, 2:
			if phase == 1 and pc_state == 2: _phase(2)
			var clear := true
			for c: Car in R.cars:
				if c.wrecked and not c.towed: clear = false
			var lined := _lined()
			lined_t = lined_t + dt if lined else 0.0
			# (the pace car stays out until the field is really together in its two lines - a long while only if
			# something keeps it from closing up)
			if phase == 2 and clear and t > 8.0 and (lined_t > 1.0 or t_phase > 30.0):
				_phase(3); _restart_lines()
				R.hud.toast("Pace car in this lap - line up for the restart", 1)
		3:
			if pc_state >= 3: _phase(4); R.hud.toast("Restart coming - green at the line", 1)
		4:
			var lead := _front()
			if lead != null:
				var gr := wrapf(-GREEN_BEFORE - pits.S0, 0.0, lapm)
				if gr < pits.RIN + 60.0: gr = pits.RIN + 60.0
				var r := pits.rel(lead)
				if r >= gr and r < gr + 80.0: _green()

func _phase(p: int) -> void:
	phase = p; t_phase = 0.0

## look out for trouble, like race control: a wreck, a car spun round or crawling on the racing surface, a car stopped
## there, or a crash - a sudden lump of damage, to one car hard or to several at once
func _watch(dt: float) -> void:
	if R.time < 4.0 or cool > 0.0 or R.player.wrecked: return
	for c: Car in R.cars:
		if c.finished: return   # (the race is over: no cautions in the cool-down lap)
	var why: Car = null; var what := ""
	var hit: Array = []
	var pace := 0.0
	for c: Car in R.cars:
		if not c.wrecked and c.pit == 0: pace = maxf(pace, c.speed)
	for c: Car in R.cars:
		if c.towed or c.finished or c.retired: continue
		if c.wrecked and c.pit == 0:
			why = c; what = "wrecked"; break
		var on_track := c.pit == 0 and absf(c.lat_now) < T.hw + 2.0
		if not on_track:
			stop_t[c] = 0.0; spun_t[c] = 0.0; slow_t[c] = 0.0
			continue
		# stopped
		if c.speed < 2.0:
			stop_t[c] = float(stop_t.get(c, 0.0)) + dt
			if stop_t[c] > 2.0: why = c; what = "stopped on track"; break
		else: stop_t[c] = 0.0
		# spun: well sideways or facing back down the track
		var i := c.idx
		var dh := absf(wrapf(c.hd - atan2(T.ty[i], T.tx[i]), -PI, PI))
		if dh > 1.15:
			spun_t[c] = float(spun_t.get(c, 0.0)) + dt
			if spun_t[c] > 0.7: why = c; what = "spun"; break
		else: spun_t[c] = maxf(0.0, float(spun_t.get(c, 0.0)) - dt * 2.0)
		# crawling where everyone else is flat out
		# (a damaged car nursing it round down at the bottom, out of the way, isn't a reason for a yellow)
		var low_out := c.yielding and T.out_lat(c.lat_now) < -0.2 * T.hw and c.speed > pace * 0.2
		if pace > 30.0 and c.speed < pace * 0.35 and not low_out:
			slow_t[c] = float(slow_t.get(c, 0.0)) + dt
			if slow_t[c] > 2.0 and not flagged.has(c): why = c; what = "slow on track"; break
		else: slow_t[c] = 0.0
		# a crash: a real hit just now (into a car or the wall) that did real damage - not paint swapped going
		# down the straight. One car hurt badly, or several hurt with one of them in trouble (sideways, or slowed)
		var hn := c.hits + c.wall_hits
		if hn != int(hit_n.get(c, hn)): hit_at[c] = R.time
		hit_n[c] = hn
		if R.time - float(hit_at.get(c, -99.0)) > 2.5: continue
		var jump := _dmg(c) - float(dmg_ref.get(c, 0.0))
		if jump > 0.45: why = c; what = "crashed"; break
		if jump > 0.2: hit.append(c)
	if why == null and hit.size() >= 2:
		var trouble := false
		for c: Car in hit:
			if float(spun_t.get(c, 0.0)) > 0.25 or c.speed < pace * 0.6: trouble = true
		if trouble:
			hit.sort_custom(func(a, b): return _dmg(a) > _dmg(b))
			why = hit[0]; what = "crashed - %d cars involved" % hit.size()
	if why != null: _caution(why, what)

## how hurt a car is, all told (body, engine, wheels)
func _dmg(c: Car) -> float:
	var d: Dictionary = c.dmg; var z: Dictionary = d.zone
	var v := float(z.f) + float(z.r) + float(z.l) + float(z.rt) + (1.0 - float(d.get("engine", 1.0)))
	for k in 4:
		var wv: Dictionary = d.wheels[k]
		v += (1.0 - float(wv.hp)) + (0.4 if wv.punct else 0.0) + (1.0 if wv.off else 0.0)
	return v

func _caution(why: Car, what := "") -> void:
	phase = 1; t = 0.0; t_phase = 0.0; count += 1; lap_dirty = true; lined_t = 0.0; stuck.clear(); hold.clear(); sc_speed.clear(); turn_t.clear(); inv_t.clear(); slowc.clear(); lag_t.clear()
	tow_t.clear()
	# the formation's front: just ahead of the car at the front of the field (after the biggest gap round the lap)
	var cs: Array = R.cars.filter(func(c): return _active(c) and c.pit == 0)
	var arcs := cs.map(func(c): return wrapf(arc(c), 0.0, lapm))
	arcs.sort()
	var front := 0.0; var gmax := -1.0
	for k in arcs.size():
		var a0: float = arcs[k]; var a1: float = arcs[(k + 1) % arcs.size()] + (lapm if k == arcs.size() - 1 else 0.0)
		if a1 - a0 > gmax: gmax = a1 - a0; front = a0
	ref = front + 30.0
	# the order the moment the yellow flies: where everyone is on the road, from the front (a car a lap down keeps
	# its place on the road; it's a lap down anyway). Odd places take the inside line, even the outside.
	cs.sort_custom(func(a, b): return behind(a) < behind(b))
	seq = cs.duplicate(); lane_of.clear()
	for k in seq.size(): lane_of[seq[k]] = k % 2
	_lanes()
	var nm: String = why.name if not why.is_player else "You"
	if Q.flag("czdbg") or Q.flag("czwhy"): print("  CAUTION OUT t=%.1f: %s %s" % [R.time, nm, what])
	R.hud.toast("CAUTION - %s %s. Safety car" % [nm, what if what != "" else ("wrecked" if why.wrecked else "stopped on track")], 2)
	if what == "slow on track": flagged[why] = true
	spun_t.clear(); slow_t.clear(); stop_t.clear()
	R.hud.flash("CAUTION", Color("ffd84a"))
	Haptics.pulse(2, 30)
	if pits != null: pc_state = 0

## taken over: the cars start for their places (the order is the one from the moment of the yellow)
func _form() -> void:
	for c: Car in seq: hold[c] = c.lat_now; sc_speed[c] = c.speed
	_line_up()

func _lanes() -> void:
	lanes = [[], []]
	for c: Car in seq: lanes[int(lane_of.get(c, 0))].append(c)

## the slot for the k-th car of the order: side by side in pairs behind the pace car
func slot_b(k: int) -> float:
	return PC_GAP + int(k / 2) * ROWG + float(k % 2) * 1.0

## no green-flag finish? push the distance out: always two laps after the restart
func _extend() -> void:
	var o := R.order()
	if o.is_empty(): return
	var lead: Car = o[0]
	# (one overtime only: a yellow at lap 3 of 6 pushing the finish out, and every caution after that again, made
	# a 6-lap race 11 laps long and still not over)
	if extended or lead.laps + 2 < R.cfg.laps: return
	R.cfg.laps = lead.laps + 3
	extended = true; R.hud.toast("Overtime - two laps after the restart", 1)

## the order under yellow: cars that go to pit road (or crash out) leave it; nobody moves up except past them.
## A car coming back (off pit road, or going again after a spin) takes its place where it is on the road - behind
## everyone who went by meanwhile. A car that has dropped back (stopped, turning round, crawling) loses its places
## to the cars that are now ahead of it on the road.
## too damaged to run at the pace (a wheel off, a flat, an engine down on power, or plainly failing to keep up)
func _crippled(c: Car) -> bool:
	if slowc.has(c): return true
	for w in c.dmg.wheels:
		if w.off or w.punct: return true
	# (judged on the damage only: a car flat out catching up to its place is "short of the speed asked" too -
	# taking that for a cripple put half the field on the slow line, and the field never closed up)
	return c.top_speed() < V * 1.15

func _line_up(dt := 0.0) -> void:
	# a crippled car leaves the order for the apron: it can't keep its place, and in the line it was something for
	# everyone (you included) to run into. It rides round low and slow, at the back.
	for c: Car in slowc.keys():
		if c.pit != 0: slowc.erase(c); lag_t.erase(c)   # (in for repairs: it comes back judged afresh)
	for c: Car in seq:
		if not slowc.has(c) and _crippled(c):
			slowc[c] = true; hold[c] = c.lat_now
			# (brought in to pit road to be fixed - you too: you're being driven anyway)
			if pits != null and not c.pit_req:
				c.pit_req = true
				if c.is_player: R.hud.toast("Too damaged for the pace - you're brought in to pit road", 1)
			elif c.is_player: R.hud.toast("Too damaged for the pace - kept low, out of the way", 1)
	seq = seq.filter(func(c): return _active(c) and c.pit == 0 and not slowc.has(c))
	for c: Car in R.cars:
		if _active(c) and c.pit == 0 and not seq.has(c) and not slowc.has(c):
			var b := behind(c); var at := seq.size()
			for k in seq.size():
				if behind(seq[k]) > b: at = k; break
			seq.insert(at, c); hold[c] = c.lat_now
			lane_of[c] = 0 if absf(c.lat_now - lat_of[0]) < absf(c.lat_now - lat_of[1]) else 1
	# a car that's dropped right out of it (stopped a long way back, turning round) goes to the tail
	for k in range(seq.size() - 2, -1, -1):
		var a0: Car = seq[k]
		var slow0 := a0.speed < V * 0.4 or float(turn_t.get(a0, 0.0)) > 0.0
		if slow0 and behind(a0) - slot_b(k) > 200.0: seq.remove_at(k); seq.append(a0)
	for k in seq.size() - 1:
		var a: Car = seq[k]; var b2: Car = seq[k + 1]
		var slow := a.speed < V * 0.4 or float(turn_t.get(a, 0.0)) > 0.0
		if slow and behind(a) > behind(b2) + 8.0: seq[k] = b2; seq[k + 1] = a
	# (re-set below: the two lines always follow the order - left, right, left, right)
	# a car that is physically a good way ahead of the one before it in the order, for a while, can't be got back
	# behind it without a stop on track: the road order stands
	for k in seq.size() - 1:
		var a: Car = seq[k]; var b2: Car = seq[k + 1]
		# (same line only: in the other line the car behind in the order just drops back and lets it by)
		if _ahead(a, b2) > 12.0 and absf(a.lat_now - b2.lat_now) < 2.2:
			inv_t[b2] = float(inv_t.get(b2, 0.0)) + dt
			if inv_t[b2] > 4.0: seq[k] = b2; seq[k + 1] = a; inv_t[b2] = 0.0
		else: inv_t[b2] = 0.0
	# two by two in the order, always (a stale lane from before a reshuffle put two cars in one line on one row:
	# neither could reach its place, and the field never lined up)
	for k in seq.size(): lane_of[seq[k]] = k % 2
	_lanes()

## lining up for the restart: odd places inside, even outside again (the order has changed since the yellow)
func _restart_lines() -> void:
	for k in seq.size(): lane_of[seq[k]] = k % 2
	_lanes()

func _front() -> Car:
	return seq[0] if seq.size() > 0 else null

func _lined() -> bool:
	var n := seq.size(); var ok := 0
	for i in n:
		var c: Car = seq[i]
		if absf(behind(c) - slot_b(i)) < 14.0 and absf(c.lat_now - lat_of[int(lane_of.get(c, 0))]) < 2.0: ok += 1
	return n == 0 or ok >= int(n * 0.85)

## wrecks are towed once nobody's close to them - out of sight if possible
func _tow(dt: float) -> void:
	var P := R.player
	for c: Car in R.cars:
		if not c.wrecked or c.towed or c.is_player: continue
		tow_t[c] = float(tow_t.get(c, 0.0)) + dt
		if tow_t[c] < 3.0: continue
		var near := false
		for o: Car in R.cars:
			if o != c and _active(o) and Vector2(o.x - c.x, o.y - c.y).length() < 40.0: near = true; break
		var seen := Vector2(P.x - c.x, P.y - c.y).length() < 70.0
		# (away from everyone; or out of sight after a while; or, at the very latest, regardless)
		if (near or seen) and not (tow_t[c] > 8.0 and not seen) and tow_t[c] < 16.0: continue
		_tow_away(c)

func _tow_away(c: Car) -> void:
	c.towed = true; c.vx = 0.0; c.vy = 0.0; c.w = 0.0; c.speed = 0.0
	if c.root != null: c.root.visible = false
	if c.collider != null: c.collider.process_mode = Node.PROCESS_MODE_DISABLED

## rivals come in under yellow: tyres if they've done some laps on them, fuel if there's room to put some in
func _pit_calls() -> void:
	if pits == null or not (phase == 2 or phase == 3): return
	for c: Car in R.cars:
		if c.is_player and not pits.auto_player: continue
		if not _active(c) or c.pit != 0 or c.pit_req or int(called.get(c, -1)) == count: continue
		var ahead := wrapf(pits.S0 - arc(c), 0.0, lapm)
		if ahead < 160.0 or ahead > 600.0: continue
		called[c] = count
		var left := pits.laps_left(c)
		if left < 1.6: continue
		var tyres := c.wear > 0.2; var fuel := c.fuel < 0.72
		if not (tyres or fuel): continue
		if hash(c.name + str(count)) % 10 < 2: continue   # (a few stay out for track position)
		c.pit_req = true
		c.pit_svc = ("4" if c.wear > 0.32 else "2") if tyres else "f"

## the restart: back to racing
func _green() -> void:
	phase = 0; cool = 4.0; green_t = 0.0   # (extended stays set: one overtime a race)
	for c: Car in R.cars:
		dmg_ref[c] = _dmg(c); hit_at[c] = -99.0
		# (driven round behind the pace car the car is straight and steady: whatever slide it was in when the yellow
		# came out is long over - left set, it'd be "spinning" again the moment it's handed back)
		if not c.wrecked and c.lost and _active(c) and c.pit == 0: c.lost = false; c.spin_t = 0.0
	for ai in R.ais: ai.lane_k = -1
	R.p_lane = -1
	R.hud.toast("Green flag - go go go!", 1)
	R.hud.flash("GREEN FLAG", Color("7fe0a0"))
	Haptics.pulse(2, 25)
	Sound.click()

# ---------------------------------------------------------------- per physics step
func step(h: float) -> void:
	if phase == 0:
		if pc_state == 4: pc_state = 0
		if pits != null and pc_state == 0: pc_v = 0.0; _place_pc(park_r)
		return
	# the formation's front point moves at the pace
	var lead_v := pace()
	if phase == 4:
		var f := _front()
		if f != null: lead_v = minf(V, prof[f.idx])
	ref += lead_v * h
	if phase == 1 and pc_state == 0 and t <= TAKE + 0.5:
		# (the first moments: the front point stays ahead of whoever's at the front, however fast they're still going)
		for c: Car in R.cars:
			if not _active(c) or c.pit != 0: continue
			var d := wrapf(arc(c) - ref, -lapm * 0.5, lapm * 0.5)
			if d > -PC_GAP and d < lapm * 0.25: ref += d + PC_GAP
	_pace_car(h)
	if t <= TAKE:
		# the first moments: everyone (you too) still drives through whatever's happened, but off the throttle
		for c: Car in R.cars:
			if _active(c) and c.pit == 0 and c.speed > V: c.throttle = 0.0
		return
	seq_i.clear()
	for i in seq.size(): seq_i[seq[i]] = i
	for i in seq.size():
		var c: Car = seq[i]
		if c.pit != 0: continue
		_drive(c, int(lane_of.get(c, 0)), i, h)
	for c: Car in slowc:
		if _active(c) and c.pit == 0: _drive_slow(c, h)

## a crippled car under yellow: down on the apron below the line, at what it can manage, never into anyone
func _drive_slow(c: Car, h: float) -> void:
	# (the bottom of the racing surface - not the apron, where the cars going to pit road run)
	var low := isg * (T.hw - 1.3)
	if c.pit_req and c.pit_ahead < 520.0: low = isg * minf(T.hw * 0.6, T.hw - 2.2)
	var cur: float = hold.get(c, c.lat_now)
	var dirn := signf(low - cur)
	var free := true
	for o: Car in R.cars:
		if o == c or o.towed: continue
		var d := _ahead(c, o); var dl := (o.lat_now - c.lat_now) * dirn
		if absf(d) < 7.0 and dl > 0.0 and dl < 3.4: free = false; break
	if free: cur = move_toward(cur, low, 2.2 * h)
	if absf(cur - c.lat_now) > 3.0: cur = move_toward(c.lat_now, cur, 3.0)
	hold[c] = cur
	var vt := minf(V * 0.7, prof[c.idx])
	for o: Car in R.cars:
		if o == c or o.towed or o.pit != 0: continue
		var d := _ahead(c, o)
		if d > 0.0 and d < 30.0 and absf(o.lat_now - c.lat_now) < 2.4: vt = minf(vt, o.speed + (d - 8.0) * 0.8)
	vt = maxf(vt, 0.0)
	# (jammed - against a wreck, the wall, another cripple - and going nowhere: put on its way a few metres up the
	# road; the yellow never ended with a car stuck at walking pace)
	if c.speed < 1.5 and vt > 3.0:
		stuck[c] = float(stuck.get(c, 0.0)) + h
		if stuck[c] > 4.0: stuck[c] = 0.0; _put(c, arc(c) + 6.0, low, 5.0); hold[c] = low; return
	else: stuck[c] = 0.0
	c.reverse = false
	c.steer_in = AIDriver.lane_steer(c, T, cur)
	if c.speed < vt - 0.5: c.throttle = clampf((vt - c.speed) / 5.0, 0.2, 1.0); c.brake = 0.0
	elif c.speed > vt + 0.8: c.throttle = 0.0; c.brake = clampf((c.speed - vt) / 5.0, 0.1, 1.0)
	else: c.throttle = 0.35; c.brake = 0.0

func _pace_car(h: float) -> void:
	if pits == null: return
	match pc_state:
		0:
			# waits at the end of pit lane until the field's front comes round, then pulls out to meet it
			pc_v = 0.0; _place_pc(park_r)
			if phase >= 3: return
			var d := wrapf((pits.S0 + park_r) - ref, 0.0, lapm)   # metres the front point has still to come
			if d < V * V / (2.0 * 5.0) + 1.0 and d > 0.5:
				pc_state = 1; pc_r = park_r; pc_v = 0.0
			elif d > V * 12.0 and t > TAKE + 1.5:
				# the field's a long way from pit exit: a second pace car (there's always one out on the far side of
				# the circuit) picks it up - it joins at the front well out of your sight, never in view
				var q := _ref_pos()
				if Vector2(R.player.x - q.x, R.player.y - q.y).length() > 120.0:
					pc_state = 2; pc_v = pace()
					pc_r = wrapf(ref - pits.S0, 0.0, lapm)
					if pc_r < pits.total + 1.0: pc_r += lapm
					_pc_at(ref, (lat_of[0] + lat_of[1]) * 0.5, true)

		1:
			# (accelerating at 5 m/s^2 meets the front point exactly at the pace)
			pc_v = minf(V, pc_v + 5.0 * h); pc_r += pc_v * h
			_place_pc(pc_r)
			if pc_v >= V - 0.01: ref = pits.S0 + pc_r
			if pc_r >= pits.total: pc_state = 2; ref = pits.S0 + pc_r
		2:
			# leading the field round, between the two lines
			pc_v = pace()
			var lat := (lat_of[0] + lat_of[1]) * 0.5
			if pc_r < pits.total + 60.0 and pc_r >= pits.total:
				lat = lerpf(isg * pits.path_lat(pits.total), lat, smoothstep(pits.total, pits.total + 60.0, pc_r))
			pc_r += pc_v * h
			if phase >= 3 and t_phase > 6.0 and wrapf(pc_r, 0.0, lapm) < 40.0 and pc_r > pits.total + 100.0:
				# in this lap: dives into pit road (the field carries on at the pace)
				pc_state = 3; pc_r = wrapf(pc_r, 0.0, lapm)
				_place_pc(pc_r); return
			_pc_at(pits.S0 + pc_r, lat)
			ref = pits.S0 + pc_r
		3:
			var vt := pits.LIMIT if pc_r > pits.RIN * 0.6 else V
			if pc_r > park_r - 30.0: vt = minf(vt, sqrt(2.0 * 4.0 * maxf(0.0, park_r - pc_r)) + 0.3)
			pc_v = move_toward(pc_v, vt, 7.0 * h)
			pc_r += pc_v * h
			if pc_r >= park_r: pc_r = park_r; pc_v = 0.0; pc_state = 4
			_place_pc(pc_r)
		4:
			pc_v = 0.0; _place_pc(park_r)

## one car in the formation: hold its slot in its line, at the pace, off the cars around it
func _drive(c: Car, k: int, i: int, h: float) -> void:
	var tgt_b := slot_b(i)
	var b := behind(c)
	var err := b - tgt_b                               # > 0: behind its slot
	var lv := pace() if phase != 4 else minf(V, prof[c.idx])
	# a car well back from its place closes up properly - up to near racing speed down the straights (the old
	# +65 km/h cap left the back of a strung-out field still hundreds of metres adrift at the restart)
	var catch_v := maxf(18.0, c.top_speed() * 0.85 - lv)
	var vt := lv + clampf(err * 0.45, -lv * 0.6, catch_v)
	if phase == 1 and err > 0.0: vt = lv + clampf(err * 0.3, 0.0, maxf(14.0, catch_v * 0.8))   # (no pace car yet)
	vt = minf(vt, prof[c.idx])
	if absf(c.lat_now - float(hold.get(c, c.lat_now))) > 1.6 and c.speed > 10.0: vt = minf(vt, maxf(c.speed - 2.0, 8.0))   # (sliding off its line: ease off)
	# never by the car ahead in the order (it may be in the other line): level with it at most
	# (unless it has stopped or is turning round: then it's driven past, and loses its place)
	# (only if it really is up the road: a car "ahead" in the order that is physically behind is never waited for
	# at a standstill - that was a deadlock, whole lines creeping at walking pace waiting for each other)
	if i > 0:
		var po: Car = seq[i - 1]
		var dp := _ahead(c, po)
		if dp > -0.5 and po.speed > V * 0.4 and float(turn_t.get(po, 0.0)) <= 0.0 and float(stuck.get(po, 0.0)) < 1.0:
			vt = minf(vt, po.speed + (dp + 0.5) * 0.8)
	# the car in front in this line
	var li: int = lanes[k].find(c)
	if li > 0:
		var o: Car = lanes[k][li - 1]
		var d := _ahead(c, o)
		if d > 0.0: vt = minf(vt, o.speed + (d - 10.0) * 0.9)
	vt = maxf(vt, minf(lv * 0.35, prof[c.idx]) if err < 40.0 else vt)
	# anything else close in front and in the way (a car swapping lines, someone slow)
	for o: Car in R.cars:
		if o == c or o.towed or o.pit != 0 or o.wrecked: continue   # (wrecks: steered round, below)
		var d := wrapf(arc(o) - arc(c), -lapm * 0.5, lapm * 0.5)
		if d > 0.0 and d < 14.0 and absf(o.lat_now - c.lat_now) < 2.3:
			vt = minf(vt, o.speed + (d - 7.0) * 0.8)
	# something slow or stopped up the road in this car's path (a spun car, a wreck not yet towed): brake in time
	var cur0: float = hold.get(c, c.lat_now)
	for o: Car in R.cars:
		if o == c or o.towed or o.pit != 0: continue
		if o.speed > c.speed - 6.0 and not o.wrecked: continue
		var d := wrapf(arc(o) - arc(c), -lapm * 0.5, lapm * 0.5)
		if d < 0.0 or d > 140.0 or absf(o.lat_now - cur0) > 2.8: continue
		vt = minf(vt, o.speed + sqrt(2.0 * 5.0 * maxf(0.0, d - 9.0)))
	# the line to steer: its lane, eased across, only when the space beside is clear
	var want: float = lat_of[k]
	if c.pit_req and c.pit_ahead < 520.0: want = isg * minf(T.hw * 0.6, T.hw - 2.2)
	# a wreck ahead: go round it
	# (and a crippled car running slow: the same - round it, not into the back of it)
	for o: Car in R.cars:
		if o.towed or not (o.wrecked or slowc.has(o)): continue
		var d := wrapf(arc(o) - arc(c), -lapm * 0.5, lapm * 0.5)
		if d > -6.0 and d < 110.0 and absf(o.lat_now - want) < 3.8:
			var up := o.lat_now + 4.4; var dn := o.lat_now - 4.4
			want = up if absf(up) < T.hw - 1.2 and (absf(dn) >= T.hw - 1.2 or absf(up - want) < absf(dn - want)) else dn
			if o.wrecked: vt = minf(vt, 16.0)
			# still lined up with it close in: creep by, never into it
			if d > 0.0 and d < 12.0 and absf(o.lat_now - c.lat_now) < 2.4: vt = minf(vt, 3.0)
	var cur: float = hold.get(c, c.lat_now)
	var dirn := signf(want - cur)
	var free := true
	if absf(want - cur) > 0.3:
		for o: Car in R.cars:
			if o == c or o.towed: continue
			var d := wrapf(arc(o) - arc(c), -lapm * 0.5, lapm * 0.5)
			var dl := (o.lat_now - c.lat_now) * dirn
			if absf(d) < 6.5 and dl > 0.0 and dl < 3.4: free = false; break
	if free: cur = move_toward(cur, want, 2.6 * h)
	if absf(cur - c.lat_now) > 3.0: cur = move_toward(c.lat_now, cur, 3.0)   # (pushed off it: the line comes back to the car)
	hold[c] = cur
	# spun round, or stuck against something: the car turns itself round on the spot (back and forth, a three-point
	# turn) and then drives off to catch the field up - nobody is ever lifted back into line
	var thd := atan2(T.ty[c.idx], T.tx[c.idx])
	var dh := wrapf(thd - c.hd, -PI, PI); var facing := absf(dh)
	vt = maxf(vt, 0.0)
	var blocked := c.speed < 1.2
	stuck[c] = float(stuck.get(c, 0.0)) + h if blocked else 0.0
	var tm: float = turn_t.get(c, 0.0)
	if tm <= 0.0 and (facing > 1.0 or (stuck[c] > 1.5 and vt > 4.0) or stuck[c] > 4.0):
		tm = 2.6; stuck[c] = 0.0
	if tm > 0.0:
		tm -= h; turn_t[c] = tm
		var sg := signf(dh) if dh != 0.0 else 1.0
		c.brake = 0.0
		if fmod(tm, 2.6) > 1.3:
			c.reverse = true; c.throttle = 0.55; c.steer_in = -sg    # back, wheel over
		else:
			c.reverse = false; c.throttle = 0.5; c.steer_in = sg     # forward, the other lock
		if facing < 0.5 and tm < 1.3: turn_t[c] = 0.0               # pointing the right way: drive on
		sc_speed[c] = c.speed
		return
	var sv: float = sc_speed.get(c, c.speed)
	sv = move_toward(sv, vt, (7.0 if vt < sv else 5.0) * h)   # (no sudden stops)
	sc_speed[c] = sv
	vt = minf(sv, vt + 0.5) if vt < sv - 3.0 else sv
	c.reverse = false
	c.steer_in = AIDriver.lane_steer(c, T, cur)
	if c.speed < vt - 0.5: c.throttle = clampf((vt - c.speed) / 5.0, 0.2, 1.0); c.brake = 0.0
	elif c.speed > vt + 0.8: c.throttle = 0.0; c.brake = clampf((c.speed - vt) / 5.0, 0.1, 1.0)
	else: c.throttle = 0.35; c.brake = 0.0

## for the HUD: the line of the caution panel
## the caution skip: straight to 3 s before the green - what the slow laps would have done is done at once (the
## wrecks towed away, every stop made, the field lined up two by two behind the order it held), the pace car
## gone in, and the restart rolling
func skip_to_restart() -> void:
	if not is_on() or pits == null: return
	for c: Car in R.cars:
		if c.wrecked and not c.towed and not c.is_player: _tow_away(c)
	var pitted: Array = []
	for c: Car in R.cars:
		if not _active(c): continue
		if c.pit != 0 or c.pit_req: pits.complete_now(c); pitted.append(c)
	# the order: the order held, then the cars that stopped (in the order they were in), then any cripple
	# (a car too damaged to run at the pace starts at the tail, where it can't hold anyone up)
	var cr := func(c: Car) -> bool: return slowc.has(c) or (not c.is_player and _crippled(c))
	var order: Array = seq.filter(func(c): return _active(c) and not pitted.has(c) and not cr.call(c))
	for c: Car in R.order():
		if _active(c) and not order.has(c) and pitted.has(c) and not cr.call(c): order.append(c)
	for c: Car in R.order():
		if _active(c) and not order.has(c): order.append(c)
	slowc.clear()
	seq = order
	for k in seq.size(): lane_of[seq[k]] = k % 2
	_lanes()
	# where the leader is: 3 s short of the green flag point
	var lv := V
	var gr := wrapf(-GREEN_BEFORE - pits.S0, 0.0, lapm)
	if gr < pits.RIN + 60.0: gr = pits.RIN + 60.0
	var r0 := gr - 3.0 * lv
	ref = pits.S0 + r0 + slot_b(0)
	for k in seq.size():
		var c: Car = seq[k]
		var a := wrapf(pits.S0 + r0 - (slot_b(k) - slot_b(0)), 0.0, lapm)
		var a_old := arc(c)
		var tot := float(c.laps) * lapm + a_old + wrapf(a - a_old, -lapm * 0.5, lapm * 0.5)
		_put(c, a, lat_of[k % 2], lv)
		c.laps = int(floorf(tot / lapm)); c.prog = c.laps * T.N + c.idx
		hold[c] = lat_of[k % 2]; sc_speed[c] = lv; stuck.erase(c); turn_t.erase(c)
	# the pace car is in and parked
	pc_state = 4; pc_v = 0.0; _place_pc(park_r, true)
	t = maxf(t, TAKE + 1.0); _phase(4); lined_t = 2.0
	R.hud.toast("Restart - green at the line", 1)

## a car set down at track distance a, lateral lat, at speed v along the road
func _put(c: Car, a: float, lat: float, v: float) -> void:
	var fi := a / T.ds; var i := int(floorf(fi)) % T.N; var f := fi - floorf(fi)
	var j := (i + 1) % T.N
	var p := T.P(i, lat).lerp(T.P(j, lat), f)
	var hd := atan2(T.ty[i], T.tx[i])
	c.x = p.x; c.y = p.y; c.px = p.x; c.py = p.y; c.hd = hd; c.phd = hd
	c.vx = cos(hd) * v; c.vy = sin(hd) * v; c.w = 0.0; c.speed = v
	c.idx = i; c.lat_now = lat; c.lane_tgt = lat
	c.throttle = 0.4; c.brake = 0.0; c.steer_in = 0.0
	c.lost = false; c.spin_t = 0.0   # (a car that was sliding in the crash is pointing the right way now: not still "spinning")

## seconds until the green flag (INF until the restart is under way)
func green_in() -> float:
	if phase != 4: return INF
	var lead := _front()
	if lead == null: return INF
	var gr := wrapf(-GREEN_BEFORE - pits.S0, 0.0, lapm)
	if gr < pits.RIN + 60.0: gr = pits.RIN + 60.0
	var d := wrapf(gr - pits.rel(lead), 0.0, lapm)
	return d / maxf(lead.speed, 5.0)

func status() -> String:
	if slowc.has(R.player): return "Too damaged for the pace: kept low, out of the way"
	match phase:
		1: return "Hold position - your car is driven for you"
		2:
			if R.player.pit_req: return "Pits are open - coming in this lap"
			return "Line up behind the pace car · pits open"
		3: return "Pace car in this lap"
		4:
			var lead := _front()
			if lead == null: return "Restart"
			var gr := wrapf(-GREEN_BEFORE - pits.S0, 0.0, lapm)
			if gr < pits.RIN + 60.0: gr = pits.RIN + 60.0
			var d := wrapf(gr - pits.rel(lead), 0.0, lapm)
			return "Restart - green in %d m: be on the gas" % int(d)
	return ""
