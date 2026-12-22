extends Node
## Shadow budget (lag report 12/22, cause 4): ShadowTrim drops shadows from
## text and tiny meshes, and the hub moon reaches 40 m and goes off indoors.

const HubScript := preload("res://scripts/hub/hub.gd")

var checks := 0
var failed := 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failed += 1
		print("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _box(parent: Node, size: Vector3, scale_: float = 1.0) -> MeshInstance3D:
	var mi := MeshInstance3D.new()
	var m := BoxMesh.new()
	m.size = size
	mi.mesh = m
	mi.scale = Vector3.ONE * scale_
	parent.add_child(mi)
	return mi


func _run() -> void:
	Settings.save_path = "user://shadow_budget_settings.json"
	Settings.reset_all()
	GameState.save_path = "user://shadow_budget_save.json"
	HubState.save_path = "user://shadow_budget_hub.json"
	LootVault.save_path = "user://shadow_budget_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()

	# --- ShadowTrim ---------------------------------------------------------
	var root := Node3D.new()
	add_child(root)
	var big := _box(root, Vector3(2, 2, 2))
	var small := _box(root, Vector3(0.1, 0.2, 0.1))
	var scaled_small := _box(root, Vector3(1, 1, 1), 0.2)
	var scaled_big := _box(root, Vector3(0.2, 0.2, 0.2), 4.0)
	var kept := _box(root, Vector3(0.1, 0.1, 0.1))
	kept.set_meta("keep_shadow", true)
	var label := Label3D.new()
	root.add_child(label)
	var sprite := Sprite3D.new()
	root.add_child(sprite)
	var already_off := _box(root, Vector3(0.1, 0.1, 0.1))
	already_off.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var n := ShadowTrim.trim(root)
	check(n >= 2, "trim reports what it changed (%d)" % n)
	check(big.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "a big mesh keeps its shadow")
	check(small.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "a small mesh stops casting")
	check(scaled_small.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "size counts the node's scale (small)")
	check(scaled_big.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "size counts the node's scale (big)")
	check(kept.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "keep_shadow opts a piece out")
	check(label.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF and sprite.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_OFF, "Label3D and Sprite3D cast nothing")
	root.queue_free()

	# --- HubMoon on its own ---------------------------------------------------
	var moon := DirectionalLight3D.new()
	moon.light_energy = 0.8
	add_child(moon)
	var hm := HubMoon.new()
	add_child(hm)
	hm.setup(moon)
	check(moon.shadow_enabled and is_equal_approx(moon.directional_shadow_max_distance, HubMoon.SHADOW_M * PostFX.SHADOW_REACH[PostFX.quality()]), "moon shadows reach %d m x the preset's reach" % int(HubMoon.SHADOW_M))
	check(HubMoon.SHADOW_M <= 40.0, "moon shadow distance is at most 40 m")
	check(HubMoon.is_indoor("casino") and HubMoon.is_indoor("arcade") and not HubMoon.is_indoor("plaza") and not HubMoon.is_indoor("neon_strip"), "casino and arcade are indoors, streets are not")
	hm.enter_zone("casino")
	await get_tree().create_timer(HubMoon.FADE_S + 0.3).timeout
	check(not moon.visible, "the moon is off inside the casino")
	hm.enter_zone("plaza")
	await get_tree().create_timer(HubMoon.FADE_S + 0.3).timeout
	check(moon.visible and is_equal_approx(moon.light_energy, 0.8), "the moon comes back at its own brightness outside")
	moon.queue_free()
	hm.queue_free()

	# --- the real hub ---------------------------------------------------------
	var hub := HubScript.new()
	add_child(hub)
	await get_tree().process_frame
	await get_tree().process_frame
	await get_tree().process_frame
	var hub_moon: DirectionalLight3D = hub.get("_moon").moon
	check(hub_moon != null and hub_moon.shadow_enabled, "the hub moon still casts shadows outdoors")
	var pilot := hub.get("pilot") as Node3D
	pilot.global_position = Vector3(0, 0, 2)
	await get_tree().create_timer(0.8).timeout
	check(hub_moon.visible and hub_moon.light_energy > 0.2, "the moon is on at the plaza")
	pilot.global_position = Vector3(-87, 0, -13)
	await get_tree().create_timer(0.8).timeout
	check(not hub_moon.visible, "the moon is off when the pilot is in the casino")
	pilot.global_position = Vector3(0, 0, 2)
	await get_tree().create_timer(0.8).timeout
	check(hub_moon.visible, "the moon is back after leaving the casino")
	var labels_casting := 0
	for l in hub.find_children("*", "Label3D", true, false):
		if (l as Label3D).cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			labels_casting += 1
	check(labels_casting == 0, "no Label3D in the hub casts a shadow (%d do)" % labels_casting)
	hub.queue_free()
	await get_tree().process_frame
	await get_tree().process_frame

	Settings.reset_all()
	SafeSave.remove_all(Settings.save_path)
	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed > 0 else 0)
