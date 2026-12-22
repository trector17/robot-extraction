extends Node3D
## Hub module (C101): scheduled hub events, shown in the world.
##   - the PLAZA EVENTS board on the commons notice wall (north-east corner
##     of the Plaza, beside the Ring Road mouth; districts.gd builds the
##     wall), clear of the walk from the home pipe to the streets: hub clock, today's lineup
##     (one row per event: window on the hub clock, venue, what it offers, a
##     live lamp and a real-time countdown), a Fight Night poster on its post
##     and a PA horn on top
##   - a sandwich board outside each venue while its event is still to come
##     today or running (Ring gate, Gearhead's, the Quartermaster, the Lucky
##     Bolt door)
##   - PA calls when an event is about to start and when it opens
##   - Fight Night packs the Ring stands (arena.set_packed); a flash sale
##     re-prices Gearhead's shelf tags (broker.refresh_prices) and an open
##     Quartermaster menu (vendors.on_qm_sale_changed)
## The schedule and effects are HubEvents (scripts/hub/hub_events.gd).

## Against the commons notice wall (the south face of the block east of
## Ring Road, z -22), out of the walking path. Its back nearly touches the
## wall; its face looks south over the Plaza.
const BOARD_POS := Vector3(14.0, 0, -21.6)
const BOARD_YAW := 0.0            # local +Z (the face) looks south, into the Plaza
const BOARD_W := 3.3
const BOARD_H := 2.2
const BOARD_Y := 0.95             # bottom edge of the board
const ROWS := 4
const POLL := 1.0
const SOON_SECS := 150.0          # PA "starting soon" call (one hub hour at the default clock)
const PA_SECONDS := 7.0

## Sandwich boards outside the venues: event id -> [position, yaw]. They
## follow the venues out to the end of their streets (Hub.ZONES / MODULE_SHIFT).
const STANDS := {
	"fight_night": [Vector3(-4.6, 0, -81.8), 0.0],        # Ring forecourt, by the gate
	"gearhead_sale": [Vector3(75.4, 0, -19.6), -1.15],    # Vendor Row, outside Gearhead's
	"qm_sale": [Vector3(92.0, 0, -15.8), -1.95],          # Vendor Row, outside the Quartermaster
	"happy_hour": [Vector3(-72.7, 0, -9.4), PI / 2],      # casino forecourt, by the Lucky Bolt door
}

var hub: Hub
var board: Node3D
var clock_label: Label3D
var title_label: Label3D
var rows: Array = []              # [{root, swatch, lamp, label}]
var stands: Dictionary = {}       # event id -> {root, label, strip}
var horn: Node3D
var live_ids: Array = []          # event ids running at the last poll
var said: Array[String] = []      # PA lines spoken this visit (tests)
var _announced: Dictionary = {}
var _poll_t: float = 0.0
var _first: bool = true


func setup(p_hub: Hub) -> void:
	hub = p_hub
	name = "EventBoard"
	_build_board()
	for id in STANDS:
		_build_stand(String(id))
	refresh()
	_register_obstacles.call_deferred()


## Crowd walkers (built by later modules) steer round the board and stands.
func _register_obstacles() -> void:
	var crowds: Array = []
	var pl := hub.module("plaza_life") if hub else null
	if pl and pl.get("crowd") != null:
		crowds.append(pl.get("crowd"))
	var dist := hub.module("districts") if hub else null
	if dist and dist.get("crowds") != null:
		crowds.append_array(dist.get("crowds"))
	for crowd in crowds:
		crowd.add_obstacle(board.global_position, BOARD_W / 2 + 0.4)
		for id in stands:
			crowd.add_obstacle((stands[id]["root"] as Node3D).global_position, 0.7)


func _process(delta: float) -> void:
	_poll_t -= delta
	if _poll_t > 0.0:
		return
	_poll_t = POLL
	refresh()


## Re-reads the schedule: board text, stands, venue effects, PA calls.
func refresh(t: float = -1.0) -> void:
	if t < 0.0:
		t = HubEvents.now()
	var on := HubEvents.enabled
	board.visible = on
	_update_board(t)
	_update_stands(t)
	var now_live: Array = []
	for ev in HubEvents.active(t):
		now_live.append(String(ev["id"]))
	if now_live != live_ids:
		_apply_effects(now_live)
		live_ids = now_live
	_pa(t)


