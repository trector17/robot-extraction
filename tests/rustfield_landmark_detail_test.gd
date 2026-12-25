extends Node
## The apron and Titan art should only emit surface geometry. Exercise the
## same pieces used by the generator, including an empty (inactive) pad.
const Aprons := preload("res://scripts/deploy/rustfield_extraction_aprons.gd")
const Wreck := preload("res://scripts/deploy/rustfield_salvage.gd")
const River := preload("res://scripts/deploy/rustfield_channel.gd")

const Roadside := preload("res://scripts/deploy/rustfield_roadside.gd")
const Lights := preload("res://scripts/deploy/rustfield_service_lights.gd")
const Districts := preload("res://scripts/deploy/rustfield_districts.gd")
const Rooms := preload("res://scripts/deploy/rustfield_tower_rooms.gd")
const Cameras := preload("res://tests/visual/rustfield_environment_shots.gd")

var bad := 0
var checks := 0


func _check(ok: bool, title: String) -> void:
	checks += 1
	if not ok:
		bad += 1
		printerr("FAIL ", title)
	else:
		print("PASS ", title)


func _mesh(geo: WorldGen._Geo) -> ArrayMesh:
	var mat := StandardMaterial3D.new()
	return geo.to_mesh(mat)


func _exit_works() -> void:
	var p := Vector3(4.0, 0.0, -9.0)
	var road := {"from": p, "to": p + Vector3.RIGHT * 12.0}
	var reverse := {"from": road.to, "to": p}
	_check(Aprons.approach(p, [road]) == Vector3.RIGHT and Aprons.approach(p, [reverse]) == Vector3.RIGHT,
		"Both road directions point service marks up the route")
	var pads := MapDB.extracts("rustfield")
	var deck_tris := 0
	var unique := {}
	for cfg in pads:
		var g := WorldGen._Geo.new()
		Aprons.pad(g, Transform3D.IDENTITY, cfg.id, MapDB.extract_radius())
		var mesh := _mesh(g)
		var box := mesh.get_aabb()
		var v: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		deck_tris += v.size() / 3
		unique[hash(v)] = true
		_check(box.end.y < 0.10 and box.end.y >= 0.086 and box.position.y < 0.0
				and box.size.x > MapDB.extract_radius() * 2 and box.size.z < 18.0,
				"%s stays below the disc and out of its visual signals" % cfg.name)
	_check(pads.size() == 10 and unique.size() >= 8, "Ten known exits have distinct service layouts")
	_check(deck_tris < 9200, "All exit aprons total %d triangles" % deck_tris)


func _wreck() -> void:
	var g := WorldGen._Geo.new()
	var xf := Transform3D(Basis(Vector3.UP, 0.93), Vector3(12, 0, -3))
	var t := TerrainFeatures.TITAN_S
	for b in TerrainFeatures.TITAN_BLOCKS:
		var local := Transform3D(Basis(Vector3.RIGHT, b[3]), b[0] * t)
		Wreck.casing(g, xf * local, b[1] * t, b[2] == "rust")
	for link in TerrainFeatures.TITAN_LIMBS:
		var a: Vector3 = xf * (link[0] * t)
		var b: Vector3 = xf * (link[1] * t)
		var d := b - a
		var mid := Transform3D(Basis(Vector3.UP, atan2(-d.z, d.x)), (a + b) / 2.0)
		Wreck.limb(g, mid, a, d.length(), link[2] * t, link[3] == "rust")
	for hand in TerrainFeatures.TITAN_HANDS:
		Wreck.hand(g, xf * Transform3D(Basis(Vector3.UP, 0.3), hand * t), Vector3(3.2, 1.8, 3.4) * t)
	for foot in TerrainFeatures.TITAN_FEET:
		Wreck.foot(g, xf.translated_local(foot * t), Vector3(1.8, 5.2, 4.2) * t)
	var m := _mesh(g)
	var box := m.get_aabb()
	_check(box.is_finite() and box.position.y > -1 and box.end.y < 10, "Titan details fit the original vertical envelope")
	var vertices: PackedVector3Array = m.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	_check(vertices.size() > 1000 and vertices.size() <= 42000, "Complete wreck adds %d triangles" % (vertices.size() / 3))


