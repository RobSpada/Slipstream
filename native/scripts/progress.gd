class_name Progress
extends RefCounted
## Progression: driver level (XP from every race), the cosmetics locker, daily & weekly challenges and the daily
## streak. All state lives in Save.S; award() is called once per finished race and returns what was earned so the
## results screen can show it.

const MAX_LEVEL := 50

# ------------------------------------------------------------------ cosmetics
# source: "free" (always owned), "lvl" (unlocked by reaching that level), "shop" (buy with cash),
# "weekly" (only from weekly challenges)
const COS := [
	# extra paints (the 7 base paints are free); also usable as the livery's second colour
	{ "id": "p_teal", "cat": "paint", "name": "Teal", "val": "12b5b0", "src": "lvl", "lvl": 2 },
	{ "id": "p_coral", "cat": "paint", "name": "Coral", "val": "ff7a6b", "src": "shop", "price": 1500 },
	{ "id": "p_lime", "cat": "paint", "name": "Lime", "val": "9be22d", "src": "lvl", "lvl": 5 },
	{ "id": "p_sky", "cat": "paint", "name": "Sky", "val": "7ec8ff", "src": "shop", "price": 1500 },
	{ "id": "p_lav", "cat": "paint", "name": "Lavender", "val": "b28dff", "src": "lvl", "lvl": 9 },
	{ "id": "p_gold", "cat": "paint", "name": "Gold", "val": "e0b02c", "src": "lvl", "lvl": 15 },
	{ "id": "p_mint", "cat": "paint", "name": "Mint", "val": "8fe3c0", "src": "shop", "price": 2500 },
	{ "id": "p_rose", "cat": "paint", "name": "Rose", "val": "ff6fa8", "src": "weekly" },
	{ "id": "p_night", "cat": "paint", "name": "Midnight", "val": "2b2f6b", "src": "lvl", "lvl": 20 },
	{ "id": "p_sunset", "cat": "paint", "name": "Sunset", "val": "ff9a3c", "src": "weekly" },
	{ "id": "p_army", "cat": "paint", "name": "Olive", "val": "6b7a3a", "src": "shop", "price": 3000 },
	{ "id": "p_bronze", "cat": "paint", "name": "Bronze", "val": "b07a3a", "src": "lvl", "lvl": 26 },
	# liveries (second colour picked separately)
	{ "id": "l_none", "cat": "livery", "name": "Plain", "val": 0, "src": "free" },
	{ "id": "l_stripes", "cat": "livery", "name": "Twin stripes", "val": 1, "src": "lvl", "lvl": 3 },
	{ "id": "l_centre", "cat": "livery", "name": "Centre stripe", "val": 2, "src": "shop", "price": 2000 },
	{ "id": "l_twotone", "cat": "livery", "name": "Two-tone", "val": 3, "src": "lvl", "lvl": 6 },
	{ "id": "l_side", "cat": "livery", "name": "Side stripe", "val": 4, "src": "shop", "price": 2500 },
	{ "id": "l_split", "cat": "livery", "name": "Split", "val": 5, "src": "lvl", "lvl": 11 },
	{ "id": "l_chequer", "cat": "livery", "name": "Chequer roof", "val": 6, "src": "weekly" },
	{ "id": "l_flames", "cat": "livery", "name": "Flames", "val": 7, "src": "lvl", "lvl": 18 },
	{ "id": "l_zigzag", "cat": "livery", "name": "Lightning", "val": 8, "src": "weekly" },
	{ "id": "l_dots", "cat": "livery", "name": "Halftone", "val": 9, "src": "lvl", "lvl": 24 },
	{ "id": "l_hoops", "cat": "livery", "name": "Hoops", "val": 10, "src": "shop", "price": 6000 },
	{ "id": "l_tiger", "cat": "livery", "name": "Tiger", "val": 11, "src": "lvl", "lvl": 32 },
	# motorsport designs (pinstriped in an accent colour that's picked to stand out)
	{ "id": "l_swoosh", "cat": "livery", "name": "Swoosh", "val": 12, "src": "free" },
	{ "id": "l_lemans", "cat": "livery", "name": "Le Mans", "val": 13, "src": "free" },
	{ "id": "l_tricolore", "cat": "livery", "name": "Tricolore", "val": 14, "src": "lvl", "lvl": 4 },
	{ "id": "l_touring", "cat": "livery", "name": "Touring", "val": 15, "src": "lvl", "lvl": 8 },
	{ "id": "l_fade", "cat": "livery", "name": "Speed fade", "val": 16, "src": "shop", "price": 3500 },
	{ "id": "l_stock", "cat": "livery", "name": "Stock car", "val": 17, "src": "free" },
	{ "id": "l_chevron", "cat": "livery", "name": "Chevrons", "val": 18, "src": "lvl", "lvl": 14 },
	{ "id": "l_shards", "cat": "livery", "name": "Shards", "val": 19, "src": "shop", "price": 5000 },
	# wheels
	{ "id": "r_silver", "cat": "rims", "name": "Silver", "val": "ffffff", "src": "free" },
	{ "id": "r_black", "cat": "rims", "name": "Black", "val": "2a2a30", "src": "lvl", "lvl": 4 },
	{ "id": "r_white", "cat": "rims", "name": "White", "val": "f4f4f4", "src": "shop", "price": 1200 },
	{ "id": "r_gold", "cat": "rims", "name": "Gold", "val": "ffc23a", "src": "lvl", "lvl": 12 },
	{ "id": "r_mag", "cat": "rims", "name": "Magenta", "val": "e23cf0", "src": "weekly" },
	{ "id": "r_cyan", "cat": "rims", "name": "Cyan", "val": "38d8ff", "src": "shop", "price": 2500 },
	{ "id": "r_bronze", "cat": "rims", "name": "Bronze", "val": "c98a4a", "src": "lvl", "lvl": 22 },
	# tyre lettering
	{ "id": "t_white", "cat": "lettering", "name": "White", "val": "ffffff", "src": "free" },
	{ "id": "t_yellow", "cat": "lettering", "name": "Yellow", "val": "ffd23a", "src": "lvl", "lvl": 7 },
	{ "id": "t_red", "cat": "lettering", "name": "Red", "val": "ff4a4a", "src": "shop", "price": 1000 },
	{ "id": "t_mag", "cat": "lettering", "name": "Magenta", "val": "f05cff", "src": "lvl", "lvl": 14 },
	{ "id": "t_cyan", "cat": "lettering", "name": "Cyan", "val": "5ce1ff", "src": "weekly" },
	# underglow
	{ "id": "g_none", "cat": "glow", "name": "Off", "val": "", "src": "free" },
	{ "id": "g_mag", "cat": "glow", "name": "Magenta", "val": "e23cf0", "src": "lvl", "lvl": 8 },
	{ "id": "g_cyan", "cat": "glow", "name": "Cyan", "val": "38d8ff", "src": "shop", "price": 4000 },
	{ "id": "g_lime", "cat": "glow", "name": "Lime", "val": "7dff4a", "src": "weekly" },
	{ "id": "g_orange", "cat": "glow", "name": "Orange", "val": "ff8a1c", "src": "lvl", "lvl": 16 },
	{ "id": "g_white", "cat": "glow", "name": "Ice", "val": "e8f4ff", "src": "lvl", "lvl": 28 },
	{ "id": "g_red", "cat": "glow", "name": "Red", "val": "ff3030", "src": "shop", "price": 5000 },
]
## sponsor stickers (tex/sponsors.png, in this order): free to pick, -1 = none
const SPONSORS := ["Kestrel Tyres", "Volta Oil", "Rebel Sector", "Slipstream", "Nova Fuel", "Apex Brakes", "Halcyon", "Strata Energy"]
const CATS := [["paint", "Paint"], ["livery", "Livery"], ["p2", "Livery colour"], ["rims", "Wheels"], ["lettering", "Tyre lettering"], ["glow", "Underglow"]]

