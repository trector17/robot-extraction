extends Node
## Hub / raid build time and weight, models on vs off (`--glb-parts` after `--`).
## Pass --render for draw calls (real or software renderer); build time works headless.
##   godot --headless --path . res://tests/model_trial/load_probe.tscn -- [--glb-parts] --scene=hub|raid
const HubScript := preload("res://scripts/hub/hub.gd")
const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	var which := "hub"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--scene="):
			which = a.trim_prefix("--scene=")
	GameState.save_path = "user://load_probe_save.json"
	GameState.new_game()
	await get_tree().process_frame
	var t0 := Time.get_ticks_usec()
	var node: Node = HubScript.new() if which == "hub" else DeployWorldScript.new()
	if which == "raid":
		node.set_meta("seed", 3)
	add_child(node)
	var t_build := (Time.get_ticks_usec() - t0) / 1000.0
	var t1 := Time.get_ticks_usec()
	for i in 30:
		await get_tree().process_frame
	var t_frames := (Time.get_ticks_usec() - t1) / 1000.0
	var meshes := node.find_children("*", "MeshInstance3D", true, false)
	var tris := 0
	var glb_parts := 0
	for mi in meshes:
		var m := (mi as MeshInstance3D).mesh
		if m and m.get_surface_count() > 0:
			var arr := m.surface_get_arrays(0)
			var idx: Variant = arr[Mesh.ARRAY_INDEX]
			tris += (idx.size() if idx != null else (arr[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()) / 3
	for n in node.find_children("*", "Node3D", true, false):
		if n.has_meta("part_model"):
			glb_parts += 1
	print("LOADPROBE ", JSON.stringify({"scene": which, "glb": PartModels.enabled, "build_ms": t_build, "first30frames_ms": t_frames,
		"nodes": get_tree().get_node_count(), "meshes": meshes.size(), "scene_tris": tris, "glb_part_nodes": glb_parts}))
	get_tree().quit()
