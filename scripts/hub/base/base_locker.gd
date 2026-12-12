class_name HubBaseLocker
extends Node3D
## Personal locker on the east wall with your callsign on a stamped plate.
## Press E to step up to it; click the door to swing it open: inside hang
## your jacket (in your jacket colour) and a spare headset (your visor
## colour), with a photo of your robot and a service card of your career.

const POS := Vector3(13.35, 0, 17.0)
const OPEN_ANGLE := -1.95

var hub: Hub
var door: Node3D
var door_click: HubClickable
var is_open: bool = false
var plate: Label3D
var card: Label3D
var jacket_mat: StandardMaterial3D
var visor_mat: StandardMaterial3D
var inside_mat: StandardMaterial3D


func setup(p_hub: Hub, _room: Node3D) -> void:
	hub = p_hub
	position = POS
	rotation.y = -PI / 2   # local +Z faces into the room (-X)
	var steel := Color(0.3, 0.36, 0.42)
	var w := 0.95
	var h := 2.1
	var d := 0.6
	# Carcass: back, sides, top, bottom (open front).
	Hub.solid_box(self, Vector3(w, h, 0.04), Vector3(0, h / 2, -d / 2), steel.darkened(0.3))
	for sx in [-1, 1]:
		RobotBuilder.add_box(self, Vector3(0.04, h, d), Vector3(sx * w / 2, h / 2, 0), steel)
	RobotBuilder.add_box(self, Vector3(w, 0.04, d), Vector3(0, h, 0), steel)
	RobotBuilder.add_box(self, Vector3(w, 0.1, d), Vector3(0, 0.05, 0), steel.darkened(0.2))
	RobotBuilder.add_box(self, Vector3(w - 0.08, 0.03, d - 0.06), Vector3(0, 1.65, -0.01), steel.darkened(0.1))   # shelf
	RobotBuilder.add_box(self, Vector3(w - 0.08, 0.02, 0.02), Vector3(0, 1.5, -0.05), Color(0.7, 0.7, 0.72))     # rail
	# Contents.
	inside_mat = HubBaseKit.glow_mat(Color(0.9, 0.95, 1.0), 0.0)
	var strip := MeshInstance3D.new()
	var sb := BoxMesh.new()
	sb.size = Vector3(w - 0.1, 0.015, 0.03)
	strip.mesh = sb
	strip.position = Vector3(0, h - 0.04, 0.2)
	strip.material_override = inside_mat
	add_child(strip)
	var jacket_col := HubState.jacket_color()
	var jk := Node3D.new()
	jk.position = Vector3(-0.1, 1.48, -0.05)
	add_child(jk)
	RobotBuilder.add_box(jk, Vector3(0.02, 0.06, 0.02), Vector3(0, 0, 0), Color(0.7, 0.7, 0.72))
	RobotBuilder.add_box(jk, Vector3(0.38, 0.03, 0.04), Vector3(0, -0.05, 0), Color(0.6, 0.6, 0.62))
	var body := RobotBuilder.add_box(jk, Vector3(0.4, 0.6, 0.12), Vector3(0, -0.38, 0), jacket_col)
	jacket_mat = body.material_override as StandardMaterial3D
	for sx in [-1, 1]:
		RobotBuilder.add_box(jk, Vector3(0.1, 0.52, 0.1), Vector3(sx * 0.24, -0.34, 0), jacket_col.darkened(0.12))
	RobotBuilder.add_box(jk, Vector3(0.02, 0.5, 0.125), Vector3(0, -0.38, 0.001), Color(0.12, 0.12, 0.12))
	# Spare headset on the shelf.
	RobotBuilder.add_box(self, Vector3(0.3, 0.05, 0.25), Vector3(0.18, 1.7, -0.05), Color(0.12, 0.12, 0.14))
	var vis := RobotBuilder.add_box(self, Vector3(0.3, 0.06, 0.04), Vector3(0.18, 1.71, 0.08), HubState.visor_color(), true)
	visor_mat = vis.material_override as StandardMaterial3D
	# Boots and a photo of the robot.
	for bx in [0.12, 0.28]:
		RobotBuilder.add_box(self, Vector3(0.12, 0.12, 0.26), Vector3(bx, 0.16, -0.02), Color(0.1, 0.1, 0.1))
	# Door on a hinge at the left edge (seen from the front).
	door = Node3D.new()
	door.position = Vector3(-w / 2, 0, d / 2)
	add_child(door)
	var panel := RobotBuilder.add_box(door, Vector3(w, h - 0.02, 0.03), Vector3(w / 2, h / 2, 0.015), steel.lightened(0.05))
	for i in 5:
		RobotBuilder.add_box(door, Vector3(0.4, 0.02, 0.01), Vector3(w / 2, 1.85 - i * 0.05, 0.034), Color(0.12, 0.13, 0.15))
	RobotBuilder.add_box(door, Vector3(0.04, 0.22, 0.04), Vector3(w - 0.1, 1.05, 0.05), Color(0.7, 0.7, 0.72))
	RobotBuilder.add_box(door, Vector3(0.52, 0.14, 0.01), Vector3(w / 2, 1.5, 0.035), Color(0.75, 0.7, 0.45))
	plate = HubBaseKit.label(door, Vector3(w / 2, 1.5, 0.042), "", Color(0.15, 0.12, 0.08), 44, 0.0022)
	plate.outline_size = 0
	# Stickers.
	RobotBuilder.add_box(door, Vector3(0.14, 0.14, 0.006), Vector3(0.3, 0.9, 0.034), HubUI.ACCENT, true).rotation.z = 0.2
	RobotBuilder.add_box(door, Vector3(0.16, 0.08, 0.006), Vector3(0.62, 0.7, 0.034), HubUI.CYAN.darkened(0.2), true).rotation.z = -0.15
	HubBaseKit.label(door, Vector3(0.62, 0.7, 0.04), "LINK OR\nBUST", Color(0.05, 0.1, 0.12), 18, 0.0016).outline_size = 0
	# Inside of the door: a photo of your robot and your service card.
	var inner := Node3D.new()
	inner.position = Vector3(w / 2, 0, -0.004)
	inner.rotation.y = PI
	door.add_child(inner)
	RobotBuilder.add_box(inner, Vector3(0.3, 0.22, 0.004), Vector3(0, 1.55, 0), Color(0.95, 0.95, 0.92))
	RobotBuilder.add_box(inner, Vector3(0.26, 0.16, 0.005), Vector3(0, 1.57, 0.001), Color(0.25, 0.35, 0.45))
	RobotBuilder.add_box(inner, Vector3(0.07, 0.08, 0.006), Vector3(0, 1.55, 0.002), HubUI.ACCENT)
	RobotBuilder.add_box(inner, Vector3(0.11, 0.03, 0.006), Vector3(0, 1.5, 0.002), Color(0.2, 0.2, 0.22))
	RobotBuilder.add_box(inner, Vector3(0.46, 0.34, 0.004), Vector3(0, 1.12, 0), Color(0.85, 0.82, 0.7))
	card = HubBaseKit.label(inner, Vector3(0, 1.12, 0.004), "", Color(0.12, 0.1, 0.08), 26, 0.0016)
	card.outline_size = 0
	HubFX.box(inner, Vector3(0.36, 0.5, 0.004), Vector3(0, 0.55, 0), Color(0.55, 0.62, 0.7), 0.15)   # little mirror
	door_click = HubClickable.make(door, Vector3(w, h - 0.1, 0.08), Vector3(w / 2, h / 2, 0.03), "Open locker", func(_b: int, _p: Vector3) -> void: toggle())
	door_click.highlight = panel
	refresh()
	var it := HubInteractable.make("Open your locker", start, 2.0)
	it.position = Vector3(0, 0, 1.0)
	add_child(it)
	HubState.profile_changed.connect(refresh)


