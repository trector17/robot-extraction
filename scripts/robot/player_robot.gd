class_name PlayerRobot
extends Robot
## The robot the pilot controls through the headset link.
## Default view is the HEADSET (first person from the robot's optics, own
## chassis culled, arms visible); V / pad Y toggles the third-person drone
## feed. Keyboard+mouse and gamepad (see scripts/input/input_setup.gd).
## Movement has per-locomotion momentum, Shift sprint boost and a Space
## boost DASH (data/mechanics/controls.json). E picks up parts / strips wrecks.

const ControlsConfig := preload("res://scripts/input/controls_config.gd")
const PilotCameraScript := preload("res://scripts/input/pilot_camera.gd")
const PadInputScript := preload("res://scripts/input/pad_input.gd")
const MeleeMagnet := preload("res://scripts/combat/melee_magnet.gd")
const OpticZoomScript := preload("res://scripts/input/optic_zoom.gd")

const MOUSE_SENS := 0.0025    # fallback; real value in controls.json input.mouse_sens
const BOOST_MULT := 1.6       # fallback; controls.json boost.mult
const BOOST_HEAT := 18.0      # fallback heat per second while boosting
const ACCEL := 10.0           # used when controls are disabled (braking)
const STRIP_TIME := 2.5       # seconds to strip one part (design doc: 5s; shortened for the slice)
const STRIP_RANGE := 4.5
const PICKUP_RANGE := 2.8
const AIM_RANGE := 250.0
const MOVING_SPEED := 0.1

signal dashed(direction: Vector3)

var yaw: float = 0.0
var pitch: float = -0.05
var pilot_cam: Node3D          # scripts/input/pilot_camera.gd
var camera: Camera3D           # the active view camera (headset or drone feed)
var pad: RefCounted            # scripts/input/pad_input.gd instance
var zoom := OpticZoomScript.new()  # wheel zoom through a gun's optic

var cargo_parts: Array = []
## Full part instances, parallel to cargo_parts (keeps condition/affixes).
var cargo_instances: Array = []
## Your own stash parts taken off mid-run (FieldSwap): uid -> true. The bag
## holds a copy; the stash record is only updated on extract. Never banked.
var field_owned: Dictionary = {}
## C84: packed spares from the loadout bag (uid -> true), a subset of
## field_owned. Never fitted, so FieldSwap.wear still applies the tier lock.
var field_packed: Dictionary = {}
## Health ratio of parts taken off mid-run (uid -> 0..1), so swapping a
## damaged part off and back on doesn't repair it.
var field_hp: Dictionary = {}
## LockedCrate being hauled (see scripts/loot/loot_interact.gd).
var carried_crate: LockedCrate = null
var loot_interact: LootInteract
var cargo_scrap: int = 0
## Cargo stat of the build. The cargo bag is a grid sized from it
## (InvItems.cargo_dims); parts, valuables and attachments take cells.
var cargo_capacity: int = 6
## Attachments picked up this run ({uid, id, found}).
var cargo_attachments: Array = []
## Where each carried thing sits in the cargo grid: {key: [x, y, rot]}.
var cargo_layout: Dictionary = {}
var strip_progress: float = 0.0
var prompt_text: String = ""
var hit_flash: float = 0.0
var controls_enabled: bool = true

# Movement feel
var loco_type: String = "wheels"
var loco: Dictionary = {}
var boosting: bool = false
var dash_timer: float = 0.0
var dash_cooldown_left: float = 0.0
var dash_velocity := Vector3.ZERO   ## PEAK dash velocity; the burst eases down from it (see dash_speed_factor)
var dash_total: float = 0.0         ## length of the current dash, seconds
var dash_dir := Vector3.ZERO        ## unit world direction of the last dash
var aim_friction: float = 1.0
var last_aim_point := Vector3.ZERO
## C69 melee magnetism: the hostile the last swing bent toward (reticle
## bracket while magnet_time > 0) and the view turn still to apply.
var magnet_target: Robot = null
var magnet_time: float = 0.0
var _magnet_yaw_left: float = 0.0

var _input_released: bool = false   # Esc / Start freed the cursor; input paused
## Ignore fire_* until every fire button is up (a press that skipped a cutscene
## must not also shoot once control comes back).
var hold_fire_until_release: bool = false
var _last_hp: Dictionary = {}
var _scan_t: float = 0.0
## Gameplay mods (Jump Jets): extra dashes spent since the cooldown was last clear.
var _dash_spent: int = 0


