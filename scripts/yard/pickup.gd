extends Node3D
## An intact part lying on the ground (detached by cutting damage).
## The player picks it up with [E].

var part_id: String = ""
var _spin: Node3D


func setup(id: String) -> void:
	part_id = id
	add_to_group("pickups")
	_spin = Node3D.new()
	add_child(_spin)
	var col: Color = RobotBuilder.part_color(PartDB.get_part(id), "player")
	RobotBuilder.add_box(_spin, Vector3(0.6, 0.6, 0.6), Vector3.ZERO, col, true)
	var light := OmniLight3D.new()
	light.light_color = Color(1.0, 0.85, 0.4)
	light.omni_range = 3.0
	light.light_energy = 1.5
	add_child(light)
	var label := Label3D.new()
	label.text = "%s\n[%s]" % [PartDB.part_name(id), PartDB.tier_name(id)]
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
