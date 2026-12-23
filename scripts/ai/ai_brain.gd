extends RefCounted
## Enemy brain: perception (sight cone, hearing, suspicion), a state machine
## (patrol / investigate / engage / take_cover / flank / retreat / search),
## role behaviours (skirmisher, trooper, brawler, sentinel; C70 adds
## marksman, medic and shieldbearer, see EnemyRoles), squad tactics
## via AIDirector, aiming (lead, steadiness, part choice) and telegraphs.
##
## The body (EnemyRobot) owns physics and weapons; this brain decides at
## think_hz (staggered) and steers every physics frame with cheap math.

const DEBUG_AI := false

const AIConfig := preload("res://scripts/ai/ai_config.gd")
const Cover := preload("res://scripts/ai/cover_finder.gd")
const DirectorScript := preload("res://scripts/ai/ai_director.gd")

const AWARE_STATES := ["engage", "take_cover", "flank", "retreat"]
const WEAPON_SLOTS := ["weapon_l", "weapon_r"]

var body: EnemyRobot
var role: String = "trooper"
var base_role: String = "trooper"
var rc: Dictionary = {}           # role config
var squad: Dictionary = {}
var is_flanker: bool = false
var aggro: Dictionary = {}   # EnemyScaling aggression for elites / bosses (retreat, solo flank, token)

# perception
var suspicion: float = 0.0
var los: bool = false              # cached world LOS to target (chest to chest)
var seen: bool = false             # perceived this think
var last_known: Vector3 = Vector3.ZERO
var lkp_valid: bool = false
var since_seen: float = 999.0
var reaction: float = 0.0
var alert_flash: float = 0.0
var _last_spread: float = -99.0

# timers / state data
var think_timer: float = 0.0
var think_dt: float = 0.2
var state_time: float = 0.0
var clock: float = 0.0
var goal: Vector3 = Vector3.ZERO
var has_goal: bool = false
var speed_mult: float = 1.0
var lateral: float = 0.0           # strafe/zigzag weight (per-frame)
var zigzag: float = 0.0
var strafe_dir: float = 1.0
var avoid_angle: float = 0.0
var sep: Vector3 = Vector3.ZERO
var stuck_t: float = 0.0
var pause_t: float = 0.0
var investigate_pos: Vector3 = Vector3.ZERO
var search_center: Vector3 = Vector3.ZERO
var search_hop: float = 0.0
var cover_point: Vector3 = Vector3.ZERO
var peek_point: Vector3 = Vector3.ZERO
var cover_via: Vector3 = Vector3.ZERO
var has_via: bool = false
var cover_phase: String = "move"   # move / hide / peek
var phase_t: float = 0.0
var peeks_left: int = 0
var cover_cd: float = 0.0
var next_cover_try: float = 0.0
var crippled: bool = false
var unarmed: bool = false
var recent_damage: float = 0.0

# combat
var token_held: bool = false
var aim_slot: String = "chassis"
var retarget_t: float = 0.0
var steady: float = 0.0
var hit_spike: float = 0.0
var burst_on: bool = true
var burst_t: float = 0.0
var telegraph_slot: String = ""
var telegraph_t: float = 0.0
var telegraph_aim: Vector3 = Vector3.ZERO
var telegraphs_started: int = 0
var charging: Dictionary = {}      # slot -> bool
var charge_known: Dictionary = {}  # slot -> bool (declared or learned)

# C70 support roles
var ward: EnemyRobot               # shieldbearer: the squadmate it covers
var _ward_t: float = 0.0
var mends_cast: int = 0            # medic: Mend Fields dropped (tests)
var shields_raised: int = 0        # shieldbearer: Bulwarks raised (tests)
var glyph: Sprite3D

# cached per-frame tuning (read once from ai.json)
var _k_spike_decay: float = 5.0
var _k_accel: float = 6.0
var _k_turn: float = 6.0
var _k_stuck: float = 1.2
var _k_zig_period: float = 1.3
var _indicator_key: String = ""

# visuals
var indicator: Label3D
var debug_label: Label3D
var laser: MeshInstance3D


func _init(p_body: EnemyRobot) -> void:
	body = p_body
	think_timer = randf() * 0.25
	strafe_dir = 1.0 if randf() < 0.5 else -1.0
	_pick_role()
	aggro = EnemyScaling.aggression(body)
	_k_spike_decay = AIConfig.num("aim", "hit_spike_decay", 5.0)
	_k_accel = AIConfig.num("", "accel", 6.0)
	_k_turn = AIConfig.num("", "turn_rate", 6.0)
	_k_stuck = AIConfig.num("", "stuck_time", 1.2)
	for slot in WEAPON_SLOTS:
		if body.has_weapon(slot):
			charge_known[slot] = AIConfig.declares_charge(body.weapon_data(slot))
	_build_visuals()
	body.part_destroyed.connect(_on_part_destroyed)
	body.died.connect(_on_died)
	var d := director()
	if d:
		d.watch(body)
	_set_state("patrol")


static func director_for(tree: SceneTree) -> Node:
	var d: Node = DirectorScript.instance
	if d == null or not is_instance_valid(d):
		d = DirectorScript.new()
		DirectorScript.instance = d
		tree.root.add_child.call_deferred(d)
		d.hook(tree)
	return d


func director() -> Node:
	if not body.is_inside_tree():
		return null
	return director_for(body.get_tree())


# -------------------------------------------------------------------- roles
func _pick_role() -> void:
	var type_roles: Dictionary = AIConfig.section("type_roles")
	var r := body.role
	if r == "":
		var key := body.enemy_type
		if key == "":
			for k in PartDB.enemy_types:
				if String(PartDB.enemy_types[k].get("name", "")) == body.display_name:
					key = String(k)
					break
		r = String(type_roles.get(key, ""))
	if r == "" or AIConfig.role_cfg(r).is_empty() and not EnemyRoles.SHAPES.has(r):
		r = "brawler" if _melee_only() else "trooper"
	base_role = r
	_apply_role(r)


func _apply_role(r: String) -> void:
	role = r
	rc = AIConfig.role_cfg(r)
	_k_zig_period = maxf(0.2, float(rc.get("zigzag_period", 1.3)))
	if body.is_inside_tree() or glyph != null:
		_refresh_glyph()


## C70: role glyph over the head, in the bot's faction colour (C53).
func _refresh_glyph() -> void:
	glyph = EnemyRoles.apply_glyph(body, role, FactionMarks.color_for(FactionMarks.faction_of(body), body))


func _melee_only() -> bool:
	var any := false
	for slot in WEAPON_SLOTS:
		if body.has_weapon(slot):
			any = true
			if String(body.weapon_data(slot).get("kind", "ranged")) != "melee":
				return false
	return any


