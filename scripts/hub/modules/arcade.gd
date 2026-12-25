extends Node3D
## Neon Nook Arcade: an open-front arcade on the east side of the plaza
## (zone "arcade", x 20..46, z -4..8), facing west. Everything happens in
## the world, no popup windows:
##   - Three playable cabinets (Scrap Stacker, Rivet Rush, Core Breach). The
##     game runs on the cabinet's own 3D screen (arcade_cabinet.gd). Walk up
##     (E), the camera moves to the screen, click the coin slot (or Enter) to
##     pay 5 Credits, play with arrows / WASD / Space; the stick and buttons
##     move. Tickets print out of the slot as a paper strip and are counted.
##   - A lit high-score board above each playable cabinet.
##   - Prize counter (arcade_prizes.gd): the camera looks at the shelf, click
##     a prize to redeem; the clerk hands it over.
##   - Claw-O-Matic (arcade_claw.gd): steer a real claw, drop, fair printed odds.
##   - Jukebox: click a song title on its list; the lights change colour.
## Rules and bookkeeping live in scripts/hub/arcade/arcade_logic.gd.

const ArcadeLogic := preload("res://scripts/hub/arcade/arcade_logic.gd")
const ArcadeCabinet := preload("res://scripts/hub/arcade/arcade_cabinet.gd")
const ArcadeClaw := preload("res://scripts/hub/arcade/arcade_claw.gd")
const ArcadePrizes := preload("res://scripts/hub/arcade/arcade_prizes.gd")
const ArcadeWall := preload("res://scripts/hub/arcade/arcade_wall.gd")
const ArcadeArt := preload("res://scripts/hub/arcade/arcade_art.gd")

const MAGENTA := Color(1.0, 0.2, 0.75)
const NEON_CYAN := Color(0.2, 0.9, 1.0)
const PURPLE := Color(0.6, 0.3, 1.0)
const SONGS: Array[String] = [
	"Chrome Heart Shuffle", "Rust Belt Lullaby", "Overclocked Love", "Servo Samba",
	"Midnight at the Scrapyard", "Static Bloom", "Link Severed (Remix)",
]
const JUKE_POS := Vector3(29.5, 0, 7.25)
const CAB_HINT := "Coin slot / Enter: insert %d Cr     Arrows / WASD: move     Space: action     Esc: leave"
const CLAW_HINT := "Coin slot / Enter: %d Cr a try     Arrows / WASD: move the claw     Space / DROP button: drop     Esc: leave"

var hub: Hub
var cabinets: Dictionary = {}        # game_id -> HubInteractable
var cabinet_nodes: Dictionary = {}   # game_id -> playable ArcadeCabinet
var all_cabinets: Array[Node3D] = []
var prizes: Node3D                   # ArcadePrizes
var prize_it: HubInteractable
var claw: Node3D                     # ArcadeClaw
var claw_it: HubInteractable
var jukebox_it: HubInteractable
var song_clicks: Array[HubClickable] = []
var active: Node3D                   # what the camera is focused on (cabinet / claw / prizes / jukebox)
var juke_song: int = 0
var score_labels: Dictionary = {}    # game_id -> Label3D (board rows)

var _t: float = 0.0
var _npcs: Array = []                # [{parts, mode, phase}]
var _wanderer: Node3D
var _wanderer_parts: Dictionary = {}
var _juke_root: Node3D
var _juke_mats: Array = []
var _juke_light: OmniLight3D
var _juke_hue: float = 0.0
var _juke_now: Label3D
var _juke_rows: Array[Label3D] = []
var _juke_record: Node3D
var _sign: Label3D
var _sign_flicker: float = 0.0
var _board_mats: Array = []
var _bubbles: Array[MeshInstance3D] = []


func setup(p_hub: Hub) -> void:
	hub = p_hub
	var t := Time.get_ticks_usec()
	_build_shell()
	hub._tick("arcade:shell", t); t = Time.get_ticks_usec()
	_build_sign()
	var cab_x := [25.0, 29.0, 33.0]
	ArcadeWall.build(self, cab_x)
	for i in ArcadeLogic.GAME_ORDER.size():
		var gid: String = ArcadeLogic.GAME_ORDER[i]
		_build_cabinet(Vector3(cab_x[i], 0, -3.1), 0.0, gid, true, 100 + i)
		_build_score_board(Vector3(cab_x[i], 0, -3.55), gid)
	hub._tick("arcade:cabinets3", t); t = Time.get_ticks_usec()
	# Decorative cabinets with regulars playing.
	_build_cabinet(Vector3(37.0, 0, -3.1), 0.0, "core", false, 200)
	_build_cabinet(Vector3(40.6, 0, -3.1), 0.0, "stacker", false, 201)
	_build_cabinet(Vector3(35.5, 0, 7.1), PI, "rivet", false, 202)
	_build_cabinet(Vector3(39.0, 0, 7.1), PI, "stacker", false, 203)
	ArcadeWall.power_feeds(self, all_cabinets)
	hub._tick("arcade:cabinets_deco", t); t = Time.get_ticks_usec()
	prizes = ArcadePrizes.new()
	prizes.name = "PrizeCounter"
	add_child(prizes)
	prize_it = prizes.build(hub)
	prize_it.action = open_prizes
	hub._tick("arcade:prizes", t); t = Time.get_ticks_usec()
	claw = ArcadeClaw.new()
	claw.name = "ClawOMatic"
	claw.position = Vector3(24.5, 0, 6.8)
	claw.rotation.y = PI  # face north (into the room)
	add_child(claw)
	claw.build(hub)
	claw_it = HubInteractable.make("Claw-O-Matic (%d Cr a try)" % ArcadeLogic.CLAW_COST, open_claw, 1.6)
	claw_it.position = Vector3(0, 1.0, 1.3)
	claw.add_child(claw_it)
	claw.connect("grab_done", func(_won: bool, _plush: String) -> void: _refresh_all())
	hub._tick("arcade:claw", t); t = Time.get_ticks_usec()
	_build_jukebox(JUKE_POS)
	hub._tick("arcade:jukebox", t); t = Time.get_ticks_usec()
	_build_crowd()
	hub._tick("arcade:crowd", t); t = Time.get_ticks_usec()
	_build_lights()
	hub._tick("arcade:lights", t); t = Time.get_ticks_usec()
	_refresh_all()
	hub._tick("arcade:refresh", t)


