class_name AIDriver
extends RefCounted
## AI: follows the K1999 racing line with Stanley-style path tracking (line curvature feed-forward + heading and
## lateral correction), corner speeds from real grip, overtaking, side-by-side spacing and stuck recovery.

var car: Car; var T: Track; var skill: float
var base: float; var offset: float; var want: float
var stuck := 0.0; var rev_t := 0.0; var rev_steer := 0.0; var noise := 0.0; var noise_t := 0.0
var profile := PackedFloat32Array(); var li := -1

func _init(c: Car, t: Track, sk: float) -> void:
	car = c; T = t; skill = sk
	base = (randf() - 0.5) * 0.7; offset = base; want = base
	_build_profile()

func _build_profile() -> void:
	var N := T.N; profile.resize(N)
	# AI corner pace (fraction of the grip limit); lowered so races are winnable
	var f := 0.6 + 0.1 * skill
	for i in N:
		var R := T.lineR[i]; var s := 30.0
		for it in 5: s = minf(95.0, sqrt(f * car.lat_mu(s) * D.G * R))
		profile[i] = s
	var dec := car.lat_mu(15) * D.G * 0.58
	for p in 2:
		for i in range(N - 1, -1, -1):
			var nx := profile[(i + 1) % N]
			profile[i] = minf(profile[i], sqrt(nx * nx + 2.0 * dec * T.ds))

func update(dt: float, cars: Array, race_time: float) -> void:
	var c := car; var N := T.N
	if c.wrecked:
		c.throttle = 0; c.brake = 1; c.steer_in = 0; return
	var sp := c.speed; var i := c.idx
	if rev_t > 0:
		rev_t -= dt; c.reverse = true; c.throttle = 0.7; c.brake = 0; c.steer_in = -rev_steer; return
	c.reverse = false
	var fx := cos(c.hd); var fy := sin(c.hd)
	var along := fx * T.tx[i] + fy * T.ty[i]
	if race_time > 2 and sp < 1.2: stuck += dt
	else: stuck = maxf(0.0, stuck - dt * 0.5)
	if stuck > 1.4 or (along < -0.3 and sp < 5 and race_time > 2):
		stuck = 0; rev_t = 1.4
		rev_steer = 1.0 if (fx * T.ty[i] - fy * T.tx[i]) > 0 else -1.0
		return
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
			if dd > 1: yield_to = true
		if dd > 0 and absf(gap) < 3.0 and dd < bd:
			bd = dd; blocker = { "o": o, "lat": o_lat, "dd": dd }
	if blocker != null and (sp > blocker.o.speed - 1 or blocker.o.wrecked):
		var lim := D.HW - 1.3; var ol: float = blocker.lat
		var side := -1.0 if ol > T.line[i] else 1.0
		var tgt := ol + side * 3.2
		if absf(tgt) > lim: tgt = ol - side * 3.2
		want = clampf(tgt, -lim, lim) - T.line[i]
	else: want = base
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
	var lat := clampf(T.line[li] + offset, -(D.HW - 1.1), D.HW - 1.1)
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
	var vt := profile[(i + 2) % N]
	for wv in c.dmg.wheels:
		if wv.punct:
			vt *= 0.85; break
	vt *= 0.9 + 0.1 * c.steer_mul
	if blocker != null and blocker.dd < 22: vt = minf(vt, blocker.o.speed + maxf(0.0, blocker.dd - 8) * 0.6)
	if yield_to: vt *= 0.97
	var kn := T.lineK[i]; var err_out := -(my_lat - (T.line[i] + offset)) * signf(kn if kn != 0 else 1.0)
	if absf(kn) > 1.0 / 200 and err_out > 0.6: vt *= 1.0 - minf(0.25, (err_out - 0.6) * 0.12)
	if sp < vt:
		c.throttle = 0.3 if absf(beta) > 0.14 else (0.55 if c.slip > 0.6 else 1.0); c.brake = 0
	elif sp > vt + 1.2:
		c.throttle = 0; c.brake = clampf((sp - vt) / 6.0, 0.2, 1)
	else:
		c.throttle = 0.35; c.brake = 0
