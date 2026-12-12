class_name RaidEventDB
extends RefCounted
## Read-only access to data/events.json plus the pure, seed-driven helpers
## the RaidEvents director uses: the per-run schedule and spot picking from
## WorldGen's world_info. Everything here is static and deterministic, so
## tests can check schedules without building a world.

const PATH := "res://data/events.json"

static var _data: Dictionary = {}


static func data() -> Dictionary:
	if _data.is_empty():
		var f := FileAccess.open(PATH, FileAccess.READ)
		var parsed: Variant = JSON.parse_string(f.get_as_text()) if f else null
		if typeof(parsed) != TYPE_DICTIONARY:
			push_error("RaidEventDB: cannot read %s" % PATH)
			return {}
		_data = parsed
	return _data


static func event_ids() -> Array:
	var ids: Array = (data().get("events", {}) as Dictionary).keys()
	ids.sort()
	return ids


static func event_cfg(id: String) -> Dictionary:
	return (data().get("events", {}) as Dictionary).get(id, {})


static func hack_cfg() -> Dictionary:
	return data().get("hack", {})


static func terminal_cfg() -> Dictionary:
	return data().get("terminals", {})


static func terminal_type(t: String) -> Dictionary:
	return (terminal_cfg().get("types", {}) as Dictionary).get(t, {})


static func color(a: Variant, fallback: Color = Color.WHITE) -> Color:
	if a is Array and (a as Array).size() >= 3:
		return Color(float(a[0]), float(a[1]), float(a[2]))
	return fallback


static func range2(a: Variant, fallback: Vector2) -> Vector2:
	if a is Array and (a as Array).size() >= 2:
		return Vector2(float(a[0]), float(a[1]))
	if a is float or a is int:
		return Vector2(float(a), float(a))
	return fallback


## Zone weights of an event, limited to the zones this map has.
static func zone_weights(id: String, map_id: String) -> Dictionary:
	var out: Dictionary = {}
	var zones: Dictionary = MapDB.get_map(map_id).get("zones", {})
	var w: Dictionary = event_cfg(id).get("weight", {})
	for z in w:
		if zones.has(z) and float(w[z]) > 0.0:
			out[String(z)] = float(w[z])
	return out


static func weighted_key(weights: Dictionary, rng: RandomNumberGenerator) -> String:
	var keys: Array = weights.keys()
	keys.sort()  # dictionary order must not change the result
	var total := 0.0
	for k in keys:
		total += float(weights[k])
	if total <= 0.0:
		return ""
	var r := rng.randf() * total
	for k in keys:
		r -= float(weights[k])
		if r <= 0.0:
			return String(k)
	return String(keys[keys.size() - 1])


## The run's event schedule: [{id, zone, start, index}] sorted by start.
## Same seed and map give the same schedule.
static func schedule(seed: int, map_id: String) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var sc: Dictionary = data().get("schedule", {})
	var cnt := range2(sc.get("count", [2, 4]), Vector2(2, 4))
	var n := rng.randi_range(int(cnt.x), int(cnt.y))
	var min_gap := float(sc.get("min_gap", 60))
	var spread := float(sc.get("spread", 150))
	var used: Dictionary = {}
	var last_of: Dictionary = {}
	var out: Array = []
	var last := -INF
	for i in n:
		var cands: Dictionary = {}
		var lows: Dictionary = {}
		for id in event_ids():
			var cfg := event_cfg(id)
			var zw := zone_weights(id, map_id)
			if zw.is_empty() or int(used.get(id, 0)) >= int(cfg.get("max_per_run", 1)):
				continue
			var win := range2(cfg.get("start", [60, 600]), Vector2(60, 600))
			var low := maxf(win.x, last + min_gap)
			if last_of.has(id):
				low = maxf(low, float(last_of[id]) + float(cfg.get("cooldown", 0)))
			if low > win.y:
				continue
			var w := 0.0
			for z in zw:
				w += float(zw[z])
			cands[id] = w
			lows[id] = Vector2(low, minf(win.y, low + spread))
		if cands.is_empty():
			break
		var pick := weighted_key(cands, rng)
		var span: Vector2 = lows[pick]
		var start := snappedf(rng.randf_range(span.x, span.y), 0.1)
		var zone := weighted_key(zone_weights(pick, map_id), rng)
		used[pick] = int(used.get(pick, 0)) + 1
		last_of[pick] = start
		last = start
		out.append({"id": pick, "zone": zone, "start": start})
	out.sort_custom(func(a, b) -> bool: return float(a["start"]) < float(b["start"]))
	for i in out.size():
		out[i]["index"] = i
	return out


