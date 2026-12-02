extends Node
## Game data: tracks, cars, upgrades, championship tiers, drivers. Autoload "D".

const HW := 7.5      # road half width (m)
const WALL := 10.5   # barrier offset from centre line (m)
const G := 9.81
const RHO := 1.2

const TRACKS := [
	{ "id": "harbour", "name": "Harbour Loop", "ground": "8fbf6a",
		"pts": [[0,0],[200,0],[290,30],[320,110],[280,190],[180,210],[100,170],[20,200],[-70,170],[-100,90],[-70,20]] },
	{ "id": "docklands", "name": "Docklands Street", "ground": "86b86a", "city": true,
		"pts": [[0,0],[220,0],[250,25],[250,120],[225,145],[140,145],[115,170],[115,250],[90,275],[-30,275],[-55,250],[-55,25],[-30,0]] },
	{ "id": "hillside", "name": "Hillside Esses", "ground": "86b862",
		"pts": [[0,0],[150,-20],[260,30],[300,120],[240,170],[260,250],[180,300],[60,260],[0,300],[-90,250],[-80,150],[-130,80],[-80,10]] },
	{ "id": "coastal", "name": "Coastal Sweep", "ground": "a6c47a",
		"pts": [[0,0],[300,0],[420,60],[440,180],[360,250],[200,230],[80,280],[-60,240],[-120,120],[-80,30]] },
	{ "id": "hairpin", "name": "Hairpin Heights", "ground": "7fb15c",
		"pts": [[0,0],[260,0],[300,40],[280,90],[120,110],[100,150],[130,190],[300,200],[340,250],[300,300],[-40,300],[-90,250],[-90,60],[-50,10]] },
]

# len/wid in metres, power kW, mass kg, cdA m², dfF/dfR = lift coefficient x area (downforce)
const CARS := [
	{ "id": "kestrel", "name": "Kestrel 1.6", "cls": "Club coupe", "price": 6000, "mass": 1100, "power": 140, "drive": "F",
		"grip": 1.0, "cdA": 0.70, "dfF": 0.04, "dfR": 0.04, "dur": 1.0, "len": 4.25, "wid": 1.72, "wb": 2.56, "spoiler": true, "maxSteer": 0.62 },
	{ "id": "vale", "name": "Vale Sport", "cls": "Sports coupe", "price": 16000, "mass": 1220, "power": 205, "drive": "R",
		"grip": 1.05, "cdA": 0.66, "dfF": 0.06, "dfR": 0.10, "dur": 1.05, "len": 4.3, "wid": 1.80, "wb": 2.6, "spoiler": true, "maxSteer": 0.6 },
	{ "id": "strata", "name": "Strata TR", "cls": "Touring sedan", "price": 34000, "mass": 1330, "power": 290, "drive": "R",
		"grip": 1.10, "cdA": 0.68, "dfF": 0.14, "dfR": 0.26, "dur": 1.15, "len": 4.6, "wid": 1.85, "wb": 2.75, "spoiler": true, "maxSteer": 0.58 },
	{ "id": "halcyon", "name": "Halcyon RS", "cls": "AWD super sedan", "price": 62000, "mass": 1450, "power": 370, "drive": "A",
		"grip": 1.15, "cdA": 0.66, "dfF": 0.20, "dfR": 0.34, "dur": 1.25, "len": 4.6, "wid": 1.88, "wb": 2.7, "spoiler": true, "maxSteer": 0.56 },
	{ "id": "apex", "name": "Apex GTR", "cls": "GT racer", "price": 115000, "mass": 1380, "power": 480, "drive": "R",
		"grip": 1.22, "cdA": 0.62, "dfF": 0.35, "dfR": 0.60, "dur": 1.3, "len": 4.5, "wid": 1.95, "wb": 2.65, "spoiler": true, "maxSteer": 0.55 },
]

const UPGRADES := [
	{ "id": "engine", "name": "Engine", "desc": "+12% power per level" },
	{ "id": "tyres", "name": "Tyres", "desc": "+5% grip per level" },
	{ "id": "brakes", "name": "Brakes", "desc": "+12% braking per level" },
	{ "id": "aero", "name": "Aero kit", "desc": "+30% downforce per level" },
	{ "id": "chassis", "name": "Chassis", "desc": "+15% crash strength per level" },
]
const MAX_UP := 4

const PAINTS := ["C80ADC", "1f6feb", "e5484d", "f5a623", "16a36a", "f2f2f2", "222831"]

