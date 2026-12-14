extends Node3D
## Hub module (progression): the Neural Link terminal in your Base, on the
## east wall by the door. Press E to open the Pilot screen (level, perks,
## tracked jobs). All logic lives in scripts/progression/.

const TERMINAL_POS := Vector3(12.9, 0, 18.5)

var hub: Hub
var interactable: HubInteractable
var screen_label: Label3D
var fame_label: Label3D
var fame_fill: MeshInstance3D   # rank-coloured glow strip, scaled along x
var fame_fill_mat: StandardMaterial3D

const FAME_BAR_W := 1.0


func setup(p_hub: Hub) -> void:
	hub = p_hub
	var t := Node3D.new()
	t.name = "PilotTerminal"
	t.position = TERMINAL_POS
	t.rotation.y = -PI / 2   # screen faces west, into the Base (PI / 2 pointed it at the east wall)
	add_child(t)
	var dark := Color(0.1, 0.1, 0.12)
	Hub.solid_box(t, Vector3(1.4, 1.0, 0.7), Vector3(0, 0.5, 0.15), Color(0.16, 0.16, 0.19))
	RobotBuilder.add_box(t, Vector3(1.3, 0.08, 0.6), Vector3(0, 1.04, 0.2), dark)
	RobotBuilder.add_box(t, Vector3(1.5, 1.0, 0.12), Vector3(0, 1.75, -0.1), dark)
	RobotBuilder.add_box(t, Vector3(1.32, 0.82, 0.02), Vector3(0, 1.75, -0.03), Color(0.25, 0.14, 0.04), true)
	RobotBuilder.add_box(t, Vector3(1.5, 0.05, 0.14), Vector3(0, 2.28, -0.1), HubUI.ACCENT, true)
	screen_label = Label3D.new()
	screen_label.font_size = 40
	screen_label.pixel_size = 0.0042   # leaves room for the Fame bar (C122)
	screen_label.modulate = HubUI.ACCENT
	screen_label.outline_size = 6
	screen_label.position = Vector3(0, 1.9, 0.0)
	t.add_child(screen_label)
	_build_fame_bar(t)
	hub.add_sign("NEURAL LINK", Vector3(0, 2.6, -0.1), HubUI.ACCENT, 44, t)
	Hub.light(t, Vector3(0, 2.0, 0.8), HubUI.ACCENT, 1.2, 4.0)
	interactable = HubInteractable.make("Use the Neural Link terminal (pilot level, perks, tracked jobs)", open_screen, 2.2)
	interactable.position = Vector3(0, 0, 0.9)
	t.add_child(interactable)
	HubState.wallet_changed.connect(_refresh_label)
	_refresh_label()


## Fame progress on the terminal screen (C122): a "FAME  REGULAR 32/75"
## readout over a recessed trough with tick marks and a glowing fill in the
## rank's colour, so the next rank is visible without opening anything.
func _build_fame_bar(t: Node3D) -> void:
	fame_label = Label3D.new()
	fame_label.font_size = 30
	fame_label.pixel_size = 0.0034
	fame_label.outline_size = 6
	fame_label.position = Vector3(0, 1.59, 0.0)
	t.add_child(fame_label)
	var y := 1.47
	RobotBuilder.add_box(t, Vector3(FAME_BAR_W + 0.06, 0.08, 0.02), Vector3(0, y, -0.015), Color(0.05, 0.05, 0.06))
	RobotBuilder.add_box(t, Vector3(FAME_BAR_W, 0.05, 0.012), Vector3(0, y, -0.005), Color(0.12, 0.08, 0.04))
	for i in range(1, 4):   # quarter ticks etched over the trough
		RobotBuilder.add_box(t, Vector3(0.008, 0.07, 0.006), Vector3(-FAME_BAR_W * 0.5 + FAME_BAR_W * i / 4.0, y, 0.006), Color(0.35, 0.3, 0.22))
	fame_fill_mat = StandardMaterial3D.new()
	fame_fill_mat.emission_enabled = true
	fame_fill_mat.emission_energy_multiplier = 1.6
	fame_fill = MeshInstance3D.new()
	var bm := BoxMesh.new()
	bm.size = Vector3(1.0, 0.04, 0.01)
	fame_fill.mesh = bm
	fame_fill.material_override = fame_fill_mat
	fame_fill.position = Vector3(0, y, 0.002)
	t.add_child(fame_fill)


func _refresh_label() -> void:
	if screen_label == null or not is_instance_valid(screen_label):
		return
	var pts := Progression.points_available()
	screen_label.text = "PILOT LV %d\n%s" % [Progression.level(), ("%d PERK POINT%s" % [pts, "" if pts == 1 else "S"]) if pts > 0 else "LINK STABLE"]
	var fb := FameRank.bar()
	var col := FameRank.color(int(fb["rank"]))
	fame_label.text = "FAME  " + FameRank.bar_text()
	fame_label.modulate = col.lightened(0.3)
	var u := maxf(0.001, float(fb["ratio"]))
	fame_fill.scale = Vector3(FAME_BAR_W * u, 1, 1)
	fame_fill.position.x = -FAME_BAR_W * 0.5 + FAME_BAR_W * u * 0.5
	fame_fill.visible = float(fb["ratio"]) > 0.0
	fame_fill_mat.albedo_color = col
	fame_fill_mat.emission = col


## Opens the Pilot screen as a hub panel. Returns it.
func open_screen() -> PilotScreen:
	var s := PilotScreen.new()
	s.closed.connect(_refresh_label)
	hub.open_panel(s)
	return s
