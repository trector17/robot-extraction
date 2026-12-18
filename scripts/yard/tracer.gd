extends Node3D
## A travelling visual for an already resolved hitscan shot.

const Visuals := preload("res://scripts/combat/shot_visuals.gd")

var _from: Vector3
var _to: Vector3
var _distance: float
var _travel: float = 0.0
var _speed: float
var _arrival_hold := 0.035
var _direction: Basis
var _visual: Node3D
var _tail: float


func setup(from: Vector3, to: Vector3, tint: Color, width: float = 0.07, kind: String = "round") -> void:
	_from = from
	_to = to
	_distance = from.distance_to(to)
	_direction = Visuals.aim_basis(to - from)
	_speed = 260.0 if kind == "rail" else (105.0 if kind == "harpoon" else 145.0)
	_tail = 4.5 if kind == "rail" else (2.3 if kind == "precision" else 1.8)
	_visual = Node3D.new()
	add_child(_visual)
	Visuals.flight(_visual, kind, tint, width)
	_visual.scale.z = 0.01
	if is_inside_tree():
		global_transform = Transform3D(_direction, _from)


func _ready() -> void:
	top_level = true
	global_transform = Transform3D(_direction, _from)


func _process(delta: float) -> void:
	if _distance < 0.001:
		queue_free()
		return
	_travel = minf(_distance, _travel + _speed * delta)
	global_position = _from.lerp(_to, _travel / _distance)
	_visual.scale.z = clampf(_travel / _tail, 0.01, 1.0)
	if _travel >= _distance:
		_arrival_hold -= delta
		if _arrival_hold <= 0.0:
			queue_free()
