extends Node
## The assembled pilot's creator rules: only choices with a piece can be
## picked, the rest stay saved and show as "not yet", old saves load, and
## nothing changes for pilots built without the pieces.

const Pieces := preload("res://scripts/hub/visual/pilot_pieces.gd")
var failures := 0


func _ready() -> void:
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	print("  PASS  " if ok else "  FAIL  ", label)
	if not ok:
		failures += 1


func _run() -> void:
	HubState.save_path = "user://pilot_pieces_hub.json"
	HubState.new_game()
	_check(Pieces.available(), "all the pilot pieces are in the build")
	_check(Pieces.hoodie_available(), "the hoodie is in the build")
	# What has a piece.
	_check(Pieces.supports("body", 0) and Pieces.supports("body", 2), "Slim and Broad have pieces")
	_check(Pieces.supports("outfit", 0) and Pieces.supports("outfit", 1) and not Pieces.supports("outfit", 2), "Jacket and Hoodie have pieces, Vest does not")
	_check(Pieces.supports("hair", 7) and Pieces.supports("hair", 6) and not Pieces.supports("hair", 2), "Swept and Bald have pieces, Mohawk does not")
	_check(Pieces.supports("headset", 0) and Pieces.supports("headset", -1) and not Pieces.supports("headset", 2), "the Visor headset and no headset have pieces")
	_check(not Pieces.row_available("pants") and not Pieces.row_available("visor"), "trousers and visor colours have no pieces at all")
	# An old save with none of the new keys still builds the pilot.
	var old := Pieces.spec({})
	_check(float(old["width"]) == 0.0 and String(old["top"]) == "outfit_jacket" and bool(old["hair"]) and bool(old["headset"]), "an empty (old) profile is an Average jacket pilot")
	var odd := Pieces.spec({"body": 9, "outfit": 4, "hair": 3, "headset": 3})
	_check(float(odd["width"]) == 0.0 and String(odd["top"]) == "outfit_jacket" and bool(odd["hair"]), "unknown choices fall back to the nearest piece")

	# The creator keeps unsupported saved choices and cannot pick new ones.
	var saved := {"hair": 3, "outfit": 3, "pants": 5, "visor": 4, "accessory": 4, "facial": 1, "headset": 2, "body": 2, "created": true}
	var p := HubState.profile.duplicate()
	p.merge(saved, true)
	HubState.set_profile(p)
	var cr := PlazaPilotCreator.new()
	add_child(cr)
	cr.setup("")
	await get_tree().process_frame
	_check(int(cr.draft["hair"]) == 3 and int(cr.draft["pants"]) == 5 and int(cr.draft["visor"]) == 4, "saved choices with no piece load unchanged")
	_check(cr.value_text("hair") == "Long (not yet)" and cr.value_text("pants") == "Not yet" and cr.value_text("visor") == "Not yet", "they are labelled not yet")
	_check(cr.row_locked("pants") and cr.row_locked("visor") and not cr.row_locked("hair"), "rows with no piece are locked, others cycle")
	var hair_opts: Array = cr.options("hair")
	_check(hair_opts == [3, 6, 7], "hair offers the saved pick plus Bald and Swept")
	cr.cycle("hair", 1)
	_check(int(cr.draft["hair"]) == 6, "cycling from an unsupported pick goes to one that has a piece")
	cr.cycle("headset", 1)
	_check(int(cr.draft["headset"]) == -1, "headset cycles to none, skipping Goggles and Crown")
	cr.cycle("outfit", 1)
	_check(int(cr.draft["outfit"]) == 0, "outfit cycles to the Jacket")
	cr.cycle("outfit", 1)
	_check(int(cr.draft["outfit"]) == 1, "then the Hoodie")
	cr.cycle("outfit", 1)
	_check(int(cr.draft["outfit"]) == 0, "and wraps round to the Jacket (the old pick is only kept until you change it)")
	cr.draft["outfit"] = 3
	cr.randomize_look()
	_check(int(cr.draft["pants"]) == 5 and int(cr.draft["visor"]) == 4, "Randomize leaves rows with no piece alone")
	var ok := true
	for kind in ["hair", "outfit", "headset", "body"]:
		ok = ok and (Pieces.supports(kind, int(cr.draft[kind])) or int(cr.draft[kind]) == int(saved[kind]))
	_check(ok, "Randomize only picks choices that have a piece")
	cr.draft["hair"] = 3
	cr.draft["outfit"] = 3
	_check(cr.confirm(), "Confirm saves")
	_check(int(HubState.profile["hair"]) == 3 and int(HubState.profile["outfit"]) == 3 and int(HubState.profile["pants"]) == 5 and int(HubState.profile["visor"]) == 4, "unsupported choices stay in the saved profile")
	cr.queue_free()

	# A pilot who never registered starts on the hair the new pilot has.
	HubState.new_game()
	HubState.profile["hair"] = 0
	HubState.profile["created"] = false
	var fresh := PlazaPilotCreator.new()
	add_child(fresh)
	fresh.setup("")
	_check(int(fresh.draft["hair"]) == Pieces.HAIR_SWEPT, "an unregistered pilot starts on Swept hair")
	fresh.queue_free()
	_check(int(HubState.default_profile()["hair"]) == Pieces.HAIR_SWEPT, "new profiles default to Swept hair")
	await get_tree().process_frame
	SafeSave.remove_all(HubState.save_path)
	print("Pilot pieces: %d failure(s)" % failures)
	get_tree().quit(1 if failures else 0)
