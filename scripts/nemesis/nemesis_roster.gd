class_name NemesisRoster
extends RefCounted
## Persistent roster of AI rival pilots (Red Yard). Each pilot has a
## generated callsign, an emblem colour/shape, a rank (1-5), a trait that
## tunes their AI, a build that upgrades with rank, the part instances they
## stole from the player, and a grudge.
##
## Static state, saved inside GameState's save under the "nemesis" key
## (GameState.save_game/load_game call to_dict/from_dict). Old saves without
## the key load an empty roster. All tuning is in data/nemesis.json.
##
## Pilot entry (Dictionary, JSON-safe):
##   id, callsign, seed, color [r,g,b], emblem, rank, trait, build {slot: id},
##   stolen [part instance + "slot"], grudge, grudge_kind ("" | nemesis | revenge),
##   kills (times they killed the player), defeats (times the player killed
##   them), encounters, retired, last_run, killed_by/learned/scars (C68,
##   how the player killed them: see NemesisAdapt)

const DATA_PATH := "res://data/nemesis.json"
const TRAITS: Array[String] = ["ambusher", "scavenger", "hunter", "duelist"]
const ARM_SLOTS: Array[String] = ["weapon_l", "weapon_r"]

static var pilots: Array = []
static var next_id: int = 1
const LEGACY_SALT := 7331
static var salt: int = LEGACY_SALT   # mixes into every pilot seed; rolled per new game, saved
static var force_salt: int = -1      # tests: >= 0 pins the salt new_game rolls
static var _data: Dictionary = {}


# ----------------------------------------------------------------- data
static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(DATA_PATH, FileAccess.READ)
		var d: Variant = JSON.parse_string(f.get_as_text()) if f else null
		_data = d if d is Dictionary else {}
	return _data


static func cfg(key: String, fallback: Variant) -> Variant:
	return data().get(key, fallback)


static func trait_cfg(t: String) -> Dictionary:
	var tr: Dictionary = data().get("traits", {})
	return tr.get(t, tr.get("hunter", {}))


static func rank_cfg(rank: int) -> Dictionary:
	var ranks: Array = data().get("ranks", [])
	if ranks.is_empty():
		return {"rank": rank, "title": "Rank %d" % rank, "bounty": 100 * rank}
	return ranks[clampi(rank, 1, ranks.size()) - 1]


static func max_rank() -> int:
	return maxi(1, (data().get("ranks", []) as Array).size())


# --------------------------------------------------------------- saving
static func reset() -> void:
	pilots = []
	next_id = 1


## Fresh roster for a new game, with a new salt so each game rolls
## different rivals (force_salt pins it for tests).
static func new_game() -> void:
	reset()
	if force_salt >= 0:
		salt = force_salt
	else:
		var r := RandomNumberGenerator.new()
		r.randomize()
		salt = r.randi() & 0x7fffffff


static func to_dict() -> Dictionary:
	return {"pilots": pilots.duplicate(true), "next_id": next_id, "salt": salt}


static func from_dict(d: Variant) -> void:
	reset()
	if not (d is Dictionary):
		salt = LEGACY_SALT
		return  # save from before nemeses: empty roster
	salt = int((d as Dictionary).get("salt", LEGACY_SALT))  # saves from before the salt was saved
	# Explicit ids first so entries missing one get fresh, unused ids.
	for p in (d as Dictionary).get("pilots", []):
		if p is Dictionary and p.has("id"):
			next_id = maxi(next_id, String(p["id"]).trim_prefix("n_").to_int() + 1)
	next_id = maxi(next_id, int((d as Dictionary).get("next_id", 1)))
	for p in (d as Dictionary).get("pilots", []):
		if p is Dictionary and String(p.get("callsign", "")) != "":
			var had_id: bool = p.has("id")
			pilots.append(_normalise(p))
			if not had_id:
				next_id += 1
	next_id = maxi(next_id, pilots.size() + 1)


## Fills missing keys so hand-edited or older entries stay usable.
static func _normalise(p: Dictionary) -> Dictionary:
	var out := p.duplicate(true)
	var defaults := {"id": "n_%d" % next_id, "seed": 0, "color": [1, 0.3, 0.3], "emblem": "skull", "rank": 1,
		"trait": "hunter", "build": {}, "stolen": [], "grudge": 0, "grudge_kind": "", "kills": 0,
		"defeats": 0, "encounters": 0, "retired": false, "last_run": 0,
		"killed_by": "", "learned": [], "scars": []}
	for k in defaults:
		if not out.has(k):
			out[k] = defaults[k]
	out["rank"] = clampi(int(out["rank"]), 1, max_rank())
	out["grudge"] = maxi(0, int(out["grudge"]))
	if not TRAITS.has(String(out["trait"])):
		out["trait"] = "hunter"
	var clean: Array = []
	for s in out["stolen"]:
		if s is Dictionary and PartDB.parts.has(String(s.get("id", ""))):
			clean.append(s)
	out["stolen"] = clean
	NemesisAdapt.normalise(out)  # C68
	return out