# ------------------------------------------------------------ structure
func _build_shell() -> void:
	var wall := Color(0.09, 0.08, 0.13)
	# Floor: cosmic blacklight carpet (pigments glow faintly) over the slab.
	RobotBuilder.add_box(self, Vector3(26, 0.03, 12), Vector3(33, 0.02, 2), Color(0.04, 0.03, 0.07))
	var cp: Array = ArcadeArt.carpet()
	var cm := StandardMaterial3D.new()
	cm.albedo_texture = cp[0]
	cm.emission_enabled = true
	cm.emission_texture = cp[1]
	cm.emission_energy_multiplier = 0.65
	cm.roughness = 0.95
	cm.uv1_scale = Vector3(12.8, 5.6, 1)
	cm.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	var pm := PlaneMesh.new()
	pm.size = Vector2(25.6, 11.2)
	ArcadeArt.mi(self, pm, cm, Vector3(32.8, 0.037, 2))
	# Walls: north, south, east. West side is the open front.
	Hub.solid_box(self, Vector3(26, 5.2, 0.4), Vector3(33, 2.6, -3.8), wall)
	Hub.solid_box(self, Vector3(26, 5.2, 0.4), Vector3(33, 2.6, 7.8), wall)
	Hub.solid_box(self, Vector3(0.4, 5.2, 12), Vector3(45.8, 2.6, 2), wall)
	# Wainscot: dark lacquer lower wall with a chrome cap rail.
	for zw in [[-3.585, 0.0], [7.585, PI]]:
		ArcadeArt.bbox(self, Vector3(25.2, 1.0, 0.03), Vector3(33, 0.5, zw[0]), ArcadeArt.gloss(Color(0.05, 0.04, 0.08), 0.3), 0.008)
		ArcadeArt.mi(self, ArcadeArt.cyl(0.02, 0.02, 25.2, 12), ArcadeArt.chrome(), Vector3(33, 1.0, zw[0] + (0.02 if zw[0] < 0 else -0.02)), Vector3(0, 0, PI / 2))
	RobotBuilder.add_box(self, Vector3(26.4, 0.3, 12.4), Vector3(33, 5.3, 2), Color(0.06, 0.05, 0.09))
	# Drop ceiling: tile grid.
	var ceil_m := StandardMaterial3D.new()
	ceil_m.albedo_texture = ArcadeArt.ceiling_tex()
	ceil_m.roughness = 0.9
	ceil_m.uv1_scale = Vector3(21.3, 9.3, 1)
	var cpm := PlaneMesh.new()
	cpm.size = Vector2(25.6, 11.2)
	cpm.flip_faces = true
	ArcadeArt.mi(self, cpm, ceil_m, Vector3(32.8, 5.14, 2))
	# Front pillars + fascia.
	for z in [-3.8, 7.8]:
		Hub.solid_box(self, Vector3(0.6, 5.2, 0.6), Vector3(20.3, 2.6, z), Color(0.12, 0.1, 0.16))
		_neon_tube(Vector3(19.96, 2.6, z), 5.0, Vector3.ZERO, MAGENTA, 0.04, Vector3(1, 0, 0))
	RobotBuilder.add_box(self, Vector3(0.3, 1.3, 12.2), Vector3(20.2, 4.75, 2), Color(0.05, 0.04, 0.08))
	_neon_tube(Vector3(20.0, 4.1, 2), 12.2, Vector3(PI / 2, 0, 0), NEON_CYAN, 0.03, Vector3(1, 0, 0))
	_neon_tube(Vector3(20.0, 5.4, 2), 12.2, Vector3(PI / 2, 0, 0), NEON_CYAN, 0.03, Vector3(1, 0, 0))
	# Ceiling neon tubes hanging on rods.
	for i in 5:
		var c := [MAGENTA, NEON_CYAN, PURPLE, Color(1, 0.6, 0.1), MAGENTA][i] as Color
		var x := 23.5 + i * 4.5
		_neon_tube(Vector3(x, 4.95, 2), 10.5, Vector3(PI / 2, 0, 0), c, 0.035, Vector3.ZERO)
		for k in 4:
			var z2 := -2.6 + k * 3.2
			ArcadeArt.mi(self, ArcadeArt.cyl(0.006, 0.006, 0.2, 6), ArcadeArt.chrome(), Vector3(x, 5.04, z2))
			ArcadeArt.mi(self, ArcadeArt.torus(0.036, 0.048, 12, 6), ArcadeArt.chrome(), Vector3(x, 4.95, z2), Vector3(0, 0, PI / 2))
			ArcadeArt.mi(self, ArcadeArt.cyl(0.05, 0.05, 0.02, 12), ArcadeArt.brushed(), Vector3(x, 5.13, z2))
	# Wall neon tubes on stand-off clips (above the posters, which span ~2.5-4.0).
	_neon_tube(Vector3(33, 4.35, -3.53), 25, Vector3(0, 0, PI / 2), PURPLE, 0.03, Vector3(0, 0, -1))
	_neon_tube(Vector3(33, 4.35, 7.53), 25, Vector3(0, 0, PI / 2), NEON_CYAN, 0.03, Vector3(0, 0, 1))
	_neon_tube(Vector3(33, 1.12, -3.53), 25, Vector3(0, 0, PI / 2), MAGENTA.darkened(0.2), 0.02, Vector3(0, 0, -1))
	# Lit poster boxes with the old slogans, and framed posters.
	for p in [[Vector3(26.5, 3.0, 7.57), 0], [Vector3(31.8, 3.0, 7.57), 1]]:
		_poster(p[0] as Vector3, PI, int(p[1]), Vector2(1.4, 0.9), true)
	for p2 in [[Vector3(37.0, 3.45, -3.57), 0.0, 2], [Vector3(40.6, 3.45, -3.57), 0.0, 3], [Vector3(35.5, 3.45, 7.57), PI, 1], [Vector3(39.0, 3.45, 7.57), PI, 0]]:
		_poster(p2[0] as Vector3, float(p2[1]), int(p2[2]), Vector2(0.75, 1.1), false)
	hub.add_sign("HIGH SCORES WIN TICKETS", Vector3(29, 4.72, -3.55), Color(1, 0.9, 0.4), 40, self)
	var back := hub.add_sign("TRY YOUR LUCK", Vector3(26.5, 3.0, 7.47), Color(1, 0.8, 0.9), 26, self)
	back.rotation.y = PI
	var back2 := hub.add_sign("PLAY FAIR\nPLAY LOUD", Vector3(31.8, 3.0, 7.47), Color(0.8, 0.95, 1.0), 26, self)
	back2.rotation.y = PI
	back2.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_build_change_machine(Vector3(43.6, 0, -3.3))
	for st in [Vector3(36.4, 0, -2.2), Vector3(41.2, 0, -2.25), Vector3(38.4, 0, 6.2)]:
		_stool(st)