func _has_ranged() -> bool:
	for slot in WEAPON_SLOTS:
		if body.has_weapon(slot) and String(body.weapon_data(slot).get("kind", "ranged")) != "melee":
			return true
	return false


func _on_part_destroyed(slot: String, _intact: bool) -> void:
	if body.dead:
		return
	if slot in WEAPON_SLOTS:
		charging.erase(slot)
		if telegraph_slot == slot:
			_cancel_telegraph()
		var armed := body.has_weapon("weapon_l") or body.has_weapon("weapon_r")
		if not armed:
			unarmed = true
		elif _melee_only() and role != "brawler":
			_apply_role("brawler")   # lost the gun arm: go in swinging
	_check_integrity()


func _on_died(_r: Robot) -> void:
	_release_token()
	_cancel_telegraph()
	if indicator:
		indicator.visible = false
	if glyph:
		glyph.visible = false
	if debug_label:
		debug_label.visible = false


func legs_out() -> bool:
	return body.parts.has("legs") and bool(body.parts["legs"]["destroyed"])


func can_flank() -> bool:
	return not legs_out() and not crippled and not unarmed and body.state != "retreat"


func is_aware() -> bool:
	return body.state in AWARE_STATES


func _target_ok() -> bool:
	return body.target != null and is_instance_valid(body.target) and not body.target.dead and body.target.is_inside_tree()


# -------------------------------------------------------------------- state
func _set_state(s: String) -> void:
	if body.state != s:
		state_time = 0.0
	body.state = s
	if s not in AWARE_STATES:
		_release_token()
		_cancel_telegraph()


func alert(spread: bool) -> void:
	if body.dead:
		return
	if not is_aware():
		if body.target == null:
			_find_default_target()
		suspicion = 1.0
		since_seen = 0.0
		reaction = AIConfig.num("perception", "reaction_time", 0.25)
		alert_flash = AIConfig.num("perception", "alert_flash_time", 2.0)
		if _target_ok():
			last_known = body.target.global_position
			lkp_valid = true
		else:
			lkp_valid = false
		_set_state("engage")
		next_cover_try = 0.0
		body.alerted.emit(body)
		if body.target and is_instance_valid(body.target) and body.target.team == "player":
			body._log("%s has spotted you!" % body.display_name)
	if spread:
		_spread_alert()


func _spread_alert() -> void:
	var t := DirectorScript.now()
	if t - _last_spread < AIConfig.num("squad", "alert_cooldown", 1.0):
		return
	_last_spread = t
	var r := AIConfig.num("squad", "radius", 20.0)
	var max_spread := int(AIConfig.num("squad", "alert_spread_max", 999.0))
	var near: Array = []
	for n in body.get_tree().get_nodes_in_group("enemies"):
		var o := n as EnemyRobot
		if o == null or o == body or o.dead or o.brain == null or o.brain.is_aware():
			continue
		var d := o.global_position.distance_to(body.global_position)
		if d < r:
			near.append([d, o])
	# only the closest few join in, so alerts don't chain through a district
	near.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	for i in mini(near.size(), max_spread):
		var o: EnemyRobot = near[i][1]
		if (o.target == null or not is_instance_valid(o.target)) and _target_ok():
			o.target = body.target
		o.brain.alert(false)


func _find_default_target() -> void:
	for y in body.get_tree().get_nodes_in_group("yard"):
		if "player" in y and y.player is Robot:
			body.target = y.player
			return


func on_damaged(_slot: String, attacker: Robot) -> void:
	var recent := _damage_taken_recently()
	hit_spike = minf(hit_spike + AIConfig.num("aim", "hit_spike_deg", 6.0), AIConfig.num("aim", "hit_spike_max", 14.0))
	attacker = Robot.aggro_redirect(attacker)  # the player's companion points the AI at its pilot
	if attacker and is_instance_valid(attacker):
		last_known = attacker.global_position
		lkp_valid = true
		since_seen = minf(since_seen, 0.5)
	alert(true)
	recent_damage += 1.0
	if _check_integrity():
		return
	# Hurt skirmishers/troopers break for cover.
	var hurt := float(rc.get("hurt_cover_damage", 0.0))
	if hurt > 0.0 and bool(rc.get("uses_cover", false)) and body.state == "engage":
		if recent >= hurt and not legs_out():
			_try_take_cover(false)


var _dmg_log: Array = []   # [time, amount]
var _last_hp: float = -1.0


## Damage taken over the last few seconds (call once per hit).
func _damage_taken_recently() -> float:
	var t := DirectorScript.now()
	var hp := _total_hp()
	if _last_hp < 0.0:
		_last_hp = hp
	_dmg_log.append([t, maxf(0.0, _last_hp - hp)])
	_last_hp = hp
	var total := 0.0
	var keep: Array = []
	for e in _dmg_log:
		if t - float(e[0]) <= 3.0:
			keep.append(e)
			total += float(e[1])
	_dmg_log = keep
	return total


func _total_hp() -> float:
	var t := 0.0
	for s in body.parts:
		t += float(body.parts[s]["hp"])
	return t


func _ratio(slot: String) -> float:
	if not body.parts.has(slot):
		return 1.0
	var p: Dictionary = body.parts[slot]
	return float(p["hp"]) / maxf(1.0, float(p["max_hp"]))


## Returns true if a retreat was started.
func _check_integrity() -> bool:
	var thr := float(aggro.get("retreat_integrity", AIConfig.num("retreat", "integrity", 0.25)))
	var was := crippled
	crippled = _ratio("chassis") < thr or _ratio("core") < thr
	if (crippled and not was) or (unarmed and body.state != "retreat"):
		if is_aware() or _target_ok():
			if not is_aware():
				alert(false)
			_start_retreat()
			return true
	return false


# --------------------------------------------------------------- hearing API
func hear_enemy(shooter: Robot, pos: Vector3, dist: float) -> void:
	if body.dead:
		return
	var heard := Robot.aggro_redirect(shooter)
	if heard == null:
		return
	if heard != shooter:  # the player's companion fired: the AI hunts its pilot instead
		shooter = heard
		pos = heard.global_position
		dist = body.global_position.distance_to(pos)
	if body.target == null or not is_instance_valid(body.target) or body.target.dead:
		body.target = shooter
	if is_aware():
		if not seen and shooter == body.target:
			last_known = pos
			lkp_valid = true
		return
	var hear := AIConfig.section("hearing")
	var err := dist * float(hear.get("position_error_per_m", 0.08))
	investigate_pos = pos + Vector3(randf_range(-err, err), 0, randf_range(-err, err))
	if dist < float(hear.get("close_alert_range", 8.0)):
		suspicion = maxf(suspicion, 0.6)
	if body.state == "search":
		alert(false)
		return
	_start_investigate()


