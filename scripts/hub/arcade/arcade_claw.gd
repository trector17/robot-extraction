extends Node3D
## Claw-O-Matic: a glass box full of plush prizes with a real claw on a
## gantry (front faces local +Z). Insert 10 Credits at the coin slot (click
## or Enter), steer the claw with arrows / WASD, Space drops it. The claw
## descends onto the nearest plush, closes, and the machine rolls the
## printed odds (ArcadeLogic.claw_roll): a win carries the plush to the chute
## and out of the prize door; a loss lifts it a little and lets it slip.
## Skill never changes the odds and the glass says so.
##
## States: idle -> ready -> drop -> close -> lift -> (carry -> release) -> return -> idle
## phase_log records the states of the current try (tests).

signal grab_done(won: bool, plush: String)

const ArcadeLogic := preload("res://scripts/hub/arcade/arcade_logic.gd")

const HEAD_TOP := 2.12
const FLOOR_Y := 1.08
const LIMIT := 0.5
const CHUTE := Vector2(-0.45, 0.45)
const MOVE_SPEED := 0.42
const DROP_SPEED := 0.55
const LIFT_SPEED := 0.45
const READY_TIME := 20.0
const OPEN_ANGLE := 0.75
const SHUT_ANGLE := 0.12
const PANEL := Vector3(0.25, 1.08, 0.86)
const COIN_POS := Vector3(0.5, 1.12, 0.86)
const MOVE_KEYS := [KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_A, KEY_D, KEY_W, KEY_S]

var hub: Hub
var rng := RandomNumberGenerator.new()
var state: String = "idle"
var phase_log: Array[String] = []
var last_won: bool = false
var last_plush: String = ""
var focused: bool = false
var coin_click: HubClickable
var drop_click: HubClickable
var plushes: Array[Node3D] = []
var claw_pos := Vector3(CHUTE.x, HEAD_TOP, CHUTE.y)   # head position, local
var hold_move: Vector2 = Vector2.ZERO                  # tests

var _keys: Dictionary = {}
var _t: float = 0.0
var _st: float = 0.0
var _ready_left: float = 0.0
var _grip: float = OPEN_ANGLE
var _target: Node3D
var _target_xz: Vector2
var _target_y: float = FLOOR_Y
var _held: Node3D
var _won: bool = false
var _slip_at: float = 0.0
var _falling: Array = []          # [{node, vy, floor}]
var _btn: MeshInstance3D
var _btn_t: float = 0.0
var _stick: Node3D
var _bridge: Node3D
var _carriage: Node3D
var _cable: MeshInstance3D
var _head: Node3D
var _prongs: Array[Node3D] = []
var _timer_lbl: Label3D
var _status_lbl: Label3D
var _slot_mat: StandardMaterial3D
var _slot_flash: float = 0.0
var _refill_t: float = 0.0
var _plush_seq: int = 0