## A glass neon tube with chrome end caps. `axis_rot` turns the tube's +Y
## axis; `wall` (if non-zero) adds stand-off clips toward that direction.
func _neon_tube(pos: Vector3, length: float, axis_rot: Vector3, col: Color, r: float, wall: Vector3) -> void:
	var n := Node3D.new()
	n.position = pos
	n.rotation = axis_rot
	add_child(n)
	ArcadeArt.mi(n, ArcadeArt.cyl(r, r, length, 12), ArcadeArt.glow(col, 2.0), Vector3.ZERO)
	ArcadeArt.mi(n, ArcadeArt.cyl(r * 1.7, r * 1.7, length + 0.01, 12), ArcadeArt.glass(Color(col.r, col.g, col.b, 0.12)), Vector3.ZERO)
	for sy in [-0.5, 0.5]:
		ArcadeArt.mi(n, ArcadeArt.cyl(r * 1.9, r * 1.9, 0.08, 12), ArcadeArt.chrome(), Vector3(0, sy * length, 0))
	if wall != Vector3.ZERO:
		var local_wall := n.basis.inverse() * wall
		var clips := maxi(2, int(length / 1.6))
		for k in clips:
			var y := -length * 0.5 + (k + 0.5) * length / float(clips)
			ArcadeArt.mi(n, ArcadeArt.torus(r * 1.2, r * 1.9, 12, 6), ArcadeArt.chrome(), Vector3(0, y, 0))
			ArcadeArt.mi(n, ArcadeArt.cyl(0.005, 0.005, 0.06, 6), ArcadeArt.chrome(), Vector3(0, y, 0) + local_wall * 0.03, Basis.looking_at(local_wall, Vector3.UP if absf(local_wall.y) < 0.9 else Vector3.BACK).get_euler() + Vector3(PI / 2, 0, 0))


func _poster(pos: Vector3, rot_y: float, idx: int, size: Vector2, lit: bool) -> void:
	var n := Node3D.new()
	n.position = pos
	n.rotation.y = rot_y
	add_child(n)
	ArcadeArt.bbox(n, Vector3(size.x + 0.08, size.y + 0.08, 0.04), Vector3(0, 0, 0.0), ArcadeArt.chrome() if lit else ArcadeArt.gloss(Color(0.03, 0.03, 0.04), 0.2), 0.012)
	var tex := ArcadeArt.poster_tex(idx)
	# Matte print stock on the north wall keeps the little pictograms
	# visible under the purple fixtures.
	var mat := ArcadeArt.backlit(tex, 0.9) if lit else ArcadeArt.print_mat(tex, 0.35, 0.25)
	var pane := ArcadeArt.glass(Color(0.8, 0.9, 1.0, 0.05))
	if not lit and pos.z < 0:
		mat = mat.duplicate() as StandardMaterial3D
		mat.clearcoat_enabled = false
		mat.metallic_specular = 0.06
		mat.roughness = 0.87
		mat.emission_energy_multiplier = 0.16
		pane = pane.duplicate() as StandardMaterial3D
		pane.metallic_specular = 0.08
		pane.roughness = 0.62
	ArcadeArt.mi(n, ArcadeArt.quad(size), mat, Vector3(0, 0, 0.021))
	ArcadeArt.mi(n, ArcadeArt.quad(size), pane, Vector3(0, 0, 0.026))


## Coin/change machine: brushed steel, lit header, bill slot, buttons, cup.
func _build_change_machine(pos: Vector3) -> void:
	var n := Node3D.new()
	n.position = pos
	n.name = "ChangeMachine"
	add_child(n)
	ArcadeArt.collider(n, Vector3(0.62, 1.7, 0.46), Vector3(0, 0.85, 0))
	ArcadeArt.bbox(n, Vector3(0.62, 1.7, 0.46), Vector3(0, 0.85, 0), ArcadeArt.brushed(Color(0.6, 0.61, 0.65)), 0.03)
	ArcadeArt.bbox(n, Vector3(0.56, 0.24, 0.04), Vector3(0, 1.52, 0.23), ArcadeArt.gloss(Color(0.03, 0.03, 0.05)), 0.01)
	ArcadeArt.bbox(n, Vector3(0.5, 0.16, 0.01), Vector3(0, 1.52, 0.252), ArcadeArt.glow(Color(1, 0.75, 0.15), 1.6), 0.003)
	var l := HubFX.text(n, Vector3(0, 1.52, 0.26), "CHANGE", Color(0.15, 0.05, 0.0), 64, 0.0019)
	l.outline_size = 0
	# Bill acceptor with a green lit mouth, coin return buttons.
	ArcadeArt.bbox(n, Vector3(0.26, 0.2, 0.06), Vector3(0, 1.18, 0.24), ArcadeArt.gloss(Color(0.05, 0.05, 0.06), 0.25), 0.012)
	ArcadeArt.bbox(n, Vector3(0.18, 0.015, 0.02), Vector3(0, 1.21, 0.272), ArcadeArt.glow(Color(0.3, 1.0, 0.4), 2.5), 0.002)
	for k in 3:
		ArcadeArt.mi(n, ArcadeArt.cyl(0.022, 0.022, 0.02, 16), ArcadeArt.chrome(), Vector3(-0.1 + k * 0.1, 1.0, 0.24), Vector3(PI / 2, 0, 0))
		ArcadeArt.mi(n, ArcadeArt.cyl(0.015, 0.015, 0.012, 16), _cm_btn(k), Vector3(-0.1 + k * 0.1, 1.0, 0.252), Vector3(PI / 2, 0, 0))
	# Coin cup.
	ArcadeArt.bbox(n, Vector3(0.24, 0.16, 0.08), Vector3(0, 0.42, 0.24), ArcadeArt.gloss(Color(0.02, 0.02, 0.03), 0.3), 0.02)
	ArcadeArt.bbox(n, Vector3(0.2, 0.1, 0.02), Vector3(0, 0.4, 0.275), ArcadeArt.chrome(), 0.008)
	for k in 5:
		ArcadeArt.mi(n, ArcadeArt.cyl(0.014, 0.014, 0.003, 14), ArcadeArt.chrome(), Vector3(-0.06 + k * 0.03, 0.36, 0.25 + (k % 2) * 0.01), Vector3(0.2, 0, 0))
	for sx in [-0.27, 0.27]:
		for sy in [0.1, 1.62]:
			ArcadeArt.mi(n, ArcadeArt.cyl(0.008, 0.008, 0.005, 8), ArcadeArt.chrome(), Vector3(sx, sy, 0.232), Vector3(PI / 2, 0, 0))