func refresh() -> void:
	plate.text = String(HubState.profile.get("callsign", "PILOT")).to_upper()
	if jacket_mat:
		jacket_mat.albedo_color = HubState.jacket_color()
	if visor_mat:
		visor_mat.albedo_color = HubState.visor_color()
		visor_mat.emission = HubState.visor_color()
	card.text = "SERVICE CARD\n%s\nruns %d  extracts %d\nfame %d  links %d" % [
		String(HubState.profile.get("callsign", "")), GameState.runs, GameState.extracts,
		HubState.fame, int(HubState.stats.get("rig_links", 0))]


func start() -> void:
	if hub.is_focused():
		return
	refresh()
	hub.focus_view(self, Hub.view(to_global(Vector3(0.75, 1.5, 1.85)), to_global(Vector3(-0.05, 1.2, 0))),
		"Click the door   E  open / close   Esc  back", func() -> void:
			if is_open:
				toggle(), 0.8)


func _unhandled_input(event: InputEvent) -> void:
	if hub == null or hub.focus_owner != self:
		return
	if event.is_action_pressed("interact"):
		get_viewport().set_input_as_handled()
		toggle()


func toggle() -> void:
	is_open = not is_open
	door_click.tooltip = "Close locker" if is_open else "Open locker"
	var tw := door.create_tween().set_parallel(true)
	tw.tween_property(door, "rotation:y", OPEN_ANGLE if is_open else 0.0, 0.55).set_trans(Tween.TRANS_BACK if is_open else Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	tw.tween_property(inside_mat, "emission_energy_multiplier", 2.5 if is_open else 0.0, 0.3)