func _channel() -> void:
	var g := WorldGen._Geo.new()
	var bend := [Vector3(-8, 0, 0), Vector3.ZERO, Vector3(8, 0, 1.8)]
	for i in 2:
		River.reach(g, bend, i, 18, Color("354641"))
	var good := g.v.size() == 72 and g.n.size() == g.v.size() and g.c.size() == g.v.size()
	var sealed := true
	if good:
		for j in range(0, 36, 6):
			sealed = sealed and g.v[j+1] == g.v[36+j] and g.v[j+2] == g.v[36+j+5]
		for i in range(0, 72, 3):
			var a := g.v[i]
			var b := g.v[i+1]
			var c := g.v[i+2]
			good = good and is_equal_approx(a.y, 0.06) and (b-a).cross(c-a).y < -0.001
	_check(good and sealed, "River bends meet without gaps, flipped faces or overlapping slabs")
	_check(River.material(false) is StandardMaterial3D, "Low uses the unanimated opaque channel")
	_check(River.material(true) is ShaderMaterial, "Medium uses a single shared normal map for the water")


func _wheel_marks() -> void:
	var p := Vector3(51, 0, 139)
	var mouth := p + Vector3.FORWARD * 6
	for direction in [Vector3.LEFT, Vector3.RIGHT, Vector3(0.42, 0, -0.92).normalized()]:
		var road := {"from": mouth + direction * 17, "to": mouth, "width": 10.0}
		var side := {"from": mouth, "to": mouth - direction * 7, "width": 7.0}
		var stripes := WorldGen._Geo.new()
		Roadside.rollout(stripes, p, [side, road])
		var safe := stripes.v.size() == 144
		for i in range(0, stripes.v.size(), 3):
			var a := stripes.v[i]
			var b := stripes.v[i + 1]
			var c := stripes.v[i + 2]
			var d := (a - mouth).dot(direction)
			safe = safe and d > -0.001 and d < 13 and (c-a).cross(b-a).y > 0.01
			safe = safe and absf((a - mouth).cross(direction).y) < 2.3 and a.y < 0.08
		_check(safe, "Launch tracks sit on the widest generated road and face up on " + str(direction))
	var line := WorldGen._Geo.new()
	Roadside.water_tower(line, Vector3.ZERO, "Redline Row")
	var points := _mesh(line).get_faces()
	var clear := true
	var marks := 0
	for pt in points:
		if pt.z < -3.9:
			marks += 1
			clear = clear and pt.y <= 0.1
	_check(clear and marks > 100, "Redline inspection cover and worn stripes stay flush along the approach")
	for tilt in [0.0, PI * 0.5]:
		var tire := WorldGen._Geo.new()
		var t := Transform3D(Basis.from_euler(Vector3(tilt, 0.84, 0)), Vector3(3, 0.17, 1))
		Roadside.loose_tire(tire, t)
		var intact := tire.v.size() == (144 if tilt == 0.0 else 192)
		for i in range(0, tire.v.size(), 3):
			var center := (tire.v[i] + tire.v[i+1] + tire.v[i+2]) / 3.0
			var radial := (center - t.origin).slide(t.basis.y)
			intact = intact and radial.length() > 0.23 and radial.length() < 0.51
			if radial.length() > 0.43:
				intact = intact and radial.dot(tire.n[i]) > 0.4
		_check(intact, "Hollow tire keeps the original size with an outward tread at tilt " + str(tilt))


func _roadside() -> void:
	var landing := WorldGen._Geo.new()
	Roadside.launch(landing, Vector3.ZERO)
	var pad := _mesh(landing)
	var b := pad.get_aabb()
	_check(b.end.y <= 0.10 and b.end.x < 6.0 and b.position.x > -6.0 and b.end.z < 7.0,
			"Landing tracks stay below the existing hardware and clear of the outside beacons")
	var v := pad.get_faces()
	var whole := not v.is_empty() and v.size() <= 6000
	for i in range(0, v.size(), 3):
		whole = whole and (v[i+1] - v[i]).cross(v[i+2] - v[i]).length_squared() > 0.000000001
	_check(whole, "The launch pad has %d complete triangles" % (v.size() / 3))
	var frame := WorldGen._Geo.new()
	Roadside.water_tower(frame, Vector3.ZERO, "Pike Street")
	var tower := _mesh(frame)
	var safe := true
	for p in tower.get_faces():
		# The only raised details belong to a column or its service line.
		var edge := maxf(absf(absf(p.x) - 3), absf(absf(p.z) - 3))
		if p.y > 0.10 and (edge > 0.57 or p.y > 15.1):
			if safe:
				print("Tower clearance ", p, " ", edge)
			safe = false
	_check(safe and tower.get_aabb().end.y >= 14.9, "Tower work stays on the four legs and leaves the ladder lane open")
	var crane := WorldGen._Geo.new()
	var hook := Vector3(8, 0, 6)
	Roadside.crane(crane, Vector3.ZERO, hook, 7.0, 1)
	var mesh := _mesh(crane)
	var clear := true
	for p in mesh.get_faces():
		if p.y < 6.29 and (absf(p.x) > 2.13 or absf(p.z) > 2.13 or p.y > 2.04):
			clear = false
	_check(clear and mesh.get_aabb().end.y > 8.5, "Crane fittings stay on the base or above traffic at minimum cable height")
	var trim := Roadside.wreck_trim()
	var profile := trim.get_aabb()
	_check(trim.get_surface_count() == 1 and trim.surface_get_array_len(0) < 2800
			and profile.position.x > -2.33 and profile.end.y < 1.93 and profile.size.z < 2.18,
			"Pressed arches and bumper trim use one small mesh inside the wreck silhouette")


