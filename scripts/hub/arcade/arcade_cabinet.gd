extends Node3D
## One Neon Nook cabinet, built from primitives (front faces local +Z).
## The game runs in an ArcadeScreen inside a 640x480 SubViewport whose
## texture is drawn on the cabinet's 3D screen through a small CRT shader
## (barrel curve, RGB fringe, scanlines, vignette). Idle cabinets loop the
## attract demo. A playable cabinet has a coin slot (HubClickable), a stick
## and buttons that move with the forwarded keys, and a ticket slot that
## prints a paper strip after each game and counts it on an LED readout.
##
## The arcade module owns focus and input: it calls set_focused(), key()
## and step(dt). Tests do the same.

signal game_finished(game_id: String, score: int, result: Dictionary)
signal tickets_collected(game_id: String, amount: int)

const ArcadeLogic := preload("res://scripts/hub/arcade/arcade_logic.gd")
const ArcadeScreen := preload("res://scripts/hub/arcade/arcade_screen.gd")
const ArcadeArt := preload("res://scripts/hub/arcade/arcade_art.gd")

const SCREEN_POS := Vector3(0, 1.6, 0.215)
const SCREEN_TILT := -0.12
const SCREEN_SIZE := Vector2(0.66, 0.495)
const DECK_Y := 1.2
const STICK_POS := Vector3(-0.2, DECK_Y, 0.33)
const COIN_POS := Vector3(0.36, DECK_Y + 0.06, 0.3)
const TICKET_SLOT := Vector3(0.24, 0.62, 0.42)
const SEG_LEN := 0.05
const PRINT_RATE := 16.0          # strip segments per second
const MAX_SEGS := 48
const MOVE_KEYS := [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_A, KEY_D, KEY_W, KEY_S]

const CRT_SHADER := """
shader_type spatial;
render_mode unshaded, cull_back;
uniform sampler2D screen_tex : source_color, filter_linear;
uniform float glow = 1.35;
uniform float curve = 0.07;
uniform float lines = 240.0;
void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	uv += uv * (uv.yx * uv.yx) * curve;
	vec2 st = uv * 0.5 + 0.5;
	vec3 col = vec3(0.0);
	if (st.x >= 0.0 && st.x <= 1.0 && st.y >= 0.0 && st.y <= 1.0) {
		col.r = texture(screen_tex, st + vec2(0.0015, 0.0)).r;
		col.g = texture(screen_tex, st).g;
		col.b = texture(screen_tex, st - vec2(0.0015, 0.0)).b;
		col *= 0.86 + 0.14 * sin(st.y * lines * 6.2832);
		float vig = clamp(1.0 - dot(uv * 0.62, uv * 0.62), 0.0, 1.0);
		col *= 0.35 + 0.65 * vig;
		col += vec3(0.015, 0.02, 0.03) * vig;
	}
	ALBEDO = col * glow;
}
"""

var hub: Hub
var game_id: String = "stacker"
var playable: bool = false
var screen: Control
var viewport: SubViewport
var coin_click: HubClickable
var screen_click: HubClickable
var stick: Node3D
var buttons: Array[MeshInstance3D] = []
var focused: bool = false
var coins_inserted: int = 0

# ticket printing: "" -> wait -> print -> tear -> collect -> ""
var ticket_phase: String = ""
var tickets_awarded: int = 0      # this game's tickets (already banked)
var tickets_counted: int = 0      # what the LED readout has counted so far
var segs_printed: int = 0
var strip: Node3D
var ticket_led: Label3D
var _segs: Array[MeshInstance3D] = []
var _seg_target: int = 0
var _ticket_t: float = 0.0
var _print_acc: float = 0.0
var _collect_from: Array[Vector3] = []

var _t: float = 0.0
var _btn_t: Array[float] = [0.0, 0.0, 0.0]
var _idle_t: float = 0.0
var _slot_flash: float = 0.0
var _slot_mat: StandardMaterial3D
var _coins: Array = []            # [{node, t}]
var _phase_seed: float = 0.0

static var _btn_mats: Dictionary = {}


