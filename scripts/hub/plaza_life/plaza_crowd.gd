class_name PlazaCrowd
extends Node3D
## The plaza crowd: NPC pilots walking between waypoints (plaza spots and
## the neighbours' entrances), pausing to look around, plus a few standing
## chat groups that gesture. Plain Node3D figures moved in _process; no
## physics bodies. Obstacles are circles (statue, benches, carts, ...) the
## walkers steer around and are pushed out of; they never enter the Base.

const WALK_SPEED := 1.35
## Metres covered in a single step at full swing.
const STEP_LENGTH := 0.80
const SEP_DIST := 0.85
## Crowd members farther than this from the pilot are stepped every FAR_EVERY-th
## frame with the banked delta (same motion, a quarter of the work). Only with a
## live hub pilot; a crowd without one (tests, previews) steps every frame.
const FAR_M := 30.0
const FAR_EVERY := 4
## Walkable area for crowd members (x -19.6..19.6, z -23.6..10.6). The Base
## starts at z = 12, so walkers can never reach it.
const BOUNDS := Rect2(-19.6, -23.6, 39.2, 34.2)
const BASE_RECT := Rect2(-14.6, 11.4, 29.2, 25.2)

const WAYPOINTS: Array[Vector3] = [
	# street mouths (C-HUB2: the venues are at the far ends of the streets)
	Vector3(-18.6, 0, -12), Vector3(-18.6, 0, -9.5),            # Neon Strip (casino)
	Vector3(18.6, 0, -6.6), Vector3(18.6, 0, -8), Vector3(19.4, 0, -9.4), Vector3(18.6, 0, -10.8),  # Market Street (Vendor Row, arcade)
	Vector3(18.8, 0, 2),                                         # lane to the Pilot Bay
	Vector3(0, 0, -22.8), Vector3(-2, 0, -22.6), Vector3(2, 0, -22.6),  # Ring Road
	Vector3(0, 0, 7.2), Vector3(2.4, 0, 8.6), Vector3(-1.6, 0, 7.6),    # by the home pipe capsule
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
	var carry := ""          # "" | ramen | chips
	var glance := 0.0        # seconds left looking at something
	var glance_at := Vector3.ZERO
	var dodge := 0.0
	var quiet := false       # C98: a nemesis / Ring rival (PlazaRivals does its talking)
	var acc := 0.0           # delta banked while this walker is far from the pilot (see FAR_M)


class Chatter:
	var node: Node3D
	var parts: Dictionary
	var phase := 0.0
	var group := 0
	var home := Vector3.ZERO
	var glance := 0.0
	var glance_at := Vector3.ZERO
	var acc := 0.0           # delta banked while far from the pilot


var hub: Hub
## Where this crowd walks. The Plaza crowd uses the constants above; the
## district streets (districts.gd) give their own crowd other waypoints and
## bounds (and an empty keep-out rect).
var waypoints: Array[Vector3] = WAYPOINTS
var bounds: Rect2 = BOUNDS
var keep_out: Rect2 = BASE_RECT
var walkers: Array[Walker] = []
var chatters: Array[Chatter] = []
var group_centers: Array[Vector3] = []
var group_speaker: Array[int] = []
## Obstacle circles: x, z = centre, y = radius.
var obstacles: PackedVector3Array = PackedVector3Array()
var rng := RandomNumberGenerator.new()
var _pilot_vel := Vector3.ZERO
var _time: float = 0.0
var _frame := 0
var _speaker_t: float = 0.0
## Emitted when the pilot walks into a crowd member (they step aside).
signal bumped(node: Node3D)


func add_obstacle(center: Vector3, radius: float) -> void:
	obstacles.append(Vector3(center.x, radius, center.z))


func npc_count() -> int:
	return walkers.size() + chatters.size()


## Crowd members the ambient chatter may speak through (not the quiet
## C98 rivals, who have their own lines).
func npc_nodes() -> Array[Node3D]:
	var out: Array[Node3D] = []
	for w in walkers:
		if not w.quiet:
			out.append(w.node)
	for c in chatters:
		out.append(c.node)
	return out


func blocked(p: Vector3, margin: float = 0.0) -> bool:
	for o: Vector3 in obstacles:
		if Vector2(p.x - o.x, p.z - o.z).length() < o.y + margin:
			return true
	return keep_out.has_point(Vector2(p.x, p.z))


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
		var start := waypoints[i % waypoints.size()]
		var p := start + Vector3(rng.randf_range(-1.5, 1.5), 0, rng.randf_range(-1.5, 1.5))
		w.node.position = start if blocked(p, 0.3) or not bounds.has_point(Vector2(p.x, p.z)) else p
		w.speed = WALK_SPEED * rng.randf_range(0.8, 1.25)
		w.phase = rng.randf() * TAU
		w.anim_t = rng.randf() * 10.0
		if rng.randf() < 0.3:
			w.pause = rng.randf_range(0.2, 3.0)
		w.target = _pick_target(w.node.position)
		if i % 5 == 1:
			_attach_carry(w, "ramen")
		elif i % 7 == 3:
			_attach_carry(w, "chips")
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
			ch.home = ch.node.position
			var to := c - ch.node.position
			ch.node.rotation.y = atan2(-to.x, -to.z)
			ch.phase = rng.randf() * TAU
			ch.group = gi
			chatters.append(ch)


## C98: adds an already built figure (a nemesis or Ring rival) as a quiet
## walker: it roams the waypoints with the crowd but never says crowd lines.
func add_walker(node: Node3D, parts: Dictionary, speed_mul: float = 1.0) -> void:
	var w := Walker.new()
	w.node = node
	w.parts = parts
	w.quiet = true
	if node.get_parent() == null:
		add_child(node)
	w.speed = WALK_SPEED * speed_mul
	w.phase = rng.randf() * TAU
	w.anim_t = rng.randf() * 10.0
	w.target = _pick_target(node.position)
	walkers.append(w)


## Drops a walker (and frees its figure). Returns false if node wasn't one.
func remove_walker(node: Node3D) -> bool:
	for i in walkers.size():
		if walkers[i].node == node:
			walkers.remove_at(i)
			if is_instance_valid(node):
				node.queue_free()
			return true
	return false


## Gives a walker a ramen bowl or a cup of casino chips to carry.
func _attach_carry(w: Walker, kind: String) -> void:
	var elbow := w.parts.get("elbow_r") as Node3D
	if elbow == null:
		return
	w.carry = kind
	var holder := Node3D.new()
	holder.name = "Carry"
	# The forearm points forward and the bowl rests on the open hand.
	holder.position = Vector3(0, -PilotModel.HAND_REACH - 0.05, -0.05)
	holder.rotation.x = -PI / 2.0
	elbow.add_child(holder)
	NpcPilot.set_grip(w.parts, "r", 1.0)
	if kind == "ramen":
		var bowl := MeshInstance3D.new()
		var cm := CylinderMesh.new()
		cm.top_radius = 0.1
		cm.bottom_radius = 0.06
		cm.height = 0.08
		bowl.mesh = cm
		bowl.material_override = RobotBuilder.make_mat(Color(0.9, 0.88, 0.82))
		bowl.position = Vector3(0, 0.04, 0)
		holder.add_child(bowl)
		RobotBuilder.add_cylinder(holder, 0.088, 0.01, Vector3(0, 0.08, 0), Vector3.ZERO, Color(0.85, 0.6, 0.25))
		RobotBuilder.add_box(holder, Vector3(0.008, 0.008, 0.2), Vector3(0.03, 0.11, 0.0), Color(0.5, 0.3, 0.15)).rotation.x = 0.5
		RobotBuilder.add_box(holder, Vector3(0.008, 0.008, 0.2), Vector3(0.045, 0.11, 0.0), Color(0.5, 0.3, 0.15)).rotation.x = 0.5
	else:
		var cup := MeshInstance3D.new()
		var cm2 := CylinderMesh.new()
		cm2.top_radius = 0.07
		cm2.bottom_radius = 0.055
		cm2.height = 0.14
		cup.mesh = cm2
		cup.material_override = RobotBuilder.make_mat(Color(0.75, 0.12, 0.15))
		cup.position = Vector3(0, 0.07, 0)
		holder.add_child(cup)
		var cols := [Color(1, 0.85, 0.2), Color(0.2, 0.5, 1.0), Color(0.95, 0.95, 0.95), Color(0.2, 0.75, 0.3)]
		for k in 4:
			RobotBuilder.add_cylinder(holder, 0.022, 0.008, Vector3(-0.025 + (k % 2) * 0.05, 0.145 + k * 0.006, -0.02 + (k / 2) * 0.04), Vector3(0.3, 0, 0.2 * k), cols[k])


## Makes a crowd member stop and look at a point (e.g. the pilot) briefly.
func glance(node: Node3D, at: Vector3, seconds: float = 2.0) -> void:
	for w in walkers:
		if w.node == node:
			w.glance = seconds
			w.glance_at = at
			w.pause = maxf(w.pause, seconds)
			return
	for c in chatters:
		if c.node == node:
			c.glance = seconds
			c.glance_at = at
			return


func is_walker(node: Node3D) -> bool:
	for w in walkers:
		if w.node == node:
			return true
	return false


func _pick_target(from: Vector3) -> Vector3:
	for attempt in 10:
		var wp := waypoints[rng.randi_range(0, waypoints.size() - 1)]
		if wp.distance_to(from) < 5.0:
			continue
		var p := wp + Vector3(rng.randf_range(-0.8, 0.8), 0, rng.randf_range(-0.8, 0.8))
		if blocked(p, 0.2) or not bounds.has_point(Vector2(p.x, p.z)):
			return wp
		return p
	return waypoints[rng.randi_range(0, waypoints.size() - 1)]


func _process(delta: float) -> void:
	delta = minf(delta, 0.1)
	_time += delta
	var pilot_pos := Vector3(9999, 0, 9999)
	_pilot_vel = Vector3.ZERO
	if hub and hub.pilot:
		pilot_pos = hub.pilot.global_position
		_pilot_vel = hub.pilot.velocity
		_pilot_vel.y = 0.0
	_frame += 1
	var far_on := hub != null and hub.pilot != null
	var far2 := FAR_M * FAR_M
	var i := 0
	for w in walkers:
		i += 1
		if far_on:
			var dx := w.node.position.x - pilot_pos.x
			var dz := w.node.position.z - pilot_pos.z
			if dx * dx + dz * dz > far2:
				w.acc += delta
				if (_frame + i) % FAR_EVERY != 0:
					continue
				var dt := minf(w.acc, 0.25)
				w.acc = 0.0
				_update_walker(w, dt, pilot_pos)
				continue
		w.acc = 0.0
		_update_walker(w, delta, pilot_pos)
	_update_chatters(delta, pilot_pos)


func _update_walker(w: Walker, delta: float, pilot_pos: Vector3) -> void:
	var pos := w.node.position
	var desired := Vector3.ZERO
	if w.glance > 0.0:
		w.glance -= delta
		var tg := w.glance_at - pos
		w.node.rotation.y = lerp_angle(w.node.rotation.y, atan2(-tg.x, -tg.z), clampf(6.0 * delta, 0.0, 1.0))
	if w.pause > 0.0:
		w.pause -= delta
		if w.pause <= 0.0:
			w.target = _pick_target(pos)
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
		# Walked into: step aside, perpendicular to the pilot's path.
		if _pilot_vel.length() > 1.0 and _pilot_vel.dot(rp) > 0.0:
			var side := Vector3(-_pilot_vel.z, 0, _pilot_vel.x).normalized()
			if side.dot(rp) < 0.0:
				side = -side
			push += side * 3.5
			if w.dodge <= 0.0:
				w.dodge = 4.0
				if not w.quiet:
					bumped.emit(w.node)
	w.dodge = maxf(0.0, w.dodge - delta)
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
	# A half-cycle is a step. At low speeds shorten the stride rather
	# than playing the full walk in slow motion.
	if amount > 0.0:
		w.anim_t += moved * PI / (STEP_LENGTH * amount * PilotModel.WALK_RATE)
	_pose_walker(w, amount)


func _pose_walker(w: Walker, amount: float) -> void:
	PilotModel.animate(w.parts, w.anim_t, amount)
	# Apply the gaze after the walk has steadied the head. During a glance
	# the body turns to the target and the eyes lead it into the turn.
	var head := w.parts.get("head") as Node3D
	if head and w.pause > 0.0:
		if w.glance > 0.0:
			var at := w.glance_at - w.node.position
			head.rotation.y = clampf(wrapf(atan2(-at.x, -at.z) - w.node.rotation.y, -PI, PI), -1.1, 1.1)
		else:
			head.rotation.y = sin(_time * 0.9 + w.phase) * 0.65 * (1.0 - amount) * smoothstep(0.0, 0.4, w.pause)
	if w.carry != "":
		# Counter-rotate at the elbow so shoulder motion never tips the cup.
		var arm := w.parts["arm_r"] as Node3D
		var elbow := w.parts["elbow_r"] as Node3D
		arm.rotation.z = 0.0
		arm.rotation.x = 0.18 + sin(w.anim_t * PilotModel.WALK_RATE) * 0.035 * amount
		elbow.rotation.x = PI / 2.0 - arm.rotation.x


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
	p.x = clampf(p.x, bounds.position.x, bounds.end.x)
	p.z = clampf(p.z, bounds.position.y, bounds.end.y)
	if keep_out.has_point(Vector2(p.x, p.z)):
		p.z = keep_out.position.y - 0.05
	p.y = 0.0
	return p


func _update_chatters(delta_all: float, pilot_pos: Vector3 = Vector3(9999, 0, 9999)) -> void:
	var far_on := hub != null and hub.pilot != null
	var far2 := FAR_M * FAR_M
	var ci := 0
	_speaker_t -= delta_all
	if _speaker_t <= 0.0:
		_speaker_t = rng.randf_range(2.5, 5.0)
		for gi in group_speaker.size():
			group_speaker[gi] = rng.randi_range(0, 3)
	var idx_in_group: Dictionary = {}
	for c in chatters:
		var k := int(idx_in_group.get(c.group, 0))
		idx_in_group[c.group] = k + 1
		var speaking := group_speaker[c.group] == k
		var delta := delta_all
		if far_on:
			var fx := c.home.x - pilot_pos.x
			var fz := c.home.z - pilot_pos.z
			if fx * fx + fz * fz > far2:
				c.acc += delta_all
				ci += 1
				if (_frame + ci) % FAR_EVERY != 0:
					continue
				delta = minf(c.acc, 0.25)
				c.acc = 0.0
			else:
				c.acc = 0.0
		var t := _time + c.phase
		var arm_r := c.parts.get("arm_r") as Node3D
		var arm_l := c.parts.get("arm_l") as Node3D
		var head := c.parts.get("head") as Node3D
		var torso := c.parts.get("torso") as Node3D
		# Face -Z. Gesture out in front of the chest, opening and closing
		# the forearm a little faster than the shoulder, then ease to rest.
		var elbow := c.parts["elbow_r"] as Node3D
		var flex := 0.96 + sin(t * 5.0) * 0.32 if speaking else PilotModel.ELBOW_REST
		elbow.rotation.x = lerpf(elbow.rotation.x, flex, clampf(6.0 * delta, 0.0, 1.0))
		if speaking:
			if arm_r:
				arm_r.rotation.x = lerpf(arm_r.rotation.x, 0.35 + sin(t * 4.0) * 0.2, clampf(6.0 * delta, 0.0, 1.0))
				arm_r.rotation.z = 0.15 + sin(t * 3.0) * 0.1
			if arm_l:
				arm_l.rotation.x = lerpf(arm_l.rotation.x, 0.25 + sin(t * 3.3) * 0.2, clampf(6.0 * delta, 0.0, 1.0))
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
		# Make room when the pilot walks into the group, then drift back.
		var rel := c.home - pilot_pos
		rel.y = 0.0
		var dd := rel.length()
		var goal := c.home
		if dd < 1.15 and dd > 0.001:
			goal = c.home + rel / dd * (1.15 - dd) * 1.2
			if dd < 0.8 and c.glance <= 0.0 and _pilot_vel.length() > 1.0:
				c.glance = 1.5
				c.glance_at = pilot_pos
				bumped.emit(c.node)
		c.node.position = c.node.position.lerp(goal, clampf(6.0 * delta, 0.0, 1.0))
		if c.glance > 0.0:
			c.glance -= delta
			if head:
				var tg := c.glance_at - c.node.position
				var want := atan2(-tg.x, -tg.z) - c.node.rotation.y
				head.rotation.y = clampf(wrapf(want, -PI, PI), -1.1, 1.1)