static func save() -> void:
	if GameState and GameState.has_method("save_game"):
		GameState.save_game()


# ------------------------------------------------------------ callsigns
## Deterministic callsign for a seed: "First Lastname" from syllables or
## "Title Noun" (e.g. "Mother Gearbox").
static func callsign_for_seed(seed: int) -> String:
	var n: Dictionary = data().get("name", {})
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var styles: Dictionary = n.get("styles", {"full": 0.7, "title": 0.3})
	if rng.randf() < float(styles.get("title", 0.3)):
		return "%s %s" % [_pick(n.get("titles", ["Old"]), rng), _pick(n.get("nouns", ["Gearbox"]), rng)]
	var pre := String(_pick(n.get("last_pre", ["Hal"]), rng))
	var post := String(_pick(n.get("last_post", ["loran"]), rng))
	if pre.length() > 1 and post.length() > 0 and pre.right(1).to_lower() == post.left(1).to_lower():
		pre = pre.left(pre.length() - 1)  # Vell + loran -> Velloran, not Vellloran
	var last := pre + post
	return "%s %s" % [_pick(n.get("first_a", ["Vex"]), rng), last]


static func _pick(arr: Array, rng: RandomNumberGenerator) -> Variant:
	return arr[rng.randi() % arr.size()] if arr.size() > 0 else ""


static func callsign_taken(cs: String) -> bool:
	for p in pilots:
		if String(p["callsign"]) == cs:
			return true
	return false


static func _seed_for(index: int) -> int:
	return absi(hash("%d:%d" % [salt, index]))


# ------------------------------------------------------------- pilots
## Creates (and adds) a new rank-1 pilot. Seeds come from the roster's
## counter so the same save always grows the same pilots.
static func new_pilot(trait_id: String = "") -> Dictionary:
	var idx := next_id
	next_id += 1
	var seed := _seed_for(idx)
	var cs := callsign_for_seed(seed)
	var tries := 0
	while callsign_taken(cs) and tries < 50:
		tries += 1
		seed = _seed_for(idx * 1000 + tries)
		cs = callsign_for_seed(seed)
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var pal: Array = data().get("palette", [[1, 0.3, 0.3]])
	var emb: Array = data().get("emblems", ["skull"])
	var t := trait_id if TRAITS.has(trait_id) else TRAITS[rng.randi() % TRAITS.size()]
	var p := {"id": "n_%d" % idx, "callsign": cs, "seed": seed, "color": pal[rng.randi() % pal.size()],
		"emblem": emb[rng.randi() % emb.size()], "rank": 1, "trait": t, "build": {}, "stolen": [],
		"grudge": 0, "grudge_kind": "", "kills": 0, "defeats": 0, "encounters": 0, "retired": false, "last_run": 0,
		"killed_by": "", "learned": [], "scars": []}
	p["build"] = build_for(p)
	p["build_v"] = build_version()
	pilots.append(p)
	return p


static func get_pilot(id: String) -> Dictionary:
	for p in pilots:
		if String(p["id"]) == id:
			return p
	return {}


static func active() -> Array:
	return pilots.filter(func(p: Dictionary) -> bool: return not bool(p["retired"]))


static func color_of(p: Dictionary) -> Color:
	var c: Array = p.get("color", [1, 0.3, 0.3])
	return Color(float(c[0]), float(c[1]), float(c[2])) if c.size() >= 3 else Color(1, 0.3, 0.3)


static func is_nemesis(p: Dictionary) -> bool:
	return int(p.get("grudge", 0)) > 0


static func rank_title(p: Dictionary) -> String:
	return String(rank_cfg(int(p.get("rank", 1))).get("title", ""))


static func bounty_for(p: Dictionary) -> int:
	return int(rank_cfg(int(p.get("rank", 1))).get("bounty", 100))


static func stolen_names(p: Dictionary) -> Array[String]:
	var out: Array[String] = []
	for s in p.get("stolen", []):
		out.append(PartDB.part_name(String(s.get("id", ""))))
	return out


# -------------------------------------------------------------- builds
## data/nemesis.json builds.build_version: bumped when the rank pools change.
static func build_version() -> int:
	return int((data().get("builds", {}) as Dictionary).get("build_version", 1))