func build(p_hub: Hub, gid: String, p_playable: bool, seed_value: int) -> void:
	hub = p_hub
	game_id = gid
	playable = p_playable
	_phase_seed = float(seed_value % 13)
	var col := ArcadeLogic.game_color(gid)
	var body := Color(0.07, 0.065, 0.1)
	ArcadeArt.collider(self, Vector3(0.95, 1.15, 0.8), Vector3(0, 0.575, 0))
	_build_housing(gid, col, body)
	_build_bezel(gid, col)
	var cap := HubFX.text(self, Vector3(0, 1.235, 0.175), "1 PLAYER   -   %d CREDITS" % ArcadeLogic.PLAY_COST, col.lightened(0.3), 20, 0.0016)
	cap.outline_size = 2
	# The live screen.
	var scr := MeshInstance3D.new()
	var q := QuadMesh.new()
	q.size = SCREEN_SIZE
	scr.mesh = q
	scr.position = SCREEN_POS
	scr.rotation.x = SCREEN_TILT
	scr.material_override = _make_screen(seed_value)
	scr.name = "Screen"
	add_child(scr)
	_build_deck(gid, col)
	_build_coin_door(col)
	_build_ticket_dispenser()
	strip = Node3D.new()
	strip.name = "TicketStrip"
	add_child(strip)
	if playable:
		_build_coin_acceptor()
		screen_click = HubClickable.make(self, Vector3(SCREEN_SIZE.x, SCREEN_SIZE.y, 0.03), SCREEN_POS, "Screen  (Space)", func(_b: int, _p: Vector3) -> void: press_action())
		screen_click.rotation.x = SCREEN_TILT


## Side panels (extruded upright silhouette with side art and a glowing
## T-molding rim), back, top, marquee light box, speaker panel, kick plate.
func _build_housing(gid: String, col: Color, body: Color) -> void:
	var prof := PackedVector2Array([
		Vector2(-0.40, 0.0), Vector2(0.41, 0.0), Vector2(0.41, 1.02), Vector2(0.57, 1.09), Vector2(0.57, 1.19),
		Vector2(0.26, 1.24), Vector2(0.26, 2.04), Vector2(0.345, 2.09), Vector2(0.345, 2.40), Vector2(0.31, 2.45),
		Vector2(0.24, 2.47), Vector2(-0.30, 2.47), Vector2(-0.40, 2.38)])
	var side_mesh := ArcadeArt.extrude_zy(prof, 0.03, Rect2(-0.40, 0.0, 0.97, 2.47))
	for sx in [-0.46, 0.46]:
		var sp := ArcadeArt.mi(self, side_mesh, null, Vector3(sx, 0, 0))
		sp.material_override = null
		sp.set_surface_override_material(0, ArcadeArt.print_mat(ArcadeArt.side_art(gid), 0.12, 0.35))
		sp.set_surface_override_material(1, ArcadeArt.glow(col, 1.7))
	var dark := ArcadeArt.matte(body)
	var black := ArcadeArt.gloss(Color(0.02, 0.02, 0.03), 0.18)
	ArcadeArt.bbox(self, Vector3(0.89, 2.44, 0.02), Vector3(0, 1.22, -0.39), dark, 0.004)
	ArcadeArt.bbox(self, Vector3(0.89, 0.02, 0.72), Vector3(0, 2.46, -0.03), black, 0.005)
	ArcadeArt.bbox(self, Vector3(0.89, 0.92, 0.5), Vector3(0, 1.66, -0.12), dark, 0.01)
	# Lower front: painted panel, kick plate, under-glow.
	ArcadeArt.bbox(self, Vector3(0.89, 0.92, 0.02), Vector3(0, 0.6, 0.395), ArcadeArt.gloss(body.lightened(0.04), 0.35), 0.006)
	ArcadeArt.bbox(self, Vector3(0.89, 0.12, 0.03), Vector3(0, 0.07, 0.405), ArcadeArt.brushed(Color(0.32, 0.32, 0.35)), 0.006)
	for k in 6:
		ArcadeArt.mi(self, ArcadeArt.cyl(0.006, 0.006, 0.004, 10), ArcadeArt.chrome(), Vector3(-0.4 + k * 0.16, 0.07, 0.421), Vector3(PI / 2, 0, 0))
	ArcadeArt.bbox(self, Vector3(0.86, 0.012, 0.012), Vector3(0, 0.008, 0.41), ArcadeArt.glow(col, 3.0), 0.002)
	# Marquee light box: lacquered housing, backlit art, chrome retainers.
	ArcadeArt.bbox(self, Vector3(0.89, 0.32, 0.14), Vector3(0, 2.25, 0.23), black, 0.01)
	ArcadeArt.mi(self, ArcadeArt.quad(Vector2(0.85, 0.28)), ArcadeArt.backlit(ArcadeArt.marquee_art(gid), 1.5), Vector3(0, 2.25, 0.301))
	for y in [2.104, 2.396]:
		ArcadeArt.mi(self, ArcadeArt.cyl(0.009, 0.009, 0.88, 12), ArcadeArt.chrome(), Vector3(0, y, 0.302), Vector3(0, 0, PI / 2))
	# Speaker panel under the marquee: two round perforated grilles.
	var spk := Node3D.new()
	spk.position = Vector3(0, 2.035, 0.215)
	spk.rotation.x = 0.35
	add_child(spk)
	ArcadeArt.bbox(spk, Vector3(0.89, 0.11, 0.03), Vector3.ZERO, black, 0.006)
	var gm := StandardMaterial3D.new()
	gm.albedo_texture = ArcadeArt.grille_tex()
	gm.metallic = 0.6
	gm.roughness = 0.45
	gm.uv1_scale = Vector3(2.0, 2.0, 1.0)
	for sx in [-0.28, 0.28]:
		ArcadeArt.mi(spk, ArcadeArt.cyl(0.042, 0.042, 0.006, 24), gm, Vector3(sx, 0, 0.016), Vector3(PI / 2, 0, 0))
		ArcadeArt.mi(spk, ArcadeArt.torus(0.04, 0.048, 24, 6), ArcadeArt.chrome(), Vector3(sx, 0, 0.018), Vector3(PI / 2, 0, 0))
	for k in 7:
		var lc := Color.from_hsv(fmod(col.h + k * 0.04, 1.0), 0.6, 1.0)
		ArcadeArt.mi(spk, ArcadeArt.sphere(0.006, 8), ArcadeArt.glow(lc, 2.0), Vector3(-0.09 + k * 0.03, 0, 0.017))


