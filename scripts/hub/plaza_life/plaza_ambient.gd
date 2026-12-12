class_name PlazaAmbient
extends Node3D
## Ambient plaza life around the pilot:
##  - crowd members glance at you when you pass and say short lines;
##  - the chat groups talk in speech bubbles, back and forth;
##  - Wire, the news vendor, shouts the ticker headlines;
##  - people you walk into step aside and say so;
##  - flocks of little scrap-pigeon drones hop and peck on the ground and
##    scatter into the air when you run through them, landing again later.
## Nothing here uses physics; birds are plain meshes moved in _process.

const NEAR_DIST := 3.4
const NEAR_CHECK := 0.45
const NEAR_COOLDOWN := 4.0
const PER_NPC_COOLDOWN := 30.0
const PASSERBY_LINES: Array[String] = [
	"Nice jacket.", "Did you see the Ring last night?", "Storm's coming to Rustfield.",
	"Evening, pilot.", "You're the new one, right?", "Heard the Yard's crawling tonight.",
	"Noodle cart's got the good broth today.", "Mind the steam vents.",
	"Lucky Bolt took my whole week. Again.", "Love the visor.", "Bring it home, pilot.",
	"Is that a junkyard bot rig? Respect.", "Scrap prices are up, you hear?",
	"Brass Tusk looks shiny today.", "Watch out for Lou. Smooth talker.",
]
const BUMP_LINES: Array[String] = ["Whoa, sorry!", "Watch it, pilot.", "Oops, after you.", "Easy there!", "Pardon me.", "Hey! Personal space."]
const GROUP_SCRIPTS: Array = [
	["Hammerjaw's going down tonight.", "In the third round? Never.", "Twenty Chips says it does.", "...Make it thirty."],
	["My bot lost an arm out past the rail yard.", "Did you extract it?", "The arm? No. Me? Barely.", "That's a win in my book."],
	["Anyone tried the Glow Tea?", "My hands glowed for a day.", "That's the point, isn't it?", "I couldn't sleep. I was a nightlight."],
]
const FLOCK_HOMES: Array[Vector3] = [Vector3(3.0, 0, -16.0), Vector3(-11.5, 0, -5.5), Vector3(10.5, 0, 6.0)]
const BIRDS_PER_FLOCK := 6

class Bird:
	var node: Node3D
	var wings: Array[Node3D] = []
	var head: Node3D
	var home := Vector3.ZERO
	var spot := Vector3.ZERO      # ground offset from home
	var vel := Vector3.ZERO
	var state := 0                # 0 ground, 1 flying, 2 landing
	var timer := 0.0
	var hop := 0.0
	var phase := 0.0
	var fly_t := 0.0

var hub: Hub
var crowd: PlazaCrowd
var decor: PlazaDecor
var talkers: Array[Dictionary] = []
var talk: PlazaTalk
var birds: Array[Bird] = []
var lines_said: int = 0
var shouts: int = 0
var scatters: int = 0
var rng := RandomNumberGenerator.new()
var _near_t: float = 0.0
var _near_cd: float = 0.0
var _last_said: Dictionary = {}      # node instance id -> time
var _group_t: float = 2.0
var _group_line: Array[int] = []
var _shout_t: float = 4.0
var _t: float = 0.0


func build(p_hub: Hub, p_crowd: PlazaCrowd, p_decor: PlazaDecor, p_talkers: Array[Dictionary], p_talk: PlazaTalk) -> void:
	hub = p_hub
	crowd = p_crowd
	decor = p_decor
	talkers = p_talkers
	talk = p_talk
	rng.seed = 7311
	for i in GROUP_SCRIPTS.size():
		_group_line.append(0)
	crowd.bumped.connect(_on_bumped)
	_build_birds()


# ------------------------------------------------------------- bubbles
func _bubble(node: Node3D, text: String, seconds: float = 2.6, h: float = 2.1) -> Label3D:
	var l := HubFX.say(node, text, seconds, h)
	if l:
		l.font_size = 36
		l.width = 440
	lines_said += 1
	_last_said[node.get_instance_id()] = _t
	return l


func _can_speak(node: Node3D) -> bool:
	var last := float(_last_said.get(node.get_instance_id(), -999.0))
	return _t - last > PER_NPC_COOLDOWN


## Looks for a crowd member near the pilot who might say something.
## force = skip the dice and cooldowns (tests). Returns the speaker or null.
func proximity_check(force: bool = false) -> Node3D:
	if hub == null or hub.pilot == null:
		return null
	if not force and (hub.is_focused() or _near_cd > 0.0):
		return null
	var pp := hub.pilot.global_position
	var best: Node3D = null
	var best_d := NEAR_DIST
	for n in crowd.npc_nodes():
		var d := Vector2(n.global_position.x - pp.x, n.global_position.z - pp.z).length()
		if d < best_d and (force or _can_speak(n)):
			best = n
			best_d = d
	if best == null:
		return null
	if not force and rng.randf() > 0.45:
		_near_cd = 1.5
		return null
	crowd.glance(best, pp, 2.2)
	_bubble(best, PASSERBY_LINES[rng.randi_range(0, PASSERBY_LINES.size() - 1)])
	_near_cd = NEAR_COOLDOWN
	return best


