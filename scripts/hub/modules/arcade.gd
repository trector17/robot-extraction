extends Node3D
## Neon Nook Arcade: an open-front arcade on the east side of the plaza
## (zone "arcade", x 20..46, z -4..8), facing west. Three playable
## cabinets (Scrap Stacker, Rivet Rush, Core Breach), a prize counter that
## swaps tickets for Credits / Fame / novelty items, a claw machine luck
## game with printed odds, a jukebox and NPC regulars.
## Rules and bookkeeping live in scripts/hub/arcade/arcade_logic.gd; each
## game's logic is its own RefCounted, drawn by arcade_screen.gd.

const ArcadeLogic := preload("res://scripts/hub/arcade/arcade_logic.gd")
const ArcadeScreen := preload("res://scripts/hub/arcade/arcade_screen.gd")

const MAGENTA := Color(1.0, 0.2, 0.75)
const NEON_CYAN := Color(0.2, 0.9, 1.0)
const PURPLE := Color(0.6, 0.3, 1.0)
const SONGS: Array[String] = [
	"Chrome Heart Shuffle", "Rust Belt Lullaby", "Overclocked Love", "Servo Samba",
	"Midnight at the Scrapyard", "Static Bloom", "Link Severed (Remix)",
]

var hub: Hub
var cabinets: Dictionary = {}        # game_id -> HubInteractable
var prize_it: HubInteractable
var claw_it: HubInteractable
var jukebox_it: HubInteractable
var current_screen: Control          # the open cabinet's ArcadeScreen
var claw_rng := RandomNumberGenerator.new()

var _t: float = 0.0
var _npcs: Array = []                # [{parts, mode, node}]
var _wanderer: Node3D
var _wanderer_parts: Dictionary = {}
var _claw: Node3D
var _claw_grab_t: float = -1.0
var _claw_won: bool = false
var _juke_mats: Array = []
var _juke_light: OmniLight3D
var _juke_song: int = 0
var _juke_hue: float = 0.0
var _spinners: Array = []            # Node3D prize items to rotate / bob
var _sign: Label3D
var _sign_flicker: float = 0.0
var _marquee_mats: Array = []


func setup(p_hub: Hub) -> void:
	hub = p_hub
	claw_rng.randomize()
	_build_shell()
	_build_sign()
	var cab_x := [25.0, 29.0, 33.0]
	for i in ArcadeLogic.GAME_ORDER.size():
		var gid: String = ArcadeLogic.GAME_ORDER[i]
		_build_cabinet(Vector3(cab_x[i], 0, -3.1), 0.0, gid, true, 100 + i)
	# Decorative cabinets with regulars playing.
	_build_cabinet(Vector3(37.0, 0, -3.1), 0.0, "core", false, 200)
	_build_cabinet(Vector3(40.6, 0, -3.1), 0.0, "stacker", false, 201)
	_build_cabinet(Vector3(35.5, 0, 7.1), PI, "rivet", false, 202)
	_build_cabinet(Vector3(39.0, 0, 7.1), PI, "stacker", false, 203)
	_build_prize_counter()
	_build_claw(Vector3(24.5, 0, 6.8))
	_build_jukebox(Vector3(29.5, 0, 7.25))
	_build_crowd()
	_build_lights()