func _cm_btn(k: int) -> Material:
	return ArcadeArt.glow([Color(1, 0.3, 0.2), Color(1, 0.85, 0.2), Color(0.3, 0.8, 1.0)][k] as Color, 1.4)


## Bar stool: chrome pole and foot ring, padded vinyl seat with piping.
func _stool(pos: Vector3) -> void:
	var n := Node3D.new()
	n.position = pos
	add_child(n)
	ArcadeArt.mi(n, ArcadeArt.cyl(0.2, 0.22, 0.03, 24), ArcadeArt.chrome(), Vector3(0, 0.05, 0))
	ArcadeArt.mi(n, ArcadeArt.cyl(0.025, 0.025, 0.62, 12), ArcadeArt.chrome(), Vector3(0, 0.37, 0))
	ArcadeArt.mi(n, ArcadeArt.torus(0.15, 0.17, 24, 6), ArcadeArt.chrome(), Vector3(0, 0.3, 0))
	var vinyl := StandardMaterial3D.new()
	vinyl.albedo_color = Color(0.75, 0.08, 0.2)
	vinyl.roughness = 0.3
	vinyl.clearcoat_enabled = true
	vinyl.clearcoat = 0.7
	ArcadeArt.mi(n, ArcadeArt.cyl(0.19, 0.18, 0.08, 24), vinyl, Vector3(0, 0.72, 0))
	ArcadeArt.mi(n, ArcadeArt.torus(0.175, 0.2, 28, 6), ArcadeArt.gloss(Color(0.95, 0.95, 0.95), 0.3), Vector3(0, 0.76, 0))
	ArcadeArt.mi(n, ArcadeArt.torus(0.165, 0.19, 28, 6), ArcadeArt.chrome(), Vector3(0, 0.68, 0))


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


func _build_cabinet(pos: Vector3, rot_y: float, gid: String, playable: bool, seed_value: int) -> void:
	var cab: Node3D = ArcadeCabinet.new()
	cab.position = pos
	cab.rotation.y = rot_y
	cab.name = "Cabinet_%s_%d" % [gid, seed_value]
	add_child(cab)
	cab.build(hub, gid, playable, seed_value)
	# The walking collider only reaches the control deck. Extend the
	# spring-arm coverage over the display, marquee and projecting lip.
	var upper := BoxShape3D.new()
	upper.size = Vector3(0.98, 1.44, 0.99)
	HubPilot.guard_camera(cab, upper, Vector3(0, 1.77, 0.085))
	all_cabinets.append(cab)
	var col := ArcadeLogic.game_color(gid)
	ArcadeWall.end_caps(cab, col, seed_value)
	var title := hub.add_sign(ArcadeLogic.game_title(gid), Vector3(0, 2.25, 0.31), Color(1, 1, 1), 22, cab)
	title.outline_modulate = col.darkened(0.6)
	if playable:
		cabinet_nodes[gid] = cab
		var it := HubInteractable.make("Play %s (%d Cr)" % [ArcadeLogic.game_title(gid).capitalize(), ArcadeLogic.PLAY_COST], open_cabinet.bind(gid), 1.4)
		it.position = Vector3(0, 1.0, 0.9)
		cab.add_child(it)
		cabinets[gid] = it
		cab.connect("game_finished", _on_game_finished)
		cab.connect("tickets_collected", func(_g: String, _n: int) -> void: _refresh_all())
	else:
		_add_npc(cab, Vector3(0, 0, 0.85), 0.0, seed_value, "player")


