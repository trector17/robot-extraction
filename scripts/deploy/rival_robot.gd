class_name RivalRobot
extends EnemyRobot
## AI rival pilot: a stand-in for another player in the Red Yard until real
## netcode exists. It links in, loots (strips wrecks, searches containers,
## checks crate spots and landmarks), calls in a Red Yard extract, holds it
## and extracts, and fights anything hostile it meets: the player, rogue
## bots and other rivals. Its wreck holds its equipped parts plus all the
## cargo it carried, so killing one is a jackpot.
##
## Personalities:
##   hunter    - stalks the player within stalk_range, flanks, loots otherwise
##   looter    - avoids fights unless attacked or cornered, loves containers
##               and wrecks, extracts early once it has 3+ parts
##   scavenger - junkyard bot: strips wrecks others leave, flees when hurt

signal extracted(rival: RivalRobot, part_count: int)

const PERSONALITIES: Array[String] = ["hunter", "looter", "scavenger"]
const TAG_COLOR := Color(1.0, 0.3, 0.95)

var personality: String = "looter"
var cargo_parts: Array = []
var cargo_scrap: int = 0
var cargo_instances: Array = []   # part instances from containers, parallel to cargo_parts ({} = plain)
var cargo_capacity: int = 6
var revealed: bool = false
var map_id: String = ""
var director: Node            # EnemyDirector (optional)
var world: Node3D             # DeployWorld (optional; group "yard" fallback)

# Tunables (tests shorten them)
var strip_time: float = 2.5
var search_time: float = 3.0
var extract_after: float = 240.0
var extract_hold: float = 5.0
var stalk_range: float = 90.0
var looter_extract_cargo: int = 3
var goal_timeout: float = 70.0

var time_alive: float = 0.0
var goal_kind: String = ""    # wreck | container | spot | stalk | ambush | extract
var goal_node: Node3D
var goal_pos: Vector3
var goal_time: float = 0.0
var action_timer: float = 0.0
var extract_point: ExtractPoint
var hold_timer: float = 0.0
var reveal_timer: float = 0.0
var ambush_pos: Vector3
var ambush_timer: float = 0.0
var flee_from: Vector3
var flee_timer: float = 0.0
var last_seen_time: float = -100.0
var flank_side: float = 1.0
var _visited: Array = []      # Vector3 spots already checked
var _detour_pos: Vector3
var _detour_timer: float = 0.0
var _gone: bool = false
var nemesis_id: String = ""      # nemesis: roster pilot id (scripts/nemesis/)
var reveal_mult: float = 1.0     # nemesis: trait (Hunters track gate scans longer)
var camp_extracts: bool = false  # nemesis: trait (Ambushers camp extract lifts)
var camp_seconds: float = 60.0   # nemesis:
var adapt_resist: Dictionary = {}  # C68: weapon class -> damage mult (NemesisAdapt)
var keep_distance: float = 0.0     # C68: melee-killed gunners hold this range
var last_hit_kind: String = ""     # C68: weapon class of the latest hit taken
var last_hit_slot: String = ""     # C68: part it landed on
var _resist_barked: bool = false
var jackpot: bool = false        # C33: carries a rich part; gold glint alive, gold beacon on the wreck
var jackpot_part: String = ""    # C33: the rich part's id (also in cargo_parts)

const JACKPOT_GOLD := Color(1.0, 0.78, 0.22)


func _ready() -> void:
	super._ready()
	remove_from_group("enemies")
	add_to_group("rivals")
	add_to_group("robots")
	cargo_capacity = int(stats.get("cargo", 6))
	extract_hold = MapDB.extract_hold_seconds()
	flank_side = 1.0 if randf() < 0.5 else -1.0
	if name_tag:
		name_tag.modulate = TAG_COLOR
		name_tag.text = "%s\n[%s]" % [display_name.to_upper(), personality]
	if jackpot:
		_add_jackpot_glint()


func _now() -> float:
	return Time.get_ticks_msec() / 1000.0