# ------------------------------------------------------------ structure
func _build_shell() -> void:
	var wall := Color(0.09, 0.08, 0.13)
	# Floor: dark carpet with neon inlay strips.
	RobotBuilder.add_box(self, Vector3(26, 0.03, 12), Vector3(33, 0.02, 2), Color(0.08, 0.06, 0.12))
	for i in 7:
		var z := -2.5 + i * 1.6
		var c := MAGENTA if i % 2 == 0 else NEON_CYAN
		RobotBuilder.add_box(self, Vector3(18, 0.01, 0.05), Vector3(32, 0.04, z), c.darkened(0.3), true)
	# Walls: north, south, east. West side is the open front.
	Hub.solid_box(self, Vector3(26, 5.2, 0.4), Vector3(33, 2.6, -3.8), wall)
	Hub.solid_box(self, Vector3(26, 5.2, 0.4), Vector3(33, 2.6, 7.8), wall)
	Hub.solid_box(self, Vector3(0.4, 5.2, 12), Vector3(45.8, 2.6, 2), wall)
	RobotBuilder.add_box(self, Vector3(26.4, 0.3, 12.4), Vector3(33, 5.3, 2), Color(0.06, 0.05, 0.09))
	# Front pillars + fascia.
	for z in [-3.8, 7.8]:
		Hub.solid_box(self, Vector3(0.6, 5.2, 0.6), Vector3(20.3, 2.6, z), Color(0.12, 0.1, 0.16))
		RobotBuilder.add_box(self, Vector3(0.08, 5.0, 0.08), Vector3(19.98, 2.6, z), MAGENTA, true)
	RobotBuilder.add_box(self, Vector3(0.3, 1.3, 12.2), Vector3(20.2, 4.75, 2), Color(0.05, 0.04, 0.08))
	RobotBuilder.add_box(self, Vector3(0.06, 0.06, 12.2), Vector3(20.03, 4.1, 2), NEON_CYAN, true)
	RobotBuilder.add_box(self, Vector3(0.06, 0.06, 12.2), Vector3(20.03, 5.4, 2), NEON_CYAN, true)
	# Ceiling neon tubes.
	for i in 5:
		var c := [MAGENTA, NEON_CYAN, PURPLE, Color(1, 0.6, 0.1), MAGENTA][i] as Color
		RobotBuilder.add_box(self, Vector3(0.08, 0.08, 10.5), Vector3(23.5 + i * 4.5, 5.05, 2), c, true)
	# Wall neon stripes.
	RobotBuilder.add_box(self, Vector3(25, 0.06, 0.04), Vector3(33, 3.6, -3.58), PURPLE, true)
	RobotBuilder.add_box(self, Vector3(25, 0.06, 0.04), Vector3(33, 3.6, 7.58), NEON_CYAN, true)
	RobotBuilder.add_box(self, Vector3(25, 0.06, 0.04), Vector3(33, 0.5, -3.58), MAGENTA.darkened(0.3), true)
	# Wall posters (emissive panels with doodles).
	for p in [[Vector3(26.5, 3.0, 7.57), Color(0.9, 0.3, 0.2)], [Vector3(31.8, 3.0, 7.57), Color(0.2, 0.6, 1.0)]]:
		RobotBuilder.add_box(self, Vector3(1.4, 0.9, 0.03), p[0], (p[1] as Color).darkened(0.6), true)
	hub.add_sign("HIGH SCORES WIN TICKETS", Vector3(29, 4.2, -3.55), Color(1, 0.9, 0.4), 40, self)
	var back := hub.add_sign("TRY YOUR LUCK", Vector3(26.5, 3.0, 7.5), Color(1, 0.8, 0.9), 26, self)
	back.rotation.y = PI
	var back2 := hub.add_sign("PLAY FAIR\nPLAY LOUD", Vector3(31.8, 3.0, 7.5), Color(0.8, 0.95, 1.0), 26, self)
	back2.rotation.y = PI
	back2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _build_sign() -> void:
	_sign = hub.add_sign("ARCADE", Vector3(19.95, 4.78, 2), MAGENTA, 150, self)
	_sign.rotation.y = -PI / 2
	_sign.outline_modulate = Color(0.3, 0, 0.2, 0.9)
	_sign.double_sided = false
	var sub := hub.add_sign("NEON NOOK", Vector3(19.95, 3.75, 2), NEON_CYAN, 60, self)
	sub.rotation.y = -PI / 2
	sub.double_sided = false
	# Free-standing A-frame sign on the plaza side.
	var stand := Node3D.new()
	stand.position = Vector3(18.6, 0, -1.0)
	stand.rotation.y = -PI / 2
	add_child(stand)
	RobotBuilder.add_box(stand, Vector3(1.2, 1.2, 0.08), Vector3(0, 0.7, 0), Color(0.06, 0.05, 0.1))
	RobotBuilder.add_box(stand, Vector3(1.25, 0.05, 0.1), Vector3(0, 1.3, 0), MAGENTA, true)
	var l := hub.add_sign("3 GAMES\n5 Cr A PLAY\nWIN PRIZES", Vector3(0, 0.75, 0.06), Color(1, 0.95, 0.7), 26, stand)
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER


