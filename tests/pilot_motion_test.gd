extends Node
## Shared pilot rig and the actual Plaza pose passes, with movement advanced
## explicitly so the checks do not depend on the renderer or the frame rate.

var failures := 0


func check(ok: bool, label: String) -> void:
	if ok:
		print("  PASS  ", label)
	else:
		failures += 1
		printerr("  FAIL  ", label)


func _ready() -> void:
	var crowd := PlazaCrowd.new()
	add_child(crowd)
	crowd.set_process(false)
	crowd.spawn(4, [Vector3(8, 0, 0)])
	# The primitive figure behind `stock` looks (the player's stand-ins and the
	# fallback); hub characters wear NpcPilot, see npc_pilot_test.
	var old: Array[Dictionary] = []
	for i in 2:
		var fig := Node3D.new()
		add_child(fig)
		var look := PilotModel.random_look(4100 + i)
		look["stock"] = true
		old.append(PilotModel.build(fig, look))
	var face := old[0]["head"].get_node("Face") as MeshInstance3D
	var other_face := old[1]["head"].get_node("Face") as MeshInstance3D
	check(face.mesh == other_face.mesh and face.mesh.get_surface_count() == 1, "all pilots share the shaped facial geometry")
	check(face.material_override != PilotModel._mat(face.material_override.albedo_color), "the face material never edits the shared skin material")
	check(face.mesh.get_faces().size() <= 600 * 3 and face.get_aabb().position.z < -0.15, "the low-poly face includes a projected nose")
	var left := old[0]["elbow_l"] as Node3D
	var right := old[0]["elbow_r"] as Node3D
	var cuff := left.get_node("CommCuff") as MeshInstance3D
	var other := old[1]["elbow_l"].get_node("CommCuff") as MeshInstance3D
	check(cuff.mesh == other.mesh and cuff.mesh.get_surface_count() == 1, "cuffs share one single-surface mesh")
	# Pilot materials are shared per colour (lag work), so the cuff's finish is its own cached
	# material and must never be the shared plain one every white part uses.
	check(cuff.material_override != PilotModel._mat(Color.WHITE) and cuff.material_override == other.material_override, "the cuff finish is one cached material, not the shared plain white")
	check(left.get_parent() == old[0]["arm_l"] and right.get_parent() == old[0]["arm_r"], "forearms pivot under the shoulders")
	PilotModel.animate(old[0], PI * 0.5 / PilotModel.WALK_RATE, 1.0)
	var center := cuff.get_aabb().get_center()
	var start := cuff.to_global(center)
	check(left.rotation.x < right.rotation.x and left.rotation.x > 0.0, "forward arm folds while trailing arm opens")
	PilotModel.animate(old[0], PI * 1.5 / PilotModel.WALK_RATE, 1.0)
	check(left.rotation.x > right.rotation.x and cuff.to_global(center).distance_to(start) > 0.25, "gear follows the alternating swing")
	PilotModel.animate(old[0], 0.0, 0.0)
	check(absf(left.rotation.x - PilotModel.ELBOW_REST) < 0.03 and is_equal_approx(left.rotation.x, right.rotation.x), "arms relax at rest")

	var w := crowd.walkers[0]
	for i in [1, 3]:
		var carrier := crowd.walkers[i]
		var holder := carrier.parts["elbow_r"].get_node("Carry") as Node3D
		var level := true
		for frame in 24:
			carrier.anim_t = TAU * frame / 24.0 / PilotModel.WALK_RATE
			crowd._pose_walker(carrier, 1.0)
			level = level and holder.global_basis.y.normalized().is_equal_approx(Vector3.UP)
		check(level and holder.global_position.y > 1.0, "%s stays level throughout a stride" % carrier.carry)

	w.pause = 0.0
	w.node.position = Vector3.ZERO
	w.speed = PlazaCrowd.WALK_SPEED
	w.vel = Vector3.FORWARD * w.speed
	w.target = Vector3.FORWARD * 10.0
	var before := w.anim_t
	for i in 32:
		crowd._update_walker(w, PlazaCrowd.STEP_LENGTH / (32.0 * w.speed), Vector3(15, 0, 5))
	check(is_equal_approx((w.anim_t - before) * PilotModel.WALK_RATE, PI), "one step covers the intended distance")
	w.pause = 2.0
	w.vel = Vector3.ZERO
	w.phase = PI * 0.5
	var head := w.parts["head"] as Node3D
	crowd._update_walker(w, 0.03, Vector3(15, 0, 5))
	check(head.rotation.y > 0.5, "paused walkers look around after the walk pose")
	crowd.glance(w.node, w.node.position + Vector3.RIGHT, 1.0)
	crowd._update_walker(w, 0.03, Vector3(15, 0, 5))
	check(head.rotation.y < -0.5 and head.rotation.y >= -1.1001, "eyes lead a turn to the requested target (%.4f)" % head.rotation.y)

	crowd._speaker_t = 1.0  # group starts with its first member speaking
	for i in 10:
		crowd._update_chatters(0.05)
	var speaker := crowd.chatters[0]
	check(speaker.parts["elbow_r"].rotation.x > 0.55 and speaker.parts["arm_r"].rotation.x > 0.0, "speaker gestures in front of their body")
	print("Pilot motion failures: ", failures)
	get_tree().quit(1 if failures else 0)