func build(p_hub: Hub) -> void:
	hub = p_hub
	rng.randomize()
	var pink := Color(0.75, 0.15, 0.5)
	Hub.solid_box(self, Vector3(1.4, 1.0, 1.4), Vector3(0, 0.5, 0), pink)
	RobotBuilder.add_box(self, Vector3(1.42, 0.06, 1.42), Vector3(0, 1.02, 0), Color(1, 0.4, 0.8), true)
	RobotBuilder.add_box(self, Vector3(1.3, 0.04, 1.3), Vector3(0, 1.04, 0), Color(0.2, 0.08, 0.18))
	# Glass: four panes so we can see in from any side.
	var gm := StandardMaterial3D.new()
	gm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	gm.albedo_color = Color(0.75, 0.9, 1.0, 0.07)
	gm.roughness = 0.05
	gm.metallic_specular = 1.0
	gm.cull_mode = BaseMaterial3D.CULL_DISABLED
	for p in [[Vector3(1.36, 1.25, 0.01), Vector3(0, 1.66, 0.68)], [Vector3(1.36, 1.25, 0.01), Vector3(0, 1.66, -0.68)],
			[Vector3(0.01, 1.25, 1.36), Vector3(0.68, 1.66, 0)], [Vector3(0.01, 1.25, 1.36), Vector3(-0.68, 1.66, 0)]]:
		var g := MeshInstance3D.new()
		var gb := BoxMesh.new()
		gb.size = p[0]
		g.mesh = gb
		g.position = p[1]
		g.material_override = gm
		add_child(g)
	for cx in [-0.69, 0.69]:
		for cz in [-0.69, 0.69]:
			RobotBuilder.add_box(self, Vector3(0.05, 1.3, 0.05), Vector3(cx, 1.66, cz), Color(0.9, 0.9, 0.95))
	# Roof box with lit marquee and an inner light strip.
	RobotBuilder.add_box(self, Vector3(1.45, 0.35, 1.45), Vector3(0, 2.46, 0), Color(1, 0.3, 0.75), true)
	RobotBuilder.add_box(self, Vector3(1.2, 0.02, 0.06), Vector3(0, 2.27, 0.55), Color(1, 0.95, 0.9), true)
	RobotBuilder.add_box(self, Vector3(1.2, 0.02, 0.06), Vector3(0, 2.27, -0.55), Color(1, 0.95, 0.9), true)
	var title := hub.add_sign("CLAW-O-MATIC", Vector3(0, 2.47, 0.735), Color(1, 1, 1), 30, self)
	title.outline_modulate = Color(0.5, 0, 0.3)
	# Odds plate printed on the front glass (fair odds, always visible).
	var odds := HubFX.text(self, Vector3(0.18, 2.12, 0.69), "%d Cr A TRY\nWIN 1 IN %d  (%d%%)\nWIN PAYS %d Cr + PLUSH\nSAME ODDS EVERY GRAB" % [
		ArcadeLogic.CLAW_COST, int(round(1.0 / ArcadeLogic.CLAW_WIN_CHANCE)), int(round(ArcadeLogic.CLAW_WIN_CHANCE * 100)), ArcadeLogic.CLAW_PAYOUT],
		Color(1, 0.95, 0.6), 30, 0.0019)
	odds.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	odds.position.x = 0.62
	odds.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	odds.outline_size = 6
	_build_gantry()
	_build_chute()
	_build_panel()
	_build_pile()


func _build_gantry() -> void:
	for x in [-0.62, 0.62]:
		RobotBuilder.add_box(self, Vector3(0.03, 0.03, 1.3), Vector3(x, 2.22, 0), Color(0.6, 0.6, 0.65))
	_bridge = Node3D.new()
	add_child(_bridge)
	RobotBuilder.add_box(_bridge, Vector3(1.26, 0.03, 0.05), Vector3(0, 2.2, 0), Color(0.7, 0.7, 0.75))
	_carriage = Node3D.new()
	add_child(_carriage)
	RobotBuilder.add_box(_carriage, Vector3(0.1, 0.06, 0.1), Vector3.ZERO, Color(0.25, 0.25, 0.3))
	_cable = RobotBuilder.add_cylinder(self, 0.008, 1.0, Vector3.ZERO, Vector3.ZERO, Color(0.85, 0.85, 0.85))
	_head = Node3D.new()
	_head.scale = Vector3.ONE * 1.7
	add_child(_head)
	RobotBuilder.add_cylinder(_head, 0.045, 0.06, Vector3(0, 0.02, 0), Vector3.ZERO, Color(0.85, 0.85, 0.9))
	RobotBuilder.add_sphere(_head, 0.02, Vector3(0, -0.015, 0), Color(1, 0.3, 0.7), true)
	for k in 3:
		var pivot := Node3D.new()
		pivot.rotation.y = k * TAU / 3.0
		_head.add_child(pivot)
		var hinge := Node3D.new()
		hinge.position = Vector3(0, -0.01, 0.04)
		pivot.add_child(hinge)
		RobotBuilder.add_box(hinge, Vector3(0.018, 0.12, 0.014), Vector3(0, -0.06, 0), Color(0.92, 0.92, 0.96))
		var tip := RobotBuilder.add_box(hinge, Vector3(0.018, 0.05, 0.014), Vector3(0, -0.13, -0.018), Color(0.92, 0.92, 0.96))
		tip.rotation.x = -0.6
		_prongs.append(hinge)