func _player() -> Robot:
	var w := world
	if w == null or not is_instance_valid(w):
		w = get_tree().get_first_node_in_group("yard") as Node3D
	if w == null:
		return null
	var p: Variant = w.get("player")
	if p is Robot and is_instance_valid(p):
		return p
	return null


func cargo_full() -> bool:
	return cargo_parts.size() >= cargo_capacity


# ------------------------------------------------------------- main loop
## Rivals run their own looting/fighting loop, not the rogue-bot brain.
func _uses_brain() -> bool:
	return false


func _physics_process(delta: float) -> void:
	robot_tick(delta)
	if dead or _gone:
		velocity.x = 0.0
		velocity.z = 0.0
		move_and_slide()
		return
	if target != null and not is_instance_valid(target):
		target = null
	time_alive += delta
	goal_time += delta
	reveal_timer = maxf(0.0, reveal_timer - delta)
	revealed = reveal_timer > 0.0
	ambush_timer = maxf(0.0, ambush_timer - delta)
	flee_timer = maxf(0.0, flee_timer - delta)
	_detour_timer = maxf(0.0, _detour_timer - delta)
	think_timer -= delta
	if think_timer <= 0.0:
		think_timer = 0.4
		_think()

	var move_dir := Vector3.ZERO
	var face_dir := Vector3.ZERO
	var speed := move_speed()
	if state == "engage" and target and is_instance_valid(target) and not target.dead:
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
			move_dir += fwd.cross(Vector3.UP) * strafe_dir * (0.9 if personality == "hunter" else 0.6)
		if move_dir.length() > 0.1:
			move_dir = Steering.steer(self, move_dir, 3.0)
		_try_fire(dist)
	elif state == "flee":
		var away := global_position - flee_from
		away.y = 0.0
		move_dir = Steering.steer(self, away if away.length() > 0.1 else -global_transform.basis.z)
		face_dir = move_dir
	else:
		var dest := _detour_pos if _detour_timer > 0.0 else goal_pos
		dest = LevelFeatures.waypoint(global_position, dest)  # 12-18: up / down the ramps of hangars and tall blocks
		var to_g := dest - global_position
		to_g.y = 0.0
		var arrive := _arrive_radius()
		if goal_kind != "" and (to_g.length() > arrive or _detour_timer > 0.0):
			move_dir = Steering.steer(self, to_g.normalized())
			face_dir = move_dir
			speed *= 0.6 if goal_kind == "stalk" else 0.8
		elif goal_kind != "":
			_act(delta)

	if not can_act():
		move_dir = Vector3.ZERO
	if move_dir.length() > 1.0:
		move_dir = move_dir.normalized()
	if _stuck == null:
		_stuck = Steering.StuckWatch.new()
	if _stuck.update(global_position, delta, move_dir.length() > 0.1 and can_act()):
		_on_stuck()
	velocity.x = lerpf(velocity.x, move_dir.x * speed, clampf(6.0 * delta, 0.0, 1.0))
	velocity.z = lerpf(velocity.z, move_dir.z * speed, clampf(6.0 * delta, 0.0, 1.0))
	move_and_slide()
	if face_dir.length() > 0.1 and can_act():
		rotation.y = lerp_angle(rotation.y, atan2(-face_dir.x, -face_dir.z), clampf(5.0 * delta, 0.0, 1.0))


func _arrive_radius() -> float:
	match goal_kind:
		"wreck":
			return 3.0
		"container":
			return 2.2
		"extract":
			if extract_point and is_instance_valid(extract_point) and extract_point.state != "calling":
				return maxf(0.8, extract_point.radius * 0.45)
			return 2.0
		"stalk":
			return 4.0
	return 2.5


