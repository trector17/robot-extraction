class_name HubCompanion
extends CharacterBody3D
## C100: your equipped companion bot (GameState.companion, built in the
## garage's Robot Builder) trails the pilot around the hub. Visual only: no
## RuleEngine, weapons or hitboxes (that is CompanionRobot, runs only).
##
##  - Follows: walks to a heel spot beside the pilot when it can see it,
##    otherwise along a breadcrumb trail of where the pilot walked (so it
##    gets through doors and round props without a navmesh). Steers round
##    crowd NPCs, the crowd's obstacle circles and the pilot; blinks back to
##    the pilot when stuck or left far behind (a pipe ride, a teleport).
##  - Idles / reacts: once the pilot stops it turns and tilts its optics to
##    the Ring's big screen in the arena, the table / counter the pilot is
##    using (close-up views and the [E] spot), or up at the pilot. Entering
##    a venue it pings (radar ring + a one-line bubble).
##  - Pet: [E] Pet <name> when you walk up to it: a hop and spin, a chirp,
##    a bubble line and an accent flash. The prompt hides whenever another
##    [E] spot is in range, so it never steals a venue's prompt.
## Tuning: data/builder/20_companion.json config.hub.

const DEFAULTS := {
	"follow_distance": 2.2, "catch_up_distance": 6.0, "walk_speed": 4.8, "run_speed": 8.4,
	"teleport_distance": 22.0, "stuck_time": 2.5, "idle_delay": 1.0, "pet_radius": 1.8,
	"pet_cooldown": 0.8, "trail_spacing": 0.6, "trail_max": 90, "avoid_radius": 1.1,
}
const GRAVITY := 20.0
const LOS_HEIGHT := 0.45
const ARRIVE := 0.35

var hub: Hub
var pilot: HubPilot
var cfg: Dictionary = {}
var frame_id: String = ""
var display_name: String = "Companion"
var accent: Color = Color(0.3, 1.0, 0.6)
var visual: Node3D
var head: Node3D
var strip: MeshInstance3D
var pet_spot: HubInteractable
var trail: Array[Vector3] = []
var state: String = "follow"     # follow | idle
var look_target: Vector3 = Vector3.ZERO
var has_look: bool = false
var pets: int = 0                # this visit (tests)
var pings: int = 0
var blinks: int = 0
var _idle_t: float = 0.0
var _stuck_t: float = 0.0
var _pet_cd: float = 0.0
var _react_tw: Tween
var _last_zone: String = ""
var _glance_t: float = 3.0
var _glance_yaw: float = 0.0
var _scale: float = 0.6


## Spawns the equipped companion beside the hub pilot, or null when the
## companion is switched off in the garage.
static func spawn(p_hub: Hub, parent: Node3D) -> HubCompanion:
	if p_hub == null or p_hub.pilot == null:
		return null
	var c := CompanionData.ensure_default()
	if not bool(c.get("enabled", false)):
		return null
	var bot := HubCompanion.new()
	bot.name = "HubCompanion"
	bot.hub = p_hub
	bot.pilot = p_hub.pilot
	bot.configure(c)
	parent.add_child(bot)
	bot.global_position = bot._spawn_point()
	return bot


static func settings() -> Dictionary:
	var out := DEFAULTS.duplicate()
	var h: Dictionary = CompanionData.cfg("hub", {})
	for k in h:
		out[k] = h[k]
	return out


func configure(c: Dictionary) -> void:
	cfg = settings()
	frame_id = String(c.get("frame", ""))
	var f := CompanionData.get_def(frame_id)
	display_name = String(f.get("name", "Companion"))
	var ac: Array = f.get("accent", [0.3, 1.0, 0.6])
	accent = Color(float(ac[0]), float(ac[1]), float(ac[2]))
	_scale = float(CompanionData.cfg("visual_scale", 0.6))
	visual = Node3D.new()
	visual.name = "Visual"
	visual.scale = Vector3.ONE * _scale
	add_child(visual)
	var info := RobotBuilder.build(visual, CompanionData.loadout_for(frame_id, String(c.get("weapon", ""))), "player")
	head = visual.get_node_or_null("chassis/head") as Node3D
	var chest := float(info.get("chest_height", 1.0))
	# Accent glow strip (same as CompanionRobot) so it reads as "yours".
	strip = RobotBuilder.add_box(visual, Vector3(0.9, 0.08, 0.08), Vector3(0, chest + 0.5, 0.35), accent, true)
	strip.name = "Accent"
	set_meta("chest_height", chest * _scale)


