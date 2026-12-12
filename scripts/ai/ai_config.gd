extends RefCounted
## Loads data/mechanics/ai.json once and offers typed lookups. Also reads
## optional weapon mechanics (data/mechanics/weapons.json, owned by combat)
## defensively for projectile speed / charge data.

const AI_PATH := "res://data/mechanics/ai.json"
const WEAPONS_PATH := "res://data/mechanics/weapons.json"

static var _data: Dictionary = {}
static var _weapons: Dictionary = {}
static var _loaded: bool = false


static func _load_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var d: Variant = JSON.parse_string(f.get_as_text())
	return d if typeof(d) == TYPE_DICTIONARY else {}


static func data() -> Dictionary:
	if not _loaded:
		_loaded = true
		_data = _load_json(AI_PATH)
		if _data.is_empty():
			push_warning("AIConfig: %s missing or invalid, using defaults" % AI_PATH)
		_weapons = _load_json(WEAPONS_PATH)
	return _data


static func section(name: String) -> Dictionary:
	var s: Variant = data().get(name, {})
	return s if typeof(s) == TYPE_DICTIONARY else {}


static func num(sec: String, key: String, fallback: float) -> float:
	var s := data() if sec == "" else section(sec)
	return float(s.get(key, fallback))


static func role_cfg(role: String) -> Dictionary:
	var r: Variant = section("roles").get(role, {})
	return r if typeof(r) == TYPE_DICTIONARY else {}


## Finds a weapon-mechanics entry for a part (by id, then model).
static func _weapon_mech(w: Dictionary) -> Dictionary:
	data()
	if _weapons.is_empty():
		return {}
	var keys: Array = [String(w.get("id", "")), String(w.get("model", ""))]
	var pools: Array = [_weapons]
	for sub in ["models", "weapons", "by_model", "parts"]:
		if typeof(_weapons.get(sub)) == TYPE_DICTIONARY:
			pools.append(_weapons[sub])
	for pool in pools:
		for k in keys:
			if k != "" and typeof((pool as Dictionary).get(k)) == TYPE_DICTIONARY:
				return pool[k]
	return {}


## Projectile speed in m/s, or 0 for hitscan.
static func projectile_speed(w: Dictionary) -> float:
	if w.has("projectile_speed"):
		return float(w["projectile_speed"])
	var m := _weapon_mech(w)
	if m.has("projectile_speed"):
		return float(m["projectile_speed"])
	# weapons.json names it "speed" on projectile behaviours (e.g. the cannon).
	if String(m.get("behaviour", "")) == "projectile":
		return float(m.get("speed", 0.0))
	return 0.0


## True if the weapon data declares a charge-up.
static func declares_charge(w: Dictionary) -> bool:
	var m := _weapon_mech(w)
	for k in ["charge_time", "charge"]:
		if _positive(w.get(k)) or _positive(m.get(k)):
			return true
	return false


static func _positive(v: Variant) -> bool:
	if typeof(v) in [TYPE_INT, TYPE_FLOAT, TYPE_BOOL]:
		return float(v) > 0.0
	return false
