class_name ArenaRivals
extends RefCounted
## Rival pilots for the Ranked Ring and the exhibition card: generated
## deterministically from a pool seed (names, looks, builds from PartDB that
## pass the build budgets), plus weight classes and Elo math.
##
## Every rival fields a full build (head and AI chip included) and owns its
## parts as instances (condition, fusion stars, refine), so the Ring fights
## them exactly like it fights you. Their Elo is calibrated from real sim
## strength by ArenaCalibration (1000 = the free starter build).
##
## Ring divisions cap the part tiers of the rivals you can draw
## (FameRank.rival_max_tier; playtest 2 ECON-3). The open roster is rolled
## from every tier, so league rivals with capped builds are added after the
## champions to fill the low divisions in every weight class.

const POOL_SIZE := 24
## League rivals with tier-capped builds, picked for fair matchups by
## tests/arena_leagues.tscn. Ids "L<cap>_<n>".
const LEAGUES_PATH := "res://data/hub/arena_leagues.json"
const START_ELO := 1000
const ELO_K := 32.0
const CLASSES: Array[String] = ["Light", "Middle", "Heavy"]
const LIGHT_MAX := 60.0
const MIDDLE_MAX := 90.0

const FIRST: Array[String] = [
	"Rust", "Volt", "Grim", "Hex", "Iron", "Neon", "Slag", "Torque", "Brass", "Cinder",
	"Echo", "Fuse", "Gear", "Jolt", "Kilo", "Lumen", "Mag", "Nova", "Onyx", "Piston",
	"Quill", "Rivet", "Spark", "Tank", "Ultra", "Vex", "Weld", "Zinc",
]
const LAST: Array[String] = [
	"jaw", " Widow", "fang", " Baron", "maw", " Saint", "back", " Mother", "grinder", " Kid",
	"bite", " Queen", "crash", " Duke", "tooth", " Ghost", "hammer", " Viper", "wreck", " Monk",
]
const TEAMS: Array[String] = [
	"Scrapline Irregulars", "Dockside Wreckers", "Neon Foundry", "Old Smelter Crew",
	"Gutter Kings", "Tin Saints", "Slag Pit Union", "Northgate Rollers",
]


static func weight_of(lo: Dictionary) -> float:
	return float(GameState.compute_stats(lo).get("weight", 0.0))


static func weight_class(lo: Dictionary) -> String:
	var w := weight_of(lo)
	if w <= LIGHT_MAX:
		return "Light"
	if w <= MIDDLE_MAX:
		return "Middle"
	return "Heavy"


## Part ids for a slot type ("chassis", "legs", "weapon", "core"), sorted.
## tier_cap leaves out parts above that tier.
static func ids_for(slot_type: String, tier_cap: int = 99) -> Array[String]:
	var out: Array[String] = []
	for id in PartDB.parts:
		if String(PartDB.parts[id].get("slot", "")) == slot_type and not PartDB.parts[id].has("boss_drop") \
				and int(PartDB.parts[id].get("tier", 1)) <= tier_cap:
			out.append(String(id))
	out.sort()
	return out


static func build_ok(lo: Dictionary) -> bool:
	var st := GameState.compute_stats(lo)
	if (st["errors"] as Array).size() > 0:
		return false
	return float(st["weight"]) <= float(st["capacity"]) * 1.2


## Random legal build in the wanted weight class ("" = any class).
## tier_cap caps every part's tier (league rivals).
static func random_build(rng: RandomNumberGenerator, cls: String = "", tier_cap: int = 99) -> Dictionary:
	var chassis := ids_for("chassis", tier_cap)
	var legs := ids_for("legs", tier_cap)
	var weapons := ids_for("weapon", tier_cap)
	var cores := ids_for("core", tier_cap)
	var fallback := {}
	if chassis.is_empty() or legs.is_empty() or weapons.is_empty() or cores.is_empty():
		return PartDB.starter_loadout.duplicate()
	for attempt in 400:
		var lo := {
			"chassis": chassis[rng.randi_range(0, chassis.size() - 1)],
			"legs": legs[rng.randi_range(0, legs.size() - 1)],
			"weapon_l": weapons[rng.randi_range(0, weapons.size() - 1)],
			"weapon_r": weapons[rng.randi_range(0, weapons.size() - 1)] if rng.randf() > 0.12 else "",
			"core": cores[rng.randi_range(0, cores.size() - 1)],
		}
		if not build_ok(lo):
			continue
		if fallback.is_empty():
			fallback = lo
		if cls == "" or weight_class(lo) == cls:
			return lo
	return fallback if not fallback.is_empty() else PartDB.starter_loadout.duplicate()