static func item(id: String) -> Dictionary:
	for c in COS:
		if c.id == id: return c
	return {}

static func owned(id: String) -> bool:
	var c := item(id)
	if c.is_empty(): return false
	if c.src == "free": return true
	if c.src == "lvl" and level() >= c.lvl: return true
	return id in Save.S.get("cos", [])

static func grant(id: String) -> void:
	if not Save.S.has("cos"): Save.S.cos = []
	if not id in Save.S.cos: Save.S.cos.append(id)

## all paint colours the player can use (base + unlocked)
static func paints() -> Array:
	var out: Array = D.PAINTS.duplicate()
	for c in COS:
		if c.cat == "paint" and owned(c.id): out.append(c.val)
	return out

static func default_style() -> Dictionary:
	return { "liv": 0, "p2": "f2f2f2", "rim": "ffffff", "txt": "ffffff", "glow": "", "sh": 3, "ss": 0 }

static func style_of(car_save: Dictionary) -> Dictionary:
	var s := default_style()
	var st = car_save.get("style")
	if st is Dictionary:
		for k in st: s[k] = st[k]
	return s

# ------------------------------------------------------------------ levels
static func need(lv: int) -> int:     # XP to go from lv to lv + 1
	return 300 + 120 * (lv - 1)

static func level() -> int: return int(Save.S.get("level", 1))
static func xp() -> int: return int(Save.S.get("xp", 0))

