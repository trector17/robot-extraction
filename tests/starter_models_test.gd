extends Node
## Check the imported rig through the same builder, paint shop and signal
## path used in a real deployment. The preview must never equip test parts.
const PREVIEW := preload("res://scenes/starter_playtest.tscn")
const BayView := preload("res://scripts/garage/bay_view.gd")
const PilotCamera := preload("res://scripts/input/pilot_camera.gd")
var checks := 0
var failed := 0


func check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failed += 1
	print("  PASS  " if ok else "  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var loadout := PartDB.starter_loadout.duplicate()
	var rig := Node3D.new()
	add_child(rig)
	var build := RobotBuilder.build(rig, loadout, "player")
	var enemy := Node3D.new()
	add_child(enemy)
	var reference := RobotBuilder.build(enemy, loadout, "enemy")
	check(build.slots.size() == 6 and build.body_size == reference.body_size, "six physical slots, stock body collision")
	for slot in build.slots:
		var id: String = loadout[slot]
		var part: Dictionary = build.slots[slot]
		var pivot: Node3D = part.pivot
		var old: Dictionary = reference.slots[slot]
		check(pivot.get_meta("starter_model", "") == id and not old.pivot.has_meta("starter_model"),
			"%s uses the authored model on the player and the crowd variant on enemies" % id)
		check(part.pos == old.pos and part.shape.get_debug_mesh().get_aabb().is_equal_approx(old.shape.get_debug_mesh().get_aabb()),
			"%s keeps its hitbox" % slot)
		var preview := RobotBuilder.build_part_preview(rig, id)
		var meshes := preview.find_children("*", "MeshInstance3D", true, false)
		check(not meshes.is_empty() and meshes.all(func(mi: MeshInstance3D) -> bool:
			return mi.mesh is ArrayMesh and mi.mesh.get_surface_count() == 1 and mi.has_meta("base_color") and mi.has_meta("paint_role")),
			"%s preview uses imported, individually paintable surfaces" % id)
		preview.free()
	check(rig.has_node("chassis/head") and rig.has_node("head_part"), "stock neck joint and fitted visor")
	for arm in ["weapon_l", "weapon_r"]:
		check(build.muzzles[arm].global_position.is_equal_approx(reference.muzzles[arm].global_position), arm + " keeps its firing point")
	var anim := rig.get_node("Anim") as RobotAnim
	var coat := (rig.find_child("Primary", true, false) as MeshInstance3D).material_override as StandardMaterial3D
	if PostFX.detail_textures():
		check(coat.albedo_texture != null and coat.normal_texture != null and coat.roughness_texture != null
			and coat.roughness_texture == coat.metallic_texture, "factory panels share a packed roughness and metal map")
	else:
		check(not ResourceLoader.has_cached(StarterModels.WEAR) and not ResourceLoader.has_cached(StarterModels.NORMAL)
			and not ResourceLoader.has_cached(StarterModels.METAL_ROUGH) and not ResourceLoader.has_cached(StarterModels.ALLOY),
			"Low skips loading all four detail maps")
	check(anim.wheels.size() == 4, "four rolling assemblies")
	anim._process(0.05)
	rig.position.z -= 0.3
	anim._process(0.05)
	var aligned := true
	for w in anim.wheels:
		aligned = aligned and w.node.global_basis.y.z < 0 and is_equal_approx(w.node.global_position.y, 0.301)
	check(aligned, "both sides roll in the direction of travel at ground height")
	rig.position += Vector3(0.23, 0, -0.27)
	anim._process(0.08)
	check(anim.wheels.all(func(w: Dictionary) -> bool: return w.steer < 0), "all four knuckles steer into a strafe")
	anim._turn = 2.0
	rig.position.z -= 0.32
	anim._process(0.12)
	check(anim.wheels[0].steer > 0 and anim.wheels[2].steer < 0, "front and rear knuckles countersteer through a turn")
	anim._turn = 0.0
	anim._process(0.2)
	check(anim.wheels.all(func(w: Dictionary) -> bool: return is_zero_approx(w.steer)), "wheels return to centre without a snap")
	var light := anim.pulses[0] as MeshInstance3D
	RobotBuilder.tint_pivot(build.slots.core.pivot, 0.75)
	anim._process(0.05)
	check(light.material_override.emission_energy_multiplier < 1.0, "battery pulse respects damage")
	var refined := RobotBuilder.build_part_preview(rig, "scrap_rifle", 0.9, "player", 3)
	var plate := refined.find_child("Primary", true, false) as MeshInstance3D
	check(is_equal_approx(plate.material_override.roughness, 0.3), "refinements change the finish on the authored mesh")
	refined.free()
	var paint := RobotPaint.from_scheme("rust_runner")
	paint.number = "203"
	RobotPaint.paint_tree(rig, paint, loadout)
	var primary := rig.find_child("Primary", true, false) as MeshInstance3D
	var finish := primary.material_override as StandardMaterial3D
	check(finish.vertex_color_use_as_albedo and finish.normal_enabled == PostFX.detail_textures(), "paint retains baked shadows and quality-aware surface relief")
	check(not rig.find_child("FactoryTag", true, false).visible and rig.has_node("chassis/HullNumber"), "custom number replaces the factory tag")
	_test_mixed(loadout)
	_test_drive()
	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed else 0)


