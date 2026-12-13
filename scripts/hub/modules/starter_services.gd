extends Node3D
## Hub module (C24): PILOT SERVICES, public copies of the three Base props
## for pilots without a home base (the Base is sealed until you buy a lot).
## They stand on the Base's outer east wall in the lane outside the Pilot
## Bay roller door (x 14.2, z 21..33), so a starter sees them as soon as
## they look out of the door. Everything is in the world:
##   - a public WANTED board (the nemesis board, scaled down) under a
##     "PUBLIC NOTICE" header, lit by a hooded lamp: E reads it.
##   - a public MIRROR in a brushed-steel frame: E opens the pilot creator
##     (Change your look, or the Registry if you skipped it).
##   - a public NEURAL LINK kiosk: E opens the Pilot screen (level, perks,
##     daily challenges); its screen shows level and unspent perk points.
## Home owners already have all three in their Base, so the module builds
## nothing for them. North of here (z 15.6..19.3) are the Plaza directory
## board and floor guide lines (wayfinding.gd); keep clear of them.

const WALL_X := 14.2                       # outer face of the Base east wall
const WANTED_Z := 23.2
const WANTED_SCALE := 0.55
const MIRROR_Z := 28.0
const TERMINAL_Z := 31.3
const HEADER_Z := 29.65                    # PILOT SERVICES header over mirror + kiosk
const WantedBoardScript := preload("res://scripts/nemesis/wanted_board.gd")

var hub: Hub
var root: Node3D
var wanted: Node3D                         # the scaled nemesis board
var mirror: Node3D
var terminal: Node3D
var screen_label: Label3D
var signs: Array[Label3D] = []
var _mirror_mat: StandardMaterial3D
var _t: float = 0.0


func setup(p_hub: Hub) -> void:
	hub = p_hub
	if HomeBase.is_unlocked():
		set_process(false)
		return
	root = Node3D.new()
	root.name = "PilotServices"
	add_child(root)
	_build_wanted()
	_build_mirror()
	_build_terminal()
	_build_header()


## A wall-mounted prop node at depth z along the Base's outer east wall:
## local +Z looks east (into the lane), local +X points north.
func _wall_node(nm: String, z: float) -> Node3D:
	var n := Node3D.new()
	n.name = nm
	n.position = Vector3(WALL_X, 0, z)
	n.rotation.y = PI / 2
	root.add_child(n)
	return n


## pos: centre of the board the text sits on; depth: that board's thickness.
func _sign(parent: Node3D, text: String, pos: Vector3, size: Vector2, depth: float, col: Color, fsize: int, nm: String) -> Label3D:
	var l := SignKit.on_board(parent, Transform3D(Basis(), pos), size, depth, text,
		{"font_size": fsize, "pixel": 0.004, "color": col, "outline": 6, "name": nm})
	signs.append(l)
	return l


# ------------------------------------------------------------ wanted board
func _build_wanted() -> void:
	var n := _wall_node("PublicWanted", WANTED_Z)
	var s := WANTED_SCALE
	var w := 7.6 * s
	# Steel mounting channels each side, chrome bolts, a painted header plate.
	var steel := BayKit.steel(Color(0.3, 0.32, 0.35), 0.35)
	for x in [-w / 2 - 0.12, w / 2 + 0.12]:
		BayKit.bb(n, Vector3(0.14, 3.0, 0.16), Vector3(x, 1.55, 0.08), steel, Vector3.ZERO, 0.02)
		BayKit.rivets(n, [Vector3(x, 0.4, 0.17), Vector3(x, 1.55, 0.17), Vector3(x, 2.7, 0.17)], 0.03, BayKit.chrome(), Vector3.BACK)
	var plate_y := 2.98
	BayKit.bb(n, Vector3(w + 0.2, 0.36, 0.1), Vector3(0, plate_y, 0.05), BayKit.painted(Color(0.42, 0.08, 0.06), 0.6), Vector3.ZERO, 0.02)
	BayKit.bx(n, Vector3(w + 0.2, 0.03, 0.12), Vector3(0, plate_y - 0.2, 0.06), BayKit.hazard())
	_sign(n, "PUBLIC NOTICE  -  WANTED BOARD", Vector3(0, plate_y, 0.05), Vector2(w, 0.3), 0.1, Color(1.0, 0.9, 0.78), 64, "WantedHeader")
	# Hood with a warm lamp strip.
	BayKit.bb(n, Vector3(w + 0.3, 0.07, 0.55), Vector3(0, 3.3, 0.28), BayKit.painted(Color(0.18, 0.2, 0.24)), Vector3(-0.15, 0, 0), 0.02)
	BayKit.bx(n, Vector3(w - 0.2, 0.03, 0.04), Vector3(0, 3.24, 0.48), BayKit.glow(Color(1.0, 0.86, 0.66), 2.2))
	# The nemesis board itself, scaled to fit the lane wall.
	wanted = WantedBoardScript.new()
	wanted.name = "Board"
	wanted.set("hub", hub)
	wanted.scale = Vector3.ONE * s
	wanted.position = Vector3(0, 0.1, 0.02)
	n.add_child(wanted)
	wanted.call("build")
	_ensure_wanted_interact()


