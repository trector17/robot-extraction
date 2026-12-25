class_name PlazaDecor
extends Node3D
## Plaza set dressing and ambience: the legendary robot statue on its plinth
## with rotating lights, the holographic ad billboard, the news ticker on the
## Base facade, benches, planters, food cart, newsstand, steam vents, hover
## drones, sparking junction boxes, neon flicker and the animated sky glow.
## Static geometry is built once; _process only animates a handful of nodes.

const Furniture := preload("res://scripts/hub/districts/street_furniture.gd")
const Finish := preload("res://scripts/hub/visual/hub_finish.gd")

const STATUE_POS := Vector3(0, 0, -7)
const STATUE_LOADOUT := {
	"chassis": "siege_body", "legs": "walker_legs",
	"weapon_l": "slug_cannon", "weapon_r": "power_fist", "core": "overclock_core",
}
const BRONZE := Color(0.72, 0.48, 0.24)
const NEON_PINK := Color(1.0, 0.25, 0.7)
const NEON_VIOLET := Color(0.6, 0.35, 1.0)
const PLAQUE_Y := 0.72
const PLAQUE_LORE := "A siege-walker built from a single salvage run that its pilot, Hollis \"Tusk\" Varga, dragged home through a three-day dust storm. Forty fights, forty wins, and not one part lost to the scrap pile.\n\nWhen Varga retired, the bot was cast in bronze where the old extraction beacon once stood, so every pilot leaving for the Yard walks past it.\n\n\"Bring it home. All of it.\""

const ADS: Array[Dictionary] = [
	{"title": "LUCKY BOLT CASINO", "sub": "Spin the reels. Down the Neon Strip, west.", "color": Color(1.0, 0.8, 0.2)},
	{"title": "TONIGHT IN THE RING", "sub": "%s  vs  %s   - place your bets", "color": Color(1.0, 0.35, 0.25)},
	{"title": "ARCADE OPEN 24/7", "sub": "Beat the high score. Market Street, east.", "color": Color(0.45, 1.0, 0.6)},
	{"title": "VENDOR ROW DEALS", "sub": "Fresh salvage, paint and gear. Haggle hard.", "color": Color(0.4, 0.9, 1.0)},
	{"title": "EXTRACT OR LOSE IT", "sub": "Scrapline Salvage Authority reminds all pilots.", "color": Color(1.0, 0.62, 0.15)},
]
const FIGHTERS: Array[String] = ["GRINDER MK2", "LADY VOLT", "RUST BARON", "TIN SAINT", "HAMMERJAW", "SLOWPOKE", "NEON WIDOW", "KILOWATT KID"]
const NEWS: Array[String] = [
	"Outer Yard scrap prices up 4% after a quiet week",
	"Salvage Authority: extraction beacons recalibrated, fewer dead zones",
	"Rogue harvester swarm sighted near the old rail yard - pilots advised to travel heavy",
	"Arena champion Brass Tusk statue polished for the 10th anniversary",
	"Lucky Bolt Casino reports record jackpot, winner remains anonymous",
	"Mystic-tier core recovered intact by rookie pilot - experts stunned",
	"Power rationing in the lower stacks continues through the week",
	"Junkyard bots remain free for every registered pilot, says the Authority",
	"Noodle cart prices unchanged for 300 days and counting",
	"Weather: acid drizzle over the Yard, clear skies over Scrapline",
]

var hub: Hub
var crowd: PlazaCrowd
var statue_root: Node3D
var plinth_lights: Node3D
var billboard_title: Label3D
var billboard_sub: Label3D
var billboard_screen: StandardMaterial3D
var billboard_light: OmniLight3D
var ad_index: int = 0
var ticker: Label3D
var ticker_text: String = ""
var ticker_pos: float = 0.0
var ticker_spans: Array = []   # C96: [{start, end, kind}] headline spans in ticker_text
var ticker_kind: String = ""   # kind of the headline under the board's centre
var ticker_live: Label3D
var neon_sign: Label3D
var drones: Array[Dictionary] = []    # {node, blink, center, radius, height, angle, speed}
var neons: Array[Dictionary] = []     # {mat, energy, off}
var vents: Array[Dictionary] = []     # {puff, timer}
var sparks: Array[Dictionary] = []    # {fx, box_mat, timer}
var sky_glows: Array[Dictionary] = [] # {mat, base, phase}
var searchlights: Array[Node3D] = []
var plaque_lore: Label3D
var plaque_center: Vector3
var bench_mesh: ArrayMesh
var planter_mesh: ArrayMesh
var planter_count := 0
var benches: Array[Dictionary] = []   # {pos, rot, node}
var cook: Node3D
var rng := RandomNumberGenerator.new()
var _t: float = 0.0
var _ad_t: float = 0.0
const AD_SECONDS := 6.0
const TICKER_WIDTH := 46
const TICKER_SPEED := 7.0