func _build_chute() -> void:
	var c := Vector3(CHUTE.x, 1.06, CHUTE.y)
	var col := Color(0.85, 0.85, 0.95)
	RobotBuilder.add_box(self, Vector3(0.3, 0.2, 0.02), c + Vector3(0, 0.1, -0.15), col)
	RobotBuilder.add_box(self, Vector3(0.02, 0.2, 0.3), c + Vector3(0.15, 0.1, 0), col)
	RobotBuilder.add_box(self, Vector3(0.26, 0.01, 0.26), c + Vector3(0, 0.0, 0), Color(0.02, 0.02, 0.03))
	RobotBuilder.add_box(self, Vector3(0.3, 0.025, 0.02), c + Vector3(0, 0.2, -0.15), Color(1, 0.85, 0.2), true)
	RobotBuilder.add_box(self, Vector3(0.02, 0.025, 0.3), c + Vector3(0.15, 0.2, 0), Color(1, 0.85, 0.2), true)
	# Prize door on the front.
	RobotBuilder.add_box(self, Vector3(0.32, 0.26, 0.02), Vector3(CHUTE.x, 0.32, 0.705), Color(0.12, 0.05, 0.1))
	RobotBuilder.add_box(self, Vector3(0.3, 0.02, 0.02), Vector3(CHUTE.x, 0.46, 0.715), Color(1, 0.85, 0.2), true)
	HubFX.text(self, Vector3(CHUTE.x, 0.52, 0.715), "PRIZE", Color(1, 0.9, 0.5), 24, 0.0018)


func _build_panel() -> void:
	RobotBuilder.add_box(self, Vector3(1.2, 0.1, 0.3), Vector3(0.1, 1.03, 0.84), Color(0.2, 0.08, 0.18))
	RobotBuilder.add_box(self, Vector3(1.2, 0.02, 0.02), Vector3(0.1, 0.98, 0.995), Color(1, 0.4, 0.8), true)
	# Stick.
	RobotBuilder.add_cylinder(self, 0.05, 0.01, PANEL + Vector3(-0.2, 0, 0), Vector3.ZERO, Color(0.06, 0.06, 0.08))
	_stick = Node3D.new()
	_stick.position = PANEL + Vector3(-0.2, 0, 0)
	add_child(_stick)
	RobotBuilder.add_cylinder(_stick, 0.011, 0.12, Vector3(0, 0.06, 0), Vector3.ZERO, Color(0.75, 0.75, 0.8))
	RobotBuilder.add_sphere(_stick, 0.034, Vector3(0, 0.13, 0), Color(1, 0.85, 0.2), true)
	# Big drop button.
	RobotBuilder.add_cylinder(self, 0.06, 0.015, PANEL + Vector3(0.05, 0.005, 0), Vector3.ZERO, Color(0.06, 0.06, 0.08))
	_btn = RobotBuilder.add_cylinder(self, 0.048, 0.035, PANEL + Vector3(0.05, 0.022, 0), Vector3.ZERO, Color(1, 0.2, 0.3))
	_btn.material_override = RobotBuilder.make_mat(Color(1, 0.2, 0.3), true, 0.8)
	var dl := HubFX.text(self, PANEL + Vector3(0.05, 0.002, 0.1), "DROP", Color(1, 1, 1), 20, 0.0016)
	dl.rotation.x = -PI / 2
	drop_click = HubClickable.make(self, Vector3(0.14, 0.08, 0.14), PANEL + Vector3(0.05, 0.03, 0), "Drop the claw  (Space)", func(_b: int, _p: Vector3) -> void: drop())
	drop_click.highlight = _btn
	# Countdown display.
	RobotBuilder.add_box(self, Vector3(0.16, 0.07, 0.01), Vector3(-0.45, 1.15, 0.995), Color(0.02, 0.02, 0.02))
	_timer_lbl = HubFX.text(self, Vector3(-0.45, 1.15, 1.002), "--", Color(1, 0.25, 0.15), 40, 0.0014)
	_timer_lbl.outline_size = 0
	_status_lbl = HubFX.text(self, Vector3(0.0, 1.21, 0.7), "INSERT %d Cr" % ArcadeLogic.CLAW_COST, Color(0.7, 1.0, 1.0), 28, 0.0018)
	# Coin acceptor.
	RobotBuilder.add_box(self, Vector3(0.12, 0.14, 0.1), COIN_POS, Color(0.55, 0.55, 0.6))
	var slot := RobotBuilder.add_box(self, Vector3(0.012, 0.055, 0.008), COIN_POS + Vector3(0, 0.01, 0.052), Color(1, 0.55, 0.1), true)
	_slot_mat = slot.material_override as StandardMaterial3D
	HubFX.text(self, COIN_POS + Vector3(0, 0.1, 0.03), "%d Cr" % ArcadeLogic.CLAW_COST, HubUI.ACCENT, 26, 0.0016).outline_size = 4
	coin_click = HubClickable.make(self, Vector3(0.16, 0.18, 0.14), COIN_POS, "Coin slot: %d Credits a try  (Enter)" % ArcadeLogic.CLAW_COST, func(_b: int, _p: Vector3) -> void: insert_coin())
	coin_click.highlight = slot