## Adds a head and an AI chip to a base build, keeping it legal (power
## budget). Uses its own rng so the base rosters stay what they were.
static func dress_build(lo: Dictionary, rng: RandomNumberGenerator, tier_cap: int = 99) -> Dictionary:
	var out := lo.duplicate()
	for slot in ["head", "chip"]:
		if String(out.get(slot, "")) != "":
			continue
		var ids := ids_for(slot, tier_cap)
		if ids.is_empty():
			continue
		var start := rng.randi_range(0, ids.size() - 1)
		var fitted := false
		for k in ids.size():
			var trial := out.duplicate()
			trial[slot] = ids[(start + k) % ids.size()]
			if build_ok(trial):
				out = trial
				fitted = true
				break
		if not fitted:
			# Already at the weight limit: run a little overweight (slower)
			# rather than without a head; take the lightest legal part.
			var by_weight := ids.duplicate()
			by_weight.sort_custom(func(x: String, y: String) -> bool: return float(PartDB.get_part(x).get("weight", 0)) < float(PartDB.get_part(y).get("weight", 0)))
			for id in by_weight:
				var trial := out.duplicate()
				trial[slot] = id
				if (GameState.compute_stats(trial)["errors"] as Array).is_empty():
					out = trial
					break
	return out


## Owned-part instances for a rival build: slot -> {id, condition, stars, refine, affixes}.
## Generated rivals run on worn parts (condition 55-100%) with the odd
## fusion star; champions bring upgrades from their JSON entry.
static func rival_instances(lo: Dictionary, rng: RandomNumberGenerator, upgrade: Dictionary = {}) -> Dictionary:
	var out := {}
	for slot in PartDB.SLOTS:
		var id := String(lo.get(slot, ""))
		if id == "":
			continue
		var inst := {"uid": "", "id": id, "condition": 1.0, "stars": 0, "refine": 0, "affixes": []}
		if upgrade.is_empty():
			inst["condition"] = snappedf(rng.randf_range(0.55, 1.0), 0.01)
			if rng.randf() < 0.12:
				inst["stars"] = 1
		else:
			inst["condition"] = float(upgrade.get("condition", 1.0))
			inst["stars"] = int(upgrade.get("stars", 0))
			inst["refine"] = int(upgrade.get("refine", 0))
		if String(PartDB.get_part(id).get("slot", "")) == "chip":
			inst["condition"] = 1.0
		out[slot] = inst
	return out


## Highest part tier in a build.
static func max_tier(lo: Dictionary) -> int:
	var t := 0
	for slot in lo:
		var id := String(lo[slot])
		if id != "":
			t = maxi(t, int(PartDB.get_part(id).get("tier", 1)))
	return t


## A rival's highest part tier (cached on the pool entry).
static func rival_tier(r: Dictionary) -> int:
	if not r.has("max_tier"):
		r["max_tier"] = max_tier(r["loadout"])
	return int(r["max_tier"])


static func build_rating(lo: Dictionary) -> int:
	return int(GameState.compute_stats(lo).get("rating", 0))


