class_name HackTerminal
extends Node3D
## A hackable terminal in the world. Hold E (EventInteract) to jack in, then
## win the HackOverlay timing minigame for the reward of its type:
##   scanner   reveal nearby containers and locked crates on the minimap
##   override  shut down the rogue bots around it for a few seconds
##   beacon    call the nearest Red Yard lift for free (no flare, no alert)
##   cache     pop a hidden cache open next to the terminal
##   vault     one of the locks of a Lockdown Vault
##   courier   C59 Courier Uplink: channel to ship one find home
##             (CourierUplink; a dish on a mast behind the console)
## A failed hack locks it out for lockout_seconds. Placed by TerminalPlacer
## or by the LockdownVault event; the RaidEvents director runs the hack.

signal hacked(terminal: HackTerminal)

const GROUP := "hack_terminals"

var terminal_type: String = "scanner"
var display_name: String = "Terminal"
var color: Color = Color(0.35, 0.9, 1.0)
var zone: String = "outer"
var district: String = ""
var seed_value: int = 1
var state: String = "ready"     # ready | locked | done
var lockout: float = 0.0
var director: Node              # RaidEvents
var owner_event: Node = null     # LockdownVault for vault terminals

var _screen_mat: StandardMaterial3D
var _light: OmniLight3D
var _label: Label3D
var _blink: MeshInstance3D
var _t: float = 0.0
var _dish: Node3D                # courier: the dish pivot (turns while shipping)
var channel: float = -1.0        # courier: shipping progress 0..1, -1 = idle
var channel_name: String = ""
var channel_paused: bool = false


static func create(p_type: String, p_seed: int) -> HackTerminal:
	var t := HackTerminal.new()
	t.terminal_type = p_type
	t.seed_value = p_seed if p_seed != 0 else 1
	var info := RaidEventDB.terminal_type(p_type)
	t.display_name = String(info.get("name", p_type.capitalize() + " Terminal"))
	t.color = RaidEventDB.color(info.get("color", null), t.color)
	t.name = "Terminal_" + p_type
	return t


func _ready() -> void:
	add_to_group(GROUP)
	add_to_group("event_interactables")
	_build()
	_refresh()


func _build() -> void:
	var body_col := Color(0.18, 0.2, 0.22)
	RobotBuilder.add_box(self, Vector3(1.0, 0.25, 0.7), Vector3(0, 0.125, 0), Color(0.3, 0.3, 0.28))
	RobotBuilder.add_box(self, Vector3(0.8, 1.15, 0.5), Vector3(0, 0.82, 0), body_col)
	RobotBuilder.add_box(self, Vector3(0.84, 0.08, 0.54), Vector3(0, 1.0, 0), color.darkened(0.35))
	# Angled screen facing +z (front).
	var head := Node3D.new()
	head.position = Vector3(0, 1.5, 0.05)
	head.rotation.x = -0.45
	add_child(head)
	RobotBuilder.add_box(head, Vector3(0.9, 0.6, 0.12), Vector3.ZERO, body_col.lightened(0.1))
	var screen := MeshInstance3D.new()
	var qm := BoxMesh.new()
	qm.size = Vector3(0.74, 0.46, 0.02)
	screen.mesh = qm
	_screen_mat = EventFx.unshaded(color, 1.0, 2.5)
	screen.material_override = _screen_mat
	screen.position = Vector3(0, 0, 0.07)
	head.add_child(screen)
	# Antenna with a blinking tip.
	RobotBuilder.add_box(self, Vector3(0.05, 0.9, 0.05), Vector3(0.32, 1.9, -0.15), Color(0.5, 0.5, 0.5))
	_blink = RobotBuilder.add_sphere(self, 0.08, Vector3(0.32, 2.38, -0.15), color, true)
	_light = EventFx.light(self, color, 6.0, 1.4, Vector3(0, 1.8, 0.6))
	_label = EventFx.label(self, display_name.to_upper(), color, 2.75, 36, 40.0)
	_label.pixel_size = 0.007
	var body := StaticBody3D.new()
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(0.9, 1.6, 0.6)
	cs.shape = bs
	cs.position = Vector3(0, 0.8, 0)
	body.add_child(cs)
	add_child(body)
	if terminal_type == "courier":
		_build_courier(body)