# ------------------------------------------------------------- plush
func _build_pile() -> void:
	var prng := RandomNumberGenerator.new()
	prng.seed = 77
	var spots: Array[Vector3] = []
	for gx in 5:
		for gz in 4:
			var p := Vector3(-0.44 + gx * 0.22, FLOOR_Y + 0.08, -0.44 + gz * 0.24)
			if p.x < -0.25 and p.z > 0.2:
				continue
			p += Vector3(prng.randf_range(-0.04, 0.04), prng.randf_range(0.0, 0.05), prng.randf_range(-0.04, 0.04))
			spots.append(p)
	for p in spots:
		_spawn_plush(p, prng.randi())


func _spawn_plush(p: Vector3, seed_value: int) -> Node3D:
	var kind := absi(seed_value) % ArcadeLogic.CLAW_PLUSHES.size()
	var n := make_plush(kind, Color.from_hsv(fmod(float(absi(seed_value) % 1000) / 1000.0, 1.0), 0.55, 1.0))
	n.position = p
	n.rotation.y = float(absi(seed_value) % 628) / 100.0
	n.name = "Plush%d" % _plush_seq
	_plush_seq += 1
	add_child(n)
	plushes.append(n)
	return n


## A plush toy from spheres and boxes. kind: 0 bunny, 1 bear, 2 octo, 3 cat.
static func make_plush(kind: int, col: Color) -> Node3D:
	var n := Node3D.new()
	n.set_meta("plush", ArcadeLogic.CLAW_PLUSHES[kind % ArcadeLogic.CLAW_PLUSHES.size()])
	var dark := col.darkened(0.5)
	RobotBuilder.add_sphere(n, 0.075, Vector3(0, 0, 0), col)
	RobotBuilder.add_sphere(n, 0.055, Vector3(0, 0.09, 0.0), col.lightened(0.1))
	for sx in [-0.022, 0.022]:
		RobotBuilder.add_sphere(n, 0.009, Vector3(sx, 0.1, 0.05), Color(0.05, 0.05, 0.08))
	match kind % 4:
		0:
			for sx in [-0.025, 0.025]:
				var ear := RobotBuilder.add_box(n, Vector3(0.022, 0.08, 0.014), Vector3(sx, 0.17, 0), col.lightened(0.15))
				ear.rotation.z = sx * 6.0
		1:
			for sx in [-0.04, 0.04]:
				RobotBuilder.add_sphere(n, 0.022, Vector3(sx, 0.135, 0), dark)
		2:
			for k in 4:
				var a := k * TAU / 4.0 + 0.4
				var leg := RobotBuilder.add_box(n, Vector3(0.02, 0.07, 0.02), Vector3(cos(a) * 0.06, -0.055, sin(a) * 0.06), col.darkened(0.2))
				leg.rotation = Vector3(sin(a) * 0.6, 0, -cos(a) * 0.6)
			RobotBuilder.add_sphere(n, 0.012, Vector3(0, 0.155, 0), Color(0.4, 1, 1), true)
		_:
			for sx in [-0.03, 0.03]:
				var e := MeshInstance3D.new()
				var pm := PrismMesh.new()
				pm.size = Vector3(0.035, 0.04, 0.015)
				e.mesh = pm
				e.position = Vector3(sx, 0.15, 0)
				e.material_override = RobotBuilder.make_mat(dark)
				n.add_child(e)
	return n


