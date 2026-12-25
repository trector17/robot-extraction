extends Node3D
## The public PILOT BAY (zone "pilot_bay", x 20..48, z 12..38): a busy
## starter hangar south-east of the Plaza where pilots without a home base
## spawn (Hub.BAY_SPAWN), link in and build. Open to the street through a
## big roller door in the west wall (z 15.5..25.5), facing the lane beside
## the Base. Everything is in the world:
##   - eight public LINK PODS along the south wall (scripts/home/bay/bay_pod.gd):
##     reclined chairs under hood visors, NPC pilots linked into some ("IN USE");
##     E on a free one plays a short sit-down and opens the mech bay.
##   - the SHARED ASSEMBLY FRAME on the east side (bay_frame.gd) with your
##     current robot on it and the tier plaque; E then click opens the mech bay.
##   - the CRATE COUNTER on the north wall (bay_counter.gd): the clerk cracks
##     your vault crates for a Credits fee (data/home/pilot_bay.json).
##   - the HOME BASE board by the exit (bay_board.gd): level vs unlock level,
##     lot cost, where to buy it.
##   - life: NPC pilots walking between pods, frame and counter, a sweeper
##     bot, an overhead crane, loudspeaker lines, lockers, cable trays.
## Scene requests go through request_scene() so tests can hook them.

const X0 := 20.0
const X1 := 48.0
const Z0 := 13.0
const Z1 := 38.4
## x span kept clear in front of the FIRST SHIFT board (first_run.gd: x 32.06 +/- 2.2,
## y 4.81..6.71, on the south pilaster) plus a 0.3 m margin: no hanger rod or cable here.
const SIGN_CLEAR := Vector2(29.56, 34.56)
const WALL_H := 8.2
const DOOR_Z := Vector2(15.5, 25.5)
const DOOR_H := 6.0
const Detail := preload("res://scripts/hub/visual/venue_detail.gd")
const Finish := preload("res://scripts/hub/visual/hub_finish.gd")
const Wayfinding := preload("res://scripts/hub/modules/wayfinding.gd")
const POD_Z := 35.6
const FRAME_POS := Vector3(43.2, 0, 22.0)
const COUNTER_POS := Vector3(30.0, 0, 15.6)
const BOARD_POS := Vector3(23.4, 0, 28.6)
const NPC_NAMES: Array[String] = ["Vex", "Tamsin", "Okoro", "Lux", "Brann", "Kit", "Juno", "Rafe", "Sable", "Nico", "Pell", "Mags"]
## A loop through the open floor (lockers -> pods -> frame -> counter -> back),
## walked in order so no leg cuts through a prop.
const WAYPOINTS: Array[Vector3] = [
	Vector3(22.6, 0, 31.2), Vector3(27, 0, 31.6), Vector3(36, 0, 31.6), Vector3(38.4, 0, 27.0),
	Vector3(38.4, 0, 19.6), Vector3(35.0, 0, 22.0), Vector3(27.5, 0, 23.5), Vector3(27.0, 0, 29.0),
]
const SWEEP_LOOP: Array[Vector3] = [Vector3(25, 0, 19.5), Vector3(36.5, 0, 19.5), Vector3(36.5, 0, 29.5), Vector3(25, 0, 29.5)]

const LINK_SHADER := """
shader_type canvas_item;
uniform float amount = 0.0;
uniform float time_s = 0.0;
float hash(vec2 p) { return fract(sin(dot(p, vec2(12.9898, 78.233))) * 43758.5453); }
void fragment() {
	vec2 uv = UV;
	float n = hash(floor(uv * vec2(240.0, 135.0)) + floor(time_s * 24.0));
	float scan = 0.6 + 0.4 * sin(uv.y * 700.0 + time_s * 30.0);
	float r = length((uv - 0.5) * vec2(1.78, 1.0));
	vec3 cyan = vec3(0.35, 0.95, 1.0);
	vec3 col = mix(vec3(n * 0.6), cyan * (0.4 + n), 0.65) * scan;
	col += cyan * smoothstep(0.06, 0.0, abs(r - amount * 1.3)) * 1.4;
	COLOR = vec4(col, clamp(amount * 2.2, 0.0, 1.0) * (0.65 + 0.35 * n));
}
"""

var hub: Hub
var pods: Array[BayPod] = []
var frame: BayFrame
var counter: BayCounter
var board: BayBoard
## Tests: called with the scene name instead of GameState.request_scene.
var scene_hook: Callable
## Tests: tidy up (end focus, reset pods) after a scene request.
var stay_after_link: bool = false
var requests: Array[String] = []

var speakers: Array[Node3D] = []
var crane: Node3D
var crane_hook: Node3D
var sweeper: Node3D
var walkers: Array = []          # [{root, parts, target, wait, anim}]
var _overlay_layer: CanvasLayer
var _overlay: ColorRect
var _overlay_mat: ShaderMaterial
var _overlay_label: Label
var _t: float = 0.0
var _swap_t: float = 0.0
var _announce_t: float = 6.0
var _announce_i: int = 0
var _sweep_i: int = 0
var _sweep_wait: float = 0.0
var _rng := RandomNumberGenerator.new()
var _beacon_mat: StandardMaterial3D
var _npc_seed: int = 700


func setup(p_hub: Hub) -> void:
	hub = p_hub
	_rng.seed = 1977
	_build_floor()
	_build_walls()
	_build_door()
	_build_roof()
	_build_crane()
	_build_trays()
	_build_lockers()
	_build_decor()
	_build_markings()
	_bench_feed()
	_build_lights()
	_build_pods()
	frame = BayFrame.new()
	frame.position = FRAME_POS
	frame.rotation.y = PI / 2     # front (-Z local) faces west, into the bay
	add_child(frame)
	frame.setup(self, hub)
	counter = BayCounter.new()
	counter.position = COUNTER_POS
	counter.rotation.y = PI       # customer side faces south
	add_child(counter)
	counter.setup(self, hub)
	board = BayBoard.new()
	board.position = BOARD_POS
	board.rotation.y = -PI / 2 - 0.25
	add_child(board)
	board.setup(self, hub)
	_build_speakers()
	_build_walkers()
	_build_sweeper()
	_build_overlay()


# --------------------------------------------------------------- hooks
func request_scene(scene_name: String) -> void:
	requests.append(scene_name)
	if scene_hook.is_valid():
		scene_hook.call(scene_name)
	else:
		GameState.request_scene(scene_name)


## Link flash overlay used by the pods (k 0..1, 0 hides).
func show_link(k: float, text: String) -> void:
	_overlay.visible = k > 0.0
	_overlay_label.visible = k > 0.0 and text != ""
	_overlay_label.text = text
	_overlay_label.modulate.a = minf(1.0, k * 3.0)
	_overlay_mat.set_shader_parameter("amount", k)
	_overlay_mat.set_shader_parameter("time_s", _t)


func pod(number: int) -> BayPod:
	return pods[number - 1] if number >= 1 and number <= pods.size() else null


func free_pods() -> Array[BayPod]:
	var out: Array[BayPod] = []
	for p in pods:
		if p.is_free():
			out.append(p)
	return out


