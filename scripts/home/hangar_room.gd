class_name HomeHangar
extends Node3D
## The hangar wing of your home base, west of the living quarters
## (Hub.ZONES["hangar"], x -34..-14, z 12..36). A tall bay where robots stand:
## the Robot Assembly gantry, the Robot Storage lineup, the Repair Dock and
## the Recycler. This file builds the shell (walls, roof, floor, lights) and
## places one HomeStationSlot per hangar station; each station's look and
## interaction lives in its own script in scripts/home/stations/.
##
## The wing opens into the Base through the wide gap in the Base's west wall
## (HubBaseRoom.HANGAR_GAP).

const WALL := Color(0.16, 0.17, 0.2)
const HEIGHT := 7.0

## Station bays in the hangar (world positions on the floor, footprint size).
const BAYS := {
	"assembly": {"pos": Vector3(-24, 0, 24.5), "size": Vector3(6.0, 5.5, 6.0)},
	"storage": {"pos": Vector3(-24, 0, 14.2), "size": Vector3(18.0, 4.2, 2.6)},
	"repair_dock": {"pos": Vector3(-30.2, 0, 33.0), "size": Vector3(4.6, 3.0, 4.0)},
	"recycler": {"pos": Vector3(-18.5, 0, 33.4), "size": Vector3(3.4, 2.8, 3.0)},
	# C71: test booth in the west corner by the storage line, mouth facing east.
	"firing_range": {"pos": Vector3(-31.3, 0, 18.3), "size": Vector3(3.0, 2.9, 3.0), "rot": PI / 2},
}

var hub: Hub
var room: Node3D
var rect: Rect2
var slots: Dictionary = {}       # station id -> HomeStationSlot


func setup(p_hub: Hub, p_room: Node3D) -> void:
	hub = p_hub
	room = p_room
	rect = Hub.ZONES["hangar"]
	_build_shell()
	preload("res://scripts/home/hangar_service.gd").build(self)
	for id in BAYS:
		_add_slot(String(id))


## Creates the slot for a hangar station. The station script (if present in
## scripts/home/stations/<id>.gd) provides `static func build(slot, level)`.
func _add_slot(id: String) -> HomeStationSlot:
	var bay: Dictionary = BAYS[id]
	var path := "res://scripts/home/stations/%s.gd" % id
	var scr: Script = load(path) if ResourceLoader.exists(path) else null
	var cb := Callable()
	if scr:
		cb = func(s: HomeStationSlot, lv: int) -> void: scr.call("build", s, lv)
	var slot := HomeStationSlot.make(hub, id, bay["size"], cb)
	slot.position = bay["pos"]
	slot.rotation.y = float(bay.get("rot", 0.0))   # stations face local +Z; square footprints only
	add_child(slot)
	slots[id] = slot
	return slot


func _build_shell() -> void:
	var x0 := rect.position.x
	var x1 := rect.end.x
	var z0 := rect.position.y
	var z1 := rect.end.y
	var xc := (x0 + x1) / 2
	var zc := (z0 + z1) / 2
	Hub.solid_box(self, Vector3(0.4, HEIGHT, rect.size.y), Vector3(x0, HEIGHT / 2, zc), WALL)
	Hub.solid_box(self, Vector3(rect.size.x, HEIGHT, 0.4), Vector3(xc, HEIGHT / 2, z0), WALL)
	Hub.solid_box(self, Vector3(rect.size.x, HEIGHT, 0.4), Vector3(xc, HEIGHT / 2, z1), WALL)
	# Above the Base roof line the shared wall continues up to the hangar roof.
	Hub.solid_box(self, Vector3(0.4, HEIGHT - 6.0, rect.size.y), Vector3(x1, 6.0 + (HEIGHT - 6.0) / 2, zc), WALL)
	RobotBuilder.add_box(self, Vector3(rect.size.x, 0.3, rect.size.y), Vector3(xc, HEIGHT + 0.15, zc), Color(0.11, 0.11, 0.13))
	_build_floor(x0, x1, z0, z1)
	_build_walls(x0, x1, z0, z1)
	_build_roof(x0, x1, z0, z1)
	_build_props()
	Hub.light(self, Vector3(-24, HEIGHT - 1.0, 18), Color(0.85, 0.92, 1.0), 2.6, 16)
	# Wash the work pad rather than the hook and the face of the bridge.
	var work := Hub.light(self, Vector3(-26.42, HEIGHT - 1.72, 29.18), Color(1.0, 0.85, 0.6), 2.4, 16)
	work.light_specular = 0.14
	# Service corner work lights (repair dock, recycler).
	Hub.light(self, Vector3(-29.6, 3.6, 31.2), Color(0.8, 1.0, 0.85), 1.6, 6.5)
	Hub.light(self, Vector3(-18.8, 3.4, 31.6), Color(1.0, 0.82, 0.55), 1.6, 6.0)
	var sign := hub.add_sign("HANGAR", Vector3(-14.3, 5.5, 25), HubUI.ACCENT, 64, self)
	sign.rotation.y = -PI / 2   # faces into the hangar (it faced the Base wall, mirrored from inside)
	sign.double_sided = false


