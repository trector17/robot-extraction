class_name HeatModel
extends RefCounted
## The one place heat maths lives (data/mechanics/heat.json). Robots, The
## Ring's sim, the mech bay and tooltips all read it, so the numbers shown
## are the numbers fought with.
##
##   normalize_part   raw part row -> game numbers, once, when PartDB loads
##   forecast         "both arms held down: how long until it overheats?"
##
## Rules: heat is a 0..100 bar. `amount` heat units add amount x 100 /
## heat_capacity to it (a light frame holds 100). Cooling drains it at the
## core's rate, cut to `firing_cooling` while a weapon is cycling or charging.

const Cfg := preload("res://scripts/combat/combat_config.gd")
const PATH := "res://data/mechanics/heat.json"
const FULL := 100.0
const FPS := 60.0
const ARMS: Array[String] = ["weapon_l", "weapon_r"]
## Forecasts stop here: longer than this counts as sustainable.
const HORIZON := 60.0

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(PATH, FileAccess.READ)
		var d: Variant = JSON.parse_string(f.get_as_text()) if f else null
		if not (d is Dictionary):
			push_error("HeatModel: cannot read %s" % PATH)
			d = {"missing": true}
		_data = d
	return _data


static func _sec(name: String) -> Dictionary:
	var s: Variant = data().get(name, {})
	return s if s is Dictionary else {}


static func firing_cooling() -> float:
	return float(data().get("firing_cooling", 0.5))


static func firing_grace() -> float:
	return float(data().get("firing_grace", 0.25))


# ------------------------------------------------------------------ parts
## Edits a freshly loaded part row in place. Called once per part by PartDB.
static func normalize_part(p: Dictionary) -> void:
	match String(p.get("slot", "")):
		"weapon":
			if p.has("heat"):
				p["heat"] = snappedf(float(p["heat"]) * weapon_mult(p), 0.01)
		"core":
			if p.has("cooling"):
				var c := _sec("core")
				var ref := float(c.get("ref", 20.0))
				p["cooling"] = snappedf(ref * pow(maxf(0.0, float(p["cooling"])) / ref, float(c.get("exponent", 1.0))), 0.1)
		"chassis":
			if not p.has("heat_capacity"):
				var ch := _sec("chassis")
				p["heat_capacity"] = roundf(clampf(float(ch.get("capacity_base", 100.0))
					+ float(ch.get("capacity_per_weight", 0.0)) * (float(p.get("weight", 18.0)) - float(ch.get("capacity_ref_weight", 18.0))),
					float(ch.get("capacity_min", 95.0)), float(ch.get("capacity_max", 140.0))))
		"legs":
			if not p.has("move_heat"):
				p["move_heat"] = float(_sec("move_heat").get(String(p.get("type", "")), 1.0))


static func weapon_mult(p: Dictionary) -> float:
	var w := _sec("weapon")
	var models: Dictionary = w.get("models", {})
	var fb: Dictionary = w.get("fallback", {})
	var kind := String(p.get("kind", "ranged"))
	var m := float(models.get(String(p.get("model", "")),
		fb.get("%s_%s" % [kind, String(p.get("dmg_type", ""))], fb.get(kind, 1.0))))
	return m * (1.0 + float(w.get("per_tier", 0.0)) * maxf(0.0, float(p.get("tier", 1)) - 1.0))


## Heat growth of a fused / refined weapon whose damage grew by `mult`.
static func star_mult(mult: float) -> float:
	return 1.0 + (mult - 1.0) * float(data().get("star_share", 0.0))


## Cooling of a whole build: past the knee each extra point counts less.
static func build_cooling(total: float) -> float:
	var knee := float(data().get("cooling_knee", 1000.0))
	return total if total <= knee else knee + (total - knee) * float(data().get("cooling_over_knee", 1.0))


# --------------------------------------------------------------- forecast
## Physics frames a cooldown of `secs` lasts, counted the way Robot.robot_tick
## counts it down (so rounding matches the raid).
static func _frames(secs: float) -> int:
	var n := 0
	while secs > 0.0 and n < 1200:
		secs = maxf(0.0, secs - 1.0 / FPS)
		n += 1
	return maxi(1, n)