## Printed bezel behind dark glass, glossy CRT surround and thin trim.
func _build_bezel(gid: String, col: Color) -> void:
	var bz := Node3D.new()
	bz.position = SCREEN_POS
	bz.rotation.x = SCREEN_TILT
	add_child(bz)
	ArcadeArt.mi(bz, ArcadeArt.quad(Vector2(0.86, 0.8)), ArcadeArt.backlit(ArcadeArt.bezel_art(gid), 0.6), Vector3(0, 0.01, -0.035))
	var hw := SCREEN_SIZE.x / 2.0
	var hh := SCREEN_SIZE.y / 2.0
	var fw := 0.03
	var surround := ArcadeArt.gloss(Color(0.015, 0.015, 0.02), 0.12)
	ArcadeArt.bbox(bz, Vector3(hw * 2 + fw * 2, fw, 0.035), Vector3(0, hh + fw / 2, -0.015), surround, 0.008)
	ArcadeArt.bbox(bz, Vector3(hw * 2 + fw * 2, fw, 0.035), Vector3(0, -hh - fw / 2, -0.015), surround, 0.008)
	ArcadeArt.bbox(bz, Vector3(fw, hh * 2, 0.035), Vector3(-hw - fw / 2, 0, -0.015), surround, 0.008)
	ArcadeArt.bbox(bz, Vector3(fw, hh * 2, 0.035), Vector3(hw + fw / 2, 0, -0.015), surround, 0.008)
	var trim := ArcadeArt.glow(col.lightened(0.1), 1.6)
	var t := 0.006
	ArcadeArt.mi(bz, MeshKit.bevel_box(Vector3(hw * 2 + fw * 2 + t, t, t), 0.0), trim, Vector3(0, hh + fw, 0.003))
	ArcadeArt.mi(bz, MeshKit.bevel_box(Vector3(hw * 2 + fw * 2 + t, t, t), 0.0), trim, Vector3(0, -hh - fw, 0.003))
	ArcadeArt.mi(bz, MeshKit.bevel_box(Vector3(t, hh * 2 + fw * 2, t), 0.0), trim, Vector3(-hw - fw, 0, 0.003))
	ArcadeArt.mi(bz, MeshKit.bevel_box(Vector3(t, hh * 2 + fw * 2, t), 0.0), trim, Vector3(hw + fw, 0, 0.003))
	# Dark protective glass over the whole bezel (catches highlights).
	ArcadeArt.mi(bz, ArcadeArt.quad(Vector2(0.86, 0.8)), _bezel_glass(), Vector3(0, 0.01, 0.012))