func _on_bumped(node: Node3D) -> void:
	if not _can_speak(node) and _t - float(_last_said.get(node.get_instance_id(), -999.0)) < 6.0:
		return
	_bubble(node, BUMP_LINES[rng.randi_range(0, BUMP_LINES.size() - 1)], 1.8)


## Next line of a chat group's conversation, said by the member whose turn it is.
func group_line(gi: int) -> Label3D:
	var members: Array[Node3D] = []
	for c in crowd.chatters:
		if c.group == gi:
			members.append(c.node)
	if members.is_empty():
		return null
	var script: Array = GROUP_SCRIPTS[gi % GROUP_SCRIPTS.size()]
	var k := _group_line[gi % _group_line.size()]
	_group_line[gi % _group_line.size()] = (k + 1) % script.size()
	var who := members[k % members.size()]
	crowd.group_speaker[gi] = k % members.size()
	return _bubble(who, String(script[k]), 2.8, 2.05)


## Wire shouts a headline from the news ticker.
func shout() -> Label3D:
	for tk in talkers:
		if String(tk["name"]) != "Wire":
			continue
		if talk and talk.npc_name == "Wire":
			return null
		var h := PlazaDecor.NEWS[rng.randi_range(0, PlazaDecor.NEWS.size() - 1)]
		tk["shout"] = 1.6
		shouts += 1
		var l := _bubble(tk["node"] as Node3D, "EXTRA! " + h + "!", 3.4, 2.6)
		if l:
			l.modulate = Color(1.0, 0.95, 0.55)
		return l
	return null


# --------------------------------------------------------------- birds
func _build_birds() -> void:
	var body_c := Color(0.42, 0.44, 0.48)
	for fi in FLOCK_HOMES.size():
		for k in BIRDS_PER_FLOCK:
			var b := Bird.new()
			b.home = FLOCK_HOMES[fi]
			b.spot = Vector3(rng.randf_range(-1.4, 1.4), 0, rng.randf_range(-1.4, 1.4))
			b.phase = rng.randf() * TAU
			b.timer = rng.randf_range(0.3, 2.0)
			b.node = Node3D.new()
			b.node.name = "ScrapPigeon%d_%d" % [fi, k]
			add_child(b.node)
			b.node.position = b.home + b.spot
			b.node.rotation.y = rng.randf() * TAU
			var tone := body_c.lerp(Color(0.55, 0.5, 0.45), rng.randf())
			RobotBuilder.add_box(b.node, Vector3(0.13, 0.1, 0.22), Vector3(0, 0.12, 0), tone)
			RobotBuilder.add_box(b.node, Vector3(0.09, 0.03, 0.08), Vector3(0, 0.14, 0.13), tone.darkened(0.3))   # tail
			b.head = Node3D.new()
			b.head.position = Vector3(0, 0.19, -0.1)
			b.node.add_child(b.head)
			RobotBuilder.add_box(b.head, Vector3(0.07, 0.07, 0.08), Vector3.ZERO, tone.lightened(0.15))
			RobotBuilder.add_box(b.head, Vector3(0.02, 0.02, 0.05), Vector3(0, -0.01, -0.06), Color(0.85, 0.6, 0.2))
			RobotBuilder.add_box(b.head, Vector3(0.075, 0.015, 0.015), Vector3(0, 0.012, -0.035), HubUI.CYAN if k % 2 == 0 else Color(1.0, 0.4, 0.3), true)
			for sx in [-0.03, 0.03]:
				RobotBuilder.add_box(b.node, Vector3(0.012, 0.07, 0.012), Vector3(sx, 0.035, 0), Color(0.2, 0.2, 0.2))
			for side in [-1, 1]:
				var w := Node3D.new()
				w.position = Vector3(side * 0.065, 0.14, 0)
				b.node.add_child(w)
				RobotBuilder.add_box(w, Vector3(0.14, 0.012, 0.12), Vector3(side * 0.07, 0, 0), tone.darkened(0.15))
				w.rotation.z = side * -0.15
				b.wings.append(w)
			birds.append(b)


func birds_flying() -> int:
	var n := 0
	for b in birds:
		if b.state != 0:
			n += 1
	return n


## Sends the flock nearest to `from` into the air, away from it.
func scatter(from: Vector3) -> void:
	var home := Vector3.INF
	var best := INF
	for h in FLOCK_HOMES:
		var d := h.distance_to(Vector3(from.x, 0, from.z))
		if d < best:
			best = d
			home = h
	scatters += 1
	for b in birds:
		if b.home != home or b.state == 1:
			continue
		var away := b.node.position - from
		away.y = 0.0
		if away.length() < 0.05:
			away = Vector3(rng.randf_range(-1, 1), 0, rng.randf_range(-1, 1))
		b.vel = away.normalized() * rng.randf_range(3.0, 4.5) + Vector3(0, rng.randf_range(3.0, 4.2), 0)
		b.state = 1
		b.fly_t = 0.0
		b.timer = rng.randf_range(6.0, 9.0)


