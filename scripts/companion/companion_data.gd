class_name CompanionData
extends RefCounted
## Companion save data and catalogue helpers. Everything is static.
##
## GameState.companion layout:
##   {"enabled": bool, "frame": frame_id, "weapon": weapon_id,
##    "rules": [rule, ...], "slots": int, "unlocked": [frame/weapon ids]}
## Frames and weapons live in data/builder/20_companion.json under
## "companion_parts" (slots companion_frame / companion_weapon). They are
## NOT PartDB parts, so the main garage never lists them; each maps onto
## ordinary helper parts (in that file's "parts") to build a Robot loadout.

const DATA_PATH := "res://data/builder/20_companion.json"

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		_data = RuleEngine.read_logic_file(DATA_PATH, "")
	return _data


static func engine() -> RuleEngine:
	return RuleEngine.shared()


static func config() -> Dictionary:
	return data().get("config", {})


static func cfg(key: String, fallback: Variant) -> Variant:
	return config().get(key, fallback)


# --------------------------------------------------------------- catalogue
static func _of_slot(slot: String) -> Array:
	return (data().get("companion_parts", []) as Array).filter(func(p: Dictionary) -> bool: return String(p.get("slot", "")) == slot)


static func frames() -> Array:
	return _of_slot("companion_frame")


static func weapons() -> Array:
	return _of_slot("companion_weapon")


static func get_def(id: String) -> Dictionary:
	for p in data().get("companion_parts", []):
		if String(p.get("id", "")) == id:
			return p
	return {}


static func presets() -> Array:
	return data().get("presets", [])


static func preset(preset_name: String) -> Dictionary:
	for p in presets():
		if String(p.get("name", "")) == preset_name:
			return p
	return {}


## Robot loadout (chassis/legs/core/weapon_l) for a frame + weapon.
static func loadout_for(frame_id: String, weapon_id: String) -> Dictionary:
	var f := get_def(frame_id)
	if f.is_empty():
		f = frames()[0]
	var w := get_def(weapon_id)
	if w.is_empty():
		w = weapons()[0]
	return {"chassis": String(f.get("chassis", "")), "legs": String(f.get("legs", "")), "core": String(f.get("core", "")),
		"weapon_l": String(w.get("part", "")), "weapon_r": "", "chip": ""}


## Short stat line for the garage.
static func describe(id: String) -> String:
	var d := get_def(id)
	if d.is_empty():
		return ""
	if String(d["slot"]) == "companion_frame":
		var hp := 0.0
		for key in ["chassis", "legs", "core"]:
			hp += float(PartDB.get_part(String(d.get(key, ""))).get("health", 0))
		var legs := PartDB.get_part(String(d.get("legs", "")))
		return "%s: hp %d  spd %.1f  repair %.0f/s  dmg x%.2f. %s" % [d["name"], int(hp * float(d.get("health_mult", 1.0))),
			float(legs.get("speed", 0)), float(d.get("repair_rate", 0)), float(d.get("damage_mult", 1.0)), d.get("desc", "")]
	var w := PartDB.get_part(String(d.get("part", "")))
	return "%s: %s %s, %d dmg x %.1f/s, range %d m. %s" % [d["name"], w.get("kind", "?"), w.get("dmg_type", "?"),
		int(w.get("damage", 0)), float(w.get("fire_rate", 0)), int(w.get("range", 0)), d.get("desc", "")]


# ---------------------------------------------------------------- save data
static func default_companion() -> Dictionary:
	var rules: Array = []
	for r in cfg("default_rules", []):
		var n := engine().normalize(r)
		if not n.is_empty():
			rules.append(n)
	var unlocked: Array = []
	for p in data().get("companion_parts", []):
		if int(p.get("cost", 0)) <= 0:
			unlocked.append(String(p["id"]))
	return {"enabled": true, "frame": String(frames()[0]["id"]), "weapon": String(weapons()[0]["id"]),
		"rules": rules, "slots": int(cfg("start_slots", 2)), "unlocked": unlocked}


