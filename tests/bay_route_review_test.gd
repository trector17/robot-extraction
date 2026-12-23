extends Node
## No art files needed for the path, placement and camera checks.
const Route := preload("res://tests/visual/bay_route_review.gd")
var failures := 0
var checks := 0


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", message)


func _ready() -> void:
	GameState.save_path = "user://bay_route_review_test_unused.json"
	get_window().size = Vector2i(1280, 720)
	_run.call_deferred()


func _run() -> void:
	var folder := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--models="):
			folder = arg.trim_prefix("--models=")
	var scene := Route.new()
	add_child(scene)
	if scene.stage(folder) != OK:
		printerr("Could not build the bay walk.")
		get_tree().quit(1)
		return
	var pilot := scene.hub.pilot
	var bay := scene.hub.modules["pilot_bay"] as Route.BAY
	check(not bay.can_process() and not pilot.can_process(), "the bay and pilot are frozen")
	check(not pilot.controls_enabled and scene.camera.current, "review controls only")
	var previous := scene.at_time(0).origin
	var length := scene.path.get_baked_length()
	print("Bay walk length ", length, " m in ", scene.DURATION, " s")
	for i in 337:
		var t := i / 24.0
		var p := scene.at_time(t)
		check(is_equal_approx(p.origin.y, Route.FLOOR_Y), "boots on floor at %d" % i)
		var step := previous.distance_to(p.origin)
		if i:
			check(absf(step - length / 336.0) < 0.001, "steady gait at %d" % i)
		previous = p.origin
		var clear := p.origin.distance_to(Route.TECH_POS) > 1.30
		for walker in bay.walkers:
			clear = clear and p.origin.distance_to(walker.root.position) > 1.1
		check(clear, "clear of the technician and stationary pilots at %d" % i)
		if i % 4 == 0:
			scene.seek_route(t)
			check(pilot.position.is_equal_approx(p.origin) and pilot.model_root.basis.z.is_equal_approx(-p.basis.z), "original avatar matched at %d" % i)
			check(scene.camera.is_position_in_frustum(p.origin + Vector3.UP * 1.6), "follow camera frames the pilot at %d" % i)
			if not folder.is_empty():
				check(scene.visitor.transform.is_equal_approx(p), "new pilot follows path at %d" % i)
				check(scene.walk.current_animation == "Pilot_Walk" and scene.service.current_animation == "Grid_Rounds"
					and scene.animation.current_animation == "Radio_Check", "three distinct roles at %d" % i)
	# The head of the pilot must not cover the radio operator at arrival.
	check(_both_heads(scene), "technician remains distinct at the end of the walk")
	for view in Route.SHOTS:
		scene.set_view(view)
		if view == "relay":
			check(_both_heads(scene), "bench shot separates pilot from radio technician")
		var transform := scene.camera.transform
		var fov := scene.camera.fov
		var point := pilot.position
		check(scene.camera.is_position_in_frustum(point + Vector3.UP * 1.5), view + " subject visible")
		scene.set_proposed(false)
		check(not scene.proposal.visible and pilot.model_root.visible, view + " original visible")
		scene.set_proposed(true)
		check(scene.proposal.visible and not pilot.model_root.visible, view + " no double pilot")
		check(transform == scene.camera.transform and fov == scene.camera.fov and pilot.position == point, view + " comparison aligned")
		if not folder.is_empty():
			var clock := [scene.walk.current_animation_position, scene.service.current_animation_position, scene.animation.current_animation_position]
			scene.seek_route(4.38, false)
			check(scene.camera.transform == transform, view + " manual camera retained")
			scene.seek_route(scene.cue(view))
			check(clock == [scene.walk.current_animation_position, scene.service.current_animation_position, scene.animation.current_animation_position], view + " seeking is repeatable")
	if not folder.is_empty():
		check(scene.task_lights.get_child_count() == 5, "both workstations have task lamps")
		check(scene.charger.transform == Route.Grid.STANCE.translated_local(Route.Grid.POST_OFFSET), "shared meter placement")
		scene.seek_route(Route.DURATION)
		check(scene.service.current_animation_position > 9.0, "mechanic holds the exit pose")
	print("Bay walk: %d checks, %d failed" % [checks, failures])
	get_tree().quit(1 if failures else 0)


func _both_heads(scene: Route) -> bool:
	var operator := Route.TECH_POS + Vector3.UP * 1.56
	var head := scene.hub.pilot.position + Vector3.UP * 1.62
	var camera := scene.camera
	var delta := camera.unproject_position(operator) - camera.unproject_position(head)
	return camera.is_position_in_frustum(operator) and absf(delta.x) > 0.14 * get_viewport().get_visible_rect().size.x
