extends Node
## Part database. Loads every part, enemy type and preset loadout from
## data/parts.json so tuning is a data edit, not a code change.

const PARTS_PATH := "res://data/parts.json"

## Robot slots in build order. weapon_l / weapon_r both take "weapon" parts.
const SLOTS: Array[String] = ["chassis", "legs", "weapon_l", "weapon_r", "core"]
const SLOT_TYPES := {
	"chassis": "chassis",
	"legs": "legs",
	"weapon_l": "weapon",
	"weapon_r": "weapon",
	"core": "core",
}
const SLOT_LABELS := {
	"chassis": "Chassis",
	"legs": "Locomotion",
	"weapon_l": "Left arm",
	"weapon_r": "Right arm",
	"core": "Core",
}
const TIER_NAMES: Array[String] = ["Junk", "Scrap", "Standard", "Refined", "Prototype", "Relic"]

var parts: Dictionary = {}
var enemy_types: Dictionary = {}
var starter_inventory: Dictionary = {}
var starter_loadout: Dictionary = {}
var junkyard_loadout: Dictionary = {}


func _ready() -> void:
	load_data()


func load_data() -> void:
	var f := FileAccess.open(PARTS_PATH, FileAccess.READ)
	if f == null:
		push_error("PartDB: cannot open %s" % PARTS_PATH)
		return
	var data: Variant = JSON.parse_string(f.get_as_text())
	if typeof(data) != TYPE_DICTIONARY:
		push_error("PartDB: %s is not valid JSON" % PARTS_PATH)
		return
	parts.clear()
	for p in data["parts"]:
		parts[String(p["id"])] = p
	enemy_types = data.get("enemies", {})
	starter_inventory = data.get("starter_inventory", {})
	starter_loadout = data.get("starter_loadout", {})
	junkyard_loadout = data.get("junkyard_loadout", {})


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


## One-line description of a part, used by garage dropdowns.
func describe(id: String) -> String:
	var p := get_part(id)
	if p.is_empty():
		return "(empty)"
	var s := "%s [%s]  wt %d  pwr %d  hp %d" % [p["name"], tier_name(id), int(p["weight"]), int(p["power"]), int(p["health"])]
	match String(p["slot"]):
		"chassis":
			s += "  cap %d  cargo %d" % [int(p["capacity"]), int(p["cargo"])]
		"legs":
			s += "  spd %.1f" % float(p["speed"])
		"weapon":
			s += "  %s %s %d dmg x %.1f/s" % [p["kind"], p["dmg_type"], int(p["damage"]), float(p["fire_rate"])]
		"core":
			s += "  out %d  cool %d" % [int(p["output"]), int(p["cooling"])]
	return s