func _cabinet_screen_material(gid: String, seed_value: int) -> StandardMaterial3D:
	var vp := SubViewport.new()
	vp.size = Vector2i(320, 240)
	vp.disable_3d = true
	vp.transparent_bg = false
	vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	add_child(vp)
	var scr := ArcadeScreen.create(gid, false, seed_value)
	scr.scale = Vector2(0.5, 0.5)
	vp.add_child(scr)
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.albedo_texture = vp.get_texture()
	return m


func _build_cabinet(pos: Vector3, rot_y: float, gid: String, playable: bool, seed_value: int) -> void:
	var cab := Node3D.new()
	cab.position = pos
	cab.rotation.y = rot_y
	cab.name = "Cabinet_%s_%d" % [gid, seed_value]
	add_child(cab)
	var col := ArcadeLogic.game_color(gid)
	var body := Color(0.1, 0.09, 0.14)
	Hub.solid_box(cab, Vector3(0.95, 1.1, 0.8), Vector3(0, 0.55, 0), body)
	RobotBuilder.add_box(cab, Vector3(0.95, 0.95, 0.55), Vector3(0, 1.57, -0.12), body)
	RobotBuilder.add_box(cab, Vector3(0.97, 0.3, 0.7), Vector3(0, 2.18, -0.05), col.darkened(0.2), true)
	for sx in [-0.49, 0.49]:
		RobotBuilder.add_box(cab, Vector3(0.03, 2.2, 0.06), Vector3(sx, 1.1, 0.38), col, true)
	# Control deck with stick and buttons.
	RobotBuilder.add_box(cab, Vector3(0.95, 0.1, 0.38), Vector3(0, 1.12, 0.3), Color(0.15, 0.14, 0.2))
	RobotBuilder.add_cylinder(cab, 0.02, 0.16, Vector3(-0.2, 1.24, 0.3), Vector3.ZERO, Color(0.2, 0.2, 0.2))
	RobotBuilder.add_box(cab, Vector3(0.07, 0.07, 0.07), Vector3(-0.2, 1.33, 0.3), Color(1, 0.2, 0.2), true)
	for i in 3:
		RobotBuilder.add_box(cab, Vector3(0.07, 0.03, 0.07), Vector3(0.05 + i * 0.12, 1.18, 0.32), Color.from_hsv(i * 0.3, 0.8, 1.0), true)
	# Screen: the game's attract mode rendered live.
	var scr := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(0.76, 0.57)
	scr.mesh = q
	scr.position = Vector3(0, 1.6, 0.165)
	scr.rotation.x = -0.12
	scr.material_override = _cabinet_screen_material(gid, seed_value)
	cab.add_child(scr)
	var title := hub.add_sign(ArcadeLogic.game_title(gid), Vector3(0, 2.18, 0.31), Color(1, 1, 1), 22, cab)
	title.outline_modulate = col.darkened(0.6)
	if playable:
		var it := HubInteractable.make("Play %s (%d Cr)" % [ArcadeLogic.game_title(gid).capitalize(), ArcadeLogic.PLAY_COST], open_cabinet.bind(gid), 1.4)
		it.position = Vector3(0, 1.0, 0.9)
		cab.add_child(it)
		cabinets[gid] = it
		var plate := hub.add_sign("%d Cr" % ArcadeLogic.PLAY_COST, Vector3(0, 0.75, 0.41), HubUI.ACCENT, 20, cab)
		plate.outline_size = 6
	else:
		_add_npc(cab, Vector3(0, 0, 0.85), 0.0, seed_value, "player")