## One weapon held down: {heat, every (frames), first (frames)}. Beams,
## flamers and saws tick; charge weapons swing at full charge every time.
static func cycle(w: Dictionary) -> Dictionary:
	var prof := Cfg.profile(w)
	var heat := float(w.get("heat", 0.0))
	var rate := float(w.get("fire_rate", 1.0))
	match String(prof.get("behaviour", "hitscan")):
		"beam", "flame", "grind":
			var iv := 1.0 / maxf(1.0, Cfg.num("global", "tick_rate", 10.0))
			return {"heat": heat * rate * iv, "every": _frames(iv), "first": 0}
		"charge":
			var ct := ceili(maxf(0.05, float(prof.get("charge_time", 0.9))) * FPS)
			return {"heat": heat * (1.0 + float(prof.get("heat_charge_mult", 0.5))), "every": _frames(1.0 / maxf(0.1, rate)) + ct, "first": ct}
	return {"heat": heat, "every": _frames(1.0 / maxf(0.1, rate)), "first": 0}


## Average heat units per second of one weapon held down.
static func weapon_rate(w: Dictionary) -> float:
	if w.is_empty() or float(w.get("heat", 0.0)) <= 0.0:
		return 0.0
	var c := cycle(w)
	return float(c["heat"]) * FPS / float(c["every"])


## Plays out holding the trigger on `weapons` (part data) from a cold start.
## Returns {rate, cooling, cooling_firing, capacity, redline_secs,
## overheat_secs, recover_secs}; the _secs are -1 when it never gets there.
## recover_secs = 85 heat back to 0 with the triggers released.
static func forecast(weapons: Array, cooling: float, capacity: float, heat_mult: float = 1.0) -> Dictionary:
	var cyc: Array = []
	var rate := 0.0
	var lump := 0.0
	for w in weapons:
		if w is Dictionary and float((w as Dictionary).get("heat", 0.0)) > 0.0:
			var c := cycle(w)
			cyc.append(c)
			rate += float(c["heat"]) * heat_mult * FPS / float(c["every"])
			lump += float(c["heat"]) * heat_mult
	var k := FULL / maxf(1.0, capacity)
	var red_at := Cfg.num("redline", "threshold", 85.0)
	var cool_f := cooling * firing_cooling()
	var out := {"rate": rate, "cooling": cooling, "cooling_firing": cool_f, "capacity": capacity,
		"redline_secs": -1.0, "overheat_secs": -1.0, "recover_secs": red_at / maxf(0.01, cooling * k)}
	# Sustainable: cooling keeps up and one volley doesn't fill the bar.
	if cyc.is_empty() or (rate <= cool_f and lump * k < red_at):
		return out
	var nexts: Array[int] = []
	for c in cyc:
		nexts.append(int(c["first"]))
	var heat := 0.0
	var now := 0
	while now < int(HORIZON * FPS):
		var t: int = nexts.min()
		heat = maxf(0.0, heat - cool_f * k * (t - now) / FPS)
		now = t
		for i in cyc.size():
			if nexts[i] == now:
				heat += float(cyc[i]["heat"]) * heat_mult * k
				nexts[i] += int(cyc[i]["every"])
		if heat >= red_at and float(out["redline_secs"]) < 0.0:
			out["redline_secs"] = now / FPS
		if heat >= FULL:
			out["overheat_secs"] = now / FPS
			break
	return out


## Forecast for a BuildStats.compute result. arms: which arms fire.
## pilot: include the pilot's Heat Sinks / Thermal Baffles perks (the raid
## applies them to the player's robot only).
static func build_forecast(stats: Dictionary, arms: Array = ARMS, pilot: bool = false) -> Dictionary:
	var pd: Dictionary = stats.get("part_data", {})
	var ws: Array = []
	for slot in arms:
		if pd.has(slot):
			ws.append(pd[slot])
	return forecast(ws, float(stats.get("cooling", 10.0)) * (Perks.mult("heat_dissipation") if pilot else 1.0),
		float(stats.get("heat_capacity", FULL)), Perks.mult("heat_generation") if pilot else 1.0)


static func secs_text(secs: float) -> String:
	return "never overheats" if secs < 0.0 else "%.1f s" % secs
