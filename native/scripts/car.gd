class_name Car
extends RefCounted
## Car: arcade handling (the wheel sets the turn rate, grip pulls the car back in line), damage model with
## detachable parts, wheels that puncture or come off, aero/driveability effects, and its 3D rig.

const G := 9.81
const RHO := 1.2
const MAX_DENTS := 32
## every car a little slower in a straight line (less power, a touch more drag): about 9% off the top speed,
## so there's time to place the car
const SPEED_K := 0.85
const DRAG_K := 1.15

var spec: Dictionary; var name: String; var is_player := false; var color: String; var up: Dictionary; var num := 1
var mass: float; var L2: float; var W2: float; var a: float; var b: float; var t: float; var r := 0.34; var I: float
var power: float; var grip: float; var brake_max: float; var dfF0: float; var dfR0: float; var dur: float
var dfF: float; var dfR: float; var cdA: float; var power_mul := 1.0; var steer_mul := 1.0
var style: Dictionary = Progress.default_style(); var top_y := 1.3
var in_race := false   # (showroom cars keep every detail)
var hits := 0
var tow := 0.0      # slipstream: 0 = clean air, 1 = tucked right in behind the car ahead
var tow_src = null  # the car whose wake it is in                                # real (non-scuff) impacts, for clean-lap stats
var ai_power := 1.0; var ai_grip := 1.0   # adaptive-difficulty headroom for rivals (always 1 for the player)
var dmg: Dictionary
# state
var x := 0.0; var y := 0.0; var hd := 0.0; var vx := 0.0; var vy := 0.0; var w := 0.0
var px := 0.0; var py := 0.0; var phd := 0.0; var ix := 0.0; var iy := 0.0; var ih := 0.0
var steer_boost := 1.0; var steer_in := 0.0; var throttle := 0.0; var brake := 0.0; var reverse := false; var delta := 0.0
var axL := 0.0; var ayL := 0.0; var speed := 0.0; var fwd_speed := 0.0
var idx := -1; var laps := -1; var prog := 0; var finished := false; var finish_time := 0.0; var wrecked := false; var retired := false
var ghost := false   # rally rival: see-through, never touches another car
var loose := 0.0     # rally: how loose the surface is (0 tarmac .. 1 snow) - the player's car slides more and rotates freely
var bank_gk := 1.0
var bank_T: Track = null   # set on a banked oval: the car is drawn on the tilted surface
var vis_y := 0.0; var vis_up := Vector3.UP
# ---- oval race strategy: fuel and tyres (only when Race switches them on: oval races, not trials)
var strat := false
var fuel := 1.0          # tank, 0..1 (a full tank is FUEL_LAPS laps flat out on your own; drafting stretches it)
var wear := 0.0          # tyres, 0 fresh .. 1 finished
var towed := false      # a wreck taken away under caution (gone from the track)
var pit_ahead := 1e9     # metres to the pit entry while coming in to pit (else huge)
var fuel_rate := 0.0     # tank per metre at full throttle (set from the lap length)
var wear_rate := 0.0     # wear per metre at a normal cornering load
var pit := 0             # 0 racing, 1 on pit road heading for the box, 2 stopped in the box, 3 leaving
var pit_req := false     # will come in next time past the pit entry
var pit_svc := "4"       # what the crew does: "4" four tyres + fuel, "2" two tyres + fuel, "f" fuel only
var pit_t := 0.0; var pit_need := 0.0   # time in the box so far, and how long this stop takes
static var req_hits := 0
static var pit_hits := 0   # (tests: knocks taken by cars on, or heading for, pit road)
var pit_rad := false   # this stop includes patching the radiator
var pit_wait := false   # coming in to pit, but a car's turning in alongside: lift and drop in behind it
var pit_pen := 0.0; var pit_drift := 0.0; var pit_hot := 0.0; var pit_lined := false; var pit_aim := 0.0; var pit_stop_err := 0.0
var pit_note := ""; var pit_note_c := 0; var pit_note_t := -99.0   # how the way in / the stop went (for the HUD)
var pit_fuel_to := 1.0   # fill up to
var pit_box := 0.0       # where this car's box is, metres past the pit entry
var pit_lap := -9        # the lap it last decided about pitting on (AI)
const FUEL_LAPS := 6.6
## grip left in the tyres: fresh 1.0, worn out about 0.84
func tyre_grip() -> float:
	return (1.0 - 0.16 * pow(wear, 1.25) if strat else 1.0) * tyre_tf()

# ---------- tyre temperature: cold rubber has no grip, it comes in as it heats, and cooks if you slide it ----------
var tyre_t := 60.0      # deg C (one figure for the set)
var brake_t := 80.0     # deg C: hard braking heats the discs; above ~650 they fade
const TYRE_OK := Vector2(82.0, 104.0)
func tyre_tf() -> float:
	var t := tyre_t + tyre_wet_off()   # (wet-weather rubber works cooler)
	if t < TYRE_OK.x: return lerpf(0.88, 1.0, clampf((t - 30.0) / (TYRE_OK.x - 30.0), 0.0, 1.0))
	if t > TYRE_OK.y: return lerpf(1.0, 0.9, clampf((t - TYRE_OK.y) / 26.0, 0.0, 1.0))
	return 1.0
func tyre_wet_off() -> float: return 30.0 if weather_grip < 0.9 else 0.0

# ---------- the setup (garage): gearing, downforce, brake bias, tyre pressures ----------
var setup := { "gear": 0.5, "aero": 0.5, "bias": 0.55, "press": 0.5 }
var v_limit := 999.0    # the rev limiter in top gear (short gears hit it sooner)
var cd_set := 1.0

# ---------- engine temperature: a holed radiator loses coolant; with it gone the engine cooks ----------
var eng_t := 90.0       # deg C
var steam := 0.0        # 0..1 how much steam is coming off it (for the effects)
## oil dropped on the track by a car with a broken engine: everyone loses grip on it (x, y, radius, until)
static var oil: Array = []
var lite := false      # off camera this frame: render() only moves it
var lost := false      # oval: out of control - sliding and rotating freely until it stops or is caught
var crisp := false     # oval: rivals get the player's planted handling too, so a pack can hold its lanes
var catch_k := 0.0   # oval: the share of aero_k that's the pack's long wake pulling a dropped car back up
var run_hold := 0.0  # oval: making a run (pulled out of a line to pass) - the speed it built carries longer
var yielding := false # oval: lapped or crippled, getting out of the way at the bottom of the track
var lane_tgt := 999.0 # oval: the lateral position this car is heading for (so others see a lane change coming)
var draft_k := 1.0    # how much drag the draft takes off (road: a big slingshot)
var tow_pull := 1.0   # road: the tow also pulls you along; on an oval the draft is just less drag
var oval_aero := false  # an oval: drag is set by the pack (aero_k), not the road tow
var aero_k := 0.0
var lat_now := 0.0      # lateral offset from the centre line, updated once per step       # share of drag saved by the draft, the push and the train you're in
var train_n := 1; var train_head: Car = null
var push_k := 0.0     # a car tucked up right behind cleans up the air off the back: less drag for the lead car
var aero_brake := 0.0 # closing fast on the car ahead in the same lane, its wake holds you off (m/s²)   # oval banking: extra cornering grip where the turn is banked (1 = flat)
var events: Array = []; var slip := 0.0; var scrape := 0.0; var surf_mu := 1.0; var weather_grip := 1.0; var spin_t := 0.0
var wall_hits := 0; var lights_on := false; var night := false; var dark := 1.0
var wheels: Array = []
var impN := 0
# visuals
var root: Node3D; var body: Node3D; var model: Dictionary
var mats: Array[ShaderMaterial] = []; var mat_wheels: ShaderMaterial; var mat_body: ShaderMaterial; var mat_decal: ShaderMaterial; var mat_banner: ShaderMaterial
var part_nodes := {}; var lamp_mats := {}; var wheel_nodes: Array = []; var mech: MeshInstance3D
var rig := {}; var spot: Array = []; var spot_i := 0.0; var tilt := Vector3.ZERO
var collider: AnimatableBody3D

static func fresh_damage() -> Dictionary:
	var wh := []
	for i in 4: wh.append({ "hp": 1.0, "punct": false, "off": false, "toe": 0.0 })
	return { "zone": { "f": 0.0, "r": 0.0, "l": 0.0, "rt": 0.0 }, "engine": 1.0, "steer": 1.0,
		"parts": { "bumperF": 1.0, "bumperR": 1.0, "bonnet": 1.0, "spoiler": 1.0, "mirrorL": 1.0, "mirrorR": 1.0, "lightFL": 1.0, "lightFR": 1.0, "lightRL": 1.0, "lightRR": 1.0, "glass": 1.0 },
		"wheels": wh, "dents": [] }

static func summary(d: Dictionary) -> Dictionary:
	var z: Dictionary = d.zone; var bd: float = (z.f + z.r + z.l + z.rt) / 4.0
	var wh := 0.0
	for wv in d.wheels: wh += (1.0 if wv.off else (0.6 if wv.punct else (1.0 - wv.hp) * 0.5)) + minf(absf(wv.toe) * 4.0, 0.4)
	return { "body": clampf(bd, 0, 1), "wheel": clampf(wh / 4.0, 0, 1), "mech": clampf(1.0 - (d.engine * 0.75 + d.steer * 0.25), 0, 1) }

func _init(sp: Dictionary, o: Dictionary) -> void:
	spec = sp; name = o.get("name", "Car"); is_player = o.get("isPlayer", false); color = o.get("color", "C80ADC"); num = o.get("num", 1)
	in_race = o.has("num")
	up = o.get("up", {})
	if o.get("style") is Dictionary:
		for k in o.style: style[k] = o.style[k]
	mass = sp.mass; L2 = sp.len / 2.0; W2 = sp.wid / 2.0
	a = sp.wb * 0.53; b = sp.wb * 0.47; t = W2 + 0.012
	I = mass * (sp.len * sp.len + sp.wid * sp.wid) / 12.0 * 1.1
	power = sp.power * 1000.0 * SPEED_K * (1.0 + 0.12 * up.get("engine", 0))
	grip = sp.grip * (1.0 + 0.05 * up.get("tyres", 0))
	brake_max = mass * G * 1.05 * (1.0 + 0.12 * up.get("brakes", 0))
	dfF0 = sp.dfF * (1.0 + 0.3 * up.get("aero", 0)); dfR0 = sp.dfR * (1.0 + 0.3 * up.get("aero", 0))
	dur = sp.dur * (1.0 + 0.15 * up.get("chassis", 0))
	if o.get("setup") is Dictionary:
		for k in o.setup: setup[k] = float(o.setup[k])
	var aero_s: float = setup.aero
	dfF0 *= 0.6 + 0.8 * aero_s; dfR0 *= 0.6 + 0.8 * aero_s; cd_set = 0.92 + 0.16 * aero_s
	grip *= 1.0 + 0.04 * (0.5 - setup.press) * 2.0
	dmg = o.dmg.duplicate(true) if o.get("dmg") else fresh_damage()
	if not dmg.has("cool"): dmg.cool = 1.0
	if not dmg.has("dents"): dmg.dents = []
	if not sp.spoiler: dmg.parts.spoiler = 0.0
	var dr: String = sp.drive
	for wd in [[a, -t, true], [a, t, true], [-b, -t, false], [-b, t, false]]:
		var front: bool = wd[2]
		var drive: float = (0.2 if front else 0.3) if dr == "A" else ((0.5 if front else 0.0) if dr == "F" else (0.0 if front else 0.5))
		wheels.append({ "px": wd[0], "py": wd[1], "front": front, "drive": drive, "spin": 0.0, "slip": 0.0, "wx": 0.0, "wy": 0.0, "grass": false, "gravel": false, "last_skid": null, "rib": null, "skid_on": false })
	recompute()
	# the rev limiter: long gears run on further (a draft line goes well past a lone car's top speed)
	v_limit = top_speed() * (1.25 + 0.12 * (setup.gear - 0.5) * 2.0)

