class_name DashGuard
extends Node
## C72 (H17): active defence for the pilot's bot.
##
## DASH GRAZE: the first `graze.window` seconds of a boost dash are a graze
## window. Weapon hits from hostile bots (bullets, beams, cannon slugs,
## melee swings) pass through without damage, knockback or stagger. The
## first graze of each dash refunds heat and charges Overdrive, and the
## reticle flashes "GRAZE".
##
## MELEE GUARD: with an intact melee arm (saw, fist, club, blade ...),
## holding Guard (Ctrl; on a pad hold LT + RT together) raises a frontal
## guard field. It blocks a share of melee and kinetic hits from the front
## for heat, and slows the bot. A melee hit inside the first
## `guard.parry_window` seconds after raising it is PARRIED: no damage, the
## attacker is staggered (CombatStatus.stagger) and Overdrive charges.
## Arms don't fire while the guard is up.
##
## A child node of PlayerRobot named "DashGuard" (one-line attach in
## player_robot.gd). Shared code reads it through the static helpers, which
## only look at a meta flag, so bots without one pay nothing:
##   Robot.take_hit               DashGuard.intercept()    graze / block / parry
##   CombatStatus.stagger         DashGuard.immune()       no stagger mid-graze/parry
##   CombatStatus.apply_knockback DashGuard.immune()       no shove mid-graze/parry
##   PlayerRobot.move_speed       DashGuard.speed_mult()   guard slows you
##   PlayerRobot._fire_input_allowed  DashGuard.blocks_fire()
## Tuning: data/mechanics/controls.json "graze" and "guard".

## kind: "graze", "block" or "parry"; amount: damage negated.
signal defended(kind: String, amount: float)

const ControlsConfig := preload("res://scripts/input/controls_config.gd")
const NODE_NAME := "DashGuard"
const META := "dash_guard"
const ACTION := "guard"
const MELEE_BEHAVIOURS := ["grind", "charge", "combo"]
const COL_GUARD := Color(1.0, 0.72, 0.25)
const COL_PARRY := Color(0.55, 1.0, 1.0)
const COL_GRAZE := Color(0.6, 0.9, 1.0)
const FIELD_SHADER := """
shader_type spatial;
render_mode unshaded, blend_add, cull_disabled, depth_draw_never, shadows_disabled;
uniform vec4 tint : source_color = vec4(1.0, 0.72, 0.25, 1.0);
uniform float strength = 0.0;
uniform float flash = 0.0;
uniform float t = 0.0;
// Hex cell edge distance (0 at the edge).
float hex_edge(vec2 p) {
	vec2 r = vec2(1.0, 1.732);
	vec2 h = r * 0.5;
	vec2 a = mod(p, r) - h;
	vec2 b = mod(p - h, r) - h;
	vec2 g = dot(a, a) < dot(b, b) ? a : b;
	vec2 q = abs(g);
	return 0.5 - max(dot(q, normalize(vec2(1.0, 1.732))), q.x);
}
void fragment() {
	vec2 p = vec2(UV.x * 14.0, UV.y * 6.0);
	float e = hex_edge(p);
	float lines = 1.0 - smoothstep(0.0, 0.06, e);
	float scan = 0.5 + 0.5 * sin(UV.y * 40.0 - t * 9.0);
	float side = smoothstep(0.0, 0.12, UV.x) * smoothstep(1.0, 0.88, UV.x);
	float vert = smoothstep(0.0, 0.15, UV.y) * smoothstep(1.0, 0.8, UV.y);
	float rim = 1.0 - smoothstep(0.0, 0.04, UV.y);
	float a = (0.07 + lines * 0.55 + scan * 0.05) * side * vert + rim * 0.6 * side;
	vec3 c = mix(tint.rgb, vec3(1.0), flash * 0.6);
	ALBEDO = c * a * (strength + flash * 1.5);
}
"""

var robot: Robot
## Seconds of graze window left in the current dash.
var graze_left: float = 0.0
var graze_rewarded: bool = false
## Seconds of knockback / stagger immunity left (after a parry).
var immune_left: float = 0.0
## Guard input (set from Input each frame; tests set force_guard).
var guard_held: bool = false
var force_guard: bool = false
var guarding: bool = false
## Seconds since the guard went up (parry timing).
var guard_time: float = 0.0
## Run stats (tests, debrief later).
var grazes: int = 0
var blocks: int = 0
var parries: int = 0
var negated_total: float = 0.0
var last_kind: String = ""
var _chord_latch: bool = false
var _flash: float = 0.0
var _field: MeshInstance3D
var _field_mat: ShaderMaterial
var _strength: float = 0.0
var _posed: Dictionary = {}  # slot -> true while the arm is in guard pose