func _ready() -> void:
	add_to_group("hub_companion")
	collision_layer = 0   # nothing bumps into it (pilot, camera spring, clicks)
	collision_mask = 1
	var cs := CollisionShape3D.new()
	var cap := CapsuleShape3D.new()
	cap.radius = 0.3
	cap.height = 0.9
	cs.shape = cap
	cs.position = Vector3(0, 0.45, 0)
	add_child(cs)
	pet_spot = HubInteractable.make("Pet " + display_name, pet, float(cfg["pet_radius"]))
	pet_spot.name = "PetSpot"
	add_child(pet_spot)
	if pilot:
		trail.append(pilot.global_position)


# ------------------------------------------------------------- following
func _physics_process(delta: float) -> void:
	if pilot == null or not is_instance_valid(pilot):
		return
	_pet_cd = maxf(0.0, _pet_cd - delta)
	_record_trail()
	var pp := pilot.global_position
	var flat_d := _flat(pp - global_position).length()
	if flat_d > float(cfg["teleport_distance"]) or _stuck_t > float(cfg["stuck_time"]):
		blink()
		return
	var pilot_moving := _flat(pilot.velocity).length() > 0.4
	var goal := _goal()
	var to_goal := _flat(goal - global_position)
	var gd := to_goal.length()
	var desired := Vector3.ZERO
	if gd > ARRIVE:
		var spd := float(cfg["run_speed"]) if flat_d > float(cfg["catch_up_distance"]) else float(cfg["walk_speed"])
		desired = to_goal / gd * spd * clampf(gd / 1.2, 0.25, 1.0)
	desired += _avoidance() * float(cfg["walk_speed"])
	var w := clampf(10.0 * delta, 0.0, 1.0)
	velocity.x = lerpf(velocity.x, desired.x, w)
	velocity.z = lerpf(velocity.z, desired.z, w)
	velocity.y = 0.0 if is_on_floor() else velocity.y - GRAVITY * delta
	var before := global_position
	move_and_slide()
	var moved := _flat(global_position - before).length()
	if desired.length() > 1.5 and moved < desired.length() * delta * 0.2:
		_stuck_t += delta
	else:
		_stuck_t = maxf(0.0, _stuck_t - delta * 2.0)
	# State: idle once the pilot has stood still for a moment and we arrived.
	if pilot_moving or gd > 1.0:
		_idle_t = 0.0
		state = "follow"
	else:
		_idle_t += delta
		if _idle_t >= float(cfg["idle_delay"]):
			state = "idle"
	_update_look(delta)
	_face(delta)
	_update_pet_prompt()
	_check_zone()


static func _flat(v: Vector3) -> Vector3:
	return Vector3(v.x, 0.0, v.z)


func _record_trail() -> void:
	var p := pilot.global_position
	if trail.is_empty() or _flat(p - trail.back()).length() >= float(cfg["trail_spacing"]):
		trail.append(p)
		while trail.size() > int(cfg["trail_max"]):
			trail.pop_front()
	# Drop crumbs we already reached (and everything older).
	for i in range(trail.size() - 1, -1, -1):
		if _flat(trail[i] - global_position).length() < 0.6:
			trail = trail.slice(i + 1)
			break


## The spot beside and a little behind the pilot.
func heel_point() -> Vector3:
	var b := pilot.model_root.global_transform.basis if pilot.model_root else Basis()
	var back := _flat(b.z).normalized()
	var right := _flat(b.x).normalized()
	if back == Vector3.ZERO:
		back = Vector3(0, 0, 1)
	var fd := float(cfg["follow_distance"])
	var p := pilot.global_position + back * fd * 0.7 + right * fd * 0.7
	if not clear_line(pilot.global_position, p):
		p = pilot.global_position + back * fd
		if not clear_line(pilot.global_position, p):
			p = pilot.global_position
	return p


## Where to walk this frame: the heel spot when in sight, else the newest
## trail crumb in sight, else the oldest crumb (the way the pilot went).
func _goal() -> Vector3:
	var heel := heel_point()
	var pd := _flat(pilot.global_position - global_position).length()
	if clear_line(global_position, heel):
		# Close enough and idle: don't shuffle about.
		if pd < float(cfg["follow_distance"]) * 1.25 and _flat(pilot.velocity).length() < 0.4 and state == "idle":
			return global_position
		return heel
	for i in range(trail.size() - 1, -1, -1):
		if clear_line(global_position, trail[i]):
			return trail[i]
	return trail[0] if not trail.is_empty() else pilot.global_position


