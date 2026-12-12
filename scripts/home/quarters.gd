class_name HomeQuarters
extends Node3D
## Station bays in the living quarters of your home base (the original Base
## room, Hub.ZONES["base"]). One HomeStationSlot per quarters station; each
## station's look and interaction lives in scripts/home/stations/<id>.gd,
## which provides `static func build(slot: HomeStationSlot, level: int)`.
## The pilot station is the existing link rig (HubBaseRig), built with the lot.

## Station bays (world floor positions, footprint size).
const BAYS := {
	"workbench": {"pos": Vector3(2.0, 0, 34.6), "size": Vector3(3.6, 1.6, 1.6)},
	"bed": {"pos": Vector3(9.2, 0, 33.4), "size": Vector3(2.4, 1.2, 3.2)},
	"intel_table": {"pos": Vector3(0.0, 0, 20.0), "size": Vector3(2.6, 1.2, 1.8)},
	"fabricator": {"pos": Vector3(8.6, 0, 13.4), "size": Vector3(2.2, 2.4, 1.4)},
	"planner": {"pos": Vector3(-3.4, 0, 12.5), "size": Vector3(1.4, 2.2, 0.4)},
}

var hub: Hub
var room: Node3D
var slots: Dictionary = {}       # station id -> HomeStationSlot


func setup(p_hub: Hub, p_room: Node3D) -> void:
	hub = p_hub
	room = p_room
	for id in BAYS:
		_add_slot(String(id))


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


func slot(id: String) -> HomeStationSlot:
	return slots.get(id)
