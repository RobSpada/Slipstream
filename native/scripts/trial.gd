class_name Trial
## Time trials: your best lap on each track (with a ghost of it to race), bronze/silver/gold medal times, and the
## daily race - one track, time of day and weather for everyone each day, with a target and a reward.

const SAVE := "user://trials.cfg"
const GHOST_DT := 0.05            # a ghost sample every 50 ms of lap time: [x, y, heading, track index]
const MEDALS := ["", "Bronze", "Silver", "Gold"]
const MEDAL_COL := ["", "c9824a", "aab4c0", "f2b81c"]
const MEDAL_CASH := [0, 400, 800, 1500]   # paid once per track, for each new medal reached
## medal times against the reference lap (a fast AI lap in the same car, see tester --reftimes)
const MEDAL_K := [0.0, 1.07, 1.0, 0.94]

## reference laps, seconds: a fast AI driver in each car (no upgrades, dry, daytime), measured by tester --reftimes
## and smoothed across cars (lap time ~ (power/weight)^-0.153, the fit over all tracks)
const REF := {
	"alpine/apex": 59.57,
	"alpine/halcyon": 62.46,
	"alpine/kestrel": 69.47,
	"alpine/strata": 63.98,
	"alpine/vale": 66.58,
	"ardenne/apex": 66.60,
	"ardenne/halcyon": 69.83,
	"ardenne/kestrel": 77.67,
	"ardenne/strata": 71.53,
	"ardenne/vale": 74.44,
	"coastal/apex": 75.74,
	"coastal/halcyon": 79.42,
	"coastal/kestrel": 88.34,
	"coastal/strata": 81.35,
	"coastal/vale": 84.66,
	"docklands/apex": 83.68,
	"docklands/halcyon": 87.74,
	"docklands/kestrel": 97.59,
	"docklands/strata": 89.88,
	"docklands/vale": 93.53,
	"hairpin/apex": 66.83,
	"hairpin/halcyon": 70.07,
	"hairpin/kestrel": 77.94,
	"hairpin/strata": 71.78,
	"hairpin/vale": 74.69,
	"harbour/apex": 54.10,
	"harbour/halcyon": 56.73,
	"harbour/kestrel": 63.09,
	"harbour/strata": 58.11,
	"harbour/vale": 60.47,
	"hillside/apex": 64.72,
	"hillside/halcyon": 67.86,
	"hillside/kestrel": 75.48,
	"hillside/strata": 69.51,
	"hillside/vale": 72.34,
	"parco/apex": 57.21,
	"parco/halcyon": 59.98,
	"parco/kestrel": 66.72,
	"parco/strata": 61.44,
	"parco/vale": 63.94,
	"sands/apex": 83.54,
	"sands/halcyon": 87.60,
	"sands/kestrel": 97.43,
	"sands/strata": 89.73,
	"sands/vale": 93.38,
	"serra/apex": 78.09,
	"serra/halcyon": 81.88,
	"serra/kestrel": 91.07,
	"serra/strata": 83.87,
	"serra/vale": 87.28,
	"rally_forest/kestrel": 113.97,
	"rally_forest/vale": 105.49,
	"rally_forest/strata": 101.90,
	"rally_forest/halcyon": 98.13,
	"rally_forest/apex": 93.20,
	"rally_snow/kestrel": 97.56,
	"rally_snow/vale": 90.22,
	"rally_snow/strata": 89.90,
	"rally_snow/halcyon": 86.20,
	"rally_snow/apex": 82.68,
	"rally_canyon/kestrel": 114.21,
	"rally_canyon/vale": 107.47,
	"rally_canyon/strata": 102.89,
	"rally_canyon/halcyon": 100.50,
	"rally_canyon/apex": 97.12,
	"oval_bowl/kestrel": 22.04,
	"oval_bowl/vale": 21.07,
	"oval_bowl/strata": 20.09,
	"oval_bowl/halcyon": 19.42,
	"oval_bowl/apex": 18.41,
	"oval_speedway/kestrel": 50.02,
	"oval_speedway/vale": 47.23,
	"oval_speedway/strata": 44.58,
	"oval_speedway/halcyon": 43.27,
	"oval_speedway/apex": 40.52,
	"oval_super/kestrel": 49.28,
	"oval_super/vale": 48.11,
	"oval_super/strata": 47.13,
	"oval_super/halcyon": 45.91,
	"oval_super/apex": 42.37
}

static var data := {}   # track id -> { best: float, car: id, medal: int, ghost: PackedFloat32Array }
static var _loaded := false