## Lit high-score board on the wall above a playable cabinet.
func _build_score_board(pos: Vector3, gid: String) -> void:
	var col := ArcadeLogic.game_color(gid)
	var b := Node3D.new()
	b.position = pos
	b.name = "Scores_" + gid
	add_child(b)
	var slate := ArcadeArt.matte(Color("15131f")).duplicate() as StandardMaterial3D
	slate.metallic_specular = 0.04
	slate.roughness = 0.94
	ArcadeArt.bbox(b, Vector3(2.5, 1.62, 0.06), Vector3(0, 3.48, 0.03), slate, 0.02)
	var tube := StandardMaterial3D.new()
	tube.albedo_color = col.darkened(0.55)
	tube.metallic_specular = 0.1
	tube.emission_enabled = true
	tube.emission = col
	tube.emission_energy_multiplier = 0.72
	_board_mats.append(tube)
	for y in [2.67, 4.29]:
		ArcadeArt.mi(b, ArcadeArt.cyl(0.02, 0.02, 2.5, 10), tube, Vector3(0, y, 0.08), Vector3(0, 0, PI / 2))
	for x in [-1.26, 1.26]:
		ArcadeArt.mi(b, ArcadeArt.cyl(0.02, 0.02, 1.62, 10), tube, Vector3(x, 3.48, 0.08))
		for y2 in [2.67, 4.29]:
			ArcadeArt.mi(b, ArcadeArt.sphere(0.04, 12), ArcadeArt.chrome(), Vector3(x, y2, 0.08))
	ArcadeArt.bbox(b, Vector3(2.3, 0.006, 0.01), Vector3(0, 3.82, 0.065), ArcadeArt.glow(col.darkened(0.2), 1.0), 0.0)
	var head := HubFX.text(b, Vector3(0, 4.1, 0.07), "%s  HIGH SCORES" % ArcadeLogic.game_title(gid), col.lightened(0.25), 40, 0.0042)
	head.outline_size = 8
	HubFX.text(b, Vector3(0, 3.92, 0.07), "%d TICKETS PER POINT" % int((ArcadeLogic.GAMES[gid] as Dictionary)["tickets_per_point"]), Color(1, 0.85, 0.4), 24, 0.0036)
	var rows := HubFX.text(b, Vector3(0, 3.32, 0.07), "", Color(0.92, 0.95, 1.0), 34, 0.0042)
	var mono := SystemFont.new()
	mono.font_names = PackedStringArray(["DejaVu Sans Mono", "Consolas", "Menlo", "monospace"])
	rows.font = mono
	rows.line_spacing = 2
	score_labels[gid] = rows


func scores_text(gid: String) -> String:
	var lines: Array[String] = []
	var tbl := ArcadeLogic.table(gid)
	var me := String(HubState.profile.get("callsign", "Rookie"))
	for i in tbl.size():
		var e: Dictionary = tbl[i]
		var nm := String(e["name"])
		lines.append("%d. %-13s %6d%s" % [i + 1, nm.substr(0, 13), int(e["score"]), " <" if nm == me else "  "])
	return "\n".join(lines)


func _refresh_all() -> void:
	for gid in score_labels:
		(score_labels[gid] as Label3D).text = scores_text(String(gid))
	if prizes:
		prizes.call("refresh")


func _on_game_finished(gid: String, score: int, result: Dictionary) -> void:
	_refresh_all()
	var rank := int(result.get("rank", -1))
	if rank >= 0:
		hub.announce("NEW HIGH SCORE #%d on %s  -  %d points!" % [rank + 1, ArcadeLogic.game_title(gid), score], 3.0, ArcadeLogic.game_color(gid).lightened(0.3))