# ------------------------------------------------------------ world_info
## Districts of a zone as [{name, center, zone}], from world_info building
## and spawn spot data (works for any map WorldGen builds), sorted by name.
static func districts(world_info: Dictionary, zone: String = "") -> Array:
	var acc: Dictionary = {}
	for b in world_info.get("buildings", []):
		var dn := String(b.get("district", ""))
		if dn == "":
			continue
		if not acc.has(dn):
			acc[dn] = {"name": dn, "sum": Vector3.ZERO, "n": 0, "zone": String(b.get("zone", "outer"))}
		acc[dn]["sum"] += b["center"]
		acc[dn]["n"] += 1
	for s in world_info.get("spawn_spots", []):
		var dn := String(s.get("district", ""))
		if dn == "":
			continue
		if not acc.has(dn):
			acc[dn] = {"name": dn, "sum": Vector3.ZERO, "n": 0, "zone": String(s.get("zone", "outer"))}
		acc[dn]["sum"] += s["pos"]
		acc[dn]["n"] += 1
	var out: Array = []
	for dn in acc:
		var a: Dictionary = acc[dn]
		if zone != "" and String(a["zone"]) != zone:
			continue
		var c: Vector3 = a["sum"] / float(maxi(1, int(a["n"])))
		out.append({"name": String(dn), "center": Vector3(c.x, 0, c.z), "zone": String(a["zone"])})
	out.sort_custom(func(a, b) -> bool: return String(a["name"]) < String(b["name"]))
	return out


static func district_name_at(world_info: Dictionary, pos: Vector3) -> String:
	var best := ""
	var bd := INF
	for d in districts(world_info):
		var dd := (d["center"] as Vector3).distance_to(Vector3(pos.x, 0, pos.z))
		if dd < bd:
			bd = dd
			best = String(d["name"])
	return best


## True if a point is clear of buildings (with margin) and obstacles.
static func is_open(world_info: Dictionary, p: Vector3, margin: float) -> bool:
	for b in world_info.get("buildings", []):
		var c: Vector3 = b["center"]
		var size: Vector3 = b["size"]
		var local := (p - c).rotated(Vector3.UP, -float(b.get("rot", 0.0)))
		if absf(local.x) < size.x * 0.5 + margin and absf(local.z) < size.z * 0.5 + margin:
			return false
	for o in world_info.get("obstacles", []):
		var op: Vector3 = o["pos"]
		if Vector2(op.x - p.x, op.z - p.z).length() < float(o.get("radius", 1.0)) + margin * 0.6:
			return false
	return true


## Open outdoor spots of a zone (patrol points and spawn spots), sorted for
## determinism. avoid: Array of {pos, radius}.
static func open_spots(world_info: Dictionary, map_id: String, zone: String, margin: float, avoid: Array = []) -> Array:
	var out: Array = []
	for key in ["patrol_points", "spawn_spots"]:
		for s in world_info.get(key, []):
			var p: Vector3 = s["pos"]
			if zone != "" and MapDB.zone_at(map_id, p) != zone:
				continue
			if not is_open(world_info, p, margin):
				continue
			var ok := true
			for a in avoid:
				if (a["pos"] as Vector3).distance_to(p) < float(a["radius"]):
					ok = false
					break
			if ok:
				out.append(Vector3(p.x, 0, p.z))
	out.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.x < b.x if a.x != b.x else a.z < b.z)
	return out
