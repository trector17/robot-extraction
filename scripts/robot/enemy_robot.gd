class_name EnemyRobot
extends Robot
## Rogue bot body. Thin shell: physics, weapons and the name tag live here;
## all decisions are made by the brain (scripts/ai/ai_brain.gd): perception,
## roles, squads, cover, aiming. Uses the same parts as the player, so
## everything it carries is salvage.
##
## Public API kept for yard.gd / tests: target, home, state ("patrol",
## "investigate", "search", "engage", "take_cover", "flank", "retreat"),
## detect_range, aim_error_deg, alert(spread), has_line_of_sight().
##
## Deployment extensions (EnemyDirector): player_target, patrol_route,
## investigate(pos, seconds), the alerted signal and rival-pilot targeting.
## All optional: the classic Outer Yard never sets them.

const AIBrainScript := preload("res://scripts/ai/ai_brain.gd")

signal alerted(robot: EnemyRobot)

## Tyler 12/18 #6: target, player_target and last_attacker never hold the
## player's untouchable companion: Robot.aggro_redirect swaps it for the
## pilot it serves, so every path (hit aggro, hearing, squad alerts,
## director orders, rival picks, boss attacks) ends on the pilot instead.
var target: Robot:
	set(v):
		target = Robot.aggro_redirect(v)
var home: Vector3
var state: String = "patrol"
var detect_range: float = 30.0
var aim_error_deg: float = 4.0
## Key of the enemies table in parts.json ("scav", "sentinel", ...). Picks
## the AI role and the wreck's pocket loot table.
var enemy_type: String = ""
## Optional role override: skirmisher / trooper / brawler / sentinel.
var role: String = ""
var brain: RefCounted
var name_tag: Label3D

var player_target: Robot:        # the pilot this bot hunts by default
	set(v):
		player_target = Robot.aggro_redirect(v)
var patrol_route: Array = []      # Vector3 waypoints, cycled while on patrol
var route_index: int = 0
var use_steering: bool = false    # kept for the director; the brain always steers
var investigate_pos: Vector3
var investigate_timer: float = 0.0
var last_attacker: Robot:
	set(v):
		last_attacker = Robot.aggro_redirect(v)
var last_attacker_time: float = -100.0
var _retarget_timer: float = 0.0

# Simple-combat state used by subclasses that skip the brain (RivalRobot).
var wander_target: Vector3
var think_timer: float = 0.0
var strafe_dir: float = 1.0
var aim_slot: String = "chassis"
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
	RaidLabel.attach(name_tag)  # raid text never swells up close
	died.connect(func(_r: Robot) -> void: WreckPockets.fill(self, enemy_type, null, _pocket_map(), String(get_meta("zone", ""))))
	died.connect(func(_r: Robot) -> void: _refresh_tag())
	think_timer = randf() * 0.5
	if _uses_brain():
		brain = AIBrainScript.new(self)


func _should_bake() -> bool:
	return true


func _cosmetic_head_id() -> String:
	if cosmetic_head == EnemyHeads.NONE:
		return ""
	if not cosmetic_head.is_empty():
		return cosmetic_head
	return EnemyHeads.pick("", "", display_name)   # spawned outside the director: a plain default head


## Subclasses with their own decision loop (RivalRobot) return false.
func _uses_brain() -> bool:
	return true


func _physics_process(delta: float) -> void:
	robot_tick(delta)
	if dead:
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		return
	investigate_timer = maxf(0.0, investigate_timer - delta)
	_retarget_timer -= delta
	if _retarget_timer <= 0.0:
		_retarget_timer = 0.6
		_select_target()
	if brain:
		brain.physics(delta)


func alert(spread_to_allies: bool) -> void:
	if brain:
		brain.alert(spread_to_allies)  # emits alerted on the first alert
	elif not dead and state != "engage":
		state = "engage"
		alerted.emit(self)


## Send the bot to look at a spot (a noise, a flare, a reinforcement call).
func investigate(pos: Vector3, seconds: float) -> void:
	investigate_pos = pos
	investigate_timer = seconds
	wander_target = pos
	if brain and not dead and not brain.is_aware():
		brain.investigate_pos = pos
		brain._start_investigate()


func has_line_of_sight() -> bool:
	if target == null or not is_instance_valid(target):
		return false
	if target.get_meta("spawn_protected", false):  # deployment: drop-zone cover
		return false
	if GadgetSmoke.blocks(chest_point(), target.chest_point()):  # gadgets: smoke blocks sight
		return false
	var q := PhysicsRayQueryParameters3D.create(chest_point(), target.chest_point(), 1, exclude_rids)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## Hostile robots this bot will fight besides its player target: AI rival
