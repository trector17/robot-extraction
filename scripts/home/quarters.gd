class_name HomeQuarters
extends Node3D
## Station bays in the living quarters of your home base (the original Base
## room, Hub.ZONES["base"]). One HomeStationSlot per quarters station; each
## station's look and interaction lives in scripts/home/stations/<id>.gd,
## which provides `static func build(slot: HomeStationSlot, level: int)`.
## The pilot station is the existing link rig (HubBaseRig), built with the lot.
## Also owns the room's decor (HomeDecor: sockets the Base Planner edits and
## the wall/floor theme colours).

## Station bays (world floor position, footprint size, yaw). Each station
## is built facing local +Z; rot turns it to face into the room. The south
## wall's middle (x -3.8..3.8) belongs to the Wanted board.
const BAYS := {
	"workbench": {"pos": Vector3(6.6, 0, 35.15), "size": Vector3(4.4, 2.3, 1.2), "rot": PI},
	"bed": {"pos": Vector3(12.85, 0, 33.9), "size": Vector3(3.5, 1.3, 1.9), "rot": -PI / 2},
	"intel_table": {"pos": Vector3(0.0, 0, 20.6), "size": Vector3(2.4, 1.3, 1.7), "rot": 0.0},
	"fabricator": {"pos": Vector3(8.4, 0, 12.85), "size": Vector3(1.9, 2.2, 1.1), "rot": 0.0},
	"planner": {"pos": Vector3(-3.4, 0, 12.3), "size": Vector3(1.2, 2.2, 0.3), "rot": 0.0},
}

var hub: Hub
var room: Node3D
var slots: Dictionary = {}       # station id -> HomeStationSlot
var decor: HomeDecor


func setup(p_hub: Hub, p_room: Node3D) -> void:
	hub = p_hub
	room = p_room
	for id in BAYS:
		_add_slot(String(id))
	decor = HomeDecor.new()
	decor.name = "Decor"
	add_child(decor)
	decor.setup(hub, room)


func _add_slot(id: String) -> HomeStationSlot:
	var bay: Dictionary = BAYS[id]
	var path := "res://scripts/home/stations/%s.gd" % id
	var scr: Script = load(path) if ResourceLoader.exists(path) else null
	var cb := Callable()
	if scr:
		cb = func(s: HomeStationSlot, lv: int) -> void: scr.call("build", s, lv)
	var slot := HomeStationSlot.make(hub, id, bay["size"], cb)
	slot.position = bay["pos"]
	slot.rotation.y = float(bay.get("rot", 0.0))
	add_child(slot)
	slots[id] = slot
	return slot


func slot(id: String) -> HomeStationSlot:
	return slots.get(id)


## The built station node of a slot (e.g. station("bed") as HomeBunk), or null.
func station(id: String) -> Node:
	var s := slot(id)
	if s == null or s.content == null:
		return null
	for c in s.content.get_children():
		if not c.is_queued_for_deletion():
			return c
	return null