func _build_prize_counter() -> void:
	var root := Node3D.new()
	root.position = Vector3(42.6, 0, 2.2)
	add_child(root)
	Hub.solid_box(root, Vector3(0.9, 1.05, 5.6), Vector3(0, 0.525, 0), Color(0.12, 0.1, 0.18))
	RobotBuilder.add_box(root, Vector3(1.0, 0.06, 5.7), Vector3(0, 1.08, 0), Color(0.3, 0.28, 0.36))
	RobotBuilder.add_box(root, Vector3(0.04, 0.06, 5.6), Vector3(-0.47, 0.9, 0), HubUI.ACCENT, true)
	# Glass display case on the counter with glowing trinkets.
	var glass := MeshInstance3D.new()
	var gb := BoxMesh.new()
	gb.size = Vector3(0.7, 0.45, 2.0)
	glass.mesh = gb
	glass.position = Vector3(0, 1.35, -1.4)
	var gm := StandardMaterial3D.new()
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.albedo_color = Color(0.6, 0.85, 1.0, 0.12)
	glass.material_override = gm
	root.add_child(glass)
	for i in 4:
		_spinner(root, Vector3(0, 1.3, -2.1 + i * 0.47), Color.from_hsv(i * 0.22 + 0.05, 0.7, 1.0), i, 0.09)
	# Ticket machine.
	RobotBuilder.add_box(root, Vector3(0.4, 0.5, 0.4), Vector3(0, 1.36, 1.6), Color(0.2, 0.2, 0.25))
	RobotBuilder.add_box(root, Vector3(0.3, 0.12, 0.02), Vector3(-0.21, 1.45, 1.6), Color(1, 0.3, 0.3), true)
	var s := hub.add_sign("PRIZES", Vector3(-0.2, 3.6, 0), HubUI.ACCENT, 90, root)
	s.rotation.y = -PI / 2
	var s2 := hub.add_sign("tickets for treasure", Vector3(-0.2, 3.05, 0), Color(1, 0.9, 0.7), 32, root)
	s2.rotation.y = -PI / 2
	prize_it = HubInteractable.make("Prize counter (swap tickets)", open_prizes, 1.8)
	prize_it.position = Vector3(-1.1, 1.0, 0)
	root.add_child(prize_it)
	_add_npc(root, Vector3(1.6, 0, 0.6), PI / 2, 300, "clerk")

	# Prize shelf on the back wall.
	var shelf := Node3D.new()
	shelf.position = Vector3(45.35, 0, 2.2)
	add_child(shelf)
	RobotBuilder.add_box(shelf, Vector3(0.5, 3.2, 6.0), Vector3(0, 1.6, 0), Color(0.07, 0.06, 0.1))
	for lvl in 3:
		var y := 1.0 + lvl * 0.8
		RobotBuilder.add_box(shelf, Vector3(0.55, 0.05, 6.0), Vector3(-0.05, y, 0), Color(0.25, 0.22, 0.3))
		RobotBuilder.add_box(shelf, Vector3(0.03, 0.03, 6.0), Vector3(-0.33, y + 0.02, 0), [MAGENTA, NEON_CYAN, PURPLE][lvl] as Color, true)
		for k in 6:
			_spinner(shelf, Vector3(-0.1, y + 0.22, -2.5 + k * 1.0), Color.from_hsv(fmod(lvl * 0.31 + k * 0.13, 1.0), 0.75, 1.0), lvl * 6 + k, 0.13 + 0.03 * (k % 2))


## A glowing prize item (shape varies by index) that slowly spins.
func _spinner(parent: Node3D, pos: Vector3, col: Color, idx: int, sz: float) -> void:
	var n := Node3D.new()
	n.position = pos
	parent.add_child(n)
	var mi := MeshInstance3D.new()
	match idx % 4:
		0:
			var sm := SphereMesh.new()
			sm.radius = sz
			sm.height = sz * 2
			mi.mesh = sm
		1:
			var tm := TorusMesh.new()
			tm.inner_radius = sz * 0.5
			tm.outer_radius = sz
			mi.mesh = tm
			mi.rotation.x = PI / 2
		2:
			var bm := BoxMesh.new()
			bm.size = Vector3.ONE * sz * 1.5
			mi.mesh = bm
		_:
			var pm := PrismMesh.new()
			pm.size = Vector3(sz * 1.6, sz * 2, sz * 1.0)
			mi.mesh = pm
	mi.material_override = RobotBuilder.make_mat(col, true, 1.6)
	n.add_child(mi)
	n.set_meta("phase", float(idx) * 0.7)
	n.set_meta("base_y", pos.y)
	_spinners.append(n)


