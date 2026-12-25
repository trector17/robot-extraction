class_name RedGate
extends Node3D
## One-way gate into the Red Yard (PvP zone). Tyler's rule: once a pilot is
## in the Red Yard there is no way back to the Outer Yard; they must extract
## from the Red Yard through a call-in lift.
##
## The gate gap is closed by a shutter that only the player collides with
## (collision layer SEAL_LAYER, which DeployWorld adds to the player's mask).
## From the Outer Yard side the player holds Interact to unseal it, after a
## clear warning. It stays open for open_seconds, and slams shut the moment
## the player is through. From the Red Yard side it never opens.
## AI robots ignore the shutter: rogue bots may follow you in, and rival
## pilots keep themselves inside the Red Yard on their own.

signal unsealed(gate: RedGate)
signal sealed(gate: RedGate)

const SEAL_LAYER := 512          # physics layer 10: player-only gate shutters
const SHUTTER_HEIGHT := 7.0
const COL_SEALED := Color(0.85, 0.12, 0.08)
const COL_OPEN := Color(0.2, 0.95, 0.4)

var gate_x: float = 0.0
var wall_z: float = 0.0
var width: float = 12.0
var hold_seconds: float = 1.5     # how long Interact must be held to unseal
var open_seconds: float = 8.0
var is_open: bool = false
var open_timer: float = 0.0
var hold_progress: float = 0.0
## The body the shutter must never close on (the player). seal() waits until
## a shape query shows it clear of the shutter box before turning collision on.
var blocker: Node3D = null
## What dying in the Red Yard costs, set by DeployWorld before the gate is
## added (RunGuard.risk_line), and lettered on the warning sign so the risk
## is known before the pilot commits.
var risk_text: String = ""
## "At stake: ~N Cr (haul + fitted)" lettered under the risk (C29). Set
## before the gate is added; set_stake() re-letters it as the haul grows.
var stake_text: String = ""
var _sign_label: Label3D
## C64: the manifest board's lettering (rivals inside, events, at stake);
## DeployWorld re-letters it through set_manifest().
var manifest_text: String = ""
var _manifest_label: Label3D
const MANIFEST_SCREEN := Vector2(4.2, 3.4)
var _sign_base: String = ""
var _seal_pending: bool = false

var _body: StaticBody3D
var _shape: CollisionShape3D
var _panel: Node3D
var _lamp_mat: StandardMaterial3D
var _lamp_light: OmniLight3D
var _panel_y_closed: float = 0.0


func setup(p_gate_x: float, p_wall_z: float, p_width: float, p_hold: float, p_open: float) -> void:
	gate_x = p_gate_x
	wall_z = p_wall_z
	width = p_width
	hold_seconds = p_hold
	open_seconds = p_open
	# The shutter sits just on the Outer Yard side of the wall line, inside
	# the depth of the gate pillars, so the gap is fully closed.
	position = Vector3(gate_x, 0.0, wall_z + 1.0)


func _ready() -> void:
	add_to_group("red_gates")
	_body = StaticBody3D.new()
	_body.name = "Shutter"
	_body.collision_layer = SEAL_LAYER
	_body.collision_mask = 0
	_shape = CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = Vector3(width + 1.2, SHUTTER_HEIGHT, 0.6)
	_shape.shape = bs
	_shape.position = Vector3(0, SHUTTER_HEIGHT * 0.5, 0)
	_body.add_child(_shape)
	add_child(_body)

	# Striped shutter panel (visual only, slides up when open).
	_panel = Node3D.new()
	_panel.name = "Panel"
	add_child(_panel)
	var slats := 7
	for i in slats:
		var c := Color(0.85, 0.68, 0.08) if i % 2 == 0 else Color(0.12, 0.12, 0.13)
		RobotBuilder.add_box(_panel, Vector3(width + 1.0, SHUTTER_HEIGHT / slats - 0.06, 0.35),
			Vector3(0, (i + 0.5) * SHUTTER_HEIGHT / slats, 0), c)
	_panel_y_closed = 0.0

	# Status lamp above the gap: red sealed, green open.
	_lamp_mat = RobotBuilder.make_mat(COL_SEALED, true, 3.0)
	var lamp := MeshInstance3D.new()
	var lm := BoxMesh.new()
	lm.size = Vector3(width * 0.6, 0.35, 0.35)
	lamp.mesh = lm
	lamp.material_override = _lamp_mat
	lamp.position = Vector3(0, 7.7, 0.6)
	add_child(lamp)
	_lamp_light = OmniLight3D.new()
	_lamp_light.light_color = COL_SEALED
	_lamp_light.light_energy = 1.6
	_lamp_light.omni_range = 12.0
	_lamp_light.position = Vector3(0, 6.5, 3.0)
	add_child(_lamp_light)

	_add_label("ONE WAY · NO RETURN\nHold [E] to unseal", Vector3(0, 4.0, 0.45), 0.0, 54, Color(1.0, 0.85, 0.3))
	_build_warning_sign()
	_build_manifest_board()
	var yard := get_parent()
	if "map_id" in yard and yard.get("map_id") == "rustfield":
		preload("res://scripts/deploy/rustfield_service_bays.gd").gate(self, _panel, width, gate_x)
	_add_label("SEALED\nNo exit to the Outer Yard\nExtract by call-in lift", Vector3(0, 4.0, -0.45), PI, 46, Color(1.0, 0.4, 0.3))
	_refresh()