func _build_jukebox(pos: Vector3) -> void:
	var root := Node3D.new()
	root.position = pos
	root.rotation.y = PI
	root.name = "Jukebox"
	add_child(root)
	_juke_root = root
	ArcadeArt.collider(root, Vector3(1.1, 1.5, 0.6), Vector3(0, 0.75, 0))
	# Arch-topped lacquered wood body (an extruded arch, 0.6 deep).
	var prof := PackedVector2Array([Vector2(-0.55, 0.0), Vector2(0.55, 0.0)])
	for k in 25:
		var a := float(k) / 24.0 * PI
		prof.append(Vector2(cos(a) * 0.55, 1.5 + sin(a) * 0.55))
	var body := Node3D.new()
	body.rotation.y = PI / 2
	root.add_child(body)
	var bmesh := ArcadeArt.extrude_zy(prof, 0.6, Rect2(-0.55, 0.0, 1.1, 2.05))
	var bmi := ArcadeArt.mi(body, bmesh, null, Vector3.ZERO)
	bmi.set_surface_override_material(0, ArcadeArt.wood())
	bmi.set_surface_override_material(1, ArcadeArt.wood())
	ArcadeArt.bbox(root, Vector3(1.16, 0.08, 0.64), Vector3(0, 0.04, 0), ArcadeArt.chrome(), 0.015)
	var ch := ArcadeArt.chrome()
	# Chrome arch tube + inner neon arch (pulses with the music).
	var neon_o := ArcadeArt.glow(Color(1, 0.6, 0.2), 2.0).duplicate() as StandardMaterial3D
	var neon_i := ArcadeArt.glow(Color(1, 0.3, 0.5), 2.0).duplicate() as StandardMaterial3D
	_juke_mats.append(neon_o)
	_juke_mats.append(neon_i)
	_arch(root, 0.52, 0.022, ch, 0.305, 0.0)
	_arch(root, 0.46, 0.02, neon_o, 0.31, 0.0)
	_arch(root, 0.41, 0.016, neon_i, 0.31, 0.0)
	_arch(root, 0.36, 0.012, ch, 0.305, 0.0)
	# Upper dome panel between the arches: backlit sunburst.
	var dome_m := ArcadeArt.backlit(ArcadeArt.marquee_art("stacker"), 0.7)
	var dome := ArcadeArt.mi(root, ArcadeArt.quad(Vector2(0.7, 0.24)), dome_m, Vector3(0, 1.84, 0.302))
	dome.name = "DomeArt"
	# Bubble tubes up both front edges.
	var liq := StandardMaterial3D.new()
	liq.albedo_color = Color(1, 0.5, 0.2)
	liq.emission_enabled = true
	liq.emission = Color(1, 0.5, 0.2)
	liq.emission_energy_multiplier = 0.9
	for sx in [-0.49, 0.49]:
		ArcadeArt.mi(root, ArcadeArt.cyl(0.026, 0.026, 1.3, 14), liq, Vector3(sx, 0.85, 0.3))
		ArcadeArt.mi(root, ArcadeArt.cyl(0.04, 0.04, 1.31, 14), ArcadeArt.glass(Color(1, 0.9, 0.8, 0.15)), Vector3(sx, 0.85, 0.3))
		for y in [0.2, 1.5]:
			ArcadeArt.mi(root, ArcadeArt.cyl(0.048, 0.048, 0.05, 16), ch, Vector3(sx, y, 0.3))
			ArcadeArt.mi(root, ArcadeArt.torus(0.04, 0.05, 16, 6), ch, Vector3(sx, y + (0.03 if y > 1.0 else -0.03), 0.3))
		for k in 7:
			var b := ArcadeArt.mi(root, ArcadeArt.sphere(0.011, 8), ArcadeArt.glow(Color(1, 0.95, 0.85), 2.5), Vector3(sx + randf_range(-0.01, 0.01), 0.25 + k * 0.18, 0.3))
			_bubbles.append(b)
	# Lower speaker: chrome lattice grille with lit columns in front.
	var lat := StandardMaterial3D.new()
	lat.albedo_texture = ArcadeArt.lattice_tex()
	lat.metallic = 0.8
	lat.roughness = 0.3
	lat.uv1_scale = Vector3(4, 3, 1)
	ArcadeArt.mi(root, ArcadeArt.quad(Vector2(0.86, 0.5)), lat, Vector3(0, 0.37, 0.302))
	for i in 6:
		var bar := StandardMaterial3D.new()
		var bc := Color.from_hsv(i / 6.0, 0.8, 1.0)
		bar.albedo_color = bc
		bar.emission_enabled = true
		bar.emission = bc
		bar.emission_energy_multiplier = 2.0
		var x := -0.36 + i * 0.144
		ArcadeArt.mi(root, ArcadeArt.cyl(0.022, 0.022, 0.46, 12), bar, Vector3(x, 0.37, 0.33))
		ArcadeArt.mi(root, ArcadeArt.cyl(0.03, 0.03, 0.02, 12), ch, Vector3(x, 0.61, 0.33))
		ArcadeArt.mi(root, ArcadeArt.cyl(0.03, 0.03, 0.02, 12), ch, Vector3(x, 0.13, 0.33))
		_juke_mats.append(bar)
	for y2 in [0.12, 0.635]:
		ArcadeArt.mi(root, ArcadeArt.cyl(0.014, 0.014, 0.9, 12), ch, Vector3(0, y2, 0.315), Vector3(0, 0, PI / 2))
	# Selection keys: one numbered push button per song.
	ArcadeArt.bbox(root, Vector3(0.86, 0.085, 0.03), Vector3(0, 0.695, 0.31), ArcadeArt.gloss(Color(0.03, 0.02, 0.02), 0.2), 0.008)
	var key_m := ArcadeArt.gloss(Color(0.95, 0.93, 0.86), 0.2)
	for i in SONGS.size():
		var kx := -0.33 + i * 0.11
		ArcadeArt.mi(root, ArcadeArt.torus(0.022, 0.03, 20, 6), ch, Vector3(kx, 0.695, 0.326), Vector3(PI / 2, 0, 0))
		var key := ArcadeArt.mi(root, ArcadeArt.cyl(0.021, 0.021, 0.022, 18), key_m, Vector3(kx, 0.695, 0.333), Vector3(PI / 2, 0, 0))
		var kl := HubFX.text(root, Vector3(kx, 0.695, 0.345), str(i + 1), Color(0.25, 0.05, 0.05), 28, 0.0013)
		kl.outline_size = 0
		var kc := HubClickable.make(root, Vector3(0.06, 0.06, 0.04), Vector3(kx, 0.695, 0.335), "Select %d: \"%s\"" % [i + 1, SONGS[i]], func(_b: int, _p: Vector3) -> void: play_song(i))
		kc.highlight = key
		kc.highlight_color = Color(1, 0.55, 0.2)
	# Record window: recessed bay, record rack, turntable, tone arm, glass.
	ArcadeArt.bbox(root, Vector3(0.52, 0.3, 0.02), Vector3(0, 1.62, 0.3), ArcadeArt.gloss(Color(0.02, 0.015, 0.02), 0.4), 0.004)
	var rack_m := ArcadeArt.gloss(Color(0.03, 0.03, 0.035), 0.2)
	for k in 9:
		for sx2 in [-1.0, 1.0]:
			var rx: float = sx2 * (0.125 + k * 0.014)
			ArcadeArt.mi(root, ArcadeArt.cyl(0.075 - k * 0.002, 0.075 - k * 0.002, 0.004, 20), rack_m, Vector3(rx, 1.6, 0.318), Vector3(0, 0, PI / 2))
			ArcadeArt.mi(root, ArcadeArt.cyl(0.026, 0.026, 0.005, 12), ArcadeArt.glow(Color.from_hsv(fmod(k * 0.13, 1.0), 0.6, 1.0), 0.6), Vector3(rx, 1.6, 0.318), Vector3(0, 0, PI / 2))
	ArcadeArt.mi(root, ArcadeArt.cyl(0.11, 0.11, 0.01, 28), ArcadeArt.brushed(), Vector3(0, 1.62, 0.31), Vector3(PI / 2, 0, 0))
	_juke_record = Node3D.new()
	_juke_record.position = Vector3(0, 1.62, 0.318)
	root.add_child(_juke_record)
	var rec := StandardMaterial3D.new()
	rec.albedo_texture = ArcadeArt.record_tex()
	rec.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
	rec.alpha_scissor_threshold = 0.5
	rec.roughness = 0.25
	rec.cull_mode = BaseMaterial3D.CULL_DISABLED
	ArcadeArt.mi(_juke_record, ArcadeArt.quad(Vector2(0.2, 0.2)), rec, Vector3.ZERO)
	ArcadeArt.mi(_juke_record, ArcadeArt.cyl(0.004, 0.004, 0.02, 8), ch, Vector3(0, 0, 0.005), Vector3(PI / 2, 0, 0))
	var arm := Node3D.new()
	arm.position = Vector3(0.11, 1.72, 0.33)
	arm.rotation.z = -0.65
	root.add_child(arm)
	ArcadeArt.mi(arm, ArcadeArt.cyl(0.016, 0.016, 0.02, 12), ch, Vector3.ZERO, Vector3(PI / 2, 0, 0))
	ArcadeArt.mi(arm, ArcadeArt.cyl(0.005, 0.005, 0.11, 8), ch, Vector3(0, -0.055, 0.004))
	ArcadeArt.bbox(arm, Vector3(0.016, 0.026, 0.012), Vector3(0, -0.115, 0.006), ArcadeArt.gloss(Color(0.05, 0.05, 0.05)), 0.003)
	var fw := 0.03
	for p in [[Vector3(0.52 + fw * 2, fw, 0.04), Vector3(0, 1.62 + 0.15 + fw / 2, 0.325)], [Vector3(0.52 + fw * 2, fw, 0.04), Vector3(0, 1.62 - 0.15 - fw / 2, 0.325)],
			[Vector3(fw, 0.3, 0.04), Vector3(-0.26 - fw / 2, 1.62, 0.325)], [Vector3(fw, 0.3, 0.04), Vector3(0.26 + fw / 2, 1.62, 0.325)]]:
		ArcadeArt.bbox(root, p[0], p[1], ch, 0.01)
	ArcadeArt.mi(root, ArcadeArt.quad(Vector2(0.52, 0.3)), ArcadeArt.glass(Color(0.9, 0.95, 1.0, 0.06)), Vector3(0, 1.62, 0.343))
	# Song list card (one clickable title per row) in a chrome frame.
	var card := RobotBuilder.add_box(root, Vector3(0.9, 0.62, 0.02), Vector3(0, 1.08, 0.305), Color(0.95, 0.9, 0.72))
	card.material_override = RobotBuilder.make_mat(Color(0.95, 0.9, 0.72), true, 0.35)
	for y3 in [0.765, 1.395]:
		ArcadeArt.mi(root, ArcadeArt.cyl(0.012, 0.012, 0.93, 12), ch, Vector3(0, y3, 0.318), Vector3(0, 0, PI / 2))
	for x3 in [-0.455, 0.455]:
		ArcadeArt.mi(root, ArcadeArt.cyl(0.012, 0.012, 0.64, 12), ch, Vector3(x3, 1.08, 0.318))
	_juke_now = HubFX.text(root, Vector3(0, 1.425, 0.32), "", Color(1, 0.95, 0.6), 24, 0.0016)
	for i in SONGS.size():
		var y := 1.33 - i * 0.075
		var row := HubFX.text(root, Vector3(0, y, 0.318), "", Color(0.2, 0.1, 0.1), 26, 0.0016)
		row.outline_size = 0
		_juke_rows.append(row)
		var hl := RobotBuilder.add_box(root, Vector3(0.84, 0.066, 0.004), Vector3(0, y, 0.316), Color(0.95, 0.9, 0.72))
		hl.material_override = card.material_override
		var c := HubClickable.make(root, Vector3(0.86, 0.07, 0.04), Vector3(0, y, 0.33), "Play \"%s\"" % SONGS[i], func(_b: int, _p: Vector3) -> void: play_song(i))
		c.highlight = hl
		c.highlight_color = Color(1, 0.55, 0.2)
		c.payload = i
		song_clicks.append(c)
	# Crown finial.
	ArcadeArt.mi(root, ArcadeArt.sphere(0.045, 16), ch, Vector3(0, 2.08, 0.0))
	ArcadeArt.mi(root, ArcadeArt.cyl(0.0, 0.03, 0.1, 12), ch, Vector3(0, 2.15, 0.0))
	var s := hub.add_sign("JUKEBOX", Vector3(0, 2.4, 0), Color(1, 0.85, 0.4), 36, root, true)
	s.outline_size = 8
	jukebox_it = HubInteractable.make("Jukebox (pick a song, free)", open_jukebox, 1.6)
	jukebox_it.position = Vector3(0, 1.0, 1.0)
	root.add_child(jukebox_it)
	_update_juke_card()