## Sealed concrete with saw cuts, bay borders, a walkway lane from the
## Base doorway, door chevrons, stencils and floor drains.
func _build_floor(x0: float, x1: float, z0: float, z1: float) -> void:
	var xc := (x0 + x1) / 2
	var zc := (z0 + z1) / 2
	HangarKit.flat(self, Vector3(rect.size.x - 0.4, 0.02, rect.size.y - 0.4), Vector3(xc, 0.02, zc), "floor")
	var line := HangarKit.painted(Color(0.85, 0.68, 0.12))
	for id in BAYS:
		var b: Dictionary = BAYS[id]
		var p: Vector3 = b["pos"]
		var s: Vector3 = b["size"]
		for z in [-s.z / 2 - 0.25, s.z / 2 + 0.25]:
			HangarKit.flat(self, Vector3(s.x + 0.6, 0.006, 0.12), Vector3(p.x, 0.034, p.z + z), line)
		for x in [-s.x / 2 - 0.25, s.x / 2 + 0.25]:
			HangarKit.flat(self, Vector3(0.12, 0.006, s.z + 0.6), Vector3(p.x + x, 0.034, p.z), line)
	# Walkway lane: two white lines from the doorway (x1, z 22.6..27.4) west to the assembly.
	var lane := HangarKit.painted(Color(0.8, 0.82, 0.85))
	for z in [19.6, 29.4]:
		HangarKit.flat(self, Vector3(6.0, 0.006, 0.1), Vector3(x1 - 3.2, 0.034, z), lane)
	HangarKit.flat(self, Vector3(1.2, 0.006, 8.0), Vector3(x1 - 0.8, 0.033, 25.0), "hazard")
	# Chevrons pointing into the hangar.
	for k in 3:
		var c := Node3D.new()
		c.position = Vector3(x1 - 2.6 - k * 1.1, 0.035, 25.0)
		add_child(c)
		for sgn in [-1.0, 1.0]:
			HangarKit.flat(c, Vector3(0.9, 0.006, 0.18), Vector3(0, 0, sgn * 0.3), line, Vector3(0, sgn * 0.6, 0))
	# Stencils.
	for st in [["ASSEMBLY", Vector3(-24, 0.04, 28.6), 0.0], ["STORAGE", Vector3(-24, 0.04, 17.4), 0.0],
			["REPAIR", Vector3(-30.2, 0.04, 30.4), 0.0], ["RECYCLE", Vector3(-18.5, 0.04, 31.0), 0.0], ["RANGE", Vector3(-28.9, 0.04, 18.3), PI / 2], ["H-01", Vector3(-15.6, 0.04, 33.5), PI / 2]]:
		var l := HangarKit.label(self, st[1], String(st[0]), Color(0.9, 0.75, 0.2, 0.55), 160, 0.006)
		l.rotation = Vector3(-PI / 2, float(st[2]), 0)
		l.outline_size = 0
	# Drains.
	for p in [Vector3(-28.5, 0.035, 25.0), Vector3(-19.5, 0.035, 22.0), Vector3(-24.0, 0.035, 31.5)]:
		HangarKit.box(self, Vector3(0.5, 0.02, 0.5), p, "dark", Vector3.ZERO, 0.005)
		HangarKit.flat(self, Vector3(0.42, 0.012, 0.42), p + Vector3(0, 0.008, 0), "grate")