## The rival pool: an Array of Dictionaries
## {id, name, team, look, loadout, cls, elo, wins, losses, max_tier}: the
## open roster, the champions, then the capped league rivals (LEAGUES_PATH).
static func generate_pool(seed_value: int) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	var pool: Array = []
	var used := {}
	for i in POOL_SIZE:
		var cls: String = CLASSES[i % CLASSES.size()]
		var lo := random_build(rng, cls)
		var dress := RandomNumberGenerator.new()
		dress.seed = ("dress-%d-%d" % [seed_value, i]).hash()
		lo = dress_build(lo, dress)
		pool.append(_rival_entry("r%d" % i, lo, rng, dress, used))
	# Champions keep their indices right after the open roster (saved
	# exhibition cards from older saves point at them), leagues go last.
	pool.append_array(champions())
	var lrng := RandomNumberGenerator.new()
	lrng.seed = ("league-%d" % seed_value).hash()
	var per_cap := {}
	for lg in leagues():
		var cap := int(lg.get("cap", 5))
		var n := int(per_cap.get(cap, 0))
		per_cap[cap] = n + 1
		var lo: Dictionary = {}
		for slot in (lg.get("loadout", {}) as Dictionary):
			lo[String(slot)] = String(lg["loadout"][slot])
		if not build_ok(lo) or max_tier(lo) > cap:
			push_warning("ArenaRivals: league rival L%d_%d has an illegal build" % [cap, n])
			continue
		var dress := RandomNumberGenerator.new()
		dress.seed = ("dress-L%d-%d-%d" % [cap, seed_value, n]).hash()
		pool.append(_rival_entry("L%d_%d" % [cap, n], lo, lrng, dress, used))
	for r in pool:
		rival_tier(r)
	return pool


static func _rival_entry(id: String, lo: Dictionary, rng: RandomNumberGenerator, dress: RandomNumberGenerator, used: Dictionary) -> Dictionary:
	var nm := ""
	for tries in 20:
		nm = FIRST[rng.randi_range(0, FIRST.size() - 1)] + LAST[rng.randi_range(0, LAST.size() - 1)]
		if not used.has(nm):
			break
	used[nm] = true
	var elo := 900 + build_rating(lo) * 22 + rng.randi_range(-70, 70)
	var fights := rng.randi_range(4, 30)
	var win_p := clampf(0.5 + (elo - START_ELO) / 600.0, 0.15, 0.85)
	var wins := 0
	for k in fights:
		if rng.randf() < win_p:
			wins += 1
	return {
		"id": id,
		"name": nm,
		"team": TEAMS[rng.randi_range(0, TEAMS.size() - 1)],
		"look": rng.randi_range(1, 1 << 30),
		"loadout": lo,
		"insts": rival_instances(lo, dress),
		"cls": weight_class(lo),
		"elo": elo,
		"wins": wins,
		"losses": fights - wins,
	}


## League rival entries from LEAGUES_PATH: [{cap, cls, loadout}].
static func leagues() -> Array:
	var f := FileAccess.open(LEAGUES_PATH, FileAccess.READ)
	var d: Variant = JSON.parse_string(f.get_as_text()) if f else null
	return (d as Dictionary).get("leagues", []) if d is Dictionary else []


const CHAMPIONS_PATH := "res://data/hub/arena_champions.json"


## Named champions (data/hub/arena_champions.json) with fixed builds and
## high Elo. Skips any whose build fails the budgets.
static func champions() -> Array:
	var f := FileAccess.open(CHAMPIONS_PATH, FileAccess.READ)
	var d: Variant = JSON.parse_string(f.get_as_text()) if f else null
	var out: Array = []
	if not d is Dictionary:
		return out
	for c in (d as Dictionary).get("champions", []):
		var lo: Dictionary = {}
		for slot in (c["loadout"] as Dictionary):
			lo[String(slot)] = String(c["loadout"][slot])
		if not build_ok(lo):
			push_warning("ArenaRivals: champion %s has an illegal build" % c.get("name", "?"))
			continue
		out.append({
			"id": String(c["id"]), "name": String(c["name"]), "team": "CHAMPION · " + String(c.get("team", "")),
			"look": hash(String(c["name"])) & 0x3fffffff, "loadout": lo, "cls": weight_class(lo),
			"insts": rival_instances(lo, null, c.get("upgrade", {"condition": 1.0})),
			"elo": int(c.get("elo", 1400)), "wins": int(c.get("wins", 0)), "losses": int(c.get("losses", 0)),
			"champion": true, "title": String(c.get("title", "")),
		})
	return out


## Chance that a beats b.
static func expected(elo_a: float, elo_b: float) -> float:
	return 1.0 / (1.0 + pow(10.0, (elo_b - elo_a) / 400.0))