static func attach(r: Robot) -> DashGuard:
	var existing := of(r)
	if existing != null:
		return existing
	ensure_action()
	var g := DashGuard.new()
	g.name = NODE_NAME
	g.robot = r
	r.set_meta(META, true)
	r.add_child(g)
	if r.has_signal("dashed"):
		r.connect("dashed", g._on_dashed)
	return g


static func of(r: Object) -> DashGuard:
	var n := r as Node
	if n == null or not is_instance_valid(n) or not n.has_meta(META):
		return null
	return n.get_node_or_null(NODE_NAME) as DashGuard


## Registers the keyboard Guard action (key from controls.json guard.key).
## The pad guard is the LT + RT chord, read from the trigger axes directly.
static func ensure_action() -> void:
	if not InputMap.has_action(ACTION):
		InputMap.add_action(ACTION)
	var name := String(ControlsConfig.section("guard").get("key", "Ctrl"))
	var code := OS.find_keycode_from_string(name)
	if code == KEY_NONE:
		code = KEY_CTRL
	for ev in InputMap.action_get_events(ACTION):
		if ev is InputEventKey:
			return  # already bound (or rebound)
	var k := InputEventKey.new()
	k.physical_keycode = code
	InputMap.action_add_event(ACTION, k)


static func num(sec: String, key: String, fallback: float) -> float:
	return ControlsConfig.num(sec, key, fallback)


# ------------------------------------------------------ shared-code hooks
## Robot.take_hit: the damage left after a graze, block or parry.
static func intercept(victim: Robot, slot: String, amount: float, dmg_type: String, attacker: Robot) -> float:
	if victim == null or not victim.has_meta(META):
		return amount
	var g := of(victim)
	return g._intercept(slot, amount, dmg_type, attacker) if g != null else amount


## True inside the graze window or just after a parry: no shove, no stagger.
static func immune(r: Object) -> bool:
	if r == null or not (r as Object).has_meta(META):
		return false
	var g := of(r)
	return g != null and (g.graze_left > 0.0 or g.immune_left > 0.0)


static func is_grazing(r: Object) -> bool:
	var g := of(r)
	return g != null and g.graze_left > 0.0


static func speed_mult(r: Object) -> float:
	var g := of(r)
	return num("guard", "move_mult", 0.65) if g != null and g.guarding else 1.0


## Syncs the guard with this frame's input first: PlayerRobot checks this
## before the DashGuard child's _physics_process runs, so a fresh LT+RT
## chord must lift the guard (and latch) here or both arms fire once.
static func blocks_fire(r: Object) -> bool:
	var g := of(r)
	if g == null:
		return false
	g._sync_guard()
	return g.guarding or g._chord_latch


# ------------------------------------------------------------------ state
## True with at least one intact melee arm.
func has_melee_arm() -> bool:
	return melee_slot() != ""


func melee_slot() -> String:
	for s in ["weapon_r", "weapon_l"]:
		if robot.has_weapon(s) and robot.weapons.behaviour(s) in MELEE_BEHAVIOURS:
			return s
	return ""


func can_guard() -> bool:
	return robot != null and robot.can_act() and not robot.is_venting() and has_melee_arm()


func _on_dashed(_dir: Vector3) -> void:
	graze_left = num("graze", "window", 0.12)
	graze_rewarded = false


func _physics_process(delta: float) -> void:
	if robot == null or not is_instance_valid(robot):
		return
	graze_left = maxf(0.0, graze_left - delta)
	immune_left = maxf(0.0, immune_left - delta)
	_flash = maxf(0.0, _flash - delta * 3.0)
	_sync_guard()
	if guarding:
		guard_time += delta
		robot.add_heat(num("guard", "heat_per_sec", 6.0) * delta)
	_update_visuals(delta)


## Reads the guard input and raises / drops the guard (idempotent within a
## frame; guard_time and heat advance in _physics_process).
func _sync_guard() -> void:
	if robot == null or not is_instance_valid(robot):
		return
	_read_input()
	var want := (guard_held or force_guard) and can_guard() and not robot.dead
	if want and not guarding:
		guard_time = 0.0
	guarding = want


