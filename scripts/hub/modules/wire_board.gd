extends Node3D
## Hub module: the Scrapline Wire board. A pinned copy of the paper on the
## commons notice wall (south face of block E3, z -22), just right of the
## Plaza Events board and clear of every walkway. E reads today's edition
## again: the same sheet the morning feed puts up the first time you come
## in each day (scripts/hub/modules/morning_feed.gd, MorningFeed).
## A lamp over the paper glows amber while today's edition is unread and
## green once you've read it. Locked until the Wire is printing for you
## (registered pilot, first raid done), like the morning paper itself.

const BOARD_POS := Vector3(17.0, 0, -22.0)   # local +Z (the face) looks south over the Plaza
const BOARD_W := 1.3
const BOARD_Y := 0.95                        # bottom edge of the frame
const BOARD_H := 1.55
const POLL := 1.0
const COLOR_UNREAD := Color(1.0, 0.72, 0.2)
const COLOR_READ := Color(0.4, 0.9, 0.5)
const LOCKED_TEXT := "The Wire starts printing after your first raid"

var hub: Hub
var board: Node3D
var lamp_mat: StandardMaterial3D
var lamp_light: OmniLight3D
var status_label: Label3D
var read_it: HubInteractable
var _poll_t: float = 0.0


func setup(p_hub: Hub) -> void:
	hub = p_hub
	name = "WireBoard"
	_build()
	refresh()
	_register_obstacles.call_deferred()


## Crowd walkers (built by later modules) steer round the board.
func _register_obstacles() -> void:
	var crowds: Array = []
	var pl := hub.module("plaza_life") if hub else null
	if pl and pl.get("crowd") != null:
		crowds.append(pl.get("crowd"))
	var dist := hub.module("districts") if hub else null
	if dist and dist.get("crowds") != null:
		crowds.append_array(dist.get("crowds"))
	for crowd in crowds:
		crowd.add_obstacle(board.global_position + Vector3(0, 0, 0.5), BOARD_W / 2 + 0.2)


func _process(delta: float) -> void:
	_poll_t -= delta
	if _poll_t > 0.0:
		return
	_poll_t = POLL
	refresh()