# ------------------------------------------------------------ building
func _build_floor() -> void:
	var w := X1 - X0
	var d := Z1 - Z0
	BayKit.bx(self, Vector3(w, 0.012, d), Vector3((X0 + X1) / 2, 0.006, (Z0 + Z1) / 2), BayKit.floor_mat())
	# Threshold plate at the roller door.
	BayKit.bb(self, Vector3(1.4, 0.03, DOOR_Z.y - DOOR_Z.x), Vector3(X0 + 0.2, 0.015, (DOOR_Z.x + DOOR_Z.y) / 2), BayKit.diamond_plate(), Vector3.ZERO, 0.01)


func _wall(size: Vector3, pos: Vector3) -> void:
	BayKit.solid(self, size, pos, BayKit.wall_mat(), 0.02)


func _build_walls() -> void:
	var xc := (X0 + X1) / 2
	var zc := (Z0 + Z1) / 2
	_wall(Vector3(X1 - X0 + 0.4, WALL_H, 0.4), Vector3(xc, WALL_H / 2, Z0))
	_wall(Vector3(X1 - X0 + 0.4, WALL_H, 0.4), Vector3(xc, WALL_H / 2, Z1))
	_wall(Vector3(0.4, WALL_H, Z1 - Z0), Vector3(X1 - 0.2, WALL_H / 2, zc))
	# West wall with the roller door opening.
	_wall(Vector3(0.4, WALL_H, DOOR_Z.x - Z0), Vector3(X0 + 0.2, WALL_H / 2, (Z0 + DOOR_Z.x) / 2))
	_wall(Vector3(0.4, WALL_H, Z1 - DOOR_Z.y), Vector3(X0 + 0.2, WALL_H / 2, (DOOR_Z.y + Z1) / 2))
	_wall(Vector3(0.4, WALL_H - DOOR_H, DOOR_Z.y - DOOR_Z.x), Vector3(X0 + 0.2, DOOR_H + (WALL_H - DOOR_H) / 2, (DOOR_Z.x + DOOR_Z.y) / 2))
	# Inner wainscot band + kick strip + pilasters (I-beams) along each wall.
	var band := BayKit.painted(Color(0.13, 0.16, 0.22), 0.5)
	var runs := [
		[Vector3(X0 + 0.42, 0, Z0 + 0.22), Vector3(X1 - 0.42, 0, Z0 + 0.22), Vector3.BACK],
		[Vector3(X0 + 0.42, 0, Z1 - 0.22), Vector3(X1 - 0.42, 0, Z1 - 0.22), Vector3.FORWARD],
		[Vector3(X1 - 0.42, 0, Z0 + 0.22), Vector3(X1 - 0.42, 0, Z1 - 0.22), Vector3.LEFT],
		[Vector3(X0 + 0.42, 0, DOOR_Z.y), Vector3(X0 + 0.42, 0, Z1 - 0.22), Vector3.RIGHT],
		[Vector3(X0 + 0.42, 0, Z0 + 0.22), Vector3(X0 + 0.42, 0, DOOR_Z.x), Vector3.RIGHT],
	]
	for r in runs:
		var a: Vector3 = r[0]
		var b: Vector3 = r[1]
		var n: Vector3 = r[2]
		var mid := (a + b) / 2
		var along_x := absf(b.x - a.x) > absf(b.z - a.z)
		var len := a.distance_to(b)
		var sz := Vector3(len, 1.3, 0.04) if along_x else Vector3(0.04, 1.3, len)
		BayKit.bx(self, sz, mid + Vector3(0, 0.65, 0) + n * 0.0, band)
		var kz := Vector3(len, 0.22, 0.05) if along_x else Vector3(0.05, 0.22, len)
		BayKit.bx(self, kz, mid + Vector3(0, 0.11, 0) + n * 0.01, BayKit.hazard())
		var lz := Vector3(len, 0.03, 0.03) if along_x else Vector3(0.03, 0.03, len)
		BayKit.bx(self, lz, mid + Vector3(0, 1.32, 0) + n * 0.02, BayKit.glow(HubUI.CYAN.darkened(0.2), 1.2))
		var steps := int(len / 4.0)
		for i in range(1, steps + 1):
			var p := a.lerp(b, float(i) / (steps + 1)) + n * 0.18
			if n == Vector3.RIGHT and p.z > 29.6 and p.z < 37.2:
				continue   # lockers stand here
			BayKit.ibeam(self, p, WALL_H - 0.3, 0.34, along_x)
	# Clerestory window strip high on the north and south walls.
	for z in [Z0 + 0.21, Z1 - 0.21]:
		for i in 7:
			var x := X0 + 2.5 + i * 3.9
			BayKit.bb(self, Vector3(2.6, 0.9, 0.06), Vector3(x, 6.9, z), BayKit.steel(Color(0.2, 0.21, 0.24), 0.3), Vector3.ZERO, 0.02)
			BayKit.bx(self, Vector3(2.4, 0.7, 0.07), Vector3(x, 6.9, z), BayKit.glow(Color(0.12, 0.17, 0.3), 0.9))
			BayKit.bx(self, Vector3(0.04, 0.7, 0.08), Vector3(x, 6.9, z), BayKit.steel(Color(0.2, 0.21, 0.24)))


