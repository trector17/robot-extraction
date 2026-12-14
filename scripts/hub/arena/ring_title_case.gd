class_name RingTitleCase
extends Node3D
## The title belt case by the Ranked Ring terminal (C94): a lit glass case on
## a steel plinth with your division's championship belt on a velvet stand,
## the champion's name plate under it, the season board (season, bout count,
## days left, your road to a title shot) and a trophy rail with a small
## buckle for every belt you have won. Walk up and press E to read last
## season's final standings off the board.
##
## The belt's metal follows the division (rusty iron, tin, blued iron, steel,
## brass) and gets a gold glow, your callsign and a spotlight once you hold
## it. Local frame: the visitor stands at +Z looking -Z.

const GOLD := Color(1.0, 0.8, 0.25)
const BELT_GOLD := Color(0.92, 0.55, 0.14)   # warm, so the cyan venue light doesn't turn it green
const PLINTH_H := 0.95
const CASE := Vector3(1.25, 0.72, 0.55)
## Plate metal per division (index = Fame rank): [colour, family].
const METALS := [
	[Color(0.45, 0.28, 0.16), "rust"],
	[Color(0.7, 0.72, 0.74), "steel"],
	[Color(0.32, 0.4, 0.55), "steel"],
	[Color(0.82, 0.84, 0.9), "steel"],
	[Color(0.86, 0.66, 0.3), "steel"],
]

var arena: Node3D
var hub: Hub
var interactable: HubInteractable
var belt: Node3D
var _plates: Array = []          # belt metal (re-tinted per division)
var _gem: MeshInstance3D
var _name_plate: Label3D
var _title_sign: Label3D
var _board: Label3D
var _rail: Node3D
var _spot: OmniLight3D
var _shown_key := ""
var _t := 0.0


func setup(p_arena: Node3D) -> void:
	arena = p_arena
	hub = arena.hub
	_build()
	interactable = HubInteractable.make("Title belt case: season standings", focus, 2.0)
	interactable.position = Vector3(0, 0, 1.0)
	add_child(interactable)
	refresh()


func view() -> Transform3D:
	return Hub.view(to_global(Vector3(0, 1.75, 1.9)), to_global(Vector3(0, 1.35, 0)))


func focus() -> void:
	refresh()
	hub.focus_view(self, view(), _hint(), Callable(), 0.8)


func _hint() -> String:
	var s: Dictionary = arena.state()
	var hist: Array = s["seasons"]
	if hist.is_empty():
		return "%s   Esc: leave" % RingTitles.season_line(s)
	var rep: Dictionary = hist[hist.size() - 1]
	return "%s   Esc: leave" % "   ".join(rep["lines"])


