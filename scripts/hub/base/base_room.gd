class_name HubBaseRoom
extends Node3D
## The pilot's private Base: the room shell (walls, window onto the Plaza,
## roof, floor, lights) and every interactive prop in it. Built by
## Hub._build_base(). Each prop lives in its own script in this folder:
##   HubBaseRig      link rig chair: sit-down, visor push-in, link burst
##   HubBaseDisplay  turntable with your robot, hover a part for its spec card
##   HubBaseBoard    run board: last report, totals, recent runs, launch chart
##   HomePipe        travel pipe capsule to the Plaza (scripts/home/travel_pipe.gd)
##   HomeHangar      west hangar wing (scripts/home/hangar_room.gd)
##   HubBaseCoffee   coffee machine (brew, steam, drink)
##   HubBaseBench    side-project corner of the home Workbench station (pocket drone)
##   HubBaseLocker   personal locker with your callsign
##   HubBaseBot      a cat-like maintenance bot that follows the pilot
##   HomeTrophyWall  trophy wall on the north wall (scripts/home/trophy_wall.gd, C88)
##   HubBaseCollectorCase  glass display cabinet for collection sets (C87)
## The mirror on the east wall (13.65, 0, 30) belongs to the plaza_life module.

const WorkshopBay := preload("res://scripts/hub/base/workshop_bay.gd")

const WALL := Color(0.18, 0.19, 0.22)
const WINDOW_X := Vector2(-11.0, -5.0)   # x range of the plaza window in the north wall
const WINDOW_Y := Vector2(1.0, 3.5)
const HANGAR_GAP := Vector2(21.0, 29.0)  # z range of the opening into the hangar wing (west wall)
## Floor obstacles (x, z, radius) the maintenance bot steers around.
const OBSTACLES: Array[Vector3] = [
	Vector3(-6, 26, 2.1), Vector3(-7.6, 25.8, 0.8), Vector3(-4.4, 25.8, 0.8),   # rig + monitors
	Vector3(5, 25, 2.2),                           # display stand
	Vector3(-13.2, 31, 1.4),                       # coffee counter
	Vector3(5.0, 35.1, 1.0), Vector3(6.6, 35.1, 1.0), Vector3(8.2, 35.1, 1.0),   # workbench + crate rack
	Vector3(12.9, 32.6, 0.9), Vector3(12.9, 34.4, 1.0),   # bunk + nightstand (east wall)
	Vector3(0.0, 20.6, 1.4),                       # intel table
	Vector3(8.4, 12.9, 1.1),                       # supply fabricator
	Vector3(13.3, 17, 0.9),                        # locker
	Vector3(10.9, 12.5, 1.35),                     # collector's case (north wall, east of the fabricator)
	Vector3(3.3, 12.6, 1.2), Vector3(5.5, 12.6, 1.2),   # trophy wall (north wall, C88)
	Vector3(13.3, 30, 1.0),                        # mirror
	Vector3(-13.3, 16.4, 0.7),                     # run board
	Vector3(-10.3, 34.9, 0.9), Vector3(-8.7, 34.9, 0.9),   # couch
	Vector3(-7.6, 35.3, 0.4), Vector3(13.0, 27.4, 0.4),    # decor lamp sockets
	Vector3(12.9, 13.0, 0.5), Vector3(-12.9, 35.0, 0.5), Vector3(-12.0, 12.9, 0.5),   # decor plant sockets
]

var hub: Hub
var rect: Rect2
var rig: HubBaseRig
var display: HubBaseDisplay
var board: HubBaseBoard
var pipe: HomePipe        # travel pipe capsule (home side)
var hangar: HomeHangar    # west wing: assembly, robot storage, repair dock, recycler
var quarters: HomeQuarters  # quarters stations: workbench, bunk, intel table, fabricator, planner
var trophies: HomeTrophyWall  # C88: trophy wall on the north wall
var coffee: HubBaseCoffee
var bench: HubBaseBench
var locker: HubBaseLocker
var bot: HubBaseBot
var collector_case: HubBaseCollectorCase


