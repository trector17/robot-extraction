class_name Attachments
extends RefCounted
## Attachments (mods) for robot parts. Data: data/attachments.json.
##
## An attachment instance is {"uid": "a_N", "id": String} plus "found": true
## while it was picked up (or mounted from the bag) during a run and is not
## secured yet. A part instance holds its mounted attachments in
## part["mods"] = {socket: attachment instance}.
##
## BuildStats.effective_part() calls apply() so mounted mods change the
## numbers the garage shows and the robot uses.

const DATA_PATH := "res://data/attachments.json"

static var _data: Dictionary = {}
static var _uid_counter: int = 0


static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(DATA_PATH, FileAccess.READ)
		var d: Variant = JSON.parse_string(f.get_as_text()) if f else null
		_data = d if d is Dictionary else {"attachments": {}, "sockets": {}}
	return _data


static func reload() -> void:
	_data = {}
	data()


static func all_ids() -> Array:
	var ids: Array = (data().get("attachments", {}) as Dictionary).keys()
	ids.sort()
	return ids


static func info(id: String) -> Dictionary:
	return (data().get("attachments", {}) as Dictionary).get(id, {})


static func exists(id: String) -> bool:
	return not info(id).is_empty()


static func att_name(id: String) -> String:
	return String(info(id).get("name", id))


static func tier(id: String) -> int:
	return int(info(id).get("tier", 1))


static func socket_label(socket: String) -> String:
	return String((data().get("socket_labels", {}) as Dictionary).get(socket, socket.capitalize()))


## Fresh attachment instance (not in any stash yet).
static func make(id: String) -> Dictionary:
	_uid_counter += 1
	return {"uid": "a_r%d_%d" % [Time.get_ticks_usec() % 1000000, _uid_counter], "id": id}


## Socket names a part offers ([] for chips, companion parts, unknown ids).
static func sockets_for(part_id: String) -> Array:
	var p := PartDB.get_part(part_id)
	if p.is_empty() or bool(p.get("companion_only", false)):
		return []
	var key := String(p.get("slot", ""))
	if key == "weapon":
		key = "weapon_melee" if String(p.get("kind", "ranged")) == "melee" else "weapon_ranged"
	return ((data().get("sockets", {}) as Dictionary).get(key, []) as Array).duplicate()


## "" if attachment `id` can go into `socket` of part `part_id`, else why not.
static func fit_error(id: String, part_id: String, socket: String) -> String:
	if not exists(id):
		return "Unknown attachment."
	if not sockets_for(part_id).has(socket):
		return "%s has no %s socket." % [PartDB.part_name(part_id), socket_label(socket)]
	if String(info(id).get("socket", "")) != socket:
		return "%s fits a %s socket, not %s." % [att_name(id), socket_label(String(info(id).get("socket", ""))), socket_label(socket)]
	return ""


## The socket on `part_id` that attachment `id` would use, or "".
static func socket_on(id: String, part_id: String) -> String:
	var s := String(info(id).get("socket", ""))
	return s if sockets_for(part_id).has(s) else ""


static func mods_of(part_inst: Dictionary) -> Dictionary:
	var m: Variant = part_inst.get("mods", {})
	return m if m is Dictionary else {}


## Mounts an attachment instance on a part instance (both dicts, edited in
## place). Returns "" or an error. The socket must be empty.
static func mount(part_inst: Dictionary, socket: String, att: Dictionary) -> String:
	var err := fit_error(String(att.get("id", "")), String(part_inst.get("id", "")), socket)
	if err != "":
		return err
	var mods := mods_of(part_inst).duplicate()
	if mods.has(socket):
		return "The %s socket is taken. Remove %s first." % [socket_label(socket), att_name(String(mods[socket].get("id", "")))]
	mods[socket] = att
	part_inst["mods"] = mods
	return ""


## Removes and returns the attachment in `socket` ({} if empty).
static func unmount(part_inst: Dictionary, socket: String) -> Dictionary:
	var mods := mods_of(part_inst).duplicate()
	if not mods.has(socket):
		return {}
	var att: Dictionary = mods[socket]
	mods.erase(socket)
	part_inst["mods"] = mods
	return att