# ================================================================ refresh
func refresh() -> void:
	if _board == null:
		return
	var s: Dictionary = arena.state()
	RingTitles.sync(s)
	var rank := FameRank.rank()
	var div := FameRank.division(rank)
	var champ := RingTitles.champion_id(s, arena.pool)
	var mine := champ == RingTitles.YOU
	var champ_name := String(arena.player_name()) if mine else "VACANT"
	var ci: int = arena.rival_index(champ) if not mine else -1
	if ci >= 0:
		champ_name = String(arena.pool[ci]["name"])
	var belt_info: Dictionary = s["belt"]
	_title_sign.text = "%s TITLE" % div.to_upper()
	var plate := "CHAMPION\n%s" % champ_name.to_upper()
	if mine:
		plate += "\nDEFENSES %d" % int(belt_info.get("defenses", 0))
	elif ci >= 0:
		plate += "\nRATING %d" % int(arena.pool[ci]["elo"])
	_name_plate.text = plate
	_name_plate.modulate = GOLD if mine else Color(0.92, 0.9, 0.85)
	var lines: Array[String] = ["SEASON %d" % int((s["season"] as Dictionary)["n"]),
		"BOUT %d / %d    %d-%d" % [int(s["season"]["bouts"]), RingTitles.season_bouts(), int(s["season"]["wins"]), int(s["season"]["losses"])],
		"%d DAYS LEFT" % RingTitles.days_left(s),
		RingTitles.title_line(s)]
	var hist: Array = s["seasons"]
	if not hist.is_empty():
		var rep: Dictionary = hist[hist.size() - 1]
		lines.append("LAST: S%d  %d-%d  #%d  +%d Cr" % [int(rep["n"]), int(rep["wins"]), int(rep["losses"]), int(rep["place"]), int(rep["payout"])])
	_board.text = "\n".join(lines)
	_board.font_size = SignKit.fit_size(_board.text, 0.68 * SignKit.MARGIN, 0.44 * SignKit.MARGIN, 34, _board.pixel_size)
	_name_plate.font_size = SignKit.fit_size(_name_plate.text, 0.82 * SignKit.MARGIN, 0.24 * SignKit.MARGIN, 40, _name_plate.pixel_size)
	_title_sign.font_size = SignKit.fit_size(_title_sign.text, 1.5 * SignKit.MARGIN, 0.3 * SignKit.MARGIN, 64, _title_sign.pixel_size)
	_board.modulate = GOLD if RingTitles.shot_ready(s) or RingTitles.defense_due(s) else HubUI.CYAN
	var key := "%d|%s|%d" % [rank, champ, (s["belts"] as Array).size()]
	if key == _shown_key:
		return
	_shown_key = key
	var metal: Array = METALS[clampi(rank, 0, METALS.size() - 1)]
	for p in _plates:
		var m := RobotBuilder.make_mat(BELT_GOLD if mine else Color(metal[0]), false, 2.0, "paint" if mine else String(metal[1]))
		m.metallic = 0.3 if mine else 0.5
		m.roughness = 0.35 if mine else 0.5
		if mine:
			# a faint warm glow keeps the gold reading gold under the venue's cyan
			m.emission_enabled = true
			m.emission = BELT_GOLD
			m.emission_energy_multiplier = 0.35
		(p as MeshInstance3D).material_override = m
	var gm := RobotBuilder.make_mat(FameRank.color(rank).darkened(0.25), true, 0.6 if mine else 0.35)
	_gem.material_override = gm
	_spot.light_color = Color(1.0, 0.9, 0.78) if mine else FameRank.color(rank).lightened(0.3)
	_spot.light_energy = 2.4 if mine else 0.9
	_build_rail(s["belts"])


func _process(delta: float) -> void:
	_t += delta
	if belt:
		belt.rotation.y = sin(_t * 0.5) * 0.35