func _loading_lamps(kit: Node3D, sites: Dictionary) -> void:
	var lit := PostFX.detail_textures()
	for id in ["old_foundry", "container_port"]:
		var frame: Transform3D = sites[id].frame
		var lens: Vector3 = Lights.LOADING_LAMPS[id]
		var fixture := AABB(lens - Vector3(0.18, lens.y, 0.18), Vector3(0.36, lens.y + 0.11, 0.36))
		var n := 0
		for pool in kit.find_children("*", "OmniLight3D", false, false):
			var local: Vector3 = frame.affine_inverse() * pool.position
			if local.distance_to(lens) < 0.3:
				n += 1
				_check(pool.light_specular <= 0.03 and pool.omni_range > local.distance_to(Vector3(1, 0, 6)),
						id + " matte wash reaches the service approach")
		_check(n == int(lit), id + " one light on the raised post, none at low detail")
		var plots := [Districts.Sites.PORT] if id == "container_port" else [Districts.Sites.HALL, Districts.Sites.BAY]
		for plot: Rect2 in plots:
			var footprint := Rect2(fixture.position.x, fixture.position.z, fixture.size.x, fixture.size.z)
			_check(plot.encloses(footprint), id + " lamp base stays behind the travel lane")
			var layout := Districts.placements(id, plot)
			var clear := true
			for model in layout:
				for pose: Transform3D in layout[model]:
					var local: AABB = pose.affine_inverse() * fixture
					for b in Districts.Colliders.table().get(model, []):
						var box := AABB(Vector3(b[0], b[1], b[2]), Vector3(b[3], b[4], b[5]))
						if local.intersects(box.grow(0.05)):
							clear = false
			_check(clear, id + " lamp clears equipment by five centimetres, including the rotated container")


func _lights() -> void:
	var sky := Weather.new()
	var world := Node3D.new()
	var aprons := Node3D.new()
	world.add_child(aprons)
	world.set_meta("lamp_positions", PackedVector3Array([Vector3(10, 0, 0), Vector3(1, 0, 7), Vector3(60, 0, 12)]))
	var kit := Lights.new()
	var sites := {"rust_town": {"frame": Transform3D.IDENTITY}, "pike_street": {"frame": Transform3D(Basis(), Vector3(12, 0, 0))}}
	# Angled loading bays share a layout but face different directions.
	sites["old_foundry"] = {"frame": Transform3D(Basis(Vector3.UP, 1.38), Vector3(-92, 0, -4))}
	sites["container_port"] = {"frame": Transform3D(Basis(Vector3.UP, -2.7), Vector3(33, 0, -83))}
	sites["vault_works"] = {"frame": Transform3D(Basis(Vector3.UP, -0.74), Vector3(131, 0, -16))}
	sites["crusher_heap"] = {"frame": Transform3D(Basis(Vector3.UP, 2.54), Vector3(-97, 0, 59))}
	sites["scrap_hills"] = {"frame": Transform3D(Basis(Vector3.UP, -1.65), Vector3(40, 0, 121))}
	sky.hour = 15.25
	kit.install(aprons, sites, sky)
	_loading_lamps(kit, sites)
	var count := kit.fixtures.size()
	_check(count == (16 if PostFX.detail_textures() else 0) and kit.strengths.size() == count,
			"No duplicate lamp at a shared post and no light on the distant mast or on Low")
	var landmarks := {
		"old_foundry": Vector3(2.19, 1.04, 0.64), "container_port": Vector3(2.19, 1.04, 0.64),
		"scrap_hills": Vector3(2.32, 0.72, 0.93), "crusher_heap": Vector3(-1.42, 0.39, 0.97),
		"vault_works": Vector3(1.31, 1.84, 0.78),
	}
	for id in landmarks:
		var item := kit.get_node(NodePath(id)) as MeshInstance3D
		var beams := item.find_children("*", "SpotLight3D", true, false)
		var aimed := beams.is_empty() and not PostFX.detail_textures()
		if beams.size() == 1:
			var lamp := beams[0] as SpotLight3D
			var pose := item.transform * lamp.transform
			var target: Vector3 = sites[id].frame * landmarks[id]
			aimed = -pose.basis.z.dot(pose.origin.direction_to(target)) > 0.99
			aimed = aimed and pose.origin.distance_to(target) < lamp.spot_range and lamp.light_specular <= 0.04
		_check(aimed, "Cross-light reaches the work surface without adding lights on Low: " + id)
	var setup := true
	for light in kit.fixtures:
		setup = setup and not light.visible and not light.shadow_enabled and is_zero_approx(light.light_energy)
		setup = setup and light.distance_fade_enabled and light.distance_fade_begin + light.distance_fade_length <= 38.0
	_check(setup and is_zero_approx(kit.glass.emission_energy_multiplier), "Daylight, distance fade and shadow budget")
	sky.hour = 19.0
	kit._process(0.26)
	var evening := kit.glass.emission_energy_multiplier
	var on := true
	for light in kit.fixtures:
		on = on and light.visible and light.light_energy > 0 and light.light_energy < 3.0
	_check(on and evening > 0.0, "Evening lighting follows local time with modest energy")
	sky.hour = 22.0
	kit._update_lamps()
	_check(kit.glass.emission_energy_multiplier >= evening and kit.glass.emission_energy_multiplier <= 0.89,
			"Glass remains dim even at night")
	sky.hour = 14.5
	kit._on_weather_changed("clear", "", "")
	_check(is_zero_approx(kit.last) and aprons.find_children("*", "CollisionObject3D", true, false).is_empty(),
			"Returning to daylight turns off the fixtures and no collision bodies were added")
	world.free()
	sky.free()