const TIERS := [
	{ "name": "Club Cup", "mult": 1.0, "bonus": [4000, 2500, 1500], "ai": ["kestrel"], "aiUp": 0, "skill": [0.74, 0.84],
		"rounds": [{ "track": "harbour", "laps": 3 }, { "track": "docklands", "laps": 3 }, { "track": "hillside", "laps": 3 }] },
	{ "name": "Regional Series", "mult": 2.2, "bonus": [9000, 6000, 3500], "ai": ["kestrel", "vale"], "aiUp": 1, "skill": [0.80, 0.89],
		"rounds": [{ "track": "coastal", "laps": 3 }, { "track": "hairpin", "laps": 3 }, { "track": "harbour", "laps": 4 }] },
	{ "name": "National Touring", "mult": 4.0, "bonus": [20000, 12000, 7000], "ai": ["vale", "strata"], "aiUp": 2, "skill": [0.85, 0.93],
		"rounds": [{ "track": "docklands", "laps": 4 }, { "track": "hillside", "laps": 4 }, { "track": "hairpin", "laps": 4 }, { "track": "coastal", "laps": 4 }] },
	{ "name": "Slipstream Masters", "mult": 7.0, "bonus": [60000, 30000, 15000], "ai": ["halcyon", "apex"], "aiUp": 3, "skill": [0.89, 0.97],
		"rounds": [{ "track": "coastal", "laps": 5 }, { "track": "hairpin", "laps": 5 }, { "track": "harbour", "laps": 5 }, { "track": "docklands", "laps": 5 }] },
]

const PRIZES := [3000, 2200, 1600, 1200, 900, 700, 500, 350, 200]
const POINTS := [25, 18, 15, 12, 10, 8, 6, 4, 2]

const DRIVERS := ["Kai Mercer", "Lena Voss", "Tomas Reyes", "Aiko Tan", "Jett Harlow", "Priya Nand",
	"Oskar Lind", "Remy Duval", "Sasha Kerr", "Nico Hale", "Mara Quinn", "Dev Okafor"]
const AI_COLORS := ["1f6feb", "e5484d", "f5a623", "16a36a", "f2f2f2", "222831", "00a3bf", "8a5a2b", "ff7a00", "5c6bc0"]

const WHEEL_NAMES := ["front-left", "front-right", "rear-left", "rear-right"]
const PART_LABELS := { "bumperF": "Front bumper", "bumperR": "Rear bumper", "bonnet": "Bonnet", "spoiler": "Rear wing",
	"mirrorL": "Left mirror", "mirrorR": "Right mirror", "lightFL": "Left headlights", "lightFR": "Right headlights",
	"lightRL": "Left tail-light", "lightRR": "Right tail-light" }

# ---------- conditions: time of day x weather ----------
const TOD := {
	"morning": { "name": "Morning", "sky": ["6fa6d8", "f4d9b8"], "hemi": ["fff1e0", "5a6650", 0.85], "sun": ["ffd6a0", 1.55], "dir": [0.85, 0.42, 0.45], "fog": "e6d9c6", "fogK": [2.0, 5.6], "exp": 0.95, "mist": 0.5, "grade": [1.1, 1.05] },
	"day": { "name": "Day", "sky": ["3f8fd8", "d8ebf5"], "hemi": ["d8ecff", "4a5a3a", 0.55], "sun": ["fff0d8", 1.55], "dir": [-0.45, 1.0, 0.35], "fog": "cfe1ea", "fogK": [2.6, 6.5], "exp": 0.92, "grade": [1.18, 1.08] },
	"dusk": { "name": "Dusk", "sky": ["27396a", "f4a35a"], "hemi": ["ffdcc4", "2a2f45", 0.7], "sun": ["ffb27a", 1.75], "dir": [-0.95, 0.32, 0.25], "fog": "d2946c", "fogK": [2.2, 5.8], "exp": 1.0, "lights": true, "flood": 0.55, "grade": [1.04, 1.06] },
	"night": { "name": "Night", "sky": ["040814", "18213c"], "hemi": ["5a6ca0", "05060a", 0.16], "sun": ["a9bcff", 0.28], "dir": [0.3, 1.0, -0.4], "fog": "0a0f1c", "fogK": [1.9, 4.6], "exp": 1.15, "lights": true, "flood": 1.0, "stars": true, "grade": [0.82, 1.1] },
}
const WX := {
	"clear": { "name": "Clear", "grip": 1.0 },
	"overcast": { "name": "Overcast", "grip": 0.97, "dim": 0.35, "hemiK": 1.35, "sky": ["7c8792", "c6cdd3"], "fog": "b7c0c6", "fogK": 0.8, "mix": 0.8 },
	"rain": { "name": "Rain", "grip": 0.8, "wet": true, "dim": 0.12, "hemiK": 1.2, "sky": ["434c56", "7b858f"], "fog": "77818b", "fogK": 0.5, "mix": 0.95, "mist": 0.3, "grade": [0.8, 1.06], "expK": 0.9 },
}