func _build_door() -> void:
	var zc := (DOOR_Z.x + DOOR_Z.y) / 2
	var dw := DOOR_Z.y - DOOR_Z.x
	var dark := BayKit.steel(Color(0.14, 0.15, 0.17), 0.4)
	# Roller drum housing inside the lintel, a short curtain of slats left down.
	BayKit.mi(self, BayKit.cyl(0.42, 0.42, dw + 0.4, 20), Vector3(X0 + 0.85, DOOR_H + 0.55, zc), dark, Vector3(PI / 2, 0, 0))
	BayKit.bb(self, Vector3(0.95, 0.95, dw + 0.6), Vector3(X0 + 0.85, DOOR_H + 0.62, zc), BayKit.painted(Color(0.2, 0.23, 0.28)), Vector3.ZERO, 0.04)
	for i in 4:
		BayKit.bb(self, Vector3(0.06, 0.16, dw - 0.1), Vector3(X0 + 0.45, DOOR_H - 0.06 - i * 0.165, zc), BayKit.steel(Color(0.55, 0.57, 0.6), 0.35), Vector3.ZERO, 0.02)
	BayKit.bx(self, Vector3(0.08, 0.12, dw - 0.1), Vector3(X0 + 0.45, DOOR_H - 0.72, zc), BayKit.hazard())
	# Guide rails and chevron jambs on both sides.
	for z in [DOOR_Z.x, DOOR_Z.y]:
		var s := -1.0 if z == DOOR_Z.x else 1.0
		BayKit.bx(self, Vector3(0.18, DOOR_H, 0.14), Vector3(X0 + 0.45, DOOR_H / 2, z - s * 0.07), dark)
		BayKit.bx(self, Vector3(0.5, DOOR_H, 0.06), Vector3(X0 + 0.2, DOOR_H / 2, z - s * 0.03), BayKit.hazard())
		BayKit.bx(self, Vector3(0.12, 1.4, 0.04), Vector3(X0 - 0.03, 1.2, z + s * 0.6), BayKit.painted(Color(0.15, 0.17, 0.2)))
	# Exterior: big neon PILOT BAY sign above the door, facing the lane (-X).
	BayKit.bb(self, Vector3(0.2, 1.5, 9.0), Vector3(X0 - 0.12, DOOR_H + 1.05, zc), BayKit.steel(Color(0.07, 0.07, 0.08), 0.3), Vector3.ZERO, 0.04)
	var sign := hub.add_sign("PILOT BAY", Vector3(X0 - 0.25, DOOR_H + 1.12, zc), HubUI.CYAN, 128, self)
	sign.rotation.y = -PI / 2
	sign.pixel_size = 0.011
	var sub := hub.add_sign("PUBLIC LINK PODS  -  SHARED FRAME  -  CRATE COUNTER", Vector3(X0 - 0.25, DOOR_H + 0.48, zc), HubUI.ACCENT, 40, self)
	sub.rotation.y = -PI / 2
	sub.pixel_size = 0.0075
	for y in [DOOR_H + 0.32, DOOR_H + 1.78]:
		BayKit.bx(self, Vector3(0.04, 0.04, 9.0), Vector3(X0 - 0.24, y, zc), BayKit.glow(HubUI.CYAN, 2.5))
	# Blade sign on the north-west corner, readable from the Plaza down the lane.
	var blade := Node3D.new()
	blade.position = Vector3(X0 - 1.0, 4.9, Z0 - 0.3)
	add_child(blade)
	BayKit.bb(blade, Vector3(2.2, 1.1, 0.14), Vector3.ZERO, BayKit.steel(Color(0.07, 0.07, 0.08), 0.3), Vector3.ZERO, 0.04)
	BayKit.bx(blade, Vector3(2.24, 0.04, 0.16), Vector3(0, 0.53, 0), BayKit.glow(HubUI.CYAN, 2.5))
	BayKit.bx(blade, Vector3(2.24, 0.04, 0.16), Vector3(0, -0.53, 0), BayKit.glow(HubUI.CYAN, 2.5))
	BayKit.rod(blade, Vector3(0.9, 0.55, 0), Vector3(1.1, 1.0, 0.25), 0.02, BayKit.steel())
	BayKit.rod(blade, Vector3(-0.9, 0.55, 0), Vector3(1.1, 0.9, 0.25), 0.02, BayKit.steel())
	BayKit.bb(blade, Vector3(0.3, 0.3, 0.4), Vector3(1.1, 0.0, 0.25), BayKit.steel(), Vector3.ZERO, 0.03)
	var bl := BayKit.label(blade, Vector3(0, 0.14, -0.08), "PILOT BAY", HubUI.CYAN, 96, 0.0055, PI, 10)
	bl.modulate = HubUI.CYAN
	BayKit.label(blade, Vector3(0, -0.25, -0.08), "starter hangar  -  entrance v", HubUI.ACCENT, 36, 0.0055, PI, 6)
	# Painted arrows down the lane to the roller door.
	var arrow_m := BayKit.floor_paint(Color(0.3, 0.9, 1.0))
	for az in [10.0, 13.0, 16.0]:
		BayKit.bx(self, Vector3(0.9, 0.004, 0.16), Vector3(17.6, Wayfinding.LINE_Y, az), arrow_m, Vector3(0, -0.75, 0)).position.x -= 0.28
		BayKit.bx(self, Vector3(0.9, 0.004, 0.16), Vector3(17.6, Wayfinding.LINE_Y, az), arrow_m, Vector3(0, 0.75, 0)).position.x += 0.28
	for ax in [17.6, 19.0]:
		BayKit.bx(self, Vector3(0.16, 0.004, 0.9), Vector3(ax, Wayfinding.LINE_Y, 20.5), arrow_m, Vector3(0, 0.75, 0)).position.z -= 0.28
		BayKit.bx(self, Vector3(0.16, 0.004, 0.9), Vector3(ax, Wayfinding.LINE_Y, 20.5), arrow_m, Vector3(0, -0.75, 0)).position.z += 0.28
	# Inside over the door: way out.
	var out := hub.add_sign("EXIT  >  PLAZA", Vector3(X0 + 0.45, DOOR_H + 1.3, zc), Color(0.5, 1.0, 0.6), 56, self)
	out.rotation.y = PI / 2
	out.pixel_size = 0.008


func _build_roof() -> void:
	var dark := BayKit.painted(Color(0.16, 0.17, 0.2), 0.5)
	var zc := (Z0 + Z1) / 2
	BayKit.bx(self, Vector3(X1 - X0 + 0.4, 0.15, Z1 - Z0 + 0.4), Vector3((X0 + X1) / 2, WALL_H + 0.08, zc), BayKit.painted(Color(0.08, 0.085, 0.1), 0.7))
	# Roof trusses every 4 m (bottom/top chords + web), with light bars hung under.
	var x := X0 + 2.0
	while x < X1 - 1.0:
		var bot := WALL_H - 1.05
		var top := WALL_H - 0.15
		BayKit.bx(self, Vector3(0.16, 0.16, Z1 - Z0), Vector3(x, bot, zc), dark)
		BayKit.bx(self, Vector3(0.16, 0.16, Z1 - Z0), Vector3(x, top, zc), dark)
		var z := Z0 + 0.3
		var up := true
		while z < Z1 - 1.5:
			BayKit.rod(self, Vector3(x, bot if up else top, z), Vector3(x, top if up else bot, z + 1.6), 0.035, dark)
			z += 1.6
			up = not up
		x += 4.0
	# Light bars (emissive, no lights) between trusses.
	var lx := X0 + 4.0
	while lx < X1 - 2.0:
		for lz in [17.0, 23.0, 29.0, 34.5]:
			BayKit.bb(self, Vector3(0.35, 0.12, 2.2), Vector3(lx, WALL_H - 1.5, lz), BayKit.steel(Color(0.25, 0.26, 0.28)), Vector3.ZERO, 0.02)
			BayKit.bx(self, Vector3(0.26, 0.02, 2.05), Vector3(lx, WALL_H - 1.57, lz), BayKit.glow(Color(0.88, 0.93, 1.0), 1.25))
			BayKit.rod(self, Vector3(lx, WALL_H - 1.44, lz - 0.9), Vector3(lx, WALL_H - 1.05, lz - 0.9), 0.008, dark)
			BayKit.rod(self, Vector3(lx, WALL_H - 1.44, lz + 0.9), Vector3(lx, WALL_H - 1.05, lz + 0.9), 0.008, dark)
		lx += 4.0