func build(p_hub: Hub, p_crowd: PlazaCrowd) -> void:
	hub = p_hub
	crowd = p_crowd
	rng.seed = 9031
	_build_statue()
	_build_billboard()
	_build_facade()
	_build_furniture()
	_build_vents()
	_build_sparks()
	_build_drones()
	_build_sky()
	for z in [-20, -8, 4]:
		for x in [-16, 16]:
			crowd.add_obstacle(Vector3(x, 0, z), 0.3)


# ---------------------------------------------------------------- statue
func _build_statue() -> void:
	var root := Node3D.new()
	root.name = "Statue"
	root.position = STATUE_POS
	add_child(root)
	var stone := Color(0.32, 0.31, 0.3)
	Hub.solid_box(root, Vector3(3.6, 1.2, 3.6), Vector3(0, 0.6, 0), stone)
	RobotBuilder.add_box(root, Vector3(4.2, 0.25, 4.2), Vector3(0, 0.12, 0), stone.darkened(0.25))
	RobotBuilder.add_box(root, Vector3(3.8, 0.12, 3.8), Vector3(0, 1.26, 0), stone.lightened(0.15))
	var trim := RobotBuilder.add_box(root, Vector3(4.25, 0.05, 4.25), Vector3(0, 0.27, 0), HubUI.ACCENT, true)
	_add_neon(trim.material_override as StandardMaterial3D)
	# Bronze plaque on the south face (towards the Base door), with the lore
	# engraved on it. Readable up close (walk up and press E).
	RobotBuilder.add_box(root, Vector3(2.7, 0.86, 0.06), Vector3(0, PLAQUE_Y, 1.82), BRONZE.darkened(0.45))
	var face := RobotBuilder.add_box(root, Vector3(2.56, 0.74, 0.03), Vector3(0, PLAQUE_Y, 1.85), BRONZE.darkened(0.1))
	var fm := face.material_override as StandardMaterial3D
	fm.metallic = 0.7
	fm.roughness = 0.4
	fm.emission_enabled = true
	fm.emission = BRONZE.darkened(0.55)
	fm.emission_energy_multiplier = 0.5
	for sx in [-1.2, 1.2]:
		for sy in [-0.31, 0.31]:
			RobotBuilder.add_cylinder(root, 0.018, 0.03, Vector3(sx, PLAQUE_Y + sy, 1.87), Vector3(PI / 2, 0, 0), BRONZE.lightened(0.2))
	# Polished raised letters with a dark engraved edge.
	var letter := Color(1.0, 0.86, 0.56)
	var edge := Color(0.16, 0.08, 0.02, 0.95)
	var pl := hub.add_sign("BRASS TUSK", Vector3(0, PLAQUE_Y + 0.27, 1.875), letter, 64, root)
	pl.pixel_size = 0.0022
	pl.outline_size = 8
	pl.outline_modulate = edge
	var pl2 := hub.add_sign("ARENA CHAMPION OF THE SECOND ERA", Vector3(0, PLAQUE_Y + 0.185, 1.875), letter.darkened(0.08), 28, root)
	pl2.pixel_size = 0.0018
	pl2.outline_size = 6
	pl2.outline_modulate = edge
	plaque_lore = hub.add_sign(PLAQUE_LORE, Vector3(0, PLAQUE_Y - 0.06, 1.875), letter.darkened(0.12), 30, root)
	plaque_lore.pixel_size = 0.00125
	plaque_lore.width = 1900
	plaque_lore.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	plaque_lore.outline_size = 6
	plaque_lore.outline_modulate = edge
	plaque_lore.line_spacing = 2
	plaque_center = STATUE_POS + Vector3(0, PLAQUE_Y, 1.875)

	statue_root = Node3D.new()
	statue_root.name = "Robot"
	statue_root.position = Vector3(0, 1.32, 0)
	statue_root.rotation.y = PI   # faces the Base door
	statue_root.scale = Vector3.ONE * 1.6
	root.add_child(statue_root)
	RobotBuilder.build(statue_root, STATUE_LOADOUT, "player")
	_bronze(statue_root)
	# Pose: cannon raised to the sky.
	var wl := statue_root.get_node_or_null("weapon_l") as Node3D
	if wl:
		wl.rotation.x = 0.7

	plinth_lights = Node3D.new()
	plinth_lights.position = Vector3(0, 0.6, 0)
	root.add_child(plinth_lights)
	# Keep the paired orbiting colours on the bronze, while avoiding a
	# reflected white disk across the pilot's approach and reading position.
	var shades := Finish.new()
	for i in 2:
		var ang := PI * i
		var p := Vector3(cos(ang), 0, sin(ang)) * 2.6
		var c := HubUI.ACCENT if i == 0 else HubUI.CYAN
		var l := Hub.light(plinth_lights, p + Vector3(0, 0.4, 0), c, 1.4, 8)
		l.light_specular = 0.03
		l.shadow_enabled = false
		shades.box(Vector3(0.18, 0.15, 0.18), p, c, Vector3.ZERO, "lamp")
		for y in [-0.093, 0.093]:
			shades.box(Vector3(0.225, 0.043, 0.225), p + Vector3.UP * y, BRONZE.darkened(0.32))
	# Direct mesh child so the existing plaque close-up can hide the shades.
	shades.build(plinth_lights, "PlinthDiffusers")
	crowd.add_obstacle(STATUE_POS, 3.1)