func car_by_id(id: String) -> Dictionary:
	for c in CARS:
		if c.id == id: return c
	return CARS[0]

func track_by_id(id: String) -> Dictionary:
	for t in TRACKS:
		if t.id == id: return t
	return TRACKS[0]

func col(hex: String) -> Color:
	return Color.html(hex)

func lin(hex: String) -> Color:
	return Color.html(hex).srgb_to_linear()

func mixc(a: String, b: String, k: float) -> Color:
	return Color.html(a).lerp(Color.html(b), k)

## Combine time of day and weather into one set of lighting/atmosphere values.
func conditions(tod: String, wx: String) -> Dictionary:
	var T0: Dictionary = TOD.get(tod, TOD.day)
	var X: Dictionary = WX.get(wx, WX.clear)
	var C := T0.duplicate(true)
	var night := tod == "night"
	var mixK: float = X.get("mix", 0.0) * (0.35 if night else (0.6 if tod == "dusk" else 1.0))
	var sky0 := Color.html(T0.sky[0]); var sky1 := Color.html(T0.sky[1]); var fog := Color.html(T0.fog)
	if X.has("sky"):
		sky0 = sky0.lerp(Color.html("0a0e18" if night else X.sky[0]), mixK)
		sky1 = sky1.lerp(Color.html("1c222e" if night else X.sky[1]), mixK)
		fog = fog.lerp(Color.html("10151f" if night else X.fog), mixK)
	C.sky_top = sky0; C.sky_hor = sky1; C.fog_col = fog
	C.sun_col = Color.html(T0.sun[0]); C.sun_e = float(T0.sun[1])
	if X.has("dim"): C.sun_e *= (0.6 if night else X.dim + (1.0 - X.dim) * (1.0 - mixK))
	C.hemi_sky = Color.html(T0.hemi[0]); C.hemi_gnd = Color.html(T0.hemi[1]); C.hemi_e = float(T0.hemi[2])
	if X.has("hemiK"): C.hemi_e *= (1.1 if night else X.hemiK)
	var fk: Array = T0.fogK.duplicate()
	if X.has("fogK"): fk = [fk[0] * X.fogK, fk[1] * X.fogK]
	C.fogK = fk
	C.grip = X.grip; C.wet = X.get("wet", false); C.lights = T0.get("lights", false) or C.wet; C.night = night
	C.mist = maxf(T0.get("mist", 0.0), X.get("mist", 0.0)); C.flood = T0.get("flood", 0.0 if not C.wet else 0.35)
	var gr: Array = T0.grade.duplicate()
	if X.has("grade"): gr = [gr[0] * X.grade[0], gr[1] * X.grade[1]]
	C.grade = gr
	if X.has("expK"): C.exp = T0.exp * X.expK
	if C.wet: C.hemi_sky = C.hemi_sky.lerp(Color.html("b4bec8"), 0.3 if night else 0.7)
	C.dark = 1.0 if night else (0.65 if tod == "dusk" else (0.3 if C.wet else 0.15))
	C.name = T0.name + ("" if wx == "clear" else " · " + X.name)
	C.tod = tod; C.wx = wx
	C.dir = Vector3(T0.dir[0], T0.dir[1], T0.dir[2]).normalized()
	C.stars = T0.get("stars", false)
	return C

func random_weather() -> String:
	var r := randf()
	return "clear" if r < 0.55 else ("overcast" if r < 0.78 else "rain")

func random_time() -> String:
	var r := randf()
	return "day" if r < 0.4 else ("morning" if r < 0.6 else ("dusk" if r < 0.8 else "night"))

func fmt_time(t) -> String:
	if t == null: return "—"
	var m := int(t / 60.0); var s: float = t - m * 60
	return "%d:%s%.2f" % [m, "0" if s < 10 else "", s]

func money(n) -> String:
	var v := int(round(n)); var s := str(absi(v)); var out := ""
	while s.length() > 3:
		out = "," + s.substr(s.length() - 3) + out; s = s.substr(0, s.length() - 3)
	return ("-" if v < 0 else "") + "$" + s + out