func _build_claw(pos: Vector3) -> void:
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = PI  # face north (into the room)
	add_child(root)
	Hub.solid_box(root, Vector3(1.4, 1.0, 1.4), Vector3(0, 0.5, 0), Color(0.75, 0.15, 0.5))
	RobotBuilder.add_box(root, Vector3(1.42, 0.08, 1.42), Vector3(0, 1.0, 0), Color(1, 0.4, 0.8), true)
	var glass := MeshInstance3D.new()
	var gb := BoxMesh.new()
	gb.size = Vector3(1.36, 1.25, 1.36)
	glass.mesh = gb
	glass.position = Vector3(0, 1.65, 0)
	var gm := StandardMaterial3D.new()
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.albedo_color = Color(0.7, 0.9, 1.0, 0.1)
	gm.cull_mode = BaseMaterial3D.CULL_DISABLED
	glass.material_override = gm
	root.add_child(glass)
	for cx in [-0.69, 0.69]:
		for cz in [-0.69, 0.69]:
			RobotBuilder.add_box(root, Vector3(0.06, 1.3, 0.06), Vector3(cx, 1.65, cz), Color(0.9, 0.9, 0.95))
	RobotBuilder.add_box(root, Vector3(1.45, 0.35, 1.45), Vector3(0, 2.45, 0), Color(1, 0.3, 0.75), true)
	var title := hub.add_sign("CLAW-O-MATIC", Vector3(0, 2.45, 0.74), Color(1, 1, 1), 30, root)
	title.outline_modulate = Color(0.5, 0, 0.3)
	var odds := hub.add_sign("%d Cr  -  WIN 1 IN %d  -  PAYS %d Cr" % [ArcadeLogic.CLAW_COST, int(round(1.0 / ArcadeLogic.CLAW_WIN_CHANCE)), ArcadeLogic.CLAW_PAYOUT], Vector3(0, 0.8, 0.71), Color(1, 0.95, 0.6), 18, root)
	odds.outline_size = 4
	# Plush heap.
	var rng := RandomNumberGenerator.new()
	rng.seed = 77
	for i in 14:
		var p := Vector3(rng.randf_range(-0.5, 0.5), 1.12 + rng.randf_range(0, 0.12), rng.randf_range(-0.5, 0.5))
		var mi := MeshInstance3D.new()
		var sm := SphereMesh.new()
		sm.radius = 0.11
		sm.height = 0.2
		mi.mesh = sm
		mi.position = p
		mi.material_override = RobotBuilder.make_mat(Color.from_hsv(rng.randf(), 0.6, 1.0), true, 0.6)
		root.add_child(mi)
	_claw = Node3D.new()
	_claw.position = Vector3(0, 2.15, 0)
	root.add_child(_claw)
	RobotBuilder.add_cylinder(_claw, 0.012, 0.3, Vector3(0, 0.12, 0), Vector3.ZERO, Color(0.8, 0.8, 0.8))
	RobotBuilder.add_box(_claw, Vector3(0.12, 0.08, 0.12), Vector3(0, -0.04, 0), Color(0.85, 0.85, 0.9))
	for k in 3:
		var prong := Node3D.new()
		prong.rotation.y = k * TAU / 3.0
		_claw.add_child(prong)
		var fin := RobotBuilder.add_box(prong, Vector3(0.025, 0.16, 0.025), Vector3(0, -0.14, 0.07), Color(0.9, 0.9, 0.95))
		fin.rotation.x = 0.4
	claw_it = HubInteractable.make("Claw-O-Matic (%d Cr a grab)" % ArcadeLogic.CLAW_COST, open_claw, 1.6)
	claw_it.position = Vector3(0, 1.0, 1.2)
	root.add_child(claw_it)


func _build_jukebox(pos: Vector3) -> void:
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = PI
	add_child(root)
	Hub.solid_box(root, Vector3(1.1, 1.5, 0.6), Vector3(0, 0.75, 0), Color(0.35, 0.12, 0.08))
	RobotBuilder.add_cylinder(root, 0.55, 0.6, Vector3(0, 1.5, 0), Vector3(PI / 2, 0, 0), Color(0.4, 0.15, 0.1))
	RobotBuilder.add_box(root, Vector3(0.7, 0.35, 0.05), Vector3(0, 1.55, 0.3), Color(0.9, 0.85, 0.6), true)
	for i in 6:
		var bar := RobotBuilder.add_box(root, Vector3(0.08, 0.9, 0.05), Vector3(-0.4 + i * 0.16, 0.75, 0.31), Color.from_hsv(i / 6.0, 0.8, 1.0), true)
		_juke_mats.append(bar.material_override)
	RobotBuilder.add_box(root, Vector3(1.0, 0.06, 0.05), Vector3(0, 1.25, 0.31), Color(1, 0.8, 0.3), true)
	var s := hub.add_sign("JUKEBOX", Vector3(0, 2.4, 0), Color(1, 0.85, 0.4), 36, root, true)
	s.outline_size = 8
	jukebox_it = HubInteractable.make("Jukebox (next song, free)", next_song, 1.6)
	jukebox_it.position = Vector3(0, 1.0, 1.0)
	root.add_child(jukebox_it)