# ---------- derived effects of damage ----------
func recompute() -> void:
	var d := dmg; var p: Dictionary = d.parts; var s := summary(d)
	power_mul = pow(clampf(d.engine, 0, 1), 0.7)
	var bonnet_up: bool = p.bonnet > 0 and p.bonnet < 0.5
	cdA = spec.cdA * DRAG_K * cd_set * (1.0 + 0.45 * s.body) + (0.2 if bonnet_up else 0.0) + (0.05 if p.bumperF <= 0 else 0.0) + (0.03 if p.bumperR <= 0 else 0.0) + (0.04 if p.glass < 0.3 else 0.0)
	dfF = dfF0 * ((0.6 if p.bumperF < 0.5 else 1.0) if p.bumperF > 0 else 0.3) * (0.5 if bonnet_up else 1.0) * (1.0 - 0.4 * d.zone.f)
	dfR = dfR0 * ((0.5 if p.spoiler < 0.5 else 1.0) if p.spoiler > 0 else 0.2) * (1.0 - 0.4 * d.zone.r) if spec.spoiler else dfR0
	steer_mul = 0.55 + 0.45 * clampf(d.steer, 0, 1)
	var off := 0
	for wv in d.wheels: if wv.off: off += 1
	var was := wrecked
	wrecked = d.engine <= 0 or off >= 2
	if wrecked and not was: events.append({ "msg": "Engine destroyed — car wrecked" if d.engine <= 0 else "Too many wheels lost — car wrecked", "lvl": 3 })

# ---------- handling ----------
func lat_mu(spd: float) -> float:
	var df := 0.5 * RHO * spd * spd * (dfF + dfR) / (mass * G)
	var punct := 0; var off := 0
	for wv in dmg.wheels:
		if wv.off: off += 1
		elif wv.punct: punct += 1
	return grip * 1.18 * (1.0 + df) * (1.0 - 0.12 * punct - 0.25 * off) * surf_mu * weather_grip * ai_grip * tyre_grip()

## flat-out speed on the level with no draft (engine power against drag and rolling resistance)
static var cz_ref = null
func R_green_t() -> float: return cz_ref.green_t if cz_ref != null else -1.0

func lane_drag(T: Track) -> float:
	if T == null or idx < 0 or T.kind != "oval": return 1.0
	return pow(clampf(1.0 - T.curv_s(idx) * lat_now, 0.85, 1.15), -3.0)

func top_speed() -> float:
	var v := 40.0
	for it in 30:
		var drive := power * 0.85 * power_mul * ai_power / maxf(v, 3.0)
		var res := 0.5 * RHO * cdA * v * v + mass * G * 0.015
		v = clampf(v + (drive - res) / maxf(1.0, mass) * 2.0, 10.0, 120.0)
	return v

func max_yaw(spd: float) -> float:
	var geo: float = spd * tan(spec.maxSteer * steer_mul * steer_boost) / spec.wb
	# the player's car turns at what its tyres can hold (plus a little), so it carves instead of stepping out;
	# rivals keep their old, looser limit (their pace tables were calibrated on it)
	var over := (1.65 + 0.4 * loose) if (is_player or crisp) else 1.75
	return minf(geo, lat_mu(spd) * bank_gk * G / maxf(spd, 1.0) * over * (1.0 + (steer_boost - 1.0) * 0.6))

func step(dt: float, T: Track) -> void:
	var ph := is_player or crisp   # the planted, quick-answering handling (the player; everyone on an oval)
	var c := cos(hd); var s := sin(hd)
	var lvx := vx * c + vy * s; var lvy := -vx * s + vy * c
	var spd := sqrt(lvx * lvx + lvy * lvy)
	speed = spd; fwd_speed = lvx
	var grass := 0; var gravel := 0; var kerbs := 0
	var kerb_here: bool = T != null and idx >= 0 and T.kind == "road" and absf(T.curv[idx]) >= 1.0 / 75
	for W in wheels:
		W.wx = x + c * W.px - s * W.py; W.wy = y + s * W.px + c * W.py
		W.grass = false; W.gravel = false
		if T != null and idx >= 0 and pit == 0:   # (pit road is paved)
			var la := T.lateral_at(idx, W.wx, W.wy); var al := absf(la)
			if al > T.hw + 0.4:
				var g0 := T.gravel_from(idx, signf(la))
				if g0 > 0 and al >= g0 and al <= T.gravel_to(idx, signf(la)): W.gravel = true; gravel += 1
				else: W.grass = true; grass += 1
			elif kerb_here and al > T.hw - 0.1: kerbs += 1
	# kerbs: a bumpy, ridged surface - a wheel on one has a little less grip, and the ridges jolt the car
	if kerbs > 0 and spd > 8.0:
		var jolt := randf_range(-1.0, 1.0) * kerbs * 0.35 * minf(spd / 30.0, 1.5) * dt * 60.0 * 0.02
		vx += -s * jolt; vy += c * jolt
		w += randf_range(-1.0, 1.0) * kerbs * 0.012 * minf(spd / 30.0, 1.5)
	# grass costs grip; gravel costs grip and bogs the car down hard
	surf_mu = 1.0 - (0.35 - 0.2 * loose) * grass / 4.0 - 0.45 * gravel / 4.0 - 0.04 * kerbs / 4.0   # (on a stage the verge is loose too, not much worse)
	# oil down on the line: wheels on it have half their grip
	if not oil.is_empty() and pit == 0:
		var oiled := 0
		for W in wheels:
			for o in oil:
				var ov: Vector4 = o
				if absf(W.wx - ov.x) < ov.z and absf(W.wy - ov.y) < ov.z and Vector2(W.wx - ov.x, W.wy - ov.y).length_squared() < ov.z * ov.z:
					oiled += 1; break
		surf_mu *= 1.0 - 0.5 * oiled / 4.0
	bank_gk = T.gk_at(idx, lat_now) if T != null and idx >= 0 else 1.0
	# in a draft line through a turn the car's carried along by the pack's air: a little more speed holds
	if oval_aero: bank_gk *= 1.0 + 0.45 * aero_k
	if oval_aero and _lost_step(dt, T, spd, lvx, lvy): return
	var thr := throttle; var brk := brake
	if wrecked:
		thr = 0.0; brk = maxf(brk, 0.15)
	var mu := lat_mu(spd) * bank_gk
	var Fmax := mass * G * 0.85
	var Feng: float
	if reverse: Feng = 0.0 if lvx < -9 else -thr * Fmax * 0.4 * power_mul
	else: Feng = thr * minf(Fmax * ai_grip, power * 0.85 * power_mul * ai_power / maxf(spd, 3.0))
	if dmg.engine < 0.35 and not reverse and randf() < (0.35 - dmg.engine) * 0.25: Feng *= 0.2
	# gearing: short gears pull harder out of the corners and run out of revs sooner; long ones the other way
	var gs: float = (setup.gear - 0.5) * 2.0
	Feng *= lerpf(1.0 - 0.08 * gs, 1.0 + 0.03 * gs, smoothstep(12.0, 40.0, spd))
	if spd > v_limit and Feng > 0.0: Feng *= clampf(1.0 - (spd - v_limit) * 0.5, 0.0, 1.0)
	# an engine that's cooking pulls less (and the limp-home map cuts in past 125)
	if eng_t > 112.0 and not reverse: Feng *= lerpf(1.0, 0.55, clampf((eng_t - 112.0) / 25.0, 0.0, 1.0))
	if strat:
		# a full tank weighs a little (a few per cent of the pull); nearly dry the engine starts to cough; dry, it stops
		Feng *= 1.0 - 0.035 * fuel
		if fuel <= 0.0: Feng *= 0.18   # (running on fumes: enough to limp round to pit road)
		elif fuel < 0.025 and randf() < 0.25: Feng *= 0.15
		# burn: more on the throttle, much less tucked up in a draft line
		var dist := spd * dt * (0.0 if finished else 1.0)   # (the cool-down lap is on the house)
		fuel = maxf(0.0, fuel - dist * fuel_rate * (0.22 + 0.78 * thr) * (1.0 - 0.45 * clampf(aero_k / 0.46, 0.0, 1.0)))
		# tyres: cornering load wears them, sliding wears them a lot
		var lat_load := clampf(absf(lvx * w) / maxf(mu * G, 1.0), 0.0, 1.5)
		var slide := clampf(absf(lvy) / maxf(spd, 5.0), 0.0, 1.0)
		wear = minf(1.0, wear + dist * wear_rate * (0.35 + 0.9 * lat_load + 6.0 * slide + 0.3 * brk))
	_damage_tick(dt, spd)
	_thermal(dt, spd, thr, brk, lvy, mu)
	var offW := 0; var punW := 0
	for wv in dmg.wheels:
		if wv.off: offW += 1
		elif wv.punct: punW += 1
	var roll := mass * G * (0.015 + 0.05 * grass / 4.0 + 0.42 * gravel / 4.0 + 0.03 * punW + 0.25 * offW)
	# ABS-style braking: a hard stop with steering intact. The wheels only lock when you stamp on the brake while
	# steering at (nearly) full lock - then the car slides: less steering, less side grip, a little less stopping.
	# (the player's car never locks up: braking into a corner while steering must still turn the car)
	var locked := brk > 0.85 and absf(steer_in) > 0.85 and spd > 12 and not reverse and not ph
	# brake bias: the stopping power's best near 55% front; the further off, the less of the grip it uses
	var bias: float = setup.bias
	var Fb := brk * brake_max * (0.88 if locked else 1.0) * (1.0 - 0.35 * pow(bias - 0.55, 2.0) * 4.0) * brake_fade()
	# a damaged corner brakes less: the car pulls toward the side that still brakes
	var bpull := 0.0
	if brk > 0.05 and spd > 4.0:
		for i2 in 4:
			var Dw2: Dictionary = dmg.wheels[i2]; var W2d: Dictionary = wheels[i2]
			var eff: float = 0.0 if Dw2.off else (0.55 if Dw2.punct else lerpf(0.6, 1.0, Dw2.hp))
			bpull += (1.0 - eff) * (1.0 if W2d.py > 0 else -1.0) * (1.0 if W2d.front else 0.6)
	# slipstream: in the wake of the car ahead drag falls away and the hole in the air pulls you along
	# engine braking: lifting off the gas slows the car noticeably (more at speed), not just a long coast
	var ebrake := 0.0
	if not reverse and thr < 0.05 and brk < 0.05 and not wrecked: ebrake = mass * G * (0.05 + 0.07 * clampf(absf(lvx) / 40.0, 0, 1))
	# slipstream: in the wake of the car ahead drag falls away and the hole in the air pulls you along - but only
	# while you are on the gas (coasting in a tow still slows you down)
	var tw := tow * clampf(thr * 1.5, 0.0, 1.0)
	var dragk := (1.0 - aero_k) if oval_aero else (1.0 - minf(0.85, 0.6 * tw * draft_k + 0.07 * push_k))
	# (an oval's high line is longer round the bends but carries more speed through them - the banking and the
	# wider arc: the bottom is still the shortest way, but not by so much that a run up top can never get by)
	if oval_aero: dragk *= lane_drag(T)
	var Fx := Feng - signf(lvx) * (Fb + roll + ebrake) * clampf(absf(lvx) / 0.6, 0, 1) - 0.5 * RHO * cdA * dragk * lvx * absf(lvx)
	if tw > 0 and lvx > 0: Fx += tw * tow_pull * mass * G * 0.09 * clampf((lvx - 12.0) / 15.0, 0.0, 1.0)
	if aero_brake > 0.0 and lvx > 5.0: Fx -= mass * aero_brake
	var axMax := mu * G * (0.75 if (Feng != 0 and Fb == 0) else 1.05)
	var ax := clampf(Fx / mass, -axMax, axMax)
	lvx += ax * dt
	var max_steer: float = spec.maxSteer * steer_mul * steer_boost
	var rate := 8.0 * dt
	delta += clampf(clampf(steer_in, -1, 1) * max_steer / (1.0 + spd / 40.0) - delta, -rate, rate)
	var wT := clampf(steer_in, -1, 1) * max_yaw(spd) * (1.0 if lvx >= 0 else -1.0)
	var pull := 0.0
	for i in 4:
		var Dw: Dictionary = dmg.wheels[i]; var W: Dictionary = wheels[i]; var sd := 1.0 if W.py > 0 else -1.0
		pull += Dw.toe * (1.2 if W.front else 0.6)
		if Dw.off: pull += sd * 0.16
		elif Dw.punct: pull += sd * 0.06
	wT += pull * minf(spd, 30.0) / 30.0 * (1.0 if lvx >= 0 else -1.0)
	# power slides: rivals slide whenever they steer hard on the throttle; the player's car only steps out at full
	# lock, and less (a stable car that does what the thumb asks)
	var drifting: bool
	if ph: drifting = absf(steer_in) > lerpf(0.96, 0.72, loose) and spd > 16 and thr > 0.5 and not reverse
	else: drifting = absf(steer_in) > 0.7 and spd > 14 and thr > 0.4 and not reverse
	if drifting: wT *= (1.03 + 0.12 * loose) if ph else 1.3
	# the player rotates the car with the pedals: braking into a corner tucks the nose in, a little
	if is_player and brk > 0.05 and spd > 12 and lvx > 0: wT *= 1.0 + 0.12 * brk
	# weight transfer: on the brakes the nose goes down and the front bites (the car turns in more - more so with
	# the bias toward the rear); on the throttle the weight goes back and the nose pushes a little
	var wtr := clampf(-axL / G, -0.6, 1.0)
	if spd > 10.0 and lvx > 0.0:
		if wtr > 0.0: wT *= 1.0 + 0.1 * wtr * (1.0 + (0.55 - bias) * 2.5)
		else: wT *= 1.0 + 0.06 * wtr
		wT -= bpull * brk * 0.35 * minf(spd, 30.0) / 30.0
	if locked: wT *= 0.35
	# on an oval, too fast for the turn: past a point the slide doesn't just drift you up the track, the rear lets go
	if oval_aero and spd > 30.0 and absf(lvy) > maxf(6.5, 0.2 * spd) and spin_t <= 0.0:
		spin_t = 0.45; w += signf(w) * 0.25
		if Q.flag("logcontact"): print("BREAKAWAY %s spd %.0f lvy %.1f" % [name, spd * 3.6, lvy])
	spin_t -= dt
	var spinning := spin_t > 0
	# the player's car answers the wheel quicker (about 55 ms to settle instead of 90): the delay between thumb and
	# car is what makes steering feel heavy and laggy on a touch screen
	w += (wT - w) * minf(1.0, dt * ((2.8 if oval_aero else 1.2) if spinning else (18.0 if ph else 11.0)))
	# on a loose stage the tyres take longer to bite: the car hangs in a slide you steer with the throttle
	var grip_rate := (3.0 if oval_aero else 1.0) if spinning else ((lerpf(6.5, 3.0, loose) if ph else 1.7) if drifting else (2.2 if locked else (lerpf(12.0, 5.5, loose) if ph else 6.0)))
	var dvy := -lvy * (1.0 - exp(-grip_rate * dt))
	# side grip: the player's tyres hold a little more, so the car goes where it's pointed instead of washing wide
	var lim := mu * G * dt * (lerpf(1.8, 1.45, loose) if ph else 1.1)
	# the friction circle: a tyre stopping hard has less left for cornering (brake in a straight line, mostly)
	lim *= 1.0 - 0.18 * pow(clampf(absf(axL) / maxf(mu * G, 1.0), 0.0, 1.0), 2.0)
	dvy = clampf(dvy, -lim, lim)
	lvy += dvy
	var scr := 0.0
	if offW > 0:
		scr = spd; lvx *= 1.0 - 0.4 * dt * offW
	# a slide scrubs speed - much less for the player, so a twitch doesn't kill the run
	if spd > 5: lvx *= 1.0 - (0.04 if ph else 0.12) * minf(1.0, absf(lvy) / spd) * dt * 3.0
	if punW > 0 and spd > 8: scr = maxf(scr, spd * 0.3)
	vx = lvx * c - lvy * s; vy = lvx * s + lvy * c
	x += vx * dt; y += vy * dt; hd += w * dt
	axL = ax; ayL = lvx * w
	var side: float = absf(lvy); var sl := minf(1.0, (side - 1.4) / 4.0) if side > 1.4 else 0.0
	var lock := 0.75 if locked else 0.0
	for i in 4:
		var W: Dictionary = wheels[i]; var Dw: Dictionary = dmg.wheels[i]
		W.spin += lvx / r * dt
		W.slip = (1.0 if spd > 2 else 0.0) if Dw.off else maxf(maxf(sl * 0.7 if W.front else sl, lock), 0.5 if (Dw.punct and spd > 8) else 0.0)
	slip = maxf(sl, lock); scrape = scr