## True when nothing solid (layer 1) is between a and b at knee height.
func clear_line(a: Vector3, b: Vector3) -> bool:
	if not is_inside_tree():
		return true
	var from := Vector3(a.x, a.y + LOS_HEIGHT, a.z)
	var to := Vector3(b.x, b.y + LOS_HEIGHT, b.z)
	if from.distance_to(to) < 0.05:
		return true
	var q := PhysicsRayQueryParameters3D.create(from, to, 1)
	q.exclude = [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## Push away from crowd NPCs, the crowd's obstacle circles and the pilot.
func _avoidance() -> Vector3:
	var push := Vector3.ZERO
	var r := float(cfg["avoid_radius"])
	var me := global_position
	var crowd := _crowd()
	if crowd:
		for n in crowd.npc_nodes():
			if is_instance_valid(n):
				push += _repel(me, n.global_position, r)
		for o: Vector3 in crowd.obstacles:
			push += _repel(me, Vector3(o.x, 0, o.z), o.y + 0.4)
	push += _repel(me, pilot.global_position, 0.9)
	return push.limit_length(1.0)


static func _repel(me: Vector3, other: Vector3, radius: float) -> Vector3:
	var d := _flat(me - other)
	var l := d.length()
	if l >= radius or l < 0.001:
		return Vector3.ZERO
	return d / l * (1.0 - l / radius)


func _crowd() -> PlazaCrowd:
	var pl := hub.module("plaza_life") if hub else null
	return pl.get("crowd") as PlazaCrowd if pl else null


## Puts the companion back beside the pilot with a little flash.
func blink() -> void:
	blinks += 1
	_stuck_t = 0.0
	trail.clear()
	trail.append(pilot.global_position)
	global_position = _spawn_point()
	velocity = Vector3.ZERO
	_ping_ring(0.6)


func _spawn_point() -> Vector3:
	var p := heel_point() if pilot else Vector3.ZERO
	return p + Vector3(0, 0.05, 0)


# ------------------------------------------------------------ idle looks
func _update_look(delta: float) -> void:
	has_look = false
	if hub and hub.is_focused():
		# Sitting at a table / counter: watch what the pilot is looking at.
		look_target = hub.focus_cam.global_position - hub.focus_cam.global_transform.basis.z * 3.0
		has_look = true
		return
	if state != "idle":
		return
	var zone := hub.zone_at(pilot.global_position) if hub else ""
	var looks: Dictionary = cfg.get("venue_looks", {})
	if looks.has(zone):
		var a: Array = looks[zone]
		look_target = Vector3(float(a[0]), float(a[1]), float(a[2]))
	elif pilot.nearest and is_instance_valid(pilot.nearest) and pilot.nearest != pet_spot:
		look_target = pilot.nearest.global_position + Vector3(0, 1.0, 0)
	else:
		look_target = pilot.global_position + Vector3(0, 1.6, 0)
		# Now and then glance round the room, then back at the pilot.
		_glance_t -= delta
		if _glance_t <= 0.0:
			_glance_t = randf_range(3.0, 6.0)
			_glance_yaw = 0.0 if absf(_glance_yaw) > 0.01 else randf_range(-1.0, 1.0)
		look_target += Vector3(_glance_yaw * 2.0, 0, 0)
	has_look = true


## Yaw toward travel, or toward the look target when idle; optics pitch up.
func _face(delta: float) -> void:
	var v := _flat(velocity)
	var want_yaw := rotation.y
	var pitch := 0.0
	if v.length() > 0.6:
		want_yaw = atan2(-v.x, -v.z)
	elif has_look:
		var to := look_target - global_position
		var f := _flat(to)
		if f.length() > 0.05:
			want_yaw = atan2(-f.x, -f.z)
		var eye_y := float(get_meta("chest_height", 0.6)) + 0.2
		pitch = clampf(atan2(to.y - eye_y, maxf(0.1, f.length())), -0.3, 0.75)
	rotation.y = lerp_angle(rotation.y, want_yaw, clampf(6.0 * delta, 0.0, 1.0))
	if head:
		head.rotation.x = lerpf(head.rotation.x, pitch, clampf(5.0 * delta, 0.0, 1.0))
	if visual and (_react_tw == null or not _react_tw.is_valid()):
		visual.rotation.x = lerpf(visual.rotation.x, pitch * 0.25, clampf(4.0 * delta, 0.0, 1.0))


## Facing yaw toward the current look target (tests).
func look_yaw() -> float:
	var f := _flat(look_target - global_position)
	return atan2(-f.x, -f.z)


func _check_zone() -> void:
	if hub == null:
		return
	var z := hub.zone_at(pilot.global_position)
	if z == _last_zone:
		return
	var first := _last_zone == ""
	_last_zone = z
	var lines: Dictionary = cfg.get("venue_pings", {})
	if not first and lines.has(z):
		ping(String(lines[z]))


## Radar ping: an accent ring spreading from the bot and a bubble line.
func ping(line: String = "") -> void:
	pings += 1
	_ping_ring(1.0)
	if line != "":
		HubFX.say(self, line, 2.5, float(get_meta("chest_height", 0.6)) + 0.9, accent.lightened(0.3))
	SoundKit.play_at("ui_hover", global_position, -8.0, 1.8)


func _ping_ring(size: float) -> void:
	var mi := MeshInstance3D.new()
	var tm := TorusMesh.new()
	tm.inner_radius = 0.42
	tm.outer_radius = 0.5
	mi.mesh = tm
	var m := StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.albedo_color = Color(accent, 0.85)
	m.emission_enabled = true
	m.emission = accent
	m.emission_energy_multiplier = 2.5
	mi.material_override = m
	mi.position = Vector3(0, 0.15, 0)
	add_child(mi)
	var tw := mi.create_tween().set_parallel(true)
	tw.tween_property(mi, "scale", Vector3(5, 1, 5) * size, 0.9).from(Vector3(0.6, 1, 0.6)).set_ease(Tween.EASE_OUT)
	tw.tween_property(m, "albedo_color:a", 0.0, 0.9)
	tw.chain().tween_callback(mi.queue_free)


# ------------------------------------------------------------------- pet
## Pet prompt only when no other [E] spot is in the pilot's reach.
func _update_pet_prompt() -> void:
	var show := _pet_cd <= 0.0
	if show:
		for n in get_tree().get_nodes_in_group("hub_interactable"):
			var it := n as HubInteractable
			if it == null or it == pet_spot or not it.is_visible_in_tree():
				continue
			if _flat(it.global_position - pilot.global_position).length() <= it.radius:
				show = false
				break
	pet_spot.visible = show


## [E] Pet: hop, spin, chirp, a bubble line and an accent flash.
func pet() -> void:
	if _pet_cd > 0.0:
		return
	_pet_cd = float(cfg["pet_cooldown"])
	pets += 1
	var lines: Array = cfg.get("pet_lines", ["*happy beeps*"])
	var line := String(lines[(pets - 1) % lines.size()]) if not lines.is_empty() else ""
	HubFX.say(self, line, 2.2, float(get_meta("chest_height", 0.6)) + 0.9, accent.lightened(0.35))
	SoundKit.play_at("ui_confirm", global_position, -5.0, 1.7)
	# Turn to the pilot first, then hop and spin.
	var f := _flat(pilot.global_position - global_position)
	if f.length() > 0.05:
		rotation.y = atan2(-f.x, -f.z)
	if _react_tw and _react_tw.is_valid():
		_react_tw.kill()
	visual.position = Vector3.ZERO
	visual.rotation = Vector3.ZERO
	_react_tw = create_tween()
	_react_tw.tween_property(visual, "position:y", 0.45, 0.18).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_QUAD)
	_react_tw.parallel().tween_property(visual, "rotation:y", TAU, 0.42).set_trans(Tween.TRANS_SINE)
	_react_tw.tween_property(visual, "position:y", 0.0, 0.24).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_BOUNCE)
	_react_tw.tween_callback(func() -> void: visual.rotation.y = 0.0)
	_flash_strip()


func _flash_strip() -> void:
	var m := strip.material_override as StandardMaterial3D if strip else null
	if m == null or not m.emission_enabled:
		return
	var base := m.emission_energy_multiplier
	var tw := strip.create_tween()
	tw.tween_property(m, "emission_energy_multiplier", base * 3.0, 0.12)
	tw.tween_property(m, "emission_energy_multiplier", base, 0.6)
