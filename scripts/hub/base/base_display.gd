class_name HubBaseDisplay
extends Node3D
## The display stand: a turntable with your current robot on it. Walk up and
## press E: the camera eases in and slowly orbits the build. Every part is a
## HubClickable: hovering glows the part and pops a world-space spec card
## (name, tier, key stats from the part's effective data) beside it with a
## leader line. Click a part to pin its card. A/D or the mouse wheel turns
## the turntable.

const POS := Vector3(5, 0, 25)
const ORBIT_R := 5.4
const ORBIT_H := 2.5
const ORBIT_SPEED := 0.12      # rad/s camera drift while nothing is hovered
const TURN_SPEED := 1.6        # rad/s turntable with A/D
const CARD_W := 1.25

var hub: Hub
var turn: Node3D
var robot_root: Node3D
var info: Dictionary = {}
var part_clickables: Dictionary = {}   # slot -> HubClickable
var card: Node3D
var card_bg: MeshInstance3D
var card_edge: MeshInstance3D
var card_title: Label3D
var card_body: Label3D
var card_line: MeshInstance3D
var card_dot: MeshInstance3D
var card_slot: String = ""
var pinned_slot: String = ""
var hovered_slot: String = ""
var rating_label: Label3D
var focused: bool = false
var orbit_angle: float = 0.0
var _overlay: StandardMaterial3D
var _ring_mat: StandardMaterial3D
var _t: float = 0.0


func setup(p_hub: Hub, _room: Node3D) -> void:
	hub = p_hub
	position = POS
	# Plinth, glowing rim and a rotating top plate.
	Hub.solid_box(self, Vector3(2.6, 0.12, 2.6), Vector3(0, 0.06, 0), Color(0.12, 0.12, 0.14))
	RobotBuilder.add_cylinder(self, 1.8, 0.24, Vector3(0, 0.24, 0), Vector3.ZERO, Color(0.3, 0.32, 0.36))
	var rim := RobotBuilder.add_cylinder(self, 1.85, 0.05, Vector3(0, 0.15, 0), Vector3.ZERO, HubUI.ACCENT)
	_ring_mat = HubBaseKit.glow_mat(HubUI.ACCENT, 1.4)
	rim.material_override = _ring_mat
	turn = Node3D.new()
	turn.name = "Turntable"
	turn.position = Vector3(0, 0.36, 0)
	add_child(turn)
	RobotBuilder.add_cylinder(turn, 1.7, 0.04, Vector3(0, 0.0, 0), Vector3.ZERO, Color(0.2, 0.21, 0.24))
	for i in 12:
		var a := TAU * i / 12.0
		RobotBuilder.add_box(turn, Vector3(0.05, 0.012, 0.3), Vector3(sin(a) * 1.5, 0.025, cos(a) * 1.5), HubUI.CYAN.darkened(0.4), true).rotation.y = a
	var spot := SpotLight3D.new()
	spot.position = Vector3(0, 5.5, 2)
	spot.rotation = Vector3(-1.2, 0, 0)
	spot.spot_angle = 30
	spot.light_energy = 5
	add_child(spot)
	rating_label = hub.add_sign("", Vector3(0, 3.6, 0), Color.WHITE, 40, self, true)
	_overlay = HubBaseKit.unlit(Color(1.0, 0.85, 0.3, 0.28))
	_overlay.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_build_card()
	rebuild()
	var it := HubInteractable.make("Inspect your build", start, 3.0)
	it.position = Vector3(0, 0, -2.2)
	add_child(it)


## Rebuilds the robot from GameState's current loadout.
func rebuild() -> void:
	_hide_card()
	pinned_slot = ""
	hovered_slot = ""
	if robot_root and is_instance_valid(robot_root):
		robot_root.queue_free()
	for c in part_clickables.values():
		(c as Node).queue_free()
	part_clickables.clear()
	robot_root = Node3D.new()
	robot_root.name = "Robot"
	robot_root.position = Vector3(0, 0.03, 0)
	turn.add_child(robot_root)
	hub.display_root = robot_root
	info = RobotBuilder.build(robot_root, GameState.loadout, "player")
	RobotPaint.paint_pilot(robot_root, GameState.loadout)
	var slots: Dictionary = info.get("slots", {})
	for slot in slots:
		var s: Dictionary = slots[slot]
		var size := Vector3(0.6, 0.6, 0.6)
		var shape: Shape3D = s["shape"]
		if shape is BoxShape3D:
			size = (shape as BoxShape3D).size
		elif shape is SphereShape3D:
			size = Vector3.ONE * (shape as SphereShape3D).radius * 2.0
		var c := HubClickable.make(robot_root, size, s["pos"], part_name(String(slot)), _on_part_click.bind(String(slot)))
		c.payload = String(slot)
		c.hover_changed.connect(_on_part_hover.bind(String(slot)))
		part_clickables[String(slot)] = c
	var stats := GameState.compute_stats(GameState.loadout, GameState.equipped_instances())
	rating_label.text = "YOUR BUILD  rating %d" % int(stats["rating"])


