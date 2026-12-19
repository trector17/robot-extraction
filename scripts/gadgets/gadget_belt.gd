class_name GadgetBelt
extends Node
## The gadget belt in a run. Child of the PlayerRobot (added by a one-line
## hook in player_robot.gd). Reads and spends GameState.gadget_belt through
## GadgetStock, so whatever is used is gone; GameState.finish_run decides
## what happens to the rest (lost on a sever, kept on extract).
##
## Controls (actions registered at runtime by GadgetInput):
##   1-4            use belt slot 1-4 (throwables: hold to aim, release to throw)
##   Q              cycle the selected slot   (pad: D-pad right / left)
##   F              use the selected slot     (pad: R3, right stick click)
## Self gadgets (Patch Nanites, Cryo Flask) fire on press; placed gadgets
## (Clamp Mine, Sentry Pod) drop just ahead of the bot.

signal used(id: String, slot: int)
signal changed

const PreviewScript := preload("res://scripts/gadgets/trajectory_preview.gd")
const PLACE_AHEAD := 1.8

var robot: PlayerRobot
var selected: int = 0
var cooldowns: Dictionary = {}       # gadget id -> seconds left
var aiming: bool = false
var aim_slot: int = -1
var aim_action: String = ""
var preview: Node3D
var uses: int = 0
var last_message: String = ""


static func attach(r: PlayerRobot) -> GadgetBelt:
	var b := GadgetBelt.new()
	b.name = "GadgetBelt"
	b.robot = r
	r.add_child(b)
	return b


## The belt of a robot (or null).
static func of(r: Node) -> GadgetBelt:
	return r.get_node_or_null("GadgetBelt") as GadgetBelt if r != null and is_instance_valid(r) else null


func _ready() -> void:
	if robot == null:
		robot = get_parent() as PlayerRobot
	GadgetInput.ensure_actions()
	preview = PreviewScript.new()
	add_child(preview)
	for i in GadgetDB.belt_slots():
		if count(i) > 0:
			selected = i
			break


# ---------------------------------------------------------------- queries
func slot_count() -> int:
	return GadgetDB.belt_slots()


func slot_id(i: int) -> String:
	return String(GadgetStock.slot(i).get("id", ""))


func count(i: int) -> int:
	return int(GadgetStock.slot(i).get("count", 0))


func cooldown_left(id: String) -> float:
	return float(cooldowns.get(id, 0.0))


## 0..1 of the cooldown still to run for slot i (HUD sweep).
func cooldown_frac(i: int) -> float:
	var id := slot_id(i)
	if id == "":
		return 0.0
	return clampf(cooldown_left(id) / maxf(0.01, GadgetDB.cooldown(id)), 0.0, 1.0)


func total() -> int:
	return GadgetStock.belt_count()


# ----------------------------------------------------------------- frame
func _physics_process(delta: float) -> void:
	for id in cooldowns.keys():
		cooldowns[id] = maxf(0.0, float(cooldowns[id]) - delta)
	if robot == null or not is_instance_valid(robot):
		return
	if robot.dead or not robot.input_active() or _run_over():
		_cancel_aim()
		return
	for i in slot_count():
		if Input.is_action_just_pressed("gadget_%d" % (i + 1)):
			select(i)
			begin_use(i, "gadget_%d" % (i + 1))
	if Input.is_action_just_pressed("gadget_cycle"):
		cycle(1)
	if Input.is_action_just_pressed("gadget_cycle_back"):
		cycle(-1)
	if Input.is_action_just_pressed("gadget_use"):
		begin_use(selected, "gadget_use")
	if aiming:
		if not Input.is_action_pressed(aim_action):
			throw_now()
		else:
			_update_preview()


func _run_over() -> bool:
	var y := get_tree().get_first_node_in_group("yard")
	return y != null and bool(y.get("run_over"))


func select(i: int) -> void:
	if i >= 0 and i < slot_count() and i != selected:
		selected = i
		changed.emit()


## Moves the selection to the next (dir 1) / previous (-1) loaded slot.
func cycle(dir: int = 1) -> void:
	var n := slot_count()
	for k in range(1, n + 1):
		var i := posmod(selected + dir * k, n)
		if count(i) > 0:
			select(i)
			return


# ------------------------------------------------------------------- use
## Press on slot i. Throwables start aiming (released via `hold_action`),
## everything else is used right away. Returns true if something happened.
func begin_use(i: int, hold_action: String = "") -> bool:
	var id := slot_id(i)
	if id == "" or count(i) <= 0:
		_say("Belt slot %d is empty." % (i + 1))
		return false
	if not _ready_to_use(id):
		return false
	if GadgetDB.is_thrown(id):
		if hold_action == "" or not InputMap.has_action(hold_action):
			return throw_from(i, _throw_solution(id))
		aiming = true
		aim_slot = i
		aim_action = hold_action
		_update_preview()
		return true
	return use_slot(i)


func _ready_to_use(id: String) -> bool:
	if cooldown_left(id) > 0.0:
		_say("%s recharging (%.1fs)." % [GadgetDB.gadget_name(id), cooldown_left(id)])
		return false
	var shutdown_only := robot.shutdown_timer > 0.0 and robot.stagger_timer <= 0.0 and not robot.dead
	if not robot.can_act() and not (shutdown_only and GadgetDB.effect(id) == "cryo_flask"):
		return false
	return true


