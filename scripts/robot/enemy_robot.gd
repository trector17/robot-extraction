class_name EnemyRobot
extends Robot
## Rogue bot AI for the Outer Yard. Simple state machine:
##   patrol  -> wander near home until the player is seen or shoots it
##   engage  -> hold preferred range, strafe, fire at a chosen target part
## Uses the same parts as the player, so everything it carries is salvage.

var target: Robot
var home: Vector3
var state: String = "patrol"
var detect_range: float = 30.0
var aim_error_deg: float = 4.0
var wander_target: Vector3
var think_timer: float = 0.0
var strafe_dir: float = 1.0
var aim_slot: String = "chassis"
var name_tag: Label3D
## Key of the enemies table in parts.json ("scav", "sentinel", ...); picks
## the wreck's pocket loot table.
var enemy_type: String = ""


func _ready() -> void:
	add_to_group("enemies")
	home = global_position
	wander_target = home
	name_tag = Label3D.new()
	name_tag.text = display_name
	name_tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	name_tag.pixel_size = 0.008
	name_tag.font_size = 40
	name_tag.outline_size = 8
	name_tag.modulate = Color(1.0, 0.5, 0.4)
	name_tag.position = Vector3(0, chest_height + 1.6, 0)
	add_child(name_tag)
	died.connect(func(_r: Robot) -> void: WreckPockets.fill(self, enemy_type))
	died.connect(func(_r: Robot) -> void: _refresh_tag())
	think_timer = randf() * 0.5


func _physics_process(delta: float) -> void:
	robot_tick(delta)
	if dead:
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		return
	if target == null or target.dead:
		state = "patrol"
	think_timer -= delta
	if think_timer <= 0.0:
		think_timer = 0.6
		_think()

	var move_dir := Vector3.ZERO
	var face_dir := Vector3.ZERO
	var speed := move_speed()
	if state == "engage" and target:
		var to_t := target.global_position - global_position
		to_t.y = 0.0
		var dist := to_t.length()
		var fwd := to_t.normalized()
		face_dir = fwd
		var pref := _preferred_range()
		if dist > pref + 1.5:
			move_dir = fwd
		elif dist < pref - 2.5:
			move_dir = -fwd
		if _is_ranged_build():
			move_dir += fwd.cross(Vector3.UP) * strafe_dir * 0.6
		_try_fire(dist)
	else:
		var to_w := wander_target - global_position
		to_w.y = 0.0
		if to_w.length() > 1.0:
			move_dir = to_w.normalized()
			face_dir = move_dir
		speed *= 0.45

	if not can_act():
		move_dir = Vector3.ZERO
	if move_dir.length() > 1.0:
		move_dir = move_dir.normalized()
	velocity.x = lerpf(velocity.x, move_dir.x * speed, clampf(6.0 * delta, 0.0, 1.0))
	velocity.z = lerpf(velocity.z, move_dir.z * speed, clampf(6.0 * delta, 0.0, 1.0))
	move_and_slide()
	if face_dir.length() > 0.1 and can_act():
		rotation.y = lerp_angle(rotation.y, atan2(-face_dir.x, -face_dir.z), clampf(5.0 * delta, 0.0, 1.0))


func _think() -> void:
	if target == null or target.dead:
		if global_position.distance_to(wander_target) < 1.5 or randf() < 0.1:
			wander_target = home + Vector3(randf_range(-10, 10), 0, randf_range(-10, 10))
		return
	var dist := global_position.distance_to(target.global_position)
	if state == "patrol" and dist < detect_range and has_line_of_sight():
		alert(true)
	elif state == "engage" and dist > detect_range * 2.2:
		state = "patrol"
	if randf() < 0.25:
		strafe_dir = -strafe_dir
	# Pick which part to aim at: mostly the frame, sometimes limbs.
	var options: Array[String] = []
	for slot in target.parts:
		if not target.parts[slot]["destroyed"]:
			options.append(slot)
	if options.size() > 0:
		aim_slot = "chassis" if randf() < 0.5 and options.has("chassis") else options[randi() % options.size()]


func alert(spread_to_allies: bool) -> void:
	if state == "engage" or dead:
		return
	state = "engage"
	_log("%s has spotted you!" % display_name)
	if spread_to_allies:
		for e in get_tree().get_nodes_in_group("enemies"):
			var other := e as EnemyRobot
			if other and other != self and not other.dead and other.global_position.distance_to(global_position) < 18.0:
				other.alert(false)


func has_line_of_sight() -> bool:
	var q := PhysicsRayQueryParameters3D.create(chest_point(), target.chest_point(), 1, exclude_rids)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _is_ranged_build() -> bool:
	for slot in ["weapon_l", "weapon_r"]:
		if has_weapon(slot) and String(weapon_data(slot).get("kind", "")) == "ranged":
			return true
	return false


func _preferred_range() -> float:
	if _is_ranged_build():
		return 16.0
	return 2.2


func _try_fire(dist: float) -> void:
	if not can_act() or not has_line_of_sight():
		return
	var aim: Vector3 = target.chest_point()
	var pv: Node3D = target.pivots.get(aim_slot)
	if pv and pv.visible:
		aim = pv.global_position
	for slot in ["weapon_l", "weapon_r"]:
		if not has_weapon(slot):
			continue
		var w := weapon_data(slot)
		var melee := String(w.get("kind", "")) == "melee"
		var reach := float(w.get("range", 30)) + (1.5 if melee else 0.0)
		if dist > reach * (1.0 if melee else 0.9):
			continue
		# Leave some heat headroom so AI rarely overheats on purpose.
		if heat + float(w.get("heat", 0)) > 92.0:
			continue
		fire_weapon(slot, aim, 0.0 if melee else aim_error_deg)


func _on_damaged(_slot: String, attacker: Robot) -> void:
	if attacker and target == null:
		target = attacker
	alert(true)


func _refresh_tag() -> void:
	if name_tag == null:
		return
	if dead:
		name_tag.modulate = Color(1.0, 0.85, 0.4)
		var n := salvage.size()
		name_tag.text = "WRECK: %s\n%d part%s to strip" % [display_name, n, "" if n == 1 else "s"] if n > 0 else "WRECK: %s\n(stripped)" % display_name


func _process(_delta: float) -> void:
	if dead:
		_refresh_tag()
