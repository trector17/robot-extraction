extends RefCounted
## District map tests (C-HUB2, playtest 12-18): the hub is a bigger
## community hub. Checks that
##   - the venues stand at the ends of their streets, ~2.5-3x the old walk
##     from the Plaza,
##   - every street, venue entrance and pipe stop is reachable on foot
##     (grid flood fill with physics queries the pilot's size),
##   - riding the pipe between any two stops beats running there (the
##     shortest walking route, not the straight line),
##   - the main walkways hold nothing solid, and the Plaza Events board
##     stands against the notice wall, out of every walkway,
##   - each district has a pipe stop, a crowd and its gathering spots
##     (Ring TV, notice wall) work in the world,
##   - the repeated decor is MultiMeshes and the light count stays low.

const CELL := 1.0
## Old (pre C-HUB2) straight-line walks from the Plaza centre to each venue
## centre (Hub.ZONES before the move).
const OLD_WALK := {"arena": 34.0, "casino": 34.0, "vendors": 35.0}


static func run(t: Node, hub: Hub) -> void:
	var dist := hub.module("districts")
	t.check(dist != null, "districts module loaded")
	if dist == null:
		return
	var net := hub.module("pipe_network")
	var plaza_c := Hub.zone_center("plaza")
	for z in OLD_WALK:
		var d := plaza_c.distance_to(Hub.zone_center(z))
		t.check(d >= OLD_WALK[z] * 2.5, "%s stands %.0f m from the Plaza (%.1fx the old walk)" % [z, d, d / OLD_WALK[z]])
	# Venue modules really moved with their zones.
	for m in Hub.MODULE_SHIFT:
		var mod := hub.module(m) as Node3D
		t.check(mod != null and mod.position == Hub.MODULE_SHIFT[m], "%s module is pushed out to its street's end" % m)
	var casino := hub.module("casino") as Node3D
	t.check(hub.zone_at(casino.to_global(Vector3(-30, 0, -12))) == "casino", "the casino's floor is inside its new zone")
	var vend := hub.module("vendors")
	t.check(hub.zone_at(vend.call("use_point", "broker")) == "vendors", "Gearhead's counter is inside Vendor Row's zone")

	# ---- walkable grid
	var grid := _grid(hub)
	var free: PackedByteArray = grid["free"]
	var w: int = grid["w"]
	var h: int = grid["h"]
	var stops: Dictionary = net.get("stops")
	var land := {}
	for id in stops:
		var s: Dictionary = net.call("stop_def", id)
		land[id] = (stops[id]["node"] as Node3D).global_position + (s["face"] as Vector3).normalized() * 1.6
	var from: Vector3 = land["plaza"]
	var cost := _dijkstra(free, w, h, _cell(from))
	var spots := {
		"home pipe capsule apron": Vector3(0, 0, 6.5), "Ring gate": Vector3(0, 0, -82.6), "casino door": Vector3(-72.8, 0, -12),
		"Vendor Row gateway": Vector3(72.6, 0, -18), "arcade door": Vector3(72.6, 0, 2), "Pilot Bay roller door": Vector3(18.6, 0, 19.5),
		"Screen Square": Vector3(0, 0, -53), "night market": Vector3(-40, 0, -12), "tinker yard": Vector3(40, 0, -8),
		"VIP rope": Vector3(-69.5, 0, -0.2), "Ring TV bench": (dist.get("tv_it") as Node3D).global_position,
		"notice wall": (dist.get("notice_it") as Node3D).global_position,
	}
	for id in land:
		spots["%s pipe stop" % id] = land[id]
	for nm in spots:
		# Reachable if the pilot can stand in the spot's cell or one touching it.
		var c := _cell(spots[nm])
		var ok := false
		for dz in range(-1, 2):
			for dx in range(-1, 2):
				var n := c + Vector2i(dx, dz)
				ok = ok or (_ok(n, w, h) and cost[n.y * w + n.x] >= 0)
		t.check(ok, "%s is reachable on foot from the Plaza" % nm)
	# ---- pipe beats running, for every pair of stops
	var trip: float = net.call("trip_seconds")
	var ids: Array = land.keys()
	var slowest := INF
	for i in ids.size():
		var ci := _dijkstra(free, w, h, _cell(land[ids[i]]))
		for j in range(i + 1, ids.size()):
			var cj := _cell(land[ids[j]])
			var walk_m := float(ci[cj.y * w + cj.x]) / 10.0 * CELL
			var run_s := walk_m / HubPilot.RUN_SPEED
			slowest = minf(slowest, run_s - trip)
			t.check(walk_m > 0.0 and run_s > trip, "pipe %s <-> %s beats running: %.0f m walk = %.1f s at a run, ride %.1f s" % [ids[i], ids[j], walk_m, run_s, trip])
	print("    closest pair: running is %.1f s slower than the pipe" % slowest)

	# ---- walkways clear; events board out of the way
	var walkways: Dictionary = dist.get("WALKWAYS")
	var space := hub.get_world_3d().direct_space_state
	for nm in walkways:
		var r: Rect2 = walkways[nm]
		var hits := _solid_in(hub, space, r.grow(-0.05))
		t.check(hits.is_empty(), "%s walkway holds nothing solid %s" % [nm, str(hits)])
	var eb := hub.module("event_board")
	var board := eb.get("board") as Node3D
	var bw := float(eb.get("BOARD_W"))
	var bp := board.global_position
	var foot := Rect2(bp.x - bw / 2 - 0.35, bp.z - 0.5, bw + 0.7, 1.0)
	for nm in walkways:
		t.check(not foot.intersects(walkways[nm]), "Plaza Events board is out of the %s walkway" % nm)
	t.check(Vector2(bp.x, bp.z).distance_to(Vector2(HomePipe.PLAZA_POS.x, HomePipe.PLAZA_POS.z)) > 20.0, "events board is well away from the home pipe capsule (%.0f m)" % Vector2(bp.x, bp.z).distance_to(Vector2(HomePipe.PLAZA_POS.x, HomePipe.PLAZA_POS.z)))
	var e3: Rect2 = dist.call("block_rect", "E3")
	t.check(absf(bp.z - e3.end.y) < 0.8 and bp.x > e3.position.x and bp.x < e3.end.x, "events board stands against the commons notice wall (block E3)")
	t.check(hub.zone_at(bp) == "plaza" and board.global_transform.basis.z.normalized().dot(Vector3(0, 0, 1)) > 0.95, "events board is on the Plaza and faces it")
	var notice := dist.get("notice") as Node3D
	t.check(absf(notice.global_position.x - bp.x) > float(dist.get("NOTICE_W")) / 2 + bw / 2, "notice wall and events board sit side by side")

	# ---- a pipe stop and a crowd in each district
	var zones := {}
	for id in stops:
		zones[hub.zone_at((stops[id]["node"] as Node3D).global_position)] = true
	for z in ["plaza", "ring_road", "neon_strip", "market"]:
		t.check(zones.has(z), "%s has a pipe stop" % z)
	var crowds: Array = dist.get("crowds")
	t.check(crowds.size() >= 4, "every street has its own crowd (%d)" % crowds.size())
	for c in crowds:
		var cr := c as PlazaCrowd
		t.check(cr.npc_count() >= 2, "%s crowd has people (%d)" % [cr.name, cr.npc_count()])
		var outside := 0
		for wk in cr.walkers:
			if hub.zone_at(wk.node.global_position) in ["arena", "casino", "vendors", "arcade", "base", "hangar", "pilot_bay"]:
				outside += 1
		t.check(outside == 0, "%s walkers keep to the streets" % cr.name)
	t.check(int(dist.call("npc_count")) <= 40, "street crowds stay within a figure budget (%d)" % int(dist.call("npc_count")))
	# Performance: repeated decor is MultiMeshes, few real lights.
	var mms := dist.find_children("MM_*", "MultiMeshInstance3D", false, false)
	var inst := 0
	for m in mms:
		inst += (m as MultiMeshInstance3D).multimesh.instance_count
	t.check(mms.size() >= 10 and inst >= 400, "street decor is MultiMeshes (%d meshes, %d instances)" % [mms.size(), inst])
	var lights: Array = dist.get("lights")
	t.check(lights.size() > 6 and lights.size() <= 32, "every street lamp carries a light (kept under a budget of 32; shadowless) (%d)" % lights.size())
	for l in lights:
		if (l as OmniLight3D).shadow_enabled:
			t.check(false, "street light %s casts no shadows" % (l as Node).name)
	# Signs: fitted and single-sided (tests/sign_test.gd checks the blocking).
	var bad := 0
	for l: Label3D in dist.get("signs"):
		var b: Vector2 = l.get_meta("sign_board")
		var sz := SignKit.text_size(l)
		if sz.x > b.x + 0.02 or sz.y > b.y + 0.02:
			bad += 1
			t.check(false, "street sign fits its board: " + l.text)
	t.check(bad == 0 and (dist.get("signs") as Array).size() >= 20, "all %d street signs fit their boards" % (dist.get("signs") as Array).size())

	# ---- gathering spots work in the world
	var tv := dist.get("tv") as Node3D
	var tv_it := dist.get("tv_it") as HubInteractable
	hub.pilot.global_position = tv_it.global_position + Vector3(0, 0.05, 0)
	await t.frames(3)
	var f0 := int(tv.get("frames_drawn"))
	for i in 20:
		await t.get_tree().process_frame
	t.check(bool(tv.call("live")) and int(tv.get("frames_drawn")) > f0, "Ring TV's live feed runs while a pilot is near")
	t.check(hub.pilot.nearest == tv_it, "the front bench offers Sit and watch Ring TV")
	tv_it.trigger()
	await t.frames(2)
	t.check(hub.is_focused() and hub.focus_owner == dist and bool(tv.get("watching")), "watching Ring TV pans the camera onto the screen")
	var ticker := tv.get("ticker") as Label3D
	t.check(ticker != null and ticker.text != "", "Ring TV ticker shows a headline: " + (ticker.text if ticker else ""))
	hub.end_focus(0.0)
	await t.frames(2)
	t.check(not hub.is_focused() and not bool(tv.get("watching")) and hub.pilot.controls_enabled, "Esc gets up from Ring TV")
	hub.pilot.global_position = Vector3(0, 0.1, 9.5) + Vector3(0, 0, -3)
	await t.frames(2)
	for i in 3:
		await t.get_tree().process_frame
	var fn := int(tv.get("frames_drawn"))
	for i in 10:
		await t.get_tree().process_frame
	t.check(not bool(tv.call("live")) and int(tv.get("frames_drawn")) == fn, "Ring TV stops redrawing when nobody is near")
	(dist.get("notice_it") as HubInteractable).trigger()
	await t.frames(2)
	t.check(hub.is_focused() and hub.focus_owner == dist, "the notice wall is read in the world (camera pans onto it)")
	hub.end_focus(0.0)
	await t.frames(2)
	hub.pilot.global_position = Hub.spawn_point()
	await t.frames(2)


