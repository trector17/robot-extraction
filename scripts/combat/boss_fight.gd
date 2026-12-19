class_name BossFight
extends Node
## Boss behaviour layer (C32). A child node named "BossFight" that
## EnemyDirector adds to every map-roster boss with one line
## (BossFight.attach). Every boss gets engagement tracking for the HUD boss
## bar (scripts/ui/boss_bar.gd). Bosses whose roster entry names a
## "signature" (the Vault Warden: "lockdown_slam") also get:
##
##   Phases, driven by part loss (Robot.part_destroyed) and plating damage:
##     guard     - opening phase
##     enraged   - lost a weapon arm: permanent overclock (moves and fires
##                 faster, red-violet aura), slams come quicker
##     anchored  - lost its treads: AIBrain already roots it (turret mode);
##                 the slam gets wider and quicker to make up for it
##     exposed   - chassis plating under 50%: the core shielding is cracked,
##                 it smokes and is forced to vent every few seconds (venting
##                 bots take extra damage, CombatStatus.incoming_mult)
##   Signature move "Lockdown Slam": the boss plants itself and glows, an
##   alarm sounds, and a red ground marker locks onto where the target
##   stands and fills over ~1.1 s. Then a beam strikes the marker: big
##   kinetic hit, knockback and stagger to everything hostile inside it.
##   Step out of the circle in time and it misses.
##
## No adds spawn at phase changes: enemy density stays as it was.

signal phase_changed(phase: String)
signal slam_started(pos: Vector3)
signal slam_landed(pos: Vector3, hits: int)

const NODE_NAME := "BossFight"
const SLAM_WINDUP := 1.1        # seconds of warning
const SLAM_RADIUS := 4.5        # m, base marker radius
const SLAM_RANGE := 28.0        # m, max distance to the target to start a slam
const SLAM_DAMAGE := 30.0       # chassis hit at the centre (x damage_mult)
const SLAM_LEG_DAMAGE := 16.0   # treads/legs hit at the centre
const SLAM_IMPULSE := 22.0
const SLAM_FIRST := 3.5         # seconds after engaging before the first slam
const COOLDOWN := {"guard": 9.0, "enraged": 6.0, "anchored": 6.5, "exposed": 7.0}
const EXPOSED_BELOW := 0.5      # chassis hp ratio that cracks the core shielding
const VENT_EVERY := 9.0
const VENT_STUN := 1.4          # s the boss stands still while it vents
const ENGAGE_RANGE := 90.0
const HIT_MEMORY := 15.0        # s a player hit keeps the bar up
const PHASE_NAMES := {"guard": "GUARDING", "enraged": "ENRAGED", "anchored": "ANCHORED", "exposed": "CORE EXPOSED"}
const C_SLAM := Color(1.0, 0.28, 0.12)
const C_CORE := Color(1.0, 0.75, 0.25)

var robot: Robot
var signature: String = ""
var phase: String = "guard"
var phases_seen: Array[String] = ["guard"]
var slam_cd: float = SLAM_FIRST
var windup: float = 0.0          # > 0 while the slam is winding up
var slam_target: Vector3 = Vector3.ZERO
var slam_radius: float = SLAM_RADIUS   # current phase's radius (next slam)
var active_radius: float = SLAM_RADIUS # radius the in-flight slam telegraphed
var slams: int = 0
var last_slam_hits: int = 0
var vents: int = 0
var phase_flash: float = 0.0     # HUD: seconds of "new phase" flash left
var _hit_t: float = 0.0
var _vent_t: float = VENT_EVERY
var _marker: Node3D
var _fill: MeshInstance3D
var _edge: MeshInstance3D
var _glow: Node3D
var _aura: Node3D
var _smoke: Node3D


static func attach(r: Robot, p_signature: String = "") -> BossFight:
	var existing := of(r)
	if existing != null:
		return existing
	var b := BossFight.new()
	b.name = NODE_NAME
	b.robot = r
	b.signature = p_signature
	r.add_child(b)
	return b


static func of(r: Object) -> BossFight:
	var n := r as Node
	if n == null or not is_instance_valid(n):
		return null
	return n.get_node_or_null(NODE_NAME) as BossFight


