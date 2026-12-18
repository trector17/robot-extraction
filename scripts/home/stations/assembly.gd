class_name HomeAssembly
extends Node3D
## ROBOT ASSEMBLY (hangar station). A big yellow gantry around a turntable
## dais with your current robot on it; welding arms work on it and a bridge
## trolley drifts overhead. Each mark looks more advanced: Mk I has two floor
## arms, Mk II adds two hanging arms and side light bars, Mk III adds two
## more arms, a halo ring and spinning beacons. The mark sits on a big plate
## on the gantry header together with the highest part tier it fits.
##
## Press Interact to focus on the robot. Press Interact again, click the
## robot or the console's MECH BAY button to open the full mech bay (the
## same garage as the Pilot Bay's public frame: build, workshop, paint,
## inventory, saved loadouts), capped at this mark's part tier. Unplugging
## from the mech bay brings you back to your Base. OPEN STASH is the quick
## shared-inventory panel without leaving the hangar. The upgrade plaque
## raises the assembly's part tier.

const BEAM := 0.32

var slot: HomeStationSlot
var hub: Hub
var mark: int = 1
var height: float = 4.6
var turn: Node3D
var robot_root: Node3D
var arms: Array = []             # robot_arm dicts (+ "phase", "spark_t")
var trolley: Node3D
var beacons: Array[Node3D] = []
var halo: MeshInstance3D
var plaque: HubClickable
var open_button: HubClickable
var mech_button: HubClickable
var robot_click: HubClickable
var mark_label: Label3D
var interact: HubInteractable
var focused: bool = false
var _sig: int = 0
var _t: float = 0.0
var _check_t: float = 0.0


static func build(p_slot: HomeStationSlot, level: int) -> void:
	var a := HomeAssembly.new()
	a.name = "Assembly"
	a.slot = p_slot
	a.hub = p_slot.hub
	a.mark = maxi(1, level)
	p_slot.content.add_child(a)
	a._build()


func mark_name() -> String:
	return String(HomeBase.level_def("assembly", mark).get("name", "Mk %d" % mark))


func _build() -> void:
	height = 4.4 + 0.35 * (mark - 1)
	var half := 2.6
	# Deck: diamond plate with a hazard border.
	HangarKit.box(self, Vector3(5.6, 0.06, 5.6), Vector3(0, 0.03, 0), "grate", Vector3.ZERO, 0.02)
	for s in [-1.0, 1.0]:
		HangarKit.flat(self, Vector3(5.6, 0.012, 0.22), Vector3(0, 0.066, s * 2.69), "hazard")
		HangarKit.flat(self, Vector3(0.22, 0.012, 5.16), Vector3(s * 2.69, 0.066, 0), "hazard")
	# Dais + turntable.
	HangarKit.cyl(self, 1.6, 0.18, Vector3(0, 0.15, 0), "gunmetal", Vector3.ZERO, 32)
	HangarKit.torus(self, 1.5, 1.62, Vector3(0, 0.25, 0), "glow_cyan")
	turn = Node3D.new()
	turn.name = "Turntable"
	turn.position.y = 0.25
	add_child(turn)
	HangarKit.cyl(turn, 1.42, 0.05, Vector3(0, 0.02, 0), "steel", Vector3.ZERO, 32)
	for i in 16:
		var a := TAU * i / 16.0
		HangarKit.flat(turn, Vector3(0.05, 0.01, 0.28), Vector3(sin(a) * 1.22, 0.05, cos(a) * 1.22), "glow_cyan" if i % 4 == 0 else "dark", Vector3(0, a, 0))
	robot_root = Node3D.new()
	robot_root.name = "Robot"
	robot_root.position.y = 0.05
	robot_root.rotation.y = -PI / 2   # faces east, toward the hangar door
	turn.add_child(robot_root)
	_build_frame(half)
	_build_arms(half)
	_build_console()
	plaque = HangarKit.upgrade_plaque(slot, self, Vector3(3.0, 0, 1.7), PI / 2, _tier_effect)
	rebuild_robot()
	robot_click = HubClickable.make(self, Vector3(2.6, 3.2, 2.6), Vector3(0, 1.7, 0), "Your robot: open the mech bay", func(_b: int, _p: Vector3) -> void: open_mech_bay())
	interact = HubInteractable.make("Use Robot Assembly %s (mech bay)" % mark_name(), start, 2.6)
	interact.position = Vector3(3.4, 0, 0)
	add_child(interact)