# =============================================================== building
func _build() -> void:
	var steel := Color(0.2, 0.21, 0.24)
	# plinth: dark steel with a brass kick plate and a gold trim line
	Hub.solid_box(self, Vector3(CASE.x + 0.15, PLINTH_H, CASE.z + 0.15), Vector3(0, PLINTH_H / 2, 0), Color(0.09, 0.09, 0.11))
	RobotBuilder.add_plate(self, Vector3(CASE.x + 0.2, 0.08, CASE.z + 0.2), Vector3(0, 0.04, 0), Color(0.5, 0.38, 0.18), "none")
	RobotBuilder.add_plate(self, Vector3(CASE.x + 0.2, 0.05, CASE.z + 0.2), Vector3(0, PLINTH_H - 0.025, 0), steel, "none")
	arena._neon(self, Vector3(CASE.x + 0.16, 0.02, 0.02), Vector3(0, PLINTH_H - 0.08, CASE.z / 2 + 0.085), GOLD)
	# riveted front panel
	RobotBuilder.add_plate(self, Vector3(CASE.x - 0.1, 0.5, 0.03), Vector3(0, 0.45, CASE.z / 2 + 0.08), Color(0.14, 0.13, 0.15), "none")
	for x in [-0.5, 0.5]:
		for y in [0.24, 0.66]:
			RobotBuilder.add_sphere(self, 0.015, Vector3(x, y, CASE.z / 2 + 0.1), Color(0.6, 0.55, 0.45))
	# glass case: steel corner posts and a frame, tinted glass panes
	var y0 := PLINTH_H
	for sx in [-1, 1]:
		for sz in [-1, 1]:
			RobotBuilder.add_rod(self, 0.02, CASE.y, Vector3(sx * CASE.x / 2, y0 + CASE.y / 2, sz * CASE.z / 2), Vector3.ZERO, steel.lightened(0.2))
	RobotBuilder.add_plate(self, Vector3(CASE.x + 0.06, 0.04, CASE.z + 0.06), Vector3(0, y0 + CASE.y + 0.02, 0), steel, "none")
	var glass := StandardMaterial3D.new()
	glass.albedo_color = Color(0.7, 0.85, 0.95, 0.12)
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.metallic = 0.2
	glass.roughness = 0.05
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	var pane := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = CASE - Vector3(0.02, 0.0, 0.02)
	pane.mesh = bm
	pane.material_override = glass
	pane.position = Vector3(0, y0 + CASE.y / 2, 0)
	pane.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(pane)
	# velvet cushion and an angled stand inside the case
	var velvet := RobotBuilder.make_mat(Color(0.42, 0.04, 0.1), false, 2.0, "cloth")
	var cushion := RobotBuilder.add_box(self, Vector3(0.9, 0.08, 0.38), Vector3(0, y0 + 0.04, 0), Color(0.42, 0.04, 0.1))
	cushion.material_override = velvet
	RobotBuilder.add_rod(self, 0.015, 0.22, Vector3(0, y0 + 0.17, -0.05), Vector3.ZERO, steel.lightened(0.3))
	belt = Node3D.new()
	belt.position = Vector3(0, y0 + 0.36, 0.0)
	belt.scale = Vector3.ONE * 1.3
	add_child(belt)
	_build_belt(belt)
	_spot = OmniLight3D.new()
	_spot.position = Vector3(0, y0 + CASE.y - 0.08, 0.1)
	_spot.omni_range = 1.4
	_spot.light_energy = 1.0
	add_child(_spot)
	# champion's name plate: engraved brass on the plinth front
	var np := RobotBuilder.add_plate(self, Vector3(0.82, 0.24, 0.025), Vector3(0, 0.68, CASE.z / 2 + 0.105), Color(0.55, 0.42, 0.2), "none")
	np.material_override = RobotBuilder.make_mat(Color(0.55, 0.42, 0.2), false, 2.0, "steel")
	_name_plate = SignKit.on_board(self, Transform3D(Basis(), Vector3(0, 0.68, CASE.z / 2 + 0.105)), Vector2(0.82, 0.24), 0.025, "CHAMPION\nVACANT",
		{"font_size": 40, "pixel": 0.0016, "color": Color(0.95, 0.92, 0.85), "outline": 4, "name": "ChampionPlate"})
	# title sign over the case
	var hdr := RobotBuilder.add_plate(self, Vector3(1.5, 0.3, 0.06), Vector3(0, y0 + CASE.y + 0.5, -0.1), Color(0.08, 0.08, 0.1), "none")
	hdr.material_override = RobotBuilder.make_mat(Color(0.08, 0.08, 0.1), false, 2.0, "paint")
	RobotBuilder.add_rod(self, 0.015, 0.4, Vector3(-0.6, y0 + CASE.y + 0.22, -0.1), Vector3.ZERO, steel)
	RobotBuilder.add_rod(self, 0.015, 0.4, Vector3(0.6, y0 + CASE.y + 0.22, -0.1), Vector3.ZERO, steel)
	arena._neon(self, Vector3(1.5, 0.02, 0.02), Vector3(0, y0 + CASE.y + 0.34, -0.06), GOLD)
	arena._neon(self, Vector3(1.5, 0.02, 0.02), Vector3(0, y0 + CASE.y + 0.66, -0.06), GOLD)
	_title_sign = SignKit.on_board(self, Transform3D(Basis(), Vector3(0, y0 + CASE.y + 0.5, -0.1)), Vector2(1.5, 0.3), 0.06, "SCRAP LEAGUE TITLE",
		{"font_size": 64, "pixel": 0.004, "color": GOLD, "outline": 8, "name": "TitleSign"})
	# season board: a small screen on an arm to the right of the case
	var arm := Node3D.new()
	arm.position = Vector3(CASE.x / 2 + 0.5, 0, 0)
	add_child(arm)
	RobotBuilder.add_rod(arm, 0.03, 1.4, Vector3(0, 0.7, -0.05), Vector3.ZERO, steel)
	RobotBuilder.add_plate(arm, Vector3(0.3, 0.04, 0.3), Vector3(0, 0.02, -0.05), steel, "none")
	var scr := RobotBuilder.add_plate(arm, Vector3(0.74, 0.5, 0.05), Vector3(0, 1.62, 0), Color(0.04, 0.05, 0.07), "none")
	scr.material_override = RobotBuilder.make_mat(Color(0.04, 0.05, 0.07), false, 2.0, "paint")
	RobotBuilder.add_box(arm, Vector3(0.68, 0.44, 0.005), Vector3(0, 1.62, 0.026), Color(0.01, 0.03, 0.05), true)
	arena._neon(arm, Vector3(0.74, 0.015, 0.015), Vector3(0, 1.88, 0.02), HubUI.CYAN)
	_board = SignKit.on_board(arm, Transform3D(Basis(), Vector3(0, 1.62, 0.005)), Vector2(0.68, 0.44), 0.05, "SEASON 1",
		{"font_size": 34, "pixel": 0.0012, "color": HubUI.CYAN, "outline": 3, "name": "SeasonBoard"})
	# trophy rail on the left: a buckle per belt won
	_rail = Node3D.new()
	_rail.position = Vector3(-CASE.x / 2 - 0.32, 0, 0)
	add_child(_rail)
	RobotBuilder.add_plate(_rail, Vector3(0.36, 1.3, 0.3), Vector3(0, 0.65, -0.05), Color(0.12, 0.1, 0.1), "none")
	arena._neon(_rail, Vector3(0.02, 1.2, 0.02), Vector3(0.17, 0.65, 0.11), GOLD.darkened(0.3))
	SignKit.on_board(_rail, Transform3D(Basis(), Vector3(0, 1.38, -0.05)), Vector2(0.36, 0.12), 0.3, "YOUR BELTS",
		{"font_size": 30, "pixel": 0.0014, "color": GOLD, "outline": 3, "name": "RailSign"})