func _ready() -> void:
	if robot == null:
		robot = get_parent() as Robot
	robot.part_destroyed.connect(_on_part_destroyed)
	robot.damaged.connect(_on_damaged)
	robot.died.connect(func(_r: Robot) -> void: _cancel_slam())


func has_signature() -> bool:
	return signature != ""


func phase_name() -> String:
	return String(PHASE_NAMES.get(phase, phase.to_upper()))


func winding_up() -> bool:
	return windup > 0.0


func _target() -> Robot:
	var t: Variant = robot.get("target")
	var tr := t as Robot
	if tr == null or not is_instance_valid(tr) or tr.dead or not tr.is_inside_tree():
		return null
	return tr


## True while the boss is fighting: aware of its target (AIBrain) or hit by
## the player recently, and not too far away. Drives the HUD boss bar.
func engaged() -> bool:
	if robot == null or not is_instance_valid(robot) or robot.dead or not robot.is_inside_tree():
		return false
	if _hit_t > 0.0 or windup > 0.0:
		return true
	var tgt := _target()
	if tgt == null or robot.global_position.distance_to(tgt.global_position) > ENGAGE_RANGE:
		return false
	var b: Variant = robot.get("brain")
	if b is Object and (b as Object).has_method("is_aware"):
		return bool((b as Object).call("is_aware"))
	return String(robot.get("state")) in ["engage", "flee"]


## Total health over every part (destroyed parts count as 0).
func hp_ratio() -> float:
	return AbilityAI.hp_ratio(robot)


func _on_damaged(slot: String, attacker: Robot) -> void:
	if attacker is PlayerRobot:
		_hit_t = HIT_MEMORY
	if has_signature() and slot == "chassis" and not phases_seen.has("exposed") and robot.parts.has("chassis"):
		var c: Dictionary = robot.parts["chassis"]
		if float(c["hp"]) > 0.0 and float(c["hp"]) / maxf(1.0, float(c["max_hp"])) < EXPOSED_BELOW:
			_enter("exposed")


func _on_part_destroyed(slot: String, _intact: bool) -> void:
	if not has_signature() or robot.dead:
		return
	if slot == "weapon_l" or slot == "weapon_r":
		_enter("enraged")
	elif slot == "legs":
		_enter("anchored")


func _enter(p: String) -> void:
	if phases_seen.has(p) or robot.dead:
		return
	phases_seen.append(p)
	phase = p
	phase_flash = 2.5
	slam_cd = minf(slam_cd, float(COOLDOWN.get(p, 8.0)) * 0.5)
	var parent := robot.get_parent()
	match p:
		"enraged":
			# Permanent overclock. Bosses never use the Overclock ability
			# (data/abilities.json ai profile), so nothing clears these.
			robot.set_meta(CoreAbility.META_SPEED, 1.25)
			robot.set_meta(CoreAbility.META_FIRE, 1.4)
			_aura = AbilityFx.overclock_aura(robot, 3600.0)
			AbilityFx.sound(robot, "laser", -2.0, 0.5)
			_say("%s is ENRAGED: faster, angrier, slams more often." % robot.display_name)
		"anchored":
			slam_radius = SLAM_RADIUS * 1.3
			VfxKit.puffs(parent, robot.global_position + Vector3(0, 0.2, 0), 14, 1.2, VfxKit.dust_ramp(Color(0.55, 0.5, 0.42)), 4.0, 1.4, 0.4)
			AbilityFx.sound(robot, "thud", 0.0, 0.6)
			_say("%s ANCHORS itself: no more walking, wider slams." % robot.display_name)
		"exposed":
			_smoke = WorldFx.smoke_trail(robot, Vector3(0, robot.chest_height, 0), 3600.0, 1.6)
			VfxKit.flash_quad(parent, robot.chest_point(), C_CORE, 3.5, 0.5)
			_vent_t = 2.0
			AbilityFx.sound(robot, "alarm", -4.0, 0.7)
			_say("%s core shielding CRACKED: it has to vent. Hit it while it steams." % robot.display_name)
	phase_changed.emit(p)


func _say(text: String) -> void:
	if is_inside_tree():
		get_tree().call_group("yard", "log_msg", text)


