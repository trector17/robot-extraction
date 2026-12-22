extends Node3D
## Mech bay training on the Pilot Bay FIRST SHIFT board: a second column on
## the right half of that board lists the training missions (Training,
## scripts/progression/training.gd), one row per mech bay tab with its
## progress (BUILD 3/9) and ticks, and the tab to do now, so a
## new pilot sees in the world what the mech bay will teach them.
## A floor plate beside the FIRST SHIFT plate reads out the current mission,
## or turns training back on after "Skip training".
## Loads after first_run.gd (modules load in name order) and hangs its
## labels on that module's board node.

const COLOR_DONE := Color(0.45, 1.0, 0.5)
const COLOR_NOW := Color(1.0, 0.8, 0.3)
const COLOR_TODO := Color(0.55, 0.6, 0.68)
const COL_X := -0.8         # board-local x where the column starts (right half, clear of the cable in front of the board)
const ROW_STEP := 0.08
const PIX := 0.0035

var hub: Hub
var header: Label3D
var rows: Array[Label3D] = []
var plate_it: HubInteractable
var _refresh_t: float = 0.0


func setup(p_hub: Hub) -> void:
	hub = p_hub
	name = "TrainingBoard"
	var fr: Node3D = hub.module("first_run")
	if fr == null or fr.get("board") == null:
		return
	var board: Node3D = fr.get("board")
	var k: Dictionary = (fr.get_script() as Script).get_script_constant_map()
	var y: float = float(k.get("BOARD_Y", 5.76))
	var c := HubUI.CYAN
	header = BayKit.label(board, Vector3(COL_X, y + 0.5, -0.075), "", c, 26, PIX, PI, 5)
	header.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	BayKit.bx(board, Vector3(0.012, 0.86, 0.005), Vector3(COL_X + 0.07, y + 0.05, -0.072), BayKit.glow(c.darkened(0.4), 1.2))
	for i in Training.groups().size():
		var l := BayKit.label(board, Vector3(COL_X, y + 0.4 - i * ROW_STEP, -0.075), "", COLOR_TODO, 23, PIX, PI, 4)
		l.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
		rows.append(l)
	# Floor plate beside the FIRST SHIFT one.
	var read_pos: Vector3 = k.get("READ_POS", Vector3(32.06, 0, 32.1))
	var plate := Node3D.new()
	plate.position = read_pos + Vector3(-1.5, 0, 0)
	add_child(plate)
	BayKit.bb(plate, Vector3(1.2, 0.03, 0.7), Vector3(0, 0.015, 0), BayKit.diamond_plate(), Vector3.ZERO, 0.01)
	BayKit.stencil(plate, Vector3(0, 0.035, 0), "TRAINING  ^", Color(0.45, 0.9, 1.0, 0.85), 48, 0.006, Vector3(-PI / 2, PI, 0))
	plate_it = HubInteractable.make("Mech bay training", use_plate, 1.1)
	plate.add_child(plate_it)
	refresh()


func refresh() -> void:
	if header == null:
		return
	var cur := Training.current()
	var shown := Training.available_ids()
	var done_now := 0
	for id in shown:
		if Training.is_done(id):
			done_now += 1
	if Training.complete():
		header.text = "MECH BAY TRAINING  ·  DONE"
	elif Training.skipped():
		header.text = "MECH BAY TRAINING  ·  OFF"
	else:
		header.text = "MECH BAY TRAINING  %d / %d" % [done_now, shown.size()]
	var groups := Training.groups()
	var now_group := Training.group(cur) if cur != "" else ""
	var row := 0
	for g in groups:
		var avail := Training.group_available_ids(g)
		if avail.is_empty():
			continue   # locked tab: not shown until it opens (Onboarding)
		var l := rows[row]
		row += 1
		var n := avail.size()
		var d := 0
		for id in avail:
			if Training.is_done(id):
				d += 1
		var tally := ("  %d/%d" % [d, n]) if n > 1 else ""
		if d >= n:
			l.text = "[x]  " + g + tally
			l.modulate = COLOR_DONE
		elif g == now_group:
			l.text = ">>  " + g + tally + "  ·  " + Training.short(cur)
			l.modulate = COLOR_NOW
		else:
			l.text = "[ ]  " + g + tally
			l.modulate = COLOR_TODO
	# One quiet line instead of the locked tabs.
	if row < rows.size() and Training.available_ids().size() < Training.count() and not Training.skipped():
		rows[row].text = "More tabs open after your next raid"
		rows[row].modulate = COLOR_TODO.darkened(0.2)
		row += 1
	while row < rows.size():
		rows[row].text = ""
		row += 1
	if plate_it:
		plate_it.prompt = "Turn mech bay training back on" if Training.skipped() and not Training.complete() else "Mech bay training: what's next"


## Every line of the column (tests).
func board_text() -> String:
	var out: Array[String] = [header.text if header else ""]
	for l in rows:
		out.append(l.text)
	return "\n".join(out)


func use_plate() -> void:
	if Training.complete():
		hub.toast("Mech bay training done. Every tab is yours.", 5.0)
	elif Training.caught_up() and not Training.skipped():
		hub.toast("Training is caught up. More mech bay tabs open after your next raid.", 5.0)
	elif Training.skipped():
		Training.resume()
		hub.toast("Training back on. Sit in a link pod: the foreman picks up in the mech bay.", 6.0)
	else:
		var cur := Training.current()
		hub.toast("TRAINING %d/%d  %s: %s  (in the mech bay: sit in a link pod)" % [Training.shown_number(cur), Training.shown_count(), Training.title(cur), Training.todo(cur)], 7.0)
	refresh()


func _process(delta: float) -> void:
	_refresh_t -= delta
	if _refresh_t > 0.0:
		return
	_refresh_t = 0.5
	refresh()