## Panelled inner walls with I-beam pilasters, a dark wainscot, light strips,
## a tool board and cable trays near the roof; a hazard frame on the doorway.
func _build_walls(x0: float, x1: float, z0: float, z1: float) -> void:
	var t := 0.06
	var ph := HEIGHT - 0.4
	# Panels (thin facing in front of each wall).
	HangarKit.flat(self, Vector3(t, ph, rect.size.y - 0.4), Vector3(x0 + 0.23, ph / 2, (z0 + z1) / 2), "panel")
	HangarKit.flat(self, Vector3(rect.size.x - 0.4, ph, t), Vector3((x0 + x1) / 2, ph / 2, z0 + 0.23), "panel")
	HangarKit.flat(self, Vector3(rect.size.x - 0.4, ph, t), Vector3((x0 + x1) / 2, ph / 2, z1 - 0.23), "panel")
	# Wainscot + kick strip.
	HangarKit.flat(self, Vector3(0.08, 1.1, rect.size.y - 0.4), Vector3(x0 + 0.27, 0.55, (z0 + z1) / 2), "dark")
	HangarKit.flat(self, Vector3(rect.size.x - 0.4, 1.1, 0.08), Vector3((x0 + x1) / 2, 0.55, z0 + 0.27), "dark")
	HangarKit.flat(self, Vector3(rect.size.x - 0.4, 1.1, 0.08), Vector3((x0 + x1) / 2, 0.55, z1 - 0.27), "dark")
	HangarKit.flat(self, Vector3(0.1, 0.16, rect.size.y - 0.4), Vector3(x0 + 0.3, 0.08, (z0 + z1) / 2), "hazard")
	HangarKit.flat(self, Vector3(rect.size.x - 0.4, 0.16, 0.1), Vector3((x0 + x1) / 2, 0.08, z1 - 0.3), "hazard")
	HangarKit.flat(self, Vector3(0.04, 0.05, rect.size.y - 0.6), Vector3(x0 + 0.33, 1.12, (z0 + z1) / 2), "glow_amber")
	HangarKit.flat(self, Vector3(rect.size.x - 0.6, 0.05, 0.04), Vector3((x0 + x1) / 2, 1.12, z1 - 0.33), "glow_amber")
	# I-beam pilasters.
	for z in [16.0, 20.0, 24.0, 28.0, 32.0]:
		_ibeam(Vector3(x0 + 0.38, 0, z), false)
	for x in [-30.0, -26.0, -22.0, -18.0]:
		_ibeam(Vector3(x, 0, z1 - 0.38), true)
		_ibeam(Vector3(x, 0, z0 + 0.38), true)
	# Cable trays (west + south walls) on brackets, with cable bundles.
	_tray(Vector3(x0 + 0.65, 5.3, z0 + 1.0), Vector3(x0 + 0.65, 5.3, z1 - 1.0))
	_tray(Vector3(x0 + 1.0, 5.3, z1 - 0.65), Vector3(x1 - 1.0, 5.3, z1 - 0.65))
	# Cable drops from the tray to the repair dock and the recycler.
	HangarKit.cable(self, Vector3(-31.5, 5.2, z1 - 0.65), Vector3(-31.8, 3.2, 34.3), 0.25, 0.035)
	HangarKit.cable(self, Vector3(-18.0, 5.2, z1 - 0.65), Vector3(-17.8, 3.4, 33.6), 0.3, 0.035)
	# Tool board on the west wall.
	var board := Node3D.new()
	board.position = Vector3(x0 + 0.3, 1.9, 22.0)
	board.rotation.y = PI / 2
	add_child(board)
	HangarKit.box(board, Vector3(2.6, 1.3, 0.05), Vector3.ZERO, HangarKit.painted(Color(0.12, 0.2, 0.22)))
	var hole_pts: Array = []
	for yy in 6:
		for xx in 13:
			hole_pts.append(Vector3(-1.2 + xx * 0.2, -0.5 + yy * 0.2, 0.026))
	HangarKit.rivets(board, hole_pts, Vector3.BACK, 0.012, "dark")
	for k in 5:
		var x := -1.0 + k * 0.5
		HangarKit.box(board, Vector3(0.06, 0.55 - k * 0.05, 0.03), Vector3(x, 0.05, 0.05), "chrome")
		HangarKit.torus(board, 0.03, 0.06, Vector3(x, 0.36 - k * 0.025, 0.05), "chrome", Vector3(PI / 2, 0, 0))
	for k in 4:
		HangarKit.cyl(board, 0.035, 0.4, Vector3(-0.9 + k * 0.6, -0.42, 0.06), "yellow" if k % 2 == 0 else HangarKit.painted(Color(0.8, 0.2, 0.15)), Vector3(0, 0, PI / 2), 10)
	HangarKit.label(board, Vector3(0, 0.75, 0.03), "TOOLS", HangarKit.AMBER, 48, 0.004)
	# Doorway frame (hazard jambs + header) on the hangar side of the Base gap.
	for z in [21.0, 29.0]:
		HangarKit.box(self, Vector3(0.3, 5.0, 0.3), Vector3(x1 - 0.35, 2.5, z), "hazard")
	HangarKit.box(self, Vector3(0.3, 0.4, 8.3), Vector3(x1 - 0.35, 5.0, 25.0), "yellow")
	for z in [21.0, 29.0]:
		HangarKit.cyl(self, 0.09, 0.16, Vector3(x1 - 0.35, 5.3, z), "glow_amber", Vector3.ZERO, 12)
	# Wall bay signs.
	for st in [["BAY A  ASSEMBLY", Vector3(x0 + 0.28, 4.4, 24.5), PI / 2], ["BAY B  SERVICE", Vector3(-24.0, 4.4, z1 - 0.28), PI]]:
		HangarKit.plate(self, Vector2(3.0, 0.45), st[1], String(st[0]), HangarKit.AMBER, 56, float(st[2]))


