extends Node
## Exercise the actual start scene, settings and both paths into the hub.
var checks := 0
var failures := 0


func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		failures += 1
	print("  PASS  " if ok else "  FAIL  ", message)


func _ready() -> void:
	_run.call_deferred()


func _run() -> void:
	SaveProfile.choice_path = "user://launch_test_choice.json"
	SaveProfile.playtest_dir = "user://launch_test_free_"
	SaveProfile.real_dir = "user://launch_test_career/"
	SaveProfile.reset_cache()
	SaveProfile.reload_saves()
	var tree := get_tree()
	# Keep this runner on the root while the start screen changes scenes.
	tree.current_scene = null
	for choice in [0, 1]:
		tree.change_scene_to_file(ProjectSettings.get_setting("application/run/main_scene"))
		await tree.scene_changed
		var menu := tree.current_scene
		check(menu.get("choices") != null, "project opens the profile menu")
		if failures:
			break
		menu.choices[2].pressed.emit()
		check(PauseMenu.is_open, "settings open before a pilot is chosen")
		PauseMenu.close()
		menu.choices[choice].pressed.emit()
		await tree.scene_changed
		check(SaveProfile.is_real() == (choice == 0), "correct economy for option %d" % choice)
		check(tree.current_scene.get("current") is Hub, "option %d opens the hub" % choice)
		await tree.process_frame
	print("== %d checks, %d failed ==" % [checks, failures])
	tree.quit(1 if failures else 0)