func hear_ally(ally: Robot, impact: Vector3) -> void:
	if body.dead or is_aware():
		return
	var ab := ally as EnemyRobot
	if ab and ab.brain and ab.brain.is_aware() and ab.target and is_instance_valid(ab.target):
		if body.target == null or not is_instance_valid(body.target):
			body.target = ab.target
		investigate_pos = impact.lerp(ab.target.global_position, 0.5)
		_start_investigate()


func _start_investigate() -> void:
	if legs_out() or role == "sentinel" and investigate_pos.distance_to(body.home) > float(rc.get("leash", 9.0)) * 2.0:
		# Can't or won't go: just turn toward it and get suspicious.
		suspicion = maxf(suspicion, AIConfig.num("perception", "investigate_at", 0.35))
		goal = body.global_position
		has_goal = false
		return
	_set_state("investigate")
	goal = investigate_pos
	has_goal = true


# ----------------------------------------------------------------- per frame
func physics(delta: float) -> void:
	clock += delta
	state_time += delta
	reaction = maxf(0.0, reaction - delta)
	alert_flash = maxf(0.0, alert_flash - delta)
	hit_spike = maxf(0.0, hit_spike - _k_spike_decay * delta)
	if not _target_ok() and is_aware():
		_set_state("search" if lkp_valid else "patrol")
		search_center = last_known
	think_timer -= delta
	if think_timer <= 0.0:
		think_timer = think_dt
		_think(think_dt)
	_combat_tick(delta)
	_motor(delta)
	_update_visuals()


func _think(dt: float) -> void:
	var d := director()
	if d:
		d.ensure_squads(body.get_tree())
	_perceive(dt)
	cover_cd = maxf(0.0, cover_cd - dt)
	recent_damage = maxf(0.0, recent_damage - dt * 0.5)
	# Level of detail: distant unaware bots think slowly.
	var far := AIConfig.num("", "far_distance", 90.0)
	var hz := AIConfig.num("", "think_hz", 5.0)
	if not is_aware() and _target_ok() and body.global_position.distance_to(body.target.global_position) > far:
		hz = AIConfig.num("", "far_think_hz", 1.5)
	think_dt = 1.0 / maxf(0.5, hz)
	if is_aware():
		_think_combat(dt)
	else:
		match body.state:
			"investigate": _think_investigate()
			"search": _think_search(dt)
			_: _think_patrol(dt)
	_think_steering()
	AbilityAI.think(body, dt)  # abilities: elites and the boss use core abilities


func _perceive(dt: float) -> void:
	seen = false
	los = false
	if not _target_ok():
		if body.target == null:
			_find_default_target()
		return
	var per := AIConfig.section("perception")
	var tgt := body.target
	var dist := body.global_position.distance_to(tgt.global_position)
	var aware := is_aware()
	var sight := body.detect_range * ModFx.detect_mult(tgt)  # gameplay mods: Stealth Dampener
	var max_r := sight * (float(per.get("engaged_range_mult", 2.2)) if aware or body.state == "search" else 1.0)
	if dist <= max_r:
		los = body.has_line_of_sight()
	if los:
		var to_t := tgt.global_position - body.global_position
		to_t.y = 0.0
		var fwd := -body.global_transform.basis.z
		fwd.y = 0.0
		var in_cone := to_t.length() < 0.01 or rad_to_deg(fwd.angle_to(to_t)) <= float(per.get("fov_deg", 110.0)) * 0.5
		seen = aware or in_cone or dist < float(per.get("proximity_sense", 3.5))
	if aware:
		if seen:
			last_known = tgt.global_position
			lkp_valid = true
			since_seen = 0.0
			_share_sighting()
		else:
			since_seen += dt
			if not lkp_valid:
				last_known = tgt.global_position
				lkp_valid = true
		return
	if seen:
		if body.state == "search" or dist < float(per.get("instant_range", 5.0)):
			alert(true)
			return
		var closeness := 1.0 - clampf(dist / maxf(1.0, sight), 0.0, 1.0)
		var rate := float(per.get("suspicion_rate", 0.55)) * (1.0 + float(per.get("close_rate_mult", 5.0)) * closeness * closeness)
		rate *= ModFx.suspicion_mult(tgt)  # gameplay mods: Stealth Dampener
		if body.state == "investigate":
			rate *= 1.5
		if tgt.velocity.length() > 2.0:
			rate *= 1.3
		suspicion += rate * dt
		investigate_pos = tgt.global_position
		if suspicion >= 1.0:
			alert(true)
		elif suspicion >= float(per.get("investigate_at", 0.35)) and body.state == "patrol":
			_start_investigate()
	else:
		suspicion = maxf(0.0, suspicion - float(per.get("decay_rate", 0.2)) * dt)


func _share_sighting() -> void:
	if squad.is_empty():
		return
	for b in squad.get("members", []):
		if b == self or not is_instance_valid(b.body) or b.body.dead:
			continue
		if b.is_aware() and b.body.target == body.target:
			b.last_known = last_known
			b.lkp_valid = true
			b.since_seen = minf(b.since_seen, 1.0)


# ------------------------------------------------------------ unaware states
func _think_patrol(dt: float) -> void:
	var pat := AIConfig.section("patrol")
	speed_mult = float(pat.get("speed", 0.45))
	lateral = 0.0
	var radius := float(rc.get("patrol_radius", pat.get("radius", 10.0)))
	if not body.patrol_route.is_empty() and not legs_out():
		# Deployment patrols walk a route between districts instead of
		# milling around home.
		var flat := Vector2(goal.x - body.global_position.x, goal.z - body.global_position.z)
		if not has_goal or flat.length() < 2.5:
			body.route_index = (body.route_index + 1) % body.patrol_route.size()
			var wp: Vector3 = body.patrol_route[body.route_index]
			goal = wp + Vector3(randf_range(-2, 2), 0, randf_range(-2, 2))
			has_goal = true
		return
	if not has_goal or Vector2(goal.x - body.global_position.x, goal.z - body.global_position.z).length() < 1.2:
		if pause_t <= 0.0 and has_goal:
			pause_t = randf_range(float(pat.get("pause_min", 0.8)), float(pat.get("pause_max", 2.5)))
		pause_t -= dt
		if pause_t <= 0.0 or not has_goal:
			pause_t = 0.0
			goal = body.home + Vector3(randf_range(-radius, radius), 0, randf_range(-radius, radius))
			has_goal = true
	if legs_out():
		has_goal = false


func _think_investigate() -> void:
	speed_mult = AIConfig.num("hearing", "investigate_speed", 0.75)
	lateral = 0.0
	goal = investigate_pos
	has_goal = true
	if Vector2(goal.x - body.global_position.x, goal.z - body.global_position.z).length() < 2.0 or state_time > 15.0:
		_start_search(investigate_pos)


func _start_search(center: Vector3) -> void:
	search_center = center
	search_hop = 0.0
	_set_state("search")
	goal = center
	has_goal = true