func _ibeam(p: Vector3, along_x: bool) -> void:
	var h := HEIGHT - 0.3
	if not along_x:
		# West wall: web out from the wall, flange facing the room (+X).
		HangarKit.box(self, Vector3(0.3, h, 0.06), p + Vector3(0, h / 2, 0), "gunmetal")
		HangarKit.box(self, Vector3(0.06, h, 0.36), p + Vector3(0.15, h / 2, 0), "gunmetal")
		HangarKit.box(self, Vector3(0.4, 0.06, 0.46), p + Vector3(0.05, 0.03, 0), "dark")
		return
	var sgn := 1.0 if p.z < 24.0 else -1.0
	HangarKit.box(self, Vector3(0.06, h, 0.3), p + Vector3(0, h / 2, 0), "gunmetal")
	HangarKit.box(self, Vector3(0.36, h, 0.06), p + Vector3(0, h / 2, sgn * 0.15), "gunmetal")
	HangarKit.box(self, Vector3(0.46, 0.06, 0.4), p + Vector3(0, 0.03, sgn * 0.05), "dark")


func _tray(a: Vector3, b: Vector3) -> void:
	var d := b - a
	var along_z := absf(d.z) > absf(d.x)
	var len := d.length()
	var mid := (a + b) / 2
	var size := Vector3(0.5, 0.04, len) if along_z else Vector3(len, 0.04, 0.5)
	HangarKit.box(self, size, mid, "steel", Vector3.ZERO, 0.01)
	for s in [-1.0, 1.0]:
		var sp := Vector3(s * 0.24, 0.07, 0) if along_z else Vector3(0, 0.07, s * 0.24)
		HangarKit.box(self, Vector3(0.03, 0.14, len) if along_z else Vector3(len, 0.14, 0.03), mid + sp, "steel", Vector3.ZERO, 0.005)
	# Cable bundle.
	var cols := [Color(0.1, 0.1, 0.11), Color(0.55, 0.12, 0.1), Color(0.1, 0.25, 0.5), Color(0.75, 0.55, 0.1)]
	for k in 4:
		var off := -0.15 + k * 0.1
		var p := mid + (Vector3(off, 0.07, 0) if along_z else Vector3(0, 0.07, off))
		HangarKit.cyl(self, 0.03, len - 0.1, p, HangarKit.painted(cols[k]), Vector3(PI / 2, 0, 0) if along_z else Vector3(0, 0, PI / 2), 8)
	# Brackets every 3 m.
	var n := int(len / 3.0)
	for k in n + 1:
		var p := a.lerp(b, float(k) / maxf(1, n))
		var wall_dir := Vector3(-1, 0, 0) if along_z else Vector3(0, 0, 1)
		HangarKit.box(self, Vector3(0.06, 0.5, 0.06), p + wall_dir * 0.35 + Vector3(0, 0.2, 0), "gunmetal")
		HangarKit.strut(self, p + wall_dir * 0.35 + Vector3(0, -0.15, 0), p - wall_dir * 0.2 + Vector3(0, -0.02, 0), 0.04, "gunmetal")