## Lazily creates the default companion for new (or pre-companion) saves
## and repairs missing / invalid fields. Returns GameState.companion.
static func ensure_default() -> Dictionary:
	var c: Dictionary = GameState.companion
	var def := default_companion()
	if c.is_empty():
		GameState.companion = def
		return GameState.companion
	for k in def:
		if not c.has(k):
			c[k] = def[k]
	c["slots"] = clampi(int(c["slots"]), int(cfg("start_slots", 2)), max_slots())
	var clean: Array = []
	for r in c["rules"]:
		var n: Dictionary = engine().normalize(r) if r is Dictionary else {}
		if not n.is_empty():
			clean.append(n)
	c["rules"] = clean
	if get_def(String(c["frame"])).is_empty():
		c["frame"] = def["frame"]
	if get_def(String(c["weapon"])).is_empty():
		c["weapon"] = def["weapon"]
	for id in def["unlocked"]:
		if not (c["unlocked"] as Array).has(id):
			(c["unlocked"] as Array).append(id)
	return c


static func max_slots() -> int:
	return int(cfg("max_slots", 8))


## Scrap price of the next chip slot, or -1 when maxed.
static func next_slot_cost(current_slots: int) -> int:
	var costs: Array = cfg("slot_costs", [])
	var idx := current_slots - int(cfg("start_slots", 2))
	if current_slots >= max_slots() or idx < 0:
		return -1
	return int(costs[idx]) if idx < costs.size() else int(costs.back()) + 150 * (idx - costs.size() + 1)


## Buys the next chip slot. Returns "" or an error message. Saves.
static func buy_slot() -> String:
	var c := ensure_default()
	var cost := next_slot_cost(int(c["slots"]))
	if cost < 0:
		return "All %d chip slots unlocked." % max_slots()
	if GameState.scrap < cost:
		return "Need %d Scrap for the next chip slot." % cost
	GameState.scrap -= cost
	c["slots"] = int(c["slots"]) + 1
	GameState.save_game()
	return ""


static func is_unlocked(id: String) -> bool:
	return (ensure_default()["unlocked"] as Array).has(id) or int(get_def(id).get("cost", 0)) <= 0


## Buys a frame or weapon. Returns "" or an error message. Saves.
static func unlock(id: String) -> String:
	var d := get_def(id)
	if d.is_empty():
		return "Unknown companion part."
	if is_unlocked(id):
		return ""
	var cost := int(d.get("cost", 0))
	if GameState.scrap < cost:
		return "Need %d Scrap to build the %s." % [cost, d["name"]]
	GameState.scrap -= cost
	(ensure_default()["unlocked"] as Array).append(id)
	GameState.save_game()
	return ""


## Active rules, truncated to the unlocked chip slots.
static func active_rules(c: Dictionary) -> Array:
	var rules: Array = c.get("rules", [])
	return rules.slice(0, int(c.get("slots", 2)))


# ------------------------------------------------------------- yard spawn
## Spawns the companion next to the player. Called by the guarded hook in
## yard.gd. Returns the CompanionRobot, or null when disabled.
static func spawn_in_yard(yard: Node3D, player: Robot, junk_run: bool) -> Robot:
	if yard == null or player == null:
		return null
	var c := ensure_default()
	if not bool(c.get("enabled", false)):
		return null
	if junk_run and not bool(cfg("on_junk_runs", true)):
		return null
	var bot := CompanionRobot.new()
	bot.name = "Companion"
	bot.configure(c)
	var back := player.global_transform.basis.z if player.is_inside_tree() else Vector3(0, 0, 1)
	bot.position = player.position + back.normalized() * 2.5 + Vector3(1.6, 0, 0)
	bot.rotation.y = player.rotation.y
	yard.add_child(bot)
	bot.bind_leader(player)
	return bot