## Out of control on an oval (a hooked rear corner, a big knock, a slide past saving): the tyres are sliding, so
## the car keeps going where it was going (up the banking, toward the wall) while it rotates freely. Sliding
## friction slows it along its path, the air turns it round to travel tail-first (a car on its own momentum is
## stable backwards, not forwards: that's what carries a spin past 90 degrees and round), and as it slows the
## banking pulls it back down the track. It's over when the car's nearly stopped or it's pointing where it's
## going with the rotation gone.
func _lost_step(dt: float, T: Track, spd: float, lvx: float, lvy: float) -> bool:
	var beta := atan2(lvy, lvx)   # heading relative to travel: 0 straight, +-PI going backwards
	if not lost:
		if spin_t <= 0.0 or spd < 12.0: return false
		# a knock that only nudged it stays a wobble; a real twist or slide gets away from the driver
		if absf(w) < 1.7 and absf(beta) < 0.5: return false
		lost = true
	# the tyres catch it if it's still nearly pointing where it's going and the rotation is small
	if spd < 5.0 or (absf(beta) < 0.4 and absf(w) < 0.9):
		lost = false; spin_t = 0.0
		return false
	spin_t = maxf(spin_t, 0.05)   # (everyone else sees a spinning car)
	var base_mu: float = grip * 1.18 * surf_mu * weather_grip
	var vv := Vector2(vx, vy)
	var c0 := cos(hd); var s0 := sin(hd)
	var fwd := Vector2(c0, s0); var side := Vector2(-s0, c0)
	var vf := vv.dot(fwd); var vl := vv.dot(side)
	var lock := clampf(brake * 1.4, 0.0, 1.0)
	var dec := 0.0
	if lock > 0.5:
		# brakes locked: the whole car skates, against the direction of travel
		# (sideways the tyres scrub hard, over a g; travelling backwards or forwards they skate more)
		dec = base_mu * G * (0.45 + 0.55 * absf(sin(beta)))
		var nv := maxf(0.0, spd - dec * dt)
		vv = vv.normalized() * nv if spd > 0.01 else Vector2.ZERO
	else:
		# wheels rolling: the tyres scrub the sideways speed off, the car keeps running along where it's pointing -
		# so it can be caught (the throttle helps once it's pointing roughly the right way)
		var lat_dec := base_mu * G * 0.85
		vl = move_toward(vl, 0.0, lat_dec * dt)
		var roll := G * (0.06 + 0.6 * lock) * signf(vf)
		vf -= roll * dt if absf(vf) > absf(roll * dt) else vf
		if throttle > 0.05 and absf(beta) < 1.6:
			vf += throttle * clampf(power * power_mul * 0.85 / (mass * maxf(absf(vf), 5.0)), 0.0, base_mu * G * 0.5) * dt
		vv = fwd * vf + side * vl
		dec = lat_dec * absf(sin(beta))
	# the banking: with the grip gone, the slope pulls the car back toward the bottom of the track
	if T != null and idx >= 0 and T.kind == "oval":
		var b: float = T.bank[idx]
		var inward := Vector2(T.nx[idx], T.ny[idx]) * float(T.turn_sg)
		vv += inward * G * sin(b) * 0.55 * dt
	vx = vv.x; vy = vv.y
	# rotation: the air turns it to travel tail-first, tyre scrub slowly takes the spin out
	var aero := 0.0006 * spd * spd
	w -= aero * sin(beta) * dt   # (heading relative to travel is -beta: the push is toward tail-first)
	# the tyres fight the rotation, hardest while the car's still only a little out of line
	w *= exp(-(2.4 if absf(beta) < 0.7 else 0.9) * dt)
	# the wheel still counts: steering into the slide (or against the spin) turns the car - the front tyres bite
	# while they're still leading, weaker and the other way round going backwards. Rivals catch it too, less well.
	var st := steer_in
	if not is_player: st = clampf(beta * 1.1 - w * 0.25, -1.0, 1.0) * (0.35 if absf(beta) < 1.2 else 0.0)
	var bite := cos(beta) * clampf(spd / 22.0, 0.15, 1.0) * (1.0 - 0.7 * lock)
	w += st * 4.2 * bite * dt
	# rolling (not locked) and still mostly pointing the right way: the rear tyres pull the heading back toward travel
	if absf(beta) < 1.3: w += 0.7 * sin(beta) * (1.0 - lock) * clampf(spd / 20.0, 0.0, 1.0) * dt
	w = clampf(w, -6.0, 6.0)
	x += vx * dt; y += vy * dt; hd += w * dt
	var c := cos(hd); var s := sin(hd)
	axL = -dec; ayL = 0.0
	for i in 4:
		var W: Dictionary = wheels[i]
		W.spin += (vx * c + vy * s) / r * dt
		W.slip = 1.0 if spd > 4.0 else 0.0
	slip = 1.0 if spd > 4.0 else 0.0; scrape = 0.0
	return true

func to_local(qx: float, qy: float) -> Vector2:
	var c := cos(hd); var s := sin(hd); var dx := qx - x; var dy := qy - y
	return Vector2(dx * c + dy * s, -dx * s + dy * c)

func dir_local(dx: float, dy: float) -> Vector2:
	var c := cos(hd); var s := sin(hd)
	return Vector2(dx * c + dy * s, -dx * s + dy * c)

func corners() -> Array:
	var c := cos(hd); var s := sin(hd); var o := []
	for q in [[L2, W2], [L2, -W2], [-L2, -W2], [-L2, W2]]:
		o.append(Vector2(x + c * q[0] - s * q[1], y + s * q[0] + c * q[1]))
	return o

# ---------- damage ----------
func impact(wx: float, wy: float, fdx: float, fdy: float, spd: float, kind: String) -> void:
	var _ti := Q.t()
	_impact(wx, wy, fdx, fdy, spd, kind)
	Q.add("impact", _ti)

