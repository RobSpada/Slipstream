class_name Spotter extends Node
## The oval spotter on the radio: "inside", "still there", "clear", three wide, the caution and where the wreck
## is, the restart, laps to go, fuel and pit road. Lines are recorded (Kokoro TTS, Apache-2.0 model) and run
## through a radio band-pass with squelch clicks - audio/spot_*.wav. One voice at a time: a more urgent call
## cuts in, a less urgent one waits a moment and is dropped if it's gone stale.

const PRIO_SIDE := 2
var R: Node
var ply: AudioStreamPlayer
var cur_prio := -1
var queued := ""; var q_prio := -1; var q_age := 0.0
var cool := {}                 # line -> seconds until it may be said again
var later: Array = []          # [seconds, line, prio] delayed calls
# side by side
var side := 0                  # 0 clear · 1 inside · 2 outside · 3 three wide
var cand := 0; var cand_t := 0.0; var side_t := 0.0; var still_said := false; var side_peak := 0
var ep_said := false
var gap_t := 0.0               # since the last side call
# race state we watch for changes
var phase := 0; var laps_cfg := 0; var my_laps := -1; var pos := 0; var pos_new := 0; var pos_t := 0.0
var pit := 0; var fin := false; var said_start := false; var said_green := false; var tyres_said := false
var fuel_said := {}

func _init(race: Node) -> void:
	R = race
	ply = AudioStreamPlayer.new(); ply.bus = "Master"; add_child(ply)
	ply.finished.connect(func(): cur_prio = -1)

func vol() -> float: return float(Save.S.opt.get("spotter", 0.85))

func say(k: String, prio: int = 1, cd: float = 0.0) -> void:
	if vol() <= 0.0 or (Sound.muted and not Q.flag("spotdbg")) or R.ff: return
	if cool.get(k, 0.0) > 0.0: return
	if not Sound.streams.has("spot_" + k): return
	if ply.playing and prio <= cur_prio:
		if prio >= q_prio or q_age > 1.0: queued = k; q_prio = prio; q_age = 0.0
		if cd > 0.0: cool[k] = cd
		return
	if cd > 0.0: cool[k] = cd
	ply.stream = Sound.streams["spot_" + k]
	ply.volume_db = linear_to_db(maxf(0.0001, vol() * 1.7))
	ply.play(); cur_prio = prio
	if k.begins_with("inside") or k.begins_with("outside") or k.begins_with("three"): ep_said = true
	if Q.flag("spotdbg"): print("SPOT %6.1f  %s" % [R.time, k])
	Sound.duck = maxf(Sound.duck, 0.7); Sound.talk = 1.0

func _pick(a: String, b: String) -> String: return a if randf() < 0.5 else b

func tick(dt: float) -> void:
	var P = R.player
	if P == null or R.T.kind != "oval": return
	for k in cool.keys():
		cool[k] -= dt
		if cool[k] <= 0.0: cool.erase(k)
	for i in range(later.size() - 1, -1, -1):
		later[i][0] -= dt
		if later[i][0] <= 0.0: say(later[i][1], later[i][2]); later.remove_at(i)
	if ply.playing: Sound.duck = maxf(Sound.duck, 0.7); Sound.talk = 1.0
	elif queued != "":
		var k := queued; var p := q_prio; queued = ""; q_prio = -1
		if q_age < 1.6: say(k, p)
	q_age += dt
	gap_t += dt
	if R.time < 0.0:
		if not said_start and R.time > -5.5: said_start = true; say("start", 1)
		return
	if not said_green: said_green = true; say("green", 3)
	if P.wrecked:
		# out of it: the radio goes quiet (no "clear high" over a burning car)
		if not fin: fin = true; later.clear(); queued = ""
		return
	if P.finished:
		if not fin:
			fin = true; later.clear(); queued = ""
			say("win" if _place(P) == 1 else "checkered", 4)
		return
	_flags()
	_sides(dt, P)
	_status(dt, P)

func _place(P) -> int:
	return R.order().find(P) + 1

# ---------------- flags: caution, restart, laps to go ----------------
func _flags() -> void:
	var C = R.caution
	if C != null and C.phase != phase:
		var was := phase; phase = C.phase
		later.clear()
		if Q.flag("spotdbg"): print("SPOTPH ", was, "->", phase, " t ", R.time)
		if phase == 1 and was == 0: _caution_call()
		elif phase == 2: say("hold", 2); later.append([6.0, "pits_open", 1])
		elif phase == 3: say("pace_in", 3)
		elif phase == 0 and was != 0: say("green", 3)
	if laps_cfg != 0 and R.cfg.laps > laps_cfg: say("overtime", 3)
	laps_cfg = R.cfg.laps
	var P = R.player
	if P.laps != my_laps:
		my_laps = P.laps
		var left: int = R.cfg.laps - P.laps
		if P.laps >= 1 and (C == null or not C.is_on()):
			if left == 1: say("white", 3)
			elif left == 2: say("two_to_go", 2)

