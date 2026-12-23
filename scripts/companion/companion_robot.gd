class_name CompanionRobot
extends Robot
## Small helper bot that follows the player through the yard. Its
## behaviour comes from logic chips: the RuleEngine picks one action every
## THINK_INTERVAL seconds from the player's IF/THEN rules, and this script
## executes it with simple direct steering (same style as EnemyRobot).
##
## Team "player" (player weapons ignore it) and group "companions" (never
## "enemies"). The player's own companion (CompanionData.spawn_in_yard) is
## made untouchable (Tyler 12/18 #6, Robot.make_untouchable): it takes no
## damage of any kind, shots pass through it and no AI ever targets it, so
## it can't die in a raid. An ordinary (non-untouchable) companion that is
## destroyed goes offline for the rest of the run and is NOT a lootable
## wreck. Its helper parts are junk-flagged, so nothing it carries can drop
## as an intact pickup.
##
## Sensors (read_sensor) use generic names (self_*, leader_*, enemy_*), so
## enemy AI or arena bots can implement the same set and reuse RuleEngine.

const ENEMY_SENSE_RANGE := 70.0
const NEAR_RADIUS := 20.0            # for enemy_count_near
const CATCH_UP_DIST := 14.0          # beyond this, move faster
const TAG_PIXEL_SIZE := 0.0035       # name tag: ~0.11 m tall letters
const TAG_HIDE_NEAR := 6.0           # tag hidden when the camera is closer
const TAG_HIDE_FAR := 45.0           # ...or further away than this
## Trailing words of action labels that only make sense before a number.
const DANGLING_WORDS: Array[String] = ["at", "within", "by", "radius", "below", "above", "for"]
const CATCH_UP_MULT := 1.45
const AIM_ERROR_DEG := 3.0
const HEAT_HEADROOM := 88.0
const PING_MARK_TIME := 5.0
const NO_EVENT := 999.0

var frame_id: String = ""
var weapon_id: String = ""
var rules: Array = []
var chip_slots: int = 2
var repair_rate: float = 5.0
var ping_bonus: float = 1.0
var accent: Color = Color(0.3, 1.0, 0.6)

var leader: Robot
var engine: RuleEngine
var think_interval: float = 0.2
var think_timer: float = 0.0
var action: String = "follow_player"
var action_param: float = 4.0
var active_rule: int = -1
var target: Robot
var leader_attacker: Robot
var time_now: float = 0.0
var leader_hit_time: float = -NO_EVENT
var self_hit_time: float = -NO_EVENT
var ping_timer: float = 0.0
var repair_fx_timer: float = 0.0
var repaired_total: float = 0.0
var scrap_collected: int = 0
var strafe_dir: float = 1.0
var stuck_timer: float = 0.0
var sidestep_timer: float = 0.0
var sidestep_dir: Vector3 = Vector3.ZERO
var tag: Label3D
var _scale: float = 0.6


## Reads the build from a GameState.companion-style dictionary. Call
## before add_child (it runs Robot.setup).
func configure(c: Dictionary) -> void:
	engine = CompanionData.engine()
	frame_id = String(c.get("frame", ""))
	weapon_id = String(c.get("weapon", ""))
	chip_slots = int(c.get("slots", 2))
	rules = CompanionData.active_rules(c).duplicate(true)
	var f := CompanionData.get_def(frame_id)
	display_name = String(f.get("name", "Companion"))
	health_mult = float(f.get("health_mult", 1.0))
	damage_mult = float(f.get("damage_mult", 1.0))
	repair_rate = float(f.get("repair_rate", 5.0))
	ping_bonus = float(f.get("ping_bonus", 1.0))
	var ac: Array = f.get("accent", [0.3, 1.0, 0.6])
	accent = Color(float(ac[0]), float(ac[1]), float(ac[2]))
	think_interval = float(CompanionData.cfg("think_interval", 0.2))
	_scale = float(CompanionData.cfg("visual_scale", 0.6))
	# Explicit empty instances: never pick up the player's equipped parts.
	setup(CompanionData.loadout_for(frame_id, weapon_id), "player", false, {})
	_shrink(_scale)