# --------------------------------------------------------------- helpers
static func _cell(p: Vector3) -> Vector2i:
	return Vector2i(int(floor((p.x - Hub.BOUNDS.position.x) / CELL)), int(floor((p.z - Hub.BOUNDS.position.y) / CELL)))


static func _ok(c: Vector2i, w: int, h: int) -> bool:
	return c.x >= 0 and c.y >= 0 and c.x < w and c.y < h


## Which 1 m cells the pilot fits in: a capsule the pilot's size, feet
## just off the floor, must touch no solid body.
static func _grid(hub: Hub) -> Dictionary:
	var w := int(Hub.BOUNDS.size.x / CELL)
	var h := int(Hub.BOUNDS.size.y / CELL)
	var free := PackedByteArray()
	free.resize(w * h)
	var space := hub.get_world_3d().direct_space_state
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.5
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = cap
	q.collide_with_areas = false
	q.collide_with_bodies = true
	q.exclude = _movers(hub)
	for z in h:
		for x in w:
			q.transform = Transform3D(Basis(), Vector3(Hub.BOUNDS.position.x + (x + 0.5) * CELL, 0.95, Hub.BOUNDS.position.y + (z + 0.5) * CELL))
			free[z * w + x] = 1 if space.intersect_shape(q, 1).is_empty() else 0
	return {"free": free, "w": w, "h": h}