## Sloped control panel: printed overlay, T-molding front edge, stick and
## three concave buttons in chrome rings.
func _build_deck(gid: String, col: Color) -> void:
	var deck := Node3D.new()
	deck.position = Vector3(0, DECK_Y - 0.04, 0.32)
	deck.rotation.x = 0.12
	add_child(deck)
	ArcadeArt.bbox(deck, Vector3(0.89, 0.08, 0.42), Vector3.ZERO, ArcadeArt.gloss(Color(0.05, 0.05, 0.07), 0.3), 0.012)
	ArcadeArt.mi(deck, ArcadeArt.quad(Vector2(0.86, 0.39)), ArcadeArt.print_mat(ArcadeArt.panel_art(gid), 0.18, 0.18), Vector3(0, 0.0405, 0.0), Vector3(-PI / 2, 0, 0))
	ArcadeArt.mi(deck, MeshKit.bevel_box(Vector3(0.89, 0.03, 0.01), 0.003), ArcadeArt.glow(col, 2.6), Vector3(0, -0.005, 0.213))
	for sx in [-0.43, 0.43]:
		for sz in [-0.18, 0.18]:
			ArcadeArt.mi(deck, ArcadeArt.cyl(0.006, 0.006, 0.004, 10), ArcadeArt.chrome(), Vector3(sx, 0.041, sz))
	_build_stick()
	for i in 3:
		var bpos := Vector3(0.02 + i * 0.11, DECK_Y + 0.005, 0.34 - i * 0.015)
		ArcadeArt.mi(self, ArcadeArt.cyl(0.036, 0.038, 0.012, 24), ArcadeArt.gloss(Color(0.03, 0.03, 0.035), 0.3), bpos)
		ArcadeArt.mi(self, ArcadeArt.torus(0.031, 0.039, 28, 8), ArcadeArt.chrome(), bpos + Vector3(0, 0.006, 0))
		var bc := Color.from_hsv(fmod(0.0 + i * 0.33, 1.0), 0.85, 1.0)
		var b := ArcadeArt.mi(self, ArcadeArt.cyl(0.028, 0.029, 0.024, 24), _button_mat(bc), bpos + Vector3(0, 0.015, 0))
		# Concave dish: a darker inset disc with a bright lip.
		ArcadeArt.mi(b, ArcadeArt.cyl(0.021, 0.019, 0.004, 24), _button_mat(bc.darkened(0.35)), Vector3(0, 0.0115, 0))
		ArcadeArt.mi(b, ArcadeArt.torus(0.021, 0.026, 24, 6), _button_mat(bc.lightened(0.35)), Vector3(0, 0.0115, 0))
		b.set_meta("base_y", b.position.y)
		buttons.append(b)
	var deck_lbl := HubFX.text(self, Vector3(0.13, DECK_Y + 0.012, 0.44), "FIRE            JUMP", Color(0.8, 0.8, 0.9), 18, 0.0014)
	deck_lbl.rotation.x = -PI / 2 + 0.12


static func _bezel_glass() -> StandardMaterial3D:
	if not _btn_mats.has("glass"):
		var m := StandardMaterial3D.new()
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.albedo_color = Color(0.0, 0.0, 0.0, 0.05)
		m.roughness = 0.05
		m.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
		_btn_mats["glass"] = m
	return _btn_mats["glass"]


static func _button_mat(c: Color) -> StandardMaterial3D:
	var key := c.to_html()
	if not _btn_mats.has(key):
		var m := StandardMaterial3D.new()
		m.albedo_color = c
		m.roughness = 0.12
		m.clearcoat_enabled = true
		m.clearcoat = 1.0
		m.emission_enabled = true
		m.emission = c
		m.emission_energy_multiplier = 0.45
		m.rim_enabled = true
		m.rim = 0.4
		_btn_mats[key] = m
	return _btn_mats[key]


## Coin door: brushed steel frame, two coin mechs with lit "25" inserts,
## coin slits and return buttons, a lock.
func _build_coin_door(col: Color) -> void:
	var c := Vector3(-0.18, 0.62, 0.405)
	ArcadeArt.bbox(self, Vector3(0.36, 0.34, 0.02), c, ArcadeArt.brushed(Color(0.55, 0.56, 0.6)), 0.008)
	ArcadeArt.bbox(self, Vector3(0.32, 0.3, 0.012), c + Vector3(0, 0, 0.008), ArcadeArt.brushed(Color(0.3, 0.3, 0.33)), 0.004)
	var red := ArcadeArt.glow(Color(1, 0.18, 0.12), 2.2)
	for k in 2:
		var mx := c.x - 0.07 + k * 0.14
		ArcadeArt.bbox(self, Vector3(0.09, 0.15, 0.02), Vector3(mx, c.y + 0.035, c.z + 0.02), ArcadeArt.gloss(Color(0.04, 0.04, 0.05), 0.25), 0.006)
		ArcadeArt.bbox(self, Vector3(0.06, 0.036, 0.006), Vector3(mx, c.y + 0.085, c.z + 0.031), red, 0.002)
		var l := HubFX.text(self, Vector3(mx, c.y + 0.085, c.z + 0.0355), "25", Color(1, 0.95, 0.85), 30, 0.0011)
		l.outline_size = 0
		ArcadeArt.bbox(self, Vector3(0.006, 0.038, 0.004), Vector3(mx, c.y + 0.032, c.z + 0.031), ArcadeArt.gloss(Color(0, 0, 0), 0.5), 0.0)
		ArcadeArt.bbox(self, Vector3(0.02, 0.05, 0.003), Vector3(mx, c.y + 0.032, c.z + 0.0295), ArcadeArt.chrome(), 0.001)
		ArcadeArt.mi(self, ArcadeArt.cyl(0.012, 0.012, 0.01, 16), ArcadeArt.chrome(), Vector3(mx, c.y - 0.015, c.z + 0.032), Vector3(PI / 2, 0, 0))
		ArcadeArt.mi(self, ArcadeArt.cyl(0.008, 0.008, 0.004, 16), red, Vector3(mx, c.y - 0.015, c.z + 0.038), Vector3(PI / 2, 0, 0))
	ArcadeArt.mi(self, ArcadeArt.cyl(0.014, 0.014, 0.012, 16), ArcadeArt.chrome(), Vector3(c.x, c.y - 0.115, c.z + 0.016), Vector3(PI / 2, 0, 0))
	ArcadeArt.bbox(self, Vector3(0.003, 0.012, 0.003), Vector3(c.x, c.y - 0.115, c.z + 0.023), ArcadeArt.gloss(Color(0, 0, 0)), 0.0)
	for sx in [-1.0, 1.0]:
		for sy in [-1.0, 1.0]:
			ArcadeArt.mi(self, ArcadeArt.cyl(0.005, 0.005, 0.004, 8), ArcadeArt.chrome(), c + Vector3(sx * 0.165, sy * 0.155, 0.012), Vector3(PI / 2, 0, 0))
	ArcadeArt.bbox(self, Vector3(0.24, 0.006, 0.004), c + Vector3(0, -0.07, 0.016), ArcadeArt.glow(col, 1.2), 0.0)


