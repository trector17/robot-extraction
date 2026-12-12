extends Node3D
## A part lying on the ground (detached by cutting damage, or overflow from
## a searched container). Glows in its rarity colour. The player picks it
## up with [E]. Carries the full part instance when it has one, so
## condition and affixes survive the trip.

var part_id: String = ""
var instance: Dictionary = {}
var _spin: Node3D


func setup(id: String, p_instance: Dictionary = {}) -> void:
	part_id = id
	instance = p_instance
	add_to_group("pickups")
	var rarity := Loot.part_color(id)
	_spin = Node3D.new()
	add_child(_spin)
	var col: Color = RobotBuilder.part_color(PartDB.get_part(id), "player")
	RobotBuilder.add_box(_spin, Vector3(0.6, 0.6, 0.6), Vector3.ZERO, col, true)
	RobotBuilder.add_box(_spin, Vector3(0.66, 0.08, 0.66), Vector3(0, -0.2, 0), rarity, true)
	var light := OmniLight3D.new()
	light.light_color = rarity
	light.omni_range = 3.0
	light.light_energy = 1.5
	add_child(light)
	var label := Label3D.new()
	var tier := Loot.part_tier(id)
	var txt := "%s\n[%s]" % [PartDB.part_name(id), Loot.tier_name(tier)]
	var afx: Array = instance.get("affixes", [])
	if tier >= 3 and not afx.is_empty():
		var names: Array[String] = []
		for af in afx:
			names.append(String(Loot.section("affixes").get(String(af.get("id", "")), {}).get("name", af.get("id", "?"))))
		txt += "\n" + ", ".join(names)
	label.text = txt
	label.modulate = rarity.lightened(0.2)
	label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	label.pixel_size = 0.008
	label.font_size = 40
	label.outline_size = 8
	label.position = Vector3(0, 1.0, 0)
	add_child(label)


func _process(delta: float) -> void:
	if _spin:
		_spin.rotate_y(delta * 2.0)
		_spin.position.y = 0.15 * sin(Time.get_ticks_msec() * 0.003)