func _think_search(dt: float) -> void:
	var per := AIConfig.section("perception")
	speed_mult = 0.6
	lateral = 0.0
	search_hop -= dt
	var at_goal := Vector2(goal.x - body.global_position.x, goal.z - body.global_position.z).length() < 1.5
	if at_goal or search_hop <= 0.0 and state_time > 2.0:
		search_hop = float(per.get("search_hop_time", 2.0))
		var r := float(per.get("search_radius", 7.0))
		var c := search_center
		if role == "sentinel":
			c = c.lerp(body.home, 0.7)
		goal = c + Vector3(randf_range(-r, r), 0, randf_range(-r, r))
		has_goal = true
	if state_time > float(per.get("search_time", 7.0)) + (4.0 if not at_goal and state_time < 4.0 else 0.0):
		suspicion = 0.0
		lkp_valid = false
		has_goal = false
		_set_state("patrol")
	if legs_out():
		has_goal = false


# --------------------------------------------------------------- combat think
func _think_combat(dt: float) -> void:
	if not _target_ok():
		return
	var tgt := body.target
	var dist := body.global_position.distance_to(tgt.global_position)
	var per := AIConfig.section("perception")

	if unarmed and body.state != "retreat":
		_start_retreat()
	# Lost contact -> search (cover/retreat states tolerate longer blindness).
	var blind_limit := float(per.get("lose_contact_time", 3.5))
	if body.state in ["take_cover", "retreat"]:
		blind_limit *= 3.0
	if since_seen > blind_limit and not unarmed:
		_start_search(last_known)
		return

	_retarget(dt)
	if role == "trooper":
		burst_t -= dt
		if burst_t <= 0.0:
			burst_on = not burst_on
			burst_t = float(rc.get("burst_time", 1.4)) if burst_on else float(rc.get("burst_pause", 0.9))

	# Flanker assignment overrides plain engage.
	var flanks := is_flanker or (bool(aggro.get("solo_flank", false)) and (squad.get("members", []) as Array).size() <= 1)
	if flanks and body.state == "engage" and can_flank():
		_set_state("flank")
	elif body.state == "flank" and not flanks:
		_set_state("engage")

	# A medic with a Mend Field ready breaks cover to reach a hurt ally.
	if role == "medic" and body.state == "take_cover" and _role_ability_ready() and _hurt_ally() != null:
		_set_state("engage")
	match body.state:
		"engage": _think_engage(dist)
		"take_cover": _think_cover(dt, dist)
		"flank": _think_flank(dist)
		"retreat": _think_retreat(dt, dist)
	_update_token()


func _think_engage(dist: float) -> void:
	if role == "medic" and _think_medic():
		return
	if role == "shieldbearer" and _think_guard(dist):
		return
	var tgt := body.target
	var pref := float(rc.get("pref_range", 14.0))
	if not _has_ranged():
		pref = 2.0
	var band := float(rc.get("range_band", 3.0))
	speed_mult = float(rc.get("speed_mult", 1.0))
	zigzag = 0.0
	lateral = 0.0
	var tpos := tgt.global_position if seen else last_known
	var to_t := tpos - body.global_position
	to_t.y = 0.0
	if randf() < float(rc.get("strafe_flip", 0.3)) * think_dt:
		strafe_dir = -strafe_dir

	if role == "sentinel":
		var leash := float(rc.get("leash", 9.0))
		lateral = float(rc.get("strafe", 0.25)) * strafe_dir
		if body.global_position.distance_to(body.home) > leash:
			goal = body.home
			has_goal = true
			lateral = 0.0
		elif dist > pref + band and not seen:
			goal = body.global_position.move_toward(tpos, 3.0)
			if goal.distance_to(body.home) > leash:
				goal = body.home + (goal - body.home).limit_length(leash)
			has_goal = true
		else:
			has_goal = false
		return

	if role == "brawler" or pref <= 3.0:
		goal = tpos
		has_goal = dist > 1.6
		var ranged_target := false
		for slot in WEAPON_SLOTS:
			if tgt.has_weapon(slot) and String(tgt.weapon_data(slot).get("kind", "ranged")) != "melee":
				ranged_target = true
		if ranged_target and dist > float(rc.get("zigzag_min_dist", 6.0)):
			zigzag = float(rc.get("zigzag", 0.8))
		return

	# Marksman / medic: back off when the target closes in (C70).
	var kite := float(rc.get("kite_range", 0.0))
	if kite > 0.0 and seen and dist < kite and not legs_out() and to_t.length() > 0.1:
		goal = body.global_position - to_t.normalized() * float(rc.get("kite_step", 6.0))
		has_goal = true
		speed_mult *= float(rc.get("kite_speed", 1.2))
		lateral = float(rc.get("strafe", 0.3)) * strafe_dir
		return
	# Ranged roles: troopers dig in first.
	if bool(rc.get("cover_on_engage", false)) and clock >= next_cover_try and dist > 8.0 and not legs_out():
		next_cover_try = clock + float(rc.get("cover_retry", 6.0))
		if _try_take_cover(false):
			return
	if not seen:
		goal = tpos
		has_goal = true
		return
	if dist > pref + band:
		goal = tpos
		has_goal = true
	elif dist < pref - band:
		goal = body.global_position - to_t.normalized() * 4.0
		has_goal = true
	else:
		has_goal = false
	lateral = float(rc.get("strafe", 0.5)) * strafe_dir


## Tries to find cover from the target. Returns true if take_cover started.
func _try_take_cover(prefer_away: bool) -> bool:
	if cover_cd > 0.0 or legs_out() or not _target_ok():
		return false
	var d := director()
	if d and not d.take_cover_budget():
		return false
	var cv := AIConfig.section("cover")
	cover_cd = float(cv.get("search_cooldown", 1.0))
	var res := Cover.find(body, body.target.chest_point(), body.global_position,
			float(cv.get("min_r", 3.0)), float(cv.get("max_r", 14.0)), int(cv.get("samples", 12)),
			prefer_away, float(rc.get("pref_range", 0.0)) if _has_ranged() else 0.0, cv)
	if not res["ok"]:
		return false
	_set_cover(res)
	peek_point = body.global_position
	if not los:
		peek_point = cover_point + (last_known - cover_point).normalized() * 3.0
	cover_phase = "move"
	peeks_left = int(rc.get("peek_cycles", 2))
	_set_state("take_cover")
	goal = cover_point
	has_goal = true
	return true


## At the cover spot, or close to it and already out of the target's sight.
func _at_cover() -> bool:
	var d := Vector2(cover_point.x - body.global_position.x, cover_point.z - body.global_position.z).length()
	if d < 0.5:
		return true
	# Close enough only counts once the target can no longer see us, so a bot
	# never settles at the exposed edge of its cover.
	var limit := 2.0 if not has_via else AIConfig.num("cover", "arrive_dist", 1.2)
	return d < limit and not body.has_line_of_sight()