# ------------------------------------------------------------------ frame
func _physics_process(delta: float) -> void:
	_hit_t = maxf(0.0, _hit_t - delta)
	phase_flash = maxf(0.0, phase_flash - delta)
	if robot == null or not is_instance_valid(robot) or robot.dead or not has_signature():
		return
	if phases_seen.has("exposed") and windup <= 0.0:
		_vent_t -= delta
		if _vent_t <= 0.0:
			_vent_t = VENT_EVERY
			force_vent()
	if windup > 0.0:
		windup -= delta
		# Planted: no moving, turning or shooting while it winds up.
		robot.stagger_timer = maxf(robot.stagger_timer, minf(windup, 0.2) + 0.05)
		_face(slam_target)
		_update_marker()
		if windup <= 0.0:
			_land()
		return
	if not engaged():
		return
	slam_cd -= delta
	if slam_cd > 0.0:
		return
	var tgt := _target()
	if tgt == null or not robot.can_act():
		return
	if robot.global_position.distance_to(tgt.global_position) > SLAM_RANGE:
		return
	var eb := robot as EnemyRobot
	if eb != null and not eb.has_line_of_sight():
		return
	start_slam(tgt.global_position)


## Exposed phase: the cracked core makes it stop and vent (stunned for
## VENT_STUN s, steaming, taking the venting damage bonus).
func force_vent() -> bool:
	robot.heat = maxf(robot.heat, 30.0)
	if not robot.vent():
		return false
	robot.stagger_timer = maxf(robot.stagger_timer, VENT_STUN)
	var parent := robot.get_parent()
	VfxKit.puffs(parent, robot.chest_point(), 18, 1.4, VfxKit.dust_ramp(Color(0.9, 0.92, 0.95)), 3.0, 1.2, 2.5)
	VfxKit.flash_quad(parent, robot.chest_point(), C_CORE, 2.6, 0.4)
	AbilityFx.sound(robot, "flame", -6.0, 0.5)
	vents += 1
	return true


## Starts the Lockdown Slam aimed at `pos` (tests call this directly).
func start_slam(pos: Vector3) -> void:
	if robot.dead or windup > 0.0:
		return
	slam_target = Vector3(pos.x, robot.global_position.y - 0.3, pos.z)
	var space := robot.get_world_3d().direct_space_state
	var q := PhysicsRayQueryParameters3D.create(pos + Vector3(0, 3, 0), pos + Vector3(0, -6, 0), 1, robot.exclude_rids)
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		slam_target.y = (hit["position"] as Vector3).y
	windup = SLAM_WINDUP
	# Snapshot: the slam resolves with the radius its marker shows, even if a
	# phase change (ANCHORED) widens slam_radius mid-wind-up.
	active_radius = slam_radius
	slam_cd = float(COOLDOWN.get(phase, 8.0))
	_build_marker()
	_build_glow()
	AbilityFx.sound(robot, "alarm", 2.0, 0.55)
	GadgetFx.sound(get_tree(), "alarm", slam_target + Vector3(0, 1, 0), -2.0, 0.8)
	slam_started.emit(slam_target)


func _face(pos: Vector3) -> void:
	var to := pos - robot.global_position
	to.y = 0.0
	if to.length() > 0.2:
		robot.rotation.y = lerp_angle(robot.rotation.y, atan2(-to.x, -to.z), 0.25)


func _land() -> void:
	windup = 0.0
	slams += 1
	var parent := robot.get_parent()
	var c := slam_target
	var hits := 0
	for n in get_tree().get_nodes_in_group(Robot.GROUP):
		var t := n as Robot
		if t == null or t == robot or t.dead or t.team == robot.team or t.untouchable or not t.is_inside_tree():
			continue
		var to := t.global_position - c
		to.y = 0.0
		var d := to.length()
		if d > active_radius:
			continue
		var fall := 1.0 - 0.4 * clampf(d / active_radius, 0.0, 1.0)
		var away := to.normalized() if d > 0.2 else (c - robot.global_position).normalized()
		away.y = 0.0
		t.apply_knockback(away.normalized() * SLAM_IMPULSE * fall + Vector3.UP * 4.0)
		t.stagger(0.6)
		t.take_hit("chassis", SLAM_DAMAGE * fall * robot.damage_mult, "kinetic", robot)
		if t.parts.has("legs") and not t.dead:
			t.take_hit("legs", SLAM_LEG_DAMAGE * fall * robot.damage_mult, "kinetic", robot)
		hits += 1
	last_slam_hits = hits
	_clear_telegraph()
	_impact_fx(parent, c)
	slam_landed.emit(c, hits)