func _apply_effects(now_live: Array) -> void:
	var arena: Node = hub.module("arena")
	if arena and arena.has_method("set_packed"):
		arena.call("set_packed", now_live.has("fight_night"))
	var vend: Node = hub.module("vendors")
	var broker: Variant = vend.get("broker") if vend else null
	if broker is Node and (broker as Node).has_method("refresh_prices") and now_live.has("gearhead_sale") != live_ids.has("gearhead_sale"):
		(broker as Node).call("refresh_prices")
	if vend and vend.has_method("on_qm_sale_changed") and now_live.has("qm_sale") != live_ids.has("qm_sale"):
		vend.call("on_qm_sale_changed")


# --------------------------------------------------------------------- PA
func _pa(t: float) -> void:
	if not HubEvents.enabled or hub.pilot == null:
		return
	if Onboarding.stage() < 1:   # a new pilot's first visit stays quiet: no Ring or sale announcements until the first raid is done
		return
	var lines: Array[String] = []
	var d := HubEvents.day_index(t)
	for ev in HubEvents.schedule(d) + HubEvents.schedule(d + 1):
		var key := "%s:%d" % [ev["id"], int(ev["day"])]
		var to_start := HubEvents.secs_to_start(ev, t)
		var left := HubEvents.secs_left(ev, t)
		if to_start <= 0.0 and left > 0.0:
			if _announced.get(key, "") != "open":
				_announced[key] = "open"
				lines.append("%s is ON at %s! %s. %s left." % [String(ev["title"]).capitalize(), _venue(ev), HubEvents.blurb(ev), HubEvents.mmss(left)])
		elif to_start > 0.0 and to_start <= SOON_SECS and not _announced.has(key) and not _first:
			_announced[key] = "soon"
			lines.append("%s at %s starts in %s. %s." % [String(ev["title"]).capitalize(), _venue(ev), HubEvents.mmss(to_start), HubEvents.blurb(ev)])
	_first = false
	if lines.is_empty():
		return
	var text := "  ".join(lines)
	said.append(text)
	hub.toast("[PA] " + text, PA_SECONDS)
	if horn and hub.pilot.global_position.distance_to(horn.global_position) < 24.0:
		HubFX.say(horn, "PA: " + text, PA_SECONDS, 0.5, Color(1.0, 0.92, 0.7))


const PA_VENUES := {"THE RING": "the Ring", "GEARHEAD'S": "Gearhead's", "QUARTERMASTER": "the Quartermaster", "LUCKY BOLT": "the Lucky Bolt"}


static func _venue(ev: Dictionary) -> String:
	var v := String(ev["venue"])
	return String(PA_VENUES.get(v, v.capitalize()))