func _set_cover(res: Dictionary) -> void:
	cover_point = res["point"]
	has_via = bool(res.get("has_via", false))
	cover_via = res.get("via", Vector3.ZERO) if has_via else cover_point


## Goal while moving to cover: the dog-leg waypoint first, then the spot.
func _cover_goal() -> Vector3:
	if has_via:
		if Vector2(cover_via.x - body.global_position.x, cover_via.z - body.global_position.z).length() < 1.3:
			has_via = false
		else:
			return cover_via
	return cover_point


func _think_cover(dt: float, dist: float) -> void:
	speed_mult = float(rc.get("speed_mult", 1.0))
	lateral = 0.0
	zigzag = 0.0
	phase_t -= dt
	var near := _at_cover()
	# Target pushing in: crippled bots fall back again, others fight.
	if dist < AIConfig.num("retreat", "too_close", 8.0):
		if crippled:
			_start_retreat()
		else:
			_set_state("engage")
		return
	match cover_phase:
		"move":
			goal = _cover_goal()
			has_goal = true
			if near or state_time > 6.0:
				cover_phase = "hide"
				phase_t = float(rc.get("hide_time", 1.2))
		"hide":
			goal = cover_point
			has_goal = not near
			_maybe_vent()
			if los and seen and state_time > 1.0 and cover_phase == "hide" and phase_t < float(rc.get("hide_time", 1.2)) - 0.4:
				# Cover is compromised: they can see us.
				if crippled:
					_start_retreat()
				else:
					_set_state("engage")
				return
			if phase_t <= 0.0 and not _venting():
				if peeks_left <= 0 and not crippled:
					_set_state("engage")
					return
				cover_phase = "peek"
				phase_t = float(rc.get("peek_time", 1.6)) + 1.5
				peeks_left -= 1
		"peek":
			if los:
				has_goal = false
				phase_t = minf(phase_t, float(rc.get("peek_time", 1.6)))
			else:
				goal = peek_point
				has_goal = true
			if phase_t <= 0.0:
				cover_phase = "hide"
				phase_t = float(rc.get("hide_time", 1.2))


func _maybe_vent() -> void:
	if body.heat >= AIConfig.num("heat", "vent_at", 60.0) and body.has_method("vent"):
		if not _venting():
			body.call("vent")


func _venting() -> bool:
	return body.has_method("is_venting") and bool(body.call("is_venting"))


func _start_retreat() -> void:
	_set_state("retreat")
	_release_token()
	cover_phase = "move"
	phase_t = 0.0
	cover_cd = 0.0
	_find_retreat_point()


func _find_retreat_point() -> bool:
	if not _target_ok() or legs_out():
		cover_point = body.global_position
		return false
	var d := director()
	var res: Dictionary = {"ok": false}
	var rt := AIConfig.section("retreat")
	var cv := AIConfig.section("cover")
	if d == null or d.take_cover_budget():
		cover_cd = float(cv.get("search_cooldown", 1.0))
		res = Cover.find(body, body.target.chest_point(), body.global_position,
				float(rt.get("min_r", 5.0)), float(rt.get("max_r", 18.0)), int(cv.get("samples", 12)) + 4, true, 0.0, cv)
	if res["ok"]:
		_set_cover(res)
		goal = _cover_goal()
		has_goal = true
		return true
	# No cover found: run straight away from the threat and keep looking.
	var away := body.global_position - body.target.global_position
	away.y = 0.0
	cover_point = body.global_position + away.normalized() * 10.0
	has_via = false
	goal = cover_point
	has_goal = true
	cover_phase = "flee"
	return false


func _think_retreat(dt: float, _dist: float) -> void:
	speed_mult = float(rc.get("speed_mult", 1.0)) * 1.1
	lateral = 0.0
	zigzag = 0.0
	var near := _at_cover()
	if cover_phase == "flee" and cover_cd <= 0.0:
		if _find_retreat_point():
			cover_phase = "move"
	elif cover_phase == "move" and not near:
		goal = _cover_goal()
	if cover_phase == "move" and near:
		cover_phase = "hide"
		phase_t = AIConfig.num("retreat", "cool_time", 4.0)
	if cover_phase == "move" and los and seen and cover_cd <= 0.0 and not has_via and Cover.visible_from(body, body.target.chest_point(), cover_point):
		_find_retreat_point()   # spot got exposed on the way
	if cover_phase == "hide":
		# Keep tucking in toward the exact spot while the target can still see us.
		has_goal = not near or los
		_maybe_vent()
		phase_t -= dt
		if los and seen and cover_cd <= 0.0:
			_find_retreat_point()
			cover_phase = "move"
		elif phase_t <= 0.0 and not unarmed:
			# Cooled off: fight cautiously from this spot.
			peek_point = cover_point + (last_known - cover_point).normalized() * 3.0
			cover_phase = "hide"
			phase_t = float(rc.get("hide_time", 1.2))
			peeks_left = 99
			_set_state("take_cover")


func _think_flank(dist: float) -> void:
	var sq := AIConfig.section("squad")
	var tgt := body.target
	speed_mult = float(rc.get("speed_mult", 1.0)) * 1.1
	zigzag = 0.0
	lateral = 0.0
	var r := float(sq.get("flank_radius", 8.0))
	if not _has_ranged():
		r = 1.8
	var back := tgt.global_transform.basis.z
	back.y = 0.0
	back = back.normalized()
	var rel := body.global_position - tgt.global_position
	rel.y = 0.0
	var my_ang := atan2(rel.x, rel.z)
	var back_ang := atan2(back.x, back.z)
	var diff := wrapf(back_ang - my_ang, -PI, PI)
	var step := deg_to_rad(float(sq.get("flank_step_deg", 55.0)))
	var wp_ang := my_ang + clampf(diff, -step, step)
	var radius := clampf(minf(rel.length(), r + 4.0), r, r + 4.0)
	goal = tgt.global_position + Vector3(sin(wp_ang), 0, cos(wp_ang)) * radius
	goal.y = body.global_position.y
	has_goal = true
	if absf(rad_to_deg(diff)) < float(sq.get("flank_behind_deg", 40.0)) and absf(dist - r) < 2.0:
		has_goal = false   # in position behind: hold and shoot the core
	if not Cover.clear_path(body, body.global_position, goal):
		# Swing wider around obstacles.
		goal = tgt.global_position + Vector3(sin(wp_ang), 0, cos(wp_ang)) * (radius + 5.0)


# ------------------------------------------------------- C70 support roles
func _role_ability_id() -> String:
	return String(rc.get("ability", ""))