func _nearest_plush(xz: Vector2) -> Node3D:
	var best: Node3D = null
	var bd := INF
	for p in plushes:
		if not is_instance_valid(p):
			continue
		var d := Vector2(p.position.x, p.position.z).distance_to(xz)
		if d < bd:
			bd = d
			best = p
	return best


# ------------------------------------------------------------ actions
func insert_coin() -> bool:
	if state != "idle":
		_status("ONE TRY AT A TIME")
		return false
	if not ArcadeLogic.claw_charge():
		_slot_flash = 0.8
		_status("NOT ENOUGH CREDITS")
		if hub:
			hub.announce("Not enough Credits  (%d Cr a try)" % ArcadeLogic.CLAW_COST, 2.0, HubUI.BAD)
		return false
	phase_log.clear()
	_set_state("ready")
	_ready_left = READY_TIME
	_status("MOVE THE CLAW  -  SPACE TO DROP")
	_drop_coin()
	return true


func drop() -> bool:
	_btn_t = 0.15
	if state != "ready":
		if state == "idle":
			_status("INSERT %d Cr" % ArcadeLogic.CLAW_COST)
		return false
	_target = _nearest_plush(Vector2(claw_pos.x, claw_pos.z))
	if _target:
		_target_xz = Vector2(_target.position.x, _target.position.z)
		_target_y = _target.position.y + 0.23
	else:
		_target_xz = Vector2(claw_pos.x, claw_pos.z)
		_target_y = FLOOR_Y + 0.23
	_set_state("drop")
	_status("")
	_timer_lbl.text = "--"
	return true


func key(keycode: int, pressed: bool) -> bool:
	if keycode in MOVE_KEYS:
		_keys[keycode] = pressed
		return true
	if not pressed:
		return keycode == KEY_SPACE or keycode == KEY_ENTER or keycode == KEY_KP_ENTER
	if keycode == KEY_SPACE:
		drop()
		return true
	if keycode == KEY_ENTER or keycode == KEY_KP_ENTER:
		insert_coin()
		return true
	return false


func set_focused(f: bool) -> void:
	focused = f
	_keys.clear()
	hold_move = Vector2.ZERO
	# Walking away with a paid try: the claw drops where it is.
	if not f and state == "ready":
		drop()


func view() -> Transform3D:
	return Hub.view(to_global(Vector3(0.05, 1.92, 2.15)), to_global(Vector3(0.05, 1.5, 0.0)))


func move_input() -> Vector2:
	var v := hold_move
	if _keys.get(KEY_LEFT, false) or _keys.get(KEY_A, false):
		v.x -= 1
	if _keys.get(KEY_RIGHT, false) or _keys.get(KEY_D, false):
		v.x += 1
	if _keys.get(KEY_UP, false) or _keys.get(KEY_W, false):
		v.y -= 1
	if _keys.get(KEY_DOWN, false) or _keys.get(KEY_S, false):
		v.y += 1
	return v.limit_length(1.0)


func _status(s: String) -> void:
	if _status_lbl:
		_status_lbl.text = s


func _set_state(s: String) -> void:
	state = s
	_st = 0.0
	if s != "idle":
		phase_log.append(s)


func _drop_coin() -> void:
	var c := RobotBuilder.add_cylinder(self, 0.016, 0.004, COIN_POS + Vector3(0, 0.18, 0.07), Vector3(PI / 2, 0, 0), Color(1, 0.8, 0.3))
	var tw := c.create_tween()
	tw.tween_property(c, "position", COIN_POS + Vector3(0, 0.01, 0.06), 0.3).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_QUAD)
	tw.tween_callback(c.queue_free)