func _read_input() -> void:
	var pr := robot as PlayerRobot
	if pr == null or not pr.input_active():
		guard_held = false
		_chord_latch = false
		return
	var key := InputMap.has_action(ACTION) and Input.is_action_pressed(ACTION)
	var chord := pad_chord_pressed()
	guard_held = key or chord
	# After a chord guard, the triggers don't fire until both are let go.
	if chord and has_melee_arm():
		_chord_latch = true
	elif _chord_latch and not Input.is_action_pressed("fire_left") and not Input.is_action_pressed("fire_right"):
		_chord_latch = false


## LT and RT both held on any connected pad (guard.pad_chord in controls.json).
static func pad_chord_pressed() -> bool:
	if not ControlsConfig.flag("guard", "pad_chord", true):
		return false
	var dz := ControlsConfig.num("input", "trigger_deadzone", 0.3)
	for d in Input.get_connected_joypads():
		if Input.get_joy_axis(d, JOY_AXIS_TRIGGER_LEFT) > dz and Input.get_joy_axis(d, JOY_AXIS_TRIGGER_RIGHT) > dz:
			return true
	return false


# ------------------------------------------------------------------ hits
func _intercept(_slot: String, amount: float, dmg_type: String, attacker: Robot) -> float:
	if amount <= 0.0 or robot.dead or dmg_type in ModFx.DOT_TYPES:
		return amount
	if attacker == null or not is_instance_valid(attacker) or attacker == robot or attacker.team == robot.team:
		return amount
	if graze_left > 0.0:
		_graze(amount)
		return 0.0
	if not guarding or not _in_front(attacker):
		return amount
	var melee := is_melee_hit(attacker)
	if melee and guard_time <= num("guard", "parry_window", 0.22) + ModFx.parry_window_add(robot):  # gameplay mods: Parry Grip
		_parry(amount, attacker)
		return 0.0
	var share := num("guard", "melee_block", 0.6) if melee else (num("guard", "kinetic_block", 0.25) if dmg_type == "kinetic" else 0.0)
	if share <= 0.0:
		return amount
	var blocked := amount * clampf(share, 0.0, 1.0)
	robot.add_heat(blocked * num("guard", "heat_per_blocked", 0.3) * ModFx.guard_heat_mult(robot))
	blocks += 1
	negated_total += blocked
	_flash = 0.6
	_emit("block", blocked)
	return amount - blocked


## A direct melee hit lands with the attacker's hit_weapon_slot set
## (WeaponSystem); its behaviour says whether that arm is a melee weapon.
static func is_melee_hit(attacker: Robot) -> bool:
	var s := attacker.hit_weapon_slot
	return s != "" and attacker.weapons.behaviour(s) in MELEE_BEHAVIOURS


func _in_front(attacker: Robot) -> bool:
	var to := attacker.global_position - robot.global_position
	to.y = 0.0
	if to.length() < 0.3:
		return true
	var fwd := -robot.global_transform.basis.z
	fwd.y = 0.0
	return rad_to_deg(fwd.angle_to(to)) <= num("guard", "arc_deg", 120.0) * 0.5


func _graze(amount: float) -> void:
	grazes += 1
	negated_total += amount
	if graze_rewarded:
		return
	graze_rewarded = true
	robot.heat = maxf(0.0, robot.heat - num("graze", "heat_refund", 10.0))
	_charge(num("graze", "charge_damage", 30.0))
	_graze_fx()
	_emit("graze", amount)


func _parry(amount: float, attacker: Robot) -> void:
	parries += 1
	negated_total += amount
	immune_left = num("guard", "parry_immunity", 0.15)
	attacker.stagger(num("guard", "parry_stagger", 0.6))
	ModFx.on_parry(robot, amount, attacker)  # gameplay mods: Parry Grip riposte
	_charge(num("guard", "parry_charge_damage", 40.0))
	_flash = 1.0
	_emit("parry", amount)


func _charge(dmg_equiv: float) -> void:
	var a := CoreAbility.of(robot)
	if a != null and dmg_equiv > 0.0:
		a.add_charge(dmg_equiv, false)


func _emit(kind: String, amount: float) -> void:
	last_kind = kind
	defended.emit(kind, amount)
	if robot is PlayerRobot:
		var pr := robot as PlayerRobot
		if pr.pilot_cam != null and kind != "graze":
			pr.pilot_cam.add_trauma(0.12 if kind == "block" else 0.2)
		PlayerRobot.PadInputScript.rumble(0.2, 0.5 if kind == "parry" else 0.25, 0.12)


