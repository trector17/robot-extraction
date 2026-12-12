class_name PlazaCrowd
extends Node3D
## The plaza crowd: NPC pilots walking between waypoints (plaza spots and
## the neighbours' entrances), pausing to look around, plus a few standing
## chat groups that gesture. Plain Node3D figures moved in _process; no
## physics bodies. Obstacles are circles (statue, benches, carts, ...) the
## walkers steer around and are pushed out of; they never enter the Base.

const WALK_SPEED := 1.35
const SEP_DIST := 0.85
## Walkable area for crowd members (x -19.6..19.6, z -23.6..10.6). The Base
## starts at z = 12, so walkers can never reach it.
const BOUNDS := Rect2(-19.6, -23.6, 39.2, 34.2)
const BASE_RECT := Rect2(-14.6, 11.4, 29.2, 25.2)

const WAYPOINTS: Array[Vector3] = [
	# neighbours' entrances
	Vector3(-18.6, 0, -12), Vector3(-18.6, 0, -9.5),            # casino
	Vector3(18.8, 0, -12), Vector3(18.8, 0, -16), Vector3(18.8, 0, -21), Vector3(18.8, 0, -25),  # vendors
	Vector3(18.8, 0, 2),                                         # arcade
	Vector3(0, 0, -22.8), Vector3(-2, 0, -22.6), Vector3(2, 0, -22.6),  # arena gate
	Vector3(0, 0, 9.2), Vector3(2.2, 0, 8.8), Vector3(-2.2, 0, 8.8),    # outside the Base door
	# plaza spots
	Vector3(-10, 0, -17), Vector3(10, 0, -12), Vector3(-11, 0, -3), Vector3(11, 0, -6),
	Vector3(-6, 0, 2), Vector3(6, 0, 3), Vector3(-3, 0, -16), Vector3(4, 0, -15.5),
	Vector3(-13, 0, 1), Vector3(13, 0, 4), Vector3(0, 0, -1.5), Vector3(-14, 0, -8),
	Vector3(14, 0, -18), Vector3(-6, 0, -20), Vector3(7, 0, -20),
]


class Walker:
	var node: Node3D
	var parts: Dictionary
	var vel := Vector3.ZERO
	var target := Vector3.ZERO
	var speed := 1.35
	var pause := 0.0
	var anim_t := 0.0
	var phase := 0.0
	var stuck := 0.0


class Chatter:
	var node: Node3D
	var parts: Dictionary
	var phase := 0.0
	var group := 0


var hub: Hub
var walkers: Array[Walker] = []
var chatters: Array[Chatter] = []
var group_centers: Array[Vector3] = []
var group_speaker: Array[int] = []
## Obstacle circles: x, z = centre, y = radius.
var obstacles: PackedVector3Array = PackedVector3Array()
var rng := RandomNumberGenerator.new()
var _time: float = 0.0
var _speaker_t: float = 0.0


func add_obstacle(center: Vector3, radius: float) -> void:
	obstacles.append(Vector3(center.x, radius, center.z))


func npc_count() -> int:
	return walkers.size() + chatters.size()


func npc_nodes() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for w in walkers:
		out.append(w.node)
	for c in chatters:
		out.append(c.node)
	return out


func blocked(p: Vector3, margin: float = 0.0) -> bool:
	for o: Vector3 in obstacles:
		if Vector2(p.x - o.x, p.z - o.z).length() < o.y + margin:
			return true
	return BASE_RECT.has_point(Vector2(p.x, p.z))


