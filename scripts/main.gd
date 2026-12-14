extends Node
## Root node. Swaps between the hub, the garage (link rig console) and the
## Outer Yard when GameState asks. The game boots into the hub.

const GarageScript := preload("res://scripts/garage/garage.gd")
const YardScript := preload("res://scripts/yard/yard.gd")
const DeployWorldScript := preload("res://scripts/deploy/deploy_world.gd")
const HubScript := preload("res://scripts/hub/hub.gd")
const RingFightScript := preload("res://scripts/hub/arena/ring_fight.gd")
const RangeScript := preload("res://scripts/home/range/range_world.gd")

var current: Node


func _ready() -> void:
	LinkSequence.enabled = true  # C60: drop-in / hoist / wake beats play in the real game only
	GameState.scene_change_requested.connect(func(n: String) -> void: _swap.call_deferred(n))
	_swap("hub")


func _swap(scene_name: String) -> void:
	if scene_name != "yard" and scene_name != "yard_classic" and scene_name != "ring" and scene_name != "range":
		PlaytestMode.apply()  # test bankroll while data/playtest.json has enabled: true
	if current:
		current.queue_free()
		current = null
	match scene_name:
		"yard":
			current = DeployWorldScript.new()   # full Rustfield deployment
		"yard_classic":
			current = YardScript.new()          # original small Outer Yard
		"hub":
			current = HubScript.new()
		"ring":
			current = RingFightScript.new()     # piloted ranked bout (The Ring)
		"range":
			current = RangeScript.new()         # C71: home firing range test lane
		_:
			current = GarageScript.new()
	current.name = scene_name.capitalize()
	add_child(current)