## Half-ring tube on the jukebox face (segments of cylinder along an arch).
func _arch(root: Node3D, r: float, thick: float, mat: Material, z: float, _unused: float) -> void:
	var n := 20
	for k in n:
		var a0 := float(k) / n * PI
		var a1 := float(k + 1) / n * PI
		var p0 := Vector3(cos(a0) * r, 1.5 + sin(a0) * r, z)
		var p1 := Vector3(cos(a1) * r, 1.5 + sin(a1) * r, z)
		var mid := (p0 + p1) * 0.5
		var seg := ArcadeArt.mi(root, ArcadeArt.cyl(thick, thick, p0.distance_to(p1) * 1.08, 10), mat, mid)
		seg.rotation.z = (a0 + a1) * 0.5
	for sx in [-r, r]:
		ArcadeArt.mi(root, ArcadeArt.cyl(thick, thick, 0.06, 10), mat, Vector3(sx, 1.47, z))


func _update_juke_card() -> void:
	_juke_now.text = "NOW PLAYING: %s" % SONGS[juke_song]
	for i in _juke_rows.size():
		var cur := i == juke_song
		_juke_rows[i].text = "%s %d  %s" % [">" if cur else " ", i + 1, SONGS[i]]
		_juke_rows[i].modulate = Color(0.85, 0.1, 0.25) if cur else Color(0.2, 0.1, 0.1)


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
	Hub.light(self, Vector3(22.5, 4.2, 2), MAGENTA, 2.2, 10).light_specular = 0.24
	Hub.light(self, Vector3(28.5, 4.0, -1.2), NEON_CYAN, 2.0, 9).light_specular = 0.24
	Hub.light(self, Vector3(38.5, 4.0, -1.2), PURPLE, 2.0, 9).light_specular = 0.24
	Hub.light(self, Vector3(42.0, 3.5, 2.2), Color(1, 0.75, 0.4), 2.0, 8).light_specular = 0.24
	Hub.light(self, Vector3(24.5, 3.0, 5.4), Color(1, 0.8, 0.9), 1.3, 6).light_specular = 0.24
	_juke_light = Hub.light(self, Vector3(29.5, 2.2, 6.0), Color(1, 0.6, 0.2), 1.5, 6)
	Hub.light(self, Vector3(18.4, 4.6, 2), MAGENTA, 2.0, 8)


# ------------------------------------------------------------ animation
var _gate := FarGate.new("arcade")


