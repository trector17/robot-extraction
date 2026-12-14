class_name DamageLook
extends Node
## C66 visible damage states. One per Robot (player and AI), added by
## Robot.setup(). Reads each part's damage through
## CombatStatus.damage_severity() (0 healthy .. 1 at 0 hp, past the same
## thresholds that already cost accuracy, fire rate and speed) and shows it:
##   - badly damaged part (severity >= spark_at): crackling WorldFx sparks at
##     random intervals plus a thin smoke trail from that part
##   - damaged arm: the gun sags at the shoulder (and twitches when badly
##     damaged). The sag lives on an extra "DamageDroop" node inside the arm
##     pivot, so it adds on top of whatever else poses the pivot (the pilot's
##     arm aim, RobotAnim's aim and flinch) instead of fighting it
##   - damaged legs: a limp. The body dips and leans toward the bad (left)
##     leg once per stride, and on bipeds that leg swings short and stiff
## The pilot's HUD reads severity() too: the matching crosshair half turns
## amber (reticle.gd) and its PART DAMAGE MAP tag pulses (hud.gd).
## Tuning: "damage_looks" in data/mechanics/weapons.json.

const Cfg := preload("res://scripts/combat/combat_config.gd")
const DROOP_NODE := "DamageDroop"
const SMOKE_META := "c66_damage_smoke"
const ARMS := ["weapon_l", "weapon_r"]
## RobotAnim skips bots past this range; the limp does too (it edits the
## hips RobotAnim wrote this frame).
const FAR := 70.0

var robot: Robot
## Which leg limps: -1 left, +1 right.
var limp_side := -1.0

var _droop := {}      # arm slot -> DamageDroop Node3D
var _smoke := {}      # slot -> CPUParticles3D
var _spark_t := {}    # slot -> seconds to the next spark burst
var _limp_w := 0.0    # smoothed legs severity
var _vr_base := Transform3D.IDENTITY
var _vr_written := Transform3D.IDENTITY
var _vr_live := false
var _t := 0.0


static func num(key: String, fallback: float) -> float:
	return Cfg.num("damage_looks", key, fallback)


## 0 (healthy, or above the damage threshold) .. 1 (nearly broken) for a
## part that is still attached; 0 for a missing or destroyed part.
static func severity(r: Robot, slot: String) -> float:
	if r == null or not r.parts.has(slot) or bool(r.parts[slot]["destroyed"]):
		return 0.0
	var loc := Cfg.section("location")
	var th := num("threshold", 0.5)
	if slot in ARMS:
		th = float(loc.get("arm_threshold", th))
	elif slot == "legs":
		th = float(loc.get("legs_threshold", th))
	return r.status.damage_severity(slot, th)


## Severity past which a part sparks and smokes.
static func spark_at() -> float:
	return num("spark_at", 0.5)


func _ready() -> void:
	name = "DamageLook"
	process_priority = 50   # after RobotAnim has posed the legs this frame
	robot = get_parent() as Robot
	if robot == null:
		set_process(false)
		return
	robot.refitted.connect(_on_refitted)
	robot.died.connect(_on_died)


func _process(delta: float) -> void:
	if robot == null or robot.dead or robot.linked_out or delta <= 0.0:
		return
	_t += delta
	var near := _near()
	for slot in robot.parts:
		var pv: Node3D = robot.pivots.get(slot)
		if pv == null or not is_instance_valid(pv):
			continue
		var sev := severity(robot, slot)
		var bad := sev >= spark_at() and pv.visible
		_set_smoke(slot, pv, bad and near)
		if bad and near:
			_spark(slot, pv, sev, delta)
		if slot in ARMS:
			_apply_droop(slot, pv, sev, delta)
	_apply_limp(severity(robot, "legs"), delta, near)


func _near() -> bool:
	var vp := robot.get_viewport()
	var cam := vp.get_camera_3d() if vp else null
	return cam == null or cam.global_position.distance_to(robot.global_position) <= num("fx_range", 60.0)


# ------------------------------------------------------------ sparks/smoke
func _spark(slot: String, pv: Node3D, sev: float, delta: float) -> void:
	var t := float(_spark_t.get(slot, randf() * 0.3)) - delta
	if t <= 0.0:
		var world := robot.get_parent()
		var off := Vector3(randf_range(-0.2, 0.2), randf_range(0.0, 0.25), randf_range(-0.2, 0.2))
		var dir := (Vector3.UP + Vector3(randf_range(-0.8, 0.8), 0.0, randf_range(-0.8, 0.8))).normalized()
		WorldFx.sparks(world, pv.global_position + off, dir, "fire", lerpf(0.35, 0.7, sev))
		t = lerpf(num("spark_interval_max", 0.9), num("spark_interval_min", 0.2), sev) * randf_range(0.6, 1.4)
	_spark_t[slot] = t


func _set_smoke(slot: String, pv: Node3D, on: bool) -> void:
	var s: CPUParticles3D = _smoke.get(slot)
	if s != null and not is_instance_valid(s):
		s = null
		_smoke.erase(slot)
	if on and s == null:
		s = WorldFx.smoke_trail(pv, Vector3(0, 0.25, 0), 1.0e6, num("smoke_thickness", 0.5))
		if s:
			s.set_meta(SMOKE_META, true)
			_smoke[slot] = s
	elif not on and s != null:
		_smoke.erase(slot)
		_retire(s)


## Stops a smoke emitter and frees it once its last puffs have faded.
func _retire(s: CPUParticles3D) -> void:
	if not is_instance_valid(s):
		return
	s.emitting = false
	if s.is_inside_tree():
		s.get_tree().create_timer(s.lifetime + 0.1, false).timeout.connect(s.queue_free)
	else:
		s.queue_free()


