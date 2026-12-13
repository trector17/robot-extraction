extends Node
## Sign audit renders: builds a deploy map (or the hub) and saves one front
## shot plus one 55-degree side shot of every sign (Label3D) in the world, and
## prints a line per sign (text, facing, fitted size) for a quick read.
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --resolution 960x540 res://tests/visual/sign_shots.tscn -- \
##     --scene=deploy --map=rustfield --seed=3 --out=/tmp/signs --max=40
## Args: --scene=deploy|hub  --map=<id>  --seed=N  --out=<dir>  --max=N  --only=<name substring>

const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const HubScript := preload("res://scripts/hub/hub.gd")

var args := {}
var cam: Camera3D


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv := a.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1]
	_run.call_deferred()


func _arg(k: String, d: String) -> String:
	return String(args.get(k, d))


func _run() -> void:
	# Test-only save files, so the player's real profile/vault are never read or overwritten.
	GameState.save_path = "user://sign_shots_save.json"
	HubState.save_path = "user://sign_shots_hub.json"
	LootVault.save_path = "user://sign_shots_loot.json"
	GameState.new_game()
	HubState.new_game()
	LootVault.new_game()
	var out := _arg("out", "/tmp/signs")
	DirAccess.make_dir_recursive_absolute(out)
	var world: Node
	if _arg("scene", "deploy") == "hub":
		HubState.profile["created"] = true
		world = HubScript.new()
	else:
		if args.has("map"):
			GameState.extracts = 999   # unlock every map
			GameState.deploy_map = _arg("map", "rustfield")
		world = DeployWorldScript.new()
		world.set_meta("seed", int(_arg("seed", "1")))
	add_child(world)
	for i in 3:
		await get_tree().process_frame
	var w: Variant = world.get("weather")
	if w is Weather:
		w.auto_cycle = false
		w.advance_time = false
		w.hour = 13.0
		w.force("clear")
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
		(n as CanvasLayer).visible = false
	# Freeze the sim so robots don't wander into shots.
	for n in get_tree().root.find_children("*", "", true, false):
		if n is CharacterBody3D or n is RigidBody3D:
			n.process_mode = Node.PROCESS_MODE_DISABLED
	cam = Camera3D.new()
	cam.fov = 50
	cam.far = 900
	add_child(cam)
	cam.make_current()
	var only := _arg("only", "")
	var labels: Array = []
	for n in world.find_children("*", "Label3D", true, false):
		var l := n as Label3D
		if not l.is_visible_in_tree() or l.text.strip_edges() == "":
			continue
		if l.billboard == BaseMaterial3D.BILLBOARD_ENABLED:
			continue   # floating markers (extract, loot) always face the camera
		if _under_robot(l):
			continue
		var tsz := SignKit.text_size(l)
		if maxf(tsz.x, tsz.y) < float(_arg("min_size", "1.0")):
			continue   # crate stencils, keypad screens
		if only != "":
			var hit := false
			for o in only.split(","):
				if String(l.name).contains(o) or l.text.contains(o):
					hit = true
			if not hit:
				continue
		labels.append(l)
	var mx := int(_arg("max", "60"))
	print("SIGNS ", labels.size())
	var i := 0
	for l: Label3D in labels:
		if i >= mx:
			break
		var gt := l.global_transform
		var face := gt.basis.z.normalized()
		var sz := SignKit.text_size(l)
		print("SIGN %02d %s text=%s pos=%s face=%s size=%.1fx%.1f bb=%d ds=%s board=%s" % [i, l.get_path(), l.text.replace("\n", "|"),
			str(gt.origin.snapped(Vector3.ONE * 0.1)), str(face.snapped(Vector3.ONE * 0.01)), sz.x, sz.y, l.billboard, l.double_sided,
			str(l.get_meta("sign_board", "-"))])
		var dist := clampf(maxf(sz.x, sz.y * 2.0) * 1.15 + 2.0, 4.0, 40.0)
		var flat := Vector3(face.x, 0, face.z)
		if flat.length() < 0.1:
			flat = Vector3.BACK
		flat = flat.normalized()
		var c := gt.origin
		_shot(c + flat * dist + Vector3(0, 0.6, 0), c, "%s/%02d_front.png" % [out, i])
		var side := flat.rotated(Vector3.UP, deg_to_rad(55))
		_shot(c + side * dist + Vector3(0, 0.6, 0), c, "%s/%02d_side.png" % [out, i])
		await _settle()
		i += 1
	for p in [GameState.save_path, HubState.save_path, LootVault.save_path]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(p))
	get_tree().quit(0)


var _pending: Array = []


func _shot(pos: Vector3, look: Vector3, path: String) -> void:
	_pending.append([pos, look, path])


func _settle() -> void:
	for p in _pending:
		cam.global_position = p[0]
		cam.look_at(p[1])
		for f in 4:
			await get_tree().process_frame
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(p[2])
	_pending.clear()


func _under_robot(n: Node) -> bool:
	var p := n.get_parent()
	while p:
		if p is CharacterBody3D:
			return true
		p = p.get_parent()
	return false