func _bronze(n: Node) -> void:
	for c in n.get_children():
		if c is MeshInstance3D:
			var mi := c as MeshInstance3D
			var old := mi.material_override as StandardMaterial3D
			var m := StandardMaterial3D.new()
			var base: Color = mi.get_meta("base_color", BRONZE)
			m.albedo_color = BRONZE.lerp(base, 0.18)
			m.metallic = 0.85
			m.roughness = 0.35
			if old and old.emission_enabled:
				m.albedo_color = Color(1.0, 0.75, 0.3)
				m.emission_enabled = true
				m.emission = Color(1.0, 0.7, 0.25)
				m.emission_energy_multiplier = 2.0
			mi.material_override = m
		_bronze(c)


# ------------------------------------------------------------- billboard
func _build_billboard() -> void:
	var bb := Node3D.new()
	bb.name = "Billboard"
	bb.position = Vector3(-12, 0, -19.5)
	var d := Vector3(0, 0, -5) - bb.position
	bb.rotation.y = atan2(d.x, d.z)
	add_child(bb)
	Hub.solid_box(bb, Vector3(0.6, 5.6, 0.6), Vector3(0, 2.8, 0), Color(0.16, 0.16, 0.19))
	RobotBuilder.add_box(bb, Vector3(1.6, 0.3, 1.6), Vector3(0, 0.15, 0), Color(0.12, 0.12, 0.14))
	RobotBuilder.add_box(bb, Vector3(7.4, 0.15, 0.3), Vector3(0, 5.6, 0), Color(0.18, 0.18, 0.2))
	for sx in [-3.6, 3.6]:
		var e := RobotBuilder.add_box(bb, Vector3(0.1, 4.0, 0.1), Vector3(sx, 7.6, 0), HubUI.CYAN, true)
		_add_neon(e.material_override as StandardMaterial3D)
	var screen := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = Vector2(7.0, 3.8)
	screen.mesh = q
	screen.position = Vector3(0, 7.6, 0)
	billboard_screen = StandardMaterial3D.new()
	billboard_screen.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	billboard_screen.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	billboard_screen.cull_mode = BaseMaterial3D.CULL_DISABLED
	billboard_screen.albedo_color = Color(0.2, 0.6, 1.0, 0.25)
	screen.material_override = billboard_screen
	bb.add_child(screen)
	billboard_title = hub.add_sign("", Vector3(0, 8.4, 0.05), Color.WHITE, 110, bb)
	billboard_sub = hub.add_sign("", Vector3(0, 7.2, 0.05), Color.WHITE, 44, bb)
	billboard_sub.width = 640
	billboard_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	billboard_light = Hub.light(bb, Vector3(0, 7.0, 2.0), Color.WHITE, 1.5, 9)
	crowd.add_obstacle(bb.position, 0.8)
	show_ad(0)


func show_ad(i: int) -> void:
	ad_index = posmod(i, ADS.size())
	var ad: Dictionary = ADS[ad_index]
	var c: Color = ad["color"]
	billboard_title.text = String(ad["title"])
	var sub := String(ad["sub"])
	if sub.contains("%s"):
		var a := FIGHTERS[rng.randi_range(0, FIGHTERS.size() - 1)]
		var b := FIGHTERS[rng.randi_range(0, FIGHTERS.size() - 1)]
		while b == a:
			b = FIGHTERS[rng.randi_range(0, FIGHTERS.size() - 1)]
		sub = sub % [a, b]
	billboard_sub.text = sub
	billboard_title.modulate = c
	billboard_sub.modulate = c.lightened(0.4)
	billboard_screen.albedo_color = Color(c.r * 0.5, c.g * 0.5, c.b * 0.5, 0.28)
	billboard_light.light_color = c


