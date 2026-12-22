extends Node
## Coverage and save isolation for the optional Parts Lab.

const LAB := preload("res://scenes/catalog_playtest.tscn")
const Lab := preload("res://scripts/dev/catalog_playtest.gd")
const Presets := Lab.Presets
const Picker := Lab.Picker

var checks := 0
var failed := 0
var lab: Lab


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	checks += 1
	if not ok:
		failed += 1
		printerr("FAIL ", what)


func _frames(n: int) -> void:
	for i in n:
		await get_tree().physics_frame
	await get_tree().process_frame
	await get_tree().process_frame


func _run() -> void:
	GameState.save_path = "user://catalog_test_game.json"
	GameState.new_game()
	HubState.save_path = "user://catalog_test_hub.json"
	HubState.new_game()
	var saved := _snapshot()
	var previous := Lab.PilotCamera.drone_view
	lab = LAB.instantiate()
	add_child(lab)
	await _frames(2)
	_check(lab.build == Presets.rig(1), "Brawler is the opening rig")
	_check(lab.bay.viewport.size.x > 900, "inspection gets its own full-resolution viewport")
	_catalog()
	await _frames(1)
	await _display()
	_picker()
	await _frames(1)
	await _test_drive()
	_check(previous == Lab.PilotCamera.drone_view, "restore camera preference")
	_check(saved == _snapshot(), "lab and test drive leave the pilot inventory, build, report and saves alone")
	lab.queue_free()
	await _frames(2)
	print("== %d checks, %d failed ==" % [checks, failed])
	get_tree().quit(1 if failed else 0)


func _snapshot() -> Array:
	return [GameState.loadout, GameState.equipped, GameState.inventory, GameState.gadget_belt,
			HubState.flags.get("range", {}), FileAccess.get_sha256(GameState.save_path),
			FileAccess.get_sha256(HubState.save_path)].duplicate(true)


func _catalog() -> void:
	var seen := {}
	var regions := {}
	var atlas := Rect2(Vector2.ZERO, Picker.PORTRAITS.get_size())
	for key in Picker.TABS:
		var ids := Picker.ids_for(key)
		lab.show_slot(key)
		_check(lab.picker.entries.keys() == ids, "empty filters show every choice in " + key)
		_check(not ids.is_empty(), "choices for " + key)
		for id in ids:
			var part := PartDB.get_part(id)
			if key == "companion":
				_check(part.get("companion_only", false) and id in Presets.companion(id).values(), "helper pairing " + id)
			else:
				_check(not part.get("companion_only", false) and part.slot == PartDB.SLOT_TYPES[key], "legal slot " + id)
			if seen.has(id):
				continue
			seen[id] = true
			var tile: Array = lab.picker.portraits.get(id, [])
			_check(tile.size() == 4, "thumbnail for " + id)
			if tile.size() == 4:
				var rect := Rect2(tile[0], tile[1], tile[2], tile[3])
				_check(rect.has_area() and atlas.encloses(rect) and not regions.has(rect), "unique portrait " + id)
				regions[rect] = id
	_check(seen.size() == PartDB.parts.size(), "all current parts are selectable")
	_check(Picker.ids_for("weapon_l") == Picker.ids_for("weapon_r"), "identical choices on either arm")
	var hulls := {}
	for index in Presets.BUILDS.size():
		var rig := Presets.rig(index)
		hulls[rig.chassis] = true
		var stats := GameState.compute_stats(rig)
		_check(stats.errors.is_empty() and stats.over_steps == 0, "power and weight budget of " + rig.chassis)
		for slot in PartDB.SLOTS:
			_check(rig[slot] in Picker.ids_for(slot), "preset part " + str(rig[slot]))
	_check(hulls.size() == Picker.ids_for("chassis").size(), "a driveable preset for every hull")
	_check(Presets.rig(0) == PartDB.starter_loadout, "original starter for comparison")
	print("Covered ", seen.size(), " catalog entries and ", hulls.size(), " builds.")


func _display() -> void:
	lab.load_preset(1)
	await _frames(3)
	lab.load_preset(6)
	lab.show_slot("weapon_r")
	await _frames(3)
	var row: Control = lab.picker.entries[lab.build.weapon_r]
	var scroller: Rect2 = lab.picker._scroll.get_global_rect()
	_check(scroller.encloses(row.get_global_rect()), "fitted weapon stays visible after switching to a long list")
	lab.fit_part("tunnelmouth_excavator")
	lab.show_single(true)
	lab._toggle_spin()
	var bay := lab.bay
	var aspect := bay.size.x / bay.size.y
	var plane := tan(deg_to_rad(bay.camera.fov * 0.5))
	for i in 16:
		var angle := TAU * i / 16
		var view := Basis(Vector3.RIGHT, -bay._pitch) * Basis(Vector3.UP, angle)
		var inside := true
		for corner in bay._corners:
			var v := view * (corner - bay._center)
			if maxf(absf(v.x) / aspect, absf(v.y)) > (bay._fit - v.z) * plane:
				inside = false
				break
		_check(inside, "long arm in frame at angle " + str(angle))
	lab._toggle_spin()
	lab.load_preset(1)


