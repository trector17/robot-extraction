class_name MissionPlaces
extends RefCounted
## Turns a mission step's place specs into a spot in this raid's world
## (WorldGen world_info + the map's districts), so missions.json never needs
## coordinates and survives maps being resized or re-laid out.
##
## Specs, tried in order (then "far", then "any", so a step always lands):
##   district:Name          a district by name (its landmark / centre)
##   landmark:Name          a landmark by exact name (world_info landmarks)
##   landmark~Word[@zone]   any landmark whose name contains Word
##   style:S[@zone]         a district of style S (town, containers,
##                          scrapheap, factory), the farthest from the drop
##   red                    deep in the Red Yard (farthest from the drop)
##   far                    the Outer Yard district farthest from the drop
##   any                    the centre of the map
## resolve(..., deep = true) moves the spot into open ground deep inside
## the place (recover / plant / destroy), away from walls and props.

const STYLE_WORDS := {"town": "town", "containers": "container", "scrapheap": "scrap", "factory": "factory"}
const SOLID := 1          # WorldGen.SOLID
const BRIDGE := 4         # WorldGen.BRIDGE


static func spec_ok(spec: String) -> bool:
	if spec in ["red", "far", "any"]:
		return true
	for p in ["district:", "landmark:", "landmark~"]:
		if spec.begins_with(p) and spec.length() > p.length():
			return true
	if spec.begins_with("style:"):
		var s := spec.get_slice(":", 1).get_slice("@", 0)
		return STYLE_WORDS.has(s)
	return false


## The map's districts with world positions: [{name, style, zone, center: Vector3, rect: Rect2}].
## Centres come from the matching world_info landmark when there is one.
static func districts(info: Dictionary, map_id: String) -> Array:
	var out: Array = []
	var lm := {}
	for l in info.get("landmarks", []):
		lm[String(l.get("name", ""))] = l
	var cfg := WorldGen.config(map_id)
	for d in cfg.get("districts", []):
		var r := _rect(d)
		var nm := String(d.get("name", d.get("id", "District")))
		var c := Vector3(r.get_center().x, 0, r.get_center().y)
		var zone := MapDB.zone_at(map_id, c) if MapDB.get_map(map_id).size() > 0 else _zone_default(c, cfg)
		if lm.has(nm):
			c = lm[nm]["pos"]
			zone = String(lm[nm].get("zone", zone))
		out.append({"name": nm, "style": String(d.get("style", "scrapheap")), "zone": String(d.get("zone", zone)), "center": c, "rect": r})
	return out


static func _zone_default(c: Vector3, cfg: Dictionary) -> String:
	var b: Dictionary = ((cfg.get("zones", {}) as Dictionary).get("red", {}) as Dictionary).get("bounds", {})
	if b.is_empty():
		return "outer"
	var bx: Array = b["x"]
	var bz: Array = b["z"]
	return "red" if c.x >= float(bx[0]) and c.x <= float(bx[1]) and c.z >= float(bz[0]) and c.z <= float(bz[1]) else "outer"


static func _rect(d: Dictionary) -> Rect2:
	if d.has("x") and d.has("z"):
		var ax: Array = d["x"]
		var az: Array = d["z"]
		return Rect2(float(ax[0]), float(az[0]), float(ax[1]) - float(ax[0]), float(az[1]) - float(az[0]))
	if d.has("bounds"):
		var bb: Dictionary = d["bounds"]
		var bx: Array = bb["x"]
		var bz: Array = bb["z"]
		return Rect2(float(bx[0]), float(bz[0]), float(bx[1]) - float(bx[0]), float(bz[1]) - float(bz[0]))
	var c: Array = d.get("center", d.get("pos", [0, 0]))
	var sz := Vector2(60, 60)
	if d.has("size"):
		var s: Variant = d["size"]
		if s is Array:
			sz = Vector2(float(s[0]), float(s[1] if (s as Array).size() > 1 else s[0]))
		else:
			sz = Vector2.ONE * float(s)
	elif d.has("radius"):
		sz = Vector2.ONE * float(d["radius"]) * 2.0
	return Rect2(float(c[0]) - sz.x * 0.5, float(c[1]) - sz.y * 0.5, sz.x, sz.y)