## Spawns walkers and chat groups. Call after all obstacles are registered.
func spawn(walker_count: int, centers: Array[Vector3], seed_base: int = 4100) -> void:
	rng.seed = seed_base
	var n := 0
	for i in walker_count:
		var w := Walker.new()
		w.node = Node3D.new()
		w.node.name = "Walker%d" % i
		add_child(w.node)
		w.parts = PilotModel.build(w.node, PilotModel.random_look(seed_base + n * 7919))
		n += 1
		var start := WAYPOINTS[i % WAYPOINTS.size()]
		var p := start + Vector3(rng.randf_range(-1.5, 1.5), 0, rng.randf_range(-1.5, 1.5))
		w.node.position = start if blocked(p, 0.3) or not BOUNDS.has_point(Vector2(p.x, p.z)) else p
		w.speed = WALK_SPEED * rng.randf_range(0.8, 1.25)
		w.phase = rng.randf() * TAU
		w.anim_t = rng.randf() * 10.0
		if rng.randf() < 0.3:
			w.pause = rng.randf_range(0.2, 3.0)
		w.target = _pick_target(w.node.position)
		walkers.append(w)
	for gi in centers.size():
		var c := centers[gi]
		group_centers.append(c)
		group_speaker.append(0)
		add_obstacle(c, 1.4)
		var members := 3 if gi % 2 == 0 else 4
		for k in members:
			var ch := Chatter.new()
			ch.node = Node3D.new()
			ch.node.name = "Chatter%d_%d" % [gi, k]
			add_child(ch.node)
			ch.parts = PilotModel.build(ch.node, PilotModel.random_look(seed_base + n * 7919))
			n += 1
			var ang := float(k) / members * TAU + gi
			ch.node.position = c + Vector3(cos(ang), 0, sin(ang)) * 0.85
			var to := c - ch.node.position
			ch.node.rotation.y = atan2(-to.x, -to.z)
			ch.phase = rng.randf() * TAU
			ch.group = gi
			chatters.append(ch)


func _pick_target(from: Vector3) -> Vector3:
	for attempt in 10:
		var wp := WAYPOINTS[rng.randi_range(0, WAYPOINTS.size() - 1)]
		if wp.distance_to(from) < 5.0:
			continue
		var p := wp + Vector3(rng.randf_range(-0.8, 0.8), 0, rng.randf_range(-0.8, 0.8))
		if blocked(p, 0.2) or not BOUNDS.has_point(Vector2(p.x, p.z)):
			return wp
		return p
	return WAYPOINTS[rng.randi_range(0, WAYPOINTS.size() - 1)]


func _process(delta: float) -> void:
	delta = minf(delta, 0.1)
	_time += delta
	var pilot_pos := Vector3(9999, 0, 9999)
	if hub and hub.pilot:
		pilot_pos = hub.pilot.global_position
	for w in walkers:
		_update_walker(w, delta, pilot_pos)
	_update_chatters(delta)


func _update_walker(w: Walker, delta: float, pilot_pos: Vector3) -> void:
	var pos := w.node.position
	var desired := Vector3.ZERO
	if w.pause > 0.0:
		w.pause -= delta
		var head := w.parts.get("head") as Node3D
		if head:
			head.rotation.y = sin(_time * 0.9 + w.phase) * 0.8
		if w.pause <= 0.0:
			w.target = _pick_target(pos)
			if head:
				head.rotation.y = 0.0
	else:
		var to := w.target - pos
		to.y = 0.0
		var d := to.length()
		if d < 0.7:
			w.pause = rng.randf_range(1.5, 5.5)
			w.stuck = 0.0
		else:
			var dir := to / d
			desired = dir * w.speed
			# Steer around obstacles that lie ahead.
			for o: Vector3 in obstacles:
				var rel := Vector3(o.x - pos.x, 0, o.z - pos.z)
				var dist := rel.length()
				var reach := o.y + 1.8
				if dist < reach and dist > 0.01 and rel.dot(dir) > 0.0 and d > dist - o.y:
					var perp := Vector3(-rel.z, 0, rel.x) / dist
					if perp.dot(to) < 0.0:
						perp = -perp
					desired += perp * w.speed * 1.6 * (reach - dist) / 1.8
	# Separation from other walkers, chatters and the player.
	var push := Vector3.ZERO
	for o in walkers:
		if o == w:
			continue
		var rel := pos - o.node.position
		rel.y = 0.0
		var dist := rel.length()
		if dist < SEP_DIST and dist > 0.001:
			push += rel / dist * (SEP_DIST - dist) * 4.0
	var rp := pos - pilot_pos
	rp.y = 0.0
	var dp := rp.length()
	if dp < 1.3 and dp > 0.001:
		push += rp / dp * (1.3 - dp) * 5.0
	var goal := desired + push
	w.vel = w.vel.lerp(goal, clampf(5.0 * delta, 0.0, 1.0))
	if w.vel.length() > w.speed * 1.6:
		w.vel = w.vel.normalized() * w.speed * 1.6
	pos += w.vel * delta
	pos = _resolve(pos)
	var moved := Vector2(pos.x - w.node.position.x, pos.z - w.node.position.z).length()
	w.node.position = pos
	var flat_speed := moved / maxf(delta, 0.0001)
	if w.pause <= 0.0:
		if flat_speed < 0.15:
			w.stuck += delta
			if w.stuck > 3.0:
				w.stuck = 0.0
				w.target = _pick_target(pos)
		else:
			w.stuck = 0.0
	if Vector2(w.vel.x, w.vel.z).length() > 0.25:
		w.node.rotation.y = lerp_angle(w.node.rotation.y, atan2(-w.vel.x, -w.vel.z), clampf(8.0 * delta, 0.0, 1.0))
	var amount := clampf(flat_speed / WALK_SPEED, 0.0, 1.0)
	w.anim_t += delta * (0.4 + amount * 0.75)
	PilotModel.animate(w.parts, w.anim_t, amount)