func _tier_effect(nd: Dictionary) -> String:
	return "fits part tier %d" % int(nd.get("max_tier", 0))


func _build_frame(half: float) -> void:
	var h := height
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			var p := Vector3(sx * half, 0, sz * half)
			HangarKit.box(self, Vector3(0.62, 0.08, 0.62), p + Vector3(0, 0.1, 0), "dark")
			HangarKit.rivets(self, [p + Vector3(0.24, 0.15, 0.24), p + Vector3(-0.24, 0.15, 0.24), p + Vector3(0.24, 0.15, -0.24), p + Vector3(-0.24, 0.15, -0.24)], Vector3.UP, 0.025)
			HangarKit.box(self, Vector3(BEAM, h, BEAM), p + Vector3(0, h / 2.0, 0), "yellow")
			HangarKit.box(self, Vector3(BEAM + 0.04, 0.7, BEAM + 0.04), p + Vector3(0, 0.5, 0), "hazard")
			# Cable conduit down each column.
			HangarKit.cyl(self, 0.04, h - 0.6, p + Vector3(-sx * 0.22, h / 2.0, 0), "dark", Vector3.ZERO, 8)
			for k in 4:
				HangarKit.box(self, Vector3(0.1, 0.05, 0.1), p + Vector3(-sx * 0.22, 0.9 + k * (h - 1.6) / 3.0, 0), "steel")
			# Knee braces.
			HangarKit.strut(self, p + Vector3(0, h - 1.0, 0), p + Vector3(-sx * 0.9, h - 0.12, 0), 0.12, "yellow")
			HangarKit.strut(self, p + Vector3(0, h - 1.0, 0), p + Vector3(0, h - 0.12, -sz * 0.9), 0.12, "yellow")
	# Header beams (the rails the trolley runs on go along X).
	for sz in [-1.0, 1.0]:
		HangarKit.box(self, Vector3(half * 2 + BEAM, 0.4, BEAM), Vector3(0, h + 0.2, sz * half), "yellow")
		HangarKit.flat(self, Vector3(half * 2 - 0.3, 0.05, 0.08), Vector3(0, h + 0.42, sz * half), "steel")
	for sx in [-1.0, 1.0]:
		HangarKit.box(self, Vector3(BEAM, 0.4, half * 2 + BEAM), Vector3(sx * half, h + 0.2, 0), "yellow")
		HangarKit.flat(self, Vector3(0.05, 0.04, half * 2 - 0.4), Vector3(sx * (half - 0.2), h - 0.02, 0), "glow_white")
	# Bridge trolley with a hoist.
	trolley = Node3D.new()
	trolley.name = "Trolley"
	trolley.position = Vector3(0, h + 0.2, 0)
	add_child(trolley)
	HangarKit.box(trolley, Vector3(0.36, 0.3, half * 2 - 0.1), Vector3.ZERO, "gunmetal")
	HangarKit.box(trolley, Vector3(0.6, 0.36, 0.6), Vector3(0, -0.3, 0), "yellow")
	HangarKit.cyl(trolley, 0.16, 0.5, Vector3(0, -0.3, 0), "dark", Vector3(PI / 2, 0, 0), 14)
	HangarKit.cyl(trolley, 0.012, 1.0, Vector3(0, -0.98, 0), "steel", Vector3.ZERO, 6)
	HangarKit.box(trolley, Vector3(0.16, 0.12, 0.08), Vector3(0, -1.52, 0), "yellow")
	HangarKit.torus(trolley, 0.04, 0.09, Vector3(0, -1.66, 0), "chrome", Vector3(PI / 2, 0, 0))
	HangarKit.flat(trolley, Vector3(0.08, 0.04, 0.08), Vector3(0.2, -0.5, 0.31), "glow_amber")
	# Mark plate on the east header, facing the hangar door.
	mark_label = HangarKit.plate(self, Vector2(3.2, 0.62), Vector3(half + 0.2, h + 0.2, 0), "", HangarKit.AMBER, 72, PI / 2)
	mark_label.text = "ROBOT ASSEMBLY  %s" % mark_name().to_upper()
	var sub := HangarKit.label(mark_label.get_parent() as Node3D, Vector3(0, -0.45, 0.02), "FITS PARTS UP TO TIER %d" % int(HomeBase.level_def("assembly", mark).get("max_tier", 0)), HangarKit.CYAN, 40, 0.004)
	sub.name = "TierText"
	# Status lamps and (Mk II+) side light bars, (Mk III) halo + beacons.
	for sz in [-1.0, 1.0]:
		var b := Node3D.new()
		b.position = Vector3(half, h + 0.5, sz * half)
		add_child(b)
		HangarKit.cyl(b, 0.09, 0.08, Vector3.ZERO, "dark", Vector3.ZERO, 12)
		HangarKit.cyl(b, 0.07, 0.14, Vector3(0, 0.1, 0), "glow_amber", Vector3.ZERO, 12)
		if mark >= 3:
			HangarKit.flat(b, Vector3(0.02, 0.1, 0.14), Vector3(0.07, 0.1, 0), "chrome")
			beacons.append(b)
	if mark >= 2:
		for sz in [-1.0, 1.0]:
			for k in 3:
				var y := 1.2 + k * 0.9
				HangarKit.flat(self, Vector3(0.06, 0.5, 0.06), Vector3(-half, y, sz * (half - 0.2)), "glow_cyan")
				HangarKit.flat(self, Vector3(0.06, 0.5, 0.06), Vector3(half, y, sz * (half - 0.2)), "glow_cyan")
	if mark >= 3:
		halo = HangarKit.torus(self, 1.9, 2.0, Vector3(0, h - 0.6, 0), HangarKit.glow(HangarKit.CYAN, 2.0))
		for k in 4:
			var a := TAU * k / 4.0 + PI / 4
			HangarKit.strut(self, Vector3(cos(a) * 1.95, h - 0.6, sin(a) * 1.95), Vector3(cos(a) * 2.5, h, sin(a) * 2.5), 0.06, "steel")


