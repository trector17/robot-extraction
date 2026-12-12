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
	# Floor: sealed concrete with painted bay lines.
	RobotBuilder.add_box(self, Vector3(rect.size.x - 0.4, 0.02, rect.size.y - 0.4), Vector3(xc, 0.02, zc), Color(0.22, 0.22, 0.24))
	var line := Color(0.85, 0.7, 0.15)
	for id in BAYS:
		var b: Dictionary = BAYS[id]
		var p: Vector3 = b["pos"]
		var s: Vector3 = b["size"]
		for z in [-s.z / 2 - 0.2, s.z / 2 + 0.2]:
			RobotBuilder.add_box(self, Vector3(s.x + 0.4, 0.01, 0.1), Vector3(p.x, 0.035, p.z + z), line)
		for x in [-s.x / 2 - 0.2, s.x / 2 + 0.2]:
			RobotBuilder.add_box(self, Vector3(0.1, 0.01, s.z + 0.4), Vector3(p.x + x, 0.035, p.z), line)
	# Roof trusses and strip lights.
	for x in [-31.0, -26.0, -21.0, -16.5]:
		RobotBuilder.add_box(self, Vector3(0.25, 0.5, rect.size.y), Vector3(x, HEIGHT - 0.3, zc), Color(0.2, 0.2, 0.23))
		RobotBuilder.add_box(self, Vector3(0.35, 0.05, rect.size.y - 2.0), Vector3(x, HEIGHT - 0.58, zc), Color(0.85, 0.92, 1.0), true)
	Hub.light(self, Vector3(-24, HEIGHT - 1.0, 18), Color(0.85, 0.92, 1.0), 2.6, 16)
	Hub.light(self, Vector3(-24, HEIGHT - 1.0, 30), Color(1.0, 0.85, 0.6), 2.4, 16)
	var sign := hub.add_sign("HANGAR", Vector3(-14.3, 5.6, 25), HubUI.ACCENT, 64, self)
	sign.rotation.y = PI / 2


func slot(id: String) -> HomeStationSlot:
	return slots.get(id)