func _build_crowd() -> void:
	# A spectator watching Core Breach, a regular at the claw, and a wanderer.
	_add_npc(self, Vector3(34.3, 0, -1.4), 0.6, 400, "watch")
	_add_npc(self, Vector3(26.2, 0, 5.4), 2.25, 401, "watch")
	_wanderer = Node3D.new()
	_wanderer.position = Vector3(26, 0, 2.6)
	add_child(_wanderer)
	_wanderer_parts = PilotModel.build(_wanderer, PilotModel.random_look(402))


func _add_npc(parent: Node3D, pos: Vector3, rot_y: float, seed_value: int, mode: String) -> void:
	var n := Node3D.new()
	n.position = pos
	n.rotation.y = rot_y
	parent.add_child(n)
	var parts := PilotModel.build(n, PilotModel.random_look(seed_value))
	_npcs.append({"parts": parts, "mode": mode, "phase": float(seed_value % 17)})


func _build_lights() -> void:
	Hub.light(self, Vector3(22.5, 4.2, 2), MAGENTA, 2.2, 10)
	Hub.light(self, Vector3(28.5, 4.0, -1.2), NEON_CYAN, 2.0, 9)
	Hub.light(self, Vector3(38.5, 4.0, -1.2), PURPLE, 2.0, 9)
	Hub.light(self, Vector3(42.0, 3.5, 2.2), Color(1, 0.75, 0.4), 2.0, 8)
	Hub.light(self, Vector3(24.5, 3.0, 5.4), Color(1, 0.35, 0.8), 1.5, 6)
	_juke_light = Hub.light(self, Vector3(29.5, 2.2, 6.0), Color(1, 0.6, 0.2), 1.5, 6)
	Hub.light(self, Vector3(18.4, 4.6, 2), MAGENTA, 2.0, 8)


# ------------------------------------------------------------- animation
func _process(delta: float) -> void:
	_t += delta
	for npc in _npcs:
		var parts: Dictionary = npc["parts"]
		var ph: float = npc["phase"]
		match String(npc["mode"]):
			"player":
				(parts["arm_l"] as Node3D).rotation.x = 1.15 + sin(_t * 7.0 + ph) * 0.08
				(parts["arm_r"] as Node3D).rotation.x = 1.0 + absf(sin(_t * 11.0 + ph)) * 0.2
				(parts["head"] as Node3D).rotation.x = -0.15 + sin(_t * 1.3 + ph) * 0.05
				(parts["torso"] as Node3D).rotation.z = sin(_t * 2.0 + ph) * 0.04
			"clerk":
				(parts["head"] as Node3D).rotation.y = sin(_t * 0.6 + ph) * 0.6
				(parts["arm_r"] as Node3D).rotation.x = maxf(0.0, sin(_t * 0.9 + ph)) * 0.9
			_:
				(parts["head"] as Node3D).rotation.y = sin(_t * 0.8 + ph) * 0.35
				(parts["torso"] as Node3D).rotation.z = sin(_t * 1.5 + ph) * 0.03
				(parts["arm_l"] as Node3D).rotation.z = -0.15
	# Wanderer strolls along the aisle.
	if _wanderer:
		var span := 12.0
		var u := fmod(_t * 0.09, 2.0)
		var going := u < 1.0
		var x := 25.0 + (u if going else 2.0 - u) * span
		_wanderer.position.x = x
		_wanderer.rotation.y = -PI / 2 if going else PI / 2
		PilotModel.animate(_wanderer_parts, _t, 0.55)
	# Claw idles around, or dips on a grab.
	if _claw:
		if _claw_grab_t >= 0.0:
			_claw_grab_t += delta
			var g := _claw_grab_t
			var depth := sin(clampf(g / 2.0, 0.0, 1.0) * PI) * 0.85
			_claw.position.y = 2.15 - depth
			if g > 2.0:
				_claw_grab_t = -1.0
		else:
			_claw.position.x = sin(_t * 0.7) * 0.45
			_claw.position.z = cos(_t * 0.43) * 0.45
			_claw.position.y = 2.15
	# Jukebox pulse.
	var beat := pow(absf(sin(_t * PI * 2.0 * 0.9)), 4.0)
	for i in _juke_mats.size():
		var m: StandardMaterial3D = _juke_mats[i]
		var lvl := 0.5 + 2.5 * absf(sin(_t * (3.0 + i * 0.7) + i))
		m.emission_energy_multiplier = lvl
		m.emission = Color.from_hsv(fmod(_juke_hue + i / 6.0 + _t * 0.05, 1.0), 0.8, 1.0)
	if _juke_light:
		_juke_light.light_energy = 0.8 + 1.6 * beat
		_juke_light.light_color = Color.from_hsv(fmod(_juke_hue + _t * 0.05, 1.0), 0.6, 1.0)
	for n in _spinners:
		var sp: Node3D = n
		var ph2: float = sp.get_meta("phase")
		sp.rotation.y = _t * 0.8 + ph2
		sp.position.y = float(sp.get_meta("base_y")) + sin(_t * 1.6 + ph2) * 0.03
	# Neon sign flicker.
	if _sign:
		_sign_flicker -= delta
		if _sign_flicker < 0.0:
			_sign_flicker = randf_range(0.04, 0.12) if randf() < 0.25 else randf_range(1.5, 5.0)
			_sign.modulate = MAGENTA if randf() > 0.3 else MAGENTA.darkened(0.6)