## Scales visuals, body collider and hitboxes down to companion size.
func _shrink(s: float) -> void:
	visual_root.scale = Vector3.ONE * s
	chest_height *= s
	for child in get_children():
		if child is CollisionShape3D:
			_scale_shape(child as CollisionShape3D, s)
	for area in hitboxes:
		for child in area.get_children():
			if child is CollisionShape3D:
				_scale_shape(child as CollisionShape3D, s)


static func _scale_shape(cs: CollisionShape3D, s: float) -> void:
	cs.position *= s
	if cs.shape is BoxShape3D:
		var b := (cs.shape as BoxShape3D).duplicate() as BoxShape3D
		b.size *= s
		cs.shape = b
	elif cs.shape is SphereShape3D:
		var sp := (cs.shape as SphereShape3D).duplicate() as SphereShape3D
		sp.radius *= s
		cs.shape = sp
	elif cs.shape is ConvexPolygonShape3D:
		cs.scale *= s   # the tapered foot under the body box (Robot._add_body_colliders)
	if cs.has_meta("body_size"):
		cs.set_meta("body_size", (cs.get_meta("body_size") as Vector3) * s)


func _ready() -> void:
	add_to_group("companions")
	tag = Label3D.new()
	tag.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	# Small, world-sized tag that hides when the camera is right on top of it
	# (first-person pilot view with the companion trailing at a few metres),
	# so it never fills the middle of the screen.
	tag.pixel_size = TAG_PIXEL_SIZE
	tag.font_size = 32
	tag.outline_size = 6
	tag.modulate = accent
	tag.position = Vector3(0, chest_height + 0.7, 0)
	tag.no_depth_test = false
	tag.visibility_range_begin = TAG_HIDE_NEAR
	tag.visibility_range_end = TAG_HIDE_FAR
	add_child(tag)
	# Accent glow strip so the companion reads as "ours" at a glance.
	var strip := RobotBuilder.add_box(visual_root, Vector3(0.9, 0.08, 0.08), Vector3(0, chest_height / _scale + 0.5, 0.35), accent, true)
	strip.name = "Accent"
	think_timer = 0.05
	_refresh_tag()


## Links the companion to the robot it serves. Excludes each other from
## weapon rays so neither blocks the other's shots, and from body collision
## so the pilot can run straight through the companion.
func bind_leader(r: Robot) -> void:
	leader = r
	if r == null:
		return
	for rid in exclude_rids:
		if not r.exclude_rids.has(rid):
			r.exclude_rids.append(rid)
	for rid in r.exclude_rids:
		if not exclude_rids.has(rid):
			exclude_rids.append(rid)
	if not r.damaged.is_connected(_on_leader_damaged):
		r.damaged.connect(_on_leader_damaged)
	# Tyler 12/17: the pilot walks straight through their own helper bot (no
	# body blocking while running away). Only the two bodies ignore each
	# other. (The player's companion has no live hitboxes either: see
	# Robot.make_untouchable.)
	add_collision_exception_with(r)
	r.add_collision_exception_with(self)


func _on_leader_damaged(_slot: String, attacker: Robot) -> void:
	leader_hit_time = time_now
	if attacker and attacker != self and attacker.team != team:
		leader_attacker = attacker


func _on_damaged(_slot: String, _attacker: Robot) -> void:
	self_hit_time = time_now


# ------------------------------------------------------------------ sensors
func _leader_ok() -> bool:
	return leader != null and is_instance_valid(leader) and not leader.dead


static func health_pct(r: Robot) -> float:
	var hp := 0.0
	var mx := 0.0
	for slot in r.parts:
		hp += maxf(0.0, float(r.parts[slot]["hp"]))
		mx += float(r.parts[slot]["max_hp"])
	return 100.0 * hp / mx if mx > 0.0 else 0.0