func _impact(wx: float, wy: float, fdx: float, fdy: float, spd: float, kind: String) -> void:
	if spd < 0.6: return
	if spd > 3: spin_t = maxf(spin_t, minf(1.0, spd * 0.06))
	var lp := to_local(wx, wy); var lx := lp.x; var ly := lp.y
	var dl := dir_local(fdx, fdy)
	# Gentler damage: contacts under ~2 m/s (7 km/h) only scuff the paint, and each hit does ~40% of the old damage.
	if spd < 1.6:
		scuff(wx, wy, clampf(spd * 0.15, 0.05, 0.3)); return
	hits += 1
	if pit != 0: pit_hits += 1
	elif pit_req: req_hits += 1
	var sev: float = maxf(0.0, spd - 1.6) / dur
	var amt := 0.0062 * pow(sev, 1.5)
	var d := dmg; var P: Dictionary = d.parts
	var wf: float = maxf(0.0, lx / L2); var wr: float = maxf(0.0, -lx / L2); var wrt: float = maxf(0.0, ly / W2); var wl: float = maxf(0.0, -ly / W2)
	var sw := wf + wr + wrt + wl
	if sw == 0: sw = 1.0
	d.zone.f = minf(1.0, d.zone.f + amt * wf / sw); d.zone.r = minf(1.0, d.zone.r + amt * wr / sw)
	d.zone.rt = minf(1.0, d.zone.rt + amt * wrt / sw); d.zone.l = minf(1.0, d.zone.l + amt * wl / sw)
	var e0: float = d.engine
	d.engine = maxf(0.0, d.engine - amt * 1.15 * pow(wf / sw, 1.3) - (amt * 0.15 if amt > 0.45 else 0.0))
	if e0 > 0.6 and d.engine <= 0.6: events.append({ "msg": "Radiator damaged — engine losing power", "lvl": 2 })
	if e0 > 0.3 and d.engine <= 0.3 and d.engine > 0: events.append({ "msg": "Engine overheating!", "lvl": 3 })
	var s0: float = d.steer
	d.steer = maxf(0.0, d.steer - amt * 0.6 * (wf / sw) * (1.4 if absf(ly) > W2 * 0.4 else 0.6))
	if s0 > 0.6 and d.steer <= 0.6: events.append({ "msg": "Steering rack bent", "lvl": 2 })
	var defs := part_defs()
	for k in defs:
		if P[k] <= 0: continue
		var pd: Dictionary = defs[k]; var dist := Vector2(lx - pd.x, ly - pd.z).length(); var R: float = pd.r + minf(amt * 1.5, 0.8)
		if dist > R: continue
		var h0: float = P[k]
		P[k] = maxf(0.0, P[k] - amt * pd.weak * (1.0 - dist / R * 0.6) - (0.08 if (sev > 3 and pd.weak > 6) else 0.0))
		if P[k] <= 0:
			detach_part(k); events.append({ "msg": D.PART_LABELS[k] + (" smashed" if k.begins_with("light") else " torn off"), "lvl": 2, "cos": true })
		elif h0 >= 0.5 and P[k] < 0.5:
			events.append({ "msg": D.PART_LABELS[k] + (" popped open" if k == "bonnet" else (" cracked" if k.begins_with("light") else " hanging loose")), "lvl": 1, "cos": true })
	if amt > 0.1 and (wf > 0.45 or kind == "roll"):
		var g0: float = P.glass; P.glass = maxf(0.0, P.glass - amt * 0.9)
		if g0 > 0.75 and P.glass <= 0.75:
			events.append({ "msg": "Windscreen cracked", "lvl": 1, "cos": true }); Sound.glass(self)
		if g0 > 0.12 and P.glass <= 0.12:
			events.append({ "msg": "Windscreen shattered", "lvl": 2, "cos": true }); Sound.glass(self)
			if Fx.i: Fx.i.shards(self, a - 0.6, 0.0, 26)
	if amt > 0.2 and Fx.i: Fx.i.shards(self, lx, ly, mini(18, int(amt * 20)))
	for i in 4:
		var Dw: Dictionary = d.wheels[i]
		if Dw.off: continue
		var W: Dictionary = wheels[i]
		var dist := Vector2(lx - W.px, ly - W.py).length()
		if dist > 1.05: continue
		var f := 1.0 - dist / 1.05; var hit := amt * 2.4 * f
		Dw.hp = maxf(0.0, Dw.hp - hit)
		Dw.toe = clampf(Dw.toe + signf(dl.y if dl.y != 0 else 1.0) * (1.0 if W.front else -1.0) * amt * 0.09 * f, -0.12, 0.12)
		if not Dw.punct and ((hit > 0.08 and randf() < hit * 1.4) or Dw.hp < 0.45):
			Dw.punct = true; Sound.pop(self); events.append({ "msg": "Puncture — " + D.WHEEL_NAMES[i] + " tyre", "lvl": 2 })
		if Dw.hp <= 0.12 or hit > 0.6:
			Dw.off = true; Dw.punct = true; detach_wheel(i); Sound.clank(self)
			events.append({ "msg": "Lost the " + D.WHEEL_NAMES[i] + " wheel!", "lvl": 3 })
		elif absf(Dw.toe) > 0.03 and hit > 0.03:
			events.append({ "msg": "Suspension bent — car pulling", "lvl": 1, "once": "toe%d" % i })
	# body: one GPU dent per impact
	# (an oval hit is at twice the speed: the corner crushes deeper and further back)
	var depth: float = minf(amt * 1.3 + 0.008, 0.34 if oval_aero else 0.24); var rad: float = 0.32 + minf(amt * 1.7, 1.05 if oval_aero else 0.8)
	var dn := dl.normalized() if dl.length() > 0 else Vector2(1, 0)
	add_dent(lx, ly, depth, rad, dn.x, dn.y, clampf(0.3 + amt * 4.0, 0, 1))
	if Fx.i:
		Fx.i.spark(wx, wy, 0.6, mini(40, 4 + int(sev * 3)), vx, vy)
		Fx.i.crash(sev, self)
	# a really violent hit (into a wall or another car at ~85 km/h or more): the car blows apart
	if spd >= BLOW_SPEED and not exploded: explode(lx, ly)
	recompute(); sync_visuals()

## Blowing apart: every panel, lamp and the wing are thrown off, the wheels come away, the glass bursts, the car
## is wrecked and scorched, with a fireball, smoke and a bang.
const BLOW_SPEED := 23.5   # m/s of closing speed
var exploded := false
var _blast := Vector3.INF
func explode(lx := 0.0, ly := 0.0) -> void:
	exploded = true
	_blast = Vector3(x + cos(hd) * lx * 0.3 - sin(hd) * ly * 0.3, 0.2, y + sin(hd) * lx * 0.3 + cos(hd) * ly * 0.3)
	var d := dmg; var P: Dictionary = d.parts
	for k in P:
		if k == "glass" or P[k] <= 0: continue
		P[k] = 0.0; detach_part(k, 1.9)
	P.glass = 0.0
	for i in 4:
		var Dw: Dictionary = d.wheels[i]
		if Dw.off or randf() < 0.25: continue
		Dw.off = true; Dw.punct = true; detach_wheel(i, 1.6)
	d.engine = 0.0
	for k in 3:
		add_dent(lx * 0.5 + randf_range(-0.8, 0.8), ly * 0.5 + randf_range(-0.5, 0.5), 0.18, 0.7, randf_range(-1, 1), randf_range(-1, 1), 1.0)
	# burnt out: the shell stays whole (a car that has burnt is still a car - crumpled, black and rusty, the glass
	# gone, the engine bay open), the panels that blew off fly, and it burns on
	for m: ShaderMaterial in mats:
		m.set_shader_parameter("burnt", 1.0); m.set_shader_parameter("glass_dmg", 1.0)
	if mat_wheels: mat_wheels.set_shader_parameter("burnt", 1.0)
	if mat_body: mat_body.shader = holes_shader()
	_burn_out(lx, ly)
	if Fx.i: Fx.i.explode(self)
	events.append({ "msg": "Car destroyed!", "lvl": 3 })

## the blast crumples the shell where it hit and caves the rest in a little; the lamps are gone, the engine bay
## and its mechanicals show where the bonnet was
func _burn_out(lx: float, ly: float) -> void:
	if body_mi == null: return
	var d := Vector2(lx, ly); var dn := d.normalized() if d.length() > 0.05 else Vector2(1, 0)
	add_dent(clampf(lx, -L2, L2), clampf(ly, -W2, W2), 0.28, 0.95, -dn.x, -dn.y, 1.0)
	for k in 4:
		var sx := 1.0 if k < 2 else -1.0; var sz := 1.0 if k % 2 == 0 else -1.0
		add_dent(sx * L2 * 0.8, sz * W2 * 0.9, randf_range(0.06, 0.14), 0.7, -sx * 0.7, -sz * 0.7, 0.8)
	if mech: mech.visible = true
	if lamps_mi: lamps_mi.visible = false
	for k in lamp_nodes: (lamp_nodes[k] as Node3D).visible = false
	# the numbers and the screen banner burnt off with the paint
	for n in body.get_children():
		if n is MeshInstance3D and (n as MeshInstance3D).material_override == mat_decal: (n as MeshInstance3D).visible = false
	_blast = Vector3.INF

## (the old blast: the shell cut into chunks that flew - it left flat open panels; no longer used)
func _shatter(lx: float, ly: float) -> void:
	if body_mi == null: return
	_prep_chunks()
	var C: Dictionary = model.chunks
	var keep := ArrayMesh.new()
	for k in C:
		if k == "1L" or k == "1R":
			var a: Array = (C[k] as ArrayMesh).surface_get_arrays(0); keep.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
			continue
		var mi := MeshInstance3D.new(); mi.mesh = C[k]; mi.material_override = mat_body; mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(mi)
		if Fx.i: Fx.i.debris(mi, self, 2.6 if k == "roof" else 2.0, false, _blast)
		mi.queue_free()
	_shatter_rest(keep)

## the cut-up shell is made once per car model, when the race loads, so the blast itself costs no time
func _prep_chunks() -> void:
	if not model.has("chunks"):
		var t0 := Time.get_ticks_usec()
		var l3 := L2 / 3.0; var roof_y := top_y * 0.6
		model["chunks"] = Geo.split_cells(model.body, func(c: Vector3) -> String:
			if c.y > roof_y: return "roof"
			var ix := 0 if c.x < -l3 else (2 if c.x > l3 else 1)
			return "%d%s" % [ix, "L" if c.z < 0 else "R"])
		if OS.is_debug_build(): print("CHUNKS %s %.1fms" % [spec.id, (Time.get_ticks_usec() - t0) / 1000.0])

func _shatter_rest(keep: ArrayMesh) -> void:
	body_mi.mesh = keep
	for n in body.get_children():
		if n == body_mi or n == mech or n is Node3D and not (n is MeshInstance3D): continue
		if n is MeshInstance3D and not part_nodes.values().has(n): (n as MeshInstance3D).visible = false
	if mech: mech.visible = true
	if lamps_mi: lamps_mi.visible = false
	_blast = Vector3.INF

## Sliding contact - grinding along the wall, doors rubbing: the panel that's being dragged along is worn flat bit
## by bit (shallow dents laid along the line of contact, so a long scrape leaves a long crease), the paint goes,
## and whatever sticks out there - a mirror, a lamp, a bumper corner - is worn off. On an oval this is most of the
## damage a car collects in a race.
var rub_acc := 0.0
func rub(wx: float, wy: float, nx: float, ny: float, vt: float, press: float, dt: float) -> void:
	var e := vt * dt
	rub_acc += e
	var k := 1.6 if oval_aero else 1.0
	var lp := to_local(wx, wy)
	var P: Dictionary = dmg.parts
	var defs := part_defs()
	for pk in defs:
		if P[pk] <= 0: continue
		var pd: Dictionary = defs[pk]
		var dist := Vector2(lp.x - pd.x, lp.y - pd.z).length()
		if dist > pd.r * 0.8: continue
		var h0: float = P[pk]
		P[pk] = maxf(0.0, P[pk] - e * 0.0035 * pd.weak * k * (1.0 + press * 0.3) * (1.0 - dist / (pd.r * 0.8)))
		if P[pk] <= 0:
			detach_part(pk, 0.4); events.append({ "msg": D.PART_LABELS[pk] + " ripped off on the wall" if pk.begins_with("mirror") else D.PART_LABELS[pk] + " torn off", "lvl": 2, "cos": true })
		elif h0 >= 0.5 and P[pk] < 0.5:
			events.append({ "msg": D.PART_LABELS[pk] + " hanging loose", "lvl": 1, "cos": true })
			sync_visuals()
	if rub_acc < 0.45: return
	# every half metre of scrape: a shallow crease where the panel is being pushed in
	var dl := dir_local(nx, ny)
	var dn := dl.normalized() if dl.length() > 0 else Vector2(0, 1)
	add_dent(lp.x, lp.y, minf(0.012 * k * (0.4 + press * 0.25) * rub_acc, 0.05), 0.42, dn.x, dn.y, 0.55)
	dmg.zone.rt = minf(1.0, dmg.zone.rt + (0.004 * k if lp.y > 0 else 0.0)); dmg.zone.l = minf(1.0, dmg.zone.l + (0.004 * k if lp.y < 0 else 0.0))
	rub_acc = 0.0

## What damage does while the car is moving: a panel hanging off flaps in the wind and is torn away at speed, a
## bumper dragging on the ground throws sparks, a fender pushed onto a tyre smokes it and wears it through.
var _dmg_t := 0.0; var rub_w := [0.0, 0.0, 0.0, 0.0]; var rub_t := [0.0, 0.0, 0.0, 0.0]
## heat: the tyres warm with work (cornering load, sliding, braking - and lower pressures run hotter) and cool in
## the air; the engine runs at 90 with water in it, climbs as a holed radiator empties, and past ~125 it starts
## to damage itself (lift and let the air through it and it comes back down)
var oil_t := 0.0
## overheated brakes lose bite: from full at 600 deg C down to 65% at 820
func brake_fade() -> float:
	return 1.0 - 0.35 * smoothstep(600.0, 820.0, brake_t)