static func _movers(hub: Hub) -> Array[RID]:
	var out: Array[RID] = []
	for n in hub.find_children("*", "CharacterBody3D", true, false):
		out.append((n as CollisionObject3D).get_rid())
	for n in hub.find_children("*", "RigidBody3D", true, false):
		out.append((n as CollisionObject3D).get_rid())
	return out


## Shortest 8-way walking cost (tenths of a cell) from `start` to every
## cell; -1 = unreachable. Dial's bucket queue (edge costs 10 and 14).
static func _dijkstra(free: PackedByteArray, w: int, h: int, start: Vector2i) -> PackedInt32Array:
	var dist := PackedInt32Array()
	dist.resize(w * h)
	dist.fill(-1)
	if not _ok(start, w, h):
		return dist
	# Start from the nearest free cell (a stop's landing spot can sit on a cell edge).
	if free[start.y * w + start.x] == 0:
		var found := false
		for r in range(1, 3):
			for dz in range(-r, r + 1):
				for dx in range(-r, r + 1):
					var c := start + Vector2i(dx, dz)
					if not found and _ok(c, w, h) and free[c.y * w + c.x] == 1:
						start = c
						found = true
		if not found:
			return dist
	var buckets: Array = []
	for i in 15:
		buckets.append([])
	var best := PackedInt32Array()
	best.resize(w * h)
	best.fill(2147483647)
	best[start.y * w + start.x] = 0
	(buckets[0] as Array).append(start.y * w + start.x)
	var d := 0
	var pending := 1
	var steps := [Vector3i(1, 0, 10), Vector3i(-1, 0, 10), Vector3i(0, 1, 10), Vector3i(0, -1, 10),
		Vector3i(1, 1, 14), Vector3i(1, -1, 14), Vector3i(-1, 1, 14), Vector3i(-1, -1, 14)]
	while pending > 0:
		var bi := d % 15
		var bucket: Array = buckets[bi]
		buckets[bi] = []
		for idx: int in bucket:
			pending -= 1
			if best[idx] != d or dist[idx] >= 0:
				continue
			dist[idx] = d
			var cx := idx % w
			var cz := idx / w
			for s: Vector3i in steps:
				var nx := cx + s.x
				var nz := cz + s.y
				if nx < 0 or nz < 0 or nx >= w or nz >= h:
					continue
				var ni := nz * w + nx
				if free[ni] == 0 or dist[ni] >= 0:
					continue
				# No cutting a corner between two blocked cells.
				if s.z == 14 and (free[cz * w + nx] == 0 or free[nz * w + cx] == 0):
					continue
				var nd := d + s.z
				if nd < best[ni]:
					best[ni] = nd
					(buckets[nd % 15] as Array).append(ni)
					pending += 1
		d += 1
	return dist


## Solid bodies (not the pilot or other movers) inside a floor rect at
## walking height.
static func _solid_in(hub: Hub, space: PhysicsDirectSpaceState3D, r: Rect2) -> Array:
	var box := BoxShape3D.new()
	box.size = Vector3(r.size.x, 1.6, r.size.y)
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = box
	q.transform = Transform3D(Basis(), Vector3(r.get_center().x, 1.05, r.get_center().y))
	q.collide_with_areas = false
	q.exclude = _movers(hub)
	var out: Array = []
	for hit in space.intersect_shape(q, 16):
		out.append(String((hit["collider"] as Node).get_path()).get_file())
	return out
