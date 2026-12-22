class_name RobotModels
extends RefCounted
## Authored parts for the pilot, friendly rigs and standalone previews.
## Enemies share many of the same IDs. Keep their lightweight, faction-specific
## procedural variants in crowds. Match IDs, never a shared weapon or leg type.

const STARTER := ["light_frame", "scrap_visor", "scout_wheels", "scrap_rifle", "buzz_saw", "battery_core"]
const CATALOG := "res://art/robots/catalog/%s/%s.glb"
# Load detail maps only when a material needs them. ResourceLoader shares
# each map across the rig, and a Low session never uploads them to the GPU.
const ALLOY := "res://art/robots/starter/alloy.png"
const WEAR := "res://art/robots/starter/enamel_wear.png"
const NORMAL := "res://art/robots/starter/enamel_normal.png"
const METAL_ROUGH := "res://art/robots/starter/enamel_rm.png"
const ROLES := {
	"Primary": "primary", "Secondary": "secondary", "Trim": "trim",
	"Glow": "glow", "Emitter": "glow",
}


static func source_path(id: String) -> String:
	if id in STARTER:
		return "res://art/robots/starter/%s.glb" % id
	var part := PartDB.get_part(id)
	return "" if part.is_empty() else CATALOG % [part.slot, id]


static func has_model(id: String) -> bool:
	var path := source_path(id)
	return not path.is_empty() and ResourceLoader.exists(path, "PackedScene")


static func attach(pivot: Node3D, id: String, team: String, anim: RobotAnim = null,
		chassis_size: Vector3 = Vector3(1.2, 1.0, 1.0)) -> Node3D:
	if team != "player":
		return null
	var path := source_path(id)
	if path.is_empty() or not ResourceLoader.exists(path, "PackedScene"):
		return null
	# Only resident parts hold resources. The catalog is large and many
	# sessions only encounter a handful of its parts.
	var scene := load(path) as PackedScene
	if not scene:
		return null
	var model := scene.instantiate() as Node3D
	model.set_meta("source_scene", scene)
	var slot := String(PartDB.get_part(id).slot)
	# Put the hull's main paint swatch first for paint and inspection tools.
	if model.has_node("Primary"):
		model.move_child(model.get_node("Primary"), 0)
	for part in model.find_children("*", "MeshInstance3D", true, false):
		var mesh := part as MeshInstance3D
		# Mesh data (including linked tyres) is shared. Damage, workshop
		# highlights and emission must stay local to this particular part.
		var source := mesh.mesh.surface_get_material(0) as StandardMaterial3D
		var mat := source.duplicate() as StandardMaterial3D
		var role: String = ROLES.get(source.resource_name, "none")
		if role in ["primary", "secondary", "trim"]:
			mesh.set_meta("enamel", true)
			coat(mat, role)
		elif source.resource_name == "Metal" and PostFX.detail_textures():
			mat.albedo_texture = load(ALLOY)
			mat.roughness_texture = load(METAL_ROUGH)
			mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
			mat.normal_enabled = true
			mat.normal_texture = load(NORMAL)
			mat.normal_scale = 0.36
			mat.roughness = 0.43
		elif source.resource_name == "Rubber" and PostFX.detail_textures():
			mat.normal_enabled = true
			mat.normal_texture = load(NORMAL)
			mat.normal_scale = 0.65
		elif role == "glow" and slot == "core" and anim:
			anim.pulses.append(mesh)
		mesh.set_meta("no_auto_surface", true)
		mesh.set_meta("base_color", mat.albedo_color)
		mesh.set_meta("paint_role", role)
		mesh.material_override = mat
	pivot.set_meta("authored_model", id)
	pivot.add_child(model)
	if anim:
		match id:
			"scout_wheels":
				_fit_wheels(model, chassis_size, anim)
			"battery_core":
				anim.spinners.append({"node": model.get_node("Fan"), "axis": Vector3.BACK, "speed": 5.0})
			"buzz_saw":
				anim.spinners.append({"node": model.get_node("Blade"), "axis": Vector3.RIGHT, "speed": 4.0, "slot": String(pivot.name)})
			"scrap_rifle":
				var bolt := model.get_node("Bolt") as Node3D
				anim.bolts[String(pivot.name)] = {"node": bolt, "rest": bolt.position.z}
			_:
				_bind_joints(model, slot, String(pivot.name), anim, chassis_size, id)
	return model


## Paint keeps the baked contact shadows and surface relief. Pattern finishes
## supply their own colour texture and use the paint shop's material values.
static func coat(mat: StandardMaterial3D, factory_role: String = "") -> void:
	mat.vertex_color_use_as_albedo = true
	if not PostFX.detail_textures():
		return
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	if mat.albedo_texture == null:
		mat.albedo_texture = load(WEAR)
	mat.normal_enabled = true
	mat.normal_texture = load(NORMAL)
	mat.normal_scale = 0.7
	mat.roughness_texture = load(METAL_ROUGH)
	mat.roughness_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_GREEN
	if factory_role != "":
		mat.roughness = minf(mat.roughness * 1.2, 1.0)
		if factory_role != "trim":
			mat.metallic = 1.0
			mat.metallic_texture = mat.roughness_texture
			mat.metallic_texture_channel = BaseMaterial3D.TEXTURE_CHANNEL_BLUE