func _rooms() -> void:
	for title in ["HAB BLOCK 7", "WARDEN HOUSE", "ANVIL COURT", "COIL WORKS"]:
		var parent := Node3D.new()
		var geo := WorldGen._Geo.new()
		var upper: bool = title == "ANVIL COURT"
		Rooms.build(geo, parent, title, 28.0, 20.0, int(upper), 0.4, true)
		var m := _mesh(geo)
		var v := m.get_faces()
		var free := v.size() < 10500 and v.size() > 1000
		for p in v:
			if upper and p.y > 1.49:
				if free:
					print("Room clearance ", title, " ", p)
				free = false
			if p.y < 0.093:
				continue
			if p.x > -13.13 and p.x < 12.92 and p.z > -9.5 and p.z < 9.56:
				if free:
					print("Room clearance ", title, " ", p)
				free = false
			if not upper and p.z > 9.8 and absf(p.x - 6.16) < 2.21 and p.y < 4.76:
				if free:
					print("Room clearance ", title, " ", p)
				free = false
		_check(free and parent.find_children("*", "CollisionObject3D", true, false).is_empty(),
			"%s keeps door, center, ramp and firing lanes clear (%d triangles)" % [title, v.size() / 3])
		parent.free()


func _cameras() -> void:
	var records: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(Cameras.RECORDS))
	var cameras := true
	var players := 0
	for id in records:
		var r: Array = records[id]
		cameras = cameras and r.size() == 6 and int(r[0]) in [20417, 4242] and r[3] >= 45 and r[3] <= 90
		var look := Vector3(r[2][0], r[2][1], r[2][2])
		cameras = cameras and absf(look.length() - 1.0) < 0.001
		if id.ends_with("-hud") or id == "gulchpilot":
			players += 1
	_check(records.size() == 177 and cameras and players == 9, "All 177 recorded Rustfield poses include nine player views")
	var group := Node3D.new()
	var other := Node3D.new()
	var solid := StaticBody3D.new()
	solid.name = "Colliders"
	group.add_child(solid)
	_check(Cameras._site_hit(group, solid) and not Cameras._site_hit(other, solid), "Only the intended site's collider can meet the camera ray")
	solid.name = "Wall"
	_check(not Cameras._site_hit(group, solid), "A wall is still an obstruction")
	group.free()
	other.free()


func _ready() -> void:
	_wheel_marks()
	_roadside()
	_lights()
	_rooms()
	_cameras()
	_exit_works()
	_wreck()
	_channel()
	print("== %d checks, %d failed ==" % [checks, bad])
	get_tree().quit(1 if bad else 0)