# ---------------------------------------------------------------- panels
## Opens a cabinet's game window. Returns the ArcadeScreen.
func open_cabinet(gid: String) -> Control:
	var w := HubUI.window("NEON NOOK  -  " + ArcadeLogic.game_title(gid), Vector2(1000, 600), ArcadeLogic.game_color(gid))
	var body: VBoxContainer = w["body"]
	var row := HubUI.hbox(16)
	body.add_child(row)
	var scr := ArcadeScreen.create(gid, true, randi())
	row.add_child(scr)
	var side := HubUI.vbox(8)
	side.custom_minimum_size = Vector2(290, 0)
	row.add_child(side)
	side.add_child(HubUI.wrap_label(String((ArcadeLogic.GAMES[gid] as Dictionary)["help"]), 14, HubUI.DIM))
	side.add_child(HSeparator.new())
	side.add_child(HubUI.label("HIGH SCORES", 18, ArcadeLogic.game_color(gid)))
	var table_lbl := HubUI.label("", 16)
	var mono := SystemFont.new()
	mono.font_names = PackedStringArray(["DejaVu Sans Mono", "Consolas", "Menlo", "monospace"])
	table_lbl.add_theme_font_override("font", mono)
	side.add_child(table_lbl)
	side.add_child(HSeparator.new())
	var wallet_lbl := HubUI.label("", 16, HubUI.ACCENT)
	side.add_child(wallet_lbl)
	var refresh := func() -> void:
		table_lbl.text = scores_text(gid)
		wallet_lbl.text = "Credits: %s\nTickets: %d\nTickets per point: %d" % [HubUI.money(HubState.credits), ArcadeLogic.tickets(), int((ArcadeLogic.GAMES[gid] as Dictionary)["tickets_per_point"])]
	refresh.call()
	var play := HubUI.button("Insert %d Cr  [Space]" % ArcadeLogic.PLAY_COST, func() -> void:
		if scr.get("state") != "play":
			scr.call("start_play")
		scr.grab_focus()
		refresh.call(), 200)
	play.focus_mode = Control.FOCUS_NONE
	side.add_child(play)
	scr.connect("finished", func(score: int, result: Dictionary) -> void:
		refresh.call()
		var rank := int(result.get("rank", -1))
		var msg := "%s: %d pts, +%d tickets." % [ArcadeLogic.game_title(gid), score, int(result.get("tickets", 0))]
		if rank >= 0:
			msg += " High score #%d!" % (rank + 1)
		hub.toast(msg))
	scr.connect("play_refused", func() -> void: hub.toast("Not enough Credits to play (%d Cr)." % ArcadeLogic.PLAY_COST))
	HubState.wallet_changed.connect(refresh)
	scr.tree_exiting.connect(func() -> void:
		if HubState.wallet_changed.is_connected(refresh):
			HubState.wallet_changed.disconnect(refresh))
	hub.open_panel(w["root"])
	scr.grab_focus.call_deferred()
	current_screen = scr
	return scr