## New ratings after a fight. score_a: 1 win, 0 loss.
static func elo_update(elo_a: int, elo_b: int, score_a: float) -> Array[int]:
	var ea := expected(elo_a, elo_b)
	var da := int(round(ELO_K * (score_a - ea)))
	return [elo_a + da, elo_b - da]


## Picks an opponent index in the player's weight class with an Elo close to
## theirs (one of the three closest, varied by salt). Falls back to any class.
## allow_champions false keeps the named champions out (they wait for a
## high enough Fame rank, see FameRank.champions_open).
## tier_cap > 0 keeps rivals with parts above that tier out (the Fame
## division's cap); only if a class has none under the cap does it fall
## back to any class under the cap, then to the old rules.
## Ranked draws come from the BRACKET_SIZE closest-rated rivals in your class,
## leaving out any rated more than BRACKET_REACH above you.
const BRACKET_SIZE := 3
const BRACKET_REACH := 350


static func pick_opponent(pool: Array, cls: String, elo: int, salt: int, exclude_loadout: Dictionary = {}, allow_champions: bool = true, tier_cap: int = 0) -> int:
	var cands := bracket(pool, cls, elo, exclude_loadout, allow_champions, tier_cap)
	var n := mini(BRACKET_SIZE, cands.size())
	return int(cands[posmod(salt, n)])


## Every rival you could be matched with, closest rating first: your weight
## class (else anyone), champions only if allowed, parts no higher than
## tier_cap (the division cap) when set, and none rated more than
## BRACKET_REACH above you while enough others remain (playtest 2 RING-6).
static func bracket(pool: Array, cls: String, elo: int, exclude_loadout: Dictionary = {}, allow_champions: bool = true, tier_cap: int = 0) -> Array:
	var cands: Array = []
	for pass_n in (2 if tier_cap > 0 else 0):
		for i in pool.size():
			var r: Dictionary = pool[i]
			if not allow_champions and bool(r.get("champion", false)):
				continue
			if rival_tier(r) > tier_cap or same_build(r["loadout"], exclude_loadout):
				continue
			if pass_n == 1 or String(r["cls"]) == cls:
				cands.append(i)
		if not cands.is_empty():
			break
	if cands.is_empty():
		for i in pool.size():
			var r: Dictionary = pool[i]
			if not allow_champions and bool(r.get("champion", false)):
				continue
			if String(r["cls"]) == cls and not same_build(r["loadout"], exclude_loadout):
				cands.append(i)
	if cands.is_empty():
		for i in pool.size():
			if allow_champions or not bool((pool[i] as Dictionary).get("champion", false)):
				cands.append(i)
	if cands.is_empty():
		for i in pool.size():
			cands.append(i)
	var reachable := cands.filter(func(i: int) -> bool: return int(pool[i]["elo"]) <= elo + BRACKET_REACH)
	if reachable.size() >= BRACKET_SIZE:
		cands = reachable
	cands.sort_custom(func(x: int, y: int) -> bool:
		var dx: int = absi(int(pool[x]["elo"]) - elo)
		var dy: int = absi(int(pool[y]["elo"]) - elo)
		return dx < dy if dx != dy else x < y)
	return cands


static func same_build(a: Dictionary, b: Dictionary) -> bool:
	if a.is_empty() or b.is_empty():
		return false
	for slot in PartDB.SLOTS:
		if String(a.get(slot, "")) != String(b.get(slot, "")):
			return false
	return true


## "Light Frame / Scout Wheels / Scrap Rifle + Buzz Saw / Battery Core"
static func build_summary(lo: Dictionary) -> String:
	var weps: Array[String] = []
	for slot in ["weapon_l", "weapon_r"]:
		if String(lo.get(slot, "")) != "":
			weps.append(PartDB.part_name(String(lo[slot])))
	return "%s / %s / %s / %s" % [
		PartDB.part_name(String(lo.get("chassis", ""))), PartDB.part_name(String(lo.get("legs", ""))),
		" + ".join(weps) if weps.size() > 0 else "unarmed", PartDB.part_name(String(lo.get("core", ""))),
	]