static func _load() -> void:
	if _loaded: return
	_loaded = true
	var cf := ConfigFile.new()
	if cf.load(SAVE) != OK: return
	for t in cf.get_sections():
		data[t] = { "best": cf.get_value(t, "best", 0.0), "car": cf.get_value(t, "car", ""), "medal": cf.get_value(t, "medal", 0),
			"ghost": cf.get_value(t, "ghost", PackedFloat32Array()) }

static func _save() -> void:
	var cf := ConfigFile.new()
	for t in data:
		var d: Dictionary = data[t]
		cf.set_value(t, "best", d.best); cf.set_value(t, "car", d.car); cf.set_value(t, "medal", d.medal); cf.set_value(t, "ghost", d.ghost)
	var tmp := SAVE + ".tmp"
	if cf.save(tmp) == OK: DirAccess.rename_absolute(tmp, SAVE)

static func rec(track: String) -> Dictionary:
	_load()
	return data.get(track, {})

static func best(track: String) -> float:
	return float(rec(track).get("best", 0.0))

static func medal(track: String) -> int:
	return int(rec(track).get("medal", 0))

## reference lap for this track and car: measured when we have it, otherwise estimated from the track length and
## the car's power-to-weight
static func ref_time(track: String, car: String) -> float:
	var key := track + "/" + car
	if REF.has(key): return REF[key]
	var base: float = REF.get(track + "/kestrel", 0.0)
	var sp := D.car_by_id(car); var k0 := D.car_by_id("kestrel")
	var pw := float(sp.power) / float(sp.mass); var pw0 := float(k0.power) / float(k0.mass)
	var f := pow(pw0 / pw, 0.153)
	if base > 0.0: return base * f
	return 70.0 * f

## [bronze, silver, gold] lap times for this track, car and conditions (rain and night are a little slower)
static func targets(track: String, car: String, wx := "clear", tod := "day") -> Array:
	var r := ref_time(track, car) * (1.07 if wx == "rain" else 1.0) * (1.02 if tod == "night" else 1.0)
	return [r * MEDAL_K[1], r * MEDAL_K[2], r * MEDAL_K[3]]

static func medal_of(t: float, tg: Array) -> int:
	if t <= 0.0: return 0
	if t <= tg[2]: return 3
	if t <= tg[1]: return 2
	if t <= tg[0]: return 1
	return 0

## a finished run: keeps the best lap and its ghost, awards new medals. Returns what changed for the results screen.
static func record(track: String, car: String, lap: float, ghost: PackedFloat32Array, tg: Array, counts := true) -> Dictionary:
	_load()
	var d: Dictionary = data.get(track, { "best": 0.0, "car": "", "medal": 0, "ghost": PackedFloat32Array() })
	var out := { "pb_before": float(d.best), "pb": false, "medal_before": int(d.medal), "medal": int(d.medal), "cash": 0 }
	if lap > 0.0 and (d.best <= 0.0 or lap < d.best):
		d.best = lap; d.car = car; d.ghost = ghost; out.pb = true
	var m := medal_of(lap, tg)
	if counts and m > d.medal:
		for k in range(d.medal + 1, m + 1): out.cash += MEDAL_CASH[k]
		d.medal = m
	out.medal = d.medal; out.got = m
	data[track] = d
	_save()
	return out

# ---------------- the daily race ----------------
## the same for everyone on a given day: picked from the date, so no server is needed
static func day_key() -> String:
	var t := Time.get_date_dict_from_system()
	return "%04d-%02d-%02d" % [t.year, t.month, t.day]

static func daily(key := "") -> Dictionary:
	if key == "": key = day_key()
	var rng := RandomNumberGenerator.new(); rng.seed = hash("slipstream-daily-" + key)
	var tr: Dictionary = D.TRACKS[rng.randi() % D.TRACKS.size()]
	var tods := ["day", "day", "morning", "dusk", "night"]; var wxs := ["clear", "clear", "clear", "overcast", "rain"]
	var tod: String = tods[rng.randi() % tods.size()]; var wx: String = wxs[rng.randi() % wxs.size()]
	if not D.TOD.has(tod): tod = "day"
	if not D.WX.has(wx): wx = "clear"
	return { "key": key, "track": tr.id, "name": tr.name, "time": tod, "weather": wx, "cash": 1500, "xp": 150 }

## today's state: your best today and whether the reward is paid
static func daily_state() -> Dictionary:
	var st: Dictionary = Save.S.get("daily_trial", {})
	if st.get("key", "") != day_key(): st = { "key": day_key(), "best": 0.0, "paid": false }
	return st