func _role_ability() -> CoreAbility:
	var id := _role_ability_id()
	if id == "" or not AbilityDB.exists(id):
		return null
	var a := CoreAbility.of(body)
	if a == null:
		a = CoreAbility.attach(body, id, float(rc.get("ability_power", 1.0)))
	a.cooldown_mult = float(rc.get("ability_cooldown_mult", 1.0))
	return a


func _role_ability_ready() -> bool:
	var a := _role_ability()
	return a != null and a.is_ready(_role_ability_id()) and not a.active.has(_role_ability_id())


## Medic: the most hurt aware ally (or itself) in assist range that Mend
## Field can still repair, else null.
func _hurt_ally() -> Robot:
	var reach := float(rc.get("assist_range", 26.0))
	var below := float(rc.get("heal_below", 0.8))
	var best: Robot = null
	var best_r := below
	for n in body.get_tree().get_nodes_in_group("enemies"):
		var o := n as EnemyRobot
		if o == null or o.dead or o.team != body.team or not o.is_inside_tree():
			continue
		if o != body and (o.brain == null or not o.brain.is_aware()):
			continue
		if o.global_position.distance_to(body.global_position) > reach:
			continue
		# Mend Field only repairs intact parts (most_damaged_slot skips
		# destroyed ones), so a bot whose only damage is lost parts is skipped.
		if GadgetEffects.most_damaged_slot(o) == "":
			continue
		var r := AbilityAI.hp_ratio(o)
		if r < best_r:
			best_r = r
			best = o
	return best


## Medic: walk to the most hurt ally and drop a Mend Field on it. Returns
## true while it is busy doing that (the normal engage logic is skipped).
func _think_medic() -> bool:
	if not _role_ability_ready():
		return false
	var ally := _hurt_ally()
	if ally == null:
		return false
	lateral = 0.0
	zigzag = 0.0
	var d := Vector2(ally.global_position.x - body.global_position.x, ally.global_position.z - body.global_position.z).length()
	if ally == body or d <= float(rc.get("cast_dist", 3.0)):
		has_goal = false
		if _role_ability().try_use(_role_ability_id()):
			mends_cast += 1
		return true
	goal = ally.global_position
	has_goal = true
	speed_mult = float(rc.get("speed_mult", 1.0)) * 1.15
	return true


## Shieldbearer: the aware squadmate to stand in front of (ranged first,
## then nearest). Re-picked about once a second.
func _pick_ward() -> EnemyRobot:
	_ward_t -= think_dt
	if ward != null and is_instance_valid(ward) and not ward.dead and _ward_t > 0.0:
		return ward
	_ward_t = 1.0
	ward = null
	var reach := float(rc.get("guard_range", 16.0))
	var best_score := INF
	for n in body.get_tree().get_nodes_in_group("enemies"):
		var o := n as EnemyRobot
		if o == null or o == body or o.dead or o.team != body.team or o.brain == null:
			continue
		if o.brain.role == "shieldbearer" or not o.brain.is_aware():
			continue
		var d := o.global_position.distance_to(body.global_position)
		if d > reach:
			continue
		var score: float = d - (8.0 if o.brain._has_ranged() else 0.0)
		if score < best_score:
			best_score = score
			ward = o
	return ward


## Shieldbearer: hold a spot between the ward and the target, facing the
## target, and raise the Bulwark when the target has a line on us.
func _think_guard(dist: float) -> bool:
	if los and seen and dist < float(rc.get("shield_range", 45.0)) and _role_ability_ready():
		if _role_ability().try_use(_role_ability_id()):
			shields_raised += 1
	var w := _pick_ward()
	if w == null:
		return false
	var tpos := body.target.global_position if seen else last_known
	var dir := tpos - w.global_position
	dir.y = 0.0
	if dir.length() < 0.1:
		return false
	goal = w.global_position + dir.normalized() * float(rc.get("guard_dist", 2.8))
	goal.y = body.global_position.y
	has_goal = Vector2(goal.x - body.global_position.x, goal.z - body.global_position.z).length() > 0.7
	speed_mult = float(rc.get("speed_mult", 1.0)) * 1.15
	lateral = 0.0
	zigzag = 0.0
	return true


# ------------------------------------------------------------- aim targeting
func _retarget(dt: float) -> void:
	retarget_t -= dt
	if retarget_t > 0.0:
		return
	var aim := AIConfig.section("aim")
	retarget_t = float(aim.get("retarget_time", 1.6)) * randf_range(0.7, 1.3)
	var tgt := body.target
	var opts: Array[String] = []
	for slot in tgt.parts:
		if not tgt.parts[slot]["destroyed"] and tgt.pivots.has(slot) and (tgt.pivots[slot] as Node3D).visible:
			opts.append(String(slot))
	if opts.is_empty():
		aim_slot = "chassis"
		return
	var behind := _behind_target()
	if behind and opts.has("core"):
		var ch := float(aim.get("flanker_core_chance", 0.9)) if is_flanker else float(aim.get("core_when_behind_chance", 0.6))
		if randf() < ch:
			aim_slot = "core"
			return
	if not behind:
		opts.erase("core")
	if opts.is_empty():
		aim_slot = "chassis"
		return
	if randf() < float(aim.get("weakest_part_chance", 0.25)):
		var best := ""
		var best_r := INF
		for slot in opts:
			var p: Dictionary = tgt.parts[slot]
			var r := float(p["hp"]) / maxf(1.0, float(p["max_hp"]))
			if r < best_r and _part_exposed(slot):
				best_r = r
				best = slot
		if best != "":
			aim_slot = best
			return
	aim_slot = "chassis" if randf() < 0.5 and opts.has("chassis") else opts[randi() % opts.size()]


func _behind_target() -> bool:
	var tgt := body.target
	var back := tgt.global_transform.basis.z
	var rel := body.global_position - tgt.global_position
	rel.y = 0.0
	back.y = 0.0
	if rel.length() < 0.01:
		return false
	return back.normalized().dot(rel.normalized()) > AIConfig.num("aim", "behind_dot", 0.35)


func _part_exposed(slot: String) -> bool:
	var pv: Node3D = body.target.pivots.get(slot)
	if pv == null:
		return false
	var q := PhysicsRayQueryParameters3D.create(body.chest_point(), pv.global_position, 1, body.exclude_rids)
	return body.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


# ------------------------------------------------------------------ tokens
func _wants_to_shoot() -> bool:
	if not _target_ok() or not _has_ranged() or reaction > 0.0:
		return false
	if body.state == "retreat" or (body.state == "take_cover" and cover_phase != "peek"):
		return false
	if los:
		return true
	return role == "trooper" and since_seen < float(rc.get("suppress_time", 1.5))


func _update_token() -> void:
	var d := director()
	if d == null:
		return
	if _wants_to_shoot():
		token_held = d.request_token(self, body.target) or bool(aggro.get("ignore_shoot_token", false))
	else:
		_release_token()


func _release_token() -> void:
	if token_held:
		var d := director()
		if d:
			d.release_token(self, body.target)
	token_held = false