# ------------------------------------------------------------------ board
func _build_board() -> void:
	board = Node3D.new()
	board.name = "PlazaEventsBoard"
	board.position = BOARD_POS
	board.rotation.y = BOARD_YAW
	add_child(board)
	var cy := BOARD_Y + BOARD_H / 2
	var top := BOARD_Y + BOARD_H
	var steel := BayKit.steel(Color(0.32, 0.34, 0.38), 0.36)
	var concrete := BayKit.painted(Color(0.42, 0.41, 0.39), 0.95)
	# Two I-section posts on concrete footings, bolted base plates.
	for sx in [-1.0, 1.0]:
		var x: float = sx * (BOARD_W / 2 + 0.12)
		BayKit.bb(board, Vector3(0.42, 0.22, 0.42), Vector3(x, 0.11, 0), concrete, Vector3.ZERO, 0.03)
		BayKit.bb(board, Vector3(0.3, 0.03, 0.3), Vector3(x, 0.235, 0), steel)
		BayKit.rivets(board, [Vector3(x - 0.11, 0.25, -0.11), Vector3(x + 0.11, 0.25, -0.11), Vector3(x - 0.11, 0.25, 0.11), Vector3(x + 0.11, 0.25, 0.11)], 0.022, BayKit.chrome(), Vector3.UP)
		BayKit.bx(board, Vector3(0.14, top + 0.35, 0.03), Vector3(x, (top + 0.35) / 2 + 0.25, -0.05), steel)
		BayKit.bx(board, Vector3(0.14, top + 0.35, 0.03), Vector3(x, (top + 0.35) / 2 + 0.25, 0.05), steel)
		BayKit.bx(board, Vector3(0.03, top + 0.35, 0.1), Vector3(x, (top + 0.35) / 2 + 0.25, 0), steel)
	# Backing panel (solid), steel frame, rivets.
	BayKit.solid(board, Vector3(BOARD_W, BOARD_H, 0.12), Vector3(0, cy, 0), BayKit.painted(Color(0.05, 0.06, 0.09), 0.75), 0.02)
	BayKit.blocker(board, Vector3(BOARD_W + 0.6, 1.0, 0.5), Vector3(0, 0.5, 0))   # walk-into guard under the panel
	var frame_m := BayKit.steel(Color(0.5, 0.42, 0.3), 0.3)
	for y in [BOARD_Y - 0.04, top + 0.04]:
		BayKit.bb(board, Vector3(BOARD_W + 0.16, 0.08, 0.16), Vector3(0, y, 0.03), frame_m, Vector3.ZERO, 0.02)
	for x in [-BOARD_W / 2 - 0.04, BOARD_W / 2 + 0.04]:
		BayKit.bb(board, Vector3(0.08, BOARD_H + 0.16, 0.16), Vector3(x, cy, 0.03), frame_m, Vector3.ZERO, 0.02)
	var pts: Array = []
	for x in [-BOARD_W / 2 - 0.04, BOARD_W / 2 + 0.04]:
		for y in [BOARD_Y - 0.04, top + 0.04, cy]:
			pts.append(Vector3(x, y, 0.115))
	BayKit.rivets(board, pts, 0.025, BayKit.chrome(), Vector3.BACK)
	# Header band (red enamel), hood with a lamp strip.
	BayKit.bx(board, Vector3(BOARD_W - 0.1, 0.44, 0.02), Vector3(0, top - 0.27, 0.07), BayKit.painted(Color(0.45, 0.06, 0.05), 0.4))
	BayKit.bx(board, Vector3(BOARD_W - 0.1, 0.025, 0.025), Vector3(0, top - 0.5, 0.08), BayKit.glow(Color(1.0, 0.75, 0.3), 2.0))
	BayKit.bb(board, Vector3(BOARD_W + 0.4, 0.07, 0.55), Vector3(0, top + 0.2, 0.22), BayKit.painted(Color(0.18, 0.2, 0.24)), Vector3(-0.15, 0, 0), 0.02)
	BayKit.bx(board, Vector3(BOARD_W - 0.2, 0.03, 0.04), Vector3(0, top + 0.14, 0.42), BayKit.glow(Color(1.0, 0.92, 0.75), 2.2))
	Hub.light(board, Vector3(0, top + 0.3, 1.2), Color(1.0, 0.9, 0.78), 1.2, 5.0)
	title_label = _text(board, "PLAZA EVENTS  -  TODAY", Vector3(-0.42, top - 0.27, 0.02), Vector2(2.25, 0.34), Color(1.0, 0.95, 0.85), 96, "EvTitle")
	# Clock window (a small LCD inset).
	BayKit.bx(board, Vector3(0.86, 0.32, 0.03), Vector3(1.12, top - 0.27, 0.085), BayKit.painted(Color(0.02, 0.05, 0.03), 0.2))
	clock_label = _text(board, "HUB 00:00", Vector3(1.12, top - 0.27, 0.04), Vector2(0.8, 0.28), Color(0.45, 1.0, 0.55), 64, "EvClock")
	# Rows.
	for i in ROWS:
		var y := top - 0.74 - float(i) * 0.4
		var r := {}
		r["swatch"] = BayKit.bx(board, Vector3(0.08, 0.32, 0.02), Vector3(-BOARD_W / 2 + 0.12, y, 0.07), BayKit.glow(Color.WHITE, 0.8))
		var lamp := BayKit.mi(board, BayKit.sphere(0.055), Vector3(BOARD_W / 2 - 0.14, y, 0.1), BayKit.glow(Color(0.2, 0.2, 0.2), 0.3))
		BayKit.mi(board, BayKit.torus(0.05, 0.075), Vector3(BOARD_W / 2 - 0.14, y, 0.075), BayKit.chrome(), Vector3(PI / 2, 0, 0))
		r["lamp"] = lamp
		r["label"] = _text(board, " ", Vector3(-0.02, y, 0.02), Vector2(BOARD_W - 0.5, 0.36), Color.WHITE, 44, "EvRow%d" % i)
		if i < ROWS - 1:
			BayKit.bx(board, Vector3(BOARD_W - 0.3, 0.01, 0.01), Vector3(0, y - 0.2, 0.065), BayKit.painted(Color(0.2, 0.22, 0.26)))
		rows.append(r)
	_build_poster()
	_build_horn(top)