# ------------------------------------------------------------- decisions
func _think() -> void:
	var now := _now()
	var threat := _pick_hostile()
	var attacked := last_attacker != null and is_instance_valid(last_attacker) and not last_attacker.dead and now - last_attacker_time < 5.0
	var hp := _hp_ratio()
	var engage_this: Robot = null
	var flee := false
	if threat:
		last_seen_time = now
		var d := global_position.distance_to(threat.global_position)
		var p := _player()
		match personality:
			"hunter":
				engage_this = threat
			"looter":
				if hp < 0.3 and d > 6.0:
					flee = true
				elif attacked or d < 10.0 or (revealed and threat == p) or goal_kind == "extract" and d < 20.0:
					engage_this = threat
				else:
					flee = true
			"scavenger":
				if hp < 0.65 or (not attacked and d > 8.0):
					flee = true
				else:
					engage_this = threat
			_:
				engage_this = threat
	elif state == "engage" and target and is_instance_valid(target) and not target.dead and now - last_seen_time < 3.0:
		engage_this = target  # lost sight briefly: keep pressing

	# Shoot across the gate if you like, but never chase out of the Red Yard.
	if engage_this and not _allowed(engage_this.global_position) and global_position.distance_to(engage_this.global_position) > 25.0:
		engage_this = null
	if engage_this:
		target = engage_this
		state = "engage"
	elif flee:
		if state != "flee":
			GadgetEffects.rival_smoke(self)  # gadgets: rivals pop one smoke when they break off
		state = "flee"
		flee_from = threat.global_position
		flee_timer = 3.0
	elif state == "flee" and flee_timer > 0.0:
		pass
	else:
		state = "goal"
		_goal_think()

	AbilityAI.think(self, 0.4)  # abilities: Phase Step away when fleeing, sometimes Overclock
	if randf() < 0.25:
		strafe_dir = -strafe_dir
	if target and is_instance_valid(target) and not target.dead:
		var options: Array[String] = []
		for slot in target.parts:
			if not target.parts[slot]["destroyed"]:
				options.append(slot)
		if options.size() > 0:
			aim_slot = "chassis" if randf() < 0.5 and options.has("chassis") else options[randi() % options.size()]


func _hp_ratio() -> float:
	var hp := 0.0
	var mx := 0.0
	for slot in parts:
		hp += maxf(0.0, float(parts[slot]["hp"]))
		mx += float(parts[slot]["max_hp"])
	return hp / maxf(1.0, mx)


## Every robot this pilot could shoot at.
func _hostile_candidates() -> Array:
	var out: Array = []
	var seen := {}
	for g in ["robots", "enemies", "rivals"]:
		for n in get_tree().get_nodes_in_group(g):
			if n is Robot and not seen.has(n):
				seen[n] = true
				out.append(n)
	var p := _player()
	if p and not seen.has(p):
		out.append(p)
	return out


func is_hostile(r: Robot) -> bool:
	return r != null and is_instance_valid(r) and r != self and not r.dead and r.team != team and not r.untouchable  # Tyler 12/18 #6


## Nearest hostile robot in line of sight, biased toward the last attacker.
func _pick_hostile() -> Robot:
	var now := _now()
	var recent: Robot = last_attacker if is_hostile(last_attacker) and now - last_attacker_time < 5.0 else null
	var best: Robot = null
	var best_score := INF
	for c in _hostile_candidates():
		var r := c as Robot
		if not is_hostile(r):
			continue
		var d := global_position.distance_to(r.global_position)
		var bonus := 0.0
		if r == recent:
			bonus = 20.0
		var rng := detect_range + (25.0 if r == recent else 0.0)
		if d > rng or not _can_see(r):
			continue
		var score := d - bonus
		if score < best_score:
			best_score = score
			best = r
	return best


