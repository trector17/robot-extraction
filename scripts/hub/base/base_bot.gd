class_name HubBaseBot
extends Node3D
## A small cat-like maintenance bot. It potters around the Base on its own,
## trots after the pilot when they walk off, sits and blinks when they stop,
## and chirps now and then. Walk up to it and press E to give it a pat.
## No physics body: it steers around HubBaseRoom.OBSTACLES.

const START := Vector3(-9.0, 0, 31.5)
const SPEED := 1.3
const TROT := 2.6
const FOLLOW_FAR := 3.4
const FOLLOW_NEAR := 1.9
const CHIRPS := ["mrrp?", "beep", "*whirr*", "prrt", "zzt!", "meep"]

var hub: Hub
var room: HubBaseRoom
var state: String = "wander"   # wander | follow | sit | pet
var target: Vector3
var body: Node3D
var head: Node3D
var tail: Node3D
var legs: Array[Node3D] = []
var eye_mats: Array[StandardMaterial3D] = []
var pet_it: HubInteractable
var rng := RandomNumberGenerator.new()
var _t: float = 0.0
var _wait: float = 0.0
var _chirp_t: float = 6.0
var _blink: float = 0.0
var _step: float = 0.0
var _state_t: float = 0.0


func setup(p_hub: Hub, p_room: Node3D) -> void:
	hub = p_hub
	room = p_room as HubBaseRoom
	rng.seed = 7171
	position = START
	target = START
	var shell := Color(0.82, 0.78, 0.7)
	var dark := Color(0.18, 0.18, 0.2)
	body = Node3D.new()
	body.position = Vector3(0, 0.2, 0)
	add_child(body)
	RobotBuilder.add_box(body, Vector3(0.24, 0.14, 0.4), Vector3.ZERO, shell)
	RobotBuilder.add_box(body, Vector3(0.25, 0.03, 0.3), Vector3(0, 0.075, 0.02), HubUI.ACCENT)
	RobotBuilder.add_box(body, Vector3(0.12, 0.012, 0.12), Vector3(0, 0.09, 0.08), dark)   # service hatch
	head = Node3D.new()
	head.position = Vector3(0, 0.12, -0.22)
	body.add_child(head)
	RobotBuilder.add_box(head, Vector3(0.2, 0.15, 0.16), Vector3.ZERO, shell)
	RobotBuilder.add_box(head, Vector3(0.17, 0.08, 0.02), Vector3(0, 0.0, -0.08), dark)   # face plate
	for sx in [-1, 1]:
		RobotBuilder.add_cone(head, 0.04, 0.0, 0.08, Vector3(sx * 0.065, 0.1, 0.01), Vector3(0, 0, -sx * 0.25), shell.darkened(0.1), false, 4)
		var e := RobotBuilder.add_box(head, Vector3(0.035, 0.03, 0.01), Vector3(sx * 0.04, 0.005, -0.092), HubUI.CYAN, true)
		eye_mats.append(e.material_override as StandardMaterial3D)
	tail = Node3D.new()
	tail.position = Vector3(0, 0.05, 0.2)
	body.add_child(tail)
	RobotBuilder.add_strut(tail, Vector3.ZERO, Vector3(0, 0.22, 0.12), 0.02, dark)
	RobotBuilder.add_sphere(tail, 0.022, Vector3(0, 0.23, 0.125), HubUI.ACCENT, true)
	for i in 4:
		var leg := Node3D.new()
		leg.position = Vector3(-0.09 if i % 2 == 0 else 0.09, -0.05, -0.13 if i < 2 else 0.13)
		body.add_child(leg)
		RobotBuilder.add_box(leg, Vector3(0.045, 0.14, 0.045), Vector3(0, -0.07, 0), dark)
		RobotBuilder.add_box(leg, Vector3(0.06, 0.02, 0.07), Vector3(0, -0.145, -0.01), dark)
		legs.append(leg)
	pet_it = HubInteractable.make("Pat the maintenance bot", pat, 1.4)
	add_child(pet_it)


func pilot_pos() -> Vector3:
	return hub.pilot.global_position if hub and hub.pilot else Vector3.INF


func pilot_inside() -> bool:
	var p := pilot_pos()
	return p != Vector3.INF and room.rect.has_point(Vector2(p.x, p.z))


func pat() -> void:
	state = "pet"
	_state_t = 1.6
	HubState.bump_stat("base_bot_pats")
	HubFX.float_text(self, Vector3(0, 0.55, 0), "<3", Color(1.0, 0.45, 0.6), 48, 0.4, 1.4)
	HubFX.say(self, ["prrrrr", "mrrp!", "*happy beeps*"][rng.randi() % 3], 1.6, 0.75, Color(1.0, 0.85, 0.9))