func _ready() -> void:
	team = "player"
	display_name = "Your bot"
	cargo_capacity = int(stats.get("cargo", 6)) + Perks.cargo_bonus()  # progression: Cargo Lattice
	yaw = rotation.y
	if parts.has("legs"):
		loco_type = String((parts["legs"]["data"] as Dictionary).get("type", "wheels"))
	loco = _locomotion()
	pad = PadInputScript.new()
	for slot in parts:
		_last_hp[slot] = float(parts[slot]["hp"])

	pilot_cam = PilotCameraScript.new()
	pilot_cam.name = "PilotCam"
	add_child(pilot_cam)
	pilot_cam.setup(self)
	camera = pilot_cam.camera
	camera.current = true
	_update_camera_rig(0.0)
	loot_interact = LootInteract.new()
	add_child(loot_interact)
	if not GameState.deploying_junk:  # gadgets: junk runs cost nothing, so they carry no belt
		GadgetBelt.attach(self)  # gadgets: belt slots 1-4 (scripts/gadgets/gadget_belt.gd)
	CoreAbility.attach(self)  # abilities: core Overdrive ability on C (scripts/abilities/core_ability.gd)
	PadChords.attach(self)  # C34: pad View layer (tap = ability, View + D-pad = gadget slots)
	DashFx.attach(self)  # dash look: dust, light ribbon (scripts/fx/dash_fx.gd)
	DashGuard.attach(self)  # C72: dash graze + melee guard (scripts/combat/dash_guard.gd)

	damaged.connect(_on_damaged_feel)
	weapon_fired.connect(_on_weapon_fired_feel)
	_capture_mouse(true)


## Hauling a crate slows the bot. Both arms still fire and swing while you
## carry it (Tyler 12/16: the old right-arm block is gone).
func move_speed() -> float:
	return super() * LootInteract.carry_speed_mult(self) * DashGuard.speed_mult(self)  # C72: guard slows


# ----------------------------------------------------------------- input
func _input(event: InputEvent) -> void:
	PadInputScript.note_event(event)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and _mouse_captured():
		var sens := ControlsConfig.num("input", "mouse_sens", MOUSE_SENS) * look_scale()
		var inv := -1.0 if ControlsConfig.flag("input", "invert_y", false) else 1.0
		yaw -= event.relative.x * sens
		pitch = clampf(pitch - event.relative.y * sens * inv, _pitch_min(), _pitch_max())
	elif event.is_action_pressed("release_mouse"):
		if _input_released and event is InputEventJoypadButton:
			_set_released(false)  # Start again resumes on a pad
			get_viewport().set_input_as_handled()
		else:
			# Left unhandled so the pause menu (autoload) can open on the same press.
			_set_released(true)
	elif _input_released and event.is_pressed() and (event is InputEventMouseButton or event is InputEventJoypadButton):
		_set_released(false)
		get_viewport().set_input_as_handled()
	elif can_zoom() and zoom.handle(event):
		get_viewport().set_input_as_handled()


## Wheel zoom: a working gun arm with an optic, and nothing over the view.
func can_zoom() -> bool:
	if dead or not input_active() or not OpticZoomScript.has_optic(self):
		return false
	var yard := get_tree().get_first_node_in_group("yard") if is_inside_tree() else null
	var map: Variant = yard.get("minimap") if yard != null else null
	return not (map is Minimap and is_instance_valid(map) and (map as Minimap).full_open)


## Look speed multiplier: a zoomed view turns slower by the same factor.
func look_scale() -> float:
	return 1.0 / zoom.value


func _set_released(released: bool) -> void:
	_input_released = released
	if released:  # pausing freezes the easing: drop the zoom at once
		zoom.reset()
		if pilot_cam:
			pilot_cam.set_zoom(1.0)
	_capture_mouse(not released)


