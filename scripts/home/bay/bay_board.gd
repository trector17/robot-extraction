class_name BayBoard
extends Node3D
## Home-base advert / progress board by the Pilot Bay exit (local front -Z).
## Shows your pilot level against HomeBase.unlock_level() with a fill bar,
## the lot cost, where to buy it (the HOME PIPE kiosk on the Plaza) and what
## a home base gets you, so starter pilots know the goal. E focuses on it.

var module: Node3D
var hub: Hub
var interact: HubInteractable
var title: Label3D
var level_label: Label3D
var cost_label: Label3D
var where_label: Label3D
var status_label: Label3D
var perks_label: Label3D
var bar_fill: MeshInstance3D
var _bar_mat: StandardMaterial3D
var _refresh_t: float = 0.0
var _t: float = 0.0
const BAR_W := 2.2


func setup(p_module: Node3D, p_hub: Hub) -> void:
	module = p_module
	hub = p_hub
	name = "HomeBoard"
	_build()
	refresh()
	interact = HubInteractable.make("Read the HOME BASE board", start, 2.2)
	interact.position = Vector3(0, 0, -1.6)
	add_child(interact)


func _build() -> void:
	var dark := BayKit.steel(Color(0.12, 0.13, 0.15), 0.4)
	var trim := BayKit.steel(Color(0.5, 0.52, 0.56), 0.3)
	# Legs, frame, lit screen.
	for sx in [-1.45, 1.45]:
		BayKit.ibeam(self, Vector3(sx, 0, 0.1), 3.4, 0.2, true)
	BayKit.blocker(self, Vector3(3.2, 3.4, 0.4), Vector3(0, 1.7, 0.1))
	BayKit.bb(self, Vector3(3.0, 2.1, 0.14), Vector3(0, 2.15, 0.12), dark, Vector3.ZERO, 0.03)
	BayKit.bx(self, Vector3(2.8, 1.9, 0.01), Vector3(0, 2.15, 0.045), BayKit.glow(Color(0.03, 0.05, 0.09), 1.0))
	for y in [1.1, 3.2]:
		BayKit.bx(self, Vector3(3.04, 0.04, 0.16), Vector3(0, y, 0.12), BayKit.glow(HubUI.ACCENT, 2.2))
	var pts: Array = []
	for x in [-1.42, 1.42]:
		for y2 in [1.2, 2.15, 3.1]:
			pts.append(Vector3(x, y2, 0.045))
	BayKit.rivets(self, pts, 0.02, BayKit.chrome(), Vector3.FORWARD)
	# Little hangar-house icon (top-left of the screen).
	var icon := Node3D.new()
	icon.position = Vector3(1.2, 2.86, 0.03)   # viewer's left (front is -Z)
	add_child(icon)
	BayKit.bx(icon, Vector3(0.36, 0.22, 0.02), Vector3(0, -0.05, 0), BayKit.glow(HubUI.CYAN, 1.8))
	BayKit.bx(icon, Vector3(0.3, 0.04, 0.02), Vector3(-0.09, 0.11, 0), BayKit.glow(HubUI.CYAN, 1.8), Vector3(0, 0, 0.5))
	BayKit.bx(icon, Vector3(0.3, 0.04, 0.02), Vector3(0.09, 0.11, 0), BayKit.glow(HubUI.CYAN, 1.8), Vector3(0, 0, -0.5))
	BayKit.bx(icon, Vector3(0.12, 0.13, 0.025), Vector3(0, -0.1, -0.005), BayKit.glow(Color(0.02, 0.05, 0.08), 1.0))
	title = BayKit.label(self, Vector3(-0.2, 2.86, 0.03), "", HubUI.ACCENT, 42, 0.0045, PI, 8)
	level_label = BayKit.label(self, Vector3(0, 2.55, 0.03), "", Color.WHITE, 34, 0.0045, PI, 8)
	# Level bar.
	BayKit.bb(self, Vector3(BAR_W + 0.06, 0.16, 0.03), Vector3(0, 2.25, 0.03), BayKit.steel(Color(0.2, 0.21, 0.24), 0.3), Vector3.ZERO, 0.01)
	_bar_mat = BayKit.glow_own(HubUI.GOOD, 2.0)
	bar_fill = BayKit.bx(self, Vector3(1, 0.1, 0.02), Vector3(0, 2.25, 0.01), _bar_mat)
	for i in range(1, HomeBase.unlock_level()):
		var x2 := -BAR_W / 2 + BAR_W * float(i) / HomeBase.unlock_level()
		BayKit.bx(self, Vector3(0.012, 0.14, 0.02), Vector3(x2, 2.25, 0.0), BayKit.steel(Color(0.05, 0.05, 0.05)))
	status_label = BayKit.label(self, Vector3(0, 2.08, 0.03), "", HubUI.GOOD, 24, 0.0045, PI, 6)
	cost_label = BayKit.label(self, Vector3(0, 1.87, 0.03), "", Color(1.0, 0.85, 0.4), 30, 0.0045, PI, 8)
	where_label = BayKit.label(self, Vector3(0, 1.68, 0.03), "", HubUI.CYAN, 22, 0.0045, PI, 6)
	perks_label = BayKit.label(self, Vector3(0, 1.4, 0.03), "", Color(0.78, 0.82, 0.9), 16, 0.0045, PI, 4)
	# Arrow sign on top pointing out of the door.
	BayKit.bb(self, Vector3(1.6, 0.36, 0.08), Vector3(0, 3.6, 0.12), BayKit.painted(Color(0.9, 0.62, 0.12)), Vector3.ZERO, 0.02)
	BayKit.label(self, Vector3(0, 3.6, 0.07), "EXIT  /  PLAZA  >", Color(0.08, 0.06, 0.04), 38, 0.0045, PI, 0)
	BayKit.rod(self, Vector3(-0.6, 3.2, 0.12), Vector3(-0.6, 3.42, 0.12), 0.015, trim)
	BayKit.rod(self, Vector3(0.6, 3.2, 0.12), Vector3(0.6, 3.42, 0.12), 0.015, trim)


func refresh() -> void:
	var d := BayData.board_lines()
	title.text = String(d["title"])
	level_label.text = String(d["level"])
	cost_label.text = String(d["cost"])
	where_label.text = String(d["where"])
	status_label.text = String(d["status"])
	perks_label.text = "\n".join(BayData.board_perks())
	var r: float = d["ratio"]
	bar_fill.scale = Vector3(maxf(0.001, BAR_W * r), 1, 1)
	bar_fill.position.x = BAR_W / 2 - BAR_W * r / 2   # fills from the viewer's left
	_bar_mat.albedo_color = HubUI.GOOD if r >= 1.0 else HubUI.ACCENT
	_bar_mat.emission = _bar_mat.albedo_color


## Every line on the board, joined (tests).
func text() -> String:
	return "\n".join([title.text, level_label.text, status_label.text, cost_label.text, where_label.text, perks_label.text])


func start() -> void:
	if hub.is_focused():
		return
	refresh()
	hub.focus_view(self, Hub.view(to_global(Vector3(0, 2.15, -3.1)), to_global(Vector3(0, 2.15, 0))), "Esc  back", Callable(), 0.8)


func _process(delta: float) -> void:
	_t += delta
	_refresh_t -= delta
	if _refresh_t <= 0.0:
		_refresh_t = 1.0
		refresh()
	_bar_mat.emission_energy_multiplier = 1.8 + 0.5 * sin(_t * 2.5)