func _build() -> void:
	board = Node3D.new()
	board.name = "WireBoardProp"
	board.position = BOARD_POS
	add_child(board)
	var cy := BOARD_Y + BOARD_H / 2
	var top := BOARD_Y + BOARD_H
	var steel := BayKit.steel(Color(0.32, 0.34, 0.38), 0.36)
	var wood := BayKit.painted(Color(0.3, 0.2, 0.12), 0.7)
	# Backing panel and a wooden frame, hung on the wall.
	BayKit.bx(board, Vector3(BOARD_W, BOARD_H, 0.05), Vector3(0, cy, 0.025), BayKit.painted(Color(0.06, 0.07, 0.1), 0.75))
	for y in [BOARD_Y - 0.04, top + 0.04]:
		BayKit.bx(board, Vector3(BOARD_W + 0.12, 0.08, 0.09), Vector3(0, y, 0.045), wood)
	for x in [-BOARD_W / 2 - 0.02, BOARD_W / 2 + 0.02]:
		BayKit.bx(board, Vector3(0.08, BOARD_H + 0.16, 0.09), Vector3(x, cy, 0.045), wood)
	# Header band: the masthead, in the paper's own words.
	BayKit.bx(board, Vector3(BOARD_W + 0.1, 0.34, 0.08), Vector3(0, top + 0.33, 0.04), BayKit.painted(Color(0.08, 0.09, 0.12), 0.6))
	SignKit.on_board(board, Transform3D(Basis(), Vector3(0, top + 0.33, 0.082)), Vector2(BOARD_W - 0.08, 0.28), 0.004, "THE SCRAPLINE WIRE",
		{"font_size": 72, "pixel": 0.003, "color": Color(1.0, 0.92, 0.75), "outline": 4, "name": "WireTitle"})
	# A newsprint sheet pinned up: masthead, rules and column stubs.
	var paper_mat := BayKit.painted(Color(0.87, 0.84, 0.75), 0.95)
	var pw := BOARD_W - 0.2
	var ph := BOARD_H - 0.42
	var py := cy + 0.12
	BayKit.bx(board, Vector3(pw, ph, 0.006), Vector3(0, py, 0.056), paper_mat, Vector3(0, 0, 0.015))
	var ink := Color(0.1, 0.09, 0.08)
	SignKit.on_board(board, Transform3D(Basis(Vector3.BACK, 0.015), Vector3(0, py + ph / 2 - 0.1, 0.06)), Vector2(pw - 0.1, 0.12), 0.002, "THE WIRE",
		{"font_size": 64, "pixel": 0.0022, "color": ink, "outline": 0, "name": "WireMasthead"})
	BayKit.bx(board, Vector3(pw - 0.1, 0.008, 0.002), Vector3(0, py + ph / 2 - 0.19, 0.061), BayKit.painted(ink, 1.0), Vector3(0, 0, 0.015))
	for c in 3:   # three columns of greyed-out text lines
		var cx := -pw / 2 + 0.17 + c * ((pw - 0.2) / 2.0)
		for i in 7:
			var w := 0.17 if (i + c) % 3 else 0.12
			BayKit.bx(board, Vector3(w, 0.012, 0.002), Vector3(cx - (0.17 - w) / 2, py + ph / 2 - 0.3 - i * 0.075, 0.061), BayKit.painted(Color(0.45, 0.42, 0.36), 1.0), Vector3(0, 0, 0.015))
	for sx in [-1.0, 1.0]:   # push pins
		BayKit.mi(board, BayKit.sphere(0.02), Vector3(sx * (pw / 2 - 0.05), py + ph / 2 - 0.04, 0.07), BayKit.glow(Color(1.0, 0.3, 0.25), 0.8))
	# Status strip under the paper: reads out what E does.
	BayKit.bx(board, Vector3(BOARD_W - 0.1, 0.16, 0.012), Vector3(0, BOARD_Y + 0.11, 0.06), BayKit.painted(Color(0.02, 0.05, 0.03), 0.2))
	status_label = SignKit.on_board(board, Transform3D(Basis(), Vector3(0, BOARD_Y + 0.11, 0.068)), Vector2(BOARD_W - 0.16, 0.13), 0.002, "TODAY'S EDITION",
		{"font_size": 44, "pixel": 0.002, "color": COLOR_UNREAD, "outline": 0, "name": "WireStatus"})
	# Lamp on a bracket over the header: amber while unread, green once read.
	BayKit.bx(board, Vector3(0.05, 0.05, 0.34), Vector3(0, top + 0.56, 0.2), steel)
	lamp_mat = StandardMaterial3D.new()
	lamp_mat.albedo_color = COLOR_UNREAD
	lamp_mat.emission_enabled = true
	lamp_mat.emission = COLOR_UNREAD
	lamp_mat.emission_energy_multiplier = 2.0
	BayKit.mi(board, BayKit.sphere(0.06), Vector3(0, top + 0.56, 0.4), lamp_mat)
	lamp_light = Hub.light(board, Vector3(0, top + 0.5, 0.9), COLOR_UNREAD, 0.8, 3.5)
	# E reads it.
	read_it = HubInteractable.make("Read today's Scrapline Wire", read_paper, 1.8)
	read_it.position = Vector3(0, 1.0, 1.1)
	read_it.locked_reason = func() -> String: return "" if MorningFeed.available() else LOCKED_TEXT
	board.add_child(read_it)


## The lamp and strip follow whether today's edition has been read.
func refresh() -> void:
	if board == null:
		return
	var col := COLOR_UNREAD
	var text := "TODAY'S EDITION"
	if not MorningFeed.available():
		col = Color(0.5, 0.52, 0.56)
		text = "PRINTING SOON"
	elif MorningFeed.unread():
		text = "NEW  -  E TO READ"
	else:
		col = COLOR_READ
		text = "READ  -  E TO READ AGAIN"
	lamp_mat.albedo_color = col
	lamp_mat.emission = col
	lamp_light.light_color = col
	status_label.text = text
	status_label.modulate = col


## E at the board: today's paper comes up in front of you.
func read_paper() -> void:
	var feed := hub.module("morning_feed") if hub else null
	if feed == null or not feed.has_method("reread"):
		return
	if not bool(feed.call("reread")):
		hub.toast("Put down what you're holding first.", 2.5)
	refresh()