## C59 Courier Uplink: a dish on a braced mast behind the console, a pod
## launcher on the side, hazard-striped footing and a lettered plate, so it
## reads as something different from the other terminals from far away.
func _build_courier(body: StaticBody3D) -> void:
	var steel := Color(0.55, 0.57, 0.6)
	var paint := Color(0.82, 0.84, 0.86)
	_label.position.y = 4.9
	_label.visibility_range_end = 70.0
	# Footing slab with hazard stripes along the front edge.
	RobotBuilder.add_box(self, Vector3(2.4, 0.22, 1.85), Vector3(0, 0.11, -0.38), Color(0.42, 0.41, 0.38))
	for k in 8:
		var col := Color(0.9, 0.72, 0.1) if k % 2 == 0 else Color(0.08, 0.08, 0.08)
		var mi := RobotBuilder.add_box(self, Vector3(0.3, 0.04, 0.12), Vector3(-1.05 + k * 0.3, 0.24, 0.5), col)
		mi.material_override = RobotBuilder.make_mat(col, false, 2.0, "paint")
	# Mast with three braces and bolted base plate.
	var mast_base := Vector3(0, 0.22, -0.55)
	RobotBuilder.add_cylinder(self, 0.32, 0.1, mast_base + Vector3(0, 0.05, 0), Vector3.ZERO, Color(0.3, 0.3, 0.3))
	RobotBuilder.add_rod(self, 0.1, 3.3, mast_base + Vector3(0, 1.65, 0), Vector3.ZERO, steel)
	for k in 3:
		var a := TAU * k / 3.0 + 0.5
		var foot := mast_base + Vector3(cos(a) * 0.7, 0.02, sin(a) * 0.7)
		RobotBuilder.add_strut(self, foot, mast_base + Vector3(0, 1.6, 0), 0.06, steel.darkened(0.2))
		RobotBuilder.add_cylinder(self, 0.06, 0.06, foot + Vector3(0, 0.03, 0), Vector3.ZERO, Color(0.25, 0.25, 0.25))
	# Dish: a shallow bowl on a pivot, tilted up toward the sky over the front.
	_dish = Node3D.new()
	_dish.name = "Dish"
	_dish.position = mast_base + Vector3(0, 3.35, 0)
	add_child(_dish)
	var tilt := Node3D.new()
	tilt.rotation.x = 0.75
	_dish.add_child(tilt)
	var bowl := MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 1.15
	sm.height = 2.3
	sm.is_hemisphere = true
	sm.radial_segments = 28
	sm.rings = 8
	bowl.mesh = sm
	bowl.scale = Vector3(1, 0.32, 1)
	bowl.rotation.x = PI  # open side up
	var bm := RobotBuilder.make_mat(paint, false, 2.0, "paint")
	bm.cull_mode = BaseMaterial3D.CULL_DISABLED
	bowl.material_override = bm
	tilt.add_child(bowl)
	RobotBuilder.add_torus(tilt, 1.08, 1.18, Vector3(0, 0.0, 0), Vector3.ZERO, steel.darkened(0.1))
	for k in 3:
		var a := TAU * k / 3.0
		RobotBuilder.add_strut(tilt, Vector3(cos(a) * 1.05, 0.02, sin(a) * 1.05), Vector3(0, 0.95, 0), 0.035, steel)
	RobotBuilder.add_cylinder(tilt, 0.1, 0.26, Vector3(0, 1.02, 0), Vector3.ZERO, Color(0.2, 0.2, 0.22))
	RobotBuilder.add_cylinder(tilt, 0.22, 0.18, Vector3(0, -0.28, 0), Vector3.ZERO, Color(0.3, 0.3, 0.32))
	# The feed tip is the blinking light on this terminal.
	if _blink:
		_blink.queue_free()
	_blink = RobotBuilder.add_sphere(tilt, 0.09, Vector3(0, 1.2, 0), color, true)
	# Rubber cable from the console down and across to the mast.
	var cable := RobotBuilder.add_strut(self, Vector3(-0.25, 0.3, -0.25), mast_base + Vector3(-0.15, 0.25, 0.1), 0.09, Color(0.08, 0.08, 0.09))
	cable.material_override = RobotBuilder.make_mat(Color(0.08, 0.08, 0.09), false, 2.0, "rubber")
	# Courier pod launcher on the side: a tilted tube on a cradle, with a pod.
	var lz := Node3D.new()
	lz.name = "PodLauncher"
	lz.position = Vector3(0.85, 0.22, -0.45)
	add_child(lz)
	RobotBuilder.add_box(lz, Vector3(0.5, 0.35, 0.6), Vector3(0, 0.18, 0), Color(0.35, 0.37, 0.32))
	var tube := RobotBuilder.add_rod(lz, 0.17, 1.1, Vector3(0, 0.78, -0.1), Vector3(-0.35, 0, 0), Color(0.36, 0.4, 0.44))
	tube.name = "Tube"
	RobotBuilder.add_cone(lz, 0.15, 0.04, 0.25, Vector3(0, 1.36, 0.1), Vector3(-0.35, 0, 0), color, true)
	RobotBuilder.add_torus(lz, 0.16, 0.21, Vector3(0, 0.55, -0.18), Vector3(-0.35 + PI * 0.5, 0, 0), Color(0.9, 0.72, 0.1))
	# Lettered plate on the console's front (diegetic sign).
	var plate := Transform3D(Basis(), Vector3(0, 0.55, 0.26))
	RobotBuilder.add_box(self, Vector3(0.74, 0.22, 0.03), Vector3(0, 0.55, 0.255), Color(0.12, 0.13, 0.15))
	SignKit.on_board(self, plate, Vector2(0.74, 0.22), 0.03, "COURIER UPLINK",
		{"name": "UplinkSign", "font_size": 48, "pixel": 0.004, "color": color.lightened(0.3), "outline": 6})
	var cs2 := CollisionShape3D.new()
	var bs2 := BoxShape3D.new()
	bs2.size = Vector3(0.3, 3.4, 0.3)
	cs2.shape = bs2
	cs2.position = mast_base + Vector3(0, 1.7, 0)
	body.add_child(cs2)