func _update_birds(delta: float) -> void:
	var pp := Vector3(9999, 0, 9999)
	var pspeed := 0.0
	if hub and hub.pilot:
		pp = hub.pilot.global_position
		pspeed = Vector2(hub.pilot.velocity.x, hub.pilot.velocity.z).length()
	var near_flock := Vector3.INF
	for b in birds:
		var n := b.node
		match b.state:
			0:
				var d := Vector2(n.position.x - pp.x, n.position.z - pp.z).length()
				if d < 2.6 and pspeed > 5.0:
					near_flock = pp
				elif d < 1.1 and b.hop <= 0.0:
					# Hop out of the way of a walking pilot.
					var away := n.position - pp
					away.y = 0.0
					b.spot += away.normalized() * 0.9
					b.spot = b.spot.limit_length(2.6)
					b.hop = 0.35
				b.timer -= delta
				if b.timer <= 0.0 and b.hop <= 0.0:
					b.timer = rng.randf_range(0.6, 2.4)
					if rng.randf() < 0.55:
						b.spot += Vector3(rng.randf_range(-0.5, 0.5), 0, rng.randf_range(-0.5, 0.5))
						b.spot = b.spot.limit_length(1.8)
						b.hop = 0.3
				var target := b.home + b.spot
				var to := target - n.position
				to.y = 0.0
				if b.hop > 0.0:
					b.hop -= delta
					n.position += to * clampf(9.0 * delta, 0.0, 1.0)
					n.position.y = absf(sin(b.hop / 0.3 * PI)) * 0.12
					if to.length() > 0.05:
						n.rotation.y = lerp_angle(n.rotation.y, atan2(-to.x, -to.z), clampf(12.0 * delta, 0.0, 1.0))
				else:
					n.position.y = 0.0
				# Peck.
				b.head.rotation.x = -0.9 * maxf(0.0, sin(_t * 5.0 + b.phase) - 0.6) * 2.5
				for w in b.wings:
					w.rotation.x = 0.0
			1:
				b.fly_t += delta
				b.timer -= delta
				b.vel.y = maxf(b.vel.y - 2.0 * delta, 0.4 if n.position.y < 6.0 else -0.3)
				n.position += b.vel * delta
				if b.vel.length() > 0.1:
					n.rotation.y = lerp_angle(n.rotation.y, atan2(-b.vel.x, -b.vel.z), clampf(5.0 * delta, 0.0, 1.0))
				# Circle back towards home after the first couple of seconds.
				if b.fly_t > 2.0:
					var back := (b.home + Vector3(0, 6.5, 0)) - n.position
					b.vel = b.vel.lerp(back.normalized() * 3.5 + Vector3(-back.z, 0, back.x).normalized() * 1.5, clampf(0.8 * delta, 0.0, 1.0))
				for i in b.wings.size():
					b.wings[i].rotation.z = (1.0 if i == 0 else -1.0) * sin(_t * 28.0 + b.phase) * 0.9
				if b.timer <= 0.0:
					b.state = 2
					b.spot = Vector3(rng.randf_range(-1.4, 1.4), 0, rng.randf_range(-1.4, 1.4))
			2:
				var target := b.home + b.spot
				var to := target - n.position
				var dist := to.length()
				if dist < 0.08:
					n.position = target
					b.state = 0
					b.timer = rng.randf_range(0.5, 2.0)
					continue
				n.position += to.normalized() * minf(dist, 3.2 * delta)
				var flat := Vector3(to.x, 0, to.z)
				if flat.length() > 0.05:
					n.rotation.y = lerp_angle(n.rotation.y, atan2(-flat.x, -flat.z), clampf(6.0 * delta, 0.0, 1.0))
				for i in b.wings.size():
					b.wings[i].rotation.z = (1.0 if i == 0 else -1.0) * sin(_t * 22.0 + b.phase) * 0.7
	if near_flock != Vector3.INF:
		scatter(near_flock)


# ------------------------------------------------------------- process
func _process(delta: float) -> void:
	delta = minf(delta, 0.1)
	_t += delta
	_near_cd = maxf(0.0, _near_cd - delta)
	_near_t -= delta
	if _near_t <= 0.0:
		_near_t = NEAR_CHECK
		proximity_check()
	var pp := Vector3(9999, 0, 9999)
	if hub and hub.pilot:
		pp = hub.pilot.global_position
	# Chat groups talk when you're within earshot (or watching from a bench).
	_group_t -= delta
	if _group_t <= 0.0:
		_group_t = rng.randf_range(2.8, 4.5)
		var best := -1
		var best_d := 20.0
		for gi in crowd.group_centers.size():
			var d := crowd.group_centers[gi].distance_to(Vector3(pp.x, 0, pp.z))
			if d < best_d:
				best_d = d
				best = gi
		if best >= 0:
			group_line(best)
	# The news vendor shouts headlines.
	_shout_t -= delta
	if _shout_t <= 0.0:
		_shout_t = rng.randf_range(8.0, 12.0)
		for tk in talkers:
			if String(tk["name"]) == "Wire" and (tk["node"] as Node3D).global_position.distance_to(pp) < 16.0:
				shout()
	_update_birds(delta)