func _process(delta: float) -> void:
	_t += delta
	# A quarter rate while the pilot is far from the arcade (banked delta).
	var fd := _gate.step(hub, delta)
	if fd < 0.0:
		return
	delta = fd
	for cab in all_cabinets:
		cab.call("step", delta)
	if claw:
		claw.call("step", delta)
	if prizes:
		prizes.call("step", delta)
	for npc in _npcs:
		var parts: Dictionary = npc["parts"]
		var ph: float = npc["phase"]
		match String(npc["mode"]):
			"player":
				(parts["arm_l"] as Node3D).rotation.x = 1.15 + sin(_t * 7.0 + ph) * 0.08
				(parts["arm_r"] as Node3D).rotation.x = 1.0 + absf(sin(_t * 11.0 + ph)) * 0.2
				(parts["head"] as Node3D).rotation.x = -0.15 + sin(_t * 1.3 + ph) * 0.05
				(parts["torso"] as Node3D).rotation.z = sin(_t * 2.0 + ph) * 0.04
			_:
				(parts["head"] as Node3D).rotation.y = sin(_t * 0.8 + ph) * 0.35
				(parts["torso"] as Node3D).rotation.z = sin(_t * 1.5 + ph) * 0.03
				(parts["arm_l"] as Node3D).rotation.z = -0.15
	# Wanderer strolls along the aisle.
	if _wanderer:
		var span := 12.0
		var u := fmod(_t * 0.09, 2.0)
		var going := u < 1.0
		_wanderer.position.x = 25.0 + (u if going else 2.0 - u) * span
		_wanderer.rotation.y = -PI / 2 if going else PI / 2
		PilotModel.animate(_wanderer_parts, _t, 0.55)
	# Jukebox pulse (colours follow the current song's hue).
	var beat := pow(absf(sin(_t * PI * 2.0 * (0.8 + juke_song * 0.07))), 4.0)
	for i in _juke_mats.size():
		var m: StandardMaterial3D = _juke_mats[i]
		m.emission_energy_multiplier = 0.5 + 2.5 * absf(sin(_t * (3.0 + i * 0.7) + i))
		m.emission = Color.from_hsv(fmod(_juke_hue + i * 0.05 + sin(_t * 0.3) * 0.04, 1.0), 0.8, 1.0)
	if _juke_light:
		_juke_light.light_energy = 0.8 + 1.6 * beat
		_juke_light.light_color = Color.from_hsv(fmod(_juke_hue + sin(_t * 0.3) * 0.04, 1.0), 0.6, 1.0)
	if _juke_record:
		_juke_record.rotation.z -= delta * 3.5
	for i in _bubbles.size():
		var b := _bubbles[i]
		b.position.y += delta * (0.12 + 0.05 * float(i % 3))
		if b.position.y > 1.46:
			b.position.y = 0.24
	for m2 in _board_mats:
		(m2 as StandardMaterial3D).emission_energy_multiplier = 0.72 + 0.17 * beat
	# Neon sign flicker.
	if _sign:
		_sign_flicker -= delta
		if _sign_flicker < 0.0:
			_sign_flicker = randf_range(0.04, 0.12) if randf() < 0.25 else randf_range(1.5, 5.0)
			_sign.modulate = MAGENTA if randf() > 0.3 else MAGENTA.darkened(0.6)


# ------------------------------------------------------- in-world focus
## Walks up to a cabinet: the camera moves onto its screen. Returns the cabinet.
func open_cabinet(gid: String) -> Node3D:
	var cab: Node3D = cabinet_nodes.get(gid)
	if cab == null:
		return null
	_leave_active()
	active = cab
	cab.call("set_focused", true)
	hub.focus_view(self, cab.call("screen_view"), CAB_HINT % ArcadeLogic.PLAY_COST, _on_focus_exit, 0.8)
	return cab


func open_claw() -> void:
	_leave_active()
	active = claw
	claw.call("set_focused", true)
	hub.focus_view(self, claw.call("view"), CLAW_HINT % ArcadeLogic.CLAW_COST, _on_focus_exit, 0.8)


func open_prizes() -> void:
	_leave_active()
	active = prizes
	prizes.call("refresh")
	hub.focus_view(self, prizes.call("view"), "Click a prize to swap tickets for it     Esc: leave", _on_focus_exit, 0.8)
	prizes.call("say", "Welcome! You've got %d tickets. Point at what you like." % ArcadeLogic.tickets(), 3.0)


func open_jukebox() -> void:
	_leave_active()
	active = _juke_root
	var eye := _juke_root.to_global(Vector3(0, 1.4, 1.55))
	var at := _juke_root.to_global(Vector3(0, 1.22, 0.3))
	hub.focus_view(self, Hub.view(eye, at), "Click a song (or press 1-%d)     Esc: leave" % SONGS.size(), _on_focus_exit, 0.7)


## Plays a song: card, record and every light in the arcade change colour.
func play_song(i: int) -> void:
	juke_song = clampi(i, 0, SONGS.size() - 1)
	_juke_hue = fmod(0.07 + juke_song * 0.37, 1.0)
	_update_juke_card()
	hub.announce("Now playing: \"%s\"" % SONGS[juke_song], 2.2, Color.from_hsv(_juke_hue, 0.5, 1.0))
	if _juke_light:
		_juke_light.light_color = Color.from_hsv(_juke_hue, 0.6, 1.0)


## Kept for compatibility (old walk-up "next song").
func next_song() -> void:
	play_song((juke_song + 1) % SONGS.size())


func _leave_active() -> void:
	if active and active.has_method("set_focused"):
		active.call("set_focused", false)
	active = null


func _on_focus_exit() -> void:
	_leave_active()


func _unhandled_input(event: InputEvent) -> void:
	var k := event as InputEventKey
	if k and handle_key(k):
		get_viewport().set_input_as_handled()


## Forwards a key to whatever the camera is focused on. Returns true if used.
func handle_key(k: InputEventKey) -> bool:
	if hub == null or hub.focus_owner != self or active == null or k.echo:
		return false
	if k.keycode == KEY_ESCAPE:
		return false
	if active == _juke_root:
		if k.pressed and k.keycode >= KEY_1 and k.keycode < KEY_1 + SONGS.size():
			play_song(k.keycode - KEY_1)
			return true
		return false
	if active.has_method("key"):
		return bool(active.call("key", k.keycode, k.pressed))
	return false
