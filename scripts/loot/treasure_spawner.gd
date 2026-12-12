class_name TreasureSpawner
extends RefCounted
## Places locked rooms and dig sites in a deployment after WorldGen and the
## containers are in. Everything comes from data/loot/treasure.json:
##   rooms.zones[map|*][zone] = {count, tiers}: tier rooms per zone
##   rooms.quests: named rooms on a map/zone, opened by a boss's key
##   dig.caches[zone]: unmapped buried caches
##   treasure maps held (vault or this run) for this map: marked dig sites
## Called by DeployWorld._spawn_loot(); on_item_found() handles a map
## picked up mid-run.

const MIN_ROOM_SPOTS := 2
const DIG_SPACING := 30.0
const GATE_CLEAR := 26.0     # keep dig sites off the Red Yard gate aprons


static func spawn(world: Node3D, info: Dictionary, map_id: String, rng: RandomNumberGenerator) -> Dictionary:
	var rooms := spawn_rooms(world, info, map_id, rng)
	var sites := spawn_dig_sites(world, info, map_id, rng)
	return {"rooms": rooms, "dig_sites": sites}


# ------------------------------------------------------------------ rooms
static func spawn_rooms(world: Node3D, info: Dictionary, map_id: String, rng: RandomNumberGenerator) -> Array:
	var cfg: Dictionary = Loot.section("rooms")
	if cfg.is_empty():
		return []
	var containers := world.get_tree().get_nodes_in_group(LootContainer.GROUP)
	# Count placed containers per building so rooms always have loot inside.
	var cands: Dictionary = {"outer": [], "red": []}
	for b in info.get("buildings", []):
		var bd: Dictionary = b
		if (bd.get("doors", []) as Array).is_empty():
			continue
		var n := _containers_in(bd, containers)
		if n < MIN_ROOM_SPOTS:
			continue
		var z := String(bd.get("zone", "outer"))
		if cands.has(z):
			(cands[z] as Array).append({"b": bd, "n": n})
	for z in cands:
		_shuffle(cands[z], rng)
		(cands[z] as Array).sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return int(a["n"]) > int(b["n"]))
	var out: Array = []
	var used: Dictionary = {}
	# Quest rooms first, in their district when possible.
	var quests: Dictionary = cfg.get("quests", {})
	for qid in quests:
		var q: Dictionary = quests[qid]
		if String(q.get("map", "")) != map_id:
			continue
		var z := String(q.get("zone", "outer"))
		var pick := _pick_building(cands.get(z, []), used, String(q.get("district", "")))
		if pick.is_empty():
			continue
		var def := q.duplicate()
		def["quest"] = qid
		out.append(_make_room(world, pick, int(q.get("tier", 3)), def, map_id, z, containers))
	# Then tier rooms.
	var zones: Dictionary = cfg.get("zones", {})
	var mz: Dictionary = zones.get(map_id, zones.get("*", {}))
	var types: Dictionary = cfg.get("types", {})
	for z in mz:
		var zc: Dictionary = mz[z]
		for i in int(zc.get("count", 0)):
			var pick := _pick_building(cands.get(z, []), used, "")
			if pick.is_empty():
				break
			var tier := int(_weighted(zc.get("tiers", {"1": 1}), rng))
			out.append(_make_room(world, pick, tier, types.get(str(tier), {}), map_id, String(z), containers))
	return out


static func _make_room(world: Node3D, b: Dictionary, tier: int, def: Dictionary, map_id: String, zone: String, containers: Array) -> LockedRoom:
	var r := LockedRoom.create(b, tier, def, map_id, zone)
	world.add_child(r)
	r.claim_containers(containers)
	return r


static func _containers_in(b: Dictionary, containers: Array) -> int:
	var c: Vector3 = b.get("center", Vector3.ZERO)
	var size: Vector3 = b.get("size", Vector3.ONE)
	var rot := float(b.get("rot", 0.0))
	var n := 0
	for node in containers:
		var lc := node as Node3D
		if lc == null or not is_instance_valid(lc):
			continue
		var local := (lc.global_position - c).rotated(Vector3.UP, -rot)
		if absf(local.x) < size.x * 0.5 - 0.2 and absf(local.z) < size.z * 0.5 - 0.2:
			n += 1
	return n