## Applies mounted mods to an effective part dictionary (edited and returned).
static func apply(p: Dictionary, mods: Dictionary) -> Dictionary:
	for socket in mods:
		var a: Variant = mods[socket]
		if not (a is Dictionary):
			continue
		var stats: Dictionary = info(String(a.get("id", ""))).get("stats", {})
		for key in stats:
			var k := String(key)
			var v := float(stats[key])
			if k.ends_with("_pct"):
				var field := k.trim_suffix("_pct")
				if p.has(field):
					p[field] = float(p[field]) * maxf(0.0, 1.0 + v / 100.0)
			elif k.ends_with("_add"):
				var field2 := k.trim_suffix("_add")
				p[field2] = float(p.get(field2, 0.0)) + v
	return p


const STAT_LABELS := {
	"damage": "damage", "fire_rate": "fire rate", "heat": "heat", "range": "range",
	"spread": "spread", "health": "part health", "weight": "weight", "power": "power draw",
	"cargo": "cargo", "capacity": "weight capacity", "speed": "speed", "output": "power output",
	"cooling": "cooling",
}


## "-20% spread, -5% heat"
static func describe(id: String) -> String:
	var bits: Array[String] = []
	var stats: Dictionary = info(id).get("stats", {})
	for key in stats:
		var k := String(key)
		var v := int(stats[key])
		if k.ends_with("_pct"):
			bits.append("%+d%% %s" % [v, STAT_LABELS.get(k.trim_suffix("_pct"), k.trim_suffix("_pct"))])
		elif k.ends_with("_add"):
			bits.append("%+d %s" % [v, STAT_LABELS.get(k.trim_suffix("_add"), k.trim_suffix("_add"))])
	return ", ".join(bits)


## Scrap from breaking an attachment down at base.
static func scrap_value(id: String) -> int:
	return int(info(id).get("scrap", 4))


# ------------------------------------------------------------------ drops
## Rolls a random attachment id for a zone ("outer" / "red"), weighted by tier.
static func roll_id(rng: RandomNumberGenerator, zone: String = "outer") -> String:
	var weights: Dictionary = (data().get("drops", {}) as Dictionary).get("zone_tier_weights", {})
	var w: Array = weights.get(zone, weights.get("outer", [0, 1, 1, 1, 0, 0]))
	var by_tier := {}
	for id in all_ids():
		if bool(info(String(id)).get("vault_only", false)):
			continue  # locked rooms and buried caches only (data/loot/treasure.json)
		var t := tier(String(id))
		if not by_tier.has(t):
			by_tier[t] = []
		(by_tier[t] as Array).append(id)
	var total := 0.0
	for t in by_tier:
		total += float(w[t]) if int(t) < w.size() else 0.0
	if total <= 0.0:
		return ""
	var r := rng.randf() * total
	var keys: Array = by_tier.keys()
	keys.sort()
	for t in keys:
		var wt := float(w[t]) if int(t) < w.size() else 0.0
		if r < wt:
			var list: Array = by_tier[t]
			return String(list[rng.randi() % list.size()])
		r -= wt
	return ""


## Optional extra attachment drop for a container of `kind` (or "wreck").
## Draws from the given rng after the loot table, so table results stay
## the same as before attachments existed.
static func roll_bonus(kind: String, zone: String, rng: RandomNumberGenerator) -> Array:
	var drops: Dictionary = data().get("drops", {})
	var chance := float(drops.get("wreck_chance", 0.0)) if kind == "wreck" else \
		float((drops.get("container_chance", {}) as Dictionary).get(kind, (drops.get("container_chance", {}) as Dictionary).get("default", 0.0)))
	if rng.randf() >= chance:
		return []
	var id := roll_id(rng, zone if zone != "" else "outer")
	if id == "":
		return []
	return [{"kind": "attachment", "instance": make(id)}]