## pilots. Picks the nearest one it can see, biased toward its last
## attacker. With no rivals around, the target is left alone (old yard).
func _select_target() -> void:
	# Null out freed refs first: an extracted rival pilot has left the map.
	if target != null and not is_instance_valid(target):
		target = null
	if last_attacker != null and not is_instance_valid(last_attacker):
		last_attacker = null
	if player_target == null and target != null and not target.is_in_group("rivals") and not target.is_in_group("enemies"):
		player_target = target
	var rivals := get_tree().get_nodes_in_group("rivals")
	if rivals.is_empty():
		if (target == null or target.dead) and player_target and is_instance_valid(player_target) and not player_target.dead:
			target = player_target
		return
	var now := Time.get_ticks_msec() / 1000.0
	var recent: Robot = last_attacker if last_attacker and is_instance_valid(last_attacker) and not last_attacker.dead and now - last_attacker_time < 4.0 else null
	var aware: bool = brain.is_aware() if brain else state == "engage"
	if aware and target and not target.dead:
		if recent and recent != target:
			target = recent
		return
	var best: Robot = null
	var best_score := INF
	var cands: Array = rivals.duplicate()
	if player_target and is_instance_valid(player_target) and not player_target.dead:
		cands.append(player_target)
	for c in cands:
		var r := c as Robot
		if r == null or not is_instance_valid(r) or r.dead:
			continue
		var d := global_position.distance_to(r.global_position)
		if d > detect_range * ModFx.detect_mult(r) or not _can_see(r):  # gameplay mods: Stealth Dampener
			continue
		var score := d - (15.0 if r == recent else 0.0)
		if score < best_score:
			best_score = score
			best = r
	if best:
		target = best
	elif recent:
		target = recent
	elif player_target and is_instance_valid(player_target) and not player_target.dead:
		target = player_target


func _can_see(r: Robot) -> bool:
	if GadgetSmoke.blocks(chest_point(), r.chest_point()):  # gadgets: smoke blocks sight
		return false
	var q := PhysicsRayQueryParameters3D.create(chest_point(), r.chest_point(), 1, exclude_rids)
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _on_damaged(_slot: String, attacker: Robot) -> void:
	if attacker and is_instance_valid(attacker) and attacker.team != team:
		last_attacker = attacker
		last_attacker_time = Time.get_ticks_msec() / 1000.0
		if target == null or not is_instance_valid(target) or target.dead:
			target = attacker
	if brain:
		brain.on_damaged(_slot, attacker)
	else:
		alert(true)


# ------------------------------------------------ simple combat (no brain)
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
		if heat + heat_pct(float(w.get("heat", 0))) > 92.0:
			continue
		fire_weapon(slot, aim, 0.0 if melee else aim_error_deg)


func _on_stuck() -> void:
	if patrol_route.size() > 0 and investigate_timer <= 0.0:
		route_index = (route_index + 1) % patrol_route.size()
		wander_target = patrol_route[route_index]
	else:
		wander_target = global_position + Vector3(randf_range(-8, 8), 0, randf_range(-8, 8))


func _refresh_tag() -> void:
	if name_tag == null:
		return
	if dead:
		name_tag.modulate = Color(1.0, 0.85, 0.4)
		if not name_tag.has_meta("wreck_lifted"):
			# Wrecks pile up where a fight ended: lift each tag by one of three
			# heights so neighbouring wreck labels do not sit on top of each other.
			name_tag.set_meta("wreck_lifted", true)
			name_tag.position.y += 0.5 * float(get_instance_id() % 3)
		var n := salvage.size()
		name_tag.text = "WRECK: %s\n%d part%s to strip" % [display_name, n, "" if n == 1 else "s"] if n > 0 else "WRECK: %s\n(stripped)" % display_name
		if n == 0 and not stash.is_empty():
			name_tag.text = "WRECK: %s\n(your stash)" % display_name  # Tyler 12/18


func _process(_delta: float) -> void:
	if dead:
		_refresh_tag()
	refresh_overhead_marks()


# Tyler 12/18: "get rid of the icons above the enemy bots, unless we use an
# echo ping". In a deployment (an EnemyDirector is running) a live bot's
# name tag and C70 role glyph stay hidden until an Echo Ping reveals it
# (CoreAbility.is_pinged: the ping's own radius and duration), then hide
# again. Wreck tags (salvage info), bounty targets and always_tagged bots
# (the Scrap Hauler) keep theirs. The "!" / "?" awareness cue is separate.
var always_tagged: bool = false
var _marks_managed: int = -1   # -1 unknown, 0 no director (hub, tests), 1 deployment


func overhead_marks_shown() -> bool:
	if dead or always_tagged or has_meta("bounty") or CoreAbility.is_pinged(self):
		return true
	return _marks_managed == 0


func refresh_overhead_marks() -> void:
	if _marks_managed < 0 and is_inside_tree():
		_marks_managed = 1 if EnemyDirector.find(self) != null else 0
	if _marks_managed != 1:
		return
	if has_meta(RaidCleanup.CLEARED_META):
		return  # cleared wreck: its tag stays hidden while it sinks
	# Set every frame (the setters no-op when unchanged): a role change
	# (AIBrain._apply_role) re-shows the glyph and must be hidden again.
	var on := overhead_marks_shown()
	if name_tag:
		name_tag.visible = on
	var g := get_node_or_null(EnemyRoles.GLYPH_NAME) as Sprite3D
	if g:
		g.visible = on and not dead and EnemyRoles.SHAPES.has(String(g.get_meta("role", "")))


## Map id for pocket loot: the deployment's map when there is one.
func _pocket_map() -> String:
	var y := get_tree().get_first_node_in_group("yard") if is_inside_tree() else null
	if y and "map_id" in y:
		return String(y.get("map_id"))
	return ""