## The nemesis board only adds its own E spot when it has posters; the
## public copy always lets you read it (the summary explains an empty board).
func _ensure_wanted_interact() -> void:
	for c in wanted.get_children():
		if c is HubInteractable:
			return
	var it := HubInteractable.make("Read the Wanted board", func() -> void: wanted.call("_summary"), 3.0)
	it.position = Vector3(0, 0, 1.4)
	wanted.add_child(it)


# ------------------------------------------------------------------ mirror
func _build_mirror() -> void:
	mirror = _wall_node("PublicMirror", MIRROR_Z)
	var frame := BayKit.brushed()
	var back := BayKit.painted(Color(0.12, 0.13, 0.16), 0.7)
	BayKit.bb(mirror, Vector3(1.6, 2.6, 0.08), Vector3(0, 1.45, 0.04), back, Vector3.ZERO, 0.02)
	var glass := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(1.3, 2.3)
	glass.mesh = q
	glass.position = Vector3(0, 1.45, 0.095)
	_mirror_mat = StandardMaterial3D.new()
	_mirror_mat.albedo_color = Color(0.6, 0.66, 0.74)
	_mirror_mat.metallic = 1.0
	_mirror_mat.roughness = 0.04
	_mirror_mat.emission_enabled = true
	_mirror_mat.emission = Color(0.22, 0.32, 0.42)
	_mirror_mat.emission_energy_multiplier = 0.6
	glass.material_override = _mirror_mat
	mirror.add_child(glass)
	for e in [[Vector3(1.6, 0.1, 0.14), Vector3(0, 2.66, 0.07)], [Vector3(1.6, 0.1, 0.14), Vector3(0, 0.24, 0.07)],
			[Vector3(0.1, 2.52, 0.14), Vector3(-0.75, 1.45, 0.07)], [Vector3(0.1, 2.52, 0.14), Vector3(0.75, 1.45, 0.07)]]:
		BayKit.bb(mirror, e[0], e[1], frame, Vector3.ZERO, 0.02)
	BayKit.rivets(mirror, [Vector3(-0.75, 0.24, 0.15), Vector3(0.75, 0.24, 0.15), Vector3(-0.75, 2.66, 0.15), Vector3(0.75, 2.66, 0.15)], 0.035, BayKit.chrome(), Vector3.BACK)
	# Pink trim (the Tailor's colour) and a little shelf with a comb and a can.
	BayKit.bx(mirror, Vector3(1.4, 0.025, 0.02), Vector3(0, 2.6, 0.15), BayKit.glow(Color(1.0, 0.45, 0.85), 1.8))
	BayKit.bb(mirror, Vector3(1.2, 0.05, 0.22), Vector3(0, 0.98, 0.2), BayKit.painted(Color(0.45, 0.3, 0.18), 0.4), Vector3.ZERO, 0.01)
	BayKit.bx(mirror, Vector3(0.18, 0.02, 0.04), Vector3(-0.3, 1.02, 0.22), BayKit.rubber(Color(0.08, 0.08, 0.1)))
	BayKit.mi(mirror, BayKit.cyl(0.04, 0.04, 0.16, 12), Vector3(0.35, 1.09, 0.2), BayKit.painted(Color(0.85, 0.2, 0.5), 0.3))
	BayKit.mi(mirror, BayKit.cyl(0.03, 0.04, 0.03, 12), Vector3(0.35, 1.18, 0.2), BayKit.chrome())
	BayKit.blocker(mirror, Vector3(1.6, 2.6, 0.4), Vector3(0, 1.3, 0.2))
	BayKit.bb(mirror, Vector3(1.6, 0.38, 0.08), Vector3(0, 3.0, 0.04), back, Vector3.ZERO, 0.02)
	_sign(mirror, "MIRROR\nchange your look", Vector3(0, 3.0, 0.04), Vector2(1.6, 0.36), 0.08, Color(1.0, 0.72, 0.92), 48, "MirrorSign")
	var it := HubInteractable.make("Change your look (public mirror)", open_mirror, 2.0)
	it.position = Vector3(0, 0, 1.0)
	mirror.add_child(it)


## Opens the pilot creator from plaza_life (Registry if not registered yet).
func open_mirror() -> Object:
	var pl := hub.module("plaza_life")
	if pl and pl.has_method("open_creator"):
		return pl.call("open_creator")
	return null