static func level_cash(lv: int) -> int: return 250 + 75 * lv

## items that come free with a level
static func level_items(lv: int) -> Array:
	var out := []
	for c in COS:
		if c.src == "lvl" and c.lvl == lv: out.append(c)
	return out

static func add_xp(n: int, rep: Dictionary) -> void:
	var lv := level(); var x := xp() + n
	while lv < MAX_LEVEL and x >= need(lv):
		x -= need(lv); lv += 1
		var cash := level_cash(lv); Save.S.money += cash
		rep.levels.append({ "lv": lv, "cash": cash, "items": level_items(lv).map(func(c): return c.name + " (" + cat_name(c.cat) + ")") })
	Save.S.level = lv; Save.S.xp = x if lv < MAX_LEVEL else 0

static func cat_name(cat: String) -> String:
	for c in CATS:
		if c[0] == cat: return c[1]
	return cat

# ------------------------------------------------------------------ challenges
const DAILY := [
	{ "t": "races", "n": [2, 3], "txt": "Finish %d races", "cum": true },
	{ "t": "podium", "n": [1, 2], "txt": "Finish on the podium %d times", "cum": true },
	{ "t": "top5_track", "n": [1], "txt": "Finish top 5 at %s" },
	{ "t": "overtakes", "n": [5, 7], "txt": "Make %d overtakes in one race" },
	{ "t": "clean", "n": [4, 6], "txt": "Drive %d clean laps", "cum": true },
	{ "t": "wet", "n": [1], "txt": "Finish a race in the rain" },
	{ "t": "night", "n": [1], "txt": "Finish a race at night" },
	{ "t": "gain", "n": [3, 4], "txt": "Gain %d places from your grid slot" },
]
const WEEKLY := [
	{ "t": "wins", "n": [3, 4], "txt": "Win %d races", "cum": true },
	{ "t": "win_track", "n": [1], "txt": "Win at %s" },
	{ "t": "fastest", "n": [2, 3], "txt": "Set the race's fastest lap %d times", "cum": true },
	{ "t": "overtakes_total", "n": [35, 50], "txt": "Make %d overtakes", "cum": true },
	{ "t": "clean_race", "n": [1], "txt": "Finish a race with every lap clean (3+ laps)" },
	{ "t": "tidy_podium", "n": [1], "txt": "Podium with almost no damage" },
	{ "t": "career", "n": [3, 4], "txt": "Complete %d career rounds", "cum": true },
	{ "t": "win_wet", "n": [1], "txt": "Win a race in the rain" },
]

static func day_key(off := 0) -> String:
	var t := int(Time.get_unix_time_from_system() + Time.get_time_zone_from_system().bias * 60) + off * 86400
	var d := Time.get_date_dict_from_unix_time(t)
	return "%04d-%02d-%02d" % [d.year, d.month, d.day]

static func week_key() -> String:
	var t := int(Time.get_unix_time_from_system() + Time.get_time_zone_from_system().bias * 60)
	return "w%d" % int(floor((t / 86400.0 + 3.0) / 7.0))    # weeks start on Monday

static func _make(pool: Array, seed_s: String, count: int) -> Array:
	var R := RandomNumberGenerator.new(); R.seed = hash(seed_s)
	var idx := range(pool.size()); var out := []
	for k in count:
		var j: int = idx[R.randi_range(0, idx.size() - 1)]; idx.erase(j)
		var p: Dictionary = pool[j]
		var n: int = p.n[R.randi_range(0, p.n.size() - 1)]
		var trk: Dictionary = D.TRACKS[R.randi_range(0, D.TRACKS.size() - 1)]
		var txt: String = p.txt % (trk.name if "%s" in p.txt else n) if "%" in p.txt else p.txt
		out.append({ "t": p.t, "n": n, "track": trk.id, "txt": txt, "cum": p.get("cum", false), "prog": 0, "done": false })
	return out