func _build_crane() -> void:
	var yellow := BayKit.painted(Color(0.92, 0.66, 0.12), 0.45)
	var dark := BayKit.steel(Color(0.16, 0.17, 0.19), 0.4)
	var y := 7.0
	for z in [17.6, 26.4]:
		BayKit.bb(self, Vector3(X1 - X0 - 1.2, 0.3, 0.3), Vector3((X0 + X1) / 2, y, z), dark, Vector3.ZERO, 0.03)
		BayKit.bx(self, Vector3(X1 - X0 - 1.2, 0.05, 0.12), Vector3((X0 + X1) / 2, y + 0.17, z), BayKit.chrome())
	crane = Node3D.new()
	crane.position = Vector3(36.0, y - 0.3, 22.0)
	add_child(crane)
	BayKit.bb(crane, Vector3(0.7, 0.55, 9.6), Vector3.ZERO, yellow, Vector3.ZERO, 0.05)
	BayKit.bx(crane, Vector3(0.72, 0.12, 9.6), Vector3(0, -0.22, 0), BayKit.hazard())
	for z2 in [-4.4, 4.4]:
		BayKit.bb(crane, Vector3(1.1, 0.5, 0.6), Vector3(0, 0.35, z2), dark, Vector3.ZERO, 0.04)
		BayKit.mi(crane, BayKit.sphere(0.07), Vector3(0, 0.7, z2), BayKit.glow(HubUI.ACCENT, 3.0))
	BayKit.bb(crane, Vector3(0.9, 0.5, 0.9), Vector3(0, -0.4, -1.5), dark, Vector3.ZERO, 0.04)
	crane_hook = Node3D.new()
	crane_hook.position = Vector3(0, -0.65, -1.5)
	crane.add_child(crane_hook)
	BayKit.rod(crane_hook, Vector3(-0.08, 0, 0), Vector3(-0.08, -1.0, 0), 0.015, BayKit.chrome())
	BayKit.rod(crane_hook, Vector3(0.08, 0, 0), Vector3(0.08, -1.0, 0), 0.015, BayKit.chrome())
	BayKit.bb(crane_hook, Vector3(0.35, 0.4, 0.25), Vector3(0, -1.2, 0), yellow, Vector3.ZERO, 0.04)
	BayKit.mi(crane_hook, BayKit.torus(0.06, 0.11), Vector3(0, -1.48, 0), dark, Vector3(PI / 2, 0, 0))
	# A spare chassis plate hanging from the hook.
	BayKit.rod(crane_hook, Vector3(0, -1.53, 0), Vector3(-0.4, -2.0, 0), 0.01, dark)
	BayKit.rod(crane_hook, Vector3(0, -1.53, 0), Vector3(0.4, -2.0, 0), 0.01, dark)
	BayKit.bb(crane_hook, Vector3(1.0, 0.12, 0.7), Vector3(0, -2.05, 0), BayKit.painted(BayKit.PAINT_ORANGE), Vector3.ZERO, 0.03)


func _build_trays() -> void:
	# Ladder cable trays on the south (pod) and north walls with cable runs.
	var rail := BayKit.steel(Color(0.45, 0.47, 0.5), 0.35)
	for z in [Z1 - 0.5, Z0 + 0.5]:
		var y := 4.35
		for dz in [-0.2, 0.2]:
			BayKit.bx(self, Vector3(X1 - X0 - 1.0, 0.1, 0.03), Vector3((X0 + X1) / 2, y, z + dz), rail)
		var x := X0 + 0.8
		while x < X1 - 0.6:
			BayKit.bx(self, Vector3(0.04, 0.025, 0.4), Vector3(x, y - 0.04, z), rail)
			x += 0.45
		var cols := [BayKit.rubber(), BayKit.rubber(Color(0.1, 0.12, 0.2)), BayKit.rubber(Color(0.25, 0.08, 0.06)), BayKit.rubber(Color(0.1, 0.2, 0.1))]
		for i in 4:
			BayKit.bx(self, Vector3(X1 - X0 - 1.0, 0.05, 0.05), Vector3((X0 + X1) / 2, y + 0.0 + (i % 2) * 0.05, z - 0.13 + i * 0.085), cols[i])
		x = X0 + 1.5
		while x < X1 - 1:
			BayKit.rod(self, Vector3(x, y - 0.05, z), Vector3(x, y + 0.6, z + (0.25 if z > 25 else -0.25)), 0.015, rail)
			x += 3.0


func _build_lockers() -> void:
	var cols := [Color(0.18, 0.3, 0.42), Color(0.2, 0.33, 0.46)]
	var dark := BayKit.steel(Color(0.12, 0.12, 0.14), 0.4)
	BayKit.blocker(self, Vector3(0.6, 2.2, 6.6), Vector3(X0 + 0.7, 1.1, 33.4))
	for i in 10:
		var z := 30.4 + i * 0.66
		var x := X0 + 0.68
		var col: Color = cols[i % 2]
		BayKit.bb(self, Vector3(0.55, 2.0, 0.62), Vector3(x, 1.08, z), BayKit.painted(col, 0.4), Vector3.ZERO, 0.02)
		for v in 5:
			BayKit.bx(self, Vector3(0.01, 0.025, 0.36), Vector3(x + 0.28, 1.75 - v * 0.05, z), dark)
		BayKit.bx(self, Vector3(0.03, 0.18, 0.03), Vector3(x + 0.29, 1.05, z - 0.2), BayKit.chrome())
		BayKit.bx(self, Vector3(0.012, 0.12, 0.2), Vector3(x + 0.282, 1.45, z), BayKit.painted(Color(0.9, 0.88, 0.8)))
		var l := BayKit.stencil(self, Vector3(x + 0.29, 1.45, z), "%02d" % (i + 1), Color(0.1, 0.1, 0.12), 40, 0.0035, Vector3(0, PI / 2, 0))
		l.position.x += 0.004
	BayKit.bb(self, Vector3(0.6, 0.1, 6.8), Vector3(X0 + 0.68, 2.13, 33.4), dark, Vector3.ZERO, 0.02)
	# One locker hangs open with a jacket inside.
	var door := Node3D.new()
	door.position = Vector3(X0 + 0.96, 1.08, 32.05 - 0.31)
	door.rotation.y = -1.1
	add_child(door)
	BayKit.bb(door, Vector3(0.03, 1.9, 0.6), Vector3(0, 0, 0.3), BayKit.painted(cols[1], 0.4), Vector3.ZERO, 0.01)
	BayKit.bb(self, Vector3(0.4, 1.86, 0.56), Vector3(X0 + 0.7, 1.08, 32.05), BayKit.steel(Color(0.05, 0.05, 0.06)), Vector3.ZERO, 0.01)
	BayKit.bb(self, Vector3(0.12, 0.7, 0.42), Vector3(X0 + 0.75, 1.45, 32.05), BayKit.painted(Color(0.8, 0.4, 0.12), 0.7), Vector3.ZERO, 0.04)
	BayKit.mi(self, BayKit.sphere(0.12), Vector3(X0 + 0.8, 2.0, 32.05), BayKit.painted(Color(0.85, 0.85, 0.88), 0.3))
	# Bench in front of the lockers.
	BayKit.blocker(self, Vector3(0.45, 0.08, 3.0), Vector3(X0 + 1.9, 0.46, 33.0))
	var seat := Finish.new()
	for i in 3:
		seat.box(Vector3(0.14, 0.05, 3.0), Vector3(X0 + 1.9 + (i - 1) * 0.152, 0.475, 33.0), Color(0.60, 0.42, 0.26).darkened(0.06 * (i % 2)), Vector3.ZERO, "wood")
	for z in [31.8, 34.2]:
		seat.box(Vector3(0.42, 0.035, 0.09), Vector3(X0 + 1.9, 0.432, z), Color(0.2, 0.21, 0.23))
		for i in 3:
			seat.cyl(0.013, 0.008, Vector3(X0 + 1.9 + (i - 1) * 0.152, 0.503, z), Color(0.62, 0.64, 0.67))
	seat.build(self, "LockerBench")
	for z2 in [31.8, 34.2]:
		BayKit.bx(self, Vector3(0.36, 0.42, 0.06), Vector3(X0 + 1.9, 0.21, z2), dark)
	BayKit.bb(self, Vector3(0.3, 0.12, 0.2), Vector3(X0 + 1.9, 0.56, 32.6), BayKit.painted(Color(0.12, 0.14, 0.12)), Vector3.ZERO, 0.03)