# ----------------------------------------------------------- per frame
func step(dt: float) -> void:
	_t += dt
	_st += dt
	var mv := Vector2.ZERO
	match state:
		"idle":
			if not focused:
				# Attract: the claw drifts lazily around the box.
				var want := Vector3(sin(_t * 0.5) * 0.35, HEAD_TOP, cos(_t * 0.37) * 0.35)
				claw_pos = claw_pos.lerp(want, minf(1.0, dt * 0.8))
			_timer_lbl.text = "--"
		"ready":
			mv = move_input()
			claw_pos.x = clampf(claw_pos.x + mv.x * MOVE_SPEED * dt, -LIMIT, LIMIT)
			claw_pos.z = clampf(claw_pos.z + mv.y * MOVE_SPEED * dt, -LIMIT, LIMIT)
			_ready_left -= dt
			_timer_lbl.text = "%02d" % int(ceil(maxf(0.0, _ready_left)))
			if _ready_left <= 0.0:
				drop()
		"drop":
			var xz := Vector2(claw_pos.x, claw_pos.z).move_toward(_target_xz, 0.25 * dt)
			claw_pos.x = xz.x
			claw_pos.z = xz.y
			claw_pos.y = maxf(_target_y, claw_pos.y - DROP_SPEED * dt)
			if claw_pos.y <= _target_y + 0.0001 and xz.distance_to(_target_xz) < 0.005:
				_set_state("close")
		"close":
			_grip = lerpf(OPEN_ANGLE, SHUT_ANGLE, clampf(_st / 0.5, 0.0, 1.0))
			if _st >= 0.55:
				_won = ArcadeLogic.claw_roll(rng)
				_held = _target
				if _held:
					plushes.erase(_held)
				if _won:
					# The Credits were paid by the roll; grant the plush now too, so
					# leaving (or the hub closing) mid-carry can't lose it.
					_grant_plush()
				_slip_at = HEAD_TOP if _won else claw_pos.y + rng.randf_range(0.18, 0.4)
				_set_state("lift")
		"lift":
			claw_pos.y = minf(HEAD_TOP, claw_pos.y + LIFT_SPEED * dt)
			if not _won and _held and claw_pos.y >= _slip_at:
				_slip()
			if claw_pos.y >= HEAD_TOP - 0.0005:
				if _won:
					_set_state("carry")
				else:
					if _held:
						_slip()
					_set_state("return")
		"carry":
			var xz2 := Vector2(claw_pos.x, claw_pos.z).move_toward(CHUTE, MOVE_SPEED * dt)
			claw_pos.x = xz2.x
			claw_pos.z = xz2.y
			if xz2.distance_to(CHUTE) < 0.002:
				_set_state("release")
		"release":
			_grip = lerpf(SHUT_ANGLE, OPEN_ANGLE, clampf(_st / 0.35, 0.0, 1.0))
			if _st >= 0.4:
				_release_prize()
				_finish_try(true)
		"return":
			_grip = lerpf(_grip, OPEN_ANGLE, minf(1.0, dt * 6.0))
			var xz3 := Vector2(claw_pos.x, claw_pos.z).move_toward(CHUTE, MOVE_SPEED * dt)
			claw_pos.x = xz3.x
			claw_pos.z = xz3.y
			if xz3.distance_to(CHUTE) < 0.002:
				_finish_try(false)
	if state != "close" and state != "release" and state != "return":
		_grip = lerpf(_grip, SHUT_ANGLE if (state == "lift" or state == "carry") and _held else OPEN_ANGLE, minf(1.0, dt * 8.0))
	_update_rig(mv, dt)
	_step_falling(dt)
	_btn_t = maxf(0.0, _btn_t - dt)
	if _btn:
		_btn.position.y = PANEL.y + 0.022 - (0.012 if _btn_t > 0.0 else 0.0)
	if _slot_mat:
		_slot_flash = maxf(0.0, _slot_flash - dt)
		_slot_mat.emission = Color(1, 0.1, 0.1) if _slot_flash > 0.0 and fmod(_slot_flash, 0.2) > 0.1 else Color(1, 0.55, 0.1)
	# Keep the box stocked.
	if plushes.size() < 14:
		_refill_t += dt
		if _refill_t > 8.0 and state == "idle":
			_refill_t = 0.0
			var p := _spawn_plush(Vector3(rng.randf_range(0.0, 0.45), FLOOR_Y + 0.5, rng.randf_range(-0.45, 0.1)), rng.randi())
			_falling.append({"node": p, "vy": 0.0, "floor": FLOOR_Y + 0.08 + rng.randf_range(0.0, 0.05)})