func _test_mixed(loadout: Dictionary) -> void:
	var mix := loadout.duplicate()
	mix.chassis = "siege_body"
	mix.head = ""
	mix.weapon_r = "scrap_rifle"
	var root := Node3D.new()
	add_child(root)
	var info := RobotBuilder.build(root, mix, "player")
	var anim := root.get_node("Anim") as RobotAnim
	var axle := root.find_child("AxleFR", true, false) as Node3D
	check(axle.position.x > 1.0 and is_equal_approx(axle.position.y, 0.301) and axle.scale == Vector3.ONE, "wide chassis spreads wheels without stretching the tyres")
	check(not info.slots.has("head") and anim.bolts.size() == 2, "headless rig and dual rifles")
	var left := info.slots.weapon_l.pivot.find_child("Primary", true, false) as MeshInstance3D
	var right := info.slots.weapon_r.pivot.find_child("Primary", true, false) as MeshInstance3D
	var before: Color = right.material_override.albedo_color
	RobotBuilder.tint_pivot(info.slots.weapon_l.pivot, 0.65)
	check(left.mesh == right.mesh and left.material_override != right.material_override and right.material_override.albedo_color == before,
		"duplicate weapons share geometry and damage independently")
	root.free()
	root = Node3D.new()
	add_child(root)
	mix.chassis = loadout.chassis
	info = RobotBuilder.build(root, mix, "player")
	check(not info.slots.has("head") and root.get_node("chassis/head").get_child_count() > 0,
		"an unequipped Light Frame retains its emergency sensor")
	root.free()


func _test_drive() -> void:
	var before := GameState.loadout.duplicate()
	var was_drone := PilotCamera.drone_view
	var preview := PREVIEW.instantiate()
	add_child(preview)
	var bay := preview.get_child(0) as BayView
	var window := get_tree().root
	var top := PostFX.quality() in ["high", "ultra"] and int(Settings.get_value("gfx_preset")) != Settings.GFX_CUSTOM
	var msaa := Viewport.MSAA_4X if top else window.msaa_3d
	check(bay.viewport.msaa_3d == msaa and bay.viewport.screen_space_aa == window.screen_space_aa
		and is_equal_approx(bay.viewport.scaling_3d_scale, window.scaling_3d_scale),
		"inspection antialiasing and resolution respect the %s preset" % PostFX.quality())
	var saved_aa := int(Settings.get_value("msaa"))
	Settings.set_value("msaa", 3, false)
	check(bay.viewport.msaa_3d == Viewport.MSAA_8X, "custom antialiasing reaches the live inspection viewport")
	Settings.set_value("msaa", saved_aa, false)
	var head: Node3D = bay._info.slots.head.pivot
	var cap := head.find_child("Secondary", true, false) as MeshInstance3D
	var optic := head.find_child("Glow", true, false) as MeshInstance3D
	var energy: float = optic.material_override.emission_energy_multiplier
	bay.set_highlight("head")
	bay._process(0.1)
	check(cap.material_override.emission_enabled and is_equal_approx(optic.material_override.emission_energy_multiplier, energy),
		"selection lights the visor housing without flashing its optics")
	bay.set_highlight("")
	check(not cap.material_override.emission_enabled and optic.material_override.emission_enabled, "deselect restores the visor finish")
	preview._drive()
	check(preview.lane.player.part_instances.is_empty(), "test drive ignores condition and upgrades on other equipped parts")
	var player: PlayerRobot = preview.lane.player
	var anim := player.visual_root.get_node("Anim") as RobotAnim
	var blade := player.visual_root.find_child("Blade", true, false) as Node3D
	var fan := player.visual_root.find_child("Fan", true, false) as Node3D
	check(not player.is_first_person() and player.loadout == PartDB.starter_loadout, "test drive starts on the starter in drone view")
	var bolt: Dictionary = anim.bolts.weapon_l
	var aim := player.chest_point() + Vector3.FORWARD * 20.0
	player.fire_weapon("weapon_l", aim)
	player.fire_weapon("weapon_r", aim)
	check(bolt.node.position.z > bolt.rest, "rifle cycles its bolt on a real shot")
	anim._process(0.025)
	check(blade.rotation.x > 0.2 and not is_zero_approx(fan.rotation.z), "cutting accelerates the disk and spins the cooling fan independently")
	for i in 30:
		anim._process(0.025)
	check(is_equal_approx(bolt.node.position.z, bolt.rest), "bolt returns to rest after firing")
	var angle := blade.rotation.x
	anim._process(0.025)
	check(is_equal_approx(wrapf(blade.rotation.x - angle, -PI, PI), 0.1), "blade settles back to idle speed")
	player.toggle_camera()
	check(player.is_first_person() and GameState.loadout == before, "headset view works without changing the equipped loadout")
	player._destroy_part("weapon_r", "cutting")
	check(not player.pivots.weapon_r.visible and player.pivots.weapon_l.visible, "a detached saw hides only its own arm")
	var swapped := player.loadout.duplicate()
	swapped.weapon_r = "scrap_rifle"
	swapped.weapon_l = "buzz_saw"
	player.refit(swapped, {}, {}, {"weapon_r": "weapon_l", "weapon_l": "weapon_r"})
	anim = player.visual_root.get_node("Anim")
	check(not player.pivots.weapon_l.visible and player.pivots.weapon_r.visible and anim.bolts.has("weapon_r")
		and not anim.bolts.has("weapon_l"), "a field swap moves both the rifle mechanism and saw damage to their new arms")
	PilotCamera.drone_view = not was_drone
	preview.free()
	check(PilotCamera.drone_view == was_drone, "leaving the test drive restores the normal camera preference")
