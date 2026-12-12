extends Node
## Root node. Swaps between the garage and the Outer Yard when GameState asks.

const GarageScript := preload("res://scripts/garage/garage.gd")
const YardScript := preload("res://scripts/yard/yard.gd")
const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")

var current: Node


func _ready() -> void:
	GameState.scene_change_requested.connect(func(n: String) -> void: _swap.call_deferred(n))
	_swap("garage")


func _swap(scene_name: String) -> void:
	if current:
		current.queue_free()
		current = null
	match scene_name:
		"yard":
			current = DeployWorldScript.new()   # full Rustfield deployment
		"yard_classic":
			current = YardScript.new()          # original small Outer Yard
		_:
			current = GarageScript.new()
	current.name = scene_name.capitalize()
	add_child(current)