## A pasted paper poster down the left post: the Fight Night bill.
func _build_poster() -> void:
	var x := -BOARD_W / 2 - 0.12
	var p := Node3D.new()
	p.name = "FightNightPoster"
	p.position = Vector3(x, 0.3, 0.085)
	board.add_child(p)
	var paper := BayKit.painted(Color(0.92, 0.84, 0.62), 0.95)
	BayKit.bx(p, Vector3(0.5, 0.72, 0.006), Vector3(0, 0.36, 0), paper, Vector3(0, 0, 0.03))
	BayKit.bx(p, Vector3(0.44, 0.2, 0.004), Vector3(0, 0.58, 0.005), BayKit.painted(HubEvents.color("fight_night").darkened(0.15), 0.8), Vector3(0, 0, 0.03))
	SignKit.on_board(p, Transform3D(Basis(Vector3.BACK, 0.03), Vector3(0, 0.58, 0.004)), Vector2(0.42, 0.18), 0.004, "FIGHT\nNIGHT",
		{"font_size": 64, "pixel": 0.0025, "color": Color(1.0, 0.95, 0.6), "outline": 4, "name": "PosterHead"})
	SignKit.on_board(p, Transform3D(Basis(Vector3.BACK, 0.03), Vector3(0, 0.27, 0.004)), Vector2(0.44, 0.36), 0.004, "THE RING\nPURSES x%s\nNO HOUSE CUT\nWATCH THE BOARD" % _num(float(HubEvents.def("fight_night").get("purse_mult", 1.5))),
		{"font_size": 40, "pixel": 0.0025, "color": Color(0.15, 0.08, 0.06), "outline": 0, "name": "PosterBody"})
	# Tape corners.
	for c in [Vector3(-0.23, 0.7, 0.004), Vector3(0.23, 0.7, 0.004), Vector3(-0.23, 0.02, 0.004), Vector3(0.23, 0.02, 0.004)]:
		BayKit.bx(p, Vector3(0.09, 0.03, 0.003), c, BayKit.painted(Color(0.85, 0.82, 0.7, 1.0), 0.6), Vector3(0, 0, 0.7 if c.x < 0 else -0.7))


static func _num(f: float) -> String:
	return str(int(f)) if is_equal_approx(f, round(f)) else "%.1f" % f


## PA horn speaker on a bracket over the right post, with its cable.
func _build_horn(top: float) -> void:
	horn = Node3D.new()
	horn.name = "PAHorn"
	horn.position = Vector3(BOARD_W / 2 + 0.12, top + 0.5, 0.0)
	board.add_child(horn)
	var paint := BayKit.painted(Color(0.78, 0.74, 0.62), 0.45)
	BayKit.bx(horn, Vector3(0.05, 0.05, 0.3), Vector3(0, 0, 0.1), BayKit.steel())
	BayKit.mi(horn, BayKit.cyl(0.07, 0.07, 0.16, 12), Vector3(0, 0.05, 0.2), paint, Vector3(PI / 2 + 0.25, 0, 0))
	BayKit.mi(horn, BayKit.cyl(0.2, 0.06, 0.32, 18), Vector3(0, 0.0, 0.42), paint, Vector3(PI / 2 + 0.25, 0, 0))
	BayKit.mi(horn, BayKit.cyl(0.17, 0.17, 0.01, 18), Vector3(0, -0.04, 0.575), BayKit.rubber(), Vector3(PI / 2 + 0.25, 0, 0))
	BayKit.cable(board, horn.position + Vector3(0, -0.02, 0.05), Vector3(BOARD_W / 2 + 0.12, top - 0.2, -0.08), 0.12, 0.012, BayKit.rubber())