# ---------------------------------------------------------------- facade
func _build_facade() -> void:
	# News ticker board on top of the Base front wall, readable from the plaza.
	var z := 11.72
	RobotBuilder.add_box(self, Vector3(15, 0.9, 0.2), Vector3(0, 6.65, z + 0.05), Color(0.04, 0.04, 0.06))
	for y in [6.17, 7.13]:
		var e := RobotBuilder.add_box(self, Vector3(15, 0.05, 0.05), Vector3(0, y, z - 0.08), HubUI.ACCENT, true)
		_add_neon(e.material_override as StandardMaterial3D)
	ticker = hub.add_sign("", Vector3(0, 6.65, z - 0.1), Color(1.0, 0.85, 0.35), 48, self)
	ticker.rotation.y = PI
	ticker.outline_size = 0
	# C96: "LIVE" tag on the left end of the board.
	var tag_x := 6.85
	RobotBuilder.add_box(self, Vector3(1.1, 0.62, 0.06), Vector3(tag_x, 6.65, z - 0.08), Color(0.55, 0.06, 0.05), true)
	ticker_live = hub.add_sign("LIVE", Vector3(tag_x, 6.65, z - 0.13), Color(1.0, 0.92, 0.85), 40, self)
	ticker_live.rotation.y = PI
	ticker_live.outline_size = 0
	refresh_ticker()
	# Big neon city name above.
	neon_sign = hub.add_sign("SCRAPLINE", Vector3(0, 8.3, z), NEON_PINK, 220, self)
	neon_sign.rotation.y = PI
	var l := Hub.light(self, Vector3(0, 8.0, z - 1.5), NEON_PINK, 1.2, 10)
	l.shadow_enabled = false
	# Neon strips framing the door.
	for sx in [-2.35, 2.35]:
		var e := RobotBuilder.add_box(self, Vector3(0.08, 3.9, 0.08), Vector3(sx, 2.0, z - 0.05), NEON_VIOLET, true)
		_add_neon(e.material_override as StandardMaterial3D)
	for sx in [-9.0, 9.0]:
		var e := RobotBuilder.add_box(self, Vector3(6.0, 0.08, 0.08), Vector3(sx, 3.2, z - 0.05), HubUI.CYAN, true)
		_add_neon(e.material_override as StandardMaterial3D)


## C96: rebuilds the scroll from real events (NewsWire). Called on build and
## each time the scroll wraps, so a Ring result or casino win made this
## visit shows up on the next pass.
func refresh_ticker() -> void:
	var t := NewsWire.ticker()
	ticker_text = String(t["text"])
	ticker_spans = t["spans"]
	if ticker_text == "":
		ticker_text = "   +++   ".join(NEWS) + "   +++   "
		ticker_spans = []
	ticker_pos = 0.0
	_update_ticker()


func _update_ticker() -> void:
	var n := ticker_text.length()
	var start := int(ticker_pos) % n
	var s := ticker_text.substr(start, TICKER_WIDTH)
	if s.length() < TICKER_WIDTH:
		s += ticker_text.substr(0, TICKER_WIDTH - s.length())
	ticker.text = s
	# The LEDs take the colour of the headline crossing the middle.
	var kind := NewsWire.kind_at(ticker_spans, (start + TICKER_WIDTH / 2) % n)
	if kind != ticker_kind:
		ticker_kind = kind
		ticker.modulate = NewsWire.color(kind)


# ------------------------------------------------------------- furniture
func _build_furniture() -> void:
	# Benches facing the statue and two by the Base.
	_bench(Vector3(-6, 0, -7), PI / 2)
	_bench(Vector3(6, 0, -7), -PI / 2)
	_bench(Vector3(9, 0, 10.2), 0.0)
	_bench(Vector3(12.5, 0, 10.2), 0.0)
	for p in [Vector3(-4, 0, -11), Vector3(4, 0, -11), Vector3(-4, 0, -3), Vector3(4, 0, -3), Vector3(-17, 0, 10)]:   # (17, 0, 10) removed: it sat on the Pilot Bay walkway
		_planter(p)
	_food_cart(Vector3(-11, 0, 6.5))
	_newsstand(Vector3(10.5, 0, -17.5))
	_bookie_podium(Vector3(-16.5, 0, -16))
	# Crates and a toolbox near the Base door (Mira's corner).
	for c in [[Vector3(6.0, 0.4, 10.6), 0.8], [Vector3(6.9, 0.3, 10.9), 0.6], [Vector3(6.3, 1.0, 10.7), 0.45]]:
		var b := RobotBuilder.add_box(self, Vector3.ONE * float(c[1]), c[0], Color(0.4, 0.3, 0.18))
		b.rotation.y = rng.randf_range(-0.4, 0.4)
	RobotBuilder.add_box(self, Vector3(0.7, 0.35, 0.35), Vector3(3.4, 0.18, 10.9), Color(0.75, 0.15, 0.12))
	crowd.add_obstacle(Vector3(6.4, 0, 10.7), 1.0)