func _goal_think() -> void:
	# Drop finished or vanished goals.
	if goal_kind == "wreck" and (goal_node == null or not is_instance_valid(goal_node) or (goal_node as Robot).salvage.is_empty() or cargo_full()):
		_clear_goal()
	elif goal_kind == "container" and (goal_node == null or not is_instance_valid(goal_node) or bool(goal_node.get("is_searched"))):
		_clear_goal()
	elif goal_kind == "ambush" and ambush_timer <= 0.0:
		_clear_goal()
	elif goal_kind == "stalk":
		_clear_goal()  # re-evaluated below every think
	if goal_kind != "" and goal_kind != "extract" and goal_time > goal_timeout:
		_visited.append(goal_pos)
		_clear_goal()

	if goal_kind != "extract" and _wants_extract():
		start_extract()
		if goal_kind == "extract":
			return
	var p := _player()
	if p and not p.dead and goal_kind != "extract":
		var d := global_position.distance_to(p.global_position)
		# PvP pilots never follow the player out of the Red Yard.
		if (revealed or (personality == "hunter" and d < stalk_range)) and _allowed(p.global_position):
			var fp := _flank_point(p)
			_set_goal("stalk", fp if _allowed(fp) else p.global_position, null)
			return
	if goal_kind == "" and ambush_timer > 0.0:
		_set_goal("ambush", ambush_pos, null)
		return
	if goal_kind == "" and camp_extracts and NemesisRun.camp_extract(self):  # nemesis: Ambusher trait
		return
	if goal_kind == "":
		_pick_goal()


func _wants_extract() -> bool:
	if cargo_full():
		return true
	if time_alive > extract_after:
		return true
	if personality == "looter" and cargo_parts.size() >= looter_extract_cargo:
		return true
	return false


func _flank_point(p: Robot) -> Vector3:
	var to_me := global_position - p.global_position
	to_me.y = 0.0
	var d := to_me.length()
	if d < 25.0 or revealed:
		return p.global_position
	var side := to_me.normalized().cross(Vector3.UP) * flank_side
	return p.global_position + to_me.normalized() * 18.0 + side * 16.0


func _allowed(pos: Vector3) -> bool:
	if map_id == "":
		return true
	# Pilots that linked into the Red Yard stay in the Red Yard.
	if MapDB.zone_at(map_id, global_position) == "red":
		return MapDB.zone_at(map_id, pos) == "red"
	return true


func _was_visited(pos: Vector3) -> bool:
	for v in _visited:
		if (v as Vector3).distance_to(pos) < 4.0:
			return true
	return false


func _world_info() -> Dictionary:
	var w := world
	if w == null or not is_instance_valid(w):
		w = get_tree().get_first_node_in_group("yard") as Node3D
	if w == null:
		return {}
	var wi: Variant = w.get("world_info")
	return wi if wi is Dictionary else {}