func _update_board(t: float) -> void:
	clock_label.text = "HUB %s" % HubEvents.clock_text(t)
	var d := HubEvents.day_index(t)
	var evs: Array = HubEvents.schedule(d).duplicate()
	if evs.size() < ROWS:   # fill spare rows with tomorrow's first events
		for ev in HubEvents.schedule(d + 1):
			if evs.size() >= ROWS:
				break
			evs.append(ev)
	for i in ROWS:
		var r: Dictionary = rows[i]
		var l: Label3D = r["label"]
		if i >= evs.size():
			_set_text(l, " ")
			(r["swatch"] as Node3D).visible = false
			(r["lamp"] as MeshInstance3D).material_override = BayKit.glow(Color(0.15, 0.15, 0.15), 0.2)
			continue
		var ev: Dictionary = evs[i]
		var id := String(ev["id"])
		var col := HubEvents.color(id)
		var st := HubEvents.status(ev, t)
		var live := st.begins_with("NOW")
		var done := st == "done"
		var when := HubEvents.window_text(ev) + ("  TOMORROW" if int(ev["day"]) != d else "")
		_set_text(l, "%s   %s  -  %s   [%s]\n%s" % [when, ev["title"], ev["venue"], st.to_upper(), HubEvents.blurb(ev)])
		l.modulate = col.lerp(Color.WHITE, 0.35) if not done else Color(0.45, 0.45, 0.48)
		(r["swatch"] as Node3D).visible = true
		(r["swatch"] as MeshInstance3D).material_override = BayKit.glow(col, 1.6 if live else 0.5)
		(r["lamp"] as MeshInstance3D).material_override = BayKit.glow(col if live else Color(0.18, 0.18, 0.18), 3.0 if live else 0.3)
	# One type size for every row (the smallest fit), so the list reads evenly.
	var fs := 999
	for r in rows:
		var l: Label3D = r["label"]
		if l.text.strip_edges() != "":
			fs = mini(fs, l.font_size)
	for r in rows:
		(r["label"] as Label3D).font_size = mini(fs, (r["label"] as Label3D).font_size)