func _capture_mouse(on: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED if on else Input.MOUSE_MODE_VISIBLE


func _mouse_captured() -> bool:
	return Input.mouse_mode == Input.MOUSE_MODE_CAPTURED


## Mouse buttons fire only while the cursor is captured, so clicking UI never
## shoots. Gamepad triggers always fire. Headless (tests) has no cursor.
func _fire_input_allowed() -> bool:
	if DashGuard.blocks_fire(self):  # C72: no firing with the guard up
		return false
	return _mouse_captured() or PadInputScript.using_gamepad or DisplayServer.get_name() == "headless"


## True while the pilot's inputs drive the robot (not paused with Esc/Start).
func input_active() -> bool:
	return controls_enabled and not _input_released


func _pitch_min() -> float:
	var m := ControlsConfig.num("input", "pitch_min", -1.2)
	return pilot_cam.pitch_floor(m) if pilot_cam else m


func _pitch_max() -> float:
	return ControlsConfig.num("input", "pitch_max", 0.75)


func is_first_person() -> bool:
	return pilot_cam != null and pilot_cam.is_first_person()


func toggle_camera() -> void:
	if pilot_cam:
		pilot_cam.toggle_view()


# ------------------------------------------------------------------ tick
func _physics_process(delta: float) -> void:
	robot_tick(delta)
	hit_flash = maxf(0.0, hit_flash - delta * 2.5)
	dash_cooldown_left = maxf(0.0, dash_cooldown_left - delta)
	boosting = false
	if dead or not controls_enabled:
		dash_timer = 0.0
		velocity.x = move_toward(velocity.x, 0.0, ACCEL * delta * 5.0)
		velocity.z = move_toward(velocity.z, 0.0, ACCEL * delta * 5.0)
		move_and_slide()
		_update_camera_rig(delta)
		_relax_arms(delta)
		prompt_text = ""
		return

	var active := input_active()
	if active:
		_gamepad_look(delta)
		if Input.is_action_just_pressed("camera_toggle"):
			toggle_camera()
		if Input.is_action_just_pressed("vent") and has_method("vent"):
			call("vent")
	var input := Input.get_vector("move_left", "move_right", "move_forward", "move_back") if active else Vector2.ZERO
	if active and Input.is_action_just_pressed("dash"):
		try_dash(input)
	_move(delta, input, active)

	_tick_melee_magnet(delta)
	if can_act():
		rotation.y = lerp_angle(rotation.y, yaw, clampf(float(loco.get("turn_rate", 12.0)) * delta, 0.0, 1.0))
	_update_camera_rig(delta)

	var aim := get_aim_point()
	_aim_arms(delta, aim)
	if hold_fire_until_release and not Input.is_action_pressed("fire_left") and not Input.is_action_pressed("fire_right"):
		hold_fire_until_release = false
	elif active and _fire_input_allowed() and not hold_fire_until_release:
		if Input.is_action_pressed("fire_left"):
			fire_weapon("weapon_l", aim)
		elif Input.is_action_just_released("fire_left"):
			release_weapon("weapon_l", aim)
		if Input.is_action_pressed("fire_right"):
			fire_weapon("weapon_r", aim)
		elif Input.is_action_just_released("fire_right"):
			release_weapon("weapon_r", aim)
	_handle_interact(delta)


func _gamepad_look(delta: float) -> void:
	aim_friction = PadInputScript.aim_friction(pilot_cam.aim_transform, self)
	var look: Vector2 = pad.look_delta(delta, aim_friction) * look_scale()
	if look != Vector2.ZERO:
		yaw -= look.x
		pitch = clampf(pitch - look.y, _pitch_min(), _pitch_max())


## Locomotion with per-type momentum: accel/decel rates, lateral grip
## (wheels drift), strafe/reverse multipliers. Dash overrides for its burst.
func _move(delta: float, input: Vector2, active: bool) -> void:
	var local := Vector3(input.x * float(loco.get("strafe_mult", 1.0)), 0.0,
		input.y * (float(loco.get("reverse_mult", 1.0)) if input.y > 0.0 else 1.0))
	var dir := Basis(Vector3.UP, yaw) * local
	var speed := move_speed()
	if active and can_act() and Input.is_action_pressed("boost") and input.length() > MOVING_SPEED:
		boosting = true
		speed *= ControlsConfig.num("boost", "mult", BOOST_MULT)
		add_heat(ControlsConfig.num("boost", "heat_per_sec", BOOST_HEAT) * float(stats.get("move_heat", 1.0)) * delta)
	if not can_act():
		dir = Vector3.ZERO
	var cur := Vector3(velocity.x, 0.0, velocity.z)
	if dash_timer > 0.0 and not can_act():
		dash_timer = 0.0  # stagger or overheat shutdown cancels the dash
	if dash_timer > 0.0:
		dash_timer -= delta
		# A real dash: full burst off the line, easing down into a slide that
		# hands over to normal momentum (no hard stop, no teleport).
		cur = dash_velocity * dash_speed_factor(dash_progress())
	else:
		var target := dir * speed
		var rate := float(loco.get("accel", ACCEL)) if target.length_squared() > 0.01 else float(loco.get("decel", ACCEL))
		var dv := target - cur
		var grip := float(loco.get("grip", 1.0))
		if grip < 1.0 and cur.length() > 0.5:
			var along := cur.normalized()
			var par := along * dv.dot(along)
			var perp := dv - par
			cur += par * clampf(rate * delta, 0.0, 1.0) + perp * clampf(rate * grip * delta, 0.0, 1.0)
		else:
			cur += dv * clampf(rate * delta, 0.0, 1.0)
	velocity.x = cur.x
	velocity.z = cur.z
	move_and_slide()


## Handling for the fitted legs: the type's profile (controls.json
## locomotion) with the legs part's own "loco" overrides on top (More Parts:
## slidey skates, jump jacks with a short dash cooldown, ...).
func _locomotion() -> Dictionary:
	var prof := ControlsConfig.locomotion(loco_type)
	if parts.has("legs"):
		var own: Variant = (parts["legs"]["data"] as Dictionary).get("loco", {})
		if own is Dictionary:
			prof.merge(own, true)
	return prof


## Boost dash: short directional burst (move input, else forward). Costs
## heat and has a cooldown. Returns true if the dash happened.
func try_dash(input: Vector2 = Vector2.ZERO) -> bool:
	if not can_act():
		return false
	if dash_cooldown_left > 0.0:
		# Gameplay mods (Jump Jets): extra charges chain dashes back to back.
		if _dash_spent >= ModFx.dash_charges(self):
			return false
		_dash_spent += 1
	else:
		_dash_spent = 0
	var dir := Basis(Vector3.UP, yaw) * Vector3(input.x, 0.0, input.y)
	if dir.length() < MOVING_SPEED:
		dir = Basis(Vector3.UP, yaw) * Vector3.FORWARD
	dir = dir.normalized()
	var spd := ControlsConfig.num("dash", "speed", 32.0) * float(loco.get("dash_mult", 1.0)) * ModFx.dash_speed_mult(self)
	if parts.has("legs") and parts["legs"]["destroyed"]:
		spd *= LEGS_DESTROYED_SPEED
	dash_velocity = dir * spd
	dash_dir = dir
	dash_total = maxf(0.05, ControlsConfig.num("dash", "duration", 0.32))
	dash_timer = dash_total
	dash_cooldown_left = ControlsConfig.num("dash", "cooldown", 1.2) * Perks.mult("dash_cooldown") * float(loco.get("dash_cooldown_mult", 1.0))  # progression: Quick Thrusters; legs: jump jacks
	add_heat(ControlsConfig.num("dash", "heat", 22.0) * float(loco.get("dash_heat_mult", 1.0)) * ModFx.dash_heat_mult(self) * float(stats.get("move_heat", 1.0)))
	if pilot_cam:
		pilot_cam.dash_kick(dir, dash_total * 0.85)
		pilot_cam.add_trauma(0.18)
	PadInputScript.rumble(0.3, 0.2, 0.15)
	dashed.emit(dir)
	return true


func is_dashing() -> bool:
	return dash_timer > 0.0


## 0 at the start of a dash, 1 at its end (1 when not dashing).
func dash_progress() -> float:
	if dash_timer <= 0.0 or dash_total <= 0.0:
		return 1.0
	return clampf(1.0 - dash_timer / dash_total, 0.0, 1.0)


## Share of the peak dash speed at progress u (0..1): full burst at the
## start, easing out to `end_frac` of peak (about run speed) at the end.
static func dash_speed_factor(u: float) -> float:
	var end_frac := ControlsConfig.num("dash", "end_frac", 0.25)
	var k := 1.0 - clampf(u, 0.0, 1.0)
	return end_frac + (1.0 - end_frac) * k * k


func _update_camera_rig(delta: float) -> void:
	if pilot_cam == null:
		return
	zoom.tick(delta, can_zoom())
	pilot_cam.zoom = zoom.value
	var h_speed := Vector2(velocity.x, velocity.z).length()
	# Switching into the headset while looking steeply down eases the view up
	# to the headset's pitch floor instead of snapping.
	var floor_p := _pitch_min()
	if pitch < floor_p:
		pitch = move_toward(pitch, floor_p, 3.0 * delta)
	pilot_cam.update_view(delta, yaw, pitch, h_speed, boosting)  # the dash has its own camera feel (PilotCamera.dash_kick)


## World point under the crosshair (screen centre). The ray starts at the
## active camera's un-shaken view (optics head in headset mode), so both arms
## converge on the crosshair.
func get_aim_point() -> Vector3:
	var view: Transform3D = pilot_cam.aim_transform if pilot_cam else camera.global_transform
	var from := view.origin
	var fwd := -view.basis.z
	var to := from + fwd * AIM_RANGE
	var q := PhysicsRayQueryParameters3D.create(from, to, RAY_MASK, exclude_rids)
	q.collide_with_areas = true
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	last_aim_point = hit["position"] if not hit.is_empty() else to
	return last_aim_point


## Visual only: swing each arm toward the aim point so the barrels visibly
## converge on the crosshair in the headset (muzzles follow, so shots leave
## the barrel tip). Clamped and smoothed.
func _aim_arms(delta: float, aim: Vector3) -> void:
	if not ControlsConfig.flag("camera", "arm_aim", true) or visual_root == null:
		return
	var k := clampf(ControlsConfig.num("camera", "arm_aim_rate", 14.0) * delta, 0.0, 1.0)
	var max_p := ControlsConfig.num("camera", "arm_aim_max_pitch", 0.6)
	var max_y := ControlsConfig.num("camera", "arm_aim_max_yaw", 0.35)
	for slot in ["weapon_l", "weapon_r"]:
		var pv: Node3D = pivots.get(slot)
		if pv == null or not has_weapon(slot):
			continue
		var d := visual_root.to_local(aim) - pv.position
		var flat := Vector2(d.x, d.z).length()
		if flat < 0.3:
			continue
		var want := Vector3(clampf(atan2(d.y, flat), -max_p, max_p), clampf(atan2(-d.x, -d.z), -max_y, max_y), 0.0)
		pv.rotation = pv.rotation.lerp(want, k)


func _relax_arms(delta: float) -> void:
	for slot in ["weapon_l", "weapon_r"]:
		var pv: Node3D = pivots.get(slot)
		if pv and not dead:
			pv.rotation = pv.rotation.lerp(Vector3.ZERO, clampf(delta * 6.0, 0.0, 1.0))


# ------------------------------------------------------- C69 melee magnet
## WeaponSystem asks before bending a swing: headset view only by default
## (weapons.json melee_magnet.first_person_only).
func melee_magnet_active() -> bool:
	if dead or not controls_enabled:
		return false
	if bool(MeleeMagnet.cfg().get("first_person_only", true)) and not is_first_person():
		return false
	return true


## A swing bent toward `target`, which sits `angle` radians off the aim
## (+ = left). Soft-snaps the view part of the way and shows the bracket.
func on_melee_magnet(_slot: String, target: Robot, angle: float) -> void:
	magnet_target = target
	magnet_time = MeleeMagnet.num("bracket_time", 0.45)
	_magnet_yaw_left = angle * clampf(MeleeMagnet.num("aim_snap", 0.5), 0.0, 1.0)


func _tick_melee_magnet(delta: float) -> void:
	magnet_time = maxf(0.0, magnet_time - delta)
	if magnet_time <= 0.0 or (magnet_target != null and not is_instance_valid(magnet_target)):
		magnet_target = null
	if absf(_magnet_yaw_left) < 0.0005:
		_magnet_yaw_left = 0.0
		return
	var step := _magnet_yaw_left * clampf(1.0 - exp(-MeleeMagnet.num("aim_snap_rate", 16.0) * delta), 0.0, 1.0)
	yaw += step
	_magnet_yaw_left -= step


# ---------------------------------------------------------------- camera feel
func _on_weapon_fired_feel(slot: String, _from: Vector3, _to: Vector3) -> void:
	var w := weapon_data(slot)
	var dmg := float(w.get("damage", 10.0))
	var melee := String(w.get("kind", "ranged")) == "melee"
	var kick := dmg * ControlsConfig.num("camera", "recoil_per_damage", 0.0016) + float(w.get("heat", 0.0)) * ControlsConfig.num("camera", "recoil_per_heat", 0.0022)
	if pilot_cam:
		pilot_cam.add_recoil(kick, melee)
	if melee:
		PadInputScript.rumble(0.1, ControlsConfig.num("rumble", "melee_strong", 0.35), ControlsConfig.num("rumble", "fire_duration", 0.12))
	elif dmg >= ControlsConfig.num("rumble", "heavy_fire_damage", 25.0):
		var r := clampf(dmg / 40.0, 0.5, 1.0)
		PadInputScript.rumble(ControlsConfig.num("rumble", "fire_weak", 0.25) * r, ControlsConfig.num("rumble", "fire_strong", 0.55) * r, ControlsConfig.num("rumble", "fire_duration", 0.12))


func _on_damaged_feel(slot: String, _attacker: Robot) -> void:
	if not parts.has(slot):
		return
	var hp := float(parts[slot]["hp"])
	var amount := maxf(0.0, float(_last_hp.get(slot, hp)) - hp)
	_last_hp[slot] = hp
	var ref := ControlsConfig.num("camera", "shake_damage_ref", 30.0)
	var severity := clampf(amount / maxf(1.0, ref), 0.05, 1.5)
	if slot == "chassis" or slot == "core":
		severity *= ControlsConfig.num("camera", "shake_core_mult", 1.7)
	if pilot_cam:
		pilot_cam.add_trauma(clampf(0.25 + severity * 0.45, 0.0, 1.0))
	var rr := clampf(amount / maxf(1.0, ControlsConfig.num("rumble", "damage_ref", 30.0)), 0.2, 1.0)
	PadInputScript.rumble(ControlsConfig.num("rumble", "damage_weak", 0.45) * rr, ControlsConfig.num("rumble", "damage_strong", 0.8) * rr, ControlsConfig.num("rumble", "damage_duration", 0.22))


# ------------------------------------------------------- cargo grid
## Size of the cargo grid in cells.
func cargo_grid_dims() -> Vector2i:
	return InvItems.cargo_dims(cargo_capacity)


## Pads cargo_instances so every cargo part has an instance (tests and old
## code may append bare ids to cargo_parts).
func _sync_cargo_instances() -> void:
	while cargo_instances.size() < cargo_parts.size():
		cargo_instances.append(LootInteract.plain_instance(String(cargo_parts[cargo_instances.size()])))


## Everything in the bag as grid entries (see InvItems).
func cargo_entries() -> Array:
	_sync_cargo_instances()
	var out: Array = []
	var seen := {}
	for i in cargo_parts.size():
		var inst: Dictionary = cargo_instances[i]
		var key := String(inst.get("uid", ""))
		if key == "" or seen.has(key):
			key = "cp_%d" % i
		seen[key] = true
		var id := String(cargo_parts[i])
		out.append({"key": key, "kind": "part", "id": id, "size": InvItems.part_size(id), "ref": inst, "index": i})
	out.append_array(InvItems.item_entries(LootVault.run_items))
	out.append_array(InvItems.attachment_entries(cargo_attachments))
	return out


## The cargo grid as it is now (keeps saved spots, auto-places the rest).
func cargo_bag() -> GridBag:
	var d := cargo_grid_dims()
	var bag := GridBag.build(d.x, d.y, cargo_entries(), cargo_layout)
	cargo_layout = bag.layout_dict()
	return bag


var _bag_cache: GridBag = null
var _bag_cache_sig: int = 0


## Read-only view of the bag, rebuilt only when cargo changes (HUD and
## prompts ask every frame). Never mutate the returned bag.
func _cargo_bag_view() -> GridBag:
	var att_ids: Array = cargo_attachments.map(func(a: Dictionary) -> String: return String(a.get("uid", "")))
	var sig := hash([cargo_parts, cargo_instances.size(), att_ids, LootVault.run_items, cargo_capacity, cargo_layout])
	if _bag_cache == null or sig != _bag_cache_sig:
		_bag_cache = cargo_bag()
		# cargo_bag() may auto-place entries and change the layout: sign after.
		_bag_cache_sig = hash([cargo_parts, cargo_instances.size(), att_ids, LootVault.run_items, cargo_capacity, cargo_layout])
	return _bag_cache


func cargo_cells_text() -> String:
	var bag := _cargo_bag_view()
	return "%d/%d cells" % [bag.used_cells(), bag.total_cells()]


## Full = not even the smallest part fits any more.
func cargo_full() -> bool:
	return not _cargo_bag_view().fits(InvItems.min_part_size())


func can_stow(size: Vector2i) -> bool:
	return _cargo_bag_view().fits(size)


func can_stow_part(id: String) -> bool:
	return can_stow(InvItems.part_size(id))


## How many of `n` valuables fit (stacks fill up before new cells).
func stowable_items(item_id: String, n: int) -> int:
	var bag := cargo_bag()
	var have := int(LootVault.run_items.get(item_id, 0))
	var per := InvItems.stack_size(item_id)
	var room_in_stack := (per - have % per) % per
	var fit := mini(n, room_in_stack)
	var size := InvItems.item_size(item_id)
	var k := 1000
	while fit < n:
		if not bag.add("probe_%d" % k, size):
			break
		k += 1
		fit = mini(n, fit + per)
	return fit


func add_cargo_attachment(att: Dictionary) -> bool:
	var a := att.duplicate(true)
	if String(a.get("uid", "")) == "":
		a["uid"] = Attachments.make(String(a.get("id", "")))["uid"]
	var bag := cargo_bag()
	var size := InvItems.attachment_size(String(a.get("id", "")))
	if not bag.add(String(a["uid"]), size):
		_log("No room in the bag for %s." % Attachments.att_name(String(a.get("id", ""))))
		return false
	a["found"] = true
	cargo_attachments.append(a)
	cargo_layout = bag.layout_dict()
	_log("+ %s [%s mod] stowed" % [Attachments.att_name(String(a["id"])), Attachments.socket_label(String(Attachments.info(String(a["id"])).get("socket", "")))])
	return true


## Rebuilds the robot after a field part swap (FieldSwap.wear): body,
## hitboxes, stats, locomotion feel, camera head height and core ability.
func refit(new_loadout: Dictionary, new_insts: Dictionary, hp_ratios: Dictionary = {}, moved: Dictionary = {}) -> void:
	var old_core := String(loadout.get("core", ""))
	super(new_loadout, new_insts, hp_ratios, moved)
	cargo_capacity = int(stats.get("cargo", cargo_capacity)) + Perks.cargo_bonus()  # progression: Cargo Lattice
	if parts.has("legs"):
		loco_type = String((parts["legs"]["data"] as Dictionary).get("type", "wheels"))
	loco = _locomotion()
	_last_hp.clear()
	for slot in parts:
		_last_hp[slot] = float(parts[slot]["hp"])
	if pilot_cam and pilot_cam.has_method("refit"):
		pilot_cam.call("refit")
	if String(loadout.get("core", "")) != old_core:
		var ab := CoreAbility.of(self)
		if ab:
			remove_child(ab)
			ab.queue_free()
		CoreAbility.attach(self)
	var yard := get_tree().get_first_node_in_group("yard") if is_inside_tree() else null
	if yard != null and yard.has_method("_apply_cooling_to"):
		yard.call("_apply_cooling_to", self)


## Recomputes build stats from the equipped instances (after a mod was
## mounted or removed mid-run). Keeps each part's health ratio.
func refresh_build_stats() -> void:
	var insts: Dictionary = part_instances  # worn instances (field swaps included)
	stats = GameState.compute_stats(loadout, insts)
	var pd: Dictionary = stats.get("part_data", {})
	for slot in parts:
		if not pd.has(slot):
			continue
		var p: Dictionary = parts[slot]
		var ratio := clampf(float(p["hp"]) / maxf(1.0, float(p["max_hp"])), 0.0, 1.0)
		p["data"] = pd[slot]
		p["max_hp"] = float((pd[slot] as Dictionary).get("health", p["max_hp"])) * health_mult
		if not bool(p["destroyed"]):
			p["hp"] = float(p["max_hp"]) * ratio
	cargo_capacity = int(stats.get("cargo", cargo_capacity)) + Perks.cargo_bonus()  # progression: Cargo Lattice
	# Keep the deployment's weather cooling: new base, then re-apply weather.
	set_meta("base_cooling", float(stats.get("cooling", 10.0)))
	var yard := get_tree().get_first_node_in_group("yard") if is_inside_tree() else null
	if yard != null and yard.has_method("_apply_cooling_to"):
		yard.call("_apply_cooling_to", self)


# ------------------------------------------------------- salvage and pickups
func add_cargo(id: String, instance: Dictionary = {}) -> bool:
	var bag := cargo_bag()
	var inst := instance if not instance.is_empty() else LootInteract.plain_instance(id)
	var key := String(inst.get("uid", ""))
	if key == "" or bag.has(key):
		key = "cp_%d" % cargo_parts.size()
	if not bag.add(key, InvItems.part_size(id)):
		_log("No room in the cargo bag for %s. Extract to bank your haul, or drop something (Tab)." % PartDB.part_name(id))
		return false
	cargo_parts.append(id)
	cargo_instances.append(inst)
	cargo_layout = bag.layout_dict()
	_log("+ %s [%s] stowed (%s)" % [PartDB.part_name(id), PartDB.tier_name(id), cargo_cells_text()])
	note_codex_find(id, inst)  # C92: first find logs to the codex
	if not (instance.get("affixes", []) as Array).is_empty():
		_log("    " + Loot.describe_instance(instance))
	return true


## C92: records a part picked up this run in the parts codex (bag, or
## straight into a chassis hold). Your own stash parts swapped off mid-run
## and junkyard bot parts aren't finds. The instance uid stops one copy
## counting twice.
func note_codex_find(id: String, inst: Dictionary) -> void:
	var uid := String(inst.get("uid", ""))
	if bool(inst.get(FieldSwap.JUNK_MARK, false)) or field_owned.has(uid) or not GameState.get_instance(uid).is_empty():
		return
	if PartCodex.note_looted(id, uid):
		_log("    New codex entry: %s (see the Intel Table codex)" % PartDB.part_name(id))


func _nearest_in_group(group: String, max_dist: float) -> Node3D:
	var best: Node3D = null
	var best_d := max_dist
	for n in get_tree().get_nodes_in_group(group):
		var node := n as Node3D
		if node == null or node == self:
			continue
		var d := node.global_position.distance_to(global_position)
		if d < best_d:
			best_d = d
			best = node
	return best


## True when Interact already has a target here (pickup, wreck to strip,
## container or crate). World objects that also listen for Interact (Red Yard
## gates) yield to these so one press only ever drives one thing.
func has_interact_target() -> bool:
	if _nearest_in_group("pickups", pickup_range()) != null:
		return true
	if _nearest_wreck_with_salvage() != null:
		return true
	# Raid-event interactables (supply drops, hack terminals) in reach.
	var ei := get_node_or_null("EventInteract")
	if ei != null and ei.has_method("nearest") and ei.call("nearest") != null:
		return true
	return loot_interact != null and loot_interact.has_target()


## What one press of Interact drives right now, in the order
## _handle_interact uses: world loot (container, crate, door, dig site) when
## it is strictly closer than the nearest pickup and salvageable wreck, else
## the loose pickup, else the wreck. {"kind": "world" | "pickup" | "wreck",
## "node": Node3D}, or {} when none of those is in reach. The HUD control
## hint reads this so it names what E will actually do.
func interact_target() -> Dictionary:
	var pickup := _nearest_in_group("pickups", pickup_range())
	var wreck := _nearest_wreck_with_salvage()
	if loot_interact and can_act():
		var t := loot_interact.world_target(pickup, wreck)
		if t != null:
			return {"kind": "world", "node": t}
	if pickup:
		return {"kind": "pickup", "node": pickup}
	if wreck:
		return {"kind": "wreck", "node": wreck}
	return {}


## Reach for loose pickups (gameplay mods: Mag-Lift Rig widens it).
func pickup_range() -> float:
	return PICKUP_RANGE * ModFx.pickup_range_mult(self)


func _handle_interact(delta: float) -> void:
	prompt_text = ""
	ModFx.pull_pickups(self, delta)  # gameplay mods: Mag-Lift Rig
	_scan_t -= delta
	if _scan_t <= 0.0:
		_scan_t = 0.5
		ModFx.scan_containers(self)  # gameplay mods: Salvage Scanner
	# Auto-collect loose scrap from any nearby wreck.
	for w in get_tree().get_nodes_in_group("wrecks"):
		var wreck := w as Robot
		if wreck and wreck != self and wreck.salvage_scrap > 0 and wreck.global_position.distance_to(global_position) < STRIP_RANGE * ModFx.pickup_range_mult(self):  # gameplay mods: Mag-Lift
			var hot := EnemyDirector.hot_mult(self, "scrap_mult")  # C62: HOT ZONE pays more
			var s := int(round(wreck.take_wreck_scrap() * Perks.mult("wreck_scrap") * hot))  # progression: Scrap Sense
			cargo_scrap += s
			_log("+ %d Scrap salvaged from %s%s" % [s, wreck.display_name, " (HOT ZONE)" if hot != 1.0 else ""])

	var pickup := _nearest_in_group("pickups", pickup_range())
	if loot_interact and loot_interact.handle(delta, pickup, _nearest_wreck_with_salvage()):
		return
	if pickup:
		var pid := String(pickup.get("part_id"))
		var inst: Dictionary = pickup.get("instance") if pickup.get("instance") is Dictionary else {}
		prompt_text = pickup_prompt(pid, inst)
		if not can_stow_part(pid):
			prompt_text = pickup_prompt(pid, inst, cargo_cells_text())
		elif Input.is_action_just_pressed("interact"):
			if add_cargo(pid, inst):
				pickup.queue_free()
		return

	var wreck_node := _nearest_wreck_with_salvage()
	if wreck_node == null:
		strip_progress = 0.0
		return
	# With a HUD: E opens the loot window (wreck parts beside the cargo bag).
	var loot_hud := LootInteract.loot_hud(self)
	if loot_hud != null:
		strip_progress = 0.0
		prompt_text = wreck_prompt(wreck_node)
		if Input.is_action_just_pressed("interact") and can_act():
			loot_hud.call("open_loot", wreck_node)
		return
	if wreck_node.salvage.is_empty():
		strip_progress = 0.0  # only stashed loot left: that needs the loot window
		return
	var next_id := String(wreck_node.salvage[0]["id"])
	if not can_stow_part(next_id):
		prompt_text = "No room for %s (%s). Extract, or drop something [Tab]." % [PartDB.part_name(next_id), cargo_cells_text()]
		strip_progress = 0.0
		return
	if Input.is_action_pressed("interact") and can_act():
		strip_progress += delta * Perks.mult("strip_speed")  # progression: Quick Hands
		prompt_text = "Stripping %s... %d%%" % [PartDB.part_name(next_id), int(strip_progress / STRIP_TIME * 100.0)]
		if strip_progress >= STRIP_TIME:
			strip_progress = 0.0
			var entry := wreck_node.strip_next_entry()
			if not entry.is_empty():
				add_cargo(String(entry["id"]), entry.get("instance", {}))
				RunTracker.notify(self, "strip")  # progression: strip counter
	else:
		strip_progress = 0.0
		prompt_text = "Hold [E] to strip %s (%d part%s left)" % [PartDB.part_name(next_id), wreck_node.salvage.size(), "" if wreck_node.salvage.size() == 1 else "s"]


## The prompt for a dropped part: name and tier, then its affixes on a second
## line. Nothing floats over loot, so this is where the player reads them.
## Pass no_room (the cargo cells text) when it doesn't fit.
static func pickup_prompt(pid: String, inst: Dictionary, no_room: String = "") -> String:
	var tier := A11y.tier_tag(Loot.part_tier(pid))
	var s := "Press [E] to pick up %s (%s)" % [PartDB.part_name(pid), tier]
	if no_room != "":
		s = "No room for %s (%s, %s). [Tab] Inventory" % [PartDB.part_name(pid), tier, no_room]
	var afx := Loot.affix_names(inst)
	return s if afx == "" else s + "\n" + afx


## The prompt for a wreck: what it is and how much it holds, then what makes
## it special: a Jackpot part still inside, or how long your own bot lasts.
static func wreck_prompt(w: Robot) -> String:
	var n := w.salvage.size() + w.stash.size()  # Tyler 12/18: stashed loot counts
	if w.salvage.is_empty() and not w.stash.is_empty():
		return "Press [E] to search %s (your stash, %d item%s)" % [_wreck_name(w), n, "" if n == 1 else "s"]
	var s := "Press [E] to search %s (%d %s%s)" % [_wreck_name(w), n, "part" if w.stash.is_empty() else "item", "" if n == 1 else "s"]
	var rival := w as RivalRobot
	if rival and rival.jackpot and rival.jackpot_left():
		s += "\nJACKPOT: %s inside" % PartDB.part_name(rival.jackpot_part)
	elif w.is_in_group(WreckRecovery.GROUP) and w.has_meta("runs_left"):
		var left := int(w.get_meta("runs_left"))
		s += "\n%d run%s left to recover it" % [left, "" if left == 1 else "s"]
	return s


## What the prompt calls a wreck: "Brute wreck", or your own lost bot.
static func _wreck_name(w: Robot) -> String:
	return "your lost bot" if w.is_in_group(WreckRecovery.GROUP) else "%s wreck" % w.display_name


func _nearest_wreck_with_salvage() -> Robot:
	var best: Robot = null
	var best_d := STRIP_RANGE
	for w in get_tree().get_nodes_in_group("wrecks"):
		var r := w as Robot
		if r == null or r == self or (r.salvage.is_empty() and r.stash.is_empty()):
			continue
		var d := r.global_position.distance_to(global_position)
		if d < best_d:
			best_d = d
			best = r
	return best


func _on_damaged(_slot: String, _attacker: Robot) -> void:
	hit_flash = 0.6


# ------------------------------------------------------- C73 shoulder ram
const ShoulderRamScript := preload("res://scripts/combat/shoulder_ram.gd")
var _shoulder_ram: Node = null


## The limbless fallback (scripts/combat/shoulder_ram.gd), made on first use.
func shoulder_ram() -> Node:
	if _shoulder_ram == null or not is_instance_valid(_shoulder_ram):
		_shoulder_ram = ShoulderRamScript.new(self)
		add_child(_shoulder_ram)
	return _shoulder_ram


## With both arms gone, either fire button charges a shoulder ram instead.
func fire_weapon(slot: String, aim_point: Vector3, extra_spread_deg: float = 0.0) -> void:
	if ShoulderRamScript.arms_gone(self):
		shoulder_ram().try_ram(aim_point)
		return
	super(slot, aim_point, extra_spread_deg)
