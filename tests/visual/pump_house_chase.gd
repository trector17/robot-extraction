extends "res://scripts/input/pilot_camera.gd"
## An authored follow shot for the straight M-08 crossing on seed 20417.
## Adjust the same shoulder and spring used by the pilot. Never move the
## camera through a wall, teleport it or switch to the headset.

const HEIGHT := 3.32
const LENGTH := 4.6
var aisle_z := 0.0
var ground_y := 0.0
var direction := 1.0
var _shoulder := 0.0
var _distance := 0.0
var _weight := 0.0
var _lift := 0.0


func prepare(origin: Vector3, heading: float) -> void:
	aisle_z = origin.z
	ground_y = origin.y
	direction = heading
	_shoulder = tp_lateral
	_distance = spring.spring_length


func track() -> float:
	var mark := (robot.global_position.z - aisle_z) * direction
	# Tilt up first so the centre ray stays over the hull as the arm
	# swings in. The camera is still inside the room at the final mark.
	_weight = smoothstep(-9.55, -4.48, mark)
	var tilt := smoothstep(-9.55, -6.85, mark)
	var inside := -2.2 if body_size.y > 2.5 else -8.0
	var angle := deg_to_rad(lerpf(-13.0, inside, tilt))
	tp_lateral = lerpf(_shoulder, 0.01, _weight)
	spring.spring_length = lerpf(_distance, LENGTH, _weight)
	_lift = ground_y + HEIGHT - robot.global_position.y - robot.chest_height + LENGTH * sin(angle)
	return angle


func _c(key: String, fallback: float) -> float:
	var normal := super._c(key, fallback)
	return lerpf(normal, _lift, _weight) if key == "tp_height" else normal