func _cancel_slam() -> void:
	windup = 0.0
	_clear_telegraph()


func _exit_tree() -> void:
	_clear_telegraph()


# --------------------------------------------------------------------- fx
## Ground marker: dark scorched base disc, bright hazard rim, four chevron
## ticks, and a hot core disc that grows to the rim as the wind-up runs out.
func _build_marker() -> void:
	_clear_marker()
	var parent := robot.get_parent()
	if parent == null:
		return
	var root := Node3D.new()
	root.name = "BossSlamMarker"
	parent.add_child(root)
	root.global_position = slam_target + Vector3(0, 0.06, 0)
	root.scale = Vector3(active_radius, 1.0, active_radius)
	var base := MeshInstance3D.new()
	var cm := CylinderMesh.new()
	cm.top_radius = 1.0
	cm.bottom_radius = 1.0
	cm.height = 0.02
	cm.radial_segments = 48
	base.mesh = cm
	base.material_override = GadgetFx.glow_mat(Color(0.55, 0.05, 0.02, 0.5), 1.4)
	base.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	root.add_child(base)
	var rim := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.93
	tm.outer_radius = 1.0
	tm.rings = 48
	tm.ring_segments = 6
	rim.mesh = tm
	rim.material_override = GadgetFx.glow_mat(C_SLAM, 5.0)
	rim.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rim.position.y = 0.04
	root.add_child(rim)
	var tick_mat := GadgetFx.glow_mat(Color(1.0, 0.85, 0.3), 4.0)
	for i in 4:
		var tick := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = Vector3(0.05, 0.03, 0.22)
		tick.mesh = bm
		tick.material_override = tick_mat
		tick.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var a := TAU * i / 4.0 + PI * 0.25
		tick.position = Vector3(cos(a) * 0.78, 0.05, sin(a) * 0.78)
		tick.rotation.y = -a + PI * 0.5
		root.add_child(tick)
	_fill = MeshInstance3D.new()
	var pm := PlaneMesh.new()
	pm.size = Vector2(2.0, 2.0)
	_fill.mesh = pm
	_fill.material_override = VfxKit.additive_mat(Color(1.0, 0.4, 0.1, 1.0), VfxKit.soft_dot(), 5.0, BaseMaterial3D.BILLBOARD_DISABLED)
	(_fill.material_override as StandardMaterial3D).vertex_color_use_as_albedo = false
	_fill.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fill.position.y = 0.03
	_fill.scale = Vector3(0.1, 1.0, 0.1)
	root.add_child(_fill)
	# Countdown edge: a hot ring that grows out to the rim; impact when they meet.
	_edge = MeshInstance3D.new()
	var em := TorusMesh.new()
	em.inner_radius = 0.9
	em.outer_radius = 1.0
	em.rings = 40
	em.ring_segments = 4
	_edge.mesh = em
	_edge.material_override = GadgetFx.glow_mat(Color(1.0, 0.8, 0.35), 5.0)
	_edge.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_edge.position.y = 0.05
	_edge.scale = Vector3(0.1, 1.0, 0.1)
	root.add_child(_edge)
	_marker = root


func _update_marker() -> void:
	if _marker == null or not is_instance_valid(_marker):
		return
	var k := clampf(1.0 - windup / SLAM_WINDUP, 0.0, 1.0)
	if _fill and is_instance_valid(_fill):
		_fill.scale = Vector3(0.1 + 1.1 * k, 1.0, 0.1 + 1.1 * k)
	if _edge and is_instance_valid(_edge):
		_edge.scale = Vector3(0.08 + 0.92 * k, 1.0, 0.08 + 0.92 * k)
	var blink := 0.75 + 0.25 * sin(Time.get_ticks_msec() * (0.02 + 0.04 * k))
	for c in _marker.get_children():
		var mi := c as MeshInstance3D
		if mi and mi != _fill and mi != _edge and mi.material_override is StandardMaterial3D:
			(mi.material_override as StandardMaterial3D).emission_energy_multiplier = (2.0 + 4.0 * k) * blink
	if _glow and is_instance_valid(_glow):
		var l := _glow.get_node_or_null("Light") as OmniLight3D
		if l:
			l.light_energy = 1.0 + 5.0 * k
		var q := _glow.get_node_or_null("Core") as Node3D
		if q:
			q.scale = Vector3.ONE * (0.6 + 1.2 * k) * blink


