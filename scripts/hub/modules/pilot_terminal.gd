extends Node3D
## Hub module (progression): the Neural Link terminal in your Base, on the
## east wall by the door. Press E to open the Pilot screen (level, perks,
## daily challenges). All logic lives in scripts/progression/.

const TERMINAL_POS := Vector3(12.9, 0, 18.5)

var hub: Hub
var interactable: HubInteractable
var screen_label: Label3D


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
	screen_label.pixel_size = 0.005
	screen_label.modulate = HubUI.ACCENT
	screen_label.outline_size = 6
	screen_label.position = Vector3(0, 1.75, 0.0)
	t.add_child(screen_label)
	hub.add_sign("NEURAL LINK", Vector3(0, 2.6, -0.1), HubUI.ACCENT, 44, t)
	Hub.light(t, Vector3(0, 2.0, 0.8), HubUI.ACCENT, 1.2, 4.0)
	interactable = HubInteractable.make("Use the Neural Link terminal (pilot level, perks, challenges)", open_screen, 2.2)
	interactable.position = Vector3(0, 0, 0.9)
	t.add_child(interactable)
	_refresh_label()


func _refresh_label() -> void:
	var pts := Progression.points_available()
	screen_label.text = "PILOT LV %d\n%s" % [Progression.level(), ("%d PERK POINT%s" % [pts, "" if pts == 1 else "S"]) if pts > 0 else "LINK STABLE"]


## Opens the Pilot screen as a hub panel. Returns it.
func open_screen() -> PilotScreen:
	var s := PilotScreen.new()
	s.closed.connect(_refresh_label)
	hub.open_panel(s)
	return s