## refresh daily / weekly challenges when the day or week has turned
static func refresh() -> void:
	if not Save.S.has("ch") or not (Save.S.ch is Dictionary): Save.S.ch = {}
	var ch: Dictionary = Save.S.ch
	var dk := day_key(); var wk := week_key()
	if ch.get("day", "") != dk: ch.day = dk; ch.daily = _make(DAILY, "d" + dk, 3)
	if ch.get("week", "") != wk: ch.week = wk; ch.weekly = _make(WEEKLY, wk, 3)

static func daily_reward(c: Dictionary) -> Dictionary: return { "cash": 600 + 150 * (["overtakes", "gain", "top5_track"].count(c.t)), "xp": 200 }
static func weekly_reward() -> Dictionary: return { "cash": 3000, "xp": 600, "item": true }

## how much a race moves a challenge on
static func _step(c: Dictionary, s: Dictionary) -> int:
	var fin: bool = not s.dnf
	# a time trial is a race of one: it can't count towards wins, podiums, overtakes or fastest laps
	if s.mode == "trial" and not c.t in ["races", "clean", "wet", "night"]: return 0
	match c.t:
		"races": return 1 if fin else 0
		"podium": return 1 if fin and s.pos <= 3 else 0
		"top5_track": return 1 if fin and s.pos <= 5 and s.track == c.track else 0
		"overtakes": return 1 if s.overtakes >= c.n else 0
		"clean": return s.clean
		"wet": return 1 if fin and s.weather == "rain" else 0
		"night": return 1 if fin and s.time == "night" else 0
		"gain": return 1 if fin and s.grid - s.pos >= c.n else 0
		"wins": return 1 if fin and s.pos == 1 else 0
		"win_track": return 1 if fin and s.pos == 1 and s.track == c.track else 0
		"fastest": return 1 if s.fastest else 0
		"overtakes_total": return s.overtakes
		"clean_race": return 1 if fin and s.laps >= 3 and s.clean >= s.laps else 0
		"tidy_podium": return 1 if fin and s.pos <= 3 and s.dmg < 0.03 else 0
		"career": return 1 if fin and s.mode == "career" else 0
		"win_wet": return 1 if fin and s.pos == 1 and s.weather == "rain" else 0
	return 0

static func _weekly_item() -> Dictionary:
	var pool := COS.filter(func(c): return c.src == "weekly" and not owned(c.id))
	if pool.is_empty(): pool = COS.filter(func(c): return c.src == "shop" and not owned(c.id))
	if pool.is_empty(): return {}
	return pool[randi() % pool.size()]

# ------------------------------------------------------------------ the race payout
static func race_xp(s: Dictionary) -> Array:
	var L := []
	if s.mode == "trial":
		# time trials: no positions to win; laps driven and clean laps count
		L.append(["Time trial run", 40])
		if s.clean > 0: L.append(["%d clean laps" % s.clean, s.clean * 20])
		return L
	if s.dnf:
		L.append(["Took part", 40]); return L
	L.append(["Finished P%d" % s.pos, 50 + (s.field - s.pos + 1) * 30])
	if s.pos <= 3: L.append(["Podium" if s.pos > 1 else "Win", [120, 70, 40][s.pos - 1]])
	if s.overtakes > 0: L.append(["%d overtakes" % s.overtakes, mini(s.overtakes, 15) * 15])
	if s.clean > 0: L.append(["%d clean laps" % s.clean, s.clean * 20])
	if s.fastest: L.append(["Fastest lap", 60])
	return L

static func award(s: Dictionary, tier_mult := 1.0) -> Dictionary:
	refresh()
	var rep := { "xp_lines": [], "xp": 0, "levels": [], "challenges": [], "streak": 0, "streak_cash": 0, "cash": 0 }
	var lines := race_xp(s)
	var mult := 1.25 if s.mode == "career" else 1.0
	var tot := 0
	for l in lines: tot += l[1]
	tot = int(round(tot * mult))
	if mult > 1.0: lines.append(["Career bonus ×1.25", 0])
	rep.xp_lines = lines; rep.xp = tot
	# daily streak: the first race of each day
	var st: Dictionary = Save.S.get("streak", { "day": "", "n": 0 })
	var dk := day_key()
	if st.get("day", "") != dk:
		st.n = (int(st.get("n", 0)) + 1) if st.get("day", "") == day_key(-1) else 1
		st.day = dk
		rep.streak = st.n; rep.streak_cash = 200 * mini(st.n, 7); Save.S.money += rep.streak_cash
	Save.S.streak = st
	# challenges
	var extra_xp := 0
	for grp in [["daily", false], ["weekly", true]]:
		for c in Save.S.ch[grp[0]]:
			if c.done: continue
			var stp := _step(c, s)
			if stp <= 0: continue
			c.prog = mini(c.n, c.prog + stp) if c.cum else (c.n if stp > 0 else c.prog)
			if c.prog >= c.n:
				c.done = true
				var rw := weekly_reward() if grp[1] else daily_reward(c)
				Save.S.money += rw.cash; extra_xp += rw.xp
				var got := ""
				if rw.get("item", false):
					var it := _weekly_item()
					if not it.is_empty(): grant(it.id); got = it.name + " (" + cat_name(it.cat) + ")"
				rep.challenges.append({ "txt": c.txt, "weekly": grp[1], "cash": rw.cash, "xp": rw.xp, "item": got })
	add_xp(tot + extra_xp, rep)
	Save.save()
	return rep