func _build_ticket_dispenser() -> void:
	ArcadeArt.bbox(self, Vector3(0.24, 0.2, 0.02), TICKET_SLOT + Vector3(0, 0.03, -0.006), ArcadeArt.brushed(Color(0.5, 0.5, 0.54)), 0.006)
	ArcadeArt.bbox(self, Vector3(0.22, 0.05, 0.03), TICKET_SLOT + Vector3(0, -0.005, -0.01), ArcadeArt.gloss(Color(0.04, 0.04, 0.05)), 0.006)
	RobotBuilder.add_box(self, Vector3(0.16, 0.012, 0.01), TICKET_SLOT + Vector3(0, 0, 0.006), Color(0.0, 0.0, 0.0))
	ArcadeArt.bbox(self, Vector3(0.2, 0.07, 0.012), TICKET_SLOT + Vector3(0, 0.08, 0.0), ArcadeArt.gloss(Color(0.06, 0.01, 0.01), 0.1), 0.004)
	ticket_led = HubFX.text(self, TICKET_SLOT + Vector3(0, 0.08, 0.008), "0000", Color(1, 0.25, 0.15), 40, 0.0012)
	ticket_led.outline_size = 0
	HubFX.text(self, TICKET_SLOT + Vector3(0, -0.045, 0.006), "TICKETS", Color(1, 0.85, 0.4), 18, 0.0013).outline_size = 2
	for sx in [-0.11, 0.11]:
		ArcadeArt.mi(self, ArcadeArt.cyl(0.005, 0.005, 0.004, 8), ArcadeArt.chrome(), TICKET_SLOT + Vector3(sx, 0.115, 0.006), Vector3(PI / 2, 0, 0))


func _make_screen(seed_value: int) -> ShaderMaterial:
	viewport = SubViewport.new()
	viewport.disable_3d = true
	viewport.transparent_bg = false
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	viewport.size = Vector2i(640, 480) if playable else Vector2i(320, 240)
	add_child(viewport)
	screen = ArcadeScreen.create(game_id, playable, seed_value)
	screen.set("coin_mode", playable)
	if not playable:
		screen.scale = Vector2(0.5, 0.5)
	viewport.add_child(screen)
	if playable:
		screen.connect("finished", _on_finished)
	var sh := Shader.new()
	sh.code = CRT_SHADER
	var m := ShaderMaterial.new()
	m.shader = sh
	m.set_shader_parameter("screen_tex", viewport.get_texture())
	m.set_shader_parameter("lines", 240.0 if playable else 120.0)
	return m