## Uses a self or placed gadget from slot i now.
func use_slot(i: int) -> bool:
	var id := slot_id(i)
	if id == "" or not _ready_to_use(id):
		return false
	match GadgetDB.use_kind(id):
		"self":
			if not GadgetEffects.apply_self(id, robot):
				_say("%s: nothing to fix right now." % GadgetDB.gadget_name(id))
				return false
		"place":
			if GadgetEffects.place(id, robot, place_point()) == null:
				return false
		"throw":
			return throw_from(i, _throw_solution(id))
	_spend(i, id)
	return true


## Releases an aimed throw.
func throw_now() -> bool:
	if not aiming:
		return false
	var i := aim_slot
	_cancel_aim()
	var id := slot_id(i)
	if id == "" or not _ready_to_use(id):
		return false
	return throw_from(i, _throw_solution(id))


func throw_from(i: int, sol: Dictionary) -> bool:
	var id := slot_id(i)
	if id == "" or sol.is_empty():
		return false
	GadgetThrowable.launch(robot.get_parent(), id, robot, sol["from"], sol["vel"], float(sol["g"]))
	GadgetFx.sound(get_tree(), "swing", sol["from"], -4.0, 1.3)
	_spend(i, id)
	return true


func _spend(i: int, id: String) -> void:
	GadgetStock.consume(i)
	cooldowns[id] = GadgetDB.cooldown(id)
	uses += 1
	_say("%s used (%d left)." % [GadgetDB.gadget_name(id), count(i)], true)
	used.emit(id, i)
	changed.emit()
	if count(i) <= 0 and i == selected:
		cycle(1)


func _cancel_aim() -> void:
	aiming = false
	aim_slot = -1
	aim_action = ""
	if preview:
		preview.hide_arc()


func _say(text: String, log_it: bool = false) -> void:
	last_message = text
	if log_it or not text.ends_with("empty."):
		robot._log(text)


# ------------------------------------------------------------- aiming math
## Where a placed gadget goes: on the ground just ahead of the bot (or in
## front of a wall if one is closer).
func place_point() -> Vector3:
	var fwd := -robot.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var space := robot.get_world_3d().direct_space_state
	var chest := robot.chest_point()
	var want := chest + fwd * PLACE_AHEAD
	var q := PhysicsRayQueryParameters3D.create(chest, want, Robot.MOVE_MASK, robot.exclude_rids)   # not out in the water
	var hit := space.intersect_ray(q)
	if not hit.is_empty():
		want = (hit["position"] as Vector3) - fwd * 0.4
	var down := PhysicsRayQueryParameters3D.create(want, want + Vector3(0, -8, 0), 1, robot.exclude_rids)
	var g := space.intersect_ray(down)
	return g["position"] if not g.is_empty() else Vector3(want.x, robot.global_position.y, want.z)


## {from, vel, g, target}: a ballistic throw that lands on the crosshair,
## clamped to the throw range.
func _throw_solution(_id: String) -> Dictionary:
	var cfg := GadgetDB.throw_cfg()
	var g := float(cfg.get("gravity", 16.0))
	var max_r := float(cfg.get("max_range", 30.0))
	var min_r := float(cfg.get("min_range", 4.0))
	var fwd := -robot.global_transform.basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length() > 0.01 else Vector3.FORWARD
	var from := robot.chest_point() + Vector3(0, 0.45, 0) + fwd * 0.5
	var view: Transform3D = robot.pilot_cam.aim_transform if robot.pilot_cam else robot.global_transform
	var aim: Vector3 = robot.get_aim_point() if robot.is_inside_tree() else from + fwd * 10.0
	var dir := -view.basis.z
	var flat := Vector3(aim.x - from.x, 0, aim.z - from.z)
	var d := flat.length()
	var target := aim
	if d > max_r or aim.distance_to(view.origin) >= PlayerRobot.AIM_RANGE - 1.0:
		# Too far (or the sky): follow the view ray out to max range.
		var dxz := Vector2(dir.x, dir.z).length()
		var k := (max_r / maxf(0.05, dxz))
		target = view.origin + dir * k
		target.y = clampf(target.y, from.y - 20.0, from.y + 6.0)
		flat = Vector3(target.x - from.x, 0, target.z - from.z)
		d = flat.length()
	if d < min_r:
		var fdir := flat.normalized() if d > 0.1 else fwd
		target = Vector3(from.x, target.y, from.z) + fdir * min_r
		d = min_r
	var t := clampf(d * float(cfg.get("speed_per_m", 0.055)) + 0.3, float(cfg.get("min_flight", 0.45)), float(cfg.get("max_flight", 1.35)))
	var delta := target - from
	var vel := delta / t + Vector3(0, 0.5 * g * t, 0)
	return {"from": from, "vel": vel, "g": g, "target": target}


func _update_preview() -> void:
	if preview == null or aim_slot < 0:
		return
	var id := slot_id(aim_slot)
	if id == "":
		_cancel_aim()
		return
	var sol := _throw_solution(id)
	var pts := GadgetThrowable.predict(robot.get_world_3d().direct_space_state, sol["from"], sol["vel"], float(sol["g"]), robot.exclude_rids)
	var radius := GadgetDB.param(id, "radius", 2.0)
	if GadgetDB.effect(id) == "lure_beacon":
		radius = 2.0
	preview.show_arc(pts, radius, GadgetDB.color(id))