## Lowest health percentage among the robot's surviving parts.
static func worst_part_pct(r: Robot) -> float:
	var worst := 100.0
	for slot in r.parts:
		var p: Dictionary = r.parts[slot]
		if not p["destroyed"]:
			worst = minf(worst, 100.0 * float(p["hp"]) / maxf(1.0, float(p["max_hp"])))
	return worst


func hostiles() -> Array[Robot]:
	var out: Array[Robot] = []
	for n in get_tree().get_nodes_in_group("enemies"):
		var r := n as Robot
		if r and not r.dead and r.team != team and r.is_inside_tree():
			out.append(r)
	return out


func nearest_hostile(from: Vector3, max_dist: float) -> Robot:
	var best: Robot = null
	var best_d := max_dist
	for r in hostiles():
		var d := r.global_position.distance_to(from)
		if d < best_d:
			best_d = d
			best = r
	return best


func nearest_wreck(max_dist: float) -> Robot:
	var best: Robot = null
	var best_d := max_dist
	for n in get_tree().get_nodes_in_group("wrecks"):
		var r := n as Robot
		if r == null or r == self or r == leader or r.salvage_scrap <= 0:
			continue
		var d := r.global_position.distance_to(global_position)
		if d < best_d:
			best_d = d
			best = r
	return best


## RuleEngine sensor interface. Distances in metres, health/heat in percent,
## times in seconds. Returns null for sensors that can't be read right now.
func read_sensor(sensor_name: String) -> Variant:
	match sensor_name:
		"self_health_pct":
			return health_pct(self)
		"self_heat_pct":
			return heat
		"self_weapon_ok":
			return 1.0 if has_weapon("weapon_l") else 0.0
		"secs_since_self_hit":
			return time_now - self_hit_time
		"nearest_enemy_dist":
			var e := nearest_hostile(global_position, ENEMY_SENSE_RANGE)
			return e.global_position.distance_to(global_position) if e else NO_EVENT
		"enemy_count_near":
			var n := 0
			for r in hostiles():
				if r.global_position.distance_to(global_position) < NEAR_RADIUS:
					n += 1
			return n
		"nearest_wreck_dist":
			var w := nearest_wreck(ENEMY_SENSE_RANGE)
			return w.global_position.distance_to(global_position) if w else NO_EVENT
	if not _leader_ok():
		return null
	match sensor_name:
		"leader_dist":
			return leader.global_position.distance_to(global_position)
		"leader_health_pct":
			return health_pct(leader)
		"leader_worst_part_pct":
			return worst_part_pct(leader)
		"secs_since_leader_hit":
			return time_now - leader_hit_time
		"leader_cargo":
			var cargo: Variant = leader.get("cargo_parts")
			return (cargo as Array).size() if cargo is Array else 0
		"enemy_near_leader_dist":
			var e := nearest_hostile(leader.global_position, ENEMY_SENSE_RANGE)
			return e.global_position.distance_to(leader.global_position) if e else NO_EVENT
	return null