func _add_label(text: String, pos: Vector3, rot_y: float, size: int, col: Color) -> void:
	var l := Label3D.new()
	l.text = text
	# Lettered on the shutter's middle slats; shrink to fit its width.
	var board := Vector2(width + 1.0, SHUTTER_HEIGHT * 0.5)
	l.font_size = SignKit.fit_size(text, board.x * SignKit.MARGIN, board.y * SignKit.MARGIN, size, 0.012)
	l.set_meta("sign_board", board)
	l.pixel_size = 0.012
	l.outline_size = 12
	l.modulate = col
	l.outline_modulate = Color(0, 0, 0)
	l.position = pos
	l.rotation.y = rot_y
	l.double_sided = false
	_panel.add_child(l)


## Roadside warning board on the Outer Yard side, before the gate.
func _build_warning_sign() -> void:
	var sign := Node3D.new()
	sign.name = "WarningSign"
	sign.position = Vector3(width * 0.5 + 4.5, 0, 16.0)
	add_child(sign)
	for sx in [-1.6, 1.6]:
		RobotBuilder.add_box(sign, Vector3(0.25, 3.4, 0.25), Vector3(sx, 1.7, 0), Color(0.3, 0.3, 0.32))
	RobotBuilder.add_box(sign, Vector3(4.4, 2.4, 0.15), Vector3(0, 4.3, 0), Color(0.75, 0.1, 0.06))
	RobotBuilder.add_box(sign, Vector3(4.6, 0.18, 0.18), Vector3(0, 5.6, 0.02), Color(0.9, 0.75, 0.1), true)
	var l := Label3D.new()
	l.text = "POINT OF NO RETURN\nPast this gate you can only\nextract from the Red Yard"
	if risk_text != "":
		l.text += "\n" + risk_text.replace("Death here: ", "DEATH HERE:\n").to_upper()
	_sign_label = l
	_sign_base = l.text
	_letter_stake()
	l.set_meta("sign_board", Vector2(4.4, 2.4))
	l.pixel_size = 0.009
	l.outline_size = 10
	l.modulate = Color(1, 0.95, 0.85)
	l.outline_modulate = Color(0.1, 0, 0)
	l.double_sided = false
	l.position = Vector3(0, 4.3, 0.1)
	sign.add_child(l)


## C64: manifest board on the other side of the approach from the warning
## sign. A steel-framed terminal screen on two posts, with a status strip and
## a cable box; its lettering is GateManifest.text, re-lettered live.
func _build_manifest_board() -> void:
	var b := Node3D.new()
	b.name = "ManifestBoard"
	b.position = Vector3(-(width * 0.5 + 4.5), 0, 16.0)
	add_child(b)
	var steel := Color(0.42, 0.43, 0.46)
	var cy := 4.4   # screen centre height
	for sx in [-2.05, 2.05]:
		var post := RobotBuilder.add_cylinder(b, 0.14, cy + 1.9, Vector3(sx, (cy + 1.9) * 0.5, -0.25), Vector3.ZERO, steel)
		post.material_override = RobotBuilder.metal_mat(steel)
		RobotBuilder.add_box(b, Vector3(0.7, 0.18, 0.7), Vector3(sx, 0.09, -0.25), Color(0.36, 0.22, 0.14))  # rusty foot plate
	# Housing (painted), screen (dark glass) and a steel bezel.
	RobotBuilder.add_plate(b, Vector3(MANIFEST_SCREEN.x + 0.5, MANIFEST_SCREEN.y + 0.9, 0.3), Vector3(0, cy + 0.15, -0.1), Color(0.16, 0.2, 0.22), "primary")
	var glass := RobotBuilder.add_box(b, Vector3(MANIFEST_SCREEN.x, MANIFEST_SCREEN.y, 0.06), Vector3(0, cy, 0.06), Color(0.02, 0.07, 0.06), true)
	(glass.material_override as StandardMaterial3D).emission_energy_multiplier = 0.6
	for side in [-1.0, 1.0]:
		RobotBuilder.add_box(b, Vector3(0.12, MANIFEST_SCREEN.y + 0.2, 0.12), Vector3(side * (MANIFEST_SCREEN.x * 0.5 + 0.06), cy, 0.08), steel)
		RobotBuilder.add_box(b, Vector3(MANIFEST_SCREEN.x + 0.24, 0.12, 0.12), Vector3(0, cy + side * (MANIFEST_SCREEN.y * 0.5 + 0.06), 0.08), steel)
	# Hazard-striped header with a red status strip (the Red Yard is live).
	for i in 6:
		var c := Color(0.85, 0.68, 0.08) if i % 2 == 0 else Color(0.1, 0.1, 0.11)
		RobotBuilder.add_box(b, Vector3((MANIFEST_SCREEN.x + 0.5) / 6.0, 0.22, 0.2), Vector3(-(MANIFEST_SCREEN.x + 0.5) * 0.5 + (i + 0.5) * (MANIFEST_SCREEN.x + 0.5) / 6.0, cy + MANIFEST_SCREEN.y * 0.5 + 0.4, 0.0), c)
	RobotBuilder.add_glow(b, Vector3(MANIFEST_SCREEN.x * 0.7, 0.1, 0.08), Vector3(0, cy + MANIFEST_SCREEN.y * 0.5 + 0.62, 0.02), COL_SEALED, 2.5)
	# Cable box on the left post, conduit down into the ground.
	RobotBuilder.add_box(b, Vector3(0.45, 0.6, 0.3), Vector3(-2.05, 1.6, 0.05), Color(0.5, 0.48, 0.4))
	var cable := RobotBuilder.add_cylinder(b, 0.05, 1.3, Vector3(-2.05, 0.65, 0.12), Vector3.ZERO, Color(0.08, 0.08, 0.08))
	cable.material_override = RobotBuilder.make_mat(Color(0.08, 0.08, 0.08), false, 2.0, "rubber")
	_manifest_label = SignKit.on_board(b, Transform3D(Basis(), Vector3(0, cy, 0.06)), MANIFEST_SCREEN, 0.06,
		manifest_text if manifest_text != "" else "RED YARD MANIFEST",
		{"font_size": 44, "pixel": 0.008, "color": Color(0.75, 1.0, 0.8), "outline_color": Color(0, 0.08, 0.04), "outline": 6, "name": "ManifestText"})