## A championship belt: a leather strap curving back in a horseshoe, two side
## plates and a big centre plate with a gem in the division colour, studs
## round its rim and the division name stamped on.
func _build_belt(root: Node3D) -> void:
	var leather := RobotBuilder.make_mat(Color(0.1, 0.07, 0.06), false, 2.0, "rubber")
	var n := 11
	for i in n:
		var a := lerpf(-2.4, 2.4, float(i) / float(n - 1))
		var seg := MeshInstance3D.new()
		seg.mesh = MeshKit.bevel_box(Vector3(0.085, 0.13, 0.018), 0.004)
		seg.material_override = leather
		seg.position = Vector3(sin(a) * 0.3, 0, cos(a) * 0.14 - 0.02)
		seg.rotation.y = a
		root.add_child(seg)
		# stitching
		var st := RobotBuilder.add_box(root, Vector3(0.08, 0.006, 0.004), seg.position + Vector3(sin(a), 0, cos(a)) * 0.011 + Vector3(0, 0.055, 0), Color(0.75, 0.68, 0.5))
		st.rotation.y = a
		var sb := RobotBuilder.add_box(root, Vector3(0.08, 0.006, 0.004), seg.position + Vector3(sin(a), 0, cos(a)) * 0.011 - Vector3(0, 0.055, 0), Color(0.75, 0.68, 0.5))
		sb.rotation.y = a
	# side plates
	for sx in [-1.0, 1.0]:
		var a: float = sx * 1.05
		var sp := RobotBuilder.add_plate(root, Vector3(0.12, 0.15, 0.02), Vector3(sin(a) * 0.31, 0, cos(a) * 0.15 - 0.005), Color(0.7, 0.7, 0.7), "none")
		sp.rotation.y = a
		_plates.append(sp)
		var gs := RobotBuilder.add_sphere(root, 0.014, sp.position + Vector3(sin(a), 0, cos(a)) * 0.015, Color(0.9, 0.9, 0.95))
		gs.scale = Vector3(1, 1, 0.5)
	# centre plate: a wide shield with a raised rim and studs
	var cp := MeshInstance3D.new()
	cp.mesh = MeshKit.bevel_box(Vector3(0.3, 0.22, 0.03), 0.02)
	cp.position = Vector3(0, 0, 0.135)
	root.add_child(cp)
	_plates.append(cp)
	var rim := MeshInstance3D.new()
	rim.mesh = MeshKit.bevel_box(Vector3(0.22, 0.15, 0.02), 0.012)
	rim.position = Vector3(0, 0, 0.152)
	root.add_child(rim)
	_plates.append(rim)
	for k in 10:
		var a := TAU * float(k) / 10.0
		RobotBuilder.add_sphere(root, 0.009, Vector3(cos(a) * 0.125, sin(a) * 0.088, 0.155), Color(0.92, 0.92, 0.96))
	_gem = RobotBuilder.add_sphere(root, 0.032, Vector3(0, 0.012, 0.165), Color(0.8, 0.2, 0.9), true)
	_gem.scale = Vector3(1, 1, 0.55)
	var stamp := Label3D.new()
	stamp.text = "CHAMPION"
	stamp.font_size = 28
	stamp.pixel_size = 0.0011
	stamp.modulate = Color(0.12, 0.08, 0.04)
	stamp.outline_size = 0
	stamp.double_sided = false
	stamp.position = Vector3(0, -0.05, 0.164)
	root.add_child(stamp)


