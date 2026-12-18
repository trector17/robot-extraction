extends Node
## C39: drags one arm row onto the other with REAL mouse events pushed
## through the viewport (press, motion steps, release), the way a player
## does it, and checks the two weapons trade places. Also checks the stash
## card -> slot row drag still works the same way, and that a plain click on
## an arm row still only selects it.
##
## Note for scripted playtests: a drag only starts once the motion events'
## `relative` adds up past the drag threshold. A driver that sends motion
## with relative = 0 never starts a drag, for arm rows and stash cards alike.
##
## Run headless:  godot --headless --path . res://tests/arm_drag_test.tscn

const GarageScript := preload("res://scripts/garage/garage.gd")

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


func _spare(part_type: String) -> String:
	for inst in GameState.inventory:
		var u := String(inst["uid"])
		if not GameState.is_equipped(u) and String(PartDB.get_part(String(inst["id"])).get("slot", "")) == part_type:
			return u
	return ""


## Canvas (UI) coordinates -> window pixels. push_input takes window pixels
## and undoes the canvas_items stretch itself, like a real mouse.
func _win(p: Vector2) -> Vector2:
	return get_viewport().get_final_transform() * p


func _button(p_pos: Vector2, pressed: bool) -> void:
	var pos := _win(p_pos)
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = pressed
	e.button_mask = MOUSE_BUTTON_MASK_LEFT if pressed else 0
	e.position = pos
	e.global_position = pos
	get_viewport().push_input(e)


func _motion(p_from: Vector2, p_to: Vector2) -> void:
	var from := _win(p_from)
	var to := _win(p_to)
	var e := InputEventMouseMotion.new()
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	e.position = to
	e.global_position = to
	e.relative = to - from  # the viewport only starts a drag once these add up past ~10 px
	get_viewport().push_input(e)


## Press at `a`, move to `b` in `steps` motion events, release at `b`.
func drag(a: Vector2, b: Vector2, steps: int = 12) -> void:
	_button(a, true)
	await _frames(2)
	var last := a
	for i in range(1, steps + 1):
		var p := a.lerp(b, float(i) / steps)
		_motion(last, p)
		last = p
		await _frames(1)
	_button(b, false)
	await _frames(3)


## Hooks for tests/c39_arm_drag_shots.gd (screenshots around the drag).
func _before_arm_drag(_garage: Node) -> void:
	pass


func _after_arm_drag(_garage: Node) -> void:
	pass


func _center(c: Control) -> Vector2:
	return c.get_global_rect().get_center()


