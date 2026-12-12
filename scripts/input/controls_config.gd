extends RefCounted
## Loads data/mechanics/controls.json once and serves tuning values with
## code fallbacks, so a missing or broken file never breaks controls.
## Usage: ControlsConfig.num("camera", "fp_fov", 80.0)

const PATH := "res://data/mechanics/controls.json"

static var _data: Dictionary = {}
static var _loaded: bool = false


static func data() -> Dictionary:
	if not _loaded:
		_loaded = true
		var f := FileAccess.open(PATH, FileAccess.READ)
		if f:
			var parsed: Variant = JSON.parse_string(f.get_as_text())
			if typeof(parsed) == TYPE_DICTIONARY:
				_data = parsed
			else:
				push_warning("ControlsConfig: %s unreadable, using defaults" % PATH)
	return _data


static func section(name: String) -> Dictionary:
	var s: Variant = data().get(name, {})
	return s if typeof(s) == TYPE_DICTIONARY else {}


static func num(sec: String, key: String, fallback: float) -> float:
	return float(section(sec).get(key, fallback))


static func flag(sec: String, key: String, fallback: bool) -> bool:
	return bool(section(sec).get(key, fallback))


## Per-locomotion profile (wheels / legs / treads); unknown types fall back
## to wheels, then to built-in defaults.
static func locomotion(type: String) -> Dictionary:
	var defaults := {
		"accel": 10.0, "decel": 10.0, "grip": 1.0, "strafe_mult": 1.0, "reverse_mult": 1.0,
		"turn_rate": 12.0, "dash_mult": 1.0, "bob_style": "smooth", "bob_freq": 0.6,
		"bob_amp": 0.015, "bob_roll": 0.004,
	}
	var loco := section("locomotion")
	var prof: Variant = loco.get(type, loco.get("wheels", {}))
	if typeof(prof) == TYPE_DICTIONARY:
		defaults.merge(prof, true)
	return defaults