func _build_decor() -> void:
	var dark := BayKit.steel(Color(0.14, 0.15, 0.17), 0.4)
	# Oil drums and a parts crate stack in the north-east corner.
	var drum_cols := [Color(0.15, 0.35, 0.6), Color(0.65, 0.15, 0.1), Color(0.15, 0.35, 0.6)]
	for i in 3:
		_drum(Vector3(46.6 - (i % 2) * 0.7, 0, 14.0 + i * 0.75), drum_cols[i])
	BayKit.blocker(self, Vector3(1.6, 1.0, 2.4), Vector3(46.4, 0.5, 14.8))
	for c in [[Vector3(36.3, 0, 14.0), 0.0], [Vector3(37.4, 0, 14.05), 0.2], [Vector3(36.8, 0.42, 14.0), -0.15]]:
		var cr := BayKit.crate_model(self, 1 + int(c[0].x) % 2, 1.4)
		var root: Node3D = cr["root"]
		root.position = c[0]
		root.rotation.y = c[1]
	BayKit.blocker(self, Vector3(2.4, 1.2, 1.0), Vector3(36.9, 0.6, 14.0))
	# Fire point on the west wall + wall clock + safety posters.
	var fx := Vector3(X0 + 0.45, 0, 27.3)
	BayKit.bb(self, Vector3(0.04, 1.0, 0.7), fx + Vector3(0, 1.3, 0), BayKit.painted(Color(0.75, 0.1, 0.08)), Vector3.ZERO, 0.01)
	BayKit.mi(self, BayKit.cyl(0.09, 0.09, 0.5), fx + Vector3(0.15, 0.95, 0), BayKit.painted(Color(0.85, 0.1, 0.08), 0.3))
	BayKit.mi(self, BayKit.cyl(0.03, 0.04, 0.08), fx + Vector3(0.15, 1.24, 0), dark)
	BayKit.stencil(self, fx + Vector3(0.03, 1.65, 0), "FIRE", Color(1, 1, 1), 48, 0.004, Vector3(0, PI / 2, 0))
	var clock := Node3D.new()
	clock.position = Vector3(34.0, 5.2, Z0 + 0.25)
	add_child(clock)
	BayKit.mi(clock, BayKit.cyl(0.45, 0.45, 0.08, 28), Vector3.ZERO, BayKit.painted(Color(0.92, 0.92, 0.88), 0.3), Vector3(PI / 2, 0, 0))
	BayKit.mi(clock, BayKit.torus(0.43, 0.5), Vector3(0, 0, 0.02), dark, Vector3(PI / 2, 0, 0))
	for h in 12:
		var a := TAU * h / 12.0
		BayKit.bx(clock, Vector3(0.03, 0.08, 0.01), Vector3(sin(a) * 0.36, cos(a) * 0.36, 0.045), dark, Vector3(0, 0, -a))
	BayKit.bx(clock, Vector3(0.025, 0.22, 0.01), Vector3(0.05, 0.09, 0.05), dark, Vector3(0, 0, -0.5))
	BayKit.bx(clock, Vector3(0.02, 0.32, 0.01), Vector3(-0.1, 0.11, 0.055), dark, Vector3(0, 0, 0.75))
	var posters := [
		# Placed in the gaps between the wall I-beams (see _build_shell) so no post covers them.
		[Vector3(22.36, 2.6, Z0 + 0.24), 0.0, "VISORS ON\nBEFORE YOU LINK", HubUI.CYAN],
		[Vector3(41.76, 2.6, Z0 + 0.24), 0.0, "BUILD.  LINK.\nEXTRACT.", HubUI.ACCENT],
		[Vector3(X1 - 0.44, 2.6, 29.27), -PI / 2, "MIND THE\nCRANE", Color(1.0, 0.85, 0.2)],
		[Vector3(X1 - 0.44, 2.6, 14.9), -PI / 2, "TIER 3 PARTS?\nGET A HOME BASE", Color(0.6, 1.0, 0.6)],
	]
	for ps in posters:
		var n := Node3D.new()
		n.position = ps[0]
		n.rotation.y = ps[1]
		add_child(n)
		var c: Color = ps[3]
		BayKit.bb(n, Vector3(2.3, 1.4, 0.04), Vector3.ZERO, BayKit.steel(Color(0.06, 0.06, 0.07), 0.3), Vector3.ZERO, 0.01)
		BayKit.bx(n, Vector3(2.2, 1.3, 0.01), Vector3(0, 0, 0.022), BayKit.glow(c.darkened(0.82), 1.0))
		BayKit.bx(n, Vector3(2.2, 0.035, 0.012), Vector3(0, 0.56, 0.026), BayKit.glow(c, 2.2))
		BayKit.fit_label(n, Vector3(0, -0.05, 0.035), ps[2], c, 2.0, 0.95, 72, 0.0045, 0.0, 8)
	# Water cooler beside the lockers.
	var wc := Vector3(X0 + 0.7, 0, 29.2)
	BayKit.solid(self, Vector3(0.4, 1.0, 0.4), wc + Vector3(0, 0.5, 0), BayKit.painted(Color(0.85, 0.86, 0.88), 0.35), 0.03)
	BayKit.mi(self, BayKit.cyl(0.15, 0.17, 0.42, 18), wc + Vector3(0, 1.22, 0), BayKit.glass(Color(0.4, 0.7, 1.0, 0.45)))
	BayKit.bx(self, Vector3(0.06, 0.04, 0.06), wc + Vector3(0.2, 0.8, 0), BayKit.glow(HubUI.CYAN, 1.2))


## A steel drum: pressed ribs and rolled rims in the drum's own paint, a
## bare-steel clamp ring, two bungs and a contents label.
func _drum(p: Vector3, col: Color) -> void:
	var f := Finish.new()
	f.cyl(0.292, 0.86, p + Vector3(0, 0.44, 0), col, Vector3.ZERO, "paint")
	for y in [0.022, 0.305, 0.595]:
		f.cyl(0.303, 0.034, p + Vector3(0, y, 0), col.lightened(0.05), Vector3.ZERO, "paint")
	f.cyl(0.309, 0.036, p + Vector3(0, 0.868, 0), Color(0.55, 0.57, 0.6))
	f.cyl(0.281, 0.006, p + Vector3(0, 0.889, 0), col.darkened(0.12), Vector3.ZERO, "paint")
	f.cyl(0.045, 0.024, p + Vector3(0.15, 0.9, 0.06), Color(0.62, 0.64, 0.67))
	f.cyl(0.026, 0.02, p + Vector3(-0.17, 0.9, -0.05), Color(0.62, 0.64, 0.67))
	f.box(Vector3(0.012, 0.17, 0.2), p + Vector3(-0.29, 0.45, 0), Color(0.88, 0.87, 0.82))
	f.box(Vector3(0.012, 0.045, 0.2), p + Vector3(-0.293, 0.51, 0), Color(0.95, 0.62, 0.1))
	f.build(self, "Drum").cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON


