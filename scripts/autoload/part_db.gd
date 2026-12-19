extends Node
## Part database. Loads every part, enemy type and preset loadout from
## data/parts.json, plus the robot-builder extras (more parts, AI chips,
## part families, research projects) from every JSON file in data/builder/.
## Tuning is a data edit, not a code change.

const PARTS_PATH := "res://data/parts.json"
const BUILDER_DIR := "res://data/builder"

## Robot slots in build order. weapon_l / weapon_r both take "weapon" parts.
## "chip" is the AI chip: no hitbox, it changes stats and (later) behaviour.
const SLOTS: Array[String] = ["chassis", "head", "legs", "weapon_l", "weapon_r", "core", "chip"]
const SLOT_TYPES := {
	"chassis": "chassis",
	"head": "head",
	"legs": "legs",
	"weapon_l": "weapon",
	"weapon_r": "weapon",
	"core": "core",
	"chip": "chip",
}
const SLOT_LABELS := {
	"chassis": "Chassis",
	"head": "Head",
	"legs": "Locomotion",
	"weapon_l": "Left arm",
	"weapon_r": "Right arm",
	"core": "Core",
	"chip": "AI chip",
}
## Slots that may be left empty.
const OPTIONAL_SLOTS: Array[String] = ["head", "weapon_l", "weapon_r", "chip"]
const PART_TYPES: Array[String] = ["chassis", "head", "legs", "weapon", "core", "chip"]
const TIER_NAMES: Array[String] = ["Junk", "Scrap", "Standard", "Refined", "Elite", "Legendary", "Mystic"]
## Named rungs of the rarity ladder (Elite was slotted in between Refined and
## Legendary on 2026-12-19; Legendary was 4 and Mystic 5 before that).
const TIER_REFINED := 3
const TIER_ELITE := 4
const TIER_LEGENDARY := 5
const TIER_MYSTIC := 6

var parts: Dictionary = {}
var enemy_types: Dictionary = {}
var starter_inventory: Dictionary = {}
var starter_loadout: Dictionary = {}
var junkyard_loadout: Dictionary = {}
var families: Dictionary = {}    # family_id -> {name, threshold, desc, mods}
var research: Dictionary = {}    # project_id -> {name, desc, cost, requires, unlocks}
var research_order: Array[String] = []


func _ready() -> void:
	load_data()


func _read_json(path: String) -> Variant:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		push_error("PartDB: cannot open %s" % path)
		return null
	var data: Variant = JSON.parse_string(f.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		push_error("PartDB: %s is not valid JSON" % path)
		return null
	return data


func load_data() -> void:
	var data: Variant = _read_json(PARTS_PATH)
	if data == null:
		return
	parts.clear()
	families.clear()
	research.clear()
	research_order.clear()
	for p in data["parts"]:
		parts[String(p["id"])] = p
	enemy_types = data.get("enemies", {})
	starter_inventory = (data.get("starter_inventory", {}) as Dictionary).duplicate()
	starter_loadout = (data.get("starter_loadout", {}) as Dictionary).duplicate()
	junkyard_loadout = (data.get("junkyard_loadout", {}) as Dictionary).duplicate()
	_load_builder_files()
	for id in parts:
		HeatModel.normalize_part(parts[id])  # raw heat / cooling -> game numbers (data/mechanics/heat.json)


## Merges every data/builder/*.json file. Keys each file may have:
##   parts: [part, ...]            new parts, or overrides of base parts by id
##   part_patches: {id: {field: value}}   e.g. add "family" or "fab_cost" to a base part
##   families: {id: {...}}, research: [{id, ...}]
##   starter_inventory / starter_loadout / junkyard_loadout: merged over the base
func _load_builder_files() -> void:
	var dir := DirAccess.open(BUILDER_DIR)
	if dir == null:
		return
	var files: Array[String] = []
	for f in dir.get_files():
		if f.ends_with(".json"):
			files.append(f)
	files.sort()
	for fname in files:
		var data: Variant = _read_json(BUILDER_DIR + "/" + fname)
		if data == null:
			continue
		for p in data.get("parts", []):
			parts[String(p["id"])] = p
		var patches: Dictionary = data.get("part_patches", {})
		for id in patches:
			if parts.has(String(id)):
				var merged: Dictionary = (parts[String(id)] as Dictionary).duplicate()
				merged.merge(patches[id], true)
				parts[String(id)] = merged
		families.merge(data.get("families", {}), true)
		for r in data.get("research", []):
			var rid := String(r["id"])
			if not research.has(rid):
				research_order.append(rid)
			research[rid] = r
		starter_inventory.merge(data.get("starter_inventory", {}), true)
		starter_loadout.merge(data.get("starter_loadout", {}), true)
		junkyard_loadout.merge(data.get("junkyard_loadout", {}), true)


func get_part(id: String) -> Dictionary:
	if id == "" or not parts.has(id):
		return {}
	return parts[id]


func part_name(id: String) -> String:
	var p := get_part(id)
	return String(p.get("name", id)) if not p.is_empty() else "(empty)"


func tier_name(id: String) -> String:
	var p := get_part(id)
	if p.is_empty():
		return ""
	return TIER_NAMES[clampi(int(p.get("tier", 1)), 0, TIER_NAMES.size() - 1)]


func is_junk(id: String) -> bool:
	return bool(get_part(id).get("junk", false))


## Boss signature parts (boss_drop) only come from their boss: never sold
## by vendors or handed to generated arena rivals.
func is_boss_only(id: String) -> bool:
	return get_part(id).has("boss_drop")


func family_name(fam: String) -> String:
	return String((families.get(fam, {}) as Dictionary).get("name", fam.capitalize()))


## All part ids of a given part type ("weapon", "chip", ...), sorted by tier then name.
func ids_of_type(part_type: String) -> Array[String]:
	var out: Array[String] = []
	for id in parts:
		if String(parts[id].get("slot", "")) == part_type:
			out.append(String(id))
	out.sort_custom(func(a: String, b: String) -> bool:
		var ta := int(parts[a].get("tier", 0))
		var tb := int(parts[b].get("tier", 0))
		return ta < tb if ta != tb else part_name(a) < part_name(b))
	return out


## One-line description of a part, used by garage dropdowns and tooltips.
func describe(id: String) -> String:
	var p := get_part(id)
	if p.is_empty():
		return "(empty)"
	var s := "%s [%s]  wt %d  pwr %d" % [p["name"], tier_name(id), int(p.get("weight", 0)), int(p.get("power", 0))]
	if p.has("health"):
		s += "  hp %d" % int(p["health"])
	match String(p["slot"]):
		"chassis":
			s += "  cap %d  cargo %d" % [int(p["capacity"]), int(p["cargo"])]
		"legs":
			s += "  spd %.1f" % float(p["speed"])
		"weapon":
			s += "  %s %s %d dmg x %.1f/s" % [p["kind"], p["dmg_type"], int(p["damage"]), float(p["fire_rate"])]
		"core":
			s += "  out %d  cool %d" % [int(p["output"]), int(p["cooling"])]
		"chip":
			pass
	# Chips, heads and chassis carry stat tradeoffs as "mods".
	if p.get("mods") is Dictionary and not (p["mods"] as Dictionary).is_empty():
		s += "  " + BuildStats.describe_mods(p["mods"])
	if p.has("family"):
		s += "  [%s]" % family_name(String(p["family"]))
	return s
