class_name StarterModels
extends RefCounted
## Authored parts for the pilot, friendly rigs and standalone previews.
## Enemies share many of the same IDs. Keep their lightweight, faction-specific
## procedural variants in crowds. Match IDs, never a shared weapon or leg type.

const SCENES := {
	"light_frame": preload("res://art/robots/starter/light_frame.glb"),
	"scrap_visor": preload("res://art/robots/starter/scrap_visor.glb"),
	"scout_wheels": preload("res://art/robots/starter/scout_wheels.glb"),
	"scrap_rifle": preload("res://art/robots/starter/scrap_rifle.glb"),
	"buzz_saw": preload("res://art/robots/starter/buzz_saw.glb"),
	"battery_core": preload("res://art/robots/starter/battery_core.glb"),
}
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


static func attach(pivot: Node3D, id: String, team: String, anim: RobotAnim = null,
		chassis_size: Vector3 = Vector3(1.2, 1.0, 1.0)) -> Node3D:
	if team != "player" or not SCENES.has(id):
		return null
	var model := (SCENES[id] as PackedScene).instantiate() as Node3D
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
		elif role == "glow" and id == "battery_core" and anim:
			anim.pulses.append(mesh)
		mesh.set_meta("no_auto_surface", true)
		mesh.set_meta("base_color", mat.albedo_color)
		mesh.set_meta("paint_role", role)
		mesh.material_override = mat
	pivot.set_meta("starter_model", id)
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