func part_name(slot: String) -> String:
	return PartDB.part_name(String(GameState.loadout.get(slot, "")))


# ---------------------------------------------------------------- focus
func start() -> void:
	if hub.is_focused():
		return
	rebuild()
	focused = true
	rating_label.visible = false
	orbit_angle = _start_angle()
	hub.focus_view(self, orbit_view(orbit_angle), "Hover a part for its specs   Click  pin card   A / D or wheel  turn   Esc  back", _on_exit, 1.0)
	if not hub.focus_wheel.is_connected(_on_wheel):
		hub.focus_wheel.connect(_on_wheel)


func _start_angle() -> float:
	# Begin the orbit from the side the pilot is standing on.
	var p := hub.pilot.global_position - global_position
	return atan2(p.x, p.z) if Vector2(p.x, p.z).length() > 0.1 else PI


func orbit_view(angle: float) -> Transform3D:
	var eye := to_global(Vector3(sin(angle) * ORBIT_R, ORBIT_H, cos(angle) * ORBIT_R))
	return Hub.view(eye, to_global(Vector3(0, 1.0, 0)))


func _on_exit() -> void:
	focused = false
	rating_label.visible = true
	pinned_slot = ""
	hovered_slot = ""
	_hide_card()
	if hub.focus_wheel.is_connected(_on_wheel):
		hub.focus_wheel.disconnect(_on_wheel)


func _on_wheel(step: int) -> void:
	if hub.focus_owner == self:
		turn.rotation.y += step * 0.25


func _on_part_hover(h: bool, slot: String) -> void:
	_set_glow(slot, h)
	if h:
		hovered_slot = slot
		show_card(slot)
	elif hovered_slot == slot:
		hovered_slot = ""
		if pinned_slot != "":
			show_card(pinned_slot)
		else:
			_hide_card()


func _on_part_click(_button: int, _pos: Vector3, slot: String) -> void:
	if pinned_slot == slot:
		pinned_slot = ""
		_set_glow(slot, hovered_slot == slot)
	else:
		if pinned_slot != "":
			_set_glow(pinned_slot, false)
		pinned_slot = slot
		_set_glow(slot, true)
		show_card(slot)
		HubFX.float_text(self, to_local(_part_world(slot)) + Vector3(0, 0.6, 0), PartDB.tier_name(String(GameState.loadout.get(slot, ""))).to_upper(), _tier_color(slot), 40, 0.3, 1.0)


func _set_glow(slot: String, on: bool) -> void:
	var s: Dictionary = (info.get("slots", {}) as Dictionary).get(slot, {})
	if s.is_empty():
		return
	on = on or pinned_slot == slot
	for mi in HubBaseKit.meshes_under(s["pivot"]):
		mi.material_overlay = _overlay if on else null


# ------------------------------------------------------------ spec card
func _build_card() -> void:
	card = Node3D.new()
	card.name = "SpecCard"
	card.top_level = true
	card.visible = false
	add_child(card)
	card_bg = HubBaseKit.quad(card, Vector2(CARD_W, 0.9), Vector3.ZERO, HubBaseKit.unlit(Color(0.03, 0.05, 0.08, 0.86), true, 1))
	card_edge = HubBaseKit.quad(card, Vector2(0.025, 0.9), Vector3(-CARD_W / 2, 0, 0.001), HubBaseKit.unlit(HubUI.ACCENT, true, 2))
	card_title = HubBaseKit.label(card, Vector3(-CARD_W / 2 + 0.07, 0.36, 0.002), "", HubUI.ACCENT, 44, 0.0024, true, 4)
	card_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	card_title.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	card_body = HubBaseKit.label(card, Vector3(-CARD_W / 2 + 0.07, 0.22, 0.002), "", Color(0.88, 0.94, 1.0), 30, 0.0024, true, 4)
	card_body.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	card_body.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	card_body.line_spacing = 2
	card_line = HubBaseKit.bar_mesh(self, HubUI.ACCENT)
	card_line.top_level = true
	card_line.visible = false
	card_dot = MeshInstance3D.new()
	var sm := SphereMesh.new()
	sm.radius = 0.035
	sm.height = 0.07
	card_dot.mesh = sm
	card_dot.material_override = HubBaseKit.unlit(HubUI.ACCENT, true, 2)
	card_dot.top_level = true
	card_dot.visible = false
	add_child(card_dot)


func is_card_visible() -> bool:
	return card.visible


## Fills and shows the spec card for a slot.
func show_card(slot: String) -> void:
	var id := String(GameState.loadout.get(slot, ""))
	if id == "":
		_hide_card()
		return
	card_slot = slot
	var lines := spec_lines(slot)
	var col := _tier_color(slot)
	card_title.text = PartDB.part_name(id)
	card_title.modulate = col.lightened(0.25)
	card_body.text = "\n".join(lines)
	var h := 0.3 + 0.104 * lines.size()
	(card_bg.mesh as QuadMesh).size = Vector2(CARD_W, h)
	(card_edge.mesh as QuadMesh).size = Vector2(0.025, h)
	(card_edge.material_override as StandardMaterial3D).albedo_color = col
	card_bg.position.y = 0.45 - h / 2
	card_edge.position.y = card_bg.position.y
	card.visible = true
	card_line.visible = true
	card_dot.visible = true
	_place_card()