func _pick_goal() -> void:
	var best_kind := ""
	var best_node: Node3D = null
	var best_pos := Vector3.ZERO
	var best_score := INF
	var full := cargo_full()
	var wi := _world_info()
	if not full:
		for n in get_tree().get_nodes_in_group("wrecks"):
			var w := n as Robot
			if w == null or w == self or not is_instance_valid(w) or w.salvage.is_empty():
				continue
			if w.is_in_group(WreckRecovery.GROUP) and not WreckRecovery.rival_may_strip(personality):
				continue  # C57: only scavenger rivals go for the pilot's lost bot mid-run
			var d := global_position.distance_to(w.global_position)
			if d > 160.0 or not _allowed(w.global_position) or _was_visited(w.global_position) \
					or TerrainFeatures.crosses_water(wi, global_position, w.global_position):
				continue
			var s := d - (70.0 if personality == "scavenger" else 30.0) - 4.0 * w.salvage.size()
			if s < best_score:
				best_score = s
				best_kind = "wreck"
				best_node = w
				best_pos = w.global_position
		for n in get_tree().get_nodes_in_group("loot_containers"):
			var c := n as Node3D
			if c == null or not is_instance_valid(c) or bool(c.get("is_searched")) or bool(c.get("sealed")):
				continue  # sealed = behind a locked room's shutters
			if not (c.has_method("complete_search") or c.has_method("search_by") or c.has_method("rival_search")):
				continue
			var d := global_position.distance_to(c.global_position)
			if d > 140.0 or not _allowed(c.global_position) or _was_visited(c.global_position) \
					or TerrainFeatures.crosses_water(wi, global_position, c.global_position):
				continue
			var s := d - (35.0 if personality == "looter" else 12.0)
			if s < best_score:
				best_score = s
				best_kind = "container"
				best_node = c
				best_pos = c.global_position
	for key in ["crate_spots", "landmarks", "patrol_points"]:
		for spot in wi.get(key, []):
			if not (spot is Dictionary) or not spot.has("pos"):
				continue
			var pos: Vector3 = spot["pos"]
			if _was_visited(pos) or not _allowed(pos) or not TerrainFeatures.is_walkable(wi, pos, 0.5) \
					or TerrainFeatures.crosses_water(wi, global_position, pos):
				continue
			var d := global_position.distance_to(pos)
			if d < 4.0:
				continue
			var extra := 20.0 if key == "crate_spots" else (35.0 if key == "landmarks" else 50.0)
			var s := d + extra + randf() * 30.0
			if s < best_score:
				best_score = s
				best_kind = "spot"
				best_node = null
				best_pos = pos
	if best_kind == "":
		# Nothing known: roam somewhere near and forget old visits.
		if _visited.size() > 0:
			_visited.clear()
		var pos := global_position + Vector3(randf_range(-30, 30), 0, randf_range(-30, 30))
		if not _allowed(pos) or not TerrainFeatures.is_walkable(wi, pos) or TerrainFeatures.crosses_water(wi, global_position, pos):
			pos = home
		_set_goal("spot", pos, null)
		return
	_set_goal(best_kind, best_pos, best_node)


func _set_goal(kind: String, pos: Vector3, node: Node3D) -> void:
	if kind != goal_kind or node != goal_node:
		goal_time = 0.0
		action_timer = 0.0
	goal_kind = kind
	goal_pos = Vector3(pos.x, global_position.y, pos.z)
	goal_node = node


func _clear_goal() -> void:
	goal_kind = ""
	goal_node = null
	action_timer = 0.0
	goal_time = 0.0


# ------------------------------------------------------------ actions
func _act(delta: float) -> void:
	match goal_kind:
		"wreck":
			var w := goal_node as Robot
			if w == null or not is_instance_valid(w) or w.salvage.is_empty() or cargo_full() \
					or (w.is_in_group(WreckRecovery.GROUP) and not WreckRecovery.rival_may_strip(personality)):
				_clear_goal()
				return
			if w.salvage_scrap > 0:
				var took := w.take_wreck_scrap()
				cargo_scrap += took
				WreckRecovery.note_rival_take(w, 0, took, display_name)  # C57: only counts on your lost bot
			action_timer += delta
			if action_timer >= strip_time:
				action_timer = 0.0
				var entry := w.strip_next_entry()  # wrecked salvage: keep worn instances
				if not entry.is_empty():
					_add_cargo(String(entry["id"]), entry.get("instance", {}) if entry.get("instance") is Dictionary else {})
					WreckRecovery.note_rival_take(w, 1, 0, display_name)
		"container":
			if goal_node == null or not is_instance_valid(goal_node):
				_clear_goal()
				return
			action_timer += delta
			if action_timer >= search_time:
				_search(goal_node)
				_visited.append(goal_node.global_position)
				_clear_goal()
		"spot":
			action_timer += delta
			if action_timer >= 1.5:
				_visited.append(goal_pos)
				_clear_goal()
		"ambush":
			pass  # hold the position; _think engages anything that shows up
		"extract":
			_extract_tick(delta)