func _build_stick() -> void:
	# Mounting plate with screws, then a stick that tilts: dust boot, chrome
	# shaft and a glossy ball top.
	ArcadeArt.bbox(self, Vector3(0.11, 0.006, 0.11), STICK_POS + Vector3(0, 0.002, 0), ArcadeArt.brushed(Color(0.45, 0.45, 0.5)), 0.003)
	for sx in [-0.045, 0.045]:
		for sz in [-0.045, 0.045]:
			ArcadeArt.mi(self, ArcadeArt.cyl(0.004, 0.004, 0.003, 8), ArcadeArt.chrome(), STICK_POS + Vector3(sx, 0.006, sz))
	ArcadeArt.mi(self, ArcadeArt.torus(0.024, 0.036, 24, 8), ArcadeArt.gloss(Color(0.02, 0.02, 0.025), 0.5), STICK_POS + Vector3(0, 0.008, 0))
	stick = Node3D.new()
	stick.position = STICK_POS
	add_child(stick)
	var boot := StandardMaterial3D.new()
	boot.albedo_color = Color(0.03, 0.03, 0.035)
	boot.roughness = 0.6
	ArcadeArt.mi(stick, ArcadeArt.cyl(0.011, 0.026, 0.03, 16), boot, Vector3(0, 0.02, 0))
	ArcadeArt.mi(stick, ArcadeArt.torus(0.012, 0.02, 16, 6), boot, Vector3(0, 0.022, 0))
	ArcadeArt.mi(stick, ArcadeArt.cyl(0.0085, 0.0085, 0.11, 14), ArcadeArt.chrome(), Vector3(0, 0.07, 0))
	var bm := StandardMaterial3D.new()
	bm.albedo_color = Color(0.95, 0.1, 0.15)
	bm.roughness = 0.08
	bm.clearcoat_enabled = true
	bm.clearcoat = 1.0
	bm.emission_enabled = true
	bm.emission = Color(1, 0.1, 0.15)
	bm.emission_energy_multiplier = 0.25
	bm.rim_enabled = true
	bm.rim = 0.5
	ArcadeArt.mi(stick, ArcadeArt.sphere(0.034, 24), bm, Vector3(0, 0.13, 0))
	ArcadeArt.mi(stick, ArcadeArt.torus(0.0085, 0.014, 16, 6), ArcadeArt.chrome(), Vector3(0, 0.1, 0))


func _build_coin_acceptor() -> void:
	ArcadeArt.bbox(self, Vector3(0.13, 0.12, 0.11), COIN_POS, ArcadeArt.brushed(Color(0.62, 0.62, 0.66)), 0.012)
	ArcadeArt.bbox(self, Vector3(0.1, 0.09, 0.006), COIN_POS + Vector3(0, 0, 0.056), ArcadeArt.gloss(Color(0.04, 0.04, 0.05), 0.2), 0.003)
	ArcadeArt.bbox(self, Vector3(0.03, 0.07, 0.004), COIN_POS + Vector3(0, 0.005, 0.059), ArcadeArt.chrome(), 0.0015)
	var slot := RobotBuilder.add_box(self, Vector3(0.012, 0.055, 0.008), COIN_POS + Vector3(0, 0.005, 0.06), Color(1, 0.55, 0.1), true)
	_slot_mat = slot.material_override as StandardMaterial3D
	ArcadeArt.mi(self, ArcadeArt.cyl(0.008, 0.008, 0.008, 14), ArcadeArt.chrome(), COIN_POS + Vector3(0.033, -0.028, 0.06), Vector3(PI / 2, 0, 0))
	for sx in [-0.055, 0.055]:
		ArcadeArt.mi(self, ArcadeArt.cyl(0.004, 0.004, 0.003, 8), ArcadeArt.chrome(), COIN_POS + Vector3(sx, 0.05, 0.056), Vector3(PI / 2, 0, 0))
	var l := HubFX.text(self, COIN_POS + Vector3(0, 0.085, 0.03), "%d Cr" % ArcadeLogic.PLAY_COST, HubUI.ACCENT, 26, 0.0016)
	l.outline_size = 4
	coin_click = HubClickable.make(self, Vector3(0.16, 0.16, 0.14), COIN_POS, "Coin slot: insert %d Credits  (Enter)" % ArcadeLogic.PLAY_COST, func(_b: int, _p: Vector3) -> void: insert_coin())
	coin_click.highlight = slot


# ------------------------------------------------------------ actions
## Pays one play through the coin slot. Returns false if broke.
func insert_coin() -> bool:
	if not playable:
		return false
	if String(screen.get("state")) == "play":
		screen.call("flash", "GAME IN PROGRESS")
		return false
	if not bool(screen.call("start_play")):
		_slot_flash = 0.8
		if hub:
			hub.announce("Not enough Credits  (%d Cr a play)" % ArcadeLogic.PLAY_COST, 2.0, HubUI.BAD)
		return false
	coins_inserted += 1
	SoundKit.cue_at("arcade_coin", self, -6.0, 12.0, 0.1)
	_drop_coin()
	_finish_tickets_now()
	return true


func press_action() -> void:
	_btn_t[0] = 0.14
	SoundKit.cue_at("arcade_blip", self, -10.0, 12.0, 0.06)
	screen.call("action_pressed")


## Forwarded key from the module while this cabinet is focused.
## Returns true if consumed.
func key(keycode: int, pressed: bool) -> bool:
	if keycode in MOVE_KEYS:
		screen.call("set_key", keycode, pressed)
		return true
	if not pressed:
		return keycode == KEY_SPACE or keycode == KEY_ENTER or keycode == KEY_KP_ENTER
	if keycode == KEY_SPACE:
		press_action()
		return true
	if keycode == KEY_ENTER or keycode == KEY_KP_ENTER:
		insert_coin()
		return true
	return false


func set_focused(f: bool) -> void:
	focused = f
	screen.set("focused", f)
	if not f:
		for k in MOVE_KEYS:
			screen.call("set_key", k, false)
		screen.set("hold_move", Vector2.ZERO)
		screen.call("force_finish")