# --------------------------------------------------------------------- tick
func _physics_process(delta: float) -> void:
	robot_tick(delta)
	time_now += delta
	if dead:
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		return
	ping_timer = maxf(0.0, ping_timer - delta)
	think_timer -= delta
	if think_timer <= 0.0:
		think_timer = think_interval
		think()

	var move := Vector3.ZERO
	var face := Vector3.ZERO
	var speed := move_speed()
	var may_fire := false
	var fire_target: Robot = null
	if _leader_ok():
		var to_leader := _flat(leader.global_position - global_position)
		var leader_d := to_leader.length()
		if leader_d > float(CompanionData.cfg("teleport_distance", 45.0)):
			_teleport_to_leader()
			return
		match action:
			"attack_nearest", "attack_player_target":
				if target:
					var r := _engage(target)
					move = r[0]
					face = r[1]
					fire_target = target
					may_fire = true
				else:
					move = _follow_vec(4.0)
			"guard_player":
				move = _follow_vec(action_param) if leader_d > action_param else Vector3.ZERO
				fire_target = _guard_target()
				may_fire = fire_target != null
				if fire_target:
					face = _flat(fire_target.global_position - global_position).normalized()
			"retreat_to_player":
				move = _seek(_retreat_point(), 0.8)
				speed *= 1.15
			"repair_player":
				var rr := float(CompanionData.cfg("repair_range", 4.5))
				move = _seek(leader.global_position, rr * 0.6) if leader_d > rr * 0.6 else Vector3.ZERO
				if leader_d <= rr:
					_repair_leader(delta)
					face = to_leader.normalized()
			"hold_position":
				fire_target = nearest_hostile(global_position, _weapon_range())
				may_fire = fire_target != null
				if fire_target:
					face = _flat(fire_target.global_position - global_position).normalized()
			"scout_ahead":
				var fwd := -leader.global_transform.basis.z
				move = _seek(leader.global_position + _flat(fwd).normalized() * action_param, 1.5)
			"ping_enemies":
				_ping(action_param * ping_bonus)
				move = _follow_vec(4.0)
			"collect_scrap":
				var w := nearest_wreck(action_param)
				if w:
					move = _seek(w.global_position, 1.8)
					if _flat(w.global_position - global_position).length() < PlayerRobot.STRIP_RANGE * 0.6:
						_collect(w)
				else:
					move = _follow_vec(4.0)
			_:  # follow_player, cool_down, unknown actions
				move = _follow_vec(action_param if action == "follow_player" else 4.0)
		if leader_d > CATCH_UP_DIST:
			speed *= CATCH_UP_MULT
	if face == Vector3.ZERO and move.length() > 0.1:
		face = move.normalized()
	move = _unstick(move, delta)
	if not can_act():
		move = Vector3.ZERO
	if move.length() > 1.0:
		move = move.normalized()
	var w8 := clampf(7.0 * delta, 0.0, 1.0)
	velocity.x = lerpf(velocity.x, move.x * speed, w8)
	velocity.z = lerpf(velocity.z, move.z * speed, w8)
	move_and_slide()
	if face.length() > 0.1 and can_act():
		rotation.y = lerp_angle(rotation.y, atan2(-face.x, -face.z), clampf(8.0 * delta, 0.0, 1.0))
	if may_fire and fire_target:
		_try_fire(fire_target)


## Runs the logic chips once and picks the current action + target.
func think() -> void:
	var res := engine.evaluate(rules, self, chip_slots)
	var prev := "%s/%d" % [action, active_rule]
	action = String(res["action"])
	action_param = float(res["param"])
	active_rule = int(res["index"])
	target = null
	match action:
		"attack_nearest":
			target = nearest_hostile(global_position, maxf(action_param, 1.0))
		"attack_player_target":
			if leader_attacker and is_instance_valid(leader_attacker) and not leader_attacker.dead \
					and leader_attacker.global_position.distance_to(global_position) < action_param:
				target = leader_attacker
			elif _leader_ok():
				target = nearest_hostile(leader.global_position, action_param)
	if randf() < 0.2:
		strafe_dir = -strafe_dir
	if prev != "%s/%d" % [action, active_rule]:
		_refresh_tag()


func _refresh_tag() -> void:
	if tag == null:
		return
	if dead:
		tag.text = "%s\n[OFFLINE]" % display_name
		tag.modulate = Color(0.6, 0.6, 0.6)
		return
	var a: Dictionary = engine.actions.get(action, {}) if engine else {}
	tag.text = "%s\n%s" % [display_name, short_action_label(String(a.get("label", action)))]


## Action label for the floating tag: no rule number and no dangling
## "at"/"within" left over from the garage editor wording.
## "Follow my player at" -> "Follow my player".
static func short_action_label(label: String) -> String:
	var words := label.strip_edges().trim_suffix(",").split(" ", false)
	while words.size() > 1 and DANGLING_WORDS.has(String(words[words.size() - 1]).to_lower()):
		words.remove_at(words.size() - 1)
	var out := " ".join(words).trim_suffix(",")
	return out if out.length() <= 28 else out.substr(0, 27) + "…"


# ----------------------------------------------------------------- steering
static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


