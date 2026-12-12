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

# Deployment extensions (EnemyDirector). All optional: the old Outer Yard
# never sets them, so its behaviour is unchanged.
signal alerted(robot: EnemyRobot)
var player_target: Robot          # the pilot this bot hunts by default
var patrol_route: Array = []      # Vector3 waypoints, cycled while on patrol
var route_index: int = 0
var use_steering: bool = false    # obstacle-avoiding steering + stuck checks
var investigate_pos: Vector3
var investigate_timer: float = 0.0
var last_attacker: Robot
var last_attacker_time: float = -100.0
var _stuck: Steering.StuckWatch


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
	if target != null and not is_instance_valid(target):
		target = null  # an extracted rival pilot left the map
	if target == null or not is_instance_valid(target) or target.dead:
		state = "patrol"
	investigate_timer = maxf(0.0, investigate_timer - delta)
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
			if use_steering:
				move_dir = Steering.steer(self, move_dir)
			face_dir = move_dir
		speed *= 0.8 if investigate_timer > 0.0 else 0.45
	if use_steering:
		if _stuck == null:
			_stuck = Steering.StuckWatch.new()
		if _stuck.update(global_position, delta, move_dir.length() > 0.1 and can_act()):
			_on_stuck()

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
	_select_target()
	if target == null or not is_instance_valid(target) or target.dead:
		if _route_think():
			return
		if global_position.distance_to(wander_target) < 1.5 or randf() < 0.1:
			wander_target = home + Vector3(randf_range(-10, 10), 0, randf_range(-10, 10))
		return
	var dist := global_position.distance_to(target.global_position)
	if state == "patrol" and dist < detect_range and has_line_of_sight():
		alert(true)
	elif state == "engage" and dist > detect_range * 2.2:
		state = "patrol"
	if state == "patrol":
		_route_think()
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
	if target == null or not is_instance_valid(target) or target.dead:
		target = player_target
		if target == null or not is_instance_valid(target) or target.dead:
			return
	state = "engage"
	if player_target == null or target == player_target:
		_log("%s has spotted you!" % display_name)
	alerted.emit(self)
	if spread_to_allies:
		for e in get_tree().get_nodes_in_group("enemies"):
			var other := e as EnemyRobot
			if other and other != self and not other.dead and other.global_position.distance_to(global_position) < 18.0:
				if other.state != "engage":
					other.target = target
				other.alert(false)


## Head for a spot (gunfire, an extract flare, a revealed pilot) for a while.
func investigate(pos: Vector3, seconds: float) -> void:
	investigate_pos = pos
	investigate_timer = seconds
	wander_target = pos


## Hostile robots this bot will fight besides its player target: AI rival
## pilots. Picks the nearest one it can see, biased toward its last
## attacker. With no rivals around, the target is left alone (old yard).
func _select_target() -> void:
	if player_target == null and target != null and not target.is_in_group("rivals") and not target.is_in_group("enemies"):
		player_target = target
	var rivals := get_tree().get_nodes_in_group("rivals")
	if rivals.is_empty():
		if (target == null or not is_instance_valid(target) or target.dead) and player_target and not player_target.dead:
			target = player_target
		return
	var now := Time.get_ticks_msec() / 1000.0
	var recent: Robot = last_attacker if last_attacker and is_instance_valid(last_attacker) and not last_attacker.dead and now - last_attacker_time < 4.0 else null
	if state == "engage" and target and is_instance_valid(target) and not target.dead:
		if recent and recent != target:
			target = recent
		return
	var best: Robot = null
	var best_score := INF
	var cands: Array = rivals.duplicate()
	if player_target and not player_target.dead:
		cands.append(player_target)
	for c in cands:
		var r := c as Robot
		if r == null or not is_instance_valid(r) or r.dead:
			continue
		var d := global_position.distance_to(r.global_position)
		if d > detect_range or not _can_see(r):
			continue
		var score := d - (15.0 if r == recent else 0.0)
		if score < best_score:
			best_score = score
			best = r
	if best:
		target = best
	elif recent:
		target = recent
	elif player_target and not player_target.dead:
		target = player_target


func _can_see(r: Robot) -> bool:
	var q := PhysicsRayQueryParameters3D.create(chest_point(), r.chest_point(), 1, exclude_rids)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## Patrol-route / investigate waypoint logic. Returns true if it set the
## wander target (so the old wander-near-home code is skipped).
func _route_think() -> bool:
	if investigate_timer > 0.0:
		wander_target = investigate_pos
		return true
	if patrol_route.is_empty():
		return false
	var flat := Vector2(global_position.x - wander_target.x, global_position.z - wander_target.z)
	if flat.length() < 2.5 or wander_target == home and route_index == 0:
		route_index = (route_index + 1) % patrol_route.size()
		var p: Vector3 = patrol_route[route_index]
		wander_target = p + Vector3(randf_range(-2, 2), 0, randf_range(-2, 2))
	return true


func _on_stuck() -> void:
	if patrol_route.size() > 0 and investigate_timer <= 0.0:
		route_index = (route_index + 1) % patrol_route.size()
		wander_target = patrol_route[route_index]
	else:
		wander_target = global_position + Vector3(randf_range(-8, 8), 0, randf_range(-8, 8))


func has_line_of_sight() -> bool:
	if target == null or not is_instance_valid(target):
		return false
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
	if attacker:
		last_attacker = attacker
		last_attacker_time = Time.get_ticks_msec() / 1000.0
		if target == null or not is_instance_valid(target) or target.dead or state != "engage":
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