func _thermal(dt: float, spd: float, thr: float, brk: float, lvy: float, mu: float) -> void:
	var lat := clampf(absf(speed * w) / maxf(mu * G, 1.0), 0.0, 1.5)
	var slide := clampf(absf(lvy) / maxf(spd, 5.0), 0.0, 1.0)
	var press: float = setup.press
	var work := (0.55 * lat + 3.2 * slide + 0.45 * brk + 0.12 * thr) * clampf(spd / 30.0, 0.0, 1.6) * (1.0 + (0.5 - press) * 0.6)
	var amb := 18.0 + (8.0 if weather_grip >= 0.99 else -6.0)
	tyre_t += (work * 2.9 - (tyre_t - amb) * (0.012 + 0.006 * clampf(spd / 40.0, 0.0, 1.0)) - (tyre_t - amb) * (0.012 if weather_grip < 0.9 else 0.0)) * dt
	tyre_t = clampf(tyre_t, amb, 140.0)
	# brakes: the energy of a stop goes into the discs; air through the wheels takes it away (better brakes: bigger
	# discs, cooler)
	var bup := 1.0 + 0.15 * float(up.get("brakes", 0))
	brake_t += (brk * clampf(spd, 0.0, 80.0) * 3.4 / bup - (brake_t - amb) * (0.02 + 0.035 * clampf(spd / 40.0, 0.0, 1.0)) * bup) * dt
	brake_t = clampf(brake_t, amb, 1000.0)
	# engine: the radiator (front damage) leaks the water away; low water and high load heat it up
	var d := dmg
	var leak := maxf(0.0, 0.78 - float(d.engine)) * 0.035
	if leak > 0.0 and spd > 1.0: d.cool = maxf(0.0, float(d.cool) - leak * dt)
	var cool: float = d.cool
	var heat := 0.2 + 1.1 * thr * power_mul
	var air := (0.35 + 0.65 * clampf(spd / 35.0, 0.0, 1.0)) * (0.2 + 0.8 * cool) * (1.0 - 0.5 * float(d.zone.f))
	var e_eq := 75.0 + 18.0 * heat / maxf(air, 0.15)
	eng_t += (e_eq - eng_t) * dt * 0.08
	steam = clampf((eng_t - 108.0) / 20.0, 0.0, 1.0) * (0.5 + 0.5 * (1.0 - cool)) if cool < 0.98 or eng_t > 110.0 else 0.0
	if eng_t > 125.0 and not wrecked:
		var e0: float = d.engine
		d.engine = maxf(0.0, float(d.engine) - (eng_t - 125.0) * 0.0009 * dt)
		if e0 > 0.0 and d.engine <= 0.0: events.append({ "msg": "Engine blown — overheated", "lvl": 3 })
		power_mul = pow(clampf(d.engine, 0, 1), 0.7)
		if int(d.engine * 100.0) != int(e0 * 100.0) and int(d.engine * 100.0) % 10 == 0: recompute()
	if not _hot_warned and eng_t > 118.0:
		_hot_warned = true; events.append({ "msg": "Engine overheating — lift to cool it", "lvl": 2 })
	elif _hot_warned and eng_t < 105.0: _hot_warned = false
	# a broken engine weeps oil: patches on the track behind it
	if float(d.engine) < 0.3 and spd > 6.0 and pit == 0 and not wrecked:
		oil_t -= dt
		if oil_t <= 0.0:
			oil_t = randf_range(0.6, 1.4)
			if oil.size() < 40: oil.append(Vector4(x - cos(hd) * L2 * 0.3, y - sin(hd) * L2 * 0.3, randf_range(0.9, 1.5), Time.get_ticks_msec() / 1000.0 + 90.0))
			oil_new += 1
var _hot_warned := false
var oil_new := 0   # oil spots dropped since the race last drew them

func _damage_tick(dt: float, spd: float) -> void:
	_dmg_t += dt
	var P: Dictionary = dmg.parts
	if _dmg_t >= 0.25:
		_dmg_t = 0.0
		for i in 4: rub_w[i] = fender_rub(i) if not dmg.wheels[i].off else 0.0
		# loose panels: the faster you go the sooner the wind has them (bonnet and bumpers the first to go)
		for k in ["bumperF", "bumperR", "bonnet", "spoiler", "mirrorL", "mirrorR"]:
			if P.get(k, 0.0) <= 0.0 or P[k] >= 0.5 or spd < 28.0: continue
			P[k] = maxf(0.0, P[k] - 0.25 * (spd - 28.0) / 22.0 * (0.09 if k == "bonnet" else 0.06))
			if P[k] <= 0.0:
				detach_part(k, 0.9 + spd * 0.01)
				events.append({ "msg": D.PART_LABELS[k] + " blown off", "lvl": 2, "cos": true })
	# a bumper hanging down drags on the track
	if Fx.i and spd > 8.0:
		for k in ["bumperF", "bumperR"]:
			if P.get(k, 0.0) > 0.0 and P[k] < 0.5 and randf() < dt * 10.0:
				var lx := L2 if k == "bumperF" else -L2
				var wp := Vector2(x + cos(hd) * lx, y + sin(hd) * lx)
				Fx.i.spark(wp.x, wp.y, 0.05, 2, vx, vy)
	for i in 4:
		var r: float = rub_w[i]
		if r < 0.09 or spd < 6.0: rub_t[i] = 0.0; continue
		rub_t[i] += dt
		var W: Dictionary = wheels[i]
		# smoke off the rubbing tyre, the tyre wearing through
		if Fx.i and randf() < dt * (6.0 + r * 40.0):
			var wp := Vector2(x + cos(hd) * W.px - sin(hd) * W.py, y + sin(hd) * W.px + cos(hd) * W.py)
			Fx.i.puff(wp.x, wp.y, 0.35 + r, false, vx, vy)
		if strat: wear = minf(1.0, wear + dt * r * 0.05)
		if rub_t[i] > 1.0 and rub_t[i] - dt <= 1.0 and is_player:
			events.append({ "msg": "Fender rubbing the " + D.WHEEL_NAMES[i] + " tyre", "lvl": 2, "once": "rub%d" % i })
		if r > 0.16 and rub_t[i] > 9.0 and not dmg.wheels[i].punct:
			dmg.wheels[i].punct = true; Sound.pop(self)
			events.append({ "msg": "Cut tyre - " + D.WHEEL_NAMES[i] + " (the fender wore through it)", "lvl": 2 })
			recompute(); sync_visuals()

## Bodywork pushed in onto a tyre: the fender rubs it - smoke off that wheel, the tyre wears away fast, and left
## long enough it cuts down. Worked out from the dents near each wheel arch.
func fender_rub(i: int) -> float:
	var W: Dictionary = wheels[i]; var r := 0.0
	for q in dmg.dents:
		if q[2] <= 0.0: continue
		var dd := Vector2(q[0] - W.px, q[1] - W.py).length()
		if dd < 0.75 and absf(q[1]) > W2 * 0.45: r += q[2] * (1.0 - dd / 0.75)
	return r

func scuff(wx: float, wy: float, amount: float) -> void:
	var lp := to_local(wx, wy)
	add_dent(lp.x, lp.y, 0.0, 0.5, 0.0, 0.0, amount)

func add_dent(lx: float, lz: float, depth: float, rad: float, ux: float, uz: float, sc: float) -> void:
	var D2: Array = dmg.dents
	impN += 1
	var best := -1; var bd := 1e9
	for k in D2.size():
		var q: Array = D2[k]; var dd := Vector2(q[0] - lx, q[1] - lz).length()
		if dd < bd:
			bd = dd; best = k
	var mergeable: bool = best >= 0 and bd < (0.3 if depth > 0 else 0.45) and (depth == 0 or D2[best][2] == 0 or (Vector2(D2[best][4], D2[best][5]).dot(Vector2(ux, uz)) > 0.6))
	if mergeable or D2.size() >= MAX_DENTS:
		var q: Array = D2[best]
		if depth > 0:
			if q[2] == 0:
				q[4] = ux; q[5] = uz
			q[2] = minf(0.3, q[2] + depth * 0.8); q[3] = maxf(q[3], rad)
		q[6] = minf(1.0, q[6] + sc)
	else:
		D2.append([lx, lz, depth, rad, ux, uz, sc, float(impN * 17 % 997) + randf() * 13.0])
	_dents_dirty = true   # sent to the GPU once, at the next render (contacts can add several a frame)

var _dents_dirty := false
func _push_dents() -> void:
	_dents_dirty = false
	if mats.is_empty(): return
	var A := PackedVector4Array(); var Bv := PackedVector4Array()
	for q in dmg.dents:
		A.append(Vector4(q[0], q[1], q[2], q[3])); Bv.append(Vector4(q[4], q[5], q[6], q[7]))
	while A.size() < MAX_DENTS:
		A.append(Vector4.ZERO); Bv.append(Vector4.ZERO)
	for m in mats:
		m.set_shader_parameter("dent_n", dmg.dents.size()); m.set_shader_parameter("dA", A); m.set_shader_parameter("dB", Bv)

func part_defs() -> Dictionary:
	return {
		"bumperF": { "x": L2, "z": 0.0, "r": 1.0, "weak": 6.0 }, "bumperR": { "x": -L2, "z": 0.0, "r": 1.0, "weak": 6.0 },
		"bonnet": { "x": L2 * 0.6, "z": 0.0, "r": 1.1, "weak": 3.2 }, "spoiler": { "x": -L2 + 0.25, "z": 0.0, "r": 0.9, "weak": 5.0 },
		"mirrorL": { "x": a - 0.5, "z": -W2 - 0.12, "r": 0.55, "weak": 14.0 }, "mirrorR": { "x": a - 0.5, "z": W2 + 0.12, "r": 0.55, "weak": 14.0 },
		"lightFL": { "x": L2, "z": -W2 * 0.62, "r": 0.5, "weak": 12.0 }, "lightFR": { "x": L2, "z": W2 * 0.62, "r": 0.5, "weak": 12.0 },
		"lightRL": { "x": -L2, "z": -W2 * 0.6, "r": 0.5, "weak": 12.0 }, "lightRR": { "x": -L2, "z": W2 * 0.6, "r": 0.5, "weak": 12.0 } }

## ---- one-draw body: until a panel actually hangs or comes off, the body and all its panels draw as a single
## merged mesh (dents still work: they are computed over the whole body). The first real panel damage splits it.
var body_mi: MeshInstance3D; var merged := false
var wheels_mi: MeshInstance3D
var lamp_nodes := {}; var lamp_keys: Array = []; var lamps_mi: MeshInstance3D; var lamp_all: ShaderMaterial; var _lamp_state := {}
func _merge() -> void:
	if not model.has("merged"): model["merged"] = Lod.apply(_merge_mesh(), spec.id + "_merged")
	body_mi.mesh = model.merged
	for k in model.parts:
		if part_nodes.has(k) and part_nodes[k] is MeshInstance3D: part_nodes[k].mesh = null
	for k in lamp_nodes: lamp_nodes[k].mesh = null
	if lamps_mi: lamps_mi.visible = true
	merged = true; _lamp_state.clear()
	hide_mask = 0; split_keys.clear(); lamp_gone = Vector4.ZERO
	mat_body.set_shader_parameter("part_hide", 0); lamp_all.set_shader_parameter("gone", lamp_gone)

## a panel that hangs or comes off leaves the merged body: only that panel becomes its own draw (it is collapsed
## out of the merged mesh), instead of the whole car falling apart into a dozen draws
var hide_mask := 0; var split_keys := {}; var lamp_gone := Vector4.ZERO
func _split(k: String) -> void:
	if not merged or split_keys.has(k): return
	split_keys[k] = true
	var keys: Array = model.parts.keys(); var pi := keys.find(k)
	if pi >= 0 and part_nodes.has(k) and part_nodes[k] is MeshInstance3D:
		hide_mask |= 1 << pi; mat_body.set_shader_parameter("part_hide", hide_mask)
		part_nodes[k].mesh = model.parts[k]
	if lamp_nodes.has(k):
		lamp_nodes[k].mesh = model.lamps[k]
		var li := lamp_keys.find(k)
		if li >= 0: lamp_gone[li] = 1.0; lamp_all.set_shader_parameter("gone", lamp_gone)
		_lamp_state.erase(k)
	# lamps riding on this panel go with it
	for lk in lamp_nodes:
		if lamp_nodes[lk].get_parent() == part_nodes.get(k) and not split_keys.has(lk): _split(lk)

func _unmerge() -> void:
	if not merged: return
	merged = false
	body_mi.mesh = model.body_lod
	for k in model.parts:
		if part_nodes.has(k) and part_nodes[k] is MeshInstance3D: part_nodes[k].mesh = model.parts[k]
	for k in lamp_nodes: lamp_nodes[k].mesh = model.lamps[k]
	if lamps_mi: lamps_mi.visible = false
	_lamp_state.clear()