func screen_view() -> Transform3D:
	return Hub.view(to_global(Vector3(0, 1.58, 0.93)), to_global(Vector3(0, 1.5, 0.2)))


func ticket_view() -> Transform3D:
	return Hub.view(to_global(Vector3(0.42, 0.95, 1.35)), to_global(Vector3(0.22, 0.32, 0.55)))


func _drop_coin() -> void:
	var c := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.016
	cm.bottom_radius = 0.016
	cm.height = 0.004
	cm.radial_segments = 20
	c.mesh = cm
	c.rotation = Vector3(PI / 2, 0, 0)
	c.material_override = RobotBuilder.make_mat(Color(1, 0.8, 0.3), true, 0.5)
	c.position = COIN_POS + Vector3(0, 0.16, 0.075)
	add_child(c)
	_coins.append({"node": c, "t": 0.0})


# ------------------------------------------------------------ tickets
func _on_finished(score: int, result: Dictionary) -> void:
	tickets_awarded = int(result.get("tickets", 0))
	SoundKit.cue_at("arcade_win" if tickets_awarded > 0 else "arcade_blip", self, -6.0, 12.0, 0.3)
	tickets_counted = 0
	segs_printed = 0
	_clear_strip()
	_seg_target = clampi(tickets_awarded, 0, MAX_SEGS)
	ticket_phase = "wait"
	_ticket_t = 0.0
	_print_acc = 0.0
	_set_led(0)
	game_finished.emit(game_id, score, result)


func _set_led(n: int) -> void:
	ticket_led.text = "%04d" % mini(n, 9999)


func _clear_strip() -> void:
	for s in _segs:
		if is_instance_valid(s):
			s.queue_free()
	_segs.clear()


## Point along the paper path, s metres from the slot: out, down, then
## folding back and forth on the floor.
func _strip_point(s: float) -> Vector3:
	var out := 0.035
	var drop := TICKET_SLOT.y - 0.05
	var o := TICKET_SLOT + Vector3(0, -0.004, 0.012)
	if s <= out:
		return o + Vector3(0, -s * 0.3, s)
	if s <= out + drop:
		var d := s - out
		return o + Vector3(0, -out * 0.3 - d, out + d * 0.05)
	var u := s - out - drop
	var fold_len := 0.28
	var fold := int(u / fold_len)
	var w := fmod(u, fold_len)
	var z := w if fold % 2 == 0 else fold_len - w
	return Vector3(o.x + fold * 0.004, 0.042 + fold * 0.003, o.z + out + drop * 0.05 + z)


func _layout_strip(extra: float) -> void:
	var n := _segs.size()
	for i in n:
		var s := float(n - 1 - i) * SEG_LEN + extra
		var a := _strip_point(s)
		var b := _strip_point(s + SEG_LEN * 0.92)
		var dir := (b - a)
		if dir.length() < 0.0001:
			dir = Vector3.FORWARD
		dir = dir.normalized()
		var up := Vector3.BACK if absf(dir.y) > 0.9 else Vector3.UP
		_segs[i].transform = Transform3D(Basis.looking_at(dir, up), (a + b) * 0.5)


func _add_seg() -> void:
	var seg := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.05, 0.0015, SEG_LEN * 0.92)
	seg.mesh = bm
	var k := _segs.size()
	var pc := Color(1.0, 0.6, 0.28) if k % 2 == 0 else Color(1.0, 0.54, 0.24)
	seg.material_override = RobotBuilder.make_mat(pc, true, 0.9)
	var mark := MeshInstance3D.new()
	var mm := BoxMesh.new()
	mm.size = Vector3(0.026, 0.002, SEG_LEN * 0.4)
	mark.mesh = mm
	mark.material_override = RobotBuilder.make_mat(Color(0.85, 0.15, 0.12))
	seg.add_child(mark)
	strip.add_child(seg)
	_segs.append(seg)


