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


func setup(p_hub: Hub) -> void:
	hub = p_hub
	_build_shell()
	_build_sign()
	var cab_x := [25.0, 29.0, 33.0]
	for i in ArcadeLogic.GAME_ORDER.size():
		var gid: String = ArcadeLogic.GAME_ORDER[i]
		_build_cabinet(Vector3(cab_x[i], 0, -3.1), 0.0, gid, true, 100 + i)
		_build_score_board(Vector3(cab_x[i], 0, -3.55), gid)
	# Decorative cabinets with regulars playing.
	_build_cabinet(Vector3(37.0, 0, -3.1), 0.0, "core", false, 200)
	_build_cabinet(Vector3(40.6, 0, -3.1), 0.0, "stacker", false, 201)
	_build_cabinet(Vector3(35.5, 0, 7.1), PI, "rivet", false, 202)
	_build_cabinet(Vector3(39.0, 0, 7.1), PI, "stacker", false, 203)
	prizes = ArcadePrizes.new()
	prizes.name = "PrizeCounter"
	add_child(prizes)
	prize_it = prizes.build(hub)
	prize_it.action = open_prizes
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
	_build_jukebox(JUKE_POS)
	_build_crowd()
	_build_lights()
	_refresh_all()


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
	hub.add_sign("HIGH SCORES WIN TICKETS", Vector3(29, 4.72, -3.55), Color(1, 0.9, 0.4), 40, self)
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


func _build_cabinet(pos: Vector3, rot_y: float, gid: String, playable: bool, seed_value: int) -> void:
	var cab: Node3D = ArcadeCabinet.new()
	cab.position = pos
	cab.rotation.y = rot_y
	cab.name = "Cabinet_%s_%d" % [gid, seed_value]
	add_child(cab)
	cab.build(hub, gid, playable, seed_value)
	all_cabinets.append(cab)
	var col := ArcadeLogic.game_color(gid)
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
	RobotBuilder.add_box(b, Vector3(2.5, 1.62, 0.06), Vector3(0, 3.48, 0.03), Color(0.03, 0.03, 0.05))
	for y in [2.67, 4.29]:
		var bar := RobotBuilder.add_box(b, Vector3(2.56, 0.04, 0.05), Vector3(0, y, 0.07), col, true)
		_board_mats.append(bar.material_override)
	for x in [-1.26, 1.26]:
		var bar2 := RobotBuilder.add_box(b, Vector3(0.04, 1.62, 0.05), Vector3(x, 3.48, 0.07), col, true)
		_board_mats.append(bar2.material_override)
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
	Hub.solid_box(root, Vector3(1.1, 1.5, 0.6), Vector3(0, 0.75, 0), Color(0.35, 0.12, 0.08))
	RobotBuilder.add_cylinder(root, 0.55, 0.6, Vector3(0, 1.5, 0), Vector3(PI / 2, 0, 0), Color(0.4, 0.15, 0.1))
	for i in 6:
		var bar := RobotBuilder.add_box(root, Vector3(0.07, 0.62, 0.05), Vector3(-0.42 + i * 0.168, 0.42, 0.31), Color.from_hsv(i / 6.0, 0.8, 1.0), true)
		_juke_mats.append(bar.material_override)
	for k in 2:
		var arc := RobotBuilder.add_box(root, Vector3(1.0 - k * 0.12, 0.04, 0.05), Vector3(0, 1.82 + k * 0.1, 0.31), Color(1, 0.8, 0.3), true)
		_juke_mats.append(arc.material_override)
	# Spinning record behind a little window.
	RobotBuilder.add_box(root, Vector3(0.44, 0.24, 0.02), Vector3(0, 1.62, 0.3), Color(0.05, 0.04, 0.05))
	_juke_record = Node3D.new()
	_juke_record.position = Vector3(0, 1.62, 0.315)
	root.add_child(_juke_record)
	RobotBuilder.add_cylinder(_juke_record, 0.1, 0.006, Vector3.ZERO, Vector3(PI / 2, 0, 0), Color(0.04, 0.04, 0.05))
	RobotBuilder.add_cylinder(_juke_record, 0.035, 0.008, Vector3.ZERO, Vector3(PI / 2, 0, 0), Color(1, 0.3, 0.3))
	RobotBuilder.add_box(_juke_record, Vector3(0.015, 0.03, 0.01), Vector3(0, 0.02, 0.006), Color(1, 1, 1))
	# Song list card: one clickable title per row.
	var card := RobotBuilder.add_box(root, Vector3(0.9, 0.62, 0.02), Vector3(0, 1.08, 0.305), Color(0.95, 0.9, 0.72))
	card.material_override = RobotBuilder.make_mat(Color(0.95, 0.9, 0.72), true, 0.35)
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
	var s := hub.add_sign("JUKEBOX", Vector3(0, 2.4, 0), Color(1, 0.85, 0.4), 36, root, true)
	s.outline_size = 8
	jukebox_it = HubInteractable.make("Jukebox (pick a song, free)", open_jukebox, 1.6)
	jukebox_it.position = Vector3(0, 1.0, 1.0)
	root.add_child(jukebox_it)
	_update_juke_card()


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
	Hub.light(self, Vector3(22.5, 4.2, 2), MAGENTA, 2.2, 10)
	Hub.light(self, Vector3(28.5, 4.0, -1.2), NEON_CYAN, 2.0, 9)
	Hub.light(self, Vector3(38.5, 4.0, -1.2), PURPLE, 2.0, 9)
	Hub.light(self, Vector3(42.0, 3.5, 2.2), Color(1, 0.75, 0.4), 2.0, 8)
	Hub.light(self, Vector3(24.5, 3.0, 5.4), Color(1, 0.8, 0.9), 1.3, 6)
	_juke_light = Hub.light(self, Vector3(29.5, 2.2, 6.0), Color(1, 0.6, 0.2), 1.5, 6)
	Hub.light(self, Vector3(18.4, 4.6, 2), MAGENTA, 2.0, 8)


# ------------------------------------------------------------ animation
func _process(delta: float) -> void:
	_t += delta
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
	for m2 in _board_mats:
		(m2 as StandardMaterial3D).emission_energy_multiplier = 1.2 + 0.5 * beat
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
