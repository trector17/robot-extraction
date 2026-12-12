extends Robot
## Minimal Robot driver for tests/combat_test: runs robot_tick and holds
## still (no AI, no input) so combat effects can be measured in isolation.


func _physics_process(delta: float) -> void:
	robot_tick(delta)
	velocity.x = 0.0
	velocity.z = 0.0
	move_and_slide()