static func _fit_wheels(model: Node3D, size: Vector3, anim: RobotAnim) -> void:
	# Stretch only the crossmembers. Keep the four tyres perfectly round and
	# move the fenders and shocks with each axle when swapping chassis.
	var deck := model.get_node("Subframe") as Node3D
	deck.scale = Vector3((size.x - 0.16) / 1.04, 1.0, size.z)
	for suffix in ["FR", "FL", "RR", "RL"]:
		var axle := model.get_node("Axle" + suffix) as Node3D
		var side := signf(axle.position.x)
		axle.position.x += side * (size.x - 1.2) * 0.5
		axle.position.z *= size.z
		anim.wheels.append({
			"node": axle.get_node("Wheel" + suffix), "radius": 0.3, "side": side,
			"axle": axle, "rest": axle.basis, "steer": 0.0,
		})


## All the art carries local anchors in metres. Scale the crossmember and
## spread the legs to fit the actual chassis, with round tyres and pistons.
static func _bind_joints(model: Node3D, slot: String, arm: String, anim: RobotAnim,
		size: Vector3, id: String) -> void:
	for child in model.get_children():
		var part := child as Node3D
		if not part or part is MeshInstance3D:
			continue
		var key := String(part.name)
		if slot == "legs":
			_bind_running_gear(part, key, size, anim)
		if key.begins_with("Rotor") or key.begins_with("Drive"):
			var axis := {"X": Vector3.RIGHT, "Y": Vector3.BACK, "Z": Vector3.UP}
			var drive := key.begins_with("Drive")
			var record := {"node": part, "axis": axis[key.substr(5, 1)], "speed": 1.4 if drive else 4.2}
			# Gatling outlets rotate with a barrel. Keep the direction and
			# rate used by combat so the muzzle agrees at every angle.
			if key == "DriveYBarrels":
				record.axis = Vector3.FORWARD
				record.speed = 6.0 if id == "rivet_storm" else 2.5
			elif drive and slot == "weapon":
				record.slot = arm
				if key.ends_with("Reverse"):
					record.axis = -record.axis
			anim.spinners.append(record)
		elif slot == "weapon":
			if key in ["Slide", "Punch"]:
				anim.bolts[arm] = {"node": part, "rest": part.position.z,
					"stroke": -0.119 if key == "Punch" else 0.097}
			elif key.begins_with("Chain"):
				anim.chains.append({"slot": arm, "belt": RobotAnim.Track.new(part), "boost": 0.0})
			elif key.begins_with("Jaw"):
				anim.jaws.append({"slot": arm, "node": part, "rest": part.basis, "bend": 0.0})


static func _bind_running_gear(part: Node3D, key: String, size: Vector3, anim: RobotAnim) -> void:
	if key == "Crossmember":
		part.scale = Vector3(size.x / 1.2, 1.0, size.z)
	elif key.begins_with("Hip"):
		var code := key.right(1)
		part.position.x *= size.x / 1.2
		var knee := part.get_node("Knee" + code) as Node3D
		anim.hips.append({"kind": "biped", "phase": 0.0 if code == "L" else PI,
			"hip": part, "knee": knee, "foot": knee.get_node("Foot" + code)})
	elif key.begins_with("Claw") or key.begins_with("Paw"):
		part.position.x *= size.x / 1.2
		part.position.z *= size.z
		var claw := key.begins_with("Claw")
		var i := int(key.right(1))
		var phase := (float(i) * 1.35 if claw else float(i) * PI) + (PI if part.position.x < 0 else 0.0)
		anim.hips.append({"kind": "spider" if claw else "quad", "phase": phase,
			"hip": part, "foot": part.find_child("Pad*", true, false)})
	elif key.begins_with("Axle"):
		var wheel := part.find_child("Tyre*", true, false) as Node3D
		var side := signf(part.position.x)
		part.position.x += side * (size.x - 1.2) * 0.5
		part.position.z *= size.z
		anim.wheels.append({"node": wheel, "radius": _radius(wheel), "side": side if side != 0 else 1.0,
			"axle": part, "rest": part.basis, "steer": 0.0})
	elif key.begins_with("Bogie"):
		part.position.x += signf(part.position.x) * (size.x - 1.2) * 0.5
		for wheel in part.find_children("Roll*", "Node3D", true, false):
			anim.wheels.append({"node": wheel, "radius": _radius(wheel), "track_x": part.position.x})
		anim.tracks.append(RobotAnim.Track.new(part))
	elif key == "Float":
		anim.bobbers.append(part)
	elif key.begins_with("Jet"):
		for nozzle in part.get_children():
			if nozzle is MeshInstance3D:
				anim.flames.append(nozzle)


## Radius in millimetres is encoded before the location suffix.
static func _radius(wheel: Node3D) -> float:
	return float(String(wheel.name).substr(4, 3)) / 1000.0