## concatenate meshes into one surface: [mesh, offset, uv shift]; uv_mode -1 = shift existing UVs, 0 = set UV to
## the shift (an index), otherwise copy
func _concat(src: Array, uv_mode: int) -> ArrayMesh:
	var V := PackedVector3Array(); var Nn := PackedVector3Array(); var C := PackedColorArray(); var U := PackedVector2Array(); var I := PackedInt32Array()
	var U2 := PackedVector2Array()   # material kind (paint, glass, chrome...) lives in UV2
	for sm in src:
		var m: Mesh = sm[0]; var off: Vector3 = sm[1]; var us: Vector2 = sm[2]
		var xf: Transform3D = sm[3] if sm.size() > 3 else Transform3D(Basis(), off)
		var tag: float = float(sm[4]) if sm.size() > 4 else 0.0   # part number (merged body), for collapsing it out later
		var flip := xf.basis.determinant() < 0
		var nb := xf.basis.inverse().transposed()
		for si in m.get_surface_count():
			var a: Array = m.surface_get_arrays(si)
			var v: PackedVector3Array = a[Mesh.ARRAY_VERTEX]; var base := V.size()
			for p in v: V.append(xf * p)
			var n = a[Mesh.ARRAY_NORMAL]
			if n != null and (n as PackedVector3Array).size() == v.size():
				for q in n: Nn.append((nb * q).normalized())
			else:
				for p in v: Nn.append(Vector3.UP)
			var cc = a[Mesh.ARRAY_COLOR]
			if cc != null and (cc as PackedColorArray).size() == v.size(): C.append_array(cc)
			else:
				for p in v: C.append(Color.WHITE)
			var uu = a[Mesh.ARRAY_TEX_UV]; var u2 = a[Mesh.ARRAY_TEX_UV2]
			var has2: bool = u2 != null and (u2 as PackedVector2Array).size() == v.size()
			for q in v.size():
				if uv_mode == 0: U.append(us)
				else: U.append((uu[q] if uu != null and (uu as PackedVector2Array).size() == v.size() else Vector2.ZERO) + us)
				U2.append(Vector2((u2[q] as Vector2).x if has2 else 0.0, tag) if tag > 0 else (u2[q] if has2 else Vector2.ZERO))
			var idx = a[Mesh.ARRAY_INDEX]
			var tri := PackedInt32Array()
			if idx != null and (idx as PackedInt32Array).size() > 0: tri = idx
			else:
				for q in v.size(): tri.append(q)
			for t in range(0, tri.size(), 3):
				if flip: I.append_array([tri[t] + base, tri[t + 2] + base, tri[t + 1] + base])
				else: I.append_array([tri[t] + base, tri[t + 1] + base, tri[t + 2] + base])
	var arr := []; arr.resize(Mesh.ARRAY_MAX)
	arr[Mesh.ARRAY_VERTEX] = V; arr[Mesh.ARRAY_NORMAL] = Nn; arr[Mesh.ARRAY_COLOR] = C; arr[Mesh.ARRAY_TEX_UV] = U; arr[Mesh.ARRAY_TEX_UV2] = U2; arr[Mesh.ARRAY_INDEX] = I
	var out := ArrayMesh.new(); out.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arr); return out

func _wheels4_mesh() -> ArrayMesh:
	var src := []
	for i in 4:
		var W: Dictionary = wheels[i]; var sd := 1.0 if W.py > 0 else -1.0
		src.append([model.wheel, Vector3.ZERO, Vector2.ZERO, Transform3D(Basis().scaled(Vector3(1, 1, sd)), Vector3(W.px, r, W.py))])
	return _concat(src, 1)

func _merge_mesh() -> ArrayMesh:
	var srcs := [[model.body, Vector3.ZERO, Vector2.ZERO]]
	var pi := 0
	for k in model.parts:
		pi += 1; srcs.append([model.parts[k], model.home[k], Vector2.ZERO, Transform3D(Basis(), model.home[k]), pi])
	return _concat(srcs, 1)

func detach_part(k: String, power := 0.6) -> void:
	_split(k)
	var n: Node3D = part_nodes.get(k)
	if n == null or not n.visible: return
	if Fx.i: Fx.i.debris(n, self, power, false, _blast)
	n.visible = false

func detach_wheel(i: int, power := 1.0) -> void:
	if wheel_nodes.size() <= i: return
	var g: Node3D = wheel_nodes[i].steer
	if not g.visible: return
	if Fx.i: Fx.i.debris(g, self, power, true, _blast)
	g.visible = false

## the livery's accent (pinstripes): the style's own if it has one, else white or near-black, whichever stands
## out from both the paint and the livery colour
func _accent() -> Color:
	if style.has("p3"): return Color.html(style.p3)
	var l1 := Color.html(color).get_luminance(); var l2 := Color.html(style.p2).get_luminance()
	return Color(0.08, 0.08, 0.1) if (l1 + l2) * 0.5 > 0.55 else Color(0.97, 0.97, 0.97)

static var _spon: Texture2D
static func _spon_tex() -> Texture2D:
	if _spon == null: _spon = load("res://tex/sponsors.png")
	return _spon

# ---------- 3D rig ----------
func build_visual(parent: Node3D, scr_tex: Texture2D, crk_tex: Texture2D, num_tex: Texture2D, banner_tex: Texture2D) -> void:
	model = CarModel.get_model(spec)
	var ab: AABB = model.body.get_aabb(); top_y = maxf(ab.end.y, 0.8)
	root = Node3D.new(); parent.add_child(root)
	body = Node3D.new(); root.add_child(body)
	var shader: Shader = preload("res://shaders/car.gdshader")
	var mk := func(off: Vector3, buckle: float) -> ShaderMaterial:
		var m := ShaderMaterial.new(); m.shader = shader
		m.set_shader_parameter("paint", Color.html(color)); m.set_shader_parameter("part_off", off); m.set_shader_parameter("buckle", buckle)
		m.set_shader_parameter("livery", int(style.liv)); m.set_shader_parameter("paint2", Color.html(style.p2))
		m.set_shader_parameter("paint3", _accent())
		m.set_shader_parameter("spon_tex", _spon_tex()); m.set_shader_parameter("spon_hood", int(style.get("sh", -1))); m.set_shader_parameter("spon_side", int(style.get("ss", -1)))
		m.set_shader_parameter("half_l", L2); m.set_shader_parameter("top_y", top_y)
		if model.has("lines"):   # panel lines for the Blender-modelled cars (drawn by the shader, on the paint)
			var ln: Dictionary = model.lines
			m.set_shader_parameter("pl_doors", Vector4(ln.doors[0], ln.doors[1], ln.doors[2], ln.doors[3]))
			m.set_shader_parameter("pl_bon", Vector4(ln.bonnet[0], ln.bonnet[1], ln.bonnet[2], 0.0))
			m.set_shader_parameter("pl_boot", Vector4(ln.boot[0], ln.boot[1], ln.boot[2], 0.0))
			m.set_shader_parameter("pl_bump", Vector4(ln.bumpers[0], ln.bumpers[1], ln.bumpers[2], ln.sill))
			if model.has("handles"): m.set_shader_parameter("pl_handle", Vector3(model.handles[0], model.handles[1], model.handles[2]))
			if model.has("fuel"): m.set_shader_parameter("pl_fuel", Vector3(model.fuel[0], model.fuel[1], model.fuel[2]))
		if model.has("spon"):
			var sq: Array = model.spon
			m.set_shader_parameter("spon_q", Vector4(sq[0], sq[1], sq[2], sq[3])); m.set_shader_parameter("spon_bt", Vector2(sq[4], sq[5]))
		m.set_shader_parameter("half_w", W2); m.set_shader_parameter("scr_tex", scr_tex); m.set_shader_parameter("crk_tex", crk_tex)
		mats.append(m); return m
	mat_body = mk.call(Vector3.ZERO, 0.7)
	var bm := MeshInstance3D.new(); bm.mesh = model.body_lod; bm.material_override = mat_body; bm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; body.add_child(bm)
	body_mi = bm
	if in_race: _prep_chunks()
	# cartoon ink outline: an inverted shell around the body that dents along with it
	var ol_sh: Shader = preload("res://shaders/outline.gdshader")
	var mk_ol := func(off: Vector3, buckle: float) -> ShaderMaterial:
		var m := ShaderMaterial.new(); m.shader = ol_sh
		m.set_shader_parameter("part_off", off); m.set_shader_parameter("buckle", buckle); m.set_shader_parameter("half_w", W2)
		mats.append(m); return m
	if HULL_OUTLINE:
		var olm := MeshInstance3D.new(); olm.mesh = model.outline; olm.material_override = mk_ol.call(Vector3.ZERO, 0.7)
		olm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; body.add_child(olm)
	mech = MeshInstance3D.new(); mech.mesh = model.mech; mech.material_override = mat_body; mech.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; mech.visible = false; body.add_child(mech)
	if Q.low:
		# browser build: a soft contact shadow under the car (the race draws every car's in one batch, see
		# Race.blobs) - grounding it even where the sun's shadow falls to one side
		blob_size = Vector2(L2 * 2.35, W2 * 2.5)
	if not Q.perf:
		# the shadow caster: two rounded blocks, body and cabin (the old lofted pebble cast next to nothing)
		for pk in 2:
			var proxy := MeshInstance3D.new(); proxy.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			var key := "%.2f_%.2f_%d" % [L2, W2, pk]
			if not _proxies.has(key):
				var bxm := BoxMesh.new(); bxm.size = Vector3(L2 * 2.0 - 0.24, 0.56, W2 * 2.0 - 0.14) if pk == 0 else Vector3(L2 * 0.85, 0.5, W2 * 1.5)
				_proxies[key] = bxm
			proxy.mesh = _proxies[key]
			proxy.position = Vector3(0.0, 0.54, 0.0) if pk == 0 else Vector3(-0.15, 1.02, 0.0)
			body.add_child(proxy)
	# number roundels and screen banner: one mesh, one draw
	var dsh: Shader = preload("res://shaders/decal.gdshader")
	if not model.has("decals"): model["decals"] = _concat([[model.decal, Vector3.ZERO, Vector2.ZERO], [model.banner, Vector3.ZERO, Vector2(2.0, 0.0)]], -1)
	var dm := ShaderMaterial.new(); dm.shader = dsh; dm.set_shader_parameter("tex", num_tex); dm.set_shader_parameter("tex2", banner_tex); dm.set_shader_parameter("half_w", W2); mats.append(dm)
	var dmi := MeshInstance3D.new(); dmi.mesh = model.decals; dmi.material_override = dm; dmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; body.add_child(dmi)
	mat_decal = dm; mat_banner = dm
	var lsh: Shader = preload("res://shaders/lamp.gdshader")
	for k in model.parts:
		var home: Vector3 = model.home[k]
		var buckle := 1.7 if k == "bonnet" else (0.5 if k.begins_with("bumper") else 0.7)
		var pm := MeshInstance3D.new(); pm.mesh = model.parts[k]; pm.material_override = mk.call(home, buckle); pm.position = home
		pm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; pm.set_meta("home", home)
		body.add_child(pm); part_nodes[k] = pm
		# outlines on the big panels too (native app only: each is an extra draw)
		if HULL_OUTLINE and not Q.low and k in ["bumperF", "bumperR", "bonnet"]:
			if not model.has("part_ol"): model["part_ol"] = {}
			if not model.part_ol.has(k): model.part_ol[k] = Geo.outline_mesh(model.parts[k])
			var po := MeshInstance3D.new(); po.mesh = model.part_ol[k]; po.material_override = mk_ol.call(home, buckle)
			po.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; pm.add_child(po)
	for k in model.lamps:
		var lm := ShaderMaterial.new(); lm.shader = lsh
		lm.set_shader_parameter("tint", Color(1.0, 0.96, 0.85) if k.begins_with("lightF") else Color.WHITE)
		lamp_mats[k] = lm
		var li := MeshInstance3D.new(); li.mesh = model.lamps[k]; li.material_override = lm; li.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		lamp_nodes[k] = li
		if part_nodes.has(k): part_nodes[k].add_child(li)
		else:
			var home: Vector3 = model.home[k]
			li.position = home; li.set_meta("home", home); body.add_child(li); part_nodes[k] = li
	# all four lamps in one draw while the car is intact
	lamp_keys = model.lamps.keys()
	if not model.has("lamps_merged"):
		var src := []
		for i in lamp_keys.size(): src.append([model.lamps[lamp_keys[i]], model.home[lamp_keys[i]], Vector2(float(i), 0.0)])
		model["lamps_merged"] = _concat(src, 0)
	lamp_all = ShaderMaterial.new(); lamp_all.shader = preload("res://shaders/lamp_multi.gdshader")
	lamps_mi = MeshInstance3D.new(); lamps_mi.mesh = model.lamps_merged; lamps_mi.material_override = lamp_all
	lamps_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; lamps_mi.visible = false; body.add_child(lamps_mi)
	var clean := ShaderMaterial.new(); clean.shader = shader; clean.set_shader_parameter("scr_tex", scr_tex); clean.set_shader_parameter("crk_tex", crk_tex)
	clean.set_shader_parameter("chrome_tint", Color.html(style.rim)); mat_wheels = clean
	# underglow: a soft coloured pool on the ground under the car
	if style.glow != "":
		var gl := MeshInstance3D.new(); var gq := QuadMesh.new(); gq.size = Vector2(L2 * 2.9, W2 * 3.4); gl.mesh = gq
		var gm := StandardMaterial3D.new(); gm.albedo_texture = load("res://tex/glow.png"); gm.albedo_color = Color.html(style.glow) * Color(1, 1, 1, 0.85)
		gm.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; gm.blend_mode = BaseMaterial3D.BLEND_MODE_ADD; gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		gm.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED; gm.disable_fog = true
		gl.material_override = gm; gl.rotation.x = -PI / 2; gl.position.y = 0.05; gl.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; root.add_child(gl)
	for i in 4:
		var W: Dictionary = wheels[i]; var sd := 1.0 if W.py > 0 else -1.0
		var steer := Node3D.new(); steer.position = Vector3(W.px, r, W.py); root.add_child(steer)
		var squash := Node3D.new(); squash.scale = Vector3(1, 1, sd); steer.add_child(squash)
		var spin := MeshInstance3D.new(); spin.mesh = model.wheel_lod; spin.material_override = clean; squash.add_child(spin)
		if not (Q.low and in_race and not is_player):   # rivals' lettering is invisible at race-camera distance
			var brand := MeshInstance3D.new(); brand.mesh = model.tyre_text if sd > 0 else model.get("tyre_text_l", model.tyre_text); brand.material_override = _tyre_text_mat(style.txt)
			brand.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; spin.add_child(brand)
		if not (Q.low and in_race and not is_player):   # rivals' brakes are hidden in races on phones only
			var brk := MeshInstance3D.new(); brk.mesh = model.brake; brk.material_override = clean; brk.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; squash.add_child(brk)
		wheel_nodes.append({ "steer": steer, "squash": squash, "spin": spin })
	if Q.low and in_race and not is_player:
		# rivals on phones: all four wheels in one static draw (spin/steer are invisible from the race camera)
		var key := "wheels4_%.3f_%.3f" % [wheels[0].px, wheels[0].py]
		if not model.has(key): model[key] = Lod.apply(_wheels4_mesh(), spec.id + "_wheels4")
		wheels_mi = MeshInstance3D.new(); wheels_mi.mesh = model[key]; wheels_mi.material_override = clean
		wheels_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF; root.add_child(wheels_mi)
		for wn in wheel_nodes: wn.spin.mesh = null
	_push_dents()
	# one draw for the whole body while every panel is still on and straight
	var intact := true
	for k in model.parts:
		if dmg.parts.get(k, 1.0) < 0.5: intact = false
	if intact: _merge()
	for k in part_nodes:
		if dmg.parts.get(k, 1.0) <= 0: part_nodes[k].visible = false
	for i in 4:
		if dmg.wheels[i].off: wheel_nodes[i].steer.visible = false
	sync_visuals()

