class_name HackTerminal
extends Node3D
## A hackable terminal in the world. Hold E (EventInteract) to jack in, then
## win the HackOverlay timing minigame for the reward of its type:
##   scanner   reveal nearby containers and locked crates on the minimap
##   override  shut down the rogue bots around it for a few seconds
##   beacon    call the nearest Red Yard lift for free (no flare, no alert)
##   cache     pop a hidden cache open next to the terminal
##   vault     one of the locks of a Lockdown Vault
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
			txt += "\nOFFLINE"
	_screen_mat.albedo_color = c
	_screen_mat.emission = c
	_light.light_color = c
	_light.light_energy = 0.4 if state == "done" else 1.4
	_label.modulate = c.lightened(0.25)
	_label.text = txt


func set_state(s: String, lock_seconds: float = 0.0) -> void:
	state = s
	lockout = lock_seconds
	if s == "done":
		remove_from_group("event_interactables")
		hacked.emit(self)
	_refresh()


# ------------------------------------------------ interaction (EventInteract)
func ev_can_interact(_p: Robot) -> bool:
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
	return "?"