## Duck-typed container search: the Loot module's API may be search_by(robot)
## or rival_search(robot). Results may be an id, an Array of ids or
## {id|part}/{"parts": [...], "scrap": n} dictionaries.
func _search(c: Node) -> void:
	var res: Variant = null
	if c.has_method("complete_search"):
		# Loot module's LootContainer: take parts and scrap, leave items and
		# crates (rivals don't carry those) for the player to find.
		var left: Array = []
		for d in c.call("complete_search"):
			match String(d.get("kind", "")):
				"part":
					var inst: Dictionary = d.get("instance", {})
					var pid := String(inst.get("id", d.get("id", "")))
					if pid != "" and not cargo_full():
						_add_cargo(pid, inst)
					else:
						left.append(d)
				"scrap":
					cargo_scrap += int(d.get("amount", 0))
				_:
					left.append(d)
		if c.has_method("keep_leftovers"):
			c.call("keep_leftovers", left)
		return
	if c.has_method("rival_search"):
		res = c.call("rival_search", self)
	elif c.has_method("search_by"):
		res = c.call("search_by", self)
	_take_loot(res)


func _take_loot(res: Variant) -> void:
	if res is String:
		if res != "" and not cargo_full():
			var found := LootInteract.plain_instance(res)  # part condition: found loot is 100%
			found.erase("plain")
			_add_cargo(res, found)
	elif res is Array:
		for item in res:
			_take_loot(item)
	elif res is Dictionary:
		var d: Dictionary = res
		if d.has("parts"):
			_take_loot(d["parts"])
		if d.has("scrap"):
			cargo_scrap += int(d["scrap"])
		for k in ["id", "part", "part_id"]:
			if d.has(k):
				_take_loot(String(d[k]))
				break


# ------------------------------------------------------------ extraction
func start_extract() -> void:
	var best: ExtractPoint = null
	var best_d := INF
	for n in get_tree().get_nodes_in_group("extracts"):
		var p := n as ExtractPoint
		if p == null or not is_instance_valid(p) or p.is_closed():  # raid clock: dark beacons
			continue
		if p.zone != "red" and _has_red_extracts():
			continue
		var d := global_position.distance_to(p.global_position)
		if p.state == "calling" or p.state == "open":
			d *= 0.6  # a lift already on its way is worth a detour
		if d < best_d:
			best_d = d
			best = p
	if best == null:
		return
	extract_point = best
	hold_timer = 0.0
	_set_goal("extract", best.global_position, best)


func _has_red_extracts() -> bool:
	for n in get_tree().get_nodes_in_group("extracts"):
		if n is ExtractPoint and (n as ExtractPoint).zone == "red":
			return true
	return false


func _extract_tick(delta: float) -> void:
	var p := extract_point
	if p == null or not is_instance_valid(p):
		_clear_goal()
		return
	var on_pad := p.contains(global_position)
	match p.state:
		"idle":
			goal_pos = Vector3(p.global_position.x, global_position.y, p.global_position.z)
			hold_timer = 0.0
			if on_pad:
				p.call_in(self)
		"calling":
			# Hold close by, ready to fight for it.
			hold_timer = 0.0
			var to_me := global_position - p.global_position
			to_me.y = 0.0
			if to_me.length() < 1.0:
				to_me = Vector3(1, 0, 0)
			goal_pos = p.global_position + to_me.normalized() * minf(7.0, maxf(p.radius + 1.5, to_me.length()))
		"open":
			goal_pos = Vector3(p.global_position.x, global_position.y, p.global_position.z)
			if on_pad:
				hold_timer += delta
				if hold_timer >= extract_hold:
					_do_extract()
			else:
				hold_timer = 0.0
		"closed":  # raid clock: this beacon went dark, pick another
			_clear_goal()


func _do_extract() -> void:
	if _gone or dead:
		return
	_gone = true
	var n := cargo_parts.size()
	_log("Rival %s extracted with %d part%s" % [display_name, n, "" if n == 1 else "s"])
	extracted.emit(self, n)
	queue_free()


# ------------------------------------------------------- director orders
## Gate scan / reveal: the pilot knows where the player is for a while.
func reveal(seconds: float) -> void:
	reveal_timer = maxf(reveal_timer, seconds * reveal_mult)  # nemesis: reveal_mult from trait
	revealed = true
	think_timer = 0.0