func _build_markings() -> void:
	var yel := BayKit.floor_paint(BayKit.HAZARD_Y)
	var white := BayKit.floor_paint(Color(0.85, 0.86, 0.84))
	var y := 0.016
	# Pod line, walkway edges, frame box.
	BayKit.bx(self, Vector3(24.6, 0.004, 0.14), Vector3(34.0, y, 33.55), yel)
	BayKit.bx(self, Vector3(24.6, 0.004, 0.08), Vector3(34.0, y, 33.3), yel)
	for z in [27.3, 30.3]:
		BayKit.bx(self, Vector3(17.5, 0.004, 0.1), Vector3(30.0, y, z), white)
	var x0 := 39.3
	var x1 := X1 - 0.4
	BayKit.bx(self, Vector3(x1 - x0, 0.004, 0.35), Vector3((x0 + x1) / 2, y, 17.8), BayKit.hazard())
	BayKit.bx(self, Vector3(x1 - x0, 0.004, 0.35), Vector3((x0 + x1) / 2, y, 26.2), BayKit.hazard())
	BayKit.bx(self, Vector3(0.35, 0.004, 8.75), Vector3(x0, y, 22.0), BayKit.hazard())
	# Walkway chevrons from the door.
	for i in 5:
		var cx := 22.5 + i * 1.6
		BayKit.bx(self, Vector3(0.8, 0.004, 0.14), Vector3(cx, y + 0.001, 20.2), white, Vector3(0, 0.6, 0))
		BayKit.bx(self, Vector3(0.8, 0.004, 0.14), Vector3(cx, y + 0.001, 20.8), white, Vector3(0, -0.6, 0))
	# Painted floor lettering.
	BayKit.stencil(self, Vector3(26.0, y + 0.002, 23.6), "PILOT BAY", Color(0.95, 0.75, 0.2, 0.8), 160, 0.012, Vector3(-PI / 2, -PI / 2, 0))
	BayKit.stencil(self, Vector3(34.0, y + 0.002, 32.5), "PUBLIC LINK PODS  -  FIRST COME FIRST SERVED", Color(0.9, 0.9, 0.86, 0.75), 64, 0.008, Vector3(-PI / 2, PI, 0))
	BayKit.stencil(self, Vector3(38.6, y + 0.002, 22.0), "SHARED FRAME", Color(0.95, 0.75, 0.2, 0.85), 72, 0.008, Vector3(-PI / 2, -PI / 2, 0))
	BayKit.stencil(self, Vector3(30.0, y + 0.002, 18.6), "CRATE COUNTER", Color(0.9, 0.9, 0.86, 0.75), 64, 0.008, Vector3(-PI / 2, 0, 0))
	# Spawn pad: "you are here" ring by the pods.
	BayKit.mi(self, BayKit.torus(0.75, 0.82), Vector3(Hub.BAY_SPAWN.x, 0.02, Hub.BAY_SPAWN.z), BayKit.glow(HubUI.CYAN.darkened(0.3), 1.2))


func _build_lights() -> void:
	# Backlight the occupied pod row under a continuous service rail.
	var frame := BayKit.steel(Color("30383e"))
	var lamp := BayKit.glow(Color("ffdaa3"), 1.0)
	var shades := Finish.new()
	for side in [-1, 1]:
		var x: float = 34 + side * 7.0
		BayKit.bb(self, Vector3(11.8, 0.27, 0.36), Vector3(x, 3.02, 37), frame)
		for k in 4:
			var lx: float = x - 4.5 + k * 3.0
			BayKit.bx(self, Vector3(2.20, 0.047, 0.15), Vector3(lx, 2.87, 36.89), lamp)
			# Rolled lip and short cross-baffles leave the central light visible.
			shades.box(Vector3(2.42, 0.049, 0.29), Vector3(lx, 2.918, 36.88), Color("68717a"))
			for dx in [-1.14, -0.39, 0.39, 1.14]:
				shades.box(Vector3(0.057, 0.093, 0.23), Vector3(lx + dx, 2.867, 36.88), Color("3a3f42"))
			# Hanger rods and their cable loops stay out of SIGN_CLEAR so
			# nothing crosses the FIRST SHIFT board on the pilaster above.
			var hx := lx
			var moved := hx > SIGN_CLEAR.x and hx < SIGN_CLEAR.y
			if moved:
				hx = SIGN_CLEAR.x - 0.1
			BayKit.rod(self, Vector3(hx, 3.04, 37), Vector3(hx, 7.2, 37), 0.039, frame)
			if moved:
				continue
			var ca := hx - 1.2
			var cb := hx + 1.2
			if cb > SIGN_CLEAR.x and ca < SIGN_CLEAR.y:
				cb = SIGN_CLEAR.x - 0.1
			BayKit.cable(self, Vector3(ca, 5, 37), Vector3(cb, 5, 37), 1.18 * (cb - ca) / 2.4, 0.035, BayKit.rubber())
		Hub.light(self, Vector3(x, 2.78, 36.6), Color("ff995e"), 5.0, 7.6)
	shades.build(self, "PodLampShades")
	Hub.light(self, Vector3(33.0, 6.2, 31.0), Color("86cdff"), 3.1, 16)
	Hub.light(self, Vector3(31.0, 6.2, 20.0), Color(1.0, 0.92, 0.8), 2.2, 15)
	var spot := SpotLight3D.new()
	spot.position = Vector3(31.0, 6.5, 28.0)
	spot.rotation = Vector3(-1.2, 0, 0)
	spot.rotation_degrees = Vector3(-62, 180, 0)
	spot.spot_angle = 50
	spot.spot_range = 14
	spot.light_energy = 7.5
	spot.shadow_enabled = PostFX.quality() != "low"
	spot.light_color = Color(0.85, 0.92, 1.0)
	add_child(spot)


func _build_pods() -> void:
	var n := BayData.pods()
	var tracks := Finish.new()
	for i in n:
		var p := BayPod.new()
		p.position = Vector3(23.5 + i * 3.1, 0, POD_Z)
		add_child(p)
		p.setup(self, hub, i + 1)
		pods.append(p)
		# Short worn pads at the edges of each pod, clear of the numbers,
		# stencilled walkway and the actual chair feet.
		for sign_x: float in [-1.0, 1.0]:
			var x := p.position.x + sign_x * 1.018
			var end := 34.06 + 0.08 * (i % 4)
			tracks.paving(Rect2(x - 0.096, end, 0.192, 36.29 - end), 0.014,
					Color("343b40") if i % 2 else Color("3e4346"), "rubber")
			for j in 4:
				tracks.paving(Rect2(x - 0.07, end + 0.078 * j, 0.14, 0.038), 0.016,
						Color("99743f") if (i + j) % 3 else Color("6b6862"), "paint")
	tracks.build(self, "PodFloorWear")
	# Pods near the spawn point stay free at the start.
	var busy := [1, 2, 5, 7, 8, 6]
	for k in mini(BayData.busy_pods(), busy.size()):
		var idx: int = busy[k]
		if idx <= pods.size():
			_occupy(pods[idx - 1])


func _occupy(p: BayPod) -> void:
	_npc_seed += 1
	p.set_occupied(true, _npc_seed, NPC_NAMES[_npc_seed % NPC_NAMES.size()])


