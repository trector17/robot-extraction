extends Node
## GLB part model trial: before / after pictures from the same angles.
## Run once without and once with `--glb-parts` (same --seed):
##   VK_ICD_FILENAMES=/opt/lavapipe/lvp_icd.json xvfb-run -a -s "-screen 0 1600x900x24" \
##     godot --path . --resolution 1280x720 res://tests/model_trial/before_after.tscn -- \
##     --shot=bay|raid|tiers --seed=3 --out=/tmp/x.png [--glb-parts]
## bay   = the real mech bay (3D view, training card removed, UI optional with --ui=1)
## raid  = Rustfield, camera 7 m from the nearest enemy robot
## tiers = one full robot per rarity (Scrap, Refined, Elite, Legendary, Mystic) in a row
const GarageScript := preload("res://scripts/garage/garage.gd")
const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
var args := {}
var cam: Camera3D
var _mid_cam := false


func _arg(k: String, d: String) -> String:
	return String(args.get(k, d))


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--") and a.contains("="):
			var kv := a.trim_prefix("--").split("=", true, 1)
			args[kv[0]] = kv[1]
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


## One full robot at `tier`: first part of each slot at that tier that has a GLB.
func tier_loadout(tier: int) -> Dictionary:
	var lo := {}
	var slots := {"chassis": "chassis", "head": "head", "legs": "legs", "weapon_l": "weapon", "weapon_r": "weapon", "core": "core"}
	var used := {}
	for slot in slots:
		var ids: Array = PartDB.ids_of_type(slots[slot])
		ids.sort()
		var pick := ""
		for id in ids:
			var p: Dictionary = PartDB.get_part(id)
			if int(p.get("tier", 1)) != tier or bool(p.get("companion_only", false)) or id.begins_with("comp_") or used.has(id):
				continue
			if slots[slot] == "weapon" and slot == "weapon_r" and String(p.get("model", "")) in ["saw"]:
				continue
			pick = id
			break
		if pick == "":
			for id in ids:
				var p2: Dictionary = PartDB.get_part(id)
				if absi(int(p2.get("tier", 1)) - tier) <= 1 and not id.begins_with("comp_") and not used.has(id):
					pick = id
					break
		used[pick] = true
		lo[slot] = pick
	return lo


func _stage() -> void:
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
	pm.size = Vector2(80, 80)
	ground.mesh = pm
	ground.material_override = SurfaceMats.ground(Color(0.42, 0.4, 0.37))
	add_child(ground)


func _run() -> void:
	GameState.save_path = "user://trial_save.json"
	GameState.new_game()
	var shot := _arg("shot", "tiers")
	match shot:
		"tiers":
			_stage()
			var tiers := [1, 3, 4, 5, 6]
			var lines := []
			for i in tiers.size():
				var lo := tier_loadout(tiers[i])
				lines.append("tier %d: %s" % [tiers[i], JSON.stringify(lo)])
				var r := Node3D.new()
				add_child(r)
				RobotBuilder.build(r, lo, "player")
				r.position = Vector3((i - 2) * 3.0, 0, 0)
			print("\n".join(lines))
			cam = Camera3D.new()
			cam.fov = 38
			add_child(cam)
			cam.position = Vector3(0.0, 3.0, -15.5)
			cam.make_current()
			cam.look_at(Vector3(0, 1.5, 0))
		"bay":
			var lo2 := tier_loadout(int(_arg("tier", "3")))
			GameState.loadout = lo2
			var g: Node = GarageScript.new()
			add_child(g)
			await _frames(5)
			for c in g.find_children("*", "Node", true, false):
				if c.get_script() != null and String(c.get_script().resource_path).ends_with("training_coach.gd"):
					c.queue_free()
			if _arg("ui", "0") != "1":
				g.set_inspection(true)
		"raid":
			var d: Node = DeployWorldScript.new()
			d.set_meta("seed", int(_arg("seed", "3")))
			add_child(d)
			await _frames(3)
			d.hud.boot_t = 0.0
			if _arg("clear", "1") == "1":   # same bright clear afternoon for both pictures
				var wx: Weather = d.weather
				wx.auto_cycle = false
				wx.advance_time = false
				wx.hour = 14.5
				wx.force("clear")
			var p: Node3D = d.get("player")
			var best: Node3D = null
			var bd := 1e9
			for e in get_tree().get_nodes_in_group("enemies"):
				if e is Robot and not (e as Robot).dead and String((e as Robot).loadout.get("chassis", "")) == _arg("chassis", "brawler_hull"):
					var dd := p.global_position.distance_to((e as Node3D).global_position)
					if dd < bd:
						bd = dd
						best = e
			print("nearest enemy ", best, " at ", bd)
			if best:
				cam = Camera3D.new()
				cam.fov = 50
				best.add_child(cam)   # rides with the bot, which keeps walking
				cam.make_current()
				cam.position = Vector3(2.6, 2.3, -6.0)
				cam.look_at(best.global_position + Vector3(0, 1.3, 0))
				# a second, mid-range view saved as <out>_mid.png after the close one
				_mid_cam = true
			for n in get_tree().root.find_children("*", "CanvasLayer", true, false):
				if n.get_parent() == d or n.get_parent() == get_tree().root:
					(n as CanvasLayer).visible = false
	await _frames(int(_arg("frames", "40")))
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(_arg("out", "/tmp/shot.png"))
	if _mid_cam:
		cam.position = Vector3(4.0, 3.6, -13.0)
		cam.look_at(cam.get_parent().global_position + Vector3(0, 1.3, 0))
		await _frames(6)
		await RenderingServer.frame_post_draw
		get_viewport().get_texture().get_image().save_png(_arg("out", "/tmp/shot.png").replace(".png", "_mid.png"))
	print("saved ", _arg("out", "/tmp/shot.png"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GameState.save_path))
	get_tree().quit()