func _resolve(p: Vector3) -> Vector3:
	for o: Vector3 in obstacles:
		var rel := Vector2(p.x - o.x, p.z - o.z)
		var d := rel.length()
		var r := o.y + 0.3
		if d < r:
			if d < 0.001:
				rel = Vector2(0, 1)
				d = 1.0
			var q := Vector2(o.x, o.z) + rel / d * r
			p.x = q.x
			p.z = q.y
	p.x = clampf(p.x, BOUNDS.position.x, BOUNDS.end.x)
	p.z = clampf(p.z, BOUNDS.position.y, BOUNDS.end.y)
	if BASE_RECT.has_point(Vector2(p.x, p.z)):
		p.z = BASE_RECT.position.y - 0.05
	p.y = 0.0
	return p


func _update_chatters(delta: float) -> void:
	_speaker_t -= delta
	if _speaker_t <= 0.0:
		_speaker_t = rng.randf_range(2.5, 5.0)
		for gi in group_speaker.size():
			group_speaker[gi] = rng.randi_range(0, 3)
	var idx_in_group: Dictionary = {}
	for c in chatters:
		var k := int(idx_in_group.get(c.group, 0))
		idx_in_group[c.group] = k + 1
		var speaking := group_speaker[c.group] == k
		var t := _time + c.phase
		var arm_r := c.parts.get("arm_r") as Node3D
		var arm_l := c.parts.get("arm_l") as Node3D
		var head := c.parts.get("head") as Node3D
		var torso := c.parts.get("torso") as Node3D
		if speaking:
			if arm_r:
				arm_r.rotation.x = lerpf(arm_r.rotation.x, -0.9 + sin(t * 4.0) * 0.35, clampf(6.0 * delta, 0.0, 1.0))
				arm_r.rotation.z = 0.15 + sin(t * 3.0) * 0.1
			if arm_l:
				arm_l.rotation.x = lerpf(arm_l.rotation.x, -0.3 + sin(t * 3.3) * 0.25, clampf(6.0 * delta, 0.0, 1.0))
			if head:
				head.rotation.x = sin(t * 5.0) * 0.06
				head.rotation.y = sin(t * 0.7) * 0.4
		else:
			if arm_r:
				arm_r.rotation.x = lerpf(arm_r.rotation.x, 0.0, clampf(4.0 * delta, 0.0, 1.0))
				arm_r.rotation.z = 0.0
			if arm_l:
				arm_l.rotation.x = lerpf(arm_l.rotation.x, 0.0, clampf(4.0 * delta, 0.0, 1.0))
			if head:
				head.rotation.x = 0.12 * maxf(0.0, sin(t * 0.9)) # occasional nod
				head.rotation.y = sin(t * 0.4) * 0.25
		if torso:
			torso.rotation.z = sin(t * 0.8) * 0.03
