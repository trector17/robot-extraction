extends Node
## Throwaway: software-renderer frame time per view in the hub, with the omni lights on / off.
const HubScript := preload("res://scripts/hub/hub.gd")
var lines: PackedStringArray = []
func _ready() -> void:
	_run.call_deferred()
func _p(s: String) -> void:
	lines.append(s); print(s)
func _run() -> void:
	var out := ""
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--out="): out = a.trim_prefix("--out=")
	DisplayServer.window_set_size(Vector2i(640, 360))
	GameState.save_path = "user://probe_save.json"; HubState.save_path = "user://probe_hub.json"; LootVault.save_path = "user://probe_loot.json"
	GameState.new_game(); HubState.new_game(); LootVault.new_game(); HubState.profile["created"] = true
	var hub = HubScript.new(); add_child(hub)
	for i in 8: await get_tree().process_frame
	for n in get_tree().root.find_children("*", "CanvasLayer", true, false): (n as CanvasLayer).visible = false
	var cam := Camera3D.new(); cam.fov = 70; cam.far = 400; add_child(cam); cam.make_current()
	var omni: Array = hub.find_children("*", "OmniLight3D", true, false)
	var spot: Array = hub.find_children("*", "SpotLight3D", true, false)
	var vis := {}
	for l in omni + spot: vis[l] = l.visible
	_p("lights in hub: omni %d (shadowed %d), spot %d" % [omni.size(), omni.filter(func(l): return l.shadow_enabled).size(), spot.size()])
	var views := {"plaza": [Vector3(0, 1.7, 6), Vector3(0, 1.5, -40)], "ring_road": [Vector3(0, 1.7, -30), Vector3(0, 1.5, -75)],
		"casino_door": [Vector3(-55, 1.7, -8), Vector3(-30, 1.5, -12)], "market": [Vector3(20, 1.7, -8), Vector3(60, 1.5, -8)], "high_view": [Vector3(10, 30, 40), Vector3(-5, 0, -40)]}
	for cfg in ["lights_on", "omni_off"]:
		for l in omni: l.visible = (cfg == "lights_on") and vis[l]
		for v in views:
			cam.global_position = views[v][0]; cam.look_at(views[v][1])
			for i in 3: await RenderingServer.frame_post_draw
			var t0 := Time.get_ticks_usec()
			for i in 8: await RenderingServer.frame_post_draw
			_p("%s %s: %.0f ms/frame (software)" % [v, cfg, (Time.get_ticks_usec() - t0) / 8000.0])
	if out != "":
		var f := FileAccess.open(out, FileAccess.WRITE); f.store_string("\n".join(lines) + "\n"); f.close()
	get_tree().quit(0)