## Roof trusses with strip lights, and a bridge crane on two rails.
func _build_roof(x0: float, x1: float, z0: float, z1: float) -> void:
	var zc := (z0 + z1) / 2
	for x in [-31.0, -26.0, -21.0, -16.5]:
		HangarKit.box(self, Vector3(0.25, 0.5, rect.size.y), Vector3(x, HEIGHT - 0.3, zc), "gunmetal")
	# Cross ties (lattice feel).
	for z in [14.0, 20.0, 26.0, 32.0]:
		HangarKit.box(self, Vector3(rect.size.x - 0.5, 0.18, 0.14), Vector3((x0 + x1) / 2, HEIGHT - 0.2, z), "gunmetal")
	# Crane rails along Z at the side walls, the bridge spans X.
	var ry := HEIGHT - 1.05
	for x in [x0 + 0.9, x1 - 0.9]:
		HangarKit.box(self, Vector3(0.22, 0.3, rect.size.y - 0.6), Vector3(x, ry, zc), "yellow")
		HangarKit.flat(self, Vector3(0.08, 0.04, rect.size.y - 0.8), Vector3(x, ry + 0.17, zc), "steel")
		for z in [16.0, 24.0, 32.0]:
			HangarKit.box(self, Vector3(0.14, 0.9, 0.14), Vector3(x, ry + 0.55, z), "gunmetal")
	var bridge := Node3D.new()
	bridge.name = "Crane"
	bridge.position = Vector3((x0 + x1) / 2, ry + 0.3, 30.6)
	add_child(bridge)
	var span := rect.size.x - 1.8
	HangarKit.box(bridge, Vector3(span, 0.42, 0.3), Vector3(0, 0, -0.25), "yellow")
	HangarKit.box(bridge, Vector3(span, 0.42, 0.3), Vector3(0, 0, 0.25), "yellow")
	HangarKit.flat(bridge, Vector3(span - 0.4, 0.3, 0.02), Vector3(0, 0, -0.41), "hazard")
	for sx in [-1.0, 1.0]:
		HangarKit.box(bridge, Vector3(0.5, 0.36, 1.0), Vector3(sx * span / 2, -0.05, 0), "gunmetal")
	var hoist := Node3D.new()
	hoist.position = Vector3(2.0, -0.35, 0)
	bridge.add_child(hoist)
	HangarKit.box(hoist, Vector3(0.7, 0.4, 0.8), Vector3.ZERO, "gunmetal")
	HangarKit.cyl(hoist, 0.2, 0.6, Vector3(0, -0.05, 0), "dark", Vector3(PI / 2, 0, 0), 14)
	for sz in [-0.08, 0.08]:
		HangarKit.cyl(hoist, 0.012, 2.3, Vector3(0, -1.35, sz), "steel", Vector3.ZERO, 6)
	HangarKit.box(hoist, Vector3(0.3, 0.2, 0.24), Vector3(0, -2.55, 0), "yellow")
	HangarKit.torus(hoist, 0.06, 0.13, Vector3(0, -2.78, 0), "chrome", Vector3(PI / 2, 0, 0))
	HangarKit.label(bridge, Vector3(0, 0, -0.43), "SWL 12 t", Color(0.08, 0.08, 0.09), 64, 0.005).rotation.y = PI