func _fitting(node: Node3D, label: String, mesh: ArrayMesh) -> void:
	var item := MeshInstance3D.new()
	item.mesh = mesh
	item.name = label
	item.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	item.set_meta("no_auto_surface", true)
	node.add_child(item)


func _bench(pos: Vector3, rot: float) -> void:
	var b := Node3D.new()
	b.name = "Bench%d" % benches.size()
	b.position = pos
	b.rotation.y = rot
	add_child(b)
	benches.append({"pos": pos, "rot": rot, "node": b})
	var metal := Color(0.18, 0.18, 0.2)
	Hub.solid_box(b, Vector3(2.0, 0.45, 0.6), Vector3(0, 0.22, 0), metal)
	if bench_mesh == null:
		bench_mesh = Furniture.bench(true)
	_fitting(b, "PlazaSlats", bench_mesh)
	crowd.add_obstacle(pos, 1.2)


func _planter(pos: Vector3) -> void:
	var p := Node3D.new()
	p.position = pos
	add_child(p)
	Hub.solid_box(p, Vector3(1.1, 0.6, 1.1), Vector3(0, 0.3, 0), Color(0.25, 0.25, 0.27))
	if planter_mesh == null:
		planter_mesh = Furniture.planter(true)
	_fitting(p, "PlazaRim", planter_mesh)
	_fitting(p, "PlazaGarden", Furniture.plants(planter_count % 3, rng))
	planter_count += 1
	crowd.add_obstacle(pos, 0.8)


func _food_cart(pos: Vector3) -> void:
	var c := Node3D.new()
	c.name = "FoodCart"
	c.position = pos
	add_child(c)
	Hub.solid_box(c, Vector3(2.4, 1.0, 1.1), Vector3(0, 0.6, 0), Color(0.75, 0.2, 0.15))
	RobotBuilder.add_box(c, Vector3(2.5, 0.06, 1.2), Vector3(0, 1.13, 0), Color(0.7, 0.7, 0.72))
	for sx in [-0.9, 0.9]:
		RobotBuilder.add_cylinder(c, 0.18, 0.08, Vector3(sx, 0.18, 0.55), Vector3(PI / 2, 0, 0), Color(0.1, 0.1, 0.1))
		RobotBuilder.add_cylinder(c, 0.18, 0.08, Vector3(sx, 0.18, -0.55), Vector3(PI / 2, 0, 0), Color(0.1, 0.1, 0.1))
		RobotBuilder.add_cylinder(c, 0.04, 1.3, Vector3(sx * 1.25, 1.8, 0.0), Vector3.ZERO, Color(0.3, 0.3, 0.32))
	for i in 6:
		var col := Color(0.95, 0.9, 0.8) if i % 2 == 0 else Color(0.85, 0.2, 0.2)
		RobotBuilder.add_box(c, Vector3(0.45, 0.06, 1.6), Vector3(-1.125 + i * 0.45, 2.48, 0), col)
	RobotBuilder.add_cylinder(c, 0.25, 0.3, Vector3(-0.6, 1.3, 0), Vector3.ZERO, Color(0.55, 0.55, 0.6))
	var cart_sign := hub.add_sign("NOODLES", Vector3(0, 2.75, -0.82), Color(1.0, 0.85, 0.3), 64, c)
	cart_sign.rotation.y = PI
	var steam := _steam_particles(6, 1.6, 0.12)
	steam.position = Vector3(-0.6, 1.5, 0)
	c.add_child(steam)
	var l := Hub.light(c, Vector3(0, 2.2, -0.9), Color(1.0, 0.75, 0.45), 1.6, 6)
	l.shadow_enabled = false
	# Cook behind the cart (on the Base side), facing the plaza.
	cook = Node3D.new()
	cook.position = Vector3(0.3, 0, 1.0)
	c.add_child(cook)
	PilotModel.build(cook, {"body": 2, "skin": HubState.SKIN_TONES[3], "jacket": Color(0.95, 0.95, 0.92), "pants": Color(0.2, 0.2, 0.22), "headset": -1})
	crowd.add_obstacle(pos, 1.7)


