extends Node
## GLB part model trial: one robot, several camera angles, saved as PNGs.
## Needs a real renderer. In the cloud:
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --resolution 960x540 res://tests/model_trial/turnaround.tscn -- \
##     --chassis=light_frame --legs=walker_legs --head=scrap_visor --weapon_l=scrap_rifle \
##     --weapon_r=buzz_saw --core=battery_core --out=/tmp/turn --glb-parts
## Args: --team=enemy, --paint=<scheme id> (paint shop scheme), --walk=1 (drive the robot forward to show the gait),
##       --cy/--ty=camera and target height, --lod=0|1|2 (detail level), --belt=<shoes> (slide the tread belts), --views=front,back,side,top  --gfx=...
var args := {}
var cam: Camera3D
var robot_root: Node3D
var info := {}


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv := a.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1]
	_run.call_deferred()


func _arg(k: String, d: String) -> String:
	return String(args.get(k, d))


func _run() -> void:
	GameState.save_path = "user://trial_save.json"
	GameState.new_game()
	var w := Weather.new()
	add_child(w)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	w.setup("rustfield", rng)
	w.auto_cycle = false
	w.advance_time = false
	w.hour = 15.0
	w.force("clear")
	var ground := MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(40, 40)
	ground.mesh = pm
	ground.material_override = SurfaceMats.ground(Color(0.42, 0.4, 0.37))
	add_child(ground)
	var lo := {}
	for slot in PartDB.SLOTS:
		if args.has(slot):
			lo[slot] = _arg(slot, "")
	if lo.is_empty():
		lo = PartDB.starter_loadout.duplicate()
	if args.has("paint"):
		lo["paint"] = RobotPaint.from_scheme(_arg("paint", "rust_runner"))
	robot_root = Node3D.new()
	add_child(robot_root)
	PartModels.build_lod = int(_arg("lod", "0"))
	info = RobotBuilder.build(robot_root, lo, _arg("team", "player"))
	PartModels.build_lod = 0
	if args.has("belt"):   # slide the tread belts by this many shoes
		for b in (robot_root.get_node("Anim") as RobotAnim).belts:
			(b["mi"] as MeshInstance3D).set_instance_shader_parameter("offset", float(_arg("belt", "0")))
	cam = Camera3D.new()
	cam.fov = 40
	add_child(cam)
	cam.make_current()
	for i in 20:
		await get_tree().process_frame
	var out := _arg("out", "/tmp/turn")
	DirAccess.make_dir_recursive_absolute(out)
	var tag := _arg("tag", "robot")
	var dist := float(_arg("dist", "6.2"))
	var views := {
		"front": Vector3(0.0, 0.0, -1.0), "front34": Vector3(-0.8, 0.0, -0.9), "back34": Vector3(0.8, 0.0, 0.9),
		"side": Vector3(1.0, 0.0, 0.0), "back": Vector3(0.0, 0.0, 1.0),
	}
	for v in _arg("views", "front34,side,back34").split(","):
		var d: Vector3 = (views[v] as Vector3).normalized()
		cam.global_position = Vector3(0, float(_arg("cy", "2.4")), 0) + d * dist
		cam.look_at(Vector3(0, float(_arg("ty", "1.45")), 0))
		for i in 6:
			await get_tree().process_frame
		var img := get_viewport().get_texture().get_image()
		img.save_png("%s/%s_%s.png" % [out, tag, v])
	print("saved ", out)
	get_tree().quit()
