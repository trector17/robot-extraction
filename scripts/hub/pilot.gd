class_name HubPilot
extends CharacterBody3D
## The player's human pilot in the hub. Third-person orbit camera, WASD to
## walk, Shift to run, E to use the nearest HubInteractable. No combat.

const WALK_SPEED := 4.2
const RUN_SPEED := 7.5
const ACCEL := 12.0
const MOUSE_SENS := 0.0025
const ControlsConfig := preload("res://scripts/input/controls_config.gd")
const GRAVITY := 20.0

var yaw: float = PI
var pitch: float = -0.25
var yaw_pivot: Node3D
var pitch_pivot: Node3D
var spring: SpringArm3D
var camera: Camera3D
var model_root: Node3D
var model_parts: Dictionary = {}
var _stock_figure_visible := true
## Staged scenes ask the new body to sit: 1.0 seated, 0.0 standing, in the
## style the scene wants (&"bench" or &"chair"). Moving cancels it.
var seat_target := 0.0
var seat_style := &"bench"
var _stock_holder: Node3D
var anim_t: float = 0.0
var controls_enabled: bool = true
var nearest: HubInteractable


func _ready() -> void:
	add_to_group("hub_pilot")
	collision_layer = 2
	collision_mask = 1
	var shape := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.35
	cap.height = 1.8
	shape.shape = cap
	shape.position = Vector3(0, 0.9, 0)
	add_child(shape)

	model_root = Node3D.new()
	model_root.rotation.y = yaw
	add_child(model_root)
	rebuild_model()
	HubState.profile_changed.connect(rebuild_model)

	yaw_pivot = Node3D.new()
	yaw_pivot.top_level = true
	add_child(yaw_pivot)
	pitch_pivot = Node3D.new()
	yaw_pivot.add_child(pitch_pivot)
	spring = SpringArm3D.new()
	spring.spring_length = 3.7
	spring.collision_mask = 1
	var probe := SphereShape3D.new()
	probe.radius = 0.25
	spring.shape = probe
	spring.position = Vector3(0.5, 0, 0)
	pitch_pivot.add_child(spring)
	camera = Camera3D.new()
	camera.fov = 63
	camera.far = 300
	spring.add_child(camera)
	camera.current = true
	_update_camera()


func rebuild_model() -> void:
	for c in model_root.get_children():
		c.queue_free()
	var holder := Node3D.new()
	holder.visible = _stock_figure_visible
	model_root.add_child(holder)
	_stock_holder = holder
	model_parts = PilotModel.build(holder, PilotModel.look_from_profile(HubState.profile))


## The district art layer swaps in the new pilot body and hides this built-in
## figure. Its limbs keep animating, so it can reappear in any pose.
func set_stock_figure_visible(shown: bool) -> void:
	_stock_figure_visible = shown
	if is_instance_valid(_stock_holder):
		_stock_holder.visible = shown


func _unhandled_input(event: InputEvent) -> void:
	if not controls_enabled:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		# Hub look follows the Settings mouse multiplier / invert (via ControlsConfig).
		var sens := MOUSE_SENS * ControlsConfig.num("input", "mouse_sens", 0.0025) / 0.0025
		var inv := -1.0 if ControlsConfig.flag("input", "invert_y", false) else 1.0
		yaw -= event.relative.x * sens
		pitch = clampf(pitch - event.relative.y * sens * inv, -1.1, 0.4)
	elif event.is_action_pressed("release_mouse"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("interact") and nearest and nearest.lock_text() == "":
		get_viewport().set_input_as_handled()
		nearest.trigger()


func _physics_process(delta: float) -> void:
	var dir := Vector3.ZERO
	var speed := WALK_SPEED
	if controls_enabled:
		var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
		dir = Basis(Vector3.UP, yaw) * Vector3(input.x, 0.0, input.y)
		if Input.is_action_pressed("boost"):
			speed = RUN_SPEED
	var w := clampf(ACCEL * delta, 0.0, 1.0)
	velocity.x = lerpf(velocity.x, dir.x * speed, w)
	velocity.z = lerpf(velocity.z, dir.z * speed, w)
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	move_and_slide()

	var flat := Vector2(velocity.x, velocity.z)
	if flat.length() > 0.5:
		seat_target = 0.0
	if flat.length() > 0.3:
		model_root.rotation.y = lerp_angle(model_root.rotation.y, atan2(-flat.x, -flat.y), clampf(10.0 * delta, 0.0, 1.0))
	anim_t += delta * (flat.length() / WALK_SPEED)
	PilotModel.animate(model_parts, anim_t, clampf(flat.length() / WALK_SPEED, 0.0, 1.0))
	if controls_enabled and is_on_floor():
		SoundKit.pilot_walk(anim_t, clampf(flat.length() / RUN_SPEED, 0.0, 1.0))  # boots on the floor
	_update_camera()
	nearest = find_nearest_interactable()


func _update_camera() -> void:
	if yaw_pivot == null:
		return
	yaw_pivot.global_position = global_position + Vector3(0, 1.6, 0)
	yaw_pivot.rotation = Vector3(0, yaw, 0)
	pitch_pivot.rotation = Vector3(pitch, 0, 0)


## Nearest interactable within its own radius, preferring ones in front.
func find_nearest_interactable() -> HubInteractable:
	var best: HubInteractable = null
	var best_score := INF
	var fwd := -model_root.global_transform.basis.z
	for n in get_tree().get_nodes_in_group("hub_interactable"):
		var it := n as HubInteractable
		if it == null:
			continue
		var to := it.global_position - global_position
		to.y = 0.0
		var d2 := to.length_squared()
		if d2 > it.radius * it.radius or not it.is_visible_in_tree():   # cheap range test first
			continue
		var d := sqrt(d2)
		var facing := fwd.dot(to.normalized()) if d > 0.01 else 1.0
		var score := d - facing * 0.75
		if score < best_score:
			best_score = score
			best = it
	return best
