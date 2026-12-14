class_name Blueprints
extends RefCounted
## C83 (H27): teardown blueprints and boss-component recipes.
##
## Breaking a part down (Workshop.breakdown) may teach its blueprint
## (roll_teardown). A known blueprint lets the Workshop Fabricate tab build
## fresh copies of that part for Scrap (+ Credits on better tiers). Boss
## recipes build a boss's signature part from the components that boss
## drops (LootVault.items) plus Scrap and Credits.
## Tuning: data/blueprints.json. Known blueprints: GameState.blueprints.
## Actions return "" on success or a player-facing message, and save.

const DATA_PATH := "res://data/blueprints.json"
static var _data: Dictionary = {}
## Part id the last teardown taught ("" = none).
static var last_learned: String = ""
## Blueprints learned since the UI last reported them (take_pending).
static var pending: Array[String] = []


static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(DATA_PATH, FileAccess.READ)
		if f == null:
			push_error("Blueprints: cannot open %s" % DATA_PATH)
			return {}
		var d: Variant = JSON.parse_string(f.get_as_text())
		if typeof(d) == TYPE_DICTIONARY:
			_data = d
	return _data


static func _by_tier(table: String, id: String) -> float:
	var t := clampi(int(PartDB.get_part(id).get("tier", 0)), 0, PartDB.TIER_NAMES.size() - 1)
	return float((data().get(table, {}) as Dictionary).get(PartDB.TIER_NAMES[t], 0))


# -------------------------------------------------------------- blueprints
static func known() -> Array:
	return GameState.blueprints


static func is_known(id: String) -> bool:
	return GameState.blueprints.has(id)


## True when a teardown of this part could teach its blueprint: a real,
## non-junk, non-boss part you can't already fabricate and don't know yet.
static func can_learn(id: String) -> bool:
	var p := PartDB.get_part(id)
	if p.is_empty() or bool(p.get("junk", false)) or PartDB.is_boss_only(id):
		return false
	return not is_known(id) and not Workshop.is_recipe_unlocked(id)


## Chance (0..1) that tearing this copy down teaches its blueprint.
static func learn_chance(inst: Dictionary) -> float:
	var id := String(inst.get("id", ""))
	if not can_learn(id):
		return 0.0
	var c := _by_tier("learn_chance", id) + float(data().get("star_bonus", 0.0)) * int(inst.get("stars", 0))
	return clampf(c, 0.0, 1.0)


## Rolls the blueprint chance for a copy that is being torn down. Returns
## the learned part id or "". Call it before the part leaves the stash.
static func roll_teardown(inst: Dictionary, rng: RandomNumberGenerator = null) -> String:
	last_learned = ""
	var ch := learn_chance(inst)
	if ch <= 0.0:
		return ""
	var r := rng if rng != null else Workshop.rng()
	if r.randf() >= ch:
		return ""
	learn(String(inst["id"]))
	last_learned = String(inst["id"])
	pending.append(last_learned)
	return last_learned


## Returns and clears the blueprints learned since the last call.
static func take_pending() -> Array[String]:
	var out := pending.duplicate()
	pending.clear()
	return out


## " Blueprint learned: Rattler SMG (build it in Fabricate)." or "".
static func learned_note(ids: Array[String]) -> String:
	if ids.is_empty():
		return ""
	var names: Array[String] = []
	for id in ids:
		names.append(PartDB.part_name(id))
	return " Blueprint%s learned: %s (build %s in Fabricate)." % ["" if ids.size() == 1 else "s", ", ".join(names), "it" if ids.size() == 1 else "them"]


static func learn(id: String) -> void:
	if not GameState.blueprints.has(id):
		GameState.blueprints.append(id)


## Known blueprints, by tier then name.
static func list() -> Array[String]:
	var ids: Array[String] = []
	for id in GameState.blueprints:
		if PartDB.parts.has(String(id)):
			ids.append(String(id))
	ids.sort_custom(func(a: String, b: String) -> bool:
		var ta := int(PartDB.get_part(a).get("tier", 0))
		var tb := int(PartDB.get_part(b).get("tier", 0))
		return ta < tb if ta != tb else PartDB.part_name(a) < PartDB.part_name(b))
	return ids


static func fab_scrap(id: String) -> int:
	var own := Workshop.fab_cost(id)
	return own if own > 0 else int(_by_tier("fab_scrap", id))


static func fab_credits(id: String) -> int:
	return int(_by_tier("fab_credits", id))


static func fabricate(id: String) -> String:
	if not is_known(id):
		return "You don't have the blueprint for %s." % PartDB.part_name(id)
	var sc := fab_scrap(id)
	var cr := fab_credits(id)
	var why := Workshop.short_message("fabricate", sc, cr)
	if why != "":
		return why
	Workshop._pay(sc, cr, "blueprint")
	GameState.add_part(id)
	GameState.save_game()
	return ""


# ------------------------------------------------------------ boss recipes
static func boss_recipes() -> Array:
	var out: Array = []
	for r in data().get("boss_recipes", []):
		if PartDB.parts.has(String((r as Dictionary).get("id", ""))):
			out.append(r)
	return out


static func boss_recipe(id: String) -> Dictionary:
	for r in boss_recipes():
		if String(r["id"]) == id:
			return r
	return {}


## "2/3 King's Crown Cog" for each component of a recipe.
static func components_text(r: Dictionary) -> String:
	var parts: Array[String] = []
	var comps: Dictionary = r.get("components", {})
	for cid in comps:
		parts.append("%d/%d %s" % [LootVault.item_count(String(cid)), int(comps[cid]), Loot.item_name(String(cid))])
	return ", ".join(parts)


## "" when the recipe can be built now, else what's missing.
static func boss_block(id: String) -> String:
	var r := boss_recipe(id)
	if r.is_empty():
		return "Unknown boss recipe."
	var comps: Dictionary = r.get("components", {})
	for cid in comps:
		var have := LootVault.item_count(String(cid))
		if have < int(comps[cid]):
			return "Need %d %s (you have %d). Bosses drop them." % [int(comps[cid]), Loot.item_name(String(cid)), have]
	return Workshop.short_message("build", int(r.get("scrap", 0)), int(r.get("credits", 0)))


## Builds the boss part: spends the components, Scrap and Credits, and
## adds a full-condition copy with freshly rolled affixes.
static func build_boss(id: String, rng: RandomNumberGenerator = null) -> String:
	var why := boss_block(id)
	if why != "":
		return why
	var r := boss_recipe(id)
	var comps: Dictionary = r.get("components", {})
	for cid in comps:
		LootVault.add_item(String(cid), -int(comps[cid]))
	Workshop._pay(int(r.get("scrap", 0)), int(r.get("credits", 0)), "boss recipe")
	var inst := Loot.make_instance(id, rng if rng != null else Workshop.rng(), 1.0)
	inst["uid"] = ""
	GameState.add_part(inst)
	GameState.save_game()
	return ""
