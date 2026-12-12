extends RefCounted
## Loads data/mechanics/weapons.json once and resolves a weapon part
## dictionary (from parts.json) into a behaviour profile.
##
## Resolution order: models[part.model] -> fallback["<kind>_<dmg_type>"]
## -> fallback[kind] -> built-in hitscan. Used by WeaponSystem and
## CombatStatus; access via the preload const, no class_name (keeps the
## global class cache merge-friendly).

const PATH := "res://data/mechanics/weapons.json"

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(PATH, FileAccess.READ)
		if f:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if parsed is Dictionary:
				_data = parsed
		if _data.is_empty():
			push_error("combat: could not load %s, using built-in defaults" % PATH)
			_data = {"models": {"gun": {"behaviour": "hitscan"}}}
	return _data


## A named section ("global", "vent", "redline", ...) as a Dictionary.
static func section(name: String) -> Dictionary:
	var s: Variant = data().get(name, {})
	return s if s is Dictionary else {}


## Single tunable with a default.
static func num(sec: String, key: String, default: float) -> float:
	return float(section(sec).get(key, default))


## Behaviour profile for a weapon part. Always contains "behaviour".
static func profile(w: Dictionary) -> Dictionary:
	var models := section("models")
	var model := String(w.get("model", ""))
	if models.has(model):
		return models[model]
	var fb := section("fallback")
	var kind := String(w.get("kind", "ranged"))
	var key := "%s_%s" % [kind, String(w.get("dmg_type", "kinetic"))]
	var alias := String(fb.get(key, fb.get(kind, "gun")))
	if models.has(alias):
		return models[alias]
	return {"behaviour": "hitscan"}