## Wind-up glow on the boss: a growing chest flare, a light and crackle.
func _build_glow() -> void:
	_clear_glow()
	var g := Node3D.new()
	g.name = "BossSlamGlow"
	robot.add_child(g)
	g.position = Vector3(0, robot.chest_height + 0.9, 0)
	var l := OmniLight3D.new()
	l.name = "Light"
	l.light_color = C_SLAM
	l.light_energy = 1.0
	l.omni_range = 9.0
	g.add_child(l)
	var q := MeshInstance3D.new()
	q.name = "Core"
	var qm := QuadMesh.new()
	qm.size = Vector2(3.2, 3.2)
	q.mesh = qm
	var m := VfxKit.additive_mat(Color(1.0, 0.4, 0.15), VfxKit.soft_dot(), 6.0)
	m.vertex_color_use_as_albedo = false
	m.no_depth_test = true  # reads through its own plating
	m.render_priority = 2
	q.material_override = m
	q.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	g.add_child(q)
	GadgetFx.stun_crackle(robot, robot.chest_height, SLAM_WINDUP)
	_glow = g


func _impact_fx(parent: Node, c: Vector3) -> void:
	if parent == null or not parent.is_inside_tree():
		return
	var top := robot.chest_point() + Vector3(0, 0.8, 0)
	GadgetFx.bolt(parent, top, c + Vector3(0, 0.3, 0), Color(1.0, 0.6, 0.3), 0.35, 0.3, 0.16)
	GadgetFx.bolt(parent, c + Vector3(0, 14, 0), c + Vector3(0, 0.2, 0), Color(1.0, 0.85, 0.5), 0.3, 0.5, 0.2)
	AbilityFx.shock_wall(parent, c, C_SLAM, active_radius * 1.15, 0.45)
	GadgetFx.ring(parent, c, C_SLAM.lerp(Color.WHITE, 0.4), active_radius * 1.2, 0.45, 0.08)
	GadgetFx.ring(parent, c + Vector3(0, 0.2, 0), C_CORE, active_radius * 0.8, 0.6, 0.16)
	GadgetFx.flash(parent, c + Vector3(0, 1.5, 0), C_SLAM, 6.0, active_radius * 3.0, 0.4)
	VfxKit.flash_quad(parent, c + Vector3(0, 1.0, 0), Color(1.0, 0.7, 0.4), 5.0, 0.35)
	VfxKit.puffs(parent, c + Vector3(0, 0.2, 0), 16, 1.3, VfxKit.dust_ramp(Color(0.6, 0.55, 0.48)), active_radius * 0.9, 1.6, 0.3)
	VfxKit.debris(parent, c + Vector3(0, 0.3, 0), 14, Color(0.25, 0.22, 0.2), 9.0)
	VfxKit.scorch_mark(parent, c + Vector3(0, 0.5, 0), active_radius * 0.8)
	AbilityFx.sound(robot, "explosion", 2.0, 0.6)
	GadgetFx.sound(get_tree(), "thud", c + Vector3(0, 1, 0), 3.0, 0.55)
	var y := get_tree().get_first_node_in_group("yard")
	var pl := y.get("player") as PlayerRobot if y != null else null
	if pl != null and is_instance_valid(pl) and pl.pilot_cam != null and pl.pilot_cam.has_method("add_trauma"):
		var d := pl.global_position.distance_to(c)
		if d < 30.0:
			pl.pilot_cam.call("add_trauma", clampf(0.7 - d / 45.0, 0.15, 0.7))


func _clear_marker() -> void:
	if _marker != null and is_instance_valid(_marker):
		_marker.queue_free()
	_marker = null
	_fill = null
	_edge = null


func _clear_glow() -> void:
	if _glow != null and is_instance_valid(_glow):
		_glow.queue_free()
	_glow = null


func _clear_telegraph() -> void:
	_clear_marker()
	_clear_glow()