func _build_arms(half: float) -> void:
	# [mount position, ceiling?, tool]
	var mounts: Array = [
		[Vector3(0, 0.06, -2.05), false, "torch"],
		[Vector3(0, 0.06, 2.05), false, "torch"],
	]
	if mark >= 2:
		mounts.append([Vector3(-1.2, height + 0.0, -half + 0.05), true, "gripper"])
		mounts.append([Vector3(-1.2, height + 0.0, half - 0.05), true, "torch"])
	if mark >= 3:
		mounts.append([Vector3(-2.05, 0.06, 0), false, "probe"])
		mounts.append([Vector3(1.2, height + 0.0, -half + 0.05), true, "torch"])
	for i in mounts.size():
		var m: Array = mounts[i]
		var pos: Vector3 = m[0]
		var ceiling: bool = m[1]
		var arm := HangarKit.robot_arm(self, pos, 1.05 if not ceiling else 0.9, 0.9, String(m[2]), "yellow" if i % 2 == 0 else HangarKit.painted(Color(0.85, 0.5, 0.12)))
		var root: Node3D = arm["root"]
		if ceiling:
			root.rotation.z = PI   # hang from the header beam
		# Face the robot: local +Z toward the dais centre.
		var to := -pos
		to.y = 0
		var yaw := atan2(to.x, to.z)
		if ceiling:
			yaw = atan2(-to.x, to.z)
		arm["base_yaw"] = yaw
		arm["phase"] = float(i) * 1.7
		arm["spark_t"] = 0.4 + float(i) * 0.35
		arm["ceiling"] = ceiling
		arms.append(arm)
	_pose_arms(0.0)


