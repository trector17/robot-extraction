extends Node
## How far above flat ground the lowest wheel / tread point of a settled robot sits,
## code-built vs GLB models (needs PR 266's foot collider).
## godot --headless --path . res://tests/model_trial/flat_contact_probe.tscn

class Arena extends Node3D:
	func log_msg(_t: String) -> void:
		pass
	func spawn_part_pickup(_id: String, _pos: Vector3, _inst: Dictionary = {}) -> void:
		pass

func _ready() -> void:
	_run.call_deferred()

func _run() -> void:
	var arena := Arena.new()
	add_child(arena)
	var ground := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(300, 1, 300)
	cs.shape = bs
	cs.position.y = -0.5
	ground.add_child(cs)
	arena.add_child(ground)
	for id in ["cartwheel_bogies", "scout_wheels", "junk_wheels", "razorrim_wheels", "gyro_monowheel", "mudcrawler_treads", "heavy_treads", "strider_legs"]:
		var row: String = id
		for mode in [false, true]:
			PartModels.enabled = mode
			var lo := {"chassis": "brawler_hull", "head": "marksman_eye", "legs": id, "weapon_l": "scrap_rifle", "weapon_r": "ion_laser", "core": "reactor_core"}
			var r := EnemyRobot.new()
			r.display_name = "Probe"
			r.setup(lo, "enemy")
			arena.add_child(r)
			r.brain = null
			r.global_position = Vector3(0, 1.0, 0)
			for i in 90:
				await get_tree().physics_frame
				r.robot_tick(1.0 / 60.0)
				r.velocity.x = 0.0
				r.velocity.z = 0.0
				r.move_and_slide()
			await get_tree().process_frame
			await get_tree().process_frame
			var pv := r.find_child("legs", true, false) as Node3D
			var low := 1e9
			for mi in pv.find_children("*", "MeshInstance3D", true, false):
				var m := mi as MeshInstance3D
				if m.mesh == null or not m.is_visible_in_tree():
					continue
				var bb := m.mesh.get_aabb()
				for k in 8:
					var c := bb.get_endpoint(k)
					low = minf(low, (m.global_transform * c).y)
			row += "  %s origin %.3f lowest %.3f" % ["glb " if mode else "code", r.global_position.y, low]
			r.queue_free()
			await get_tree().process_frame
		print("CONTACT ", row)
	get_tree().quit()