# -------------------------------------------------------------- arm droop
## The extra node inside an arm pivot that carries the sag. Everything the
## pivot held (meshes, muzzle) moves under it unchanged, so muzzles follow.
func _droop_node(slot: String, pv: Node3D) -> Node3D:
	var d: Node3D = _droop.get(slot)
	if d != null and is_instance_valid(d) and d.get_parent() == pv:
		return d
	d = pv.get_node_or_null(DROOP_NODE) as Node3D
	if d == null:
		d = Node3D.new()
		d.name = DROOP_NODE
		var kids := pv.get_children()
		pv.add_child(d)
		for c in kids:
			(c as Node).reparent(d, false)
	_droop[slot] = d
	return d


func _apply_droop(slot: String, pv: Node3D, sev: float, delta: float) -> void:
	if sev <= 0.0 and not _droop.has(slot):
		return
	var d := _droop_node(slot, pv)
	var sx := -1.0 if slot == "weapon_l" else 1.0
	var pitch := -deg_to_rad(num("droop_max_deg", 26.0)) * sev
	if sev >= spark_at():
		# A failing servo: the arm twitches back up now and then.
		var tw := maxf(0.0, sin(_t * 9.0 + sx) * sin(_t * 2.3 + sx * 2.0))
		pitch += deg_to_rad(num("droop_twitch_deg", 6.0)) * tw * tw * sev
	var target := Vector3(pitch, 0.0, sx * deg_to_rad(num("droop_roll_deg", 6.0)) * sev)
	d.rotation = d.rotation.lerp(target, clampf(delta * 6.0, 0.0, 1.0))


## Current sag of an arm in radians (positive = drooping), for tests.
func droop_of(slot: String) -> float:
	var d: Node3D = _droop.get(slot)
	return -d.rotation.x if d != null and is_instance_valid(d) else 0.0


# -------------------------------------------------------------------- limp
func _anim() -> RobotAnim:
	return robot.visual_root.get_node_or_null("Anim") as RobotAnim if robot.visual_root else null


func _apply_limp(sev: float, delta: float, near: bool) -> void:
	var vr := robot.visual_root
	if vr == null:
		return
	_limp_w = lerpf(_limp_w, sev, clampf(delta * 4.0, 0.0, 1.0))
	if _limp_w < 0.002 and sev <= 0.0:
		_limp_w = 0.0
		if _vr_live:
			_write_body(vr, Transform3D.IDENTITY)
			_vr_live = false
		return
	var anim := _anim()
	var gait := 0.0
	var stride := 0.0
	var phase := 0.0
	if anim:
		gait = float(anim.get("_gait"))
		stride = clampf(absf(float(anim.get("_speed"))) / 5.0, 0.0, 1.0)
		var vp := robot.get_viewport()
		var cam := vp.get_camera_3d() if vp else null
		if cam and cam.global_position.distance_to(vr.global_position) > FAR:
			near = false
		var bad := _bad_leg(anim)
		if not bad.is_empty():
			phase = float(bad["phase"])
			if near and is_instance_valid(bad["hip"]):
				# Short, stiff stride on the bad leg (RobotAnim wrote it this frame).
				(bad["hip"] as Node3D).rotation.x *= 1.0 - 0.55 * _limp_w
				(bad["knee"] as Node3D).rotation.x *= 1.0 - 0.75 * _limp_w
				(bad["foot"] as Node3D).rotation.x += 0.12 * _limp_w
	# Once per stride the weight drops onto the bad leg: a dip and a lean.
	var hitch := pow(maxf(0.0, sin(gait + phase)), 2.0) * stride
	var dip := num("limp_dip", 0.08) * _limp_w * (0.25 + hitch)
	var lean := deg_to_rad(num("limp_lean_deg", 2.5) + num("limp_roll_deg", 5.0) * hitch) * _limp_w
	_write_body(vr, Transform3D(Basis.from_euler(Vector3(0.0, 0.0, -limp_side * lean)), Vector3(0.0, -dip, 0.0)))
	_vr_live = true


## The biped hip entry on the limping side, or {}.
func _bad_leg(anim: RobotAnim) -> Dictionary:
	for h in anim.hips:
		if String(h["kind"]) == "biped" and is_instance_valid(h["hip"]) and signf((h["hip"] as Node3D).position.x) == limp_side:
			return h
	return {}


## Writes base * offset to the visual root. If something else (RobotAnim's
## flinch, a death pose) wrote the root since our last write, that becomes
## the new base, so the limp rides on top without drifting.
func _write_body(vr: Node3D, offset: Transform3D) -> void:
	if not _vr_live or not vr.transform.is_equal_approx(_vr_written):
		_vr_base = vr.transform
	vr.transform = _vr_base * offset
	_vr_written = vr.transform


## `t` (the visual root's transform) without the limp we last wrote, so
## RobotAnim's flinch/topple rest pose never includes it.
func unlimped(t: Transform3D) -> Transform3D:
	return _vr_base if _vr_live and t.is_equal_approx(_vr_written) else t


## How far the body is currently dipped by the limp (m), for tests.
func limp_dip() -> float:
	return (_vr_base.origin.y - _vr_written.origin.y) if _vr_live else 0.0


# ------------------------------------------------------------------ events
func _on_refitted() -> void:
	# The old body (pivots, droop nodes, smoke) was freed with the old visual root.
	_droop.clear()
	_smoke.clear()
	_spark_t.clear()
	_vr_live = false
	_limp_w = 0.0


func _on_died(_r: Robot) -> void:
	for s in _smoke.values():
		_retire(s)
	_smoke.clear()
	# Keep the death pose's rotation, drop the limp's dip.
	if _vr_live and robot.visual_root:
		robot.visual_root.position = _vr_base.origin
	_vr_live = false
