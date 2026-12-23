extends Node
## Which occluder sits next to a Label3D (lag work 12/23 debugging).  --text=SIT HERE
const HubScript := preload("res://scripts/hub/hub.gd")
func _ready() -> void:
	_run.call_deferred()
func _run() -> void:
	GameState.save_path = "user://occ_save.json"; HubState.save_path = "user://occ_hub.json"; LootVault.save_path = "user://occ_loot.json"
	GameState.new_game(); HubState.new_game(); LootVault.new_game()
	var want := "SIT HERE"
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--text="): want = a.trim_prefix("--text=")
	var hub = HubScript.new(); add_child(hub)
	for i in 8: await get_tree().process_frame
	await get_tree().create_timer(1.0).timeout
	var occs := hub.find_children("*", "OccluderInstance3D", true, false)
	for l in hub.find_children("*", "Label3D", true, false):
		var lb := l as Label3D
		if lb.text.find(want) < 0: continue
		var ab := lb.global_transform * lb.get_aabb()
		print("LABEL '%s' at %s aabb pos %s size %s  normal(-z)=%s parent=%s" % [lb.text.replace("\n", "|"), lb.global_position, ab.position, ab.size, lb.global_transform.basis.z, lb.get_parent().get_path()])
		for o in occs:
			var oi := o as OccluderInstance3D
			var sz := (oi.occluder as BoxOccluder3D).size
			var oa := oi.global_transform * AABB(-sz / 2.0, sz)
			if oa.grow(1.0).intersects(ab):
				print("   near occluder ", oi.get_parent().get_path(), " aabb ", oa)
	get_tree().quit(0)