func sync_visuals() -> void:
	if root == null: return
	var P: Dictionary = dmg.parts
	if merged:
		for k in model.parts:
			if P.get(k, 1.0) < 0.5: _split(k)
	var hang := func(k: String, rx: float, rz: float, dy: float) -> void:
		var m: Node3D = part_nodes.get(k)
		if m == null or P.get(k, 0) <= 0: return
		var h: bool = P[k] < 0.5; var home: Vector3 = m.get_meta("home")
		m.rotation = Vector3(rx if h else 0.0, 0, rz if h else 0.0); m.position.y = home.y - (dy if h else 0.0)
		m.set_meta("hang", m.rotation if h else null)
	if part_nodes.has("bonnet") and P.bonnet > 0:
		part_nodes.bonnet.rotation.z = 0.5 if P.bonnet < 0.5 else 0.0
		part_nodes.bonnet.set_meta("hang", part_nodes.bonnet.rotation if P.bonnet < 0.5 else null)
	hang.call("bumperF", 0.28, -0.12, 0.1); hang.call("bumperR", -0.28, 0.12, 0.1); hang.call("spoiler", 0.4, 0.15, 0.02)
	hang.call("mirrorL", 0.6, 0.0, 0.05); hang.call("mirrorR", -0.6, 0.0, 0.05)
	var rl := 0.0; var pt := 0.0; var drop := 0.0; var any_off := false
	for i in 4:
		var Dw: Dictionary = dmg.wheels[i]; var W: Dictionary = wheels[i]
		if Dw.off:
			rl += (1.0 if W.py > 0 else -1.0) * 0.07; pt += (-1.0 if W.front else 1.0) * 0.05; drop += 0.1; any_off = true; continue
		wheel_nodes[i].squash.position.y = -0.04 if Dw.punct else 0.0
		if Dw.punct:
			rl += (1.0 if W.py > 0 else -1.0) * 0.02; drop += 0.02
	tilt = Vector3(rl, pt, drop)
	mech.visible = P.bonnet < 0.5 or P.bumperF <= 0 or P.bumperR <= 0 or any_off
	mat_body.set_shader_parameter("glass_dmg", clampf((1.0 - P.glass) * 1.25, 0, 1))
	var sm := 0.0
	for q in dmg.dents: sm = maxf(sm, q[6])
	mat_decal.set_shader_parameter("dim", 1.0 - minf(sm, 1.0) * 0.12)

func render(alpha: float) -> void:
	if root == null: return
	if _dents_dirty: _push_dents()
	var dh := wrapf(hd - phd, -PI, PI)
	ix = px + (x - px) * alpha; iy = py + (y - py) * alpha
	var h := phd + dh * alpha; ih = h
	root.position = Vector3(ix, 0, iy); root.rotation.y = -h
	if bank_T != null and idx >= 0:
		# up on an oval's banking: sit on the tilted surface, leaning with it
		var lat := bank_T.lateral_at(idx, ix, iy)
		var ty := bank_T.surf_h(idx, lat); var tu := bank_T.surf_up(idx, lat)
		vis_y = lerpf(vis_y, ty, 0.5); vis_up = vis_up.slerp(tu, 0.35).normalized()
		root.transform = Transform3D(Basis(Quaternion(Vector3.UP, vis_up)) * Basis(Vector3.UP, -h), Vector3(ix, vis_y, iy))
	if lite: return
	var P: Dictionary = dmg.parts
	# loose panels flap in the wind, harder the faster you go
	if speed > 8.0 and not merged:
		var tt := Time.get_ticks_msec() / 1000.0; var amp := clampf(speed / 45.0, 0.0, 1.2)
		for k in ["bumperF", "bumperR", "bonnet", "spoiler", "mirrorL", "mirrorR"]:
			var m: Node3D = part_nodes.get(k)
			if m == null or not m.visible: continue
			var hr = m.get_meta("hang", null)
			if hr == null: continue
			var f := 9.0 + speed * 0.35 + float(k.length()) * 1.7
			m.rotation = (hr as Vector3) + Vector3(sin(tt * f) * 0.07 * amp, 0.0, sin(tt * f * 1.37 + 1.0) * (0.12 if k == "bonnet" else 0.05) * amp)
	var braking := (brake > 0.15 and speed > 0.4 and not wrecked) or Q.flag("brakeglow"); var on := lights_on and not wrecked
	# lamp brightness/tint: only sent to the GPU when it changes
	var en := Vector4.ZERO; var changed := false
	for li in lamp_keys.size():
		var k: String = lamp_keys[li]
		var ok: bool = P.get(k, 1.0) >= 0.5; var rear: bool = k.substr(5, 1) == "R"
		var e := 0.0
		if ok: e = (6.0 if braking else (2.2 if on else 0.0)) if rear else (5.0 if on else 0.0)
		var tn := (Color(1.0, 0.96, 0.85) if not rear else Color.WHITE) if ok else Color(0.15, 0.15, 0.15)
		en[li] = e
		var st := Vector2(e, 1.0 if ok else 0.0)
		if _lamp_state.get(k, Vector2(-1, -1)) != st:
			_lamp_state[k] = st; changed = true
			if merged and not split_keys.has(k): lamp_all.set_shader_parameter("tint%d" % li, tn)
			elif lamp_mats.has(k):
				lamp_mats[k].set_shader_parameter("energy", e); lamp_mats[k].set_shader_parameter("tint", tn)
	if changed and merged: lamp_all.set_shader_parameter("energy", en)
	if not rig.is_empty():
		# the whole rig is one mesh: lights switch through its material, and only when something changed
		var tl := [0.0, 0.0]
		for i in 2:
			var ok: bool = P["lightRR" if i == 1 else "lightRL"] >= 0.5
			tl[i] = (1.0 if braking else (0.45 if on else 0.0)) if ok else 0.0
		var tsz := 1.6 if braking else 0.96
		var hk := func(side: float) -> bool: return P["lightFL" if side < 0 else "lightFR"] >= 0.5 and on
		var ha := 0.35 + 0.65 * dark
		var rk: float = rig.refl_k * (1.6 if braking else 1.0)
		var rl := [rk if (P["lightRL"] >= 0.5 and (braking or on)) else 0.0, rk if (P["lightRR"] >= 0.5 and (braking or on)) else 0.0]
		var st := [tl[0], tl[1], tsz, hk.call(-1.0), hk.call(1.0), rl[0], rl[1]]
		if st != rig.state:
			rig.state = st
			var m: ShaderMaterial = rig.mat
			m.set_shader_parameter("tail", Vector4(tl[0], tl[1], tsz, tsz))
			m.set_shader_parameter("head", Vector4(ha if st[3] else 0.0, ha if st[4] else 0.0, 0, 0))
			m.set_shader_parameter("beam", Vector4(1.0 if st[3] else 0.0, 1.0 if st[4] else 0.0, 0, 0))
			m.set_shader_parameter("refl", Vector4(rl[0], rl[1], 0, 0))
			rig.mi.visible = tl[0] > 0 or tl[1] > 0 or st[3] or st[4]   # all dark (daytime, off the brakes): no draw at all
	if spot.size() > 0:
		if spot.size() == 1:
			var lit := (0.5 if P["lightFL"] >= 0.5 else 0.0) + (0.5 if P["lightFR"] >= 0.5 else 0.0)
			spot[0].light_energy = spot_i * 1.6 * lit * (1.0 if on else 0.0)
		else:
			for i in 2: spot[i].light_energy = spot_i * (1.0 if (P["lightFL" if i == 0 else "lightFR"] >= 0.5 and on) else 0.0)
	body.rotation = Vector3(tilt.x - clampf(ayL, -14, 14) * 0.005, 0, tilt.y + clampf(axL, -14, 14) * 0.0035)
	body.position.y = -tilt.z
	if wheels_mi != null:
		var bad := false
		for Dw in dmg.wheels:
			if Dw.punct or Dw.off: bad = true
		if not bad: return
		wheels_mi.queue_free(); wheels_mi = null
		for wn in wheel_nodes: wn.spin.mesh = model.wheel_lod
	for i in 4:
		var W: Dictionary = wheels[i]; var Dw: Dictionary = dmg.wheels[i]; var wn: Dictionary = wheel_nodes[i]
		wn.steer.rotation.y = -((delta if W.front else 0.0) + Dw.toe)
		wn.spin.rotation.z = -W.spin

func serialize_damage() -> Dictionary:
	return dmg.duplicate(true)

func free_visual() -> void:
	if root: root.queue_free()
	root = null

# ---------- collisions ----------
static func wall_collide(car: Car, T: Track, dt: float) -> void:
	var c := cos(car.hd); var s := sin(car.hd); var L := car.L2; var W := car.W2
	# cheap reject: the whole car is well inside the walls (most of the time)
	var ci := T.nearest_idx(car.x, car.y, car.idx, 6)
	if absf(T.lateral_at(ci, car.x, car.y)) + sqrt(L * L + W * W) + 0.3 < minf(T.wp[ci], T.wn[ci]): return
	for q in [[L, W], [L, -W], [-L, -W], [-L, W], [0.0, W], [0.0, -W]]:
		var wx: float = car.x + c * q[0] - s * q[1]; var wy: float = car.y + s * q[0] + c * q[1]
		var i := T.nearest_idx(wx, wy, car.idx, 10)
		var dd := T.lateral_at(i, wx, wy)
		var wl := T.wall(i, signf(dd))
		if absf(dd) <= wl: continue
		var pen: float = absf(dd) - wl; var sg := -1.0 if dd > 0 else 1.0; var nx := T.nx[i] * sg; var ny := T.ny[i] * sg
		wall_hit(car, wx, wy, nx, ny, pen, dt)

