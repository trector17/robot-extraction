extends Node
## The Wire board in the Plaza: E reads today's Scrapline Wire again, any
## time, after the morning paper has already been read. Locked until the
## Wire is printing for the pilot (registered, first raid done).

const HubScript := preload("res://scripts/hub/hub.gd")
const FeedModule := preload("res://scripts/hub/modules/morning_feed.gd")

var failures: int = 0
var checks: int = 0


func check(cond: bool, what: String) -> void:
	checks += 1
	if cond:
		print("  PASS  ", what)
	else:
		failures += 1
		printerr("  FAIL  ", what)


func _ready() -> void:
	_run.call_deferred()


func _frames(n: int) -> void:
	for i in n:
		await get_tree().process_frame


func _run() -> void:
	print("== Wire board ==")
	GameState.save_path = "user://wb_test_save.json"
	HubState.save_path = "user://wb_test_hub.json"
	LootVault.save_path = "user://wb_test_loot.json"
	HubState.new_game()
	LootVault.new_game()
	GameState.new_game()
	Progression.reset()
	MorningFeed.today_override = "2028-03-06"
	JobBoard.today_override = "2028-03-06"
	FeedModule.show_delay = 0.0
	FeedModule.only_in_main = false
	await _test_locked()
	await _test_reread()
	MorningFeed.today_override = ""
	JobBoard.today_override = ""
	FeedModule.show_delay = 1.2
	FeedModule.only_in_main = true
	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


func _board(hub: Hub) -> Node3D:
	return hub.modules.get("wire_board")


func _interactable(board: Node3D) -> HubInteractable:
	return board.get("read_it")


func _test_locked() -> void:
	print("-- before the first raid")
	HubState.profile["created"] = true
	GameState.runs = 0
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(8)
	var board := _board(hub)
	check(board != null, "the hub loads the Wire board module")
	if board == null:
		return
	var it := _interactable(board)
	check(it != null and it.lock_text() != "", "locked for a pilot with no raid yet (%s)" % [it.lock_text() if it else ""])
	check(not hub.modules["morning_feed"].get("showing"), "and no morning paper either")
	check(board.get("status_label").text == "PRINTING SOON", "the strip says it's printing soon")
	hub.queue_free()
	await _frames(3)


func _test_reread() -> void:
	print("-- reading it again")
	GameState.runs = 3
	HubState.flags[MorningFeed.FLAG] = "2028-03-06"   # today's edition already read
	var hub: Hub = HubScript.new()
	add_child(hub)
	await _frames(8)
	var feed: Node = hub.modules["morning_feed"]
	var board := _board(hub)
	var it := _interactable(board)
	check(not feed.get("showing") and not hub.is_focused(), "already read today: no paper comes up on its own")
	check(it.lock_text() == "", "the board is open once a raid is done")
	check(board.get("status_label").text.begins_with("READ"), "strip says read, E to read again")
	check(board.find_child("WireTitle", true, false) != null and (board.find_child("WireTitle", true, false) as Label3D).text == "THE SCRAPLINE WIRE", "masthead sign on the board")
	check(board.get("board").global_position.distance_to(Vector3(17.0, 0, -22.0)) < 0.5, "it hangs on the commons notice wall (%s)" % [board.get("board").global_position])
	it.trigger()
	await _frames(4)
	check(feed.get("showing") and hub.is_focused() and hub.focus_owner == feed, "E at the board puts today's paper up")
	var paper: Node3D = feed.get("paper")
	check(paper != null and paper.get_node_or_null("Masthead") != null, "it's the same Wire sheet")
	check(String(HubState.flags.get(MorningFeed.FLAG, "")) == "2028-03-06", "reading again keeps today's flag")
	it.trigger()
	check(feed.get("showing"), "a second E press while it's up does nothing")
	var ev := InputEventKey.new()
	ev.keycode = KEY_SPACE
	ev.pressed = true
	Input.parse_input_event(ev)
	await get_tree().create_timer(1.2).timeout
	await _frames(2)
	check(not hub.is_focused() and hub.pilot.controls_enabled and not feed.get("showing"), "any key puts it down")
	it.trigger()
	await _frames(4)
	check(feed.get("showing"), "and it can be read a third time")
	hub.end_focus()
	await _frames(40)
	# A fresh day: the board shows it as unread, the morning paper still comes up first.
	MorningFeed.today_override = "2028-03-07"
	check(MorningFeed.unread() and board.get("status_label") != null, "next day: the edition is unread again")
	board.call("refresh")
	check(board.get("status_label").text.begins_with("NEW"), "strip says NEW on an unread day")
	hub.queue_free()
	await _frames(3)