## Tool carts, drums and a parts rack (static decor with simple collision).
func _build_props() -> void:
	_tool_cart(Vector3(-28.6, 0, 27.6), 0.4, Color(0.7, 0.14, 0.12))
	_tool_cart(Vector3(-16.4, 0, 18.4), -0.3, Color(0.16, 0.3, 0.55))
	for p in [Vector3(-33.2, 0, 27.6), Vector3(-33.0, 0, 28.5), Vector3(-32.3, 0, 28.0)]:
		var d := Node3D.new()
		d.position = p
		add_child(d)
		HangarKit.cyl(d, 0.3, 0.9, Vector3(0, 0.45, 0), HangarKit.painted(Color(0.15, 0.32, 0.2) if p.x < -33.1 else Color(0.6, 0.35, 0.1)), Vector3.ZERO, 18)
		for y in [0.2, 0.7]:
			HangarKit.torus(d, 0.29, 0.32, Vector3(0, y, 0), "gunmetal")
		HangarKit.cyl(d, 0.05, 0.03, Vector3(0.15, 0.91, 0), "chrome", Vector3.ZERO, 8)
	_collider(Vector3(-32.8, 0.45, 28.0), Vector3(1.4, 0.9, 1.6))


func _tool_cart(p: Vector3, rot: float, col: Color) -> void:
	var c := Node3D.new()
	c.name = "ToolCart"
	c.position = p
	c.rotation.y = rot
	add_child(c)
	var paint := HangarKit.painted(col)
	HangarKit.box(c, Vector3(1.0, 0.8, 0.55), Vector3(0, 0.58, 0), paint)
	HangarKit.box(c, Vector3(1.06, 0.04, 0.6), Vector3(0, 1.0, 0), "steel", Vector3.ZERO, 0.01)
	for k in 4:
		var y := 0.3 + k * 0.17
		HangarKit.flat(c, Vector3(0.94, 0.008, 0.01), Vector3(0, y + 0.08, 0.28), "dark")
		HangarKit.box(c, Vector3(0.36, 0.025, 0.03), Vector3(0, y, 0.29), "chrome", Vector3.ZERO, 0.008)
	for sx in [-0.42, 0.42]:
		for sz in [-0.2, 0.2]:
			HangarKit.cyl(c, 0.06, 0.05, Vector3(sx, 0.07, sz), "rubber", Vector3(0, 0, PI / 2), 10)
			HangarKit.box(c, Vector3(0.05, 0.08, 0.05), Vector3(sx, 0.15, sz), "gunmetal")
	# Handle and tools on top.
	HangarKit.cyl(c, 0.02, 0.5, Vector3(0.6, 0.9, 0), "chrome", Vector3(PI / 2, 0, 0), 8)
	for sz in [-0.22, 0.22]:
		HangarKit.box(c, Vector3(0.12, 0.03, 0.03), Vector3(0.54, 0.9, sz), "chrome")
	HangarKit.box(c, Vector3(0.42, 0.16, 0.22), Vector3(-0.2, 1.1, 0), HangarKit.painted(Color(0.85, 0.6, 0.1)))
	HangarKit.box(c, Vector3(0.3, 0.025, 0.04), Vector3(0.22, 1.035, 0.1), "chrome", Vector3(0, 0.5, 0))
	HangarKit.cyl(c, 0.025, 0.24, Vector3(0.25, 1.035, -0.12), HangarKit.painted(Color(0.8, 0.15, 0.1)), Vector3(0, 0.3, PI / 2), 8)
	HangarKit.cyl(c, 0.06, 0.12, Vector3(0.05, 1.08, -0.15), "steel", Vector3.ZERO, 12)
	_collider(c.to_global(Vector3(0, 0.55, 0)) if c.is_inside_tree() else p + Vector3(0, 0.55, 0), Vector3(1.1, 1.1, 0.7), rot)


func _collider(center: Vector3, size: Vector3, rot: float = 0.0) -> void:
	var body := StaticBody3D.new()
	body.position = center
	body.rotation.y = rot
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	body.add_child(cs)
	add_child(body)


func slot(id: String) -> HomeStationSlot:
	return slots.get(id)