## Lie in wait near a spot (the player's extract) for a while, standing
## off min_d..max_d metres from it (events pass a short standoff to camp a
## supply pod right next to it).
func ambush(pos: Vector3, seconds: float, min_d: float = 12.0, max_d: float = 18.0) -> void:
	var off := Vector3(randf_range(-1, 1), 0, randf_range(-1, 1))
	if off.length() < 0.1:
		off = Vector3(1, 0, 0)
	ambush_pos = pos + off.normalized() * randf_range(min_d, max_d)
	ambush_timer = seconds
	if goal_kind != "extract":
		_set_goal("ambush", ambush_pos, null)


# ---------------------------------------------------------- overrides
## C68: remembers the weapon class of each hit (the killing blow is what
## the pilot adapts to) and soaks the classes it has already learned.
func take_hit(slot: String, amount: float, dmg_type: String, attacker: Robot) -> void:
	if dead or linked_out:
		return
	var kind := NemesisAdapt.classify(attacker, dmg_type)
	if attacker != null and attacker != self:
		last_hit_kind = kind
		last_hit_slot = slot if parts.has(slot) and not bool(parts[slot]["destroyed"]) else "chassis"
	var m := float(adapt_resist.get(kind, 1.0))
	if m < 1.0 and not _resist_barked and attacker != null and is_instance_valid(attacker) and attacker.team == "player":
		_resist_barked = true
		var run := NemesisRun.of(world if world else get_parent())
		if run:
			run.on_resisted(self, kind)
	super.take_hit(slot, amount * m, dmg_type, attacker)


func _preferred_range() -> float:
	var pr := super._preferred_range()
	if keep_distance > 0.0 and _is_ranged_build():
		pr = maxf(pr, keep_distance)
	return pr


func _on_damaged(_slot: String, attacker: Robot) -> void:
	if attacker and attacker != self:
		last_attacker = attacker
		last_attacker_time = _now()
		think_timer = 0.0


func _on_stuck() -> void:
	var fwd := goal_pos - global_position
	fwd.y = 0.0
	if fwd.length() < 0.1:
		fwd = -global_transform.basis.z
	var side := fwd.normalized().cross(Vector3.UP) * (1.0 if randf() < 0.5 else -1.0)
	_detour_pos = global_position + side * 7.0 - fwd.normalized() * 2.0
	_detour_timer = 1.6
	if goal_kind == "spot" or goal_kind == "container" or goal_kind == "wreck":
		if goal_time > 20.0:
			_visited.append(goal_pos)
			_clear_goal()


func die() -> void:
	if dead:
		return
	super.die()
	for i in cargo_parts.size():
		var entry := {"slot": "cargo", "id": String(cargo_parts[i])}
		if i < cargo_instances.size() and not (cargo_instances[i] as Dictionary).is_empty():
			entry["instance"] = cargo_instances[i]
		salvage.append(entry)
	salvage_scrap += cargo_scrap
	cargo_parts.clear()
	cargo_instances.clear()
	cargo_scrap = 0
	if jackpot:
		_raise_jackpot_beacon()


func _add_cargo(id: String, instance: Dictionary = {}) -> void:
	while cargo_instances.size() < cargo_parts.size():
		cargo_instances.append({})
	cargo_parts.append(id)
	cargo_instances.append(instance)


# ------------------------------------------------------------- jackpot (C33)
## Makes this rival a Jackpot carrier: the rich part rides in its cargo (so
## its wreck holds it, or it leaves with it on extract). Call before
## add_child so _ready adds the glint.
func make_jackpot(part_id: String, instance: Dictionary = {}, scrap: int = 0) -> void:
	jackpot = true
	jackpot_part = part_id
	_add_cargo(part_id, instance)
	cargo_scrap += scrap
	if is_inside_tree():
		_add_jackpot_glint()