## One NPC logs out, another logs in elsewhere (keeps the bay busy).
func swap_pods() -> void:
	var busy: Array[BayPod] = []
	var free: Array[BayPod] = []
	for p in pods:
		if p.occupied and p.state == "idle":
			busy.append(p)
		elif p.is_free():
			free.append(p)
	if busy.is_empty() or free.size() < 2:
		return
	var leaving: BayPod = busy[_rng.randi() % busy.size()]
	# Don't take the pod the pilot is standing at.
	var pp := hub.pilot.global_position if hub and hub.pilot else Vector3(9999, 0, 9999)
	free.sort_custom(func(a: BayPod, b: BayPod) -> bool: return a.global_position.distance_to(pp) > b.global_position.distance_to(pp))
	var arriving: BayPod = free[_rng.randi() % maxi(1, free.size() - 1)]
	leaving.set_occupied(false)
	HubFX.float_text(leaving, Vector3(0, 2.4, 0.6), "LINK CLOSED", HubUI.DIM, 36, 0.4, 2.0)
	_occupy(arriving)
	HubFX.float_text(arriving, Vector3(0, 2.4, 0.6), "LINKED", HubUI.CYAN, 36, 0.4, 2.0)


func _build_speakers() -> void:
	var dark := BayKit.steel(Color(0.18, 0.19, 0.21), 0.4)
	for p in [Vector3(33.0, 6.0, Z0 + 0.5), Vector3(28.0, 6.0, Z1 - 0.5), Vector3(X1 - 0.5, 6.0, 26.0)]:
		var s := Node3D.new()
		s.position = p
		add_child(s)
		var face: Vector3 = Vector3(34, 6, 26) - p
		s.rotation.y = atan2(face.x, face.z)
		BayKit.bb(s, Vector3(0.3, 0.3, 0.2), Vector3.ZERO, dark, Vector3.ZERO, 0.03)
		for sx in [-0.22, 0.22]:
			BayKit.mi(s, BayKit.cyl(0.18, 0.05, 0.4, 16), Vector3(sx, -0.15, 0.25), BayKit.painted(Color(0.85, 0.82, 0.7), 0.4), Vector3(PI / 2 - 0.3, 0, 0))
		BayKit.mi(s, BayKit.sphere(0.035), Vector3(0, 0.2, 0.05), BayKit.glow(HubUI.BAD, 2.5))
		speakers.append(s)


## Next loudspeaker line (bubble by the horns, and a toast if you're inside).
func announce_next() -> String:
	var lines := BayData.announcements()
	if lines.is_empty():
		return ""
	var line := String(lines[_announce_i % lines.size()])
	_announce_i += 1
	for s in speakers:
		HubFX.say(s, "PA: " + line, 4.5, 0.55, Color(1.0, 0.92, 0.7))
	if hub and hub.pilot and hub.zone_at(hub.pilot.global_position) == "pilot_bay" and not hub.is_focused():
		hub.toast("[PA] " + line, 4.0)
	return line


func _build_walkers() -> void:
	for i in 3:
		var root := Node3D.new()
		root.name = "BayWalker%d" % i
		root.position = WAYPOINTS[(i * 3) % WAYPOINTS.size()]
		add_child(root)
		var look := PilotModel.random_look(900 + i * 7)
		look["outfit"] = [3, 0, 1][i]
		var parts := PilotModel.build(root, look)
		walkers.append({"root": root, "parts": parts, "target": (i * 3 + 1) % WAYPOINTS.size(), "wait": float(i), "anim": 0.0})


func _build_sweeper() -> void:
	sweeper = Node3D.new()
	sweeper.name = "Sweeper"
	sweeper.position = SWEEP_LOOP[0]
	add_child(sweeper)
	var body := BayKit.painted(Color(0.95, 0.72, 0.15), 0.4)
	var dark := BayKit.steel(Color(0.15, 0.15, 0.17), 0.4)
	BayKit.bb(sweeper, Vector3(0.7, 0.35, 0.9), Vector3(0, 0.3, 0), body, Vector3.ZERO, 0.08)
	BayKit.bb(sweeper, Vector3(0.5, 0.25, 0.5), Vector3(0, 0.58, 0.1), dark, Vector3.ZERO, 0.06)
	BayKit.bx(sweeper, Vector3(0.72, 0.06, 0.92), Vector3(0, 0.16, 0), BayKit.hazard())
	BayKit.bx(sweeper, Vector3(0.36, 0.06, 0.02), Vector3(0, 0.6, -0.16), BayKit.glow(HubUI.CYAN, 2.5))
	_beacon_mat = BayKit.glow_own(HubUI.ACCENT, 3.0)
	BayKit.mi(sweeper, BayKit.cyl(0.05, 0.06, 0.1), Vector3(0, 0.76, 0.2), _beacon_mat)
	for sx in [-0.28, 0.28]:
		var brush := Node3D.new()
		brush.name = "Brush"
		brush.position = Vector3(sx, 0.05, -0.42)
		sweeper.add_child(brush)
		BayKit.mi(brush, BayKit.cyl(0.18, 0.18, 0.05, 14), Vector3.ZERO, BayKit.rubber(Color(0.2, 0.15, 0.1)))
		for b in 6:
			var a := TAU * b / 6.0
			BayKit.bx(brush, Vector3(0.02, 0.03, 0.2), Vector3(sin(a) * 0.12, -0.02, cos(a) * 0.12), BayKit.rubber(Color(0.35, 0.3, 0.2)), Vector3(0, a, 0))
	for sz in [-0.3, 0.3]:
		BayKit.mi(sweeper, BayKit.cyl(0.1, 0.1, 0.74), Vector3(0, 0.1, sz), BayKit.rubber(), Vector3(0, 0, PI / 2))
	BayKit.label(sweeper, Vector3(0, 0.36, 0.455), "SWEEP-3", Color(0.1, 0.08, 0.05), 28, 0.003, 0.0, 0)


func _build_overlay() -> void:
	_overlay_layer = CanvasLayer.new()
	_overlay_layer.layer = 20
	add_child(_overlay_layer)
	_overlay = ColorRect.new()
	_overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = LINK_SHADER
	_overlay_mat = ShaderMaterial.new()
	_overlay_mat.shader = sh
	_overlay.material = _overlay_mat
	_overlay.visible = false
	_overlay_layer.add_child(_overlay)
	_overlay_label = HubUI.label("", 60, HubUI.CYAN)
	_overlay_label.set_anchors_preset(Control.PRESET_CENTER)
	_overlay_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_overlay_label.offset_left = -500
	_overlay_label.offset_right = 500
	_overlay_label.offset_top = -40
	_overlay_label.offset_bottom = 40
	_overlay_label.visible = false
	_overlay_layer.add_child(_overlay_label)


# ----------------------------------------------------------------- life
func _process(delta: float) -> void:
	_t += delta
	# Crane drifts along its rails.
	if crane:
		crane.position.x = 31.5 + sin(_t * 0.07) * 8.0   # stops short of the shared frame (x 40.6+) so the load never hangs in front of its sign
		crane_hook.position.z = -1.5 + sin(_t * 0.11) * 2.5
	_step_walkers(delta)
	_step_sweeper(delta)
	_swap_t += delta
	if _swap_t >= BayData.pod_swap_seconds():
		_swap_t = 0.0
		swap_pods()
	_announce_t -= delta
	if _announce_t <= 0.0:
		_announce_t = BayData.announce_seconds()
		announce_next()


