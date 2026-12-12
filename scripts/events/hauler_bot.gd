class_name HaulerBot
extends EnemyRobot
## The Scrap Hauler: a big armored transport bot that drives a fixed road
## route and never fights back (its escorts do). It is not put to sleep by
## the EnemyDirector, so it keeps driving when the player is far away; a
## stuck hauler hops forward along the route so the convoy always resolves.

signal reached_end(hauler: HaulerBot)

var route: Array = []          # Vector3 waypoints
var wp: int = 0
var drive_speed: float = 4.2
var finished: bool = false
var hit_by_player: bool = false
var _stuck_t: float = 0.0
var _beacon: Node3D
var _beacon_t: float = 0.0


func _uses_brain() -> bool:
	return false


func _ready() -> void:
	super()
	name_tag.text = "SCRAP HAULER"
	name_tag.modulate = Color(1.0, 0.75, 0.25)
	name_tag.font_size = 60
	name_tag.position.y = chest_height * 2.0 + 2.2
	_build_cargo()


func _build_cargo() -> void:
	# A cargo bed of scrap bales on top, plus a spinning amber beacon.
	var bed := Node3D.new()
	bed.name = "CargoBed"
	bed.position = Vector3(0, chest_height + 0.9, 0.2)
	visual_root.add_child(bed)
	RobotBuilder.add_box(bed, Vector3(1.9, 0.18, 2.4), Vector3.ZERO, Color(0.32, 0.30, 0.26))
	var cols := [Color(0.55, 0.38, 0.22), Color(0.45, 0.47, 0.5), Color(0.6, 0.5, 0.3)]
	for i in 3:
		RobotBuilder.add_box(bed, Vector3(0.55, 0.55, 0.7), Vector3(-0.6 + i * 0.6, 0.36, -0.5 + (i % 2) * 0.9), cols[i])
	RobotBuilder.add_box(bed, Vector3(1.9, 0.5, 0.08), Vector3(0, 0.3, 1.2), Color(0.85, 0.6, 0.15))
	RobotBuilder.add_box(bed, Vector3(1.9, 0.5, 0.08), Vector3(0, 0.3, -1.2), Color(0.85, 0.6, 0.15))
	_beacon = Node3D.new()
	_beacon.position = Vector3(0, 0.95, 0)
	bed.add_child(_beacon)
	RobotBuilder.add_box(_beacon, Vector3(0.2, 0.22, 0.5), Vector3(0, 0, 0.18), Color(1.0, 0.6, 0.1), true)
	var l := SpotLight3D.new()
	l.light_color = Color(1.0, 0.6, 0.15)
	l.light_energy = 6.0
	l.spot_range = 18.0
	l.spot_angle = 30.0
	l.rotation.x = -0.35
	_beacon.add_child(l)
	EventFx.light(bed, Color(1.0, 0.65, 0.2), 9.0, 1.5, Vector3(0, 1.2, 0))


func _physics_process(delta: float) -> void:
	robot_tick(delta)
	if dead or finished:
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		return
	drive(delta, true)


## Drives toward the next waypoint. physics=false moves kinematically (no
## collision), used when the convoy is far from everyone.
func drive(delta: float, physics: bool) -> void:
	if route.is_empty() or wp >= route.size():
		_finish()
		return
	var target: Vector3 = route[wp]
	var to := target - global_position
	to.y = 0.0
	if to.length() < 2.5:
		wp += 1
		if wp >= route.size():
			_finish()
		return
	var dir := to.normalized()
	var spd := drive_speed * (1.35 if hit_by_player else 1.0)
	if not can_act():
		spd *= 0.3
	if physics:
		velocity.x = dir.x * spd
		velocity.z = dir.z * spd
		move_and_slide()
		if Vector2(velocity.x, velocity.z).length() < spd * 0.25:
			_stuck_t += delta
			if _stuck_t > 2.5:
				_stuck_t = 0.0
				global_position += dir * 3.0 + Vector3(0, 0.3, 0)  # bulldoze past clutter
		else:
			_stuck_t = 0.0
	else:
		global_position += dir * spd * delta
	rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), clampf(3.0 * delta, 0.0, 1.0))
	_beacon_t += delta
	if _beacon:
		_beacon.rotation.y = _beacon_t * 4.0


func _finish() -> void:
	if finished:
		return
	finished = true
	reached_end.emit(self)


func _on_damaged(_slot: String, attacker: Robot) -> void:
	if attacker and attacker.team == "player":
		hit_by_player = true
		last_attacker = attacker


func progress() -> float:
	return float(wp) / float(maxi(1, route.size()))
