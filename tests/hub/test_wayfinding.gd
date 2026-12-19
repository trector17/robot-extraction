extends RefCounted
## Wayfinding tests (C23): the Plaza directory board names every venue and
## fits its rows, the floor guide lines start at the Pilot Bay door and end
## at each venue's entrance without crossing, and the hub's own text no
## longer sends a starter (no home base) to a Base they don't have.


static func _seg_cross(a: Vector2, b: Vector2, c: Vector2, d: Vector2) -> bool:
	var o := func(p: Vector2, q: Vector2, r: Vector2) -> float: return (q - p).cross(r - p)
	var d1: float = o.call(c, d, a)
	var d2: float = o.call(c, d, b)
	var d3: float = o.call(a, b, c)
	var d4: float = o.call(a, b, d)
	return d1 * d2 < 0.0 and d3 * d4 < 0.0


static func run(t: Node, hub: Hub) -> void:
	var wf := hub.module("wayfinding")
	t.check(wf != null, "wayfinding module loaded")
	if wf == null:
		return
	var board := wf.get("board") as Node3D
	t.check(board != null and hub.zone_at(board.global_position) != "base", "directory board stands outside the Base (on its east wall, in the lane)")
	var rows: Array = wf.get("rows")
	var text := ""
	for l: Label3D in rows:
		text += l.text + "\n"
		var b: Vector2 = l.get_meta("sign_board")
		var sz := SignKit.text_size(l)
		t.check(sz.x <= b.x + 0.02 and sz.y <= b.y + 0.02, "directory row fits its board: " + l.text)
		t.check(l.global_transform.basis.z.normalized().dot(Vector3(1, 0, 0)) > 0.95, "directory row faces east, down the lane: " + l.text)
	for venue in ["THE RING", "LUCKY BOLT CASINO", "VENDOR ROW", "NEON NOOK ARCADE", "PILOT BAY", "HOME PIPE"]:
		t.check(text.contains(venue), "directory lists %s" % venue)
	# Floor lines: one per venue, from the roller door to the entrance.
	# Entrances at the far ends of the streets (C-HUB2): the casino door, the
	# Ring gate, the Vendor Row gateway and the arcade door.
	var ends := {"casino": Vector2(-72.6, -12), "ring": Vector2(0.6, -82.8), "vendors": Vector2(72.6, -18), "arcade": Vector2(72.8, 2)}
	var routes: Array = wf.get("ROUTES")
	var lines: Dictionary = wf.get("lines")
	for r: Dictionary in routes:
		var id := String(r["id"])
		var pts: Array = r["pts"]
		t.check(lines.has(id) and (lines[id] as Node3D).get_child_count() >= pts.size() - 1, "%s guide line is painted" % id)
		var first: Vector2 = pts[0]
		var last: Vector2 = pts[pts.size() - 1]
		t.check(absf(first.x - 20.0) < 0.3 and first.y > 15.5 and first.y < 25.5, "%s line starts at the Pilot Bay roller door" % id)
		t.check(last.distance_to(ends[id]) < 1.5, "%s line ends at its entrance (%s)" % [id, str(last)])
	var crossings := 0
	for i in routes.size():
		for j in range(i + 1, routes.size()):
			var a: Array = routes[i]["pts"]
			var b: Array = routes[j]["pts"]
			for p in a.size() - 1:
				for q in b.size() - 1:
					if _seg_cross(a[p], a[p + 1], b[q], b[q + 1]):
						crossings += 1
	t.check(crossings == 0, "guide lines never cross (%d crossings)" % crossings)
	# Text by state: starters hear about the Pilot Bay, home owners about their Base.
	var st := HomeBase.state()
	var was := bool(st.get("unlocked", false))
	st["unlocked"] = false
	var tip := String(PlazaDialogue.node("Old Sprocket", "tips")["lines"][0])
	t.check(tip.contains("Pilot Bay") and not tip.contains("Your link rig is in your Base"), "a starter's tip points to the Pilot Bay")
	st["unlocked"] = true
	tip = String(PlazaDialogue.node("Old Sprocket", "tips")["lines"][0])
	t.check(tip.contains("Base"), "a home owner's tip points to their Base")
	st["unlocked"] = was
	for id in PartDB.parts:
		var p: Dictionary = PartDB.get_part(id)
		var desc := String(p.get("desc", ""))
		if desc.begins_with("Relic ") or desc.begins_with("Prototype "):
			t.check(false, "%s description uses an old rarity name: %s" % [id, desc])
