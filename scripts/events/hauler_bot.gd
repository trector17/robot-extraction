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
var hit_by_player: bool = false   # ever shot by the player (drives faster)
var last_hit_player: bool = false # the latest attributed hit came from the player
var _stuck_t: float = 0.0
var _beacon: Node3D
var _beacon_t: float = 0.0


func _uses_brain() -> bool:
	return false


func _ready() -> void:
	super()
	always_tagged = true  # Tyler 12/18: an event target, keeps its tag (enemy tags hide)
	name_tag.text = "SCRAP HAULER"
	name_tag.modulate = Color(1.0, 0.75, 0.25)
	name_tag.font_size = 60
	name_tag.position.y = chest_height + 3.6
	_build_cargo()


func _build_cargo() -> void:
	# Armor, a dozer plow and a cargo bed of scrap bales, plus a spinning
	# amber beacon: reads as a transport at a glance. Built inside the
	# (already scaled) visual root, so sizes are pre-scale.
	var k := maxf(visual_root.scale.y, 0.01)
	var ch := chest_height / k
	var hazard := Color(0.95, 0.68, 0.12)
	var plate := Color(0.33, 0.34, 0.33)
	var armor := Node3D.new()
	armor.name = "Armor"
	visual_root.add_child(armor)
	for sx in [-1, 1]:
		RobotBuilder.add_box(armor, Vector3(0.14, 0.55, 2.0), Vector3(sx * 0.95, 0.42, 0.1), plate)
		RobotBuilder.add_box(armor, Vector3(0.16, 0.12, 2.02), Vector3(sx * 0.96, 0.62, 0.1), hazard)
	# Dozer plow (front is -z).
	RobotBuilder.add_box(armor, Vector3(2.2, 0.6, 0.16), Vector3(0, 0.38, -1.25), plate.darkened(0.2))
	for i in 5:
		RobotBuilder.add_box(armor, Vector3(0.22, 0.5, 0.04), Vector3(-0.88 + i * 0.44, 0.38, -1.34), hazard if i % 2 == 0 else Color(0.08, 0.08, 0.08))
	RobotBuilder.add_box(armor, Vector3(0.5, 0.2, 0.08), Vector3(-0.6, ch * 0.75, -0.62), Color(1.0, 0.95, 0.7), true)
	RobotBuilder.add_box(armor, Vector3(0.5, 0.2, 0.08), Vector3(0.6, ch * 0.75, -0.62), Color(1.0, 0.95, 0.7), true)
	var bed := Node3D.new()
	bed.name = "CargoBed"
	bed.position = Vector3(0, ch + 0.55, 0.25)
	visual_root.add_child(bed)
	RobotBuilder.add_box(bed, Vector3(2.0, 0.16, 2.5), Vector3.ZERO, plate)
	var cols := [Color(0.55, 0.38, 0.22), Color(0.45, 0.47, 0.5), Color(0.6, 0.5, 0.3), Color(0.4, 0.3, 0.25)]
	for i in 4:
		RobotBuilder.add_box(bed, Vector3(0.75, 0.6, 0.9), Vector3(-0.42 + (i % 2) * 0.84, 0.38, -0.55 + (i / 2) * 1.05), cols[i])
	RobotBuilder.add_box(bed, Vector3(0.7, 0.45, 0.8), Vector3(0.1, 0.9, 0.0), Color(0.5, 0.42, 0.3))
	for sz in [-1, 1]:
		RobotBuilder.add_box(bed, Vector3(2.0, 0.55, 0.08), Vector3(0, 0.32, sz * 1.25), hazard)
	for sx in [-1, 1]:
		RobotBuilder.add_box(bed, Vector3(0.08, 0.55, 2.5), Vector3(sx * 1.0, 0.32, 0), plate.lightened(0.1))
	_beacon = Node3D.new()
	_beacon.position = Vector3(0, 1.3, 0)
	bed.add_child(_beacon)
	RobotBuilder.add_cylinder(_beacon, 0.18, 0.2, Vector3.ZERO, Vector3.ZERO, Color(1.0, 0.6, 0.1))
	RobotBuilder.add_box(_beacon, Vector3(0.16, 0.18, 0.42), Vector3(0, 0, 0.16), Color(1.0, 0.7, 0.2), true)
	var l := SpotLight3D.new()
	l.light_color = Color(1.0, 0.6, 0.15)
	l.light_energy = 8.0
	l.spot_range = 22.0
	l.spot_angle = 28.0
	l.rotation.x = -0.3
	_beacon.add_child(l)
	EventFx.light(bed, Color(1.0, 0.65, 0.2), 10.0, 1.6, Vector3(0, 1.4, 0))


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
		var before := global_position
		move_and_slide()
		# Stuck = little real progress toward the waypoint (sliding along a
		# wall or pushing another bot counts as stuck too).
		var gained := (global_position - before).dot(dir)
		if gained < spd * delta * 0.3:
			_stuck_t += delta
			if _stuck_t > 1.2:
				_stuck_t = 0.0
				global_position += dir * 3.0 + Vector3(0, 0.3, 0)  # bulldoze past clutter
		else:
			_stuck_t = maxf(0.0, _stuck_t - delta)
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


## Tracks the last attacker like BountyMarkEvent, so a rival's killing blow
## after the player's hits isn't credited to the player. Hits with no
## attacker (storm lightning) don't change who gets the credit.
func _on_damaged(_slot: String, attacker: Robot) -> void:
	if attacker == null or attacker == self:
		return
	last_attacker = attacker
	last_hit_player = attacker.team == "player"
	if last_hit_player:
		hit_by_player = true


func progress() -> float:
	return float(wp) / float(maxi(1, route.size()))
