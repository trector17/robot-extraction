class_name HubBaseCoffee
extends Node3D
## Coffee corner on the west wall. Press E to lean in over the counter;
## click the machine to brew: it hums, a cup drops onto the tray, coffee
## streams in and the cup fills and steams. Click the cup to drink it (it
## lifts toward you, drains, and goes back on the rack). Every cup counts
## towards HubState.stats["base_coffee"].

signal brewed
signal drank

const POS := Vector3(-13.25, 0, 31)
const T_BREW := 3.6
const T_DRINK := 1.4
const CUP_Y := 1.08
const FILL_H := 0.1

var hub: Hub
var state: String = "idle"   # idle | brewing | ready | drinking
var speed: float = 1.0
var progress: float = 0.0
var machine: Node3D
var machine_click: HubClickable
var cup_click: HubClickable
var cup: Node3D
var liquid: MeshInstance3D
var stream: MeshInstance3D
var steam: CPUParticles3D
var cup_steam: CPUParticles3D
var status: Label3D
var tally: Label3D
var lamp_mat: StandardMaterial3D
var body_mesh: MeshInstance3D
var _t: float = 0.0
var _focused: bool = false


func setup(p_hub: Hub, _room: Node3D) -> void:
	hub = p_hub
	position = POS
	rotation.y = PI / 2   # local +Z faces into the room (+X)
	# Counter with a worn top, cabinet doors and a kick strip.
	Hub.solid_box(self, Vector3(2.8, 0.95, 0.8), Vector3(0, 0.475, 0), Color(0.22, 0.2, 0.19))
	RobotBuilder.add_box(self, Vector3(2.9, 0.06, 0.86), Vector3(0, 0.98, 0.02), Color(0.42, 0.4, 0.38))
	for x in [-0.9, 0.0, 0.9]:
		RobotBuilder.add_box(self, Vector3(0.82, 0.7, 0.02), Vector3(x, 0.5, 0.41), Color(0.26, 0.24, 0.23))
		RobotBuilder.add_box(self, Vector3(0.18, 0.03, 0.03), Vector3(x + 0.25, 0.75, 0.43), Color(0.6, 0.6, 0.62))
	RobotBuilder.add_box(self, Vector3(2.8, 0.05, 0.02), Vector3(0, 0.06, 0.41), HubUI.ACCENT.darkened(0.4), true)
	# The machine.
	machine = Node3D.new()
	machine.position = Vector3(-0.35, 1.01, -0.05)
	add_child(machine)
	body_mesh = RobotBuilder.add_box(machine, Vector3(0.5, 0.62, 0.42), Vector3(0, 0.31, -0.02), Color(0.16, 0.16, 0.18))
	RobotBuilder.add_box(machine, Vector3(0.52, 0.06, 0.44), Vector3(0, 0.62, -0.02), Color(0.55, 0.56, 0.6))
	RobotBuilder.add_box(machine, Vector3(0.4, 0.16, 0.08), Vector3(0, 0.42, 0.21), Color(0.1, 0.1, 0.12))   # head
	RobotBuilder.add_cylinder(machine, 0.025, 0.06, Vector3(0, 0.32, 0.22), Vector3.ZERO, Color(0.6, 0.6, 0.62))   # spout
	RobotBuilder.add_box(machine, Vector3(0.36, 0.03, 0.22), Vector3(0, 0.015, 0.2), Color(0.35, 0.36, 0.4))      # drip tray
	for i in 4:
		RobotBuilder.add_box(machine, Vector3(0.32, 0.004, 0.012), Vector3(0, 0.032, 0.12 + i * 0.05), Color(0.2, 0.2, 0.22))
	# Bean hopper (glass) on top.
	RobotBuilder.add_cylinder(machine, 0.1, 0.18, Vector3(0.12, 0.74, -0.08), Vector3.ZERO, Color(0.35, 0.22, 0.12))
	var lamp := MeshInstance3D.new()
	var lm := SphereMesh.new()
	lm.radius = 0.018
	lm.height = 0.036
	lamp.mesh = lm
	lamp.position = Vector3(0.17, 0.53, 0.2)
	lamp_mat = HubBaseKit.glow_mat(HubUI.GOOD, 2.0)
	lamp.material_override = lamp_mat
	machine.add_child(lamp)
	status = HubBaseKit.label(machine, Vector3(-0.08, 0.53, 0.212), "READY", HubUI.GOOD, 26, 0.0016)
	HubBaseKit.label(machine, Vector3(0, 0.66, 0.235), "BREWBOT 9", Color(0.85, 0.85, 0.9), 22, 0.0015)
	machine_click = HubClickable.make(machine, Vector3(0.52, 0.66, 0.46), Vector3(0, 0.32, 0), "Brew a cup", func(_b: int, _p: Vector3) -> void: brew())
	machine_click.highlight = body_mesh
	stream = HubFX.box(machine, Vector3(0.012, 1.0, 0.012), Vector3(0, 0.2, 0.22), Color(0.3, 0.17, 0.08))
	stream.visible = false
	steam = HubBaseKit.steam(machine, Vector3(0, 0.66, -0.1), 1.6)
	# The cup (lives on the rack until brewing starts).
	cup = Node3D.new()
	add_child(cup)
	var mug := RobotBuilder.add_cylinder(cup, 0.045, 0.1, Vector3(0, 0.05, 0), Vector3.ZERO, Color(0.92, 0.92, 0.9))
	RobotBuilder.add_box(cup, Vector3(0.02, 0.05, 0.03), Vector3(0.055, 0.05, 0), Color(0.92, 0.92, 0.9))
	RobotBuilder.add_box(cup, Vector3(0.06, 0.012, 0.002), Vector3(0, 0.06, 0.046), HubUI.ACCENT, true)
	liquid = RobotBuilder.add_cylinder(cup, 0.04, 1.0, Vector3(0, 0.0, 0), Vector3.ZERO, Color(0.25, 0.13, 0.06))
	_set_fill(0.0)
	cup_steam = HubBaseKit.steam(cup, Vector3(0, 0.11, 0), 0.8)
	cup_click = HubClickable.make(cup, Vector3(0.16, 0.16, 0.16), Vector3(0, 0.05, 0), "Drink", func(_b: int, _p: Vector3) -> void: drink())
	cup_click.highlight = mug
	cup_click.enabled = false
	_rack_cup()
	# Rack of spare mugs, a sugar jar and a cup tally on the wall.
	for i in 3:
		RobotBuilder.add_cylinder(self, 0.045, 0.1, Vector3(0.5 + i * 0.13, 1.06, -0.2), Vector3.ZERO, [Color(0.85, 0.3, 0.25), Color(0.3, 0.55, 0.85), Color(0.9, 0.85, 0.4)][i])
	RobotBuilder.add_cylinder(self, 0.06, 0.14, Vector3(0.95, 1.08, 0.05), Vector3.ZERO, Color(0.85, 0.85, 0.8))
	RobotBuilder.add_box(self, Vector3(1.0, 0.6, 0.03), Vector3(0.75, 1.75, -0.38), Color(0.12, 0.14, 0.12))
	tally = HubBaseKit.label(self, Vector3(0.75, 1.78, -0.36), "", Color(0.92, 0.92, 0.85), 34, 0.0025)
	HubBaseKit.label(self, Vector3(0.75, 1.98, -0.36), "CUPS", Color(0.92, 0.92, 0.85), 26, 0.0025)
	_update_tally()
	var lamp_l := Hub.light(self, Vector3(0, 2.4, 0.9), Color(1.0, 0.8, 0.55), 1.4, 4.5)
	lamp_l.shadow_enabled = false
	RobotBuilder.add_box(self, Vector3(2.6, 0.02, 0.06), Vector3(0, 2.2, -0.2), Color(1.0, 0.85, 0.6), true)
	var it := HubInteractable.make("Make a coffee", start, 2.2)
	it.position = Vector3(-0.2, 0, 1.0)
	add_child(it)