func scores_text(gid: String) -> String:
	var lines: Array[String] = []
	var tbl := ArcadeLogic.table(gid)
	for i in tbl.size():
		var e: Dictionary = tbl[i]
		lines.append("%d. %-14s %6d" % [i + 1, String(e["name"]), int(e["score"])])
	return "\n".join(lines)


func open_prizes() -> void:
	var w := HubUI.window("PRIZE COUNTER  -  tickets for treasure", Vector2(720, 600), HubUI.ACCENT)
	var body: VBoxContainer = w["body"]
	var tickets_lbl := HubUI.label("", 22, HubUI.ACCENT)
	body.add_child(tickets_lbl)
	var result := HubUI.wrap_label("Win tickets at the cabinets, then pick something nice.", 15, HubUI.DIM)
	var owned := HubUI.wrap_label("", 14, HubUI.DIM)
	var refresh := func() -> void:
		tickets_lbl.text = "Tickets: %d" % ArcadeLogic.tickets()
		var items := ArcadeLogic.owned_items()
		owned.text = "Your shelf: " + (", ".join(PackedStringArray(items)) if items.size() > 0 else "(empty)")
	for p in ArcadeLogic.PRIZES:
		var row := HubUI.hbox(12)
		var name_l := HubUI.label(String(p["name"]), 17)
		name_l.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(name_l)
		row.add_child(HubUI.label("%d tickets" % int(p["cost"]), 16, HubUI.ACCENT))
		var pid := String(p["id"])
		row.add_child(HubUI.button("Redeem", func() -> void:
			var r := ArcadeLogic.redeem(pid)
			result.text = String(r["msg"])
			result.add_theme_color_override("font_color", HubUI.GOOD if bool(r["ok"]) else HubUI.BAD)
			if bool(r["ok"]):
				hub.toast(String(r["msg"]))
			refresh.call(), 110))
		body.add_child(row)
	body.add_child(HSeparator.new())
	body.add_child(result)
	body.add_child(owned)
	refresh.call()
	hub.open_panel(w["root"])


func open_claw() -> void:
	var w := HubUI.window("CLAW-O-MATIC", Vector2(600, 380), Color(1, 0.4, 0.8))
	var body: VBoxContainer = w["body"]
	body.add_child(HubUI.wrap_label(ArcadeLogic.claw_odds_text(), 16))
	body.add_child(HubUI.wrap_label("The odds are fixed by the machine, not by skill. Play for fun.", 13, HubUI.DIM))
	var res := HubUI.wrap_label("", 18, HubUI.CYAN)
	var bal := HubUI.label("", 16, HubUI.ACCENT)
	var refresh := func() -> void: bal.text = "Credits: " + HubUI.money(HubState.credits)
	body.add_child(HubUI.button("Grab  (%d Cr)" % ArcadeLogic.CLAW_COST, func() -> void:
		res.text = claw_grab()
		refresh.call(), 200))
	body.add_child(res)
	body.add_child(bal)
	refresh.call()
	hub.open_panel(w["root"])


## One claw grab with the 3D claw animation. Returns the message shown.
func claw_grab() -> String:
	var r := ArcadeLogic.claw_play(claw_rng)
	if r < 0:
		return "Not enough Credits (%d Cr a grab)." % ArcadeLogic.CLAW_COST
	_claw_grab_t = 0.0
	_claw_won = r == 1
	if r == 1:
		var plush: String = ArcadeLogic.CLAW_PLUSHES[claw_rng.randi_range(0, ArcadeLogic.CLAW_PLUSHES.size() - 1)]
		ArcadeLogic.owned_items().append(plush)
		HubState.save_game()
		var msg := "GOT ONE! %s and %d Credits!" % [plush, ArcadeLogic.CLAW_PAYOUT]
		hub.toast(msg)
		return msg
	return "So close... the claw slips. (%d%% chance each grab)" % int(round(ArcadeLogic.CLAW_WIN_CHANCE * 100))


func next_song() -> void:
	_juke_song = (_juke_song + 1) % SONGS.size()
	_juke_hue = fmod(_juke_hue + 0.37, 1.0)
	hub.toast("Jukebox: now playing \"%s\"" % SONGS[_juke_song])
