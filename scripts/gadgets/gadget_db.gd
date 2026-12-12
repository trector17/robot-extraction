class_name GadgetDB
extends RefCounted
## Read-only access to data/gadgets.json (the gadget catalog). Static and
## cached. See docs/gadgets.md.

const PATH := "res://data/gadgets.json"
const TIER_NAMES: Array[String] = ["Junk", "Scrap", "Standard", "Refined", "Legendary", "Mystic"]

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(PATH, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(f.get_as_text()) if f else null
		if parsed is Dictionary:
			_data = parsed
		else:
			push_error("GadgetDB: cannot read %s" % PATH)
			_data = {"gadgets": {}}
	return _data


static func reload() -> void:
	_data = {}


## Gadget ids sorted by tier, then name.
static func ids() -> Array:
	var out: Array = (data().get("gadgets", {}) as Dictionary).keys()
	out.sort_custom(func(a: String, b: String) -> bool:
		var ta := tier(a)
		var tb := tier(b)
		return ta < tb if ta != tb else gadget_name(a) < gadget_name(b))
	return out


static func exists(id: String) -> bool:
	return (data().get("gadgets", {}) as Dictionary).has(id)


static func info(id: String) -> Dictionary:
	return (data().get("gadgets", {}) as Dictionary).get(id, {})


static func params(id: String) -> Dictionary:
	return info(id).get("params", {})


static func param(id: String, key: String, fallback: float) -> float:
	return float(params(id).get(key, fallback))


static func gadget_name(id: String) -> String:
	return String(info(id).get("name", id))


static func short(id: String) -> String:
	return String(info(id).get("short", id.substr(0, 3).to_upper()))


static func desc(id: String) -> String:
	return String(info(id).get("desc", ""))


static func tier(id: String) -> int:
	return int(info(id).get("tier", 0))


## Loot rarity name (Tyler 2026-12-12: 4 Legendary, 5 Mystic).
static func tier_name(id: String) -> String:
	if ResourceLoader.exists("res://scripts/loot/loot.gd"):
		return Loot.tier_name(tier(id))
	return TIER_NAMES[clampi(tier(id), 0, TIER_NAMES.size() - 1)]


## Loot rarity colour for the gadget's tier (same palette as pickups).
static func tier_color(id: String) -> Color:
	if ResourceLoader.exists("res://scripts/loot/loot.gd"):
		return Loot.tier_color(tier(id))
	return Color.WHITE


## The gadget's own effect colour (icons, previews, VFX).
static func color(id: String) -> Color:
	var c: Array = info(id).get("color", [1, 1, 1])
	return Color(float(c[0]), float(c[1]), float(c[2]))


static func stack(id: String) -> int:
	return maxi(1, int(info(id).get("stack", 1)))


static func cooldown(id: String) -> float:
	return float(info(id).get("cooldown", 1.0))


## Which built-in behaviour a gadget runs. Loot-only variants (Loot thread,
## data/gadgets.json "effect") reuse a base gadget's code with their own
## params, so "phoenix_swarm" runs "patch_nanites" with a bigger heal.
static func effect(id: String) -> String:
	return String(info(id).get("effect", id))


## Loot-only gadgets can't be bought or crafted; they drop in the world.
static func loot_only(id: String) -> bool:
	return bool(info(id).get("loot_only", false))


## Ids for random drops of exactly this tier (shop and loot-only alike).
static func ids_of_tier(t: int) -> Array:
	var out: Array = []
	for id in ids():
		if tier(String(id)) == t:
			out.append(id)
	return out


static func price(id: String) -> int:
	return int(info(id).get("price", 0))


static func craft_cost(id: String) -> int:
	return int(info(id).get("craft", 0))


## "self", "place" or "throw".
static func use_kind(id: String) -> String:
	return String(info(id).get("use", "self"))


static func is_thrown(id: String) -> bool:
	return use_kind(id) == "throw"


static func belt_slots() -> int:
	return int(data().get("belt_slots", 4))


static func throw_cfg() -> Dictionary:
	return data().get("throw", {})


static func starter_belt() -> Array:
	return data().get("starter_belt", [])