func _update_rig(mv: Vector2, dt: float) -> void:
	_bridge.position.z = claw_pos.z
	_carriage.position = Vector3(claw_pos.x, 2.18, claw_pos.z)
	var top := 2.15
	var len := maxf(0.02, top - (claw_pos.y + 0.05))
	_cable.scale = Vector3(1, len, 1)
	_cable.position = Vector3(claw_pos.x, top - len / 2.0, claw_pos.z)
	_head.position = claw_pos
	# A little sway while moving.
	_head.rotation.x = lerpf(_head.rotation.x, mv.y * 0.12, minf(1.0, dt * 4.0))
	_head.rotation.z = lerpf(_head.rotation.z, -mv.x * 0.12, minf(1.0, dt * 4.0))
	for h in _prongs:
		h.rotation.x = _grip
	if _held and (state == "lift" or state == "carry" or state == "release" and _st < 0.2):
		_held.position = claw_pos + Vector3(0, -0.23, 0)
	if _stick:
		_stick.rotation = _stick.rotation.lerp(Vector3(mv.y * 0.38, 0, -mv.x * 0.38), minf(1.0, dt * 18.0))


func _slip() -> void:
	if _held == null:
		return
	plushes.append(_held)
	_falling.append({"node": _held, "vy": 0.0, "floor": _target_y - 0.23})
	_held = null
	_status("SO CLOSE...")
	if hub and focused:
		hub.announce("It slipped!  (%d%% each grab)" % int(round(ArcadeLogic.CLAW_WIN_CHANCE * 100)), 2.0, Color(1, 0.6, 0.8))


func _step_falling(dt: float) -> void:
	for f in _falling.duplicate():
		var d: Dictionary = f
		var n: Node3D = d["node"]
		if not is_instance_valid(n):
			_falling.erase(f)
			continue
		d["vy"] = float(d["vy"]) - 6.0 * dt
		n.position.y += float(d["vy"]) * dt
		n.rotation.z += dt * 3.0
		if n.position.y <= float(d["floor"]):
			n.position.y = float(d["floor"])
			n.rotation.z = 0.0
			_falling.erase(f)


var _granted_plush: String = ""


## Adds the held plush to the player's items (once per win).
func _grant_plush(fallback: String = "Mystery Plush") -> void:
	var plush_name := fallback
	if _held:
		plush_name = String(_held.get_meta("plush", plush_name))
	_granted_plush = plush_name
	ArcadeLogic.owned_items().append(plush_name)
	HubState.save_game()


func _release_prize() -> void:
	var plush_name := "Mystery Plush"
	if _held:
		plush_name = String(_held.get_meta("plush", plush_name))
		var n := _held
		_held = null
		# Down the chute, out of the prize door, into your hands.
		var tw := n.create_tween()
		tw.tween_property(n, "position", Vector3(CHUTE.x, 0.95, CHUTE.y), 0.35).set_ease(Tween.EASE_IN)
		tw.tween_callback(func() -> void: n.position = Vector3(CHUTE.x, 0.3, 0.72))
		tw.tween_interval(0.35)
		tw.tween_method(func(u: float) -> void:
			if hub == null or not is_instance_valid(n):
				return
			var tgt: Vector3 = hub.focus_cam.global_position if hub.is_focused() else hub.pilot.global_position + Vector3(0, 1.2, 0)
			n.position = Vector3(CHUTE.x, 0.3, 0.72).lerp(to_local(tgt), ease(u, 2.0)) + Vector3(0, sin(u * PI) * 0.4, 0)
			n.scale = Vector3.ONE * (1.0 - u * 0.6), 0.0, 1.0, 0.7)
		tw.tween_callback(n.queue_free)
	if _granted_plush == "":
		_grant_plush(plush_name)
	plush_name = _granted_plush
	_granted_plush = ""
	last_plush = plush_name
	_status("WINNER!")
	if hub:
		hub.announce("GOT ONE!  %s  +%d Credits" % [plush_name, ArcadeLogic.CLAW_PAYOUT], 3.0, HubUI.GOOD)
		HubFX.float_text(self, Vector3(CHUTE.x, 1.5, 0.75), "+%d Cr" % ArcadeLogic.CLAW_PAYOUT, HubUI.ACCENT, 56)


func _finish_try(won: bool) -> void:
	last_won = won
	if not won:
		last_plush = ""
		_status("INSERT %d Cr TO TRY AGAIN" % ArcadeLogic.CLAW_COST)
	_set_state("idle")
	phase_log.append("done")
	grab_done.emit(won, last_plush)
