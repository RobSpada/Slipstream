class_name Trial
## Time trials: your best lap on each track (with a ghost of it to race), bronze/silver/gold medal times, and the
## daily race - one track, time of day and weather for everyone each day, with a target and a reward.

const SAVE := "user://trials.cfg"
const GHOST_DT := 0.05            # a ghost sample every 50 ms of lap time: [x, y, heading, track index]
const MEDALS := ["", "Bronze", "Silver", "Gold"]
const MEDAL_COL := ["", "c9824a", "aab4c0", "f2b81c"]
const MEDAL_CASH := [0, 400, 800, 1500]   # paid once per track, for each new medal reached
## medal times against the reference lap (a fast AI lap in the same car, see tester --reftimes)
const MEDAL_K := [0.0, 1.09, 1.02, 0.97]

## reference laps, seconds: a fast AI driver in each car (no upgrades, dry, daytime), measured by tester --reftimes
## and smoothed across cars (lap time ~ (power/weight)^-0.153, the fit over all tracks)
const REF := {
	"alpine/apex": 36.00,
	"alpine/halcyon": 37.81,
	"alpine/kestrel": 41.87,
	"alpine/strata": 38.87,
	"alpine/vale": 40.51,
	"ardenne/apex": 38.42,
	"ardenne/halcyon": 41.44,
	"ardenne/kestrel": 46.59,
	"ardenne/strata": 42.85,
	"ardenne/vale": 44.15,
	"coastal/apex": 42.86,
	"coastal/halcyon": 45.24,
	"coastal/kestrel": 50.88,
	"coastal/strata": 47.39,
	"coastal/vale": 48.67,
	"docklands/apex": 44.58,
	"docklands/halcyon": 46.73,
	"docklands/kestrel": 52.19,
	"docklands/strata": 49.71,
	"docklands/vale": 52.02,
	"hairpin/apex": 37.82,
	"hairpin/halcyon": 39.87,
	"hairpin/kestrel": 45.60,
	"hairpin/strata": 41.60,
	"hairpin/vale": 43.51,
	"harbour/apex": 31.96,
	"harbour/halcyon": 34.36,
	"harbour/kestrel": 39.45,
	"harbour/strata": 34.57,
	"harbour/vale": 36.34,
	"hillside/apex": 37.87,
	"hillside/halcyon": 39.99,
	"hillside/kestrel": 45.39,
	"hillside/strata": 41.71,
	"hillside/vale": 42.74,
	"oval_bowl/apex": 18.09,
	"oval_bowl/halcyon": 19.05,
	"oval_bowl/kestrel": 21.38,
	"oval_bowl/strata": 19.62,
	"oval_bowl/vale": 20.40,
	"oval_speedway/apex": 41.40,
	"oval_speedway/halcyon": 44.00,
	"oval_speedway/kestrel": 50.23,
	"oval_speedway/strata": 45.44,
	"oval_speedway/vale": 47.63,
	"oval_super/apex": 40.00,
	"oval_super/halcyon": 42.79,
	"oval_super/kestrel": 50.10,
	"oval_super/strata": 44.27,
	"oval_super/vale": 46.57,
	"parco/apex": 34.22,
	"parco/halcyon": 37.27,
	"parco/kestrel": 41.62,
	"parco/strata": 38.08,
	"parco/vale": 39.41,
	"rally_canyon/apex": 97.32,
	"rally_canyon/halcyon": 100.90,
	"rally_canyon/kestrel": 110.53,
	"rally_canyon/strata": 103.88,
	"rally_canyon/vale": 107.51,
	"rally_forest/apex": 95.17,
	"rally_forest/halcyon": 100.45,
	"rally_forest/kestrel": 107.80,
	"rally_forest/strata": 101.54,
	"rally_forest/vale": 103.87,
	"rally_snow/apex": 84.14,
	"rally_snow/halcyon": 86.89,
	"rally_snow/kestrel": 94.96,
	"rally_snow/strata": 90.21,
	"rally_snow/vale": 93.54,
	"sands/apex": 44.06,
	"sands/halcyon": 46.59,
	"sands/kestrel": 51.72,
	"sands/strata": 47.37,
	"sands/vale": 50.06,
	"serra/apex": 48.58,
	"serra/halcyon": 49.42,
	"serra/kestrel": 55.95,
	"serra/strata": 51.73,
	"serra/vale": 53.23,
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