# ---------------- career: sponsor objectives and the season rival ----------------
# Each career round carries three sponsor objectives, paid on top of prize money: always "beat your rival", plus
# two drawn for the round (seeded, so they don't change when you leave the screen and come back).
const OBJ := [
	["podium", "Finish on the podium", 0.3],
	["top5", "Finish in the top 5", 0.15],
	["clean", "Finish with under 15% damage", 0.18],
	["gain", "Gain 3 places from your grid slot", 0.18],
	["pass", "Make 5 overtakes", 0.15],
	["lead", "Lead a lap at the line", 0.22],
	["fast", "Set the fastest lap", 0.22],
	["perfect", "Hit a PERFECT pit stop", 0.2],
]

## the season's rival: the quickest driver in the field (picked once, kept in the save)
static func rival_of(ch: Dictionary) -> String:
	if str(ch.get("rival", "")) != "": return ch.rival
	var best := ""; var bs := -1.0
	for d in ch.drivers:
		if float(d.get("skill", 0.0)) > bs: bs = float(d.get("skill", 0.0)); best = d.name
	ch["rival"] = best
	return best

## the next round's plan (weather, time of day, objectives), made once per round
static func round_plan(ch: Dictionary, oval: bool) -> Dictionary:
	var pl = ch.get("next")
	if pl is Dictionary and int(pl.get("round", -1)) == int(ch.round): return pl
	var rng := RandomNumberGenerator.new(); rng.seed = hash(str(ch.tier) + ":" + str(ch.round) + ":" + str(ch.get("seed", 0)))
	var pool := []
	for o in OBJ:
		if o[0] == "perfect" and not oval: continue
		pool.append(o[0])
	for k in range(pool.size() - 1, 0, -1):
		var j := rng.randi_range(0, k); var tmp = pool[k]; pool[k] = pool[j]; pool[j] = tmp
	# (podium and top 5 together would just pay twice for one result)
	var pick := []
	for id in pool:
		if pick.size() >= 2: break
		if (id == "podium" and pick.has("top5")) or (id == "top5" and pick.has("podium")): continue
		pick.append(id)
	var r := rng.randf(); var wx := "clear" if r < 0.55 else ("overcast" if r < 0.78 else "rain")
	r = rng.randf(); var tod := "day" if r < 0.4 else ("morning" if r < 0.6 else ("dusk" if r < 0.8 else "night"))
	pl = { "round": int(ch.round), "weather": wx, "time": tod, "obj": ["rival"] + pick }
	ch["next"] = pl
	return pl

static func obj_text(id: String, rival: String) -> String:
	if id == "rival": return "Finish ahead of your rival, " + rival
	for o in OBJ: if o[0] == id: return o[1]
	return id

static func obj_bonus(id: String, win_prize: float) -> int:
	var f := 0.25
	for o in OBJ: if o[0] == id: f = o[2]
	return int(round(win_prize * f / 50.0)) * 50

## did this race meet the objective? (s = the race stats, out = the race result)
static func obj_met(id: String, s: Dictionary, out: Dictionary, rival: String) -> bool:
	if out.dnf: return false
	match id:
		"podium": return int(s.pos) <= 3
		"top5": return int(s.pos) <= 5
		"clean": return float(s.dmg) < 0.15
		"gain": return int(s.pos) <= int(s.grid) - 3
		"pass": return int(s.overtakes) >= 5
		"lead": return int(s.get("led", 0)) >= 1
		"fast": return bool(s.fastest)
		"perfect": return int(s.get("perfect", 0)) >= 1
		"rival":
			for r in out.results:
				if r.name == rival: return r.dnf or int(r.pos) > int(s.pos)
			return true
	return false
