class_name RepairLinks
extends RefCounted
## Places Repair Link stations (scripts/deploy/repair_link.gd) for a raid and
## feeds their minimap markers. A few per zone (data/repair_links.json
## "per_zone", per-map override under "maps"), only on open ground that
## WorldGen.is_walkable accepts, away from buildings/obstacles, the drop
## point, extracts and each other. Deterministic for a seed.

const RepairLinkScript := preload("res://scripts/deploy/repair_link.gd")


## Returns [{pos: Vector3, zone: String, rot: float}].
static func plan(world_info: Dictionary, map_id: String, seed: int) -> Array:
	var cfg := RepairLinkScript.config()
	var per: Dictionary = cfg.get("per_zone", {"outer": 3, "red": 1})
	var over: Variant = (cfg.get("maps", {}) as Dictionary).get(map_id, {})
	if over is Dictionary and (over as Dictionary).has("per_zone"):
		per = (over as Dictionary)["per_zone"]
	var spacing := float(cfg.get("min_spacing", 90.0))
	var avoid: Array = []
	var mc := MapDB.get_map(map_id)
	if mc.has("spawn"):
		avoid.append({"pos": MapDB.v3(mc["spawn"]), "radius": float(cfg.get("avoid_spawn", 50.0))})
	for e in MapDB.extracts(map_id):
		avoid.append({"pos": MapDB.v3(e["pos"]), "radius": float(cfg.get("avoid_extract", 26.0))})
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var out: Array = []
	var zones: Array = per.keys()
	zones.sort()
	for z in zones:
		var want := int(per[z])
		if want <= 0:
			continue
		var cands := RaidEventDB.open_spots(world_info, map_id, String(z), 3.0, avoid)
		cands = cands.filter(func(p: Vector3) -> bool: return is_site_ok(world_info, p))
		# Shuffle deterministically, then take spots far enough apart. Relax
		# the spacing if the zone is too cramped to fit them all.
		for i in range(cands.size() - 1, 0, -1):
			var j := rng.randi_range(0, i)
			var tmp: Vector3 = cands[i]
			cands[i] = cands[j]
			cands[j] = tmp
		var got := 0
		var sp := spacing
		while got < want and sp >= 20.0:
			for p in cands:
				if got >= want:
					break
				var ok := true
				for o in out:
					if (o["pos"] as Vector3).distance_to(p) < sp:
						ok = false
						break
				if ok:
					out.append({"pos": p, "zone": String(z), "rot": rng.randf_range(-PI, PI)})
					got += 1
			sp *= 0.6
	return out


## A station needs its whole footprint plus the tether ring on dry, open
## walkable ground (not water, cliffs, hills, buildings or obstacles).
static func is_site_ok(world_info: Dictionary, p: Vector3) -> bool:
	if not WorldGen.is_walkable(world_info, p, 2.5):
		return false
	if not RaidEventDB.is_open(world_info, p, 2.5):
		return false
	for k in 8:
		var q := p + Vector3.FORWARD.rotated(Vector3.UP, k * TAU / 8.0) * 4.0
		if not WorldGen.is_walkable(world_info, q, 0.5):
			return false
	return true


## Builds the stations for a DeployWorld and logs a heads-up line.
static func attach(world: Node3D) -> Array:
	var wi: Variant = world.get("world_info")
	var map_id := String(world.get("map_id"))
	var rng: Variant = world.get("rng")
	var seed := (rng as RandomNumberGenerator).randi() if rng is RandomNumberGenerator else 1
	var out: Array = []
	for s in plan(wi if wi is Dictionary else {}, map_id, seed ^ 0x4e9a1):
		var st: RepairLink = RepairLinkScript.new()
		st.setup(String(s["zone"]), world)
		world.add_child(st)
		st.global_position = s["pos"]
		st.rotation.y = float(s["rot"])
		out.append(st)
	if not out.is_empty() and world.has_method("log_msg"):
		world.call("log_msg", "Repair Links: %d green-cross stations on your map. Loud, slow, limited charges." % out.size())
	return out


## Minimap / tactical map markers (RaidEvents.markers adds these).
static func markers(tree: SceneTree) -> Array:
	var out: Array = []
	if tree == null:
		return out
	for n in tree.get_nodes_in_group(RepairLinkScript.GROUP):
		var st := n as RepairLink
		if st == null or not is_instance_valid(st) or not st.is_inside_tree():
			continue
		var s := st.state()
		var col := RepairLink.READY_COL
		if s == "recharging":
			col = RepairLink.COOL_COL
		elif s == "drained":
			col = RepairLink.SPENT_COL
		var label := "Repair Link"
		if s == "drained":
			label = "Repair Link (drained)"
		out.append({"pos": Vector2(st.global_position.x, st.global_position.z), "kind": "repair", "color": col, "label": label})
	return out