func start() -> void:
	if hub.is_focused():
		return
	_focused = true
	hub.focus_view(self, Hub.view(to_global(Vector3(0.35, 1.78, 1.55)), to_global(Vector3(-0.1, 1.2, 0))),
		"Click the machine to brew   Click the cup to drink   E  brew / drink   Esc  back", func() -> void: _focused = false, 0.8)


func _unhandled_input(event: InputEvent) -> void:
	if hub == null or hub.focus_owner != self:
		return
	if event.is_action_pressed("interact") or (event is InputEventKey and event.pressed and (event as InputEventKey).keycode == KEY_SPACE):
		get_viewport().set_input_as_handled()
		if state == "idle":
			brew()
		elif state == "ready":
			drink()


func brew() -> bool:
	if state != "idle":
		return false
	state = "brewing"
	progress = 0.0
	machine_click.enabled = false
	cup.position = Vector3(-0.35, CUP_Y, 0.15)
	cup.rotation = Vector3.ZERO
	_set_fill(0.0)
	steam.emitting = true
	status.text = "BREWING"
	status.modulate = HubUI.ACCENT
	HubFX.float_text(self, Vector3(-0.35, 1.8, 0.1), "*whirr*", Color(0.9, 0.9, 0.95), 30, 0.2, 1.2)
	return true