static func _spawn(map_id: String) -> Vector3:
	var sp: Array = WorldGen.config(map_id).get("spawn", [0, 200])
	return Vector3(float(sp[0]), 0, float(sp[1]))


## Resolves specs to {pos: Vector3, name, zone, spec (the one that matched), fallback: bool}.
static func resolve(info: Dictionary, map_id: String, specs: Array, rng: RandomNumberGenerator, deep: bool = false) -> Dictionary:
	var ds := districts(info, map_id)
	var all: Array = specs.duplicate()
	all.append("far")
	all.append("any")
	for i in all.size():
		var r := _one(info, map_id, String(all[i]), ds, rng, deep)
		if not r.is_empty():
			r["spec"] = String(all[i])
			r["fallback"] = i >= specs.size()
			if deep or bool(r.get("snap", false)):
				r["pos"] = open_spot(info, r["pos"], r.get("rect", Rect2()), rng)
			r.erase("snap")
			r.erase("rect")
			return r
	return {"pos": Vector3.ZERO, "name": "the yard", "zone": "outer", "spec": "any", "fallback": true}


static func _one(info: Dictionary, map_id: String, spec: String, ds: Array, rng: RandomNumberGenerator, deep: bool) -> Dictionary:
	var zone_f := ""
	var body := spec
	if spec.contains("@"):
		zone_f = spec.get_slice("@", 1)
		body = spec.get_slice("@", 0)
	var spawn := _spawn(map_id)
	if body.begins_with("district:"):
		var nm := body.substr(9)
		for d in ds:
			if String(d["name"]).to_lower() == nm.to_lower():
				return _from_district(d, info, rng, deep)
		return {}
	if body.begins_with("landmark:"):
		var nm2 := body.substr(9).to_lower()
		for l in info.get("landmarks", []):
			if String(l.get("name", "")).to_lower() == nm2:
				return {"pos": l["pos"], "name": String(l["name"]), "zone": String(l.get("zone", "outer")), "snap": true}
		return {}
	if body.begins_with("landmark~"):
		var word := body.substr(9).to_lower()
		var best: Dictionary = {}
		var best_d := -1.0
		for l in info.get("landmarks", []):
			var ln := String(l.get("name", ""))
			if not ln.to_lower().contains(word) or ln == "Drop Zone":
				continue
			if zone_f != "" and String(l.get("zone", "outer")) != zone_f:
				continue
			var dd := spawn.distance_to(l["pos"])
			if dd > best_d:
				best_d = dd
				best = {"pos": l["pos"], "name": ln, "zone": String(l.get("zone", "outer")), "snap": true}
		return best
	if body.begins_with("style:"):
		var style := body.substr(6)
		var cands: Array = ds.filter(func(d: Dictionary) -> bool:
			return String(d["style"]) == style and (zone_f == "" or String(d["zone"]) == zone_f))
		if cands.is_empty():
			return {}
		cands.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return spawn.distance_to(a["center"]) > spawn.distance_to(b["center"]))
		# One of the two farthest, so repeat raids don't always pick the same.
		return _from_district(cands[rng.randi_range(0, mini(1, cands.size() - 1))], info, rng, deep)
	if body == "red":
		var spots: Array = []
		for s in info.get("crate_spots", []):
			if String(s.get("zone", "")) == "red":
				spots.append(s["pos"])
		for s in info.get("container_spots", []):
			if String(s.get("zone", "")) == "red" and not bool(s.get("indoor", false)):
				spots.append(s["pos"])
		if spots.is_empty():
			var reds: Array = ds.filter(func(d: Dictionary) -> bool: return String(d["zone"]) == "red")
			if reds.is_empty():
				return {}
			reds.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return spawn.distance_to(a["center"]) > spawn.distance_to(b["center"]))
			return _from_district(reds[0], info, rng, deep)
		spots.sort_custom(func(a: Vector3, b: Vector3) -> bool: return spawn.distance_to(a) > spawn.distance_to(b))
		var p: Vector3 = spots[rng.randi_range(0, mini(5, spots.size() - 1))]
		return {"pos": p, "name": _district_name_at(ds, p, "the Red Yard"), "zone": "red", "snap": true}
	if body == "far":
		var outer: Array = ds.filter(func(d: Dictionary) -> bool: return String(d["zone"]) != "red")
		if outer.is_empty():
			return {}
		outer.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return spawn.distance_to(a["center"]) > spawn.distance_to(b["center"]))
		return _from_district(outer[0], info, rng, deep)
	if body == "any":
		return {"pos": Vector3.ZERO, "name": "the middle of the yard", "zone": "outer", "snap": true}
	return {}