## A small gold buckle per belt you have won (newest on top), its division
## name and the defenses it saw.
func _build_rail(belts: Array) -> void:
	for c in _rail.get_children():
		if c.has_meta("trophy"):
			c.queue_free()
	var shown := belts.slice(maxi(0, belts.size() - 5))
	for i in shown.size():
		var e: Dictionary = shown[shown.size() - 1 - i]
		var y := 1.2 - i * 0.22
		var holder := Node3D.new()
		holder.set_meta("trophy", true)
		holder.position = Vector3(0, y, 0.11)
		_rail.add_child(holder)
		var lost := bool(e.get("lost", false))
		var b := RobotBuilder.add_plate(holder, Vector3(0.14, 0.1, 0.02), Vector3(-0.06, 0, 0), BELT_GOLD.darkened(0.35) if lost else BELT_GOLD, "none")
		b.material_override = RobotBuilder.make_mat(BELT_GOLD.darkened(0.35) if lost else BELT_GOLD, false, 2.0, "paint")
		(b.material_override as StandardMaterial3D).metallic = 0.3
		RobotBuilder.add_box(holder, Vector3(0.28, 0.04, 0.012), Vector3(-0.02, 0, -0.012), Color(0.1, 0.07, 0.06))
		var l := HubFX.text(holder, Vector3(0.1, 0, 0.02), "%s\nS%d  %dD" % [String(e["div"]).replace(" League", "").to_upper(), int(e["season"]), int(e.get("defenses", 0))],
			Color(0.95, 0.9, 0.75), 18, 0.0012)
		l.double_sided = false