# ---------------------------------------------------------------- terminal
func _build_terminal() -> void:
	terminal = _wall_node("PublicNeuralLink", TERMINAL_Z)
	var body := BayKit.painted(Color(0.2, 0.26, 0.34), 0.5)
	var dark := BayKit.steel(Color(0.1, 0.1, 0.12), 0.4)
	BayKit.solid(terminal, Vector3(1.3, 1.0, 0.6), Vector3(0, 0.55, 0.32), body, 0.04)
	BayKit.bb(terminal, Vector3(1.36, 0.1, 0.66), Vector3(0, 0.05, 0.32), BayKit.rubber(), Vector3.ZERO, 0.02)
	BayKit.bb(terminal, Vector3(1.2, 0.06, 0.5), Vector3(0, 1.08, 0.36), dark, Vector3(0.18, 0, 0), 0.01)   # key deck
	for i in 4:
		BayKit.bx(terminal, Vector3(0.96, 0.012, 0.06), Vector3(0, 1.12 - i * 0.012, 0.22 + i * 0.09), BayKit.steel(Color(0.5, 0.52, 0.56)), Vector3(0.18, 0, 0))
	BayKit.bb(terminal, Vector3(0.36, 0.5, 0.1), Vector3(0, 1.2, 0.06), dark, Vector3.ZERO, 0.02)     # screen stem
	BayKit.bb(terminal, Vector3(1.5, 1.0, 0.12), Vector3(0, 1.85, 0.08), dark, Vector3.ZERO, 0.03)    # screen housing
	BayKit.bx(terminal, Vector3(1.32, 0.82, 0.02), Vector3(0, 1.85, 0.15), BayKit.glow(Color(0.04, 0.09, 0.12), 1.0))
	BayKit.bx(terminal, Vector3(1.5, 0.04, 0.14), Vector3(0, 2.37, 0.09), BayKit.glow(HubUI.CYAN, 2.2))
	for x in [-0.7, 0.7]:
		BayKit.mi(terminal, BayKit.cyl(0.025, 0.025, 0.6, 10), Vector3(x, 0.75, 0.5), BayKit.chrome())   # grab bars
	BayKit.cable(terminal, Vector3(-0.5, 1.4, 0.02), Vector3(-0.85, 0.3, 0.02), 0.15, 0.025, BayKit.rubber())
	screen_label = Label3D.new()
	screen_label.name = "Screen"
	screen_label.font_size = 40
	screen_label.pixel_size = 0.005
	screen_label.modulate = HubUI.CYAN
	screen_label.outline_size = 6
	screen_label.position = Vector3(0, 1.85, 0.17)
	terminal.add_child(screen_label)
	BayKit.bb(terminal, Vector3(1.6, 0.38, 0.08), Vector3(0, 2.7, 0.04), BayKit.painted(Color(0.08, 0.12, 0.16), 0.6), Vector3.ZERO, 0.02)
	_sign(terminal, "NEURAL LINK\npilot level & perks", Vector3(0, 2.7, 0.04), Vector2(1.6, 0.36), 0.08, HubUI.CYAN, 48, "TerminalSign")
	var it := HubInteractable.make("Use the public Neural Link (pilot level, perks, challenges)", open_screen, 2.0)
	it.position = Vector3(0, 0, 1.1)
	terminal.add_child(it)
	refresh_screen()


func refresh_screen() -> void:
	if screen_label == null:
		return
	var pts := Progression.points_available()
	screen_label.text = "PILOT LV %d\n%s" % [Progression.level(), ("%d PERK POINT%s" % [pts, "" if pts == 1 else "S"]) if pts > 0 else "LINK STABLE"]


## Opens the Pilot screen (same panel as the Base's Neural Link terminal).
func open_screen() -> PilotScreen:
	var s := PilotScreen.new()
	s.closed.connect(refresh_screen)
	hub.open_panel(s)
	return s


# ------------------------------------------------------------------ header
func _build_header() -> void:
	var n := _wall_node("ServicesHeader", HEADER_Z)
	var w := 5.0
	BayKit.bb(n, Vector3(w, 0.7, 0.14), Vector3(0, 3.75, 0.07), BayKit.steel(Color(0.07, 0.08, 0.1), 0.3), Vector3.ZERO, 0.03)
	BayKit.bx(n, Vector3(w, 0.04, 0.16), Vector3(0, 4.11, 0.08), BayKit.glow(HubUI.CYAN, 2.4))
	BayKit.bx(n, Vector3(w, 0.04, 0.16), Vector3(0, 3.39, 0.08), BayKit.glow(Color(1.0, 0.45, 0.85), 2.0))
	_sign(n, "PILOT SERVICES", Vector3(0, 3.82, 0.07), Vector2(w - 0.2, 0.4), 0.14, Color(1, 1, 1), 96, "ServicesTitle")
	_sign(n, "public  -  no home base needed", Vector3(0, 3.53, 0.07), Vector2(w - 0.2, 0.16), 0.14, HubUI.ACCENT, 40, "ServicesSub")
	for x in [-w / 2 + 0.3, w / 2 - 0.3]:
		BayKit.rod(n, Vector3(x, 4.1, 0.1), Vector3(x, 4.8, 0.0), 0.02, BayKit.steel())
	# One lamp under the header lights both the mirror and the kiosk.
	Hub.light(n, Vector3(0, 3.0, 2.3), Color(0.95, 0.9, 1.0), 2.0, 6.5)


func _process(delta: float) -> void:
	_t += delta
	if _mirror_mat:
		_mirror_mat.emission_energy_multiplier = 0.55 + 0.1 * sin(_t * 1.5)