func _newsstand(pos: Vector3) -> void:
	var n := Node3D.new()
	n.position = pos
	add_child(n)
	Hub.solid_box(n, Vector3(1.8, 2.0, 1.2), Vector3(0, 1.0, 0), Color(0.15, 0.3, 0.25))
	RobotBuilder.add_box(n, Vector3(2.2, 0.1, 1.6), Vector3(0, 2.25, 0), Color(0.1, 0.2, 0.17))
	RobotBuilder.add_box(n, Vector3(1.7, 0.6, 0.05), Vector3(0, 1.2, -0.63), Color(0.85, 0.82, 0.7))
	var s := hub.add_sign("NEWS", Vector3(0, 2.55, -0.3), HubUI.CYAN, 56, n)
	s.rotation.y = PI
	crowd.add_obstacle(pos, 1.3)


func _bookie_podium(pos: Vector3) -> void:
	var n := Node3D.new()
	n.position = pos
	add_child(n)
	Hub.solid_box(n, Vector3(0.9, 1.1, 0.6), Vector3(0, 0.55, 0), Color(0.3, 0.1, 0.12))
	RobotBuilder.add_box(n, Vector3(1.0, 1.0, 0.06), Vector3(0, 1.9, 0.0), Color(0.05, 0.05, 0.06))
	var s := hub.add_sign("ODDS\nTUSK II  3:1\nVOLT  5:2", Vector3(0, 1.9, 0.05), Color(1.0, 0.8, 0.2), 22, n)
	s.rotation.y = 0.0
	RobotBuilder.add_cylinder(n, 0.04, 1.3, Vector3(0, 1.0, 0.1), Vector3.ZERO, Color(0.2, 0.2, 0.2))
	n.rotation.y = atan2(16.5, 9.0)  # face the plaza centre
	crowd.add_obstacle(pos, 0.9)


# --------------------------------------------------------- vents / sparks
func _steam_particles(amount: int, lifetime: float, alpha: float) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.amount = amount
	p.lifetime = lifetime
	p.direction = Vector3.UP
	p.spread = 12.0
	p.gravity = Vector3(0, 0.4, 0)
	p.initial_velocity_min = 0.6
	p.initial_velocity_max = 1.4
	p.scale_amount_min = 0.6
	p.scale_amount_max = 1.4
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.4))
	curve.add_point(Vector2(1, 1.6))
	p.scale_amount_curve = curve
	var grad := Gradient.new()
	grad.set_color(0, Color(1, 1, 1, alpha))
	grad.set_color(1, Color(1, 1, 1, 0))
	p.color_ramp = grad
	var sm := SphereMesh.new()
	sm.radius = 0.25
	sm.height = 0.5
	sm.radial_segments = 8
	sm.rings = 4
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.vertex_color_use_as_albedo = true
	m.albedo_color = Color(0.85, 0.88, 0.95)
	sm.material = m
	p.mesh = sm
	return p


func _build_vents() -> void:
	for pos in [Vector3(-7, 0, -20), Vector3(13, 0, -13), Vector3(-15, 0, 7.5), Vector3(7.5, 0, 6), Vector3(-9, 0, -1)]:
		var v := Node3D.new()
		v.position = pos
		add_child(v)
		RobotBuilder.add_box(v, Vector3(1.2, 0.04, 1.2), Vector3(0, 0.03, 0), Color(0.08, 0.08, 0.09))
		for i in 5:
			RobotBuilder.add_box(v, Vector3(1.1, 0.05, 0.06), Vector3(0, 0.05, -0.45 + i * 0.225), Color(0.3, 0.3, 0.32))
		var wisp := _steam_particles(5, 2.2, 0.08)
		wisp.position = Vector3(0, 0.1, 0)
		v.add_child(wisp)
		var puff := _steam_particles(28, 2.6, 0.22)
		puff.position = Vector3(0, 0.1, 0)
		puff.one_shot = true
		puff.explosiveness = 0.7
		puff.initial_velocity_min = 1.4
		puff.initial_velocity_max = 2.6
		puff.emitting = false
		v.add_child(puff)
		vents.append({"puff": puff, "timer": rng.randf_range(1.0, 8.0)})


