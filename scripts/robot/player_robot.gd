class_name PlayerRobot
extends Robot
## The robot the pilot controls through the link. Third-person "drone feed"
## camera, WASD movement, left/right mouse for each arm, Shift to boost
## (adds heat), E to pick up parts and strip wrecks.

const MOUSE_SENS := 0.0025
const BOOST_MULT := 1.6
const BOOST_HEAT := 18.0      # heat per second while boosting
const ACCEL := 10.0
const TURN_RATE := 12.0
const STRIP_TIME := 2.5       # seconds to strip one part (design doc: 5s; shortened for the slice)
const STRIP_RANGE := 4.5
const PICKUP_RANGE := 2.8
const CAMERA_HEIGHT := 0.9

var yaw: float = 0.0
var pitch: float = -0.2
var yaw_pivot: Node3D
var pitch_pivot: Node3D
var spring: SpringArm3D
var camera: Camera3D

var cargo_parts: Array = []
## Full part instances, parallel to cargo_parts (keeps condition/affixes).
var cargo_instances: Array = []
## LockedCrate being hauled (see scripts/loot/loot_interact.gd).
var carried_crate: LockedCrate = null
var loot_interact: LootInteract
var cargo_scrap: int = 0
var cargo_capacity: int = 6
var strip_progress: float = 0.0
var prompt_text: String = ""
var hit_flash: float = 0.0
var controls_enabled: bool = true


func _ready() -> void:
	team = "player"
	display_name = "Your bot"
	cargo_capacity = int(stats.get("cargo", 6))
	yaw = rotation.y

	yaw_pivot = Node3D.new()
	yaw_pivot.top_level = true  # camera rig ignores the robot's own rotation
	add_child(yaw_pivot)
	pitch_pivot = Node3D.new()
	yaw_pivot.add_child(pitch_pivot)
	spring = SpringArm3D.new()
	spring.spring_length = 6.5
	spring.collision_mask = 1
	var probe := SphereShape3D.new()
	probe.radius = 0.3
	spring.shape = probe
	spring.position = Vector3(0.9, 0, 0)  # over-the-shoulder offset
	pitch_pivot.add_child(spring)
	camera = Camera3D.new()
	camera.fov = 72
	camera.far = 400
	spring.add_child(camera)
	camera.current = true
	_update_camera_rig()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	loot_interact = LootInteract.new()
	add_child(loot_interact)


## Hauling a crate slows the bot and keeps the right arm busy.
func move_speed() -> float:
	return super() * LootInteract.carry_speed_mult(self)


func weapon_ready(slot: String) -> bool:
	return super(slot) and not (slot == "weapon_r" and carried_crate != null)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw -= event.relative.x * MOUSE_SENS
		pitch = clampf(pitch - event.relative.y * MOUSE_SENS, -1.2, 0.55)
	elif event.is_action_pressed("release_mouse"):
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	elif event is InputEventMouseButton and event.pressed and Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		get_viewport().set_input_as_handled()


func _physics_process(delta: float) -> void:
	robot_tick(delta)
	hit_flash = maxf(0.0, hit_flash - delta * 2.5)
	if dead or not controls_enabled:
		velocity.x = move_toward(velocity.x, 0.0, ACCEL * delta * 5.0)
		velocity.z = move_toward(velocity.z, 0.0, ACCEL * delta * 5.0)
		move_and_slide()
		_update_camera_rig()
		prompt_text = ""
		return

	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back")
	var dir := Basis(Vector3.UP, yaw) * Vector3(input.x, 0.0, input.y)
	var speed := move_speed()
	if can_act() and Input.is_action_pressed("boost") and input.length() > 0.1:
		speed *= BOOST_MULT
		add_heat(BOOST_HEAT * delta)
	if not can_act():
		dir = Vector3.ZERO
	var w := clampf(ACCEL * delta, 0.0, 1.0)
	velocity.x = lerpf(velocity.x, dir.x * speed, w)
	velocity.z = lerpf(velocity.z, dir.z * speed, w)
	move_and_slide()

	if can_act():
		rotation.y = lerp_angle(rotation.y, yaw, clampf(TURN_RATE * delta, 0.0, 1.0))
	_update_camera_rig()

	if Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		var aim := get_aim_point()
		if Input.is_action_pressed("fire_left"):
			fire_weapon("weapon_l", aim)
		elif Input.is_action_just_released("fire_left"):
			release_weapon("weapon_l", aim)
		if Input.is_action_pressed("fire_right"):
			fire_weapon("weapon_r", aim)
		elif Input.is_action_just_released("fire_right"):
			release_weapon("weapon_r", aim)
	_handle_interact(delta)


