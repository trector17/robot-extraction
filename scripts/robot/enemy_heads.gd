class_name EnemyHeads
extends RefCounted
## Cosmetic heads for raid enemies (Tyler 12/24: "give enemies new heads").
## Raid enemies carry no head part, so they used to wear the small code-built
## sensor puck. They now wear a head model picked from data/mechanics/enemy_heads.json.
## Looks only: no health, no hitbox, no loot, and the head never gets the close
## detail level (PartLod keeps it on the distance model), so it stays cheap.

## Set Robot.cosmetic_head to this to keep the sensor puck.
const NONE := "none"
const PATH := "res://data/mechanics/enemy_heads.json"

static var _cfg: Dictionary = {}


static func config() -> Dictionary:
	if _cfg.is_empty():
		var f := FileAccess.open(PATH, FileAccess.READ)
		if f != null:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				_cfg = parsed
		if _cfg.is_empty():
			_cfg = {"default": []}
	return _cfg


## The head a bot of `type_id` named `bot_name` wears. `boss_loot` is the boss
## loot table key ("" for a regular enemy). Returns "" if nothing is configured
## or the models are off (the sensor puck stays).
static func pick(type_id: String, boss_loot: String, bot_name: String) -> String:
	if not PartModels.enabled:
		return ""
	var c := config()
	var pool: Array = []
	if boss_loot != "":
		pool = (c.get("boss", {}) as Dictionary).get(boss_loot, c.get("boss_default", []))
	else:
		pool = (c.get("types", {}) as Dictionary).get(type_id, c.get("default", []))
	if pool.is_empty():
		return ""
	var id := String(pool[absi(hash(bot_name + type_id)) % pool.size()])
	return id if PartModels.has_model(id) else ""


## Every head id the data names (for tests).
static func all_ids() -> Array:
	var c := config()
	var out := []
	for pool in (c.get("types", {}) as Dictionary).values():
		out.append_array(pool)
	for pool in (c.get("boss", {}) as Dictionary).values():
		out.append_array(pool)
	out.append_array(c.get("boss_default", []))
	out.append_array(c.get("default", []))
	return out