func _run() -> void:
	print("== Arm drag test (C39) ==")
	GameState.save_path = "user://arm_drag_test_save.json"
	GameState.new_game()
	# A few spare weapons the starting bay can fit (a short stash keeps the cards on screen).
	var added := 0
	for id in PartDB.parts:
		var d: Dictionary = PartDB.get_part(String(id))
		if added < 4 and String(d.get("slot", "")) == "weapon" and not bool(d.get("junk", false)) \
				and HomeBase.tier_block_reason(int(d.get("tier", 0))) == "":
			GameState.add_part(String(id), 0.6)
			added += 1
	GameState.scrap = 5000
	# The playtest harness size (close to a 1366x768 laptop): the stretch
	# transform is not identity, so the window-pixel conversion is exercised.
	get_window().size = Vector2i(1280, 720)

	var garage: Node = GarageScript.new()
	add_child(garage)
	await _frames(6)

	var lrow: Control = garage.slot_rows["weapon_l"]
	var rrow: Control = garage.slot_rows["weapon_r"]
	# Two different weapons on the two arms.
	for arm in ["weapon_l", "weapon_r"]:
		if String(GameState.equipped.get(arm, "")) == "":
			garage.equip_part(_spare("weapon"), arm)
	var left := String(GameState.equipped["weapon_l"])
	var right := String(GameState.equipped["weapon_r"])
	if left == right or right == "":
		garage.equip_part(_spare("weapon"), "weapon_r")
		right = String(GameState.equipped["weapon_r"])
	await _frames(2)
	check(left != "" and right != "" and left != right, "both arms carry different weapons")
	check(lrow.is_visible_in_tree() and rrow.is_visible_in_tree(), "both arm rows are on screen")

	# A plain click on an arm row only selects it (nothing moves).
	_button(_center(lrow), true)
	await _frames(1)
	_button(_center(lrow), false)
	await _frames(2)
	check(garage.selected_slot == "weapon_l", "clicking the left-arm row selects it")
	check(String(GameState.equipped["weapon_l"]) == left and String(GameState.equipped["weapon_r"]) == right, "a click alone doesn't swap")

	# Left arm row -> right arm row.
	await _before_arm_drag(garage)
	await drag(_center(lrow), _center(rrow))
	await _after_arm_drag(garage)
	check(String(GameState.equipped["weapon_l"]) == right and String(GameState.equipped["weapon_r"]) == left, "dragging the left arm onto the right arm swaps the weapons")
	check(String(garage.message_label.text).begins_with("Swapped arms"), "the swap is reported in the message bar")

	# And back: right arm row -> left arm row, off-centre start and drop.
	var a := rrow.get_global_rect().position + Vector2(40, 12)
	var b := lrow.get_global_rect().end - Vector2(60, 10)
	await drag(a, b)
	check(String(GameState.equipped["weapon_l"]) == left and String(GameState.equipped["weapon_r"]) == right, "dragging the right arm back onto the left arm swaps them back")

	# Dropping an arm on a non-arm row does nothing.
	await drag(_center(lrow), _center(garage.slot_rows["core"] as Control))
	check(String(GameState.equipped["weapon_l"]) == left and String(GameState.equipped["weapon_r"]) == right, "dropping an arm on the core row changes nothing")

	# Same gesture from a stash card onto an arm row fits that weapon.
	var stash: Node = garage.stash_panel
	var card: Control = null
	var vp := get_viewport().get_visible_rect()
	for u in stash.call("visible_uids"):
		var c: Control = (stash.get("cards") as Dictionary).get(u)
		if c and not GameState.is_equipped(String(u)) and String(PartDB.get_part(String(GameState.get_instance(String(u)).get("id", ""))).get("slot", "")) == "weapon" \
				and HomeBase.tier_block_reason(int(PartDB.get_part(String(GameState.get_instance(String(u)).get("id", ""))).get("tier", 0))) == "" \
				and c.is_visible_in_tree():
			card = c
			break
	check(card != null, "a spare, usable weapon card is on screen")
	if card:
		var cu := String(card.get("uid"))
		# The merged stash lists more above the weapons: scroll the card into view.
		var sc: Node = card.get_parent()
		while sc != null and not (sc is ScrollContainer):
			sc = sc.get_parent()
		if sc:
			(sc as ScrollContainer).ensure_control_visible(card)
			await _frames(3)
		check(_unclipped(card) and vp.has_point(_center(card)), "the card is scrolled into view")
		await drag(_center(card), _center(rrow))
		check(String(GameState.equipped["weapon_r"]) == cu, "dragging a stash weapon card onto the right arm fits it")

	# The Swap button's tooltip still promises the drag.
	check(String(garage.swap_button.tooltip_text).contains("drag one arm onto the other"), "Swap button tooltip mentions the drag")

	print("== %d checks, %d failures ==" % [checks, failures])
	get_tree().quit(1 if failures > 0 else 0)


## True if the card's centre is inside its scroll view (not scrolled out of
## sight, where clicks land on the panel behind it).
func _unclipped(c: Control) -> bool:
	var n: Node = c.get_parent()
	while n != null:
		if n is ScrollContainer:
			return (n as Control).get_global_rect().has_point(_center(c))
		n = n.get_parent()
	return true