func _update_camera_rig() -> void:
	if yaw_pivot == null:
		return
	yaw_pivot.global_position = global_position + Vector3(0, chest_height + CAMERA_HEIGHT, 0)
	yaw_pivot.rotation = Vector3(0, yaw, 0)
	pitch_pivot.rotation = Vector3(pitch, 0, 0)


## World point under the crosshair (screen centre).
func get_aim_point() -> Vector3:
	var from := camera.global_position
	var fwd := -camera.global_transform.basis.z
	var to := from + fwd * 250.0
	var q := PhysicsRayQueryParameters3D.create(from, to, RAY_MASK, exclude_rids)
	q.collide_with_areas = true
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	return hit["position"] if not hit.is_empty() else to


# ------------------------------------------------------- salvage and pickups
func cargo_full() -> bool:
	return cargo_parts.size() >= cargo_capacity


func add_cargo(id: String, instance: Dictionary = {}) -> bool:
	if cargo_full():
		_log("Cargo hold full (%d parts). Extract to bank it." % cargo_capacity)
		return false
	cargo_parts.append(id)
	cargo_instances.append(instance if not instance.is_empty() else LootInteract.plain_instance(id))
	_log("+ %s [%s] stowed (%d/%d)" % [PartDB.part_name(id), PartDB.tier_name(id), cargo_parts.size(), cargo_capacity])
	if not (instance.get("affixes", []) as Array).is_empty():
		_log("    " + Loot.describe_instance(instance))
	return true


func _nearest_in_group(group: String, max_dist: float) -> Node3D:
	var best: Node3D = null
	var best_d := max_dist
	for n in get_tree().get_nodes_in_group(group):
		var node := n as Node3D
		if node == null or node == self:
			continue
		var d := node.global_position.distance_to(global_position)
		if d < best_d:
			best_d = d
			best = node
	return best


func _handle_interact(delta: float) -> void:
	prompt_text = ""
	# Auto-collect loose scrap from any nearby wreck.
	for w in get_tree().get_nodes_in_group("wrecks"):
		var wreck := w as Robot
		if wreck and wreck != self and wreck.salvage_scrap > 0 and wreck.global_position.distance_to(global_position) < STRIP_RANGE:
			var s := wreck.take_wreck_scrap()
			cargo_scrap += s
			_log("+ %d Scrap salvaged from %s" % [s, wreck.display_name])

	var pickup := _nearest_in_group("pickups", PICKUP_RANGE)
	if loot_interact and loot_interact.handle(delta, pickup, _nearest_wreck_with_salvage()):
		return
	if pickup:
		var pid := String(pickup.get("part_id"))
		prompt_text = "[E] Pick up %s" % PartDB.part_name(pid)
		if cargo_full():
			prompt_text = "Cargo full (%d/%d)" % [cargo_parts.size(), cargo_capacity]
		elif Input.is_action_just_pressed("interact"):
			if add_cargo(pid, pickup.get("instance") if pickup.get("instance") is Dictionary else {}):
				pickup.queue_free()
		return

	var wreck_node := _nearest_wreck_with_salvage()
	if wreck_node == null:
		strip_progress = 0.0
		return
	var next_id := String(wreck_node.salvage[0]["id"])
	if cargo_full():
		prompt_text = "Cargo full (%d/%d). Extract to bank your haul." % [cargo_parts.size(), cargo_capacity]
		strip_progress = 0.0
		return
	if Input.is_action_pressed("interact") and can_act():
		strip_progress += delta
		prompt_text = "Stripping %s... %d%%" % [PartDB.part_name(next_id), int(strip_progress / STRIP_TIME * 100.0)]
		if strip_progress >= STRIP_TIME:
			strip_progress = 0.0
			var entry := wreck_node.strip_next_entry()
			if not entry.is_empty():
				add_cargo(String(entry["id"]), entry.get("instance", {}))
	else:
		strip_progress = 0.0
		prompt_text = "Hold [E] to strip %s (%d part%s left)" % [PartDB.part_name(next_id), wreck_node.salvage.size(), "" if wreck_node.salvage.size() == 1 else "s"]


func _nearest_wreck_with_salvage() -> Robot:
	var best: Robot = null
	var best_d := STRIP_RANGE
	for w in get_tree().get_nodes_in_group("wrecks"):
		var r := w as Robot
		if r == null or r == self or r.salvage.is_empty():
			continue
		var d := r.global_position.distance_to(global_position)
		if d < best_d:
			best_d = d
			best = r
	return best


func _on_damaged(_slot: String, _attacker: Robot) -> void:
	hit_flash = 0.6
