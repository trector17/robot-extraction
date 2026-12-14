class_name TerminalPlacer
extends RefCounted
## Places hackable terminals across a map's districts from WorldGen's
## building data: per district, up to terminals.per_district terminals beside
## building doors (outside, offset from the doorway so they never block it).
## Types are weighted from data/events.json "terminals.types"; a type with a
## "zones" list only appears in those zones, and beacon terminals only on
## maps that have call-in lifts. Deterministic for a given seed. A rare
## Courier Uplink (C59) is rolled on top of these (see _add_courier).


## Returns [{pos: Vector3, rot: float, type: String, zone, district, seed}].
static func plan(world_info: Dictionary, map_id: String, seed: int, avoid: Array = []) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed
	var tc := RaidEventDB.terminal_cfg()
	var per := int(tc.get("per_district", 1))
	var cap := int(tc.get("max", 10))
	var has_lifts := false
	for e in MapDB.extracts(map_id):
		if String(e.get("mode", "fixed")) == "call_in":
			has_lifts = true
	# Buildings with doors, grouped by district (sorted for determinism).
	var by_district: Dictionary = {}
	for b in world_info.get("buildings", []):
		if (b.get("doors", []) as Array).is_empty():
			continue
		var dn := String(b.get("district", ""))
		if dn == "":
			dn = String(b.get("zone", "outer"))
		if not by_district.has(dn):
			by_district[dn] = []
		by_district[dn].append(b)
	var names: Array = by_district.keys()
	names.sort()
	var out: Array = []
	for dn in names:
		var list: Array = by_district[dn]
		list.sort_custom(func(a, b) -> bool:
			var ca: Vector3 = a["center"]
			var cb: Vector3 = b["center"]
			return ca.x < cb.x if ca.x != cb.x else ca.z < cb.z)
		var placed := 0
		var tries := 0
		while placed < per and tries < list.size() * 2 and out.size() < cap:
			tries += 1
			var b: Dictionary = list[rng.randi() % list.size()]
			var spot := _door_spot(b, rng)
			if spot.is_empty():
				continue
			var p: Vector3 = spot["pos"]
			if not RaidEventDB.is_open(world_info, p, 0.6):
				continue
			var clash := false
			for o in out:
				if (o["pos"] as Vector3).distance_to(p) < 25.0:
					clash = true
			for a in avoid:
				if (a["pos"] as Vector3).distance_to(p) < float(a["radius"]):
					clash = true
			if clash:
				continue
			var z := MapDB.zone_at(map_id, p)
			var t := _pick_type(tc, z, has_lifts, rng)
			if t == "":
				continue
			out.append({"pos": p, "rot": float(spot["rot"]), "type": t, "zone": z, "district": dn, "seed": rng.randi() | 1})
			placed += 1
	_add_courier(out, by_district, names, map_id, seed, world_info, avoid)
	return out


## C59 Courier Uplink: a rare extra terminal, rolled once per run on its own
## RNG (so the other terminals don't move), beside a door in one of its
## zones (Outer Yard: the Red Yard is one-way and has no uplink).
static func _add_courier(out: Array, by_district: Dictionary, names: Array, map_id: String, seed: int, world_info: Dictionary, avoid: Array) -> void:
	var info := RaidEventDB.terminal_type("courier")
	if info.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([seed, "courier"])
	if rng.randf() >= float(info.get("chance", 0.0)):
		return
	var zs: Variant = info.get("zones", null)
	var cands: Array = []
	for dn in names:
		for b in by_district[dn]:
			var z := MapDB.zone_at(map_id, b["center"])
			if zs is Array and not (zs as Array).has(z):
				continue
			cands.append([dn, b])
	for i in mini(cands.size() * 2, 40):
		if cands.is_empty():
			return
		var pick: Array = cands[rng.randi() % cands.size()]
		var spot := _door_spot(pick[1], rng)
		if spot.is_empty():
			continue
		var p: Vector3 = spot["pos"]
		if not RaidEventDB.is_open(world_info, p, 1.3):  # the dish and footing are wider than a console
			continue
		var z := MapDB.zone_at(map_id, p)
		if zs is Array and not (zs as Array).has(z):
			continue
		var clash := false
		for o in out:
			if (o["pos"] as Vector3).distance_to(p) < 25.0:
				clash = true
		for a in avoid:
			if (a["pos"] as Vector3).distance_to(p) < float(a["radius"]):
				clash = true
		if clash:
			continue
		out.append({"pos": p, "rot": float(spot["rot"]), "type": "courier", "zone": z, "district": String(pick[0]), "seed": rng.randi() | 1})
		return


## A spot just outside a door, shifted sideways, facing away from the wall.
static func _door_spot(b: Dictionary, rng: RandomNumberGenerator) -> Dictionary:
	var doors: Array = b.get("doors", [])
	var c: Vector3 = b["center"]
	var size: Vector3 = b["size"]
	var rot := float(b.get("rot", 0.0))
	var door: Vector3 = doors[rng.randi() % doors.size()]
	# Outward normal: the door's side of the building in local space.
	var local := (door - c).rotated(Vector3.UP, -rot)
	var n := Vector3.ZERO
	if absf(local.x) / maxf(size.x, 0.1) > absf(local.z) / maxf(size.z, 0.1):
		n = Vector3(signf(local.x), 0, 0)
	else:
		n = Vector3(0, 0, signf(local.z))
	var out_n := n.rotated(Vector3.UP, rot)
	var side := out_n.cross(Vector3.UP)
	var p := door + out_n * 1.4 + side * (2.4 if rng.randf() < 0.5 else -2.4)
	p.y = 0.0
	# The terminal's screen faces +z: face it outward.
	return {"pos": p, "rot": atan2(out_n.x, out_n.z)}


static func _pick_type(tc: Dictionary, zone: String, has_lifts: bool, rng: RandomNumberGenerator) -> String:
	var w: Dictionary = {}
	var types: Dictionary = tc.get("types", {})
	for t in types:
		var info: Dictionary = types[t]
		if float(info.get("w", 0)) <= 0.0:
			continue
		var zs: Variant = info.get("zones", null)
		if zs is Array and not (zs as Array).has(zone):
			continue
		if t == "beacon" and not has_lifts:
			continue
		w[String(t)] = float(info["w"])
	return RaidEventDB.weighted_key(w, rng)


## Builds the planned terminals as HackTerminal children of `parent`.
static func spawn(parent: Node3D, plan_list: Array, director: Node) -> Array:
	var out: Array = []
	for p in plan_list:
		var t := HackTerminal.create(String(p["type"]), int(p["seed"]))
		t.zone = String(p["zone"])
		t.district = String(p["district"])
		t.director = director
		parent.add_child(t)
		t.global_position = p["pos"]
		t.rotation.y = float(p["rot"])
		out.append(t)
	return out
