extends Node
## Career save (money, cars, upgrades, damage, championship). Autoload "Save".
const PATH := "user://slipstream_save.json"
var S: Dictionary

func _ready() -> void:
	load_save()

static func fresh_up() -> Dictionary:
	return { "engine": 0, "tyres": 0, "brakes": 0, "aero": 0, "chassis": 0 }

func default_save() -> Dictionary:
	return { "money": 2500, "cars": { "kestrel": { "up": fresh_up(), "dmg": null, "paint": "C80ADC" } }, "current": "kestrel",
		"unlocked": 0, "champ": null, "won": {}, "muted": false, "haptics": true, "zoom": 1,
		"level": 1, "xp": 0, "cos": [], "ch": {}, "streak": { "day": "", "n": 0 } }

func load_save() -> void:
	S = default_save()
	if FileAccess.file_exists(PATH):
		var f := FileAccess.open(PATH, FileAccess.READ)
		var d = JSON.parse_string(f.get_as_text())
		if d is Dictionary:
			for k in d: S[k] = d[k]

func save() -> void:
	var f := FileAccess.open(PATH, FileAccess.WRITE)
	if f: f.store_string(JSON.stringify(S))

func reset() -> void:
	S = default_save(); save()

# ---------- repairs ----------
func driveable(d) -> bool:
	if d == null: return true
	var off := 0
	for w in d.wheels: if w.off: off += 1
	return d.engine > 0 and off < 2

func repair_quote(id: String) -> Dictionary:
	var c: Dictionary = S.cars[id]; var d = c.dmg; var spec := D.car_by_id(id); var V: float = spec.price
	if d == null: return { "body": 0, "wheels": 0, "mech": 0 }
	var s := Car.summary(d)
	var parts := 0.0
	for k in d.parts:
		if k == "spoiler" and not spec.spoiler: continue
		parts += 1.0 - d.parts[k]
	var sc := 0.0
	for q in d.get("dents", []): sc += q[6] * 0.1 + q[2] * 2.0
	var body: float = s.body * 0.22 * V + parts * 0.012 * V + sc * 0.04 * V
	if body > 0 and body < 60: body = 60
	var wheels := 0.0
	for w in d.wheels:
		wheels += 0.05 * V if w.off else (0.012 * V if w.punct else 0.0) + (1.0 - w.hp) * 0.02 * V
		wheels += absf(w.toe) * 0.3 * V
	var mech: float = (1.0 - d.engine) * 0.25 * V + (1.0 - d.steer) * 0.08 * V
	return { "body": int(round(body / 10.0)) * 10, "wheels": int(round(wheels / 10.0)) * 10, "mech": int(round(mech / 10.0)) * 10 }

func do_repair(id: String, kind: String) -> void:
	var c: Dictionary = S.cars[id]
	if c.dmg == null: return
	var q := repair_quote(id)
	var cost: int = q.body + q.wheels + q.mech if kind == "all" else q[kind]
	if S.money < cost: return
	S.money -= cost; var d: Dictionary = c.dmg
	if kind == "body" or kind == "all":
		d.zone = { "f": 0.0, "r": 0.0, "l": 0.0, "rt": 0.0 }
		for k in d.parts: d.parts[k] = 1.0
		d.dents = []
	if kind == "wheels" or kind == "all":
		for w in d.wheels:
			w.hp = 1.0; w.punct = false; w.off = false; w.toe = 0.0
	if kind == "mech" or kind == "all":
		d.engine = 1.0; d.steer = 1.0
	var q2 := repair_quote(id)
	if q2.body + q2.wheels + q2.mech == 0: c.dmg = null
	save()

func patch_up(id: String) -> void:
	var d: Dictionary = S.cars[id].dmg
	d.engine = maxf(d.engine, 0.3)
	for w in d.wheels:
		if w.off:
			w.off = false; w.punct = false; w.hp = 0.5
	save()

func car_stats(id: String, upg: Dictionary) -> Array:
	var c := D.car_by_id(id)
	return [["Power", c.power * (1 + 0.12 * upg.engine) / 600.0], ["Grip", (c.grip * (1 + 0.05 * upg.tyres) - 0.85) / 0.6],
		["Braking", (1 + 0.12 * upg.brakes) / 1.6], ["Downforce", (c.dfF + c.dfR) * (1 + 0.3 * upg.aero) / 2.2], ["Strength", c.dur * (1 + 0.15 * upg.chassis) / 2.1]]

func up_cost(id: String, lvl: int) -> int:
	return maxi(600, int(round(D.car_by_id(id).price * 0.1 * (lvl + 1) / 50.0)) * 50)

func damage_report(dmg: Dictionary, spec: Dictionary) -> Dictionary:
	var out := []; var lost := []
	for k in dmg.parts:
		if k != "glass" and dmg.parts[k] <= 0 and (k != "spoiler" or spec.spoiler): lost.append(D.PART_LABELS[k])
	for i in 4:
		var w: Dictionary = dmg.wheels[i]
		if w.off: out.append("Lost " + D.WHEEL_NAMES[i] + " wheel")
		elif w.punct: out.append(D.WHEEL_NAMES[i].capitalize() + " tyre punctured")
		if absf(w.toe) > 0.02: out.append(D.WHEEL_NAMES[i].capitalize() + " suspension bent")
	if dmg.engine < 0.95: out.append("Engine %d%%" % int(round(dmg.engine * 100)))
	if dmg.steer < 0.95: out.append("Steering %d%%" % int(round(dmg.steer * 100)))
	if dmg.parts.glass < 0.6: out.append("Windscreen cracked")
	return { "list": out, "lost": lost }
