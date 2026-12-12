class_name HubClickable
extends Area3D
## A 3D thing the player clicks while the camera is focused on a table,
## counter or machine (see Hub.focus_view). The hub raycasts the mouse
## against CLICK_LAYER each frame, shows the tooltip next to the cursor and
## calls click() on a mouse press. Tests can call click() directly.
##
##   var c := HubClickable.make(table, Vector3(0.2, 0.02, 0.1), pos, "Bet on 17", func(btn, p): ...)
##   c.highlight = some_mesh_instance   # optional: glows while hovered

signal clicked(button: int, world_pos: Vector3)
signal hover_changed(hovered: bool)

const CLICK_LAYER := 1 << 4   # physics layer 5, used only for clickables

var tooltip: String = ""
var enabled: bool = true
var highlight: MeshInstance3D
var highlight_color: Color = Color(1.0, 0.85, 0.3)
var hovered: bool = false
var payload: Variant = null   # free slot for the owner (bet id, item id...)
var _saved_mat: Material


static func make(parent: Node3D, size: Vector3, pos: Vector3, p_tooltip: String, cb: Callable = Callable()) -> HubClickable:
	var c := HubClickable.new()
	c.tooltip = p_tooltip
	c.position = pos
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	c.add_child(cs)
	parent.add_child(c)
	if cb.is_valid():
		c.clicked.connect(cb)
	return c


func _ready() -> void:
	collision_layer = CLICK_LAYER
	collision_mask = 0
	monitoring = false
	monitorable = true
	input_ray_pickable = false
	add_to_group("hub_clickable")


func click(button: int = MOUSE_BUTTON_LEFT, world_pos: Vector3 = Vector3.INF) -> void:
	if not enabled:
		return
	clicked.emit(button, global_position if world_pos == Vector3.INF else world_pos)


func set_hovered(h: bool) -> void:
	if h == hovered:
		return
	hovered = h
	if highlight:
		if h:
			_saved_mat = highlight.material_override
			var m := StandardMaterial3D.new()
			if _saved_mat is StandardMaterial3D:
				m = (_saved_mat as StandardMaterial3D).duplicate()
			m.emission_enabled = true
			m.emission = highlight_color
			m.emission_energy_multiplier = 1.2
			highlight.material_override = m
		else:
			highlight.material_override = _saved_mat
	hover_changed.emit(h)