func _process(delta: float) -> void:
	_t += delta
	if state == "locked":
		lockout -= delta
		if lockout <= 0.0:
			state = "ready"
			_refresh()
	if _blink:
		_blink.visible = state != "done" and fmod(_t, 1.2) < 0.6
	if _label:
		_label.visible = not (director != null and director.get("hacking") == self)
	if _dish and channel >= 0.0 and not channel_paused:
		_dish.rotation.y += delta * 1.6
	if terminal_type == "courier" and channel >= 0.0:
		_refresh()


func _refresh() -> void:
	if _screen_mat == null:
		return
	var c := color
	var txt := display_name.to_upper()
	match state:
		"locked":
			c = Color(1.0, 0.2, 0.15)
			txt += "\nLOCKED OUT"
		"done":
			c = Color(0.3, 0.35, 0.35)
			txt += "\nSHIPPED" if terminal_type == "courier" else "\nOFFLINE"
	if terminal_type == "courier" and state == "ready":
		if channel >= 0.0:
			txt += "\n%s %d%%" % ["PAUSED" if channel_paused else "SHIPPING", int(channel * 100.0)]
			if channel_paused:
				c = Color(1.0, 0.6, 0.2)
		else:
			txt += "\nSHIP ONE FIND HOME"
	_screen_mat.albedo_color = c
	_screen_mat.emission = c
	_light.light_color = c
	_light.light_energy = 0.4 if state == "done" else 1.4
	_label.modulate = c.lightened(0.25)
	_label.text = txt


## Courier channel readout (CourierUplink): frac -1 = idle.
func set_channel(frac: float, what: String, paused: bool = false) -> void:
	channel = frac
	channel_name = what
	channel_paused = paused
	_refresh()


func set_state(s: String, lock_seconds: float = 0.0) -> void:
	state = s
	lockout = lock_seconds
	if s == "done":
		remove_from_group("event_interactables")
		hacked.emit(self)
	_refresh()


# ------------------------------------------------ interaction (EventInteract)
func ev_can_interact(_p: Robot) -> bool:
	if terminal_type == "courier" and (channel >= 0.0 or CourierUplink.block_reason(director, _p as PlayerRobot) != ""):
		return false
	return state == "ready" and director != null and not director.is_hacking()


func ev_position() -> Vector3:
	return global_position


func ev_range() -> float:
	return 2.8


func ev_hold_time() -> float:
	return float(RaidEventDB.terminal_cfg().get("hold_seconds", 0.6))


func ev_prompt(progress: float) -> String:
	if state == "locked":
		return "%s locked out (%ds)" % [display_name, ceili(lockout)]
	if terminal_type == "courier":
		if channel >= 0.0:
			return ""  # the HUD objective says what to do while it ships
		var why := CourierUplink.block_reason(director, director.call("_player") as PlayerRobot if director else null)
		if why != "":
			return why
	if progress > 0.0:
		return "Jacking into %s..." % display_name
	return "Hold [E] to hack %s (%s)" % [display_name, reward_text()]


func ev_progress(_p: float) -> void:
	pass


func ev_interact(_p: Robot) -> void:
	if director:
		director.start_hack(self)


func reward_text() -> String:
	match terminal_type:
		"scanner":
			return "reveal nearby loot"
		"override":
			return "shut down nearby bots"
		"beacon":
			return "free lift call"
		"cache":
			return "open a cache"
		"vault":
			return "vault lock"
		"courier":
			var p: PlayerRobot = director.call("_player") as PlayerRobot if director else null
			var e := CourierUplink.pick(p)
			if e.is_empty():
				return "ship one find home"
			var c := CourierUplink.cfg()
			return "ship %s home%s · fee %d Scrap · loud, hold the dish %ds" % [CourierUplink.entry_name(e),
				(" ~%s Cr" % int(e.get("value", 0))) if int(e.get("value", 0)) > 0 else "",
				int(c.get("scrap_cost", 15)), int(c.get("channel_seconds", 14))]
	return "?"