func _step_tickets(dt: float) -> void:
	if ticket_phase == "":
		return
	_ticket_t += dt
	match ticket_phase:
		"wait":
			if _ticket_t > 1.2:
				if tickets_awarded <= 0:
					screen.call("flash", "NO TICKETS THIS TIME")
					ticket_phase = ""
					return
				ticket_phase = "print"
				_ticket_t = 0.0
				if focused and hub and hub.is_focused():
					hub.move_focus(ticket_view(), 0.7)
		"print":
			_print_acc += dt * PRINT_RATE
			while _print_acc >= 1.0 and segs_printed < _seg_target:
				_print_acc -= 1.0
				_add_seg()
				segs_printed += 1
			var partial := clampf(_print_acc, 0.0, 1.0) * SEG_LEN if segs_printed < _seg_target else 0.0
			_layout_strip(partial)
			tickets_counted = int(round(float(tickets_awarded) * float(segs_printed) / float(maxi(1, _seg_target))))
			_set_led(tickets_counted)
			if segs_printed >= _seg_target:
				tickets_counted = tickets_awarded
				_set_led(tickets_counted)
				ticket_phase = "tear"
				_ticket_t = 0.0
		"tear":
			if _ticket_t > 0.7:
				ticket_phase = "collect"
				_ticket_t = 0.0
				_collect_from.clear()
				for s in _segs:
					_collect_from.append(s.position)
				if hub:
					hub.announce("+%d TICKETS" % tickets_awarded, 2.2, HubUI.ACCENT)
		"collect":
			var u := clampf(_ticket_t / 0.6, 0.0, 1.0)
			var target := _collect_target()
			for i in _segs.size():
				var s: MeshInstance3D = _segs[i]
				var e := ease(clampf(u * 1.3 - float(i) / float(maxi(1, _segs.size())) * 0.3, 0.0, 1.0), 2.0)
				s.position = _collect_from[i].lerp(target, e)
				s.scale = Vector3.ONE * (1.0 - e * 0.8)
			if u >= 1.0:
				_end_tickets()


func _collect_target() -> Vector3:
	var g := Vector3.ZERO
	if hub and hub.is_focused() and focused:
		g = hub.focus_cam.global_position + hub.focus_cam.global_basis.z * -0.25 + Vector3(0, -0.2, 0)
	elif hub and hub.pilot:
		g = hub.pilot.global_position + Vector3(0, 1.1, 0)
	else:
		return TICKET_SLOT + Vector3(0, 0.5, 0.6)
	return to_local(g)


func _end_tickets() -> void:
	_clear_strip()
	ticket_phase = ""
	tickets_collected.emit(game_id, tickets_awarded)
	if focused and hub and hub.is_focused():
		hub.move_focus(screen_view(), 0.7)


## Skips the rest of the printout (a new coin went in).
func _finish_tickets_now() -> void:
	if ticket_phase != "":
		var camera_moved := ticket_phase != "wait"
		tickets_counted = tickets_awarded
		_set_led(tickets_counted)
		_clear_strip()
		ticket_phase = ""
		tickets_collected.emit(game_id, tickets_awarded)
		# The camera panned down to the ticket slot: bring it back to the screen.
		if camera_moved and focused and hub and hub.is_focused():
			hub.move_focus(screen_view(), 0.5)


# ------------------------------------------------------------ per frame
func step(dt: float) -> void:
	_t += dt
	# Stick follows the input (or wiggles for an NPC player).
	var mv := Vector2.ZERO
	if playable:
		mv = screen.call("move_input") if String(screen.get("state")) == "play" else Vector2.ZERO
	elif stick:
		mv = Vector2(sin(_t * 5.3 + _phase_seed) * (1.0 if sin(_t * 1.7 + _phase_seed) > 0.0 else 0.2), cos(_t * 3.1 + _phase_seed) * 0.5)
		if fmod(_t + _phase_seed, 0.9) < dt:
			_btn_t[int(_t * 3.0) % 3] = 0.12
	if stick:
		var tgt := Vector3(mv.y * 0.38, 0.0, -mv.x * 0.38)
		stick.rotation = stick.rotation.lerp(tgt, minf(1.0, dt * 18.0))
	for i in buttons.size():
		_btn_t[i] = maxf(0.0, _btn_t[i] - dt)
		var b := buttons[i]
		b.position.y = float(b.get_meta("base_y")) - (0.009 if _btn_t[i] > 0.0 else 0.0)
	# Coins drop into the slot.
	for c in _coins.duplicate():
		var d: Dictionary = c
		d["t"] = float(d["t"]) + dt
		var n: MeshInstance3D = d["node"]
		var u := float(d["t"]) / 0.35
		n.position = COIN_POS + Vector3(0, 0.16 - 0.16 * u * u, 0.075 - 0.01 * u)
		n.rotation.y = u * 0.5
		if u >= 1.0:
			n.queue_free()
			_coins.erase(c)
	if _slot_mat:
		_slot_flash = maxf(0.0, _slot_flash - dt)
		var blink := _slot_flash > 0.0 and fmod(_slot_flash, 0.2) > 0.1
		_slot_mat.emission = Color(1, 0.1, 0.1) if blink else Color(1, 0.55, 0.1)
		_slot_mat.emission_energy_multiplier = 1.0 + 0.6 * sin(_t * 3.0)
	_step_tickets(dt)
	# Idle cabinets drift back into the attract loop.
	if playable and not focused and ticket_phase == "" and String(screen.get("state")) == "over":
		_idle_t += dt
		if _idle_t > 6.0:
			_idle_t = 0.0
			screen.call("to_attract")
	else:
		_idle_t = 0.0
