extends Node
## Small synthetic fixtures only. No deploy scene, world generation or raid.
const ServiceBays := preload("res://scripts/deploy/rustfield_service_bays.gd")
var failures := 0


class Yard:
	extends Node3D
	var map_id := "rustfield"


class Flight:
	extends RefCounted
	var fam := ""
	var mesh := WorldGen._Geo.new()
	var treads := []
	var paint := []

	func geo(_p: Vector3):
		return mesh.use(fam)

	func vbox(frame: Transform3D, size: Vector3, col: Color) -> void:
		if fam == "concrete":
			treads.append([frame, size, col])
		else:
			paint.append([frame, size, col])


func _check(value: bool, description: String) -> void:
	if value:
		print("  PASS ", description)
	else:
		failures += 1
		printerr("  FAIL ", description)


func _gate(x: float, rust: bool) -> void:
	var yard := Yard.new()
	if not rust:
		yard.map_id = "static_docks"
	add_child(yard)
	var gate := RedGate.new()
	gate.setup(x, -180, 12, 1.5, 8)
	yard.add_child(gate)
	if not rust:
		_check(not gate.has_node("GateWorks") and not gate.has_node("Panel/Rollers"), "No retrofit on other maps")
		yard.free()
		return
	var fixed := gate.get_node("GateWorks") as MeshInstance3D
	var moving := gate.get_node("Panel/Rollers") as MeshInstance3D
	var shape := gate._shape.shape as BoxShape3D
	var clear := true
	var waiting_box := false
	var switchgear := false
	for v in fixed.mesh.get_faces():
		if v.z > 15.0 and v.z < 16.0 and absf(v.x) > 4.5 and absf(v.x) < 7.5:
			waiting_box = true
		if v.x > 8.2 and v.y > 1.1 and v.z > 0 and v.z < 0.5:
			switchgear = true
		if absf(v.x) < 6.0 and v.y > 0.112 and v.y < 7.0:
			clear = false
	_check(waiting_box == is_zero_approx(x) and switchgear == (x > 0.0), "Unique waiting box and eastern switchgear stay at their own gates")
	var panel := moving.mesh.get_aabb()
	var solid := gate.is_solid() and gate._body.collision_layer == RedGate.SEAL_LAYER and gate._body.collision_mask == 0
	solid = solid and shape.size.is_equal_approx(Vector3(13.2, 7, 0.6)) and gate.find_children("*", "CollisionShape3D", true, false).size() == 1
	_check(solid and clear, "Gate %d retains the one player-only seal and full 12 m opening" % x)
	gate.set_manifest("IN TRANSIT")
	gate.set_stake("At stake: 620 Cr")
	_check(panel.end.z < 0.45 and panel.position.z > -0.45 and gate._manifest_label.text == "IN TRANSIT"
		and gate._sign_label.text.contains("620 CR") and gate._panel.find_children("*", "Label3D", false, false).size() == 2,
		"Hardware behind both shutter prompts and both live boards still update")
	var start := fixed.global_position
	gate.unseal()
	gate.tick(1.0)
	var raised := not gate.is_solid() and moving.global_position.y > 7.0 and fixed.global_position == start
	gate.seal()
	gate.tick(1.0)
	_check(raised and gate.is_solid() and moving.global_position.y == 0.0 and gate.in_approach(Vector3(x, 0, -172))
		and not gate.in_approach(Vector3(x, 0, -182)), "Trim travels with shutter, fixed tracks stay put, approach remains one-way")
	var count := fixed.mesh.get_faces().size() + moving.mesh.get_faces().size()
	print("Gate ", x, " added vertices ", count)
	_check(count < 8500 and fixed.mesh.get_surface_count() <= 4 and moving.mesh.get_surface_count() == 1,
		"One stationary and one moving batch within gate budget")
	yard.free()


func _bay(vault: bool) -> void:
	var width := 50.0 if vault else 42.0
	var depth := 34.0 if vault else 30.0
	var origin := Transform3D(Basis(Vector3.UP, PI * 0.5 if vault else 0.0), Vector3(103, 0, -71))
	var pillars := []
	var nx := int(width / 11.0)
	var nz := int(depth / 11.0)
	for ix in range(1, nx + 1):
		for iz in range(1, nz + 1):
			var p := Vector2(width * (float(ix) / (nx + 1) - 0.5), depth * (float(iz) / (nz + 1) - 0.5))
			if absf(p.x) >= 6.5 or p.y <= -2.0:
				pillars.append(p)
	var geo := WorldGen._Geo.new()
	ServiceBays.hangar(geo, origin, width, depth, 8, 29, pillars, Vector2(-width * 0.1, -depth * 0.34), vault)
	var mesh := geo.to_mesh(SurfaceMats.world_vc())
	var faces := mesh.get_faces()
	print("Vault" if vault else "Foundry", " added vertices ", faces.size())
	var clear := true
	var bounds := true
	var served := false
	var inv := origin.affine_inverse()
	for point in faces:
		var p: Vector3 = inv * point
		var d := p.z - depth * 0.5
		var surface := -8.0 + 8.0 * maxf(d, 0) / 29.0
		if absf(p.x) < 4.53 and p.z >= -2.0 and p.y > surface + 0.038 and p.y < -2.01:
			clear = false
		if p.y < -8.04 or absf(p.x) > width * 0.5 + 0.4 or p.z < -depth * 0.5 - 0.31 or d > 29.15:
			bounds = false
		if vault and p.x > 7.0 and p.z < -depth * 0.5 + 1.92 and p.y > -5.0:
			served = true
		if not vault and p.x < -width * 0.5 + 1.15 and p.y > -4.0:
			served = true
	_check(clear and bounds and served, "Fittings follow the rotated room and slope and leave the centre lane open")
	_check(faces.size() < 14500 and mesh.get_surface_count() == 1, "Room and entrance share existing batch within budget")


func _stairs() -> void:
	var stock := Flight.new()
	var service := Flight.new()
	for item in [stock, service]:
		LevelFeatures._steps(item, Vector3(0, -8, 0), Vector3(29, 0, 0), 10.0, Color("645b4a"), null,
			Transform3D.IDENTITY, 0.0, item == service)
	_check(stock.treads.size() == 31 and stock.treads == service.treads and stock.paint.size() == 31, "All original treads unchanged")
	var faces := service.mesh.to_mesh(SurfaceMats.world_vc()).get_faces()
	var marked := {}
	for v in faces:
		var step := floori(v.x * 31.0 / 29.0 + 0.0001)
		var top := -8.0 + 8.0 * (step + 0.5) / 31.0
		if absf(v.z) >= 4.89 and absf(v.y - top) < 0.04:
			marked[Vector2i(step, signi(roundi(v.z)))] = true
	_check(marked.size() == 62 and faces.size() < 1500, "Every Vault stair retains visible markings on both sides")


func _run() -> void:
	_gate(0.0, false)
	for x in [-300.0, 0.0, 300.0]:
		_gate(x, true)
	_bay(false)
	_bay(true)
	_stairs()
	print("Rustfield service bays failures ", failures)
	get_tree().quit(1 if failures else 0)


func _ready() -> void:
	_run.call_deferred()