func _build_console() -> void:
	# Stash console at the east edge, angled toward the door.
	var c := Node3D.new()
	c.name = "Console"
	c.position = Vector3(3.0, 0, -1.7)
	c.rotation.y = PI / 2
	add_child(c)
	HangarKit.box(c, Vector3(0.9, 0.1, 0.6), Vector3(0, 0.05, 0), "dark")
	HangarKit.box(c, Vector3(0.7, 0.9, 0.42), Vector3(0, 0.55, -0.04), "paint")
	HangarKit.flat(c, Vector3(0.72, 0.04, 0.02), Vector3(0, 0.35, 0.18), "hazard")
	var top := Node3D.new()
	top.position = Vector3(0, 1.05, 0.02)
	top.rotation.x = -0.6
	c.add_child(top)
	HangarKit.box(top, Vector3(0.86, 0.5, 0.08), Vector3.ZERO, "gunmetal")
	HangarKit.flat(top, Vector3(0.74, 0.3, 0.01), Vector3(0, 0.06, 0.045), "screen")
	HangarKit.label(top, Vector3(0, 0.12, 0.055), "MECH BAY  ·  STASH\nassembly %s ready" % mark_name(), Color(0.05, 0.12, 0.16), 26, 0.0022).outline_size = 0
	# Left button (cyan): full mech bay. Right button (green): quick stash.
	var mbtn := HangarKit.cyl(top, 0.08, 0.05, Vector3(-0.2, -0.15, 0.05), HangarKit.glow(HangarKit.CYAN, 2.2), Vector3(PI / 2, 0, 0), 16)
	HangarKit.torus(top, 0.08, 0.105, Vector3(-0.2, -0.15, 0.045), "chrome", Vector3(PI / 2, 0, 0))
	var btn := HangarKit.cyl(top, 0.08, 0.05, Vector3(0.2, -0.15, 0.05), HangarKit.glow(HangarKit.GREEN, 2.2), Vector3(PI / 2, 0, 0), 16)
	HangarKit.torus(top, 0.08, 0.105, Vector3(0.2, -0.15, 0.045), "chrome", Vector3(PI / 2, 0, 0))
	var mlab := HangarKit.label(c, Vector3(0, 1.85, 0.0), "OPEN MECH BAY", HangarKit.CYAN, 44, 0.004)
	mlab.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	var lab := HangarKit.label(c, Vector3(0, 1.55, 0.0), "OPEN STASH", HangarKit.GREEN, 36, 0.004)
	lab.billboard = BaseMaterial3D.BILLBOARD_FIXED_Y
	mech_button = HubClickable.make(c, Vector3(0.45, 1.1, 0.7), Vector3(-0.22, 1.05, 0), "OPEN MECH BAY: build, paint and swap parts (tier %d cap)" % HomeBase.max_part_tier(), func(_b: int, _p: Vector3) -> void: open_mech_bay())
	mech_button.highlight = mbtn
	mech_button.highlight_color = HangarKit.CYAN
	open_button = HubClickable.make(c, Vector3(0.45, 1.1, 0.7), Vector3(0.22, 1.05, 0), "OPEN STASH: fit parts in the hangar", func(_b: int, _p: Vector3) -> void: open_assembly())
	open_button.highlight = btn
	open_button.highlight_color = HangarKit.GREEN


# -------------------------------------------------------------- the robot
func rebuild_robot() -> void:
	for c in robot_root.get_children():
		c.free()
	var lo: Dictionary = GameState.loadout
	var info := RobotBuilder.build(robot_root, lo, "player")
	RobotPaint.paint_pilot(robot_root, lo)
	var bs: Vector3 = info.get("body_size", Vector3(1.5, 2.0, 1.5))
	var k := minf(1.35, minf(3.0 / maxf(bs.y, 0.1), 2.6 / maxf(maxf(bs.x, bs.z), 0.1)))
	robot_root.scale = Vector3.ONE * k
	_sig = _loadout_sig()


func _loadout_sig() -> int:
	return hash([GameState.loadout, Customize.robot_paint])


# ------------------------------------------------------------------ focus
func start() -> void:
	if hub == null or hub.is_focused():
		return
	rebuild_robot()
	HangarKit.refresh_plaque(plaque, "assembly", _tier_effect)
	focused = true
	hub.focus_view(self, focus_xform(), "E / click the robot: mech bay   OPEN STASH: quick swap   Upgrade at the plaque   A / D  turn   Esc  back", _on_exit, 1.0)