func _hide_card() -> void:
	card_slot = ""
	if card:
		card.visible = false
		card_line.visible = false
		card_dot.visible = false


## Human-readable stat lines for the part in a slot (effective values:
## condition, stars, refine and affixes included).
func spec_lines(slot: String) -> Array[String]:
	var id := String(GameState.loadout.get(slot, ""))
	var inst: Dictionary = GameState.equipped_instances().get(slot, {})
	var p := BuildStats.effective_part(id, inst)
	var out: Array[String] = []
	var tier := PartDB.TIER_NAMES[clampi(int(p.get("tier", 0)), 0, PartDB.TIER_NAMES.size() - 1)]
	var stars := int(p.get("stars", 0))
	out.append("%s  %s%s" % [tier.to_upper(), String(PartDB.SLOT_LABELS.get(slot, slot)), ("  " + "*".repeat(stars)) if stars > 0 else ""])
	match String(p.get("slot", "")):
		"chassis":
			out.append("Armour  %d hp" % int(p.get("health", 0)))
			out.append("Capacity  %d   Cargo  %d" % [int(p.get("capacity", 0)), int(p.get("cargo", 0))])
		"legs":
			out.append("Drive  %s   Speed  %.1f" % [String(p.get("type", "wheels")).capitalize(), float(p.get("speed", 0))])
			out.append("Armour  %d hp" % int(p.get("health", 0)))
		"weapon":
			out.append("%s  %s" % [String(p.get("kind", "")).capitalize(), String(p.get("dmg_type", "")).capitalize()])
			out.append("Damage  %d x %.1f/s" % [int(round(float(p.get("damage", 0)))), float(p.get("fire_rate", 0))])
			out.append("Range  %d m   Heat  %.1f" % [int(p.get("range", 0)), float(p.get("heat", 0))])
		"core":
			out.append("Output  %d   Cooling  %d" % [int(p.get("output", 0)), int(p.get("cooling", 0))])
			out.append("Armour  %d hp" % int(p.get("health", 0)))
		"chip":
			out.append(BuildStats.describe_mods(p.get("mods", {})))
	out.append("Weight  %d   Power  %d" % [int(p.get("weight", 0)), int(p.get("power", 0))])
	var cond := float(p.get("condition", 1.0))
	out.append("Condition  %d%%" % int(round(cond * 100.0)))
	return out


func _tier_color(slot: String) -> Color:
	var p := PartDB.get_part(String(GameState.loadout.get(slot, "")))
	return RobotBuilder.part_color(p, "player") if not p.is_empty() else HubUI.ACCENT


func _part_world(slot: String) -> Vector3:
	var c: HubClickable = part_clickables.get(slot)
	return c.global_position if c else global_position + Vector3(0, 1.2, 0)


func _place_card() -> void:
	if card_slot == "":
		return
	var cam := hub.focus_cam if hub.is_focused() else get_viewport().get_camera_3d()
	if cam == null:
		return
	var part := _part_world(card_slot)
	var cb := cam.global_transform.basis
	var right := cb.x.normalized()
	var up := cb.y.normalized()
	# Put the card on whichever side of the robot the part is on (screen space).
	var centre := to_global(Vector3(0, 1.15, 0))
	var side := 1.0 if (part - centre).dot(right) >= -0.05 else -1.0
	# Keep the card a constant size on screen whatever the orbit distance.
	var s := clampf(cam.global_position.distance_to(part) / 2.6, 0.6, 3.0)
	var anchor := part + right * side * 0.95 * s + up * 0.2 * s
	card.global_transform = Transform3D(cb.orthonormalized().scaled(Vector3.ONE * s), anchor + right * (CARD_W / 2 * s) * side)
	var corner := card.to_global(Vector3(-CARD_W / 2 if side > 0 else CARD_W / 2, card_bg.position.y, 0))
	HubBaseKit.stretch_bar(card_line, part, corner, 0.012)
	card_dot.global_position = part


func _process(delta: float) -> void:
	_t += delta
	_ring_mat.emission_energy_multiplier = 1.2 + 0.4 * sin(_t * 2.0)
	if not focused:
		turn.rotation.y += delta * 0.15   # idle display spin
		return
	if hub.focus_owner == self:
		var axis := 0.0
		if Input.is_key_pressed(KEY_A) or Input.is_key_pressed(KEY_LEFT):
			axis -= 1.0
		if Input.is_key_pressed(KEY_D) or Input.is_key_pressed(KEY_RIGHT):
			axis += 1.0
		turn.rotation.y += axis * TURN_SPEED * delta
		# Slow orbit while nothing is being inspected (after the pan-in).
		if not hub._focusing and hovered_slot == "" and pinned_slot == "":
			orbit_angle += ORBIT_SPEED * delta
			hub.move_focus(orbit_view(orbit_angle), 0.0)
	_place_card()
