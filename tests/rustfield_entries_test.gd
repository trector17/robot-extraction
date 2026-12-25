extends Node
## Checks the Pike Street lanes and the local faces used by Rustfield towers.
const Entry := preload("res://scripts/deploy/rustfield_entries.gd")
const Work := preload("res://scripts/deploy/rustfield_workshops.gd")
const Rooms := preload("res://scripts/deploy/rustfield_tower_rooms.gd")
var failures := 0


func _check(ok: bool, label: String) -> void:
	if ok:
		print("  PASS ", label)
	else:
		failures += 1
		printerr("  FAIL ", label)


func _clear(g, openings: Array[AABB]) -> bool:
	var m: ArrayMesh = g.to_mesh(SurfaceMats.world_vc())
	if m == null:
		return false
	var v := m.get_faces()
	for i in range(0, v.size(), 3):
		var bounds := AABB(v[i], Vector3.ZERO).expand(v[i + 1]).expand(v[i + 2])
		for gap in openings:
			if bounds.intersects(gap):
				return false
	return true


func _doors() -> void:
	for title in ["CANTEEN", "HAB BLOCK 7", "UNION HALL", "RIVET TOWER", "ANVIL COURT"]:
		var clear := true
		for width in [28.0, 30.0, 32.0]:
			for depth in [20.0, 22.0]:
				var g := WorldGen._Geo.new()
				var door := Transform3D(Basis.IDENTITY, Vector3(width * 0.22, 0, depth * 0.5 + 0.2))
				Entry.facade(g, door, title, width)
				clear = clear and _clear(g, [
					AABB(door.origin + Vector3(-2.3, 0.093, 0), Vector3(4.6, 4.7, 4.0)),
					AABB(door.origin + Vector3(-width * 0.47 - 1.5, 1.6, 0), Vector3(3, 2.8, 1.2))])
		_check(clear, title + " keeps the entry and window open at all six tower sizes")
	var g := WorldGen._Geo.new()
	var door := Transform3D(Basis.IDENTITY, Vector3(6.16, 0, 10.2))
	# An existing shutter can use the only strip wide enough for a
	# kitchen hood on a narrow workshop. The exhaust still needs a wall.
	var snug := WorldGen._Geo.new()
	snug.use("steel").box(door.translated_local(Vector3(-7.15, 2.4, 0.274)), Vector3(6.74, 3.08, 0.39), Color.GRAY)
	Entry.facade(snug, door, "CANTEEN", 28.0)
	var added: PackedVector3Array = snug.use("paint").v
	var contained := not added.is_empty()
	for p in added:
		var x: float = p.x - door.origin.x
		contained = contained and x > 3.15 and x < 7.23
	_check(contained, "A compact exhaust fits between the canopy and drain when a shutter blocks the hood")
	var slots := [-5.0, 5.0]
	for x in slots:
		g.use("steel").box(door.translated_local(Vector3(x, 2, 0.22)), Vector3(2, 1.2, 0.47), Color.GRAY)
		var slot := Entry._slot(g, door, 28.0, 2.0, slots)
		if x < 0:
			_check(slot == door.translated_local(Vector3.RIGHT * 5.0), "The cabinet moves to the free jamb")
		else:
			_check(slot == Transform3D.IDENTITY, "Two occupied jambs omit the cabinet")


func _walls() -> void:
	var clear := true
	var styles := {}
	for i in 12:
		var g := WorldGen._Geo.new()
		Work.wall(g, Transform3D.IDENTITY, 14, 5.4, [[2.0, 2.0, 1.6, 4.0]],
			[[7.3, 10.7], [11.3, 13.2]], [], "house", "left", "Pike Street", i, Color.GRAY)
		clear = clear and _clear(g, [
			AABB(Vector3(8, 1.6, 0), Vector3(2, 2.4, 1.2)),
			AABB(Vector3(11.3, 0.0, 0), Vector3(1.9, 5.4, 1.2))])
		styles[g.use("steel").v.size()] = true
	_check(clear and styles.size() >= 3, "The three water service panels leave windows and equipment clear")


func _bench() -> void:
	var clear := true
	for width in [28.0, 30.0, 32.0]:
		for depth in [20.0, 22.0]:
			var g := WorldGen._Geo.new()
			var west := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(-width * 0.5 + 0.2, 0, -depth * 0.2))
			Rooms._vise_floor(g, west.translated_local(Vector3.LEFT * 4.905))
			var bounds := g.to_mesh(SurfaceMats.world_vc()).get_aabb()
			clear = clear and bounds.end.y < 0.021 and bounds.position.y > 0.0
			clear = clear and bounds.position.z >= -depth * 0.5 + LevelFeatures.STRIP + LevelFeatures.WALL_T
			clear = clear and bounds.end.z < depth * 0.5 - LevelFeatures.WALL_T
			clear = clear and bounds.position.x > -width * 0.5 and bounds.end.x < width * 0.5
	_check(clear, "Anvil floor wear stays on the slab below the grate and clear of the ramp well")


func _lights() -> void:
	var previous := PostFX.quality()
	var geometry := {}
	for quality in ["medium", "low"]:
		PostFX.set_quality(quality, false)
		var ok := true
		var counts := {"RIVET TOWER": 1, "HAB BLOCK 7": 1, "WARDEN HOUSE": 2, "ANVIL COURT": 1}
		for title in counts:
			var room := Node3D.new()
			var g := WorldGen._Geo.new()
			Rooms.build(g, room, title, 32, 22, int(title == "ANVIL COURT"), 0.4, true)
			var lights := room.find_children("*", "Light3D", false, false)
			ok = ok and lights.size() == (0 if quality == "low" else counts[title])
			for light in lights:
				ok = ok and not light.shadow_enabled and light.distance_fade_enabled
			var faces := g.to_mesh(SurfaceMats.world_vc()).get_faces()
			if quality == "medium":
				geometry[title] = faces
			else:
				ok = ok and geometry[title] == faces
			room.free()
		_check(ok, quality + " respects the local light budget and keeps the same room fixtures")
	PostFX.set_quality(previous, false)


func _lanes() -> void:
	var clear := true
	for heading in [0.0, PI * 0.5]:
		var g := WorldGen._Geo.new().use("asphalt")
		var road := Transform3D(Basis(Vector3.UP, heading), Vector3(125, 0.057, -60))
		WorldGen.Streets._pike_wear(g, road, 149.0, 4.0)
		var inverse := road.affine_inverse()
		clear = clear and not g.v.is_empty() and g.v.size() <= 2000
		for p in g.v:
			var q := inverse * p
			clear = clear and absf(q.z) < 3.56 and is_zero_approx(q.y) and q.x > -0.001 and q.x < 149.001
		for i in range(0, g.v.size(), 3):
			var n := (g.v[i + 2] - g.v[i]).cross(g.v[i + 1] - g.v[i])
			clear = clear and n.y > 0
	_check(clear, "Dust lies flat below road paint in both directions and stops before the white lines")


func _ready() -> void:
	_doors()
	_walls()
	_bench()
	_lanes()
	_lights()
	print("Rustfield entry failures ", failures)
	get_tree().quit(int(failures > 0))