func focus_xform() -> Transform3D:
	return Hub.view(to_global(Vector3(6.4, 2.9, 0.9)), to_global(Vector3(0.6, 1.5, 0.0)))


func _on_exit() -> void:
	focused = false


## Equip from the same stash used by the Mech Bay while staying at home.
func open_assembly() -> void:
	if hub == null or hub.focus_owner != self or hub.is_panel_open():
		return
	HubState.bump_stat("assembly_opened")
	hub.end_focus(0.0)
	var screen := InventoryScreen.new().setup_home_hangar()
	screen.closed.connect(hub.close_panel)
	screen.closed.connect(_refresh_robot_after_stash)
	hub.open_panel(screen)


## Opens the full mech bay (the shared garage scene), just like the Pilot
## Bay's public frame. Fitting is capped by HomeBase.max_part_tier(), which
## includes this assembly's mark. Unplugging returns to the Base spawn.
func open_mech_bay() -> void:
	if hub == null or hub.is_panel_open():
		return
	if hub.is_focused() and hub.focus_owner != self:
		return
	HubState.bump_stat("assembly_mech_bay")
	hub.announce("MECH BAY ONLINE  ·  TIER %d" % HomeBase.max_part_tier(), 1.6, HubUI.CYAN)
	for arm in arms:
		HubBaseKit.sparks(self, to_local((arm["tip"] as Node3D).global_position), Color(0.6, 0.85, 1.0), 14)
	if hub.is_focused():
		hub.end_focus(0.0)
	GameState.request_scene("garage")


func _refresh_robot_after_stash() -> void:
	if _loadout_sig() != _sig:
		rebuild_robot()


func _unhandled_input(event: InputEvent) -> void:
	if hub == null or hub.focus_owner != self:
		return
	if event.is_action_pressed("interact"):
		get_viewport().set_input_as_handled()
		open_mech_bay()


# -------------------------------------------------------------- animation
func _process(delta: float) -> void:
	_t += delta
	if focused and hub and hub.focus_owner == self:
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			turn.rotation.y -= delta * 1.4
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			turn.rotation.y += delta * 1.4
	else:
		turn.rotation.y += delta * 0.12
	_check_t -= delta
	if _check_t <= 0.0:
		_check_t = 1.0
		if _loadout_sig() != _sig:
			rebuild_robot()
	_pose_arms(delta)
	if trolley:
		trolley.position.x = sin(_t * 0.25) * 1.6
	if halo:
		halo.position.y = height - 0.6 + sin(_t * 0.8) * 0.15
		(halo.material_override as StandardMaterial3D).emission_energy_multiplier = 1.6 + sin(_t * 2.0) * 0.6
	for b in beacons:
		b.rotation.y += delta * 4.0


func _near() -> bool:
	if hub == null or hub.pilot == null:
		return false
	return focused or hub.pilot.global_position.distance_to(global_position) < 14.0


func _pose_arms(delta: float) -> void:
	var near := _near()
	for arm in arms:
		var ph: float = arm["phase"]
		var s := _t * 0.9 + ph
		(arm["yaw"] as Node3D).rotation.y = float(arm["base_yaw"]) + sin(s * 0.7) * 0.35
		(arm["shoulder"] as Node3D).rotation.x = 0.55 + sin(s) * 0.15
		(arm["elbow"] as Node3D).rotation.x = 1.0 + sin(s * 1.3 + 0.5) * 0.25
		(arm["wrist"] as Node3D).rotation.x = 0.4 + sin(s * 2.1) * 0.2
		# Welding: the tip flickers and throws sparks while "on the weld".
		var welding := sin(s * 1.6) > 0.2
		var g: StandardMaterial3D = arm["glow"]
		g.emission_energy_multiplier = (3.0 + randf() * 5.0) if welding else 0.4
		if welding and near and delta > 0.0:
			arm["spark_t"] = float(arm["spark_t"]) - delta
			if float(arm["spark_t"]) <= 0.0:
				arm["spark_t"] = 0.5 + randf() * 0.5
				var tip: Node3D = arm["tip"]
				HubBaseKit.sparks(self, to_local(tip.global_position), Color(0.6, 0.85, 1.0), 14)