# --------------------------------------------------------------- visuals
func _update_visuals(delta: float) -> void:
	var show := guarding or _flash > 0.0
	if show and _field == null:
		_build_field()
	if _field != null:
		_field.visible = show
		if show:
			var tgt := 1.0 if guarding else 0.0
			_strength = lerpf(_strength, tgt, clampf(delta * 14.0, 0.0, 1.0))
			_field_mat.set_shader_parameter("strength", _strength)
			_field_mat.set_shader_parameter("flash", _flash)
			_field_mat.set_shader_parameter("tint", COL_PARRY if last_kind == "parry" and _flash > 0.0 else COL_GUARD)
			_field_mat.set_shader_parameter("t", float(Time.get_ticks_msec()) * 0.001)
	_pose_arm(delta)


## Melee arm swings across the chest while guarding (after PlayerRobot's arm
## aim, since children process after their parent).
func _pose_arm(delta: float) -> void:
	for s in ["weapon_l", "weapon_r"]:
		var pv: Node3D = robot.pivots.get(s)
		if pv == null:
			continue
		var on: bool = guarding and s == melee_slot()
		if not pv.has_meta("rest_pos"):
			pv.set_meta("rest_pos", pv.position)
		var rest: Vector3 = pv.get_meta("rest_pos")
		var inward: float = 1.0 if s == "weapon_l" else -1.0
		if on:
			var k := clampf(delta * 16.0, 0.0, 1.0)
			pv.rotation = pv.rotation.lerp(Vector3(0.45, -0.55 * inward, 0.25 * inward), k)
			pv.position = pv.position.lerp(rest + Vector3(0.18 * inward, 0.14, -0.12), k)
			_posed[s] = true
		elif _posed.has(s):
			_posed.erase(s)
			pv.position = rest


## Graze cue: two thin cyan slip rings that flare out and fade around the
## bot, the second one tilted so the read survives either camera.
func _graze_fx() -> void:
	if not robot.is_inside_tree():
		return
	for i in 2:
		var ring := MeshInstance3D.new()
		var tm := TorusMesh.new()
		tm.inner_radius = 0.92
		tm.outer_radius = 1.0
		tm.rings = 32
		ring.mesh = tm
		var m := StandardMaterial3D.new()
		m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		m.albedo_color = Color(COL_GRAZE, 0.9)
		m.emission_enabled = true
		m.emission = COL_GRAZE
		m.emission_energy_multiplier = 3.0
		ring.material_override = m
		ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		robot.add_child(ring)
		ring.position = Vector3(0, robot.chest_height * (0.7 + 0.35 * i), 0)
		ring.rotation = Vector3(0.35 * i, 0, 0.25 * i)
		ring.scale = Vector3.ONE * 0.8
		var tw := ring.create_tween().set_parallel(true)
		tw.tween_property(ring, "scale", Vector3.ONE * (2.0 + 0.4 * i), 0.35).set_ease(Tween.EASE_OUT)
		tw.tween_property(m, "albedo_color:a", 0.0, 0.35)
		tw.chain().tween_callback(ring.queue_free)


func _build_field() -> void:
	var arc := deg_to_rad(num("guard", "arc_deg", 120.0))
	var radius := num("guard", "field_radius", 1.35)
	var y0 := 0.15
	var y1 := maxf(1.4, robot.chest_height + 0.9)
	var segs := 18
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in segs:
		var a0 := -arc * 0.5 + arc * float(i) / segs
		var a1 := -arc * 0.5 + arc * float(i + 1) / segs
		var p0 := Vector3(sin(a0) * radius, 0, -cos(a0) * radius)
		var p1 := Vector3(sin(a1) * radius, 0, -cos(a1) * radius)
		# Slight inward lean at the top, like a raised brace.
		var lean0 := p0 * 0.86
		var lean1 := p1 * 0.86
		var u0 := float(i) / segs
		var u1 := float(i + 1) / segs
		var v := [
			[p0 + Vector3(0, y0, 0), Vector2(u0, 1)], [p1 + Vector3(0, y0, 0), Vector2(u1, 1)], [lean1 + Vector3(0, y1, 0), Vector2(u1, 0)],
			[p0 + Vector3(0, y0, 0), Vector2(u0, 1)], [lean1 + Vector3(0, y1, 0), Vector2(u1, 0)], [lean0 + Vector3(0, y1, 0), Vector2(u0, 0)],
		]
		for e in v:
			st.set_uv(e[1])
			st.add_vertex(e[0])
	_field = MeshInstance3D.new()
	_field.name = "GuardField"
	_field.mesh = st.commit()
	_field.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var sh := Shader.new()
	sh.code = FIELD_SHADER
	_field_mat = ShaderMaterial.new()
	_field_mat.shader = sh
	_field.material_override = _field_mat
	robot.add_child(_field)