# ------------------------------------------------------------------- combat
func _combat_tick(delta: float) -> void:
	if not is_aware() or not _target_ok():
		_cancel_telegraph()
		return
	var tgt := body.target
	steady = steady + delta if los else 0.0
	if not body.can_act() or reaction > 0.0:
		return
	var dist := body.global_position.distance_to(tgt.global_position)
	var to_t := tgt.global_position - body.global_position
	to_t.y = 0.0
	var fwd := -body.global_transform.basis.z
	fwd.y = 0.0
	var facing := to_t.length() < 0.5 or rad_to_deg(fwd.angle_to(to_t)) <= AIConfig.num("aim", "face_tolerance_deg", 70.0)
	var tel := AIConfig.section("telegraph")
	var cap := AIConfig.num("heat", "fire_cap", 85.0)
	for slot in WEAPON_SLOTS:
		if not body.has_weapon(slot):
			continue
		var w := body.weapon_data(slot)
		var melee := String(w.get("kind", "ranged")) == "melee"
		var reach := float(w.get("range", 30)) + (1.5 if melee else 0.0)
		var in_range := dist <= reach * (1.0 if melee else 0.92)
		var suppress := false
		if not melee:
			if not los:
				suppress = role == "trooper" and token_held and since_seen < float(rc.get("suppress_time", 1.5)) and lkp_valid
				if not suppress:
					_cancel_slot(slot)
					continue
			if not token_held or (role == "trooper" and not burst_on and telegraph_slot != slot):
				_cancel_slot(slot)
				continue
		if body.state == "retreat" or (body.state == "take_cover" and cover_phase != "peek" and not melee):
			_cancel_slot(slot)
			continue
		if not facing or not in_range:
			if not (melee and charging.get(slot, false)):
				_cancel_slot(slot)
				continue
		if body.heat + body.heat_pct(float(w.get("heat", 0))) > cap and not charging.get(slot, false):
			continue
		var err := _aim_error()
		var aim := _aim_point(w, dist)
		if suppress:
			aim = last_known + Vector3(0, tgt.chest_height, 0)
			err += AIConfig.num("aim", "suppress_error_deg", 5.0)
		if melee:
			_melee(slot, w, aim, dist, reach)
			continue
		if charge_known.get(slot, false) and body.has_method("get_charge"):
			# Ranged charge weapon: hold (laser shows) then release.
			charging[slot] = true
			body.fire_weapon(slot, aim, err)
			_show_laser(slot, aim)
			if float(body.call("get_charge", slot)) >= float(tel.get("charge_release", 0.95)):
				body.release_weapon(slot, aim)
				charging[slot] = false
				_hide_laser()
			continue
		if _needs_telegraph(w):
			if not body.weapon_ready(slot):
				continue
			if telegraph_slot != slot:
				if telegraph_slot != "":
					continue
				telegraph_slot = slot
				telegraph_t = 0.0
				telegraphs_started += 1
			telegraph_t += delta
			var t_total := float(tel.get("time", 0.6))
			if telegraph_t < t_total - float(tel.get("aim_lock", 0.2)):
				telegraph_aim = aim
			_show_laser(slot, telegraph_aim)
			if telegraph_t >= t_total:
				body.fire_weapon(slot, telegraph_aim, err)
				_cancel_telegraph()
			continue
		body.fire_weapon(slot, aim, err)
		_learn_charge(slot, aim)


func _melee(slot: String, _w: Dictionary, aim: Vector3, dist: float, reach: float) -> void:
	var tel := AIConfig.section("telegraph")
	if charge_known.get(slot, false) and body.has_method("get_charge"):
		var lead := float(tel.get("charge_lead", 3.0))
		if dist <= reach + lead or charging.get(slot, false):
			charging[slot] = true
			body.fire_weapon(slot, aim)
			var c := float(body.call("get_charge", slot))
			if dist <= reach and c >= float(tel.get("melee_charge_release", 0.5)):
				body.release_weapon(slot, aim)
				charging[slot] = false
		return
	if dist <= reach:
		body.fire_weapon(slot, aim)
		_learn_charge(slot, aim)


## After a tap, a weapon that reports charge > 0 is a charge weapon.
func _learn_charge(slot: String, _aim: Vector3) -> void:
	if not charge_known.get(slot, false) and body.has_method("get_charge"):
		if float(body.call("get_charge", slot)) > 0.0:
			charge_known[slot] = true
			charging[slot] = true


func _cancel_slot(slot: String) -> void:
	if charging.get(slot, false):
		if _target_ok():
			body.release_weapon(slot, _aim_point(body.weapon_data(slot), 10.0))
		charging[slot] = false
		_hide_laser()
	if telegraph_slot == slot:
		_cancel_telegraph()


func _needs_telegraph(w: Dictionary) -> bool:
	var tel := AIConfig.section("telegraph")
	if (tel.get("models", []) as Array).has(String(w.get("model", ""))):
		return true
	return float(w.get("damage", 0)) >= float(tel.get("min_damage", 30.0)) and String(w.get("kind", "ranged")) != "melee"


func _cancel_telegraph() -> void:
	telegraph_slot = ""
	telegraph_t = 0.0
	_hide_laser()


func _aim_error() -> float:
	var aim := AIConfig.section("aim")
	var steady_frac := clampf(steady / maxf(0.1, float(aim.get("steady_time", 1.5))), 0.0, 1.0)
	var mult := lerpf(1.0, float(aim.get("steady_mult", 0.45)), steady_frac)
	var hv := Vector2(body.velocity.x, body.velocity.z).length()
	if hv > float(aim.get("moving_speed", 1.5)):
		mult *= float(aim.get("moving_mult", 1.6))
	return body.aim_error_deg * mult + hit_spike


func _aim_point(w: Dictionary, dist: float) -> Vector3:
	var tgt := body.target
	var aim: Vector3 = tgt.chest_point()
	var pv: Node3D = tgt.pivots.get(aim_slot)
	if pv and pv.visible and is_instance_valid(pv):
		aim = pv.global_position
	var spd := AIConfig.projectile_speed(w)
	if spd > 0.0:
		var tv := tgt.velocity
		tv.y = 0.0
		aim += tv * (dist / spd)
	return aim