## one corner of a car pushed back out of a wall (normal n points away from the wall), with the bounce, the scrape
## and the damage - the track's walls and the pit wall alike
static func wall_hit(car: Car, wx: float, wy: float, nx: float, ny: float, pen: float, dt: float) -> void:
	var rx := wx - car.x; var ry := wy - car.y
	var vpx := car.vx - car.w * ry; var vpy := car.vy + car.w * rx
	var vn := vpx * nx + vpy * ny
	car.x += nx * pen; car.y += ny * pen
	if vn >= 0: return
	var rn := rx * ny - ry * nx; var im := 1.0 / car.mass + rn * rn / car.I
	var j := -(1.0 + 0.22) * vn / im
	car.vx += j * nx / car.mass; car.vy += j * ny / car.mass; car.w += rn * j / car.I
	var tx := -ny; var ty := nx; var vt := vpx * tx + vpy * ty; var rt := rx * ty - ry * tx
	var jt := clampf(-vt / (1.0 / car.mass + rt * rt / car.I), -0.45 * j, 0.45 * j)
	car.vx += jt * tx / car.mass; car.vy += jt * ty / car.mass; car.w += rt * jt / car.I
	if -vn > 3: car.wall_hits += 1
	if car.oval_aero and -vn > 1.5 and car.speed > 25.0:
		# brushing the outside wall at oval speed unsettles the car: grip goes for a moment, it can come
		# off the wall sideways into the pack
		car.spin_t = maxf(car.spin_t, clampf(-vn * 0.12, 0.0, 0.9))
	if -vn > 1.2: car.impact(wx, wy, nx, ny, -vn * (1.35 if car.oval_aero else 1.0), "wall")
	elif absf(vt) > 3:
		car.scuff(wx, wy, minf(0.25, absf(vt) * dt * 0.6))
		car.rub(wx, wy, nx, ny, absf(vt), maxf(0.0, -vn), dt)
		# grinding along the barrier: a steady fountain of sparks thrown back along the wall
		if Fx.i:
			Fx.i.spark(wx, wy, 0.4, 2 + int(absf(vt) / 12.0), car.vx, car.vy)
			if car.is_player: Fx.i.rumble(0.18)

## corners for this physics step, worked out once per car (not once per pair); Race calls it before the pair tests
var cn: Array = []; var brad2 := 0.0
func cache_corners() -> void:
	cn = corners(); brad2 = L2 * L2 + W2 * W2

static func car_collide(A: Car, B: Car) -> void:
	var dx := B.x - A.x; var dy := B.y - A.y
	var rr := sqrt(A.brad2) + sqrt(B.brad2) + 0.05
	if dx * dx + dy * dy > rr * rr: return
	var ca := A.cn; var cb := B.cn
	var axes := [Vector2(cos(A.hd), sin(A.hd)), Vector2(-sin(A.hd), cos(A.hd)), Vector2(cos(B.hd), sin(B.hd)), Vector2(-sin(B.hd), cos(B.hd))]
	var minO := INF; var n := Vector2.ZERO
	for ax in axes:
		var a0 := INF; var a1 := -INF; var b0 := INF; var b1 := -INF
		for p in ca:
			var v: float = p.dot(ax); a0 = minf(a0, v); a1 = maxf(a1, v)
		for p in cb:
			var v: float = p.dot(ax); b0 = minf(b0, v); b1 = maxf(b1, v)
		var o: float = minf(a1, b1) - maxf(a0, b0)
		if o <= 0: return
		if o < minO:
			minO = o; n = ax
	if n.x * dx + n.y * dy < 0: n = -n
	var pp := Vector2.ZERO; var cnt := 0
	for p in ca:
		var l := B.to_local(p.x, p.y)
		if absf(l.x) <= B.L2 + 0.02 and absf(l.y) <= B.W2 + 0.02:
			pp += p; cnt += 1
	for p in cb:
		var l := A.to_local(p.x, p.y)
		if absf(l.x) <= A.L2 + 0.02 and absf(l.y) <= A.W2 + 0.02:
			pp += p; cnt += 1
	if cnt > 0: pp /= cnt
	else: pp = Vector2((A.x + B.x) / 2.0, (A.y + B.y) / 2.0)
	var nx := n.x; var ny := n.y; var tm := A.mass + B.mass
	A.x -= nx * minO * B.mass / tm; A.y -= ny * minO * B.mass / tm; B.x += nx * minO * A.mass / tm; B.y += ny * minO * A.mass / tm
	A.cn = A.corners(); B.cn = B.corners()   # pushed apart: fresh corners for the rest of this step's pairs
	var rax := pp.x - A.x; var ray := pp.y - A.y; var rbx := pp.x - B.x; var rby := pp.y - B.y
	var vax := A.vx - A.w * ray; var vay := A.vy + A.w * rax; var vbx := B.vx - B.w * rby; var vby := B.vy + B.w * rbx
	var rvx := vbx - vax; var rvy := vby - vay; var vn := rvx * nx + rvy * ny
	if vn >= 0: return
	var ran := rax * ny - ray * nx; var rbn := rbx * ny - rby * nx
	# (and two cars on pit road, queueing at pit speed or in and out of their boxes: the same)
	if (cz_ref != null and cz_ref.formation() and A.pit == 0 and B.pit == 0 and not A.wrecked and not B.wrecked) or (A.pit != 0 and B.pit != 0):
		# under yellow, both cars driven round in the formation: a nudge, not a crash - they're pushed apart and their
		# speeds evened up, nothing breaks and nobody's turned round (bumping while the field closed up two by two
		# damaged cars, and the damage brought out the next yellow, and the next)
		var js := -vn / (1.0 / A.mass + 1.0 / B.mass)
		A.vx -= js * nx / A.mass; A.vy -= js * ny / A.mass; B.vx += js * nx / B.mass; B.vy += js * ny / B.mass
		return
	var j := -(1.0 + 0.15) * vn / (1.0 / A.mass + 1.0 / B.mass + ran * ran / A.I + rbn * rbn / B.I)
	A.vx -= j * nx / A.mass; A.vy -= j * ny / A.mass; A.w -= ran * j / A.I
	B.vx += j * nx / B.mass; B.vy += j * ny / B.mass; B.w += rbn * j / B.I
	var tx := -ny; var ty := nx; var vt := rvx * tx + rvy * ty; var rat := rax * ty - ray * tx; var rbt := rbx * ty - rby * tx
	var jt := clampf(-vt / (1.0 / A.mass + 1.0 / B.mass + rat * rat / A.I + rbt * rbt / B.I), -0.35 * j, 0.35 * j)
	A.vx -= jt * tx / A.mass; A.vy -= jt * ty / A.mass; A.w -= rat * jt / A.I
	B.vx += jt * tx / B.mass; B.vy += jt * ty / B.mass; B.w += rbt * jt / B.I
	var sp := -vn
	if A.oval_aero and (sp > 1.0 or absf(vt) > 2.5):
		# at oval speeds a tap on a quarter panel is enough: the car's knocked round and the tyres let go for a
		# moment - hook a rear corner and it spins, and the cars behind have to find a way through
		var kick := clampf(sp + 0.35 * absf(vt), 0.0, 12.0)
		# (door to door - the cars side by side and near parallel - is rubbing, racing: it doesn't take the car's tail
		# away. A corner hit, one car's nose into the other's rear quarter, is what turns a car round)
		var par := absf(cos(A.hd - B.hd)) > 0.97 and absf(Vector2(B.x - A.x, B.y - A.y).dot(Vector2(cos(A.hd), sin(A.hd)))) < 2.6
		var yk := 0.15 if par else 0.6
		A.w -= ran * j / A.I * yk; B.w += rbn * j / B.I * yk
		var ta := clampf((kick - (7.0 if par else 4.5)) * 0.13, 0.0, 1.1)   # (rubbing doors isn't enough; a proper knock is)
		# (a hit from behind on the rear corner - rather than square on the bumper - is what hooks a car)
		A.spin_t = maxf(A.spin_t, ta * (0.6 + 0.8 * clampf(absf(ran) / A.L2, 0.0, 1.0)))
		B.spin_t = maxf(B.spin_t, ta * (0.6 + 0.8 * clampf(absf(rbn) / B.L2, 0.0, 1.0)))
	if Q.flag("logcontact") and sp > 1.0:
		var f := Vector2(cos(A.hd), sin(A.hd)); var d := Vector2(B.x - A.x, B.y - A.y)
		print("CONTACT g%.1f along=%.1f lat=%.1f sp=%.1f spdA=%.0f spdB=%.0f pl=%s %s|%s pit%d%d lat%.1f,%.1f sp%d%d" % [(A.R_green_t() if A.has_method("R_green_t") else -1.0), d.dot(f), d.cross(f), sp, A.speed, B.speed, str(A.is_player or B.is_player), A.name, B.name, A.pit, B.pit, A.lat_now, B.lat_now, int(A.spin_t > 0.0), int(B.spin_t > 0.0)] + ("  r %.0f,%.0f box %.0f,%.0f" % [Pits.cur.rel(A), Pits.cur.rel(B), A.pit_box, B.pit_box] if Pits.cur != null and (A.pit != 0 or B.pit != 0) else ""))
	if sp > 1.0:
		# rival-on-rival knocks are lighter, so the pack doesn't wreck itself chasing the player; any contact
		# involving the player is unchanged
		var kf := 0.78 if (A.is_player or B.is_player) else 0.35
		if A.oval_aero: kf = 1.0   # (on an oval everyone's knocks count: pack racing is meant to bite)
		A.impact(pp.x, pp.y, -nx, -ny, sp * kf, "car"); B.impact(pp.x, pp.y, nx, ny, sp * kf, "car")
	else:
		A.scuff(pp.x, pp.y, 0.08); B.scuff(pp.x, pp.y, 0.08)
		if absf(vt) > 2.0:
			A.rub(pp.x, pp.y, -nx, -ny, absf(vt), sp, 1.0 / 120.0); B.rub(pp.x, pp.y, nx, ny, absf(vt), sp, 1.0 / 120.0)
		# door-to-door rubbing: sparks where the bodywork grinds
		if Fx.i and absf(vt) > 2.0:
			Fx.i.spark(pp.x, pp.y, 0.55, 1 + int(absf(vt) / 8.0), (A.vx + B.vx) * 0.5, (A.vy + B.vy) * 0.5)
			if A.is_player or B.is_player: Fx.i.rumble(0.14)

## the comic ink pass draws all outlines now; the old inverted-hull shells are kept only as an option
const HULL_OUTLINE := false
var blob_size := Vector2.ZERO
static var _blob: StandardMaterial3D
static var _holes: Shader
## the car shader with see-through holes where the glass was (only a burnt-out car uses it: any discard in the
## shared one would cost every car on a phone)
static func holes_shader() -> Shader:
	if _holes == null:
		_holes = Shader.new(); _holes.code = (preload("res://shaders/car.gdshader") as Shader).code.replace("shader_type spatial;", "shader_type spatial;\n#define HOLES")
	return _holes

static var _pm: StandardMaterial3D; static var _proxies := {}
static func _proxy_mat() -> StandardMaterial3D:
	if _pm == null: _pm = StandardMaterial3D.new(); _pm.cull_mode = BaseMaterial3D.CULL_DISABLED
	return _pm

static func _blob_mat() -> StandardMaterial3D:
	if _blob: return _blob
	var g := Gradient.new(); g.set_color(0, Color(0, 0, 0, 0.62)); g.set_color(1, Color(0, 0, 0, 0)); g.add_point(0.55, Color(0, 0, 0, 0.45))
	var gt := GradientTexture2D.new(); gt.gradient = g; gt.fill = GradientTexture2D.FILL_RADIAL; gt.fill_from = Vector2(0.5, 0.5); gt.fill_to = Vector2(1.0, 0.5)
	gt.width = 64; gt.height = 64
	_blob = StandardMaterial3D.new(); _blob.albedo_texture = gt; _blob.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_blob.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED; _blob.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	_blob.render_priority = -1
	return _blob

static var _ttm: StandardMaterial3D
static var _ttms := {}
static func _tyre_text_mat(col := "ffffff") -> StandardMaterial3D:
	if _ttms.has(col): return _ttms[col]
	var m := StandardMaterial3D.new(); m.albedo_texture = load("res://tex/tyre_brand.png"); m.albedo_color = Color.html(col)
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR; m.alpha_scissor_threshold = 0.45
	m.roughness = 1.0; m.specular_mode = BaseMaterial3D.SPECULAR_DISABLED; m.cull_mode = BaseMaterial3D.CULL_BACK
	m.diffuse_mode = BaseMaterial3D.DIFFUSE_LAMBERT_WRAP
	_ttms[col] = m; return m