func _seek(point: Vector3, arrive: float) -> Vector3:
	var to := _flat(point - global_position)
	var d := to.length()
	if d <= arrive:
		return Vector3.ZERO
	return to / d * clampf((d - arrive) / 2.0, 0.25, 1.0)


## Trails the leader: aims for a spot behind and to the right of it.
func _follow_vec(dist: float) -> Vector3:
	var b := leader.global_transform.basis
	var spot := leader.global_position + _flat(b.z).normalized() * dist * 0.8 + _flat(b.x).normalized() * dist * 0.5
	if _flat(leader.global_position - global_position).length() <= dist:
		return _seek(spot, 1.0) * 0.4 if _flat(spot - global_position).length() > 2.0 else Vector3.ZERO
	return _seek(spot, 0.8)


func _retreat_point() -> Vector3:
	var threat := nearest_hostile(leader.global_position, ENEMY_SENSE_RANGE)
	var away := _flat(leader.global_transform.basis.z)
	if threat:
		away = _flat(leader.global_position - threat.global_position)
	return leader.global_position + away.normalized() * 2.5


## Returns [move, face] to hold weapon range on a target, strafing if ranged.
func _engage(t: Robot) -> Array:
	var to_t := _flat(t.global_position - global_position)
	var dist := to_t.length()
	var fwd := to_t.normalized() if dist > 0.01 else -global_transform.basis.z
	var pref := _preferred_range()
	var mv := Vector3.ZERO
	if dist > pref + 1.0:
		mv = fwd
	elif dist < (pref - 1.0 if _is_melee() else 3.5):
		# Ranged: only back off when crowded, so a rule like "enemy within
		# 10 m" keeps matching while we fight (no approach/retreat flapping).
		mv = -fwd
	if not _is_melee():
		mv += fwd.cross(Vector3.UP) * strafe_dir * 0.5
	return [mv, fwd]


func _is_melee() -> bool:
	return String(weapon_data("weapon_l").get("kind", "ranged")) == "melee"


func _weapon_range() -> float:
	return float(weapon_data("weapon_l").get("range", 30)) + (1.2 if _is_melee() else 0.0)


func _preferred_range() -> float:
	return 1.8 if _is_melee() else minf(_weapon_range() * 0.5, 9.0)


func _guard_target() -> Robot:
	var r := _weapon_range()
	var best: Robot = null
	var best_d := INF
	for e in hostiles():
		var d := e.global_position.distance_to(global_position)
		if d > r * 0.95:
			continue
		var dl := e.global_position.distance_to(leader.global_position)
		if dl < best_d:
			best_d = dl
			best = e
	return best


## Simple stuck recovery: if pushing but not moving, sidestep for a moment.
func _unstick(move: Vector3, delta: float) -> Vector3:
	if sidestep_timer > 0.0:
		sidestep_timer -= delta
		return (move * 0.3 + sidestep_dir).normalized()
	var horiz := Vector2(velocity.x, velocity.z).length()
	if move.length() > 0.5 and horiz < move_speed() * 0.15:
		stuck_timer += delta
		if stuck_timer > 0.5:
			stuck_timer = 0.0
			sidestep_timer = 0.7
			sidestep_dir = move.normalized().cross(Vector3.UP) * (1.0 if randf() < 0.5 else -1.0)
	else:
		stuck_timer = 0.0
	return move


func _teleport_to_leader() -> void:
	var back := _flat(leader.global_transform.basis.z).normalized()
	global_position = leader.global_position + back * 3.0 + Vector3(0, 0.3, 0)
	velocity = Vector3.ZERO
	_log("%s caught up with you." % display_name)


# ------------------------------------------------------------------ combat
func has_line_of_sight(t: Robot) -> bool:
	var q := PhysicsRayQueryParameters3D.create(chest_point(), t.chest_point(), 1, exclude_rids)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _try_fire(t: Robot) -> void:
	if action == "cool_down" or not can_act() or not has_weapon("weapon_l") or t == null or t.dead:
		return
	var w := weapon_data("weapon_l")
	var dist := t.global_position.distance_to(global_position)
	if dist > _weapon_range() * (1.0 if _is_melee() else 0.92):
		return
	if heat + heat_pct(float(w.get("heat", 0))) > HEAT_HEADROOM:
		return
	if not has_line_of_sight(t):
		return
	fire_weapon("weapon_l", t.chest_point(), 0.0 if _is_melee() else AIM_ERROR_DEG)


