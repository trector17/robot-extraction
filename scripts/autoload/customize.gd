extends Node
## Cosmetic customisation that belongs to the pilot (autoload "Customize"):
## the robot's paint job. Saved to user://scrapline_custom.json, separate
## from raid progress. RobotPaint reads robot_paint for every player robot.

signal paint_changed

const SAVE_PATH := "user://scrapline_custom.json"
const PaintScript := preload("res://scripts/custom/robot_paint.gd")

var save_path: String = SAVE_PATH
var robot_paint: Dictionary = {}


func _ready() -> void:
	load_custom()


func set_paint(p: Dictionary, persist: bool = true) -> void:
	robot_paint = p.duplicate(true)
	if persist:
		save_custom()
	paint_changed.emit()


func reset() -> void:
	robot_paint = PaintScript.default_paint()
	save_custom()
	paint_changed.emit()


func to_dict() -> Dictionary:
	return {"version": 1, "robot_paint": robot_paint}


func save_custom() -> void:
	var f := FileAccess.open(save_path, FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(to_dict(), "  "))


func load_custom() -> void:
	robot_paint = PaintScript.default_paint()
	if not FileAccess.file_exists(save_path):
		return
	var f := FileAccess.open(save_path, FileAccess.READ)
	var data: Variant = JSON.parse_string(f.get_as_text()) if f else null
	if typeof(data) != TYPE_DICTIONARY:
		return
	var rp: Variant = data.get("robot_paint", {})
	if typeof(rp) == TYPE_DICTIONARY:
		robot_paint.merge(rp, true)