func _step_walkers(delta: float) -> void:
	var cam_pos := hub.focus_cam.global_position if hub and hub.is_focused() else Vector3(9999, 0, 9999)
	for w in walkers:
		var root: Node3D = w["root"]
		var parts: Dictionary = w["parts"]
		# Never block a focused view: walkers right at the camera step out of it.
		root.visible = Vector2(root.position.x - cam_pos.x, root.position.z - cam_pos.z).length() > 1.6
		if float(w["wait"]) > 0.0:
			w["wait"] = float(w["wait"]) - delta
			PilotModel.animate(parts, 0.0, 0.0)
			continue
		var target: Vector3 = WAYPOINTS[int(w["target"])]
		var to := target - root.position
		to.y = 0.0
		var step := 1.3 * delta
		if to.length() <= step:
			root.position = target
			w["target"] = (int(w["target"]) + 1) % WAYPOINTS.size()
			w["wait"] = _rng.randf_range(1.5, 4.5)
			if _rng.randf() < 0.35 and root.global_position.distance_to(cam_pos) > 5.0:
				HubFX.say(root, ["Pod's free, go.", "Frame's busy again.", "Lost a whole arm out there.", "Crate counter's open.", "Two more levels and I'm out of here."][_rng.randi() % 5], 2.5)
			continue
		var dir := to.normalized()
		root.position += dir * step
		root.rotation.y = lerp_angle(root.rotation.y, atan2(-dir.x, -dir.z), minf(1.0, delta * 8.0))
		w["anim"] = float(w["anim"]) + delta * 0.32
		PilotModel.animate(parts, float(w["anim"]), 0.55)


func _step_sweeper(delta: float) -> void:
	if sweeper == null:
		return
	for c in sweeper.get_children():
		if c.name.begins_with("Brush"):
			(c as Node3D).rotation.y += delta * 9.0
	_beacon_mat.emission_energy_multiplier = 1.5 + 2.0 * maxf(0.0, sin(_t * 6.0))
	if _sweep_wait > 0.0:
		_sweep_wait -= delta
		return
	var target: Vector3 = SWEEP_LOOP[_sweep_i]
	var to := target - sweeper.position
	to.y = 0.0
	var step := 0.8 * delta
	if to.length() <= step:
		sweeper.position = target
		_sweep_i = (_sweep_i + 1) % SWEEP_LOOP.size()
		_sweep_wait = 1.2
		return
	var dir := to.normalized()
	sweeper.position += dir * step
	sweeper.rotation.y = lerp_angle(sweeper.rotation.y, atan2(-dir.x, -dir.z), minf(1.0, delta * 3.0))


## A low service rail below MIND THE CRANE. Keep the tray on the wall and
## the connector in the floor so the bench can fade as the pilot passes.
func _bench_feed() -> void:
	var f := Detail.new()
	var rail := Vector3(47.498, 0.781, 29.232)
	f.box(Vector3(0.231, 0.874, 2.684), rail, Detail.SHADOW)
	for y in [0.427, 1.149]:
		f.box(Vector3(0.096, 0.092, 2.724), Vector3(47.351, y, rail.z), Detail.STEEL)
		for i in 4:
			var p := Vector3(47.316, y, 28.036 + i * 0.791)
			f.tube(p, p + Vector3.LEFT * 0.061, 0.046, Detail.SILVER, 6)
	# Two breaker toggles next to the shrouded cable socket.
	for i in 2:
		var p := Vector3(47.336, 0.783, 28.516 + i * 0.364)
		f.box(Vector3(0.129, 0.572, 0.313), p, Detail.STEEL)
		f.box(Vector3(0.071, 0.331, 0.212), p + Vector3(-0.079, -0.033, 0), Detail.SHADOW)
		f.box(Vector3(0.146, 0.101, 0.154), p + Vector3(-0.148, -0.014, 0),
			Detail.AMBER, Vector3(0, 0, 0.427))
		f.box(Vector3(0.037, 0.052, 0.132), p + Vector3(-0.078, 0.186, 0), Detail.ICE, Vector3.ZERO, "lamp")
	var socket := Vector3(47.439, 0.789, 28.168)
	f.tube(socket, socket + Vector3.LEFT * 0.204, 0.179, Detail.AMBER, 10)
	f.tube(socket + Vector3.LEFT * 0.181, socket + Vector3.LEFT * 0.322, 0.116, Detail.SHADOW)
	f.lead([Vector3(47.133, 0.789, 28.168), Vector3(47.002, 0.728, 28.168),
		Vector3(46.951, 0.555, 28.168), Vector3(46.991, 0.309, 28.168),
		Vector3(47.099, 0.152, 28.168), Vector3(47.099, 0.091, 28.168)], 0.061, Detail.COPPER, "paint")
	f.box(Vector3(0.273, 0.121, 0.272), Vector3(47.106, 0.071, 28.168), Detail.STEEL)
	# Reverse the cable behind the front of the chest. The tread cover
	# ends in a flush pickup under its right foot, off the striped frame.
	f.paving(Rect2(46.983, 27.185, 0.235, 1.087), 0.021, Detail.SHADOW, "rubber")
	f.paving(Rect2(45.628, 27.185, 1.357, 0.235), 0.021, Detail.SHADOW, "rubber")
	for i in 6:
		f.paving(Rect2(47.004, 27.221 + i * 0.146, 0.196, 0.094), 0.026, Detail.AMBER if i % 3 == 0 else Detail.STEEL, "paint")
	for i in 7:
		f.paving(Rect2(45.961 + i * 0.144, 27.207, 0.097, 0.193), 0.026, Detail.STEEL if i % 3 else Detail.AMBER, "paint")
	f.paving(Rect2(45.587, 27.128, 0.339, 0.342), 0.024, Detail.STEEL, "steel")
	f.paving(Rect2(45.669, 27.211, 0.173, 0.17), 0.027, Detail.COPPER, "paint")
	_spares(f)
	f.build(self, "BenchFeed")


func _spares(f: Detail) -> void:
	var p := Vector3(47.224, 0.846, 29.79)
	# A shallow parts tray just beyond the lead, reinforced underneath.
	f.box(Vector3(0.35, 0.054, 1.196), p, Detail.STEEL)
	f.box(Vector3(0.05, 0.123, 1.207), p + Vector3(-0.161, 0.038, 0), Detail.COPPER)
	for z in [-0.582, -0.093, 0.586]:
		f.box(Vector3(0.317, 0.095, 0.039), p + Vector3(0, 0.052, z), Detail.SILVER)
		f.beam(p + Vector3(0.165, -0.269, z), p + Vector3(-0.116, -0.015, z), 0.061, Detail.STEEL)
	for i in 3:
		var q := p + Vector3(-0.017, 0.033, 0.037 + i * 0.194)
		f.tube(q, q + Vector3.UP * 0.166, 0.076, Detail.SILVER, 8)
		f.tube(q + Vector3.UP * 0.084, q + Vector3.UP * 0.142, 0.078, Detail.COPPER if i else Detail.STEEL)
	for i in 2:
		var q := p + Vector3(-0.018, 0.027, -0.44 + i * 0.204)
		f.box(Vector3(0.166, 0.193, 0.142), q + Vector3.UP * 0.092, Detail.AMBER)
		for d in [-0.043, 0.043]:
			f.box(Vector3(0.049, 0.068, 0.023), q + Vector3(0, 0.19, d), Detail.SILVER)