static func _pick_building(list: Array, used: Dictionary, district: String) -> Dictionary:
	var fallback: Dictionary = {}
	for e in list:
		var b: Dictionary = e["b"]
		var key := str(b.get("center"))
		if used.has(key):
			continue
		if district == "" or String(b.get("district", "")) == district:
			used[key] = true
			return b
		if fallback.is_empty():
			fallback = b
	if not fallback.is_empty():
		used[str(fallback.get("center"))] = true
	return fallback


# -------------------------------------------------------------- dig sites
## Treasure maps for this map: in the vault (brought from home) or found
## this run. One site per map copy, up to dig.max_mapped_sites.
static func held_maps(map_id: String) -> Array:
	var out: Array = []
	var all := Loot.section("items")
	for id in all:
		var it: Dictionary = all[id]
		if String(it.get("type", "")) != "treasure_map" or String(it.get("map", "")) != map_id:
			continue
		for k in Keyring.count(String(id)):
			out.append(String(id))
	return out


static func spawn_dig_sites(world: Node3D, info: Dictionary, map_id: String, rng: RandomNumberGenerator) -> Array:
	var cfg := Digging.config()
	var out: Array = []
	var taken: Array = []
	var max_mapped := int(cfg.get("max_mapped_sites", 3))
	for mid in held_maps(map_id):
		if out.size() >= max_mapped:
			break
		var s := spawn_mapped_site(world, info, map_id, String(mid), rng, taken)
		if s:
			out.append(s)
	var caches: Dictionary = cfg.get("caches", {})
	var tables: Dictionary = cfg.get("cache_table", {})
	for z in caches:
		for i in int(caches[z]):
			var p: Variant = _dig_spot(info, String(z), rng, taken)
			if p == null:
				break
			var s := DigSite.create(String(tables.get(z, "dig_cache")), 1, "", map_id, String(z), rng.randi() | 1)
			world.add_child(s)
			s.global_position = p
			out.append(s)
	return out


static func spawn_mapped_site(world: Node3D, info: Dictionary, map_id: String, map_item: String, rng: RandomNumberGenerator, taken: Array = []) -> DigSite:
	var it := Loot.item_info(map_item)
	var z := String(it.get("zone", "outer"))
	for n in world.get_tree().get_nodes_in_group(DigSite.GROUP):
		taken.append((n as Node3D).global_position)
	var p: Variant = _dig_spot(info, z, rng, taken)
	if p == null:
		p = _dig_spot(info, "", rng, taken)
	if p == null:
		return null
	var s := DigSite.create(String(it.get("dig_table", "dig_t2")), int(it.get("tier", 2)), map_item, map_id, z, rng.randi() | 1)
	world.add_child(s)
	s.global_position = p
	return s


## Open ground from WorldGen's spawn spots, spaced out from other sites.
static func _dig_spot(info: Dictionary, zone: String, rng: RandomNumberGenerator, taken: Array) -> Variant:
	var spots: Array = info.get("spawn_spots", [])
	if spots.is_empty():
		return null
	for attempt in 40:
		var sp: Dictionary = spots[rng.randi() % spots.size()]
		if zone != "" and String(sp.get("zone", "")) != zone:
			continue
		var p: Vector3 = sp["pos"]
		var ok := true
		for g in _gates(info):
			if (g as Vector3).distance_to(p) < GATE_CLEAR:
				ok = false
		for t in taken:
			if (t as Vector3).distance_to(p) < DIG_SPACING:
				ok = false
				break
		if ok:
			taken.append(p)
			return p
	return null


# ------------------------------------------------------------------ utils
static func _gates(info: Dictionary) -> Array:
	var out: Array = []
	var red: Dictionary = MapDB.zone(String(info.get("map_id", Loot.current_map)), "red")
	for g in red.get("gates", []):
		out.append(Vector3(float(g[0]), 0, float(g[1])))
	return out



static func _weighted(weights: Dictionary, rng: RandomNumberGenerator) -> String:
	var total := 0.0
	for k in weights:
		total += float(weights[k])
	var r := rng.randf() * total
	for k in weights:
		r -= float(weights[k])
		if r <= 0.0:
			return String(k)
	return String(weights.keys()[0])


static func _shuffle(arr: Array, rng: RandomNumberGenerator) -> void:
	for i in range(arr.size() - 1, 0, -1):
		var j := rng.randi() % (i + 1)
		var tmp: Variant = arr[i]
		arr[i] = arr[j]
		arr[j] = tmp