static func _district_name_at(ds: Array, p: Vector3, default: String) -> String:
	for d in ds:
		if (d["rect"] as Rect2).has_point(Vector2(p.x, p.z)):
			return String(d["name"])
	return default


## A district as a place. Deep: an open patrol / spawn / outdoor container
## spot near the middle of the district (the middle third).
static func _from_district(d: Dictionary, info: Dictionary, rng: RandomNumberGenerator, deep: bool) -> Dictionary:
	var out := {"pos": d["center"], "name": String(d["name"]), "zone": String(d["zone"]), "rect": d["rect"], "snap": true}
	if not deep:
		return out
	var r: Rect2 = d["rect"]
	var c := Vector2((d["center"] as Vector3).x, (d["center"] as Vector3).z)
	var lim := minf(r.size.x, r.size.y) * 0.32
	var cands: Array = []
	for key in ["patrol_points", "spawn_spots"]:
		for s in info.get(key, []):
			var p: Variant = s.get("pos", s) if s is Dictionary else s
			if p is Vector3 and r.has_point(Vector2(p.x, p.z)) and Vector2(p.x, p.z).distance_to(c) <= lim:
				cands.append(p)
	for s in info.get("container_spots", []):
		if not bool(s.get("indoor", false)) and r.has_point(Vector2(s["pos"].x, s["pos"].z)) and Vector2(s["pos"].x, s["pos"].z).distance_to(c) <= lim:
			cands.append(s["pos"])
	if not cands.is_empty():
		cands.sort_custom(func(a: Vector3, b: Vector3) -> bool: return Vector2(a.x, a.z).distance_to(c) < Vector2(b.x, b.z).distance_to(c))
		out["pos"] = cands[rng.randi_range(0, mini(3, cands.size() - 1))]
	return out


## True when a robot can stand at p: inside the playable area, not on a
## solid cell of the placement grid (if the map has one), not in water.
static func open_at(info: Dictionary, p: Vector3, r: float = 2.5) -> bool:
	var nav: Dictionary = info.get("nav", {})
	if nav.is_empty():
		return true
	var half := float(nav["half"])
	var cell := float(nav["cell"])
	var nc := int(nav["nc"])
	var grid: PackedByteArray = nav["grid"] if nav["grid"] is PackedByteArray else PackedByteArray(nav["grid"])
	if absf(p.x) > half - 6.0 or absf(p.z) > half - 6.0:
		return false
	for iz in range(int(floor((p.z - r + half) / cell)), int(floor((p.z + r + half) / cell)) + 1):
		for ix in range(int(floor((p.x - r + half) / cell)), int(floor((p.x + r + half) / cell)) + 1):
			if ix < 0 or iz < 0 or ix >= nc or iz >= nc:
				return false
			var g := int(grid[iz * nc + ix])
			if g == SOLID or g == BRIDGE:
				return false
	return WorldGen.is_walkable(info, p, r)


## Nearest open spot to p (ring search out to 40 m), preferring inside rect.
static func open_spot(info: Dictionary, p: Vector3, rect: Rect2 = Rect2(), _rng: RandomNumberGenerator = null) -> Vector3:
	var base := Vector3(p.x, 0, p.z)
	if open_at(info, base):
		return Vector3(base.x, WorldGen.surface_at(base), base.z)
	var fallback := Vector3.INF
	for ring in range(1, 21):
		var rad := ring * 2.0
		var n := 8 + ring * 2
		for k in n:
			var q := base + Vector3(cos(TAU * k / n), 0, sin(TAU * k / n)) * rad
			if not open_at(info, q):
				continue
			if rect.size == Vector2.ZERO or rect.has_point(Vector2(q.x, q.z)):
				return Vector3(q.x, WorldGen.surface_at(q), q.z)
			if fallback == Vector3.INF:
				fallback = q
	var out: Vector3 = fallback if fallback != Vector3.INF else base
	return Vector3(out.x, WorldGen.surface_at(out), out.z)  # relief-aware: on the hill, not under it