# ---------------------------------------------------------------- stands
## A wooden sandwich board with a chalk face on both sides and a lamp strip.
func _build_stand(id: String) -> void:
	var root := Node3D.new()
	root.name = "EventStand_" + id
	root.position = STANDS[id][0]
	root.rotation.y = float(STANDS[id][1])
	add_child(root)
	var wood := BayKit.painted(Color(0.4, 0.26, 0.15), 0.8)
	var chalk := BayKit.painted(Color(0.07, 0.09, 0.08), 0.95)
	var col := HubEvents.color(id)
	var tilt := 0.24
	var label: Label3D
	for side in [1.0, -1.0]:
		var panel := Node3D.new()
		panel.position = Vector3(0, 1.08, 0)
		panel.rotation = Vector3(-tilt, 0.0 if side > 0 else PI, 0)  # bottoms splay out
		root.add_child(panel)
		# Hanging from the hinge: the panel's centre is 0.52 m down its face.
		BayKit.bx(panel, Vector3(0.7, 1.04, 0.025), Vector3(0, -0.53, 0), chalk)
		for x in [-0.36, 0.36]:
			BayKit.bb(panel, Vector3(0.05, 1.1, 0.05), Vector3(x, -0.55, 0), wood, Vector3.ZERO, 0.01)
		for y in [-0.02, -1.06]:
			BayKit.bb(panel, Vector3(0.77, 0.05, 0.05), Vector3(0, y, 0), wood, Vector3.ZERO, 0.01)
		BayKit.bx(panel, Vector3(0.6, 0.12, 0.01), Vector3(0, -0.14, 0.02), BayKit.painted(col.darkened(0.2), 0.5))
		var head := SignKit.on_board(panel, Transform3D(Basis(), Vector3(0, -0.14, 0.0)), Vector2(0.58, 0.11), 0.04, String(HubEvents.def(id).get("title", id)),
			{"font_size": 64, "pixel": 0.002, "color": Color(1, 1, 1), "outline": 4, "name": "StandHead"})
		head.set_meta("event", id)
		var l := SignKit.on_board(panel, Transform3D(Basis(), Vector3(0, -0.6, 0.0)), Vector2(0.62, 0.72), 0.025, " ",
			{"font_size": 48, "pixel": 0.002, "color": col.lerp(Color.WHITE, 0.4), "outline": 3, "name": "StandText"})
		if side > 0:
			label = l
		else:
			label.set_meta("twin", l)
	# Hinge rod, a lamp strip over the front face, and a stop chain.
	BayKit.mi(root, BayKit.cyl(0.02, 0.02, 0.8, 8), Vector3(0, 1.08, 0), BayKit.steel(), Vector3(0, 0, PI / 2))
	var strip := BayKit.bx(root, Vector3(0.6, 0.03, 0.03), Vector3(0, 1.12, 0.03), BayKit.glow(col, 0.5))
	BayKit.cable(root, Vector3(-0.3, 0.45, 0.14), Vector3(-0.3, 0.45, -0.14), 0.05, 0.006, BayKit.steel())
	stands[id] = {"root": root, "label": label, "strip": strip}


func _update_stands(t: float) -> void:
	var d := HubEvents.day_index(t)
	for id in stands:
		var s: Dictionary = stands[id]
		var ev: Dictionary = {}
		for e in HubEvents.schedule(d):
			if String(e["id"]) == id and HubEvents.secs_left(e, t) > 0.0:
				ev = e
				break
		var root: Node3D = s["root"]
		root.visible = HubEvents.enabled and not ev.is_empty()
		if not root.visible:
			continue
		var live := HubEvents.secs_to_start(ev, t) <= 0.0
		var txt := ""
		if live:
			txt = "ON NOW\n%s LEFT\n%s" % [HubEvents.mmss(HubEvents.secs_left(ev, t)), _wrap(HubEvents.blurb(ev))]
		else:
			txt = "TODAY %s\nOPENS IN %s\n%s" % [HubEvents.window_text(ev), HubEvents.mmss(HubEvents.secs_to_start(ev, t)), _wrap(HubEvents.blurb(ev))]
		var l: Label3D = s["label"]
		_set_text(l, txt)
		if l.has_meta("twin"):
			_set_text(l.get_meta("twin"), txt)
		var col := HubEvents.color(String(id))
		(s["strip"] as MeshInstance3D).material_override = BayKit.glow(col, 3.0 if live else 0.4)


## Breaks a blurb into short chalk lines (about 18 characters).
static func _wrap(s: String, width: int = 18) -> String:
	var out: Array[String] = []
	var line := ""
	for w in s.split(" "):
		if line != "" and line.length() + 1 + w.length() > width:
			out.append(line)
			line = w
		else:
			line = w if line == "" else line + " " + w
	if line != "":
		out.append(line)
	return "\n".join(out)


# ------------------------------------------------------------------ text
func _text(parent: Node3D, t: String, pos: Vector3, size: Vector2, col: Color, fsize: int, nm: String) -> Label3D:
	var l := SignKit.on_board(parent, Transform3D(Basis(), pos), size, 0.12, t,
		{"font_size": fsize, "pixel": 0.004, "color": col, "outline": 6, "name": nm})
	l.set_meta("max_font", fsize)
	return l


## New text on a SignKit label, shrunk again to fit its board.
static func _set_text(l: Label3D, t: String) -> void:
	l.text = t
	var b: Vector2 = l.get_meta("sign_board", Vector2(1, 1))
	var mx := int(l.get_meta("max_font", 48))
	l.font_size = SignKit.fit_size(t, b.x * SignKit.MARGIN, b.y * SignKit.MARGIN, mx, l.pixel_size)
