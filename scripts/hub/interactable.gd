class_name HubInteractable
extends Node3D
## A spot in the hub the pilot can use with E. Place one anywhere, set
## prompt + action, and the hub shows "[E] prompt" when the pilot is close.
##
##   var it := HubInteractable.make("Play blackjack", func(): ..., 2.0)
##   it.position = Vector3(...)
##   add_child(it)

@export var prompt: String = "Use"
@export var radius: float = 2.0
var action: Callable
## Optional: returns "" if usable, or a reason shown instead of the prompt
## (for example "Casino opens at Garage Rank 5").
var locked_reason: Callable


static func make(p_prompt: String, p_action: Callable, p_radius: float = 2.0) -> HubInteractable:
	var it := HubInteractable.new()
	it.prompt = p_prompt
	it.action = p_action
	it.radius = p_radius
	return it


func _ready() -> void:
	add_to_group("hub_interactable")


func lock_text() -> String:
	return String(locked_reason.call()) if locked_reason.is_valid() else ""


func trigger() -> void:
	if lock_text() == "" and action.is_valid():
		action.call()