## C33: a saved pilot whose build was rolled from older rank pools re-rolls
## it at its current rank (e.g. rank 1 starter kits from before the pools
## went up a tier). Stolen parts are kept: loadout_for fits them on top.
static func refresh_build(p: Dictionary) -> void:
	if p.is_empty() or int(p.get("build_v", 1)) >= build_version():
		return
	p["build"] = build_for(p)
	p["build_v"] = build_version()


## Loadout for the pilot's rank and trait, picked from data/nemesis.json
## pools by the pilot's seed (stable between runs at the same rank).
static func build_for(p: Dictionary) -> Dictionary:
	var b: Dictionary = data().get("builds", {})
	var rank := int(p.get("rank", 1))
	var rng := RandomNumberGenerator.new()
	rng.seed = int(p.get("seed", 0)) + rank * 7919
	var melee := bool(trait_cfg(String(p.get("trait", ""))).get("prefer_melee", false))
	var lo := {}
	lo["chassis"] = _pool_pick(b.get("chassis", []), rank, rng, "brawler_hull")
	lo["legs"] = _pool_pick(b.get("legs", []), rank, rng, "walker_legs")
	var wkey := "melee_weapons" if melee else "weapons"
	lo["weapon_l"] = _pool_pick(b.get(wkey, []), rank, rng, "scrap_rifle")
	lo["weapon_r"] = _pool_pick(b.get(wkey, []), rank, rng, "buzz_saw")
	lo["core"] = _pool_pick(b.get("core", []), rank, rng, "reactor_core")
	return lo


static func _pool_pick(pools: Array, rank: int, rng: RandomNumberGenerator, fallback: String) -> String:
	if pools.is_empty():
		return fallback
	var pool: Array = pools[clampi(rank, 1, pools.size()) - 1]
	var valid := pool.filter(func(id: Variant) -> bool: return PartDB.parts.has(String(id)))
	if valid.is_empty():
		return fallback
	return String(valid[rng.randi() % valid.size()])


## The loadout and part instances a pilot takes into a run: their rank
## build with stolen parts fitted into the slots they came from (the newest
## steal wins a slot). Stolen parts that don't fit a rival slot (AI chips)
## ride along as cargo. Returns {loadout, instances, cargo}.
static func loadout_for(p: Dictionary) -> Dictionary:
	var lo: Dictionary = (p.get("build", {}) as Dictionary).duplicate()
	if lo.is_empty():
		lo = build_for(p)
	var insts := {}
	var cargo: Array = []
	for s in p.get("stolen", []):
		var inst: Dictionary = (s as Dictionary).duplicate(true)
		var slot := String(inst.get("slot", ""))
		var part_slot := String(PartDB.get_part(String(inst["id"])).get("slot", ""))
		if part_slot == "weapon" and not ARM_SLOTS.has(slot):
			slot = "weapon_r"
		if lo.has(slot) or ARM_SLOTS.has(slot) or (PartDB.SLOTS.has(slot) and slot != "chip"):  # optional slots (head) fit too
			if insts.has(slot):
				cargo.append(insts[slot])
			lo[slot] = String(inst["id"])
			insts[slot] = inst
		else:
			cargo.append(inst)
	return {"loadout": lo, "instances": insts, "cargo": cargo}


# ------------------------------------------------------------- outcomes
## The pilot killed the player: rank up, grudge up, keep the stolen part.
static func on_killed_player(p: Dictionary, stolen: Dictionary, run_no: int = 0) -> void:
	if p.is_empty():
		return
	p["rank"] = mini(max_rank(), int(p["rank"]) + 1)
	p["grudge"] = int(p["grudge"]) + 1
	p["grudge_kind"] = "nemesis"
	p["kills"] = int(p["kills"]) + 1
	p["last_run"] = run_no
	p["build"] = build_for(p)
	p["build_v"] = build_version()
	if not stolen.is_empty():
		var st: Array = p["stolen"]
		st.append(stolen.duplicate(true))
		var cap := int(cfg("max_stolen", 3))
		while st.size() > cap:
			st.pop_front()  # fenced: the oldest steal is gone for good