func _picker() -> void:
	lab._step(-1)
	lab._step(-1)
	_check(lab.preset == Presets.BUILDS.size() - 1, "cycling backwards wraps")
	lab.load_preset(1)
	lab.picker._tabs["core"].pressed.emit()
	_check(lab.bay._yaw < 1.0 and lab.picker.fitted == lab.build.core, "back view for core selection")
	lab.show_slot("chip")
	_check(lab.single and lab.bay.robot_holder.find_child("Detail", true, false).get_meta("authored_model") == lab.build.chip, "internal chip in isolation")
	lab.show_slot("weapon_l")
	_check(not lab.single, "return to the installed view after inspecting the chip")
	lab.picker.tier.select(PartDB.TIER_MYSTIC + 1)
	lab.picker.search.text = "aRgUmEnt"
	lab.picker._filter()
	_check(lab.picker.entries.keys() == ["last_argument"], "filter arm by tier and case-insensitive name")
	lab.picker.entries.last_argument.pressed.emit()
	_check(lab.build.weapon_l == "last_argument" and lab.build.weapon_r == "power_fist", "fit one arm independently")
	lab._restore()
	lab.show_slot("weapon_r")
	lab.fit_part("grapple_claw")
	lab.show_single(true)
	lab._actuate.pressed.emit()
	var jaws := lab.bay.robot_holder.find_children("*", "RobotAnim", true, false)
	_check(jaws.size() == 1 and not jaws[0].jaws.is_empty() and jaws[0].jaws[0].bend != 0, "animated claw close-up")
	lab._toggle_spin()
	_check(lab.bay.spinning, "turntable spins on request")
	lab._toggle_focus()
	_check(lab.focused and not lab.picker.visible, "clean inspection mode")
	lab._toggle_focus()
	var before := lab.build.duplicate()
	lab.show_slot("companion")
	lab.fit_part("comp_hound_legs")
	lab.show_single(false)
	_check(lab.bay._info.slots.legs.pivot.get_meta("authored_model") == "comp_hound_legs", "helper assembled with the chosen part")
	lab._drive.pressed.emit()
	_check(not lab.lane and lab.build == before and lab.picker.slot == "chassis", "helper preview leaves the player rig alone")


func _test_drive() -> void:
	var before := lab.build.duplicate()
	lab._drive.pressed.emit()
	await _frames(8)
	var lane := lab.lane
	var bot := lane.player
	_check(bot.loadout == before and lane.preview_loadout == before and bot.loadout != GameState.loadout, "range uses selected rig")
	_check(not lab._desk.visible and not lab.bay.can_process() and not bot.is_first_person(), "range replaces the bay and opens in drone view")
	_check(bot.get_node_or_null("GadgetBelt") == null, "consumables stay in storage")
	var start := bot.position
	Input.action_press("move_forward")
	await _frames(10)
	Input.action_release("move_forward")
	_check(bot.position.distance_to(start) > 0.1, "the selected robot moves")
	bot.controls_enabled = false
	var target := lane.targets[0]
	for i in 15:
		bot.fire_weapon("weapon_l", target.chest_point())
		bot.fire_weapon("weapon_r", target.chest_point())
		await get_tree().physics_frame
	bot.release_weapon("weapon_r", target.chest_point())
	await _frames(4)
	for arm in ["weapon_l", "weapon_r"]:
		_check(int(lane.stats.arms[arm].shots) > 0, "range tracks " + arm)
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_BACKSPACE
	lab._unhandled_key_input(key)
	await _frames(3)
	_check(not lab.lane and lab._desk.visible and lab.build == before, "Backspace returns with the custom rig intact")
	lab._drive.pressed.emit()
	await _frames(3)
	lab.lane.player.global_position = FiringRangeWorld.UNLINK_POS + Vector3.UP * 0.3
	lab.lane.unlink_hold = 5.0
	await _frames(3)
	_check(lab.lane.run_over, "green pad starts unlink")
	await get_tree().create_timer(1.4).timeout
	_check(not lab.lane and lab.build == before, "unlink returns to the same build")
	_check(not GameState.scene_change_requested.is_connected(lab._back), "no stale range callback")