func _pick_wander() -> void:
	for i in 12:
		var p := Vector3(rng.randf_range(room.rect.position.x + 1.5, room.rect.end.x - 1.5), 0, rng.randf_range(room.rect.position.y + 1.5, room.rect.end.y - 1.5))
		if room.floor_clear(p, 0.4):
			target = p
			return
	target = position


func _process(delta: float) -> void:
	if hub == null or room == null:
		return
	_t += delta
	_state_t = maxf(0.0, _state_t - delta)
	var moving := 0.0
	var speed := SPEED
	# Decide.
	if state != "pet" or _state_t <= 0.0:
		var pp := pilot_pos()
		var d := Vector2(pp.x - position.x, pp.z - position.z).length() if pp != Vector3.INF else INF
		if pilot_inside() and not hub.is_focused() and d > FOLLOW_FAR:
			state = "follow"
		elif state == "follow" and d < FOLLOW_NEAR:
			state = "sit"
			_wait = rng.randf_range(3.0, 7.0)
		elif state == "pet":
			state = "sit"
			_wait = 2.0
		if state == "follow":
			var dir := Vector3(position.x - pp.x, 0, position.z - pp.z).normalized()
			target = Vector3(pp.x, 0, pp.z) + dir * (FOLLOW_NEAR - 0.3)
			speed = TROT
		elif state == "sit":
			_wait -= delta
			if _wait <= 0.0:
				state = "wander"
				_pick_wander()
		elif state == "wander":
			if Vector2(target.x - position.x, target.z - position.z).length() < 0.15:
				state = "sit"
				_wait = rng.randf_range(2.0, 5.0)
	# Move.
	if state == "follow" or state == "wander":
		var to := Vector3(target.x - position.x, 0, target.z - position.z)
		if to.length() > 0.08:
			var dir := to.normalized()
			var step := dir * minf(to.length(), speed * delta)
			var next := position + step
			if not room.floor_clear(next, 0.15):
				# Slide around the obstacle: try turning left, then right.
				var turned := false
				for ang in [0.9, -0.9, 1.6, -1.6]:
					var alt := position + step.rotated(Vector3.UP, ang)
					if room.floor_clear(alt, 0.15):
						next = alt
						dir = (alt - position).normalized()
						turned = true
						break
				if not turned:
					next = position
					if state == "wander":
						_pick_wander()
			if next != position:
				position = next
				rotation.y = lerp_angle(rotation.y, atan2(-dir.x, -dir.z), clampf(delta * 8.0, 0.0, 1.0))
				moving = speed / TROT
	# Animate.
	_step += delta * (6.0 + 10.0 * moving)
	for i in legs.size():
		var ph := 0.0 if i == 0 or i == 3 else PI
		legs[i].rotation.x = sin(_step + ph) * 0.6 * moving
	var sitting := state == "sit" or state == "pet"
	body.position.y = lerpf(body.position.y, 0.13 if sitting else 0.2 + absf(sin(_step)) * 0.012 * moving, clampf(delta * 6.0, 0.0, 1.0))
	body.rotation.x = lerpf(body.rotation.x, -0.25 if sitting else 0.0, clampf(delta * 6.0, 0.0, 1.0))
	tail.rotation.z = sin(_t * (9.0 if state == "pet" else 2.2)) * (0.6 if state == "pet" else 0.3)
	# Look at the pilot when close.
	var pp2 := pilot_pos()
	if pp2 != Vector3.INF and position.distance_to(pp2) < 4.0:
		var local := to_local(pp2 + Vector3(0, 1.4, 0)) - head.position - body.position
		head.rotation.y = lerp_angle(head.rotation.y, clampf(atan2(-local.x, -local.z), -0.8, 0.8), clampf(delta * 5.0, 0.0, 1.0))
		head.rotation.x = lerpf(head.rotation.x, clampf(atan2(local.y, Vector2(local.x, local.z).length()), -0.2, 0.6), clampf(delta * 5.0, 0.0, 1.0))
	else:
		head.rotation.y = lerp_angle(head.rotation.y, sin(_t * 0.7) * 0.4, clampf(delta * 2.0, 0.0, 1.0))
		head.rotation.x = lerpf(head.rotation.x, 0.0, clampf(delta * 2.0, 0.0, 1.0))
	# Blink and chirp.
	_blink -= delta
	if _blink <= 0.0:
		_blink = rng.randf_range(2.0, 5.0)
	var eye_s := 0.15 if _blink < 0.12 else 1.0
	for m in eye_mats:
		m.emission_energy_multiplier = 2.0 * eye_s
	_chirp_t -= delta
	if _chirp_t <= 0.0:
		_chirp_t = rng.randf_range(9.0, 18.0)
		if pp2 != Vector3.INF and position.distance_to(pp2) < 7.0 and not hub.is_focused():
			HubFX.say(self, CHIRPS[rng.randi() % CHIRPS.size()], 1.4, 0.75, Color(0.85, 0.95, 1.0))