## A small gold strongbox strapped to the rival's back with a pulsing glint,
## so a rich rival reads as rich before the fight.
func _add_jackpot_glint() -> void:
	if get_node_or_null("JackpotGlint") != null:
		return
	var g := Node3D.new()
	g.name = "JackpotGlint"
	g.position = Vector3(0, chest_height + 0.35, 0.45)
	add_child(g)
	var box := MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(0.42, 0.28, 0.3)
	box.mesh = bm
	box.material_override = RobotBuilder.make_mat(Color(0.62, 0.45, 0.14), false, 2.0, "steel")
	g.add_child(box)
	var strap := MeshInstance3D.new()
	var sm := BoxMesh.new()
	sm.size = Vector3(0.46, 0.06, 0.34)
	strap.mesh = sm
	strap.material_override = RobotBuilder.make_mat(Color(0.18, 0.16, 0.14), false, 2.0, "rubber")
	g.add_child(strap)
	var gem := MeshInstance3D.new()
	var gm := SphereMesh.new()
	gm.radius = 0.12
	gm.height = 0.24
	gem.mesh = gm
	gem.position = Vector3(0, 0.26, 0)
	gem.material_override = RobotBuilder.make_mat(JACKPOT_GOLD, true, 3.5)
	g.add_child(gem)
	var tw := gem.create_tween().set_loops()
	tw.tween_property(gem, "scale", Vector3.ONE * 1.5, 0.5)
	tw.tween_property(gem, "scale", Vector3.ONE, 0.5)


## A tall gold light column over the wreck (visible across the Red Yard)
## on a brass collar, so the player can find and fight over the Jackpot.
func _raise_jackpot_beacon() -> void:
	if get_node_or_null("JackpotBeacon") != null:
		return
	var glint := get_node_or_null("JackpotGlint")
	var b := Node3D.new()
	b.name = "JackpotBeacon"
	add_child(b)
	var collar := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 0.55
	cm.bottom_radius = 0.65
	cm.height = 0.25
	collar.mesh = cm
	collar.position = Vector3(0, chest_height + 0.2, 0)
	collar.material_override = RobotBuilder.make_mat(Color(0.55, 0.4, 0.16), false, 2.0, "steel")
	b.add_child(collar)
	var ring := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.6
	tm.outer_radius = 0.72
	ring.mesh = tm
	ring.position = collar.position + Vector3(0, 0.15, 0)
	ring.material_override = RobotBuilder.make_mat(JACKPOT_GOLD, true, 2.5)
	b.add_child(ring)
	var beam := MeshInstance3D.new()
	var bm := CylinderMesh.new()
	bm.top_radius = 0.12
	bm.bottom_radius = 0.35
	bm.height = 26.0
	beam.mesh = bm
	beam.position = collar.position + Vector3(0, 13.0, 0)
	var mat := RobotBuilder.make_mat(JACKPOT_GOLD, true, 4.0)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.albedo_color.a = 0.45
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	beam.material_override = mat
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	b.add_child(beam)
	var light := OmniLight3D.new()
	light.light_color = JACKPOT_GOLD
	light.light_energy = 2.5
	light.omni_range = 7.0
	light.position = collar.position + Vector3(0, 1.0, 0)
	b.add_child(light)
	if glint:
		glint.queue_free()


## Wreck tag: a Jackpot wreck says so in gold until its rich part is taken;
## then the beacon goes out and it reads like any other wreck.
func _refresh_tag() -> void:
	super._refresh_tag()
	if not (jackpot and dead and name_tag):
		return
	var beacon := get_node_or_null("JackpotBeacon")
	if jackpot_left():
		name_tag.modulate = JACKPOT_GOLD
		name_tag.text = "JACKPOT WRECK: %s\n%s inside" % [display_name, PartDB.part_name(jackpot_part)]
	elif beacon:
		beacon.queue_free()


## The wreck still holds the Jackpot part (nothing stripped it yet).
func jackpot_left() -> bool:
	for e in salvage:
		if String((e as Dictionary).get("id", "")) == jackpot_part:
			return true
	return false