func _build_sparks() -> void:
	for pos in [Vector3(-17.6, 0, -4), Vector3(-17.4, 0, -20.8), Vector3(-13.5, 0, 10.8)]:   # plaza corners, off the street mouths
		var pole := Node3D.new()
		pole.position = pos
		add_child(pole)
		RobotBuilder.add_cylinder(pole, 0.1, 5.0, Vector3(0, 2.5, 0), Vector3.ZERO, Color(0.25, 0.22, 0.2))
		var box := RobotBuilder.add_box(pole, Vector3(0.5, 0.6, 0.3), Vector3(0, 3.2, 0.2), Color(0.3, 0.32, 0.25), true)
		var bm := box.material_override as StandardMaterial3D
		bm.emission = Color(1.0, 0.6, 0.2)
		bm.emission_energy_multiplier = 0.0
		RobotBuilder.add_cylinder(pole, 0.02, 2.5, Vector3(0.8, 4.4, 0), Vector3(0, 0, 1.1), Color(0.05, 0.05, 0.05))
		var fx := CPUParticles3D.new()
		fx.position = Vector3(0, 3.0, 0.4)
		fx.amount = 24
		fx.lifetime = 0.7
		fx.one_shot = true
		fx.explosiveness = 0.95
		fx.emitting = false
		fx.direction = Vector3(0, 0.3, 1)
		fx.spread = 70.0
		fx.initial_velocity_min = 2.0
		fx.initial_velocity_max = 4.5
		fx.gravity = Vector3(0, -9.8, 0)
		var m := BoxMesh.new()
		m.size = Vector3(0.03, 0.03, 0.08)
		m.material = RobotBuilder.make_mat(Color(1.0, 0.75, 0.3), true, 6.0)
		fx.mesh = m
		pole.add_child(fx)
		sparks.append({"fx": fx, "mat": bm, "timer": rng.randf_range(1.0, 6.0), "flash": 0.0})
		crowd.add_obstacle(pos, 0.3)


# ----------------------------------------------------------------- drones
func _build_drones() -> void:
	for i in 4:
		var d := Node3D.new()
		d.name = "Drone%d" % i
		add_child(d)
		RobotBuilder.add_box(d, Vector3(0.6, 0.2, 0.6), Vector3.ZERO, Color(0.2, 0.2, 0.24))
		RobotBuilder.add_box(d, Vector3(0.25, 0.12, 0.1), Vector3(0, -0.05, -0.32), HubUI.CYAN, true)
		for sx in [-1, 1]:
			for sz in [-1, 1]:
				RobotBuilder.add_cylinder(d, 0.2, 0.02, Vector3(sx * 0.45, 0.12, sz * 0.45), Vector3.ZERO, Color(0.4, 0.4, 0.45))
		var blink := Node3D.new()
		d.add_child(blink)
		RobotBuilder.add_box(blink, Vector3(0.1, 0.1, 0.1), Vector3(-0.32, 0, 0), Color(1, 0.15, 0.1), true)
		RobotBuilder.add_box(blink, Vector3(0.1, 0.1, 0.1), Vector3(0.32, 0, 0), Color(0.2, 1, 0.3), true)
		var center := STATUE_POS + Vector3(rng.randf_range(-3, 3), 0, rng.randf_range(-4, 4))
		drones.append({
			"node": d, "blink": blink, "center": center,
			"radius": rng.randf_range(7.0, 14.0), "height": rng.randf_range(8.5, 12.5),
			"angle": rng.randf() * TAU, "speed": rng.randf_range(0.15, 0.3) * (1.0 if i % 2 == 0 else -1.0),
			"phase": rng.randf() * TAU,
		})


# -------------------------------------------------------------------- sky
func _build_sky() -> void:
	var glow_specs := [
		# City glow on the horizon, beyond the hub's outer walls (Hub.BOUNDS).
		[Vector3(0, 18, -175), 0.0, Color(0.7, 0.25, 0.9)],
		[Vector3(-160, 16, -40), PI / 2, Color(0.2, 0.5, 1.0)],
		[Vector3(160, 16, -40), -PI / 2, Color(1.0, 0.35, 0.3)],
		[Vector3(0, 16, 95), PI, Color(0.3, 0.9, 0.8)],
	]
	for s in glow_specs:
		var mi := MeshInstance3D.new()
		var q := QuadMesh.new()
		q.size = Vector2(320, 40)
		mi.mesh = q
		mi.position = s[0]
		mi.rotation.y = s[1]
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.disable_fog = true
		var c: Color = s[2]
		m.albedo_color = Color(c.r, c.g, c.b, 0.12)
		mi.material_override = m
		add_child(mi)
		sky_glows.append({"mat": m, "base": c, "phase": rng.randf() * TAU})
	for p in [Vector3(-130, 0, -135), Vector3(135, 0, -80), Vector3(-60, 0, 80)]:   # outside the walls
		var pivot := Node3D.new()
		pivot.position = p
		add_child(pivot)
		var beam := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 3.0
		cm.bottom_radius = 0.3
		cm.height = 90.0
		cm.cap_top = false
		cm.cap_bottom = false
		beam.mesh = cm
		beam.position = Vector3(0, 45, 0)
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.cull_mode = BaseMaterial3D.CULL_DISABLED
		m.disable_fog = true
		m.albedo_color = Color(0.8, 0.85, 1.0, 0.05)
		beam.material_override = m
		pivot.add_child(beam)
		pivot.rotation.z = 0.3
		searchlights.append(pivot)