## the yellow: if the crash is in front of you, which way to go round it
func _caution_call() -> void:
	var P = R.player; var T = R.T
	var lapm: float = T.N * T.ds
	var sp: float = R.hud._track_s(P)
	var n := 0; var lat := 0.0
	for c in R.cars:
		if c == P or c.idx < 0: continue
		if not (c.wrecked or c.speed < 8.0): continue
		var dd: float = fposmod(R.hud._track_s(c) - sp, lapm)
		if dd < 20.0 or dd > 450.0: continue
		n += 1; lat += T.lateral_at(c.idx, c.x, c.y) * float(T.turn_sg)   # + toward the inside
	if Q.flag("spotdbg"): print("SPOTWRECK n ", n, " lat ", lat)
	if n == 0: say(_pick("caution", "caution2"), 4); return
	say("wreck_low" if lat / n > 0.0 else "wreck_high", 4)

# ---------------- side by side ----------------
func _sides(dt: float, P) -> void:
	var T = R.T
	var lapm: float = T.N * T.ds
	var sp: float = R.hud._track_s(P)
	var my: float = T.lateral_at(P.idx, P.x, P.y) * float(T.turn_sg)   # + toward the inside
	var ins := []; var outs := []
	var C = R.caution
	if not (C != null and C.phase >= 1) and P.pit == 0 and P.speed > 12.0:
		for c in R.cars:
			if c == P or c.wrecked or c.idx < 0 or c.pit != 0 or c.towed: continue
			var dd: float = R.hud._track_s(c) - sp
			if dd > lapm / 2.0: dd -= lapm
			if dd < -lapm / 2.0: dd += lapm
			# overlapping you (a car is ~4.7 m) - a touch more generous once it's already been called
			var reach := 5.6 if side != 0 else 5.0
			if absf(dd) > reach: continue
			var dl: float = T.lateral_at(c.idx, c.x, c.y) * float(T.turn_sg) - my
			if absf(dl) < 1.2 or absf(dl) > 10.5: continue
			if dl > 0.0: ins.append(dl)
			else: outs.append(-dl)
	var s := 0
	if ins.size() and outs.size(): s = 3
	elif ins.size(): s = 4 if _two_lanes(ins) else 1
	elif outs.size(): s = 5 if _two_lanes(outs) else 2
	# 4/5: three wide with both others on one side (you're on the top / on the bottom)
	if s != cand: cand = s; cand_t = 0.0
	cand_t += dt
	var need := 0.5 if cand == 0 else 0.22
	if cand != side and cand_t >= need:
		var prev := side; side = cand; side_t = 0.0; still_said = false; ep_said = false
		if side == 0:
			if side_peak >= 3: say("clear_all", PRIO_SIDE)
			elif prev != 0: say(_pick("clear", "clear_in" if prev == 1 else ("clear_out" if prev == 2 else "clear")), PRIO_SIDE)
			side_peak = 0
		else:
			side_peak = maxi(side_peak, 3 if side >= 3 else side)
			match side:
				1: say(_pick("inside", "inside2"), PRIO_SIDE)
				2: say(_pick("outside", "outside2"), PRIO_SIDE)
				3: say("three_mid", PRIO_SIDE + 1)
				4: say("three_high", PRIO_SIDE + 1)
				5: say("three_low", PRIO_SIDE + 1)
		gap_t = 0.0
	if side != 0:
		side_t += dt
		if (side == 1 or side == 2) and side_t > 3.2 and not still_said and not ply.playing:
			still_said = true
			if ep_said: say("still_in" if side == 1 else "still_out", 1)
			else: say(_pick("inside", "inside2") if side == 1 else _pick("outside", "outside2"), PRIO_SIDE)

func _two_lanes(a: Array) -> bool:
	return a.max() - a.min() > 2.6

# ---------------- position, fuel, tyres, pit road ----------------
func _status(dt: float, P) -> void:
	var C = R.caution
	var p := _place(P)
	if pos == 0: pos = p
	if p != pos_new: pos_new = p; pos_t = 0.0
	pos_t += dt
	if pos_new != pos and pos_t > 2.5 and side == 0 and not (C != null and C.is_on()):
		var up := pos_new < pos; pos = pos_new
		if pos == 1 and up: say("lead", 1, 20.0)
		elif up and pos <= 20 and cool.get("pos", 0.0) <= 0.0: say("p%d" % pos, 1); cool["pos"] = 9.0
		elif not up and cool.get("lost_pos", 0.0) <= 0.0: say("lost_pos", 1, 25.0)
	var pits = R.pits
	if pits != null and P.pit == 0:
		var fl: float = pits.fuel_laps(P); var left: float = pits.laps_left(P)
		if fl < left + 0.2:
			var key := ""
			if fl < 1.0: key = "fuel_crit"
			elif fl < 1.7: key = "box"
			elif fl < 2.7: key = "fuel"
			if key != "" and not fuel_said.has(key + str(P.laps)):
				fuel_said[key + str(P.laps)] = true; say(key, 2)
	if P.wear > 0.72 and not tyres_said and R.cfg.laps - P.laps > 3: tyres_said = true; say("tyres", 1)
	if P.wear < 0.3: tyres_said = false
	if P.pit != pit:
		if P.pit == 1 and pit == 0: say("pit_speed", 2)
		elif P.pit == 3 and pit == 2: say("pit_go", 2)
		pit = P.pit

## a hit worth a word, or a fender on the tyre (from the player's damage events)
func event(ev: Dictionary) -> void:
	var m: String = ev.get("msg", "")
	if m.begins_with("Fender rubbing"): say("rub", 2, 30.0)
	elif ev.get("lvl", 0) >= 2 and not ev.get("cos", false): say("damage", 2, 20.0)