## The player destroyed the pilot. Returns {bounty, retired, revenge,
## was_nemesis, rank}. bounty is only owed for nemeses (grudge > 0).
## how = {kind, slot} of the killing blow (C68: the pilot adapts to it).
static func on_killed_by_player(p: Dictionary, rng: RandomNumberGenerator, how: Dictionary = {}) -> Dictionary:
	var res := {"bounty": 0, "retired": false, "revenge": false, "was_nemesis": false, "rank": int(p.get("rank", 1))}
	if p.is_empty():
		return res
	res["was_nemesis"] = is_nemesis(p)
	if res["was_nemesis"]:
		res["bounty"] = bounty_for(p)
	p["defeats"] = int(p["defeats"]) + 1
	NemesisAdapt.record(p, how)
	p["stolen"] = []
	p["grudge"] = 0
	p["grudge_kind"] = ""
	if bool(res["was_nemesis"]):
		p["rank"] = maxi(1, int(p["rank"]) - 1)
		p["build"] = build_for(p)
		p["build_v"] = build_version()
	if int(p["defeats"]) >= int(cfg("retire_after_defeats", 3)):
		p["retired"] = true
		res["retired"] = true
		return res
	if rng.randf() < revenge_chance(p):
		p["grudge"] = 1
		p["grudge_kind"] = "revenge"
		res["revenge"] = true
	return res


static func revenge_chance(p: Dictionary) -> float:
	var r: Dictionary = data().get("revenge", {})
	var c := float(r.get("base_chance", 0.25)) + float(r.get("per_rank", 0.05)) * (int(p.get("rank", 1)) - 1)
	c += float(trait_cfg(String(p.get("trait", ""))).get("revenge_bias", 0.0))
	return clampf(c, 0.0, 0.95)


## Someone else destroyed the pilot: stolen parts fall into the wreck.
static func on_killed_by_other(p: Dictionary) -> void:
	if not p.is_empty():
		p["stolen"] = []


# ------------------------------------------------------------- spawning
static func spawn_chance(p: Dictionary) -> float:
	var s: Dictionary = data().get("spawn", {})
	if not is_nemesis(p):
		return 0.0
	return minf(float(s.get("max_chance", 0.95)), float(s.get("nemesis_base_chance", 0.45)) + float(s.get("chance_per_grudge", 0.2)) * int(p["grudge"]))


## Picks the roster pilot for the next rival link-in. Nemeses roll first
## (highest grudge first, chance per grudge); otherwise an existing pilot
## is reused (reuse_chance) or a new one is generated. exclude: pilot ids
## already in this run.
static func pick_for_spawn(rng: RandomNumberGenerator, exclude: Array) -> Dictionary:
	var nem := roll_nemesis(rng, exclude)
	if not nem.is_empty():
		return nem
	var pool: Array = active().filter(func(p: Dictionary) -> bool: return not exclude.has(String(p["id"])))
	var calm := pool.filter(func(p: Dictionary) -> bool: return not is_nemesis(p))
	var s: Dictionary = data().get("spawn", {})
	var room := active().size() < int(cfg("roster_max", 10))
	if calm.size() > 0 and (not room or rng.randf() < float(s.get("reuse_chance", 0.55))):
		calm.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return String(a["id"]) < String(b["id"]))
		return calm[rng.randi() % calm.size()]
	if room:
		return new_pilot(TRAITS[rng.randi() % TRAITS.size()])
	return {}


## The nemesis roll on its own: grudge pilots (highest grudge first) each
## roll their spawn chance. Returns the first that passes, or {}.
static func roll_nemesis(rng: RandomNumberGenerator, exclude: Array) -> Dictionary:
	var grudges: Array = active().filter(func(p: Dictionary) -> bool: return is_nemesis(p) and not exclude.has(String(p["id"])))
	grudges.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return int(a["grudge"]) > int(b["grudge"]) if int(a["grudge"]) != int(b["grudge"]) else String(a["id"]) < String(b["id"]))
	for p in grudges:
		if rng.randf() < spawn_chance(p):
			return p
	return {}


## Top grudges for the Wanted board: nemeses first (grudge, rank, steals).
static func wanted(count: int = 3) -> Array:
	var list := active().filter(func(p: Dictionary) -> bool: return is_nemesis(p))
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		var sa := int(a["grudge"]) * 10 + int(a["rank"]) * 3 + (a["stolen"] as Array).size()
		var sb := int(b["grudge"]) * 10 + int(b["rank"]) * 3 + (b["stolen"] as Array).size()
		return sa > sb if sa != sb else String(a["id"]) < String(b["id"]))
	return list.slice(0, count)


static func taunt(kind: String, p: Dictionary, part_name: String = "") -> String:
	var t: Dictionary = data().get("taunts", {})
	var lines: Array = t.get(kind, [])
	if lines.is_empty():
		return ""
	var i := absi(hash("%s:%d:%d" % [kind, int(p.get("seed", 0)), int(p.get("encounters", 0))])) % lines.size()
	return String(lines[i]).replace("{name}", String(p.get("callsign", "?"))).replace("{part}", part_name if part_name != "" else "parts")