func _add_neon(m: StandardMaterial3D) -> void:
	if m == null:
		return
	neons.append({"mat": m, "energy": m.emission_energy_multiplier, "off": 0.0})


# ---------------------------------------------------------------- animate
func _process(delta: float) -> void:
	delta = minf(delta, 0.1)
	_t += delta
	if plinth_lights:
		plinth_lights.rotation.y += delta * 0.9
	# Billboard ads and hologram flicker.
	_ad_t += delta
	if _ad_t >= AD_SECONDS:
		_ad_t = 0.0
		show_ad(ad_index + 1)
	if billboard_title:
		var a := 0.85 + 0.15 * sin(_t * 23.0) * sin(_t * 3.1)
		if _ad_t < 0.25:
			a *= _ad_t / 0.25
		billboard_title.modulate.a = a
		billboard_sub.modulate.a = a
	# Ticker.
	if ticker:
		var before := int(ticker_pos)
		ticker_pos += delta * TICKER_SPEED
		if int(ticker_pos) >= ticker_text.length():
			refresh_ticker()  # C96: one full pass done, pick up fresh news
		elif int(ticker_pos) != before:
			_update_ticker()
	if neon_sign:
		neon_sign.modulate.a = 0.15 if fmod(_t, 9.0) > 8.6 and sin(_t * 60.0) > 0.0 else 1.0
	# Neon flicker.
	for n in neons:
		var m := n["mat"] as StandardMaterial3D
		var off := float(n["off"])
		if off > 0.0:
			off -= delta
			m.emission_energy_multiplier = float(n["energy"]) * 0.15
			if off <= 0.0:
				m.emission_energy_multiplier = float(n["energy"])
		elif rng.randf() < delta * 0.08:
			off = rng.randf_range(0.04, 0.25)
		n["off"] = off
	# Drones.
	for d in drones:
		var ang := float(d["angle"]) + float(d["speed"]) * delta
		d["angle"] = ang
		var r := float(d["radius"])
		var c: Vector3 = d["center"]
		var node := d["node"] as Node3D
		node.position = c + Vector3(cos(ang) * r, float(d["height"]) + sin(_t * 1.3 + float(d["phase"])) * 0.4, sin(ang) * r)
		var tangent := Vector3(-sin(ang), 0, cos(ang)) * signf(float(d["speed"]))
		node.rotation.y = atan2(-tangent.x, -tangent.z)
		node.rotation.z = 0.15 * signf(float(d["speed"]))
		(d["blink"] as Node3D).visible = fmod(_t + float(d["phase"]), 1.2) < 0.12
	# Steam puffs.
	for v in vents:
		var tm := float(v["timer"]) - delta
		if tm <= 0.0:
			tm = rng.randf_range(4.0, 10.0)
			(v["puff"] as CPUParticles3D).restart()
		v["timer"] = tm
	# Sparks.
	for s in sparks:
		var tm := float(s["timer"]) - delta
		var flash := maxf(0.0, float(s["flash"]) - delta)
		if tm <= 0.0:
			tm = rng.randf_range(2.5, 8.0)
			flash = 0.15
			(s["fx"] as CPUParticles3D).restart()
		s["timer"] = tm
		s["flash"] = flash
		(s["mat"] as StandardMaterial3D).emission_energy_multiplier = 6.0 if flash > 0.0 else 0.0
	# Sky glow and searchlights.
	for g in sky_glows:
		var c: Color = g["base"]
		var a := 0.09 + 0.05 * sin(_t * 0.25 + float(g["phase"]))
		(g["mat"] as StandardMaterial3D).albedo_color = Color(c.r, c.g, c.b, a)
	for i in searchlights.size():
		var sl := searchlights[i]
		sl.rotation.y = _t * (0.2 + i * 0.07)
		sl.rotation.z = 0.25 + 0.15 * sin(_t * 0.3 + i)