func drink() -> bool:
	if state != "ready":
		return false
	state = "drinking"
	progress = 0.0
	cup_click.enabled = false
	return true


func _process(delta: float) -> void:
	_t += delta
	var dt := delta * speed
	match state:
		"idle":
			lamp_mat.emission_energy_multiplier = 1.5 + 0.5 * sin(_t * 2.0)
		"brewing":
			progress = minf(1.0, progress + dt / T_BREW)
			machine.position.x = -0.35 + sin(_t * 70.0) * 0.002   # grinder buzz
			var pour := progress > 0.25
			stream.visible = pour and progress < 0.97
			stream.scale.y = 0.12
			stream.position.y = 0.23
			_set_fill(clampf((progress - 0.25) / 0.72, 0.0, 1.0))
			lamp_mat.albedo_color = HubUI.ACCENT
			lamp_mat.emission = HubUI.ACCENT
			lamp_mat.emission_energy_multiplier = 1.0 + 2.0 * absf(sin(_t * 8.0))
			status.text = "BREWING %d%%" % int(progress * 100.0)
			if progress >= 1.0:
				machine.position.x = -0.35
				stream.visible = false
				steam.emitting = false
				cup_steam.emitting = true
				state = "ready"
				cup_click.enabled = true
				status.text = "ENJOY"
				status.modulate = HubUI.GOOD
				lamp_mat.albedo_color = HubUI.GOOD
				lamp_mat.emission = HubUI.GOOD
				HubFX.float_text(self, Vector3(-0.35, 1.95, 0.15), "ding!", HubUI.GOOD, 34, 0.25, 1.2)
				brewed.emit()
		"drinking":
			progress = minf(1.0, progress + dt / T_DRINK)
			var lift := sin(progress * PI)
			cup.position = Vector3(-0.35, CUP_Y, 0.15).lerp(Vector3(-0.1, 1.42, 0.55), lift)
			cup.rotation.x = -0.9 * smoothstep(0.25, 0.6, progress) * lift
			_set_fill(1.0 - smoothstep(0.3, 0.75, progress))
			if progress >= 1.0:
				cup_steam.emitting = false
				_rack_cup()
				state = "idle"
				machine_click.enabled = true
				status.text = "READY"
				HubState.bump_stat("base_coffee")
				_update_tally()
				var msgs := ["Ahh. Systems nominal.", "Hot. Good.", "Caffeine linked.", "Tastes like scrap. Perfect."]
				hub.announce(msgs[int(HubState.stats.get("base_coffee", 0)) % msgs.size()], 1.8, Color(0.95, 0.85, 0.7))
				drank.emit()


func _set_fill(f: float) -> void:
	var h := maxf(0.001, FILL_H * 0.85 * f)
	liquid.scale = Vector3(1, h, 1)
	liquid.position.y = 0.008 + h / 2
	liquid.visible = f > 0.01


func _rack_cup() -> void:
	cup.position = Vector3(0.37, 1.01, 0.18)
	cup.rotation = Vector3.ZERO
	_set_fill(0.0)


func _update_tally() -> void:
	var n := int(HubState.stats.get("base_coffee", 0))
	var groups := ""
	for i in mini(n, 25):
		groups += "|" if (i + 1) % 5 != 0 else "/ "
	tally.text = groups if n <= 25 else groups + " +%d" % (n - 25)
	if n == 0:
		tally.text = "-"