func build(p_hub: Hub) -> void:
	hub = p_hub
	rect = Hub.ZONES["base"]
	_build_shell()
	WorkshopBay.build(self)
	pipe = _add(HomePipe.new(), "HomePipe") as HomePipe
	hangar = _add(HomeHangar.new(), "Hangar") as HomeHangar
	quarters = _add(HomeQuarters.new(), "Quarters") as HomeQuarters
	trophies = _add(HomeTrophyWall.new(), "TrophyWall") as HomeTrophyWall
	rig = _add(HubBaseRig.new(), "LinkRig") as HubBaseRig
	display = _add(HubBaseDisplay.new(), "DisplayStand") as HubBaseDisplay
	board = _add(HubBaseBoard.new(), "RunBoard") as HubBaseBoard
	coffee = _add(HubBaseCoffee.new(), "Coffee") as HubBaseCoffee
	bench = _add(HubBaseBench.new(), "Workbench") as HubBaseBench
	locker = _add(HubBaseLocker.new(), "Locker") as HubBaseLocker
	collector_case = _add(HubBaseCollectorCase.new(), "CollectorCase") as HubBaseCollectorCase
	bot = _add(HubBaseBot.new(), "MaintBot") as HubBaseBot


func _add(n: Node3D, nm: String) -> Node3D:
	n.name = nm
	add_child(n)
	n.call("setup", hub, self)
	return n


## True if a floor point is inside the Base and clear of furniture.
func floor_clear(p: Vector3, margin: float = 0.3) -> bool:
	if p.x < rect.position.x + 0.8 or p.x > rect.end.x - 0.8 or p.z < rect.position.y + 0.8 or p.z > rect.end.y - 0.8:
		return false
	for o in OBSTACLES:
		if Vector2(p.x - o.x, p.z - o.y).length() < o.z + margin:
			return false
	return true


func _build_shell() -> void:
	var x0 := rect.position.x
	var x1 := rect.end.x
	var z0 := rect.position.y
	var z1 := rect.end.y
	var zc := (z0 + z1) / 2
	# South / east walls; the west wall has a wide opening into the hangar wing.
	Hub.solid_box(self, Vector3(rect.size.x, 6, 0.4), Vector3(0, 3, z1), WALL)
	Hub.solid_box(self, Vector3(0.4, 6, rect.size.y), Vector3(x1, 3, zc), WALL)
	var hz0 := HANGAR_GAP.x
	var hz1 := HANGAR_GAP.y
	Hub.solid_box(self, Vector3(0.4, 6, hz0 - z0), Vector3(x0, 3, (z0 + hz0) / 2), WALL)
	Hub.solid_box(self, Vector3(0.4, 6, z1 - hz1), Vector3(x0, 3, (hz1 + z1) / 2), WALL)
	Hub.solid_box(self, Vector3(0.4, 1.0, hz1 - hz0), Vector3(x0, 5.5, (hz0 + hz1) / 2), WALL)   # lintel
	RobotBuilder.add_box(self, Vector3(0.5, 0.12, hz1 - hz0), Vector3(x0, 4.95, (hz0 + hz1) / 2), HubUI.ACCENT, true)
	# North wall: solid (you arrive by travel pipe now) with a window onto the plaza.
	var wx0 := WINDOW_X.x
	var wx1 := WINDOW_X.y
	_wall_piece(x0, wx0, 0, 6, z0)
	_wall_piece(wx0, wx1, 0, WINDOW_Y.x, z0)
	_wall_piece(wx0, wx1, WINDOW_Y.y, 6, z0)
	_wall_piece(wx1, x1, 0, 6, z0)
	_build_window(z0)
	# Roof with recessed light panels.
	RobotBuilder.add_box(self, Vector3(rect.size.x, 0.3, rect.size.y), Vector3(0, 6.1, zc), Color(0.12, 0.12, 0.14))
	for p in [Vector3(-6, 5.93, 20), Vector3(6, 5.93, 20), Vector3(-6, 5.93, 30), Vector3(6, 5.93, 30)]:
		RobotBuilder.add_box(self, Vector3(3.2, 0.04, 0.5), p, Color(0.85, 0.9, 1.0), true)
	# Floor: concrete, a hazard-striped rig pad, baseboard glow. (Rugs are decor
	# sockets now: scripts/home/decor/decor.gd; HomeDecor finds the floor and
	# walls by their base colour to apply the theme.)
	var floor_mesh := RobotBuilder.add_box(self, Vector3(rect.size.x - 1, 0.02, rect.size.y - 1),
		Vector3(0, 0.02, zc), HomeDecor.FLOOR_BASE)
	# Keep the planner's theme-aware base colour. Only this slab gets the
	# rough finish, so terminal glass and robot paint retain their reflections.
	var concrete := RobotBuilder.make_mat(HomeDecor.FLOOR_BASE, false, 2.0, "matte")
	concrete.roughness = 0.86
	concrete.metallic = 0.02
	concrete.metallic_specular = 0.16
	floor_mesh.material_override = concrete
	for i in 9:
		var t := float(i) / 8.0
		RobotBuilder.add_box(self, Vector3(0.35, 0.012, 0.12), Vector3(lerpf(-8.2, -3.8, t), 0.035, 28.6), HubUI.ACCENT if i % 2 == 0 else Color(0.1, 0.1, 0.1))
	RobotBuilder.add_box(self, Vector3(4.6, 0.01, 0.06), Vector3(-6, 0.035, 23.2), HubUI.CYAN.darkened(0.3), true)
	RobotBuilder.add_box(self, Vector3(rect.size.x - 0.6, 0.05, 0.04), Vector3(0, 0.08, z1 - 0.22), HubUI.CYAN.darkened(0.5), true)
	# A low couch in the lounge corner (set dressing).
	Hub.solid_box(self, Vector3(2.6, 0.45, 0.8), Vector3(-9.5, 0.23, 34.9), Color(0.25, 0.3, 0.38))
	RobotBuilder.add_box(self, Vector3(2.6, 0.6, 0.2), Vector3(-9.5, 0.75, 35.3), Color(0.22, 0.27, 0.34))
	# Lights (same three as before).
	Hub.light(self, Vector3(-6, 5, 26), Color(0.4, 0.8, 1.0), 3.0, 14).light_specular = 0.33
	Hub.light(self, Vector3(6, 5, 22), Color(1.0, 0.75, 0.5), 3.0, 14).light_specular = 0.33
	Hub.light(self, Vector3(0, 5, 32), Color(1.0, 0.9, 0.8), 2.2, 14).light_specular = 0.33