## C64: re-letters the manifest board (only when the text changed).
func set_manifest(text: String) -> void:
	if text == manifest_text and _manifest_label != null and _manifest_label.text == text:
		return
	manifest_text = text
	if _manifest_label == null:
		return
	_manifest_label.text = text
	_manifest_label.font_size = SignKit.fit_size(text, MANIFEST_SCREEN.x * SignKit.MARGIN, MANIFEST_SCREEN.y * SignKit.MARGIN, 44, 0.008)
	_manifest_label.outline_size = mini(6, maxi(2, _manifest_label.font_size / 6))


## Re-letters the sign's "At stake" line (only when it changed).
func set_stake(text: String) -> void:
	if text == stake_text:
		return
	stake_text = text
	_letter_stake()


func _letter_stake() -> void:
	if _sign_label == null:
		return
	_sign_label.text = _sign_base + ("\n" + stake_text.replace(" (", "\n(").to_upper() if stake_text != "" else "")
	_sign_label.font_size = SignKit.fit_size(_sign_label.text, 4.4 * SignKit.MARGIN, 2.4 * SignKit.MARGIN, 40, 0.009)


## True when pos is on the Outer Yard side, close enough to use the gate.
func in_approach(pos: Vector3) -> bool:
	return absf(pos.x - gate_x) < width * 0.5 + 2.0 and pos.z > wall_z and pos.z < wall_z + 14.0


func unseal() -> void:
	_seal_pending = false
	if is_open:
		open_timer = open_seconds
		return
	is_open = true
	open_timer = open_seconds
	hold_progress = 0.0
	_shape.disabled = true
	_refresh()
	unsealed.emit(self)


func seal() -> void:
	if not is_open:
		return
	is_open = false
	open_timer = 0.0
	_seal_pending = true
	_try_close()
	_refresh()
	sealed.emit(self)


## True once the shutter collision is really on (not waiting for the player
## to clear the box).
func is_solid() -> bool:
	return _shape != null and not _shape.disabled


func _try_close() -> void:
	if not _seal_pending:
		return
	if _blocker_inside():
		return
	_seal_pending = false
	_shape.disabled = false


func _blocker_inside() -> bool:
	if blocker == null or not is_instance_valid(blocker) or not is_inside_tree():
		return false
	var q := PhysicsShapeQueryParameters3D.new()
	q.shape = _shape.shape
	q.transform = _shape.global_transform
	q.collide_with_areas = false
	q.collision_mask = 0xFFFFFFFF
	for hit in get_world_3d().direct_space_state.intersect_shape(q, 16):
		if hit.get("collider") == blocker:
			return true
	return false


func tick(delta: float) -> void:
	_try_close()
	if is_open:
		open_timer -= delta
		if open_timer <= 0.0:
			seal()
	var target_y := SHUTTER_HEIGHT + 0.4 if is_open else _panel_y_closed
	_panel.position.y = move_toward(_panel.position.y, target_y, delta * 9.0)


func _refresh() -> void:
	var c := COL_OPEN if is_open else COL_SEALED
	if _lamp_mat:
		_lamp_mat.albedo_color = c
		_lamp_mat.emission = c
	if _lamp_light:
		_lamp_light.light_color = c
