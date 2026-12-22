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
## The part's own `splash_radius` and `special` (parts catalog) ride on top
## of the model's tunables (C30), so a Flock Pod's 2.5 m blast is the one
## the shell and the crosshair use.
static func profile(w: Dictionary) -> Dictionary:
	var base := base_profile(w)
	var over := {}
	for k in PART_OVERRIDES:
		if w.has(k) and w[k] != null:
			over[k] = w[k]
	if over.is_empty():
		return base
	var out := base.duplicate()
	out.merge(over, true)
	return out


## Part fields that override the model profile (More Parts adds the burst
## size, grapple pull, flak fuse and focus-beam ramp so one model can carry
## several tunings).
const PART_OVERRIDES := ["splash_radius", "special", "burst", "pull", "fuse_radius", "ramp_time", "ramp_max", "pierce", "chain", "shred_pct"]


## True when the part's model has its own entry in weapons.json (no fallback).
static func has_model(w: Dictionary) -> bool:
	return section("models").has(String(w.get("model", "")))


## On-hit tunables for a `special` (weapons.json "specials"), or {}.
static func special(name: String) -> Dictionary:
	var s: Variant = section("specials").get(name, {})
	return s if s is Dictionary else {}


static func base_profile(w: Dictionary) -> Dictionary:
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