# -------------------------------------------------------------------- motor
func _think_steering() -> void:
	# Obstacle feeler toward the goal; caches an avoidance angle.
	avoid_angle = 0.0
	sep = Vector3.ZERO
	if has_goal:
		var to_g := LevelFeatures.waypoint(body.global_position, goal) - body.global_position  # 12-18: ramps
		to_g.y = 0.0
		var dist := to_g.length()
		if dist > 0.5:
			var dir := to_g / dist
			var probe := minf(dist, 2.5)
			if not Cover.clear_path(body, body.global_position, body.global_position + dir * probe):
				for a in [40.0, -40.0, 80.0, -80.0, 125.0, -125.0]:
					var d2 := dir.rotated(Vector3.UP, deg_to_rad(a))
					if Cover.clear_path(body, body.global_position, body.global_position + d2 * 2.0):
						avoid_angle = deg_to_rad(a)
						break
	var sep_r := AIConfig.num("squad", "separation", 2.2)
	for b in squad.get("members", []):
		if b == self or not is_instance_valid(b.body) or b.body.dead:
			continue
		var off: Vector3 = body.global_position - b.body.global_position
		off.y = 0.0
		var l := off.length()
		if l < sep_r and l > 0.01:
			sep += off / l * (1.0 - l / sep_r)


func _motor(delta: float) -> void:
	var move := Vector3.ZERO
	var face := Vector3.ZERO
	var pos := body.global_position
	var aware := is_aware() and _target_ok()
	if has_goal:
		var to_g := LevelFeatures.waypoint(pos, goal) - pos  # 12-18: route via hangar / storey ramps
		to_g.y = 0.0
		if to_g.length() > 0.6:
			move = to_g.normalized().rotated(Vector3.UP, avoid_angle)
	if aware:
		var tpos := body.target.global_position if los else last_known
		var to_t := tpos - pos
		to_t.y = 0.0
		if to_t.length() > 0.1:
			var fwd := to_t.normalized()
			var side := fwd.cross(Vector3.UP)
			move += side * lateral
			if zigzag > 0.0:
				move += side * sin(clock * TAU / _k_zig_period) * zigzag
			# Face the threat when it is visible or recently seen, else the path.
			if los or since_seen < 1.0 or move.length() < 0.1 or body.state in ["take_cover", "flank"]:
				face = fwd
	if face == Vector3.ZERO and move.length() > 0.1:
		face = move.normalized()
	elif face == Vector3.ZERO and body.state in ["investigate", "search"] and pause_t <= 0.0:
		var to_i := (investigate_pos if body.state == "investigate" else search_center) - pos
		to_i.y = 0.0
		if to_i.length() > 0.5:
			face = to_i.normalized()
	move += sep
	var spd := body.move_speed() * speed_mult
	if legs_out() or not body.can_act():
		move = Vector3.ZERO   # turret mode: rotate and shoot only
	if move.length() > 1.0:
		move = move.normalized()
	var acc := clampf(_k_accel * delta, 0.0, 1.0)
	body.velocity.x = lerpf(body.velocity.x, move.x * spd, acc)
	body.velocity.z = lerpf(body.velocity.z, move.z * spd, acc)
	body.move_and_slide()
	if face.length() > 0.1 and body.can_act():
		var tr := clampf(_k_turn * delta, 0.0, 1.0)
		body.rotation.y = lerp_angle(body.rotation.y, atan2(-face.x, -face.z), tr)
	# Stuck detection: wanted to move but barely did.
	if move.length() > 0.5 and Vector2(body.velocity.x, body.velocity.z).length() < 0.4:
		stuck_t += delta
		if stuck_t > _k_stuck:
			stuck_t = 0.0
			strafe_dir = -strafe_dir
			if body.state == "patrol":
				has_goal = false
			elif body.state in ["search", "investigate"]:
				goal = pos + Vector3(randf_range(-4, 4), 0, randf_range(-4, 4))
			else:
				avoid_angle += deg_to_rad(90.0 * strafe_dir)
	else:
		stuck_t = maxf(0.0, stuck_t - delta)


# ------------------------------------------------------------------ visuals
func _build_visuals() -> void:
	indicator = Label3D.new()
	indicator.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	indicator.no_depth_test = true
	indicator.pixel_size = 0.012
	indicator.font_size = 64
	indicator.outline_size = 12
	indicator.position = Vector3(0, body.chest_height + 2.5, 0)  # C70: role glyph sits below it
	indicator.visible = false
	body.add_child(indicator)
	RaidLabel.attach(indicator)  # raid text never swells up close
	_refresh_glyph()
	if DEBUG_AI:
		debug_label = Label3D.new()
		debug_label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		debug_label.pixel_size = 0.006
		debug_label.font_size = 36
		debug_label.outline_size = 6
		debug_label.modulate = Color(0.6, 1.0, 0.6)
		debug_label.position = Vector3(0, body.chest_height + 3.0, 0)
		body.add_child(debug_label)


func _update_visuals() -> void:
	if indicator == null or body.dead:
		return
	var key := ""
	if is_aware() and (alert_flash > 0.0 or los):
		key = "!"
	elif not is_aware() and (suspicion > 0.1 or body.state in ["investigate", "search"]):
		key = "?%d" % int(suspicion * 4.0)
	if key != _indicator_key:
		_indicator_key = key
		indicator.visible = key != ""
		if key == "!":
			indicator.text = "!"
			indicator.modulate = Color(1.0, 0.25, 0.2)
		elif key != "":
			indicator.text = "?"
			indicator.modulate = Color(1.0, 0.85, 0.2, clampf(0.4 + suspicion, 0.4, 1.0))
	if debug_label:
		debug_label.text = "%s | %s%s\nsus %.2f tok %s %s" % [role, body.state, ("/" + cover_phase) if body.state in ["take_cover", "retreat"] else "",
				suspicion, "Y" if token_held else "-", "FLANK" if is_flanker else ""]


func _show_laser(slot: String, aim: Vector3) -> void:
	var m: Node3D = body.muzzles.get(slot)
	var from: Vector3 = m.global_position if m else body.chest_point()
	if laser == null:
		laser = MeshInstance3D.new()
		laser.top_level = true
		var mesh := BoxMesh.new()
		mesh.size = Vector3(0.035, 0.035, 1.0)
		laser.mesh = mesh
		var mat := StandardMaterial3D.new()
		mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		mat.albedo_color = Color(1.0, 0.1, 0.05, 0.75)
		mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		mat.emission_enabled = true
		mat.emission = Color(1.0, 0.15, 0.05)
		mat.emission_energy_multiplier = 3.0
		laser.material_override = mat
		laser.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		body.add_child(laser)
	var to := aim
	var q := PhysicsRayQueryParameters3D.create(from, from + (aim - from).normalized() * 120.0, 1 | 4, body.exclude_rids)
	q.collide_with_areas = true
	var hit := body.get_world_3d().direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		to = hit["position"]
	var length := maxf(0.05, from.distance_to(to))
	laser.visible = true
	laser.global_position = (from + to) * 0.5
	if length > 0.06 and absf((to - from).normalized().dot(Vector3.UP)) < 0.99:
		laser.look_at(to, Vector3.UP)
	laser.scale = Vector3(1.0 + 0.6 * sin(clock * 40.0), 1.0, length)


func _hide_laser() -> void:
	if laser:
		laser.visible = false
