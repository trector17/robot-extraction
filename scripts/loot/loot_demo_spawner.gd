class_name LootDemoSpawner
extends RefCounted
## Scatters loot containers and a guarded locked crate around the current
## Outer Yard so the loot loop can be played before the bigger deployment
## maps land. Placement keeps clear of spawn, extracts and rogue bots.

const DEMO_KINDS: Array[String] = [
	"box", "box", "bag", "duffel", "crate", "crate", "toolbox",
	"locker", "locker", "server_rack", "scrap_heap", "scrap_heap", "safe", "bag",
]
const MIN_FROM_SPAWN := 12.0
const MIN_FROM_ENEMY := 10.0
const MIN_FROM_EXTRACT := 7.0
const MIN_BETWEEN := 6.0


## Spawns ~14 containers plus one tier 1 crate near the Sentinel. `yard` is
## the yard node (needs SPAWN_POINT, EXTRACT_POINTS, MAP_HALF constants via
## its script). Returns the spawned nodes.
static func spawn(yard: Node3D, rng: RandomNumberGenerator) -> Array:
	var out: Array = []
	var spawn_pt: Vector3 = yard.get("SPAWN_POINT") if yard.get("SPAWN_POINT") != null else Vector3.ZERO
	var extracts: Array = yard.get("EXTRACT_POINTS") if yard.get("EXTRACT_POINTS") != null else []
	var half: float = float(yard.get("MAP_HALF")) if yard.get("MAP_HALF") != null else 80.0
	var enemies := yard.get_tree().get_nodes_in_group("enemies")
	var taken: Array[Vector3] = []
	var blocked: Variant = yard.get("_blocked")  # yard obstacles avoid these
	for kind in DEMO_KINDS:
		var spot: Variant = _find_spot(rng, half - 8.0, spawn_pt, extracts, enemies, taken)
		if spot == null:
			continue  # no valid spot: skip rather than land on spawn or an extract
		var p: Vector3 = spot
		taken.append(p)
		if blocked is Array:
			(blocked as Array).append(p)
		var c := LootContainer.create(kind, Loot.current_map, Loot.current_zone, rng.randi() | 1)
		yard.add_child(c)
		c.global_position = p
		c.rotation.y = rng.randf_range(0, TAU)
		out.append(c)

	# Guarded prize: a tier 1 crate a few metres from the Sentinel.
	var guard: Node3D = null
	for e in enemies:
		if String(e.get("enemy_type")) == "sentinel" or String(e.get("display_name")) == "Sentinel":
			guard = e
			break
	var crate_pos: Vector3
	if guard:
		crate_pos = guard.global_position + Vector3(rng.randf_range(-3, 3), 0, -3.5)
	elif not extracts.is_empty():
		crate_pos = (extracts[0] as Vector3).lerp(Vector3.ZERO, 0.15)
	else:
		crate_pos = Vector3(0, 0, -20)
	var crate := LockedCrate.create(1)
	yard.add_child(crate)
	crate.global_position = Vector3(crate_pos.x, WorldGen.surface_at(crate_pos), crate_pos.z)  # relief-aware
	out.append(crate)
	return out


## Returns a valid Vector3, or null after 60 failed tries.
static func _find_spot(rng: RandomNumberGenerator, half: float, spawn_pt: Vector3, extracts: Array, enemies: Array, taken: Array[Vector3]) -> Variant:
	var p := Vector3.ZERO
	for attempt in 60:
		p = Vector3(rng.randf_range(-half, half), 0, rng.randf_range(-half, half))
		if _flat(p, spawn_pt) < MIN_FROM_SPAWN:
			continue
		var ok := true
		for ex in extracts:
			if _flat(p, ex) < MIN_FROM_EXTRACT:
				ok = false
		for e in enemies:
			if _flat(p, (e as Node3D).global_position) < MIN_FROM_ENEMY:
				ok = false
		for t in taken:
			if _flat(p, t) < MIN_BETWEEN:
				ok = false
		if ok:
			return p
	return null


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