func _wall_piece(xa: float, xb: float, ya: float, yb: float, z: float) -> void:
	if xb - xa < 0.01 or yb - ya < 0.01:
		return
	Hub.solid_box(self, Vector3(xb - xa, yb - ya, 0.4), Vector3((xa + xb) / 2, (ya + yb) / 2, z), WALL)


## Glass pane (with collision) in the north wall, so you can watch the
## plaza crowd from inside the Base.
func _build_window(z: float) -> void:
	var w := WINDOW_X.y - WINDOW_X.x
	var h := WINDOW_Y.y - WINDOW_Y.x
	var c := Vector3((WINDOW_X.x + WINDOW_X.y) / 2, (WINDOW_Y.x + WINDOW_Y.y) / 2, z)
	var body := StaticBody3D.new()
	body.name = "PlazaWindow"
	body.position = c
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(w, h, 0.1)
	cs.shape = bs
	body.add_child(cs)
	add_child(body)
	var glass := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(w, h, 0.03)
	glass.mesh = bm
	var gm := StandardMaterial3D.new()
	gm.albedo_color = Color(0.55, 0.8, 0.95, 0.12)
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.metallic = 0.6
	gm.roughness = 0.05
	glass.material_override = gm
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	body.add_child(glass)
	var frame := Color(0.1, 0.11, 0.13)
	for e in [[Vector3(w + 0.2, 0.14, 0.5), Vector3(0, -h / 2, 0)], [Vector3(w + 0.2, 0.14, 0.5), Vector3(0, h / 2, 0)],
			[Vector3(0.14, h, 0.5), Vector3(-w / 2, 0, 0)], [Vector3(0.14, h, 0.5), Vector3(w / 2, 0, 0)],
			[Vector3(0.08, h, 0.12), Vector3(-w / 6, 0, 0)], [Vector3(0.08, h, 0.12), Vector3(w / 6, 0, 0)]]:
		RobotBuilder.add_box(body, e[0], e[1], frame)
	# Inner sill with a little plant and a mug ring.
	RobotBuilder.add_box(body, Vector3(w, 0.06, 0.4), Vector3(0, -h / 2 - 0.02, 0.35), Color(0.3, 0.3, 0.33))
	RobotBuilder.add_cylinder(body, 0.09, 0.18, Vector3(w / 2 - 0.5, -h / 2 + 0.1, 0.35), Vector3.ZERO, Color(0.55, 0.3, 0.2))
	RobotBuilder.add_sphere(body, 0.13, Vector3(w / 2 - 0.5, -h / 2 + 0.28, 0.35), Color(0.25, 0.55, 0.3))