# ----------------------------------------------------------------- support
## Heals the leader's most damaged surviving part at repair_rate HP/s.
func _repair_leader(delta: float) -> void:
	if not can_act():
		return
	var best_slot := ""
	var best_ratio := 0.999
	for slot in leader.parts:
		var p: Dictionary = leader.parts[slot]
		if p["destroyed"]:
			continue
		var ratio := float(p["hp"]) / maxf(1.0, float(p["max_hp"]))
		if ratio < best_ratio:
			best_ratio = ratio
			best_slot = slot
	if best_slot == "":
		return
	var p: Dictionary = leader.parts[best_slot]
	var amount := minf(repair_rate * delta, float(p["max_hp"]) - float(p["hp"]))
	p["hp"] = float(p["hp"]) + amount
	repaired_total += amount
	if leader.has_method("_update_tint"):
		leader.call("_update_tint", best_slot)
	repair_fx_timer -= delta
	if repair_fx_timer <= 0.0:
		repair_fx_timer = 0.09
		var pv: Node3D = leader.pivots.get(best_slot)
		var to: Vector3 = pv.global_position if pv else leader.chest_point()
		_beam(chest_point(), to, Color(0.3, 1.0, 0.5))


func _beam(from: Vector3, to: Vector3, color: Color) -> void:
	var parent := get_parent()
	if parent == null:
		return
	var t: Node3D = TracerScript.new()
	t.setup(from, to, color)
	parent.add_child(t)


func _ping(radius: float) -> void:
	if ping_timer > 0.0:
		return
	ping_timer = float(CompanionData.cfg("ping_cooldown", 4.0))
	var n := 0
	for e in hostiles():
		if e.global_position.distance_to(global_position) > radius:
			continue
		n += 1
		var mark := Label3D.new()
		mark.name = "CompanionPing"
		mark.text = "v  %dm  v" % int(e.global_position.distance_to(global_position))
		mark.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		mark.no_depth_test = true
		mark.fixed_size = true
		mark.pixel_size = 0.0015
		mark.font_size = 28
		mark.outline_size = 6
		mark.modulate = accent
		mark.position = Vector3(0, e.chest_height + 2.3, 0)
		e.add_child(mark)
		get_tree().create_timer(PING_MARK_TIME).timeout.connect(mark.queue_free)
	if n > 0:
		_log("%s pinged %d hostile%s." % [display_name, n, "" if n == 1 else "s"])


func _collect(w: Robot) -> void:
	var s := w.take_wreck_scrap()
	if s <= 0 or not _leader_ok():
		return
	if "cargo_scrap" in leader:
		leader.set("cargo_scrap", int(leader.get("cargo_scrap")) + s)
	scrap_collected += s
	_beam(chest_point(), w.chest_point(), accent)
	_log("%s fetched %d Scrap from %s." % [display_name, s, w.display_name])


# ------------------------------------------------------------------- death
## Replaces Robot.die(): the companion goes offline for the rest of the run
## and is never added to "wrecks" (the player can't strip it). The player's
## untouchable companion never goes offline (Tyler 12/18 #6).
func die() -> void:
	if dead or untouchable:
		return
	dead = true
	velocity = Vector3.ZERO
	for a in hitboxes:
		a.collision_layer = 0
	salvage.clear()
	salvage_scrap = 0
	for slot in pivots:
		_tint_pivot(pivots[slot], 0.6)
	if visual_root:
		visual_root.rotation = Vector3(deg_to_rad(randf_range(-10, 10)), 0, deg_to_rad(randf_range(-20, 20)))
	if visual_root and visual_root.get_node_or_null("Accent"):
		(visual_root.get_node("Accent") as Node3D).visible = false
	_refresh_tag()
	_log("%s is offline for the rest of the run." % display_name)
	died.emit(self)
