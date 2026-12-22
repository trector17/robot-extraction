class_name FiringRangeWorld
extends Node3D
## C71 FIRING RANGE: the test lane the hangar's range booth links you into.
## You fly your CURRENT build (equipped instances, headset camera, weapons,
## core ability) down a long concrete lane against target dummies: posts at
## 6/15/30/45 m, sleds sliding across on rails and, at Mk II, hover drones.
## Targets never shoot back. Gadgets stay in the locker (consumables).
##
## A big scoreboard hangs over the lane: live DPS (rolling window), peak and
## total damage, per-arm damage / hits / shots, heat and overheats. The bot
## is patched up every second, so nothing wears and nothing breaks for good;
## nothing drops. Drive onto the green UNLINK pad behind the firing line to
## go back to the booth (the session report is saved to
## HubState.flags.range and shown on the booth screen); the amber RESET pad
## zeroes the board.
##
## Implements the small "yard" interface robots and the HUD look up
## (run_over, log_msg, spawn_part_pickup, map_id) like RingFight does.
## Tuning: data/home/firing_range.json.

const PlayerRobotScript := preload("res://scripts/robot/player_robot.gd")
const DATA_PATH := "res://data/home/firing_range.json"
const BOARD_Z := -11.0
const BOARD_Y := 5.6
const BOARD_W := 9.0
const BOARD_H := 3.4
const UNLINK_POS := Vector3(-2.2, 0, 5.0)
const RESET_POS := Vector3(2.2, 0, 5.0)
const PAD_R := 1.2
const GREEN := Color(0.3, 1.0, 0.5)
const AMBER := Color(1.0, 0.72, 0.2)

var cfg: Dictionary = {}
var map_id := ""                    # robots read this for pocket loot (none here)
var run_over: bool = false
var player: PlayerRobot
var preview_loadout: Dictionary = {}   # optional test rig, leaves equipped instances alone
var hud: Hud
var stats: RangeStats
var clock: float = 0.0
var level: int = 1                  # firing_range station level (target kinds)
var kinds: Array = []
var targets: Array[RangeTarget] = []
var board_label: Label3D
var unlink_hold: float = 0.0
var reset_hold: float = 0.0
var reset_latched: bool = false     # RESET fired this visit: step off to re-arm
var _pad_rings: Dictionary = {}     # "unlink"/"reset" -> MeshInstance3D (fill ring)
var _board_t: float = 0.0
var _patch_t: float = 0.0
var _respawns: Array = []           # [time, def]


static func load_cfg() -> Dictionary:
	var f := FileAccess.open(DATA_PATH, FileAccess.READ)
	var d: Variant = JSON.parse_string(f.get_as_text()) if f else null
	return d if d is Dictionary else {}


## Target kinds the range has at a station level (home_base.json targets).
static func kinds_for(lv: int) -> Array:
	var d := HomeBase.level_def("firing_range", maxi(1, lv))
	var k: Variant = d.get("targets", ["post", "sled"])
	return k if k is Array else ["post", "sled"]


func _ready() -> void:
	add_to_group("yard")
	cfg = load_cfg()
	level = maxi(1, HomeBase.station_level("firing_range"))
	kinds = kinds_for(level)
	stats = RangeStats.new(float(cfg.get("dps_window", 5.0)))
	if preview_loadout.is_empty():
		GameState.deploying_junk = false
	_build_environment()
	_build_lane()
	_build_board()
	_build_pads()
	_spawn_player()
	for def in cfg.get("targets", []):
		if kinds.has(String((def as Dictionary).get("kind", ""))):
			_spawn_target(def)
	hud = Hud.new()
	add_child(hud)
	hud.bind(player)
	hud.objective_text = "FIRING RANGE  ·  Your build vs target dummies. No wear, no loot.\nDrive onto the green UNLINK pad behind you to leave, the amber pad resets the board."
	if hud.cargo_label:
		hud.cargo_label.visible = false
	var hint := hud.find_child("ControlsHint", true, false) as ControlHints
	if hint:
		hint.context = "range"  # no yard-only keys (inventory, map, crates)
	log_msg("Link established. Firing range, %d targets on the lane." % targets.size())
	_refresh_board()


# ---------------------------------------------------------------- spawning
func _spawn_player() -> void:
	player = PlayerRobotScript.new()
	player.name = "Player"
	var loadout := GameState.loadout if preview_loadout.is_empty() else preview_loadout
	player.setup(loadout, "player", false, null if preview_loadout.is_empty() else {})
	player.position = Vector3(0, 0.3, 0)
	add_child(player)
	player.display_name = String(HubState.profile.get("callsign", "You"))
	var belt := player.get_node_or_null("GadgetBelt")
	if belt:
		belt.queue_free()  # gadgets are consumables: they stay in the locker
	player.hit_landed.connect(_on_hit)
	player.weapon_fired.connect(func(slot: String, _a: Vector3, _b: Vector3) -> void:
		if not run_over:
			stats.shot(slot, clock))


func _spawn_target(def: Dictionary) -> RangeTarget:
	var t := RangeTarget.make(def, cfg.get("loadouts", {}), float(cfg.get("hp_mult", 3.0)), float(cfg.get("reset_after", 4.0)))
	t.set_meta("def", def)
	add_child(t)
	targets.append(t)
	t.died.connect(func(_r: Robot) -> void: _on_target_down(t))
	return t


func _on_hit(target: Robot, _slot: String, amount: float, broke: bool) -> void:
	if run_over or not (target is RangeTarget):
		return
	# Direct hits know their weapon; projectiles and splash fall back to the
	# arm that fired last (close enough for a test lane).
	var src := player.hit_weapon_slot if player.hit_weapon_slot != "" else player.last_fired_slot
	stats.hit(src, amount, clock, broke)


func _on_target_down(t: RangeTarget) -> void:
	stats.kill()
	targets.erase(t)
	_respawns.append([clock + float(cfg.get("respawn", 2.5)), t.get_meta("def")])
	get_tree().create_timer(float(cfg.get("respawn", 2.5)) * 0.9).timeout.connect(func() -> void:
		if is_instance_valid(t):
			t.queue_free())


# ------------------------------------------------------------------- loop
func _process(delta: float) -> void:
	if run_over:
		return
	clock += delta
	stats.heat(player.heat, player.shutdown_timer > 0.0)
	for i in range(_respawns.size() - 1, -1, -1):
		if clock >= float(_respawns[i][0]):
			_spawn_target(_respawns[i][1])
			_respawns.remove_at(i)
	_patch_t += delta
	if _patch_t >= 1.0:
		_patch_t = 0.0
		patch_player()
	_keep_in_lane()
	_pads(delta)
	_board_t += delta
	if _board_t >= 0.2:
		_board_t = 0.0
		_refresh_board()


## The range rig keeps your bot whole: every part back to full health (a
## part that broke is refitted). Nothing you do here wears your parts.
func patch_player() -> void:
	if player == null or player.dead:
		return
	for slot in player.parts:
		var p: Dictionary = player.parts[slot]
		if bool(p["destroyed"]):
			continue
		p["hp"] = float(p["max_hp"])
		player._update_tint(slot)


func _keep_in_lane() -> void:
	var hw := float(cfg.get("lane_half_width", 9.0)) - 0.6
	var ln := float(cfg.get("lane_length", 60.0))
	var p := player.global_position
	var c := Vector3(clampf(p.x, -hw, hw), p.y, clampf(p.z, -ln + 4.0, 7.5))
	if c != p:
		player.global_position = c


func _on_pad(center: Vector3) -> bool:
	var p := player.global_position
	return Vector2(p.x - center.x, p.z - center.z).length() < PAD_R


func _pads(delta: float) -> void:
	var need := float(cfg.get("unlink_hold", 1.2))
	unlink_hold = unlink_hold + delta if _on_pad(UNLINK_POS) else 0.0
	var on_reset := _on_pad(RESET_POS)
	if not on_reset:
		reset_latched = false
	reset_hold = reset_hold + delta if on_reset and not reset_latched else 0.0
	for k in _pad_rings:
		var h := unlink_hold if k == "unlink" else reset_hold
		var r: MeshInstance3D = _pad_rings[k]
		var f := clampf(h / need, 0.0, 1.0)
		r.scale = Vector3(maxf(0.05, f), 1.0, maxf(0.05, f))
		r.visible = h > 0.0
	if unlink_hold >= need:
		leave()
	elif reset_hold >= need:
		reset_hold = 0.0
		reset_latched = true  # once per visit: step off and back on to reset again
		stats.reset()
		hud.center_text = "BOARD RESET"
		get_tree().create_timer(1.0).timeout.connect(func() -> void:
			if hud.center_text == "BOARD RESET":
				hud.center_text = "")
		_refresh_board()


func arm_names() -> Dictionary:
	var out := {}
	for s in RangeStats.ARMS:
		if player and player.parts.has(s):
			out[s] = PartDB.part_name(String(player.parts[s]["id"]))
	return out


func report() -> Dictionary:
	var sm := stats.summary(clock, arm_names())
	sm["level"] = level
	return sm


func _refresh_board() -> void:
	if board_label == null or stats == null:
		return
	board_label.text = RangeStats.board_text(report(), stats.dps(clock), player.heat if player else 0.0)
	# Shrink to fit the board (never grow back, so the text doesn't pulse).
	board_label.font_size = mini(board_label.font_size, SignKit.fit_size(board_label.text, BOARD_W * 0.92, BOARD_H * 0.72, 64, board_label.pixel_size))


## Unlink: save the report for the booth screen and go back to the hub.
func leave() -> void:
	if run_over:
		return
	run_over = true
	player.controls_enabled = false
	player.release_all_weapons()
	var sm := report()
	if preview_loadout.is_empty():
		save_report(sm)
	hud.center_text = "UNLINKING\nPeak %.1f DPS  ·  %d damage" % [float(sm["peak_dps"]), int(sm["total"])]
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	get_tree().create_timer(1.2).timeout.connect(func() -> void:
		GameState.request_scene("hub"))


## Stores the session in HubState.flags.range: {last, best_dps, sessions,
## return (the hub puts you back at the booth)}.
static func save_report(sm: Dictionary) -> void:
	var r: Dictionary = HubState.flags.get("range", {})
	r["last"] = sm
	r["best_dps"] = maxf(float(r.get("best_dps", 0.0)), float(sm.get("peak_dps", 0.0)))
	r["sessions"] = int(r.get("sessions", 0)) + 1
	r["return"] = true
	HubState.flags["range"] = r
	HubState.save_game()


# ------------------------------------------------- yard interface (robots)
func log_msg(text: String) -> void:
	text = text.replace(" Wreck can be stripped.", "")  # nothing is salvaged here
	if hud:
		hud.log_msg(text)


func spawn_part_pickup(_id: String, _pos: Vector3, _instance: Dictionary = {}) -> void:
	pass  # no loot on the range


# ------------------------------------------------------------------- scene
func _build_environment() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.03, 0.035, 0.045)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.45, 0.48, 0.55)
	env.ambient_light_energy = 0.7
	env.glow_enabled = true
	env.glow_intensity = 0.6
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	PostFX.apply(env, "interior")
	if not preview_loadout.is_empty():
		# Soft light across the starting line, where the ceiling strips
		# otherwise leave the pack and the tyre contact patches in shadow.
		env.ambient_light_color = Color("9daebb")
		env.ambient_light_energy = 1.15
		for side in [-1.0, 1.0]:
			var fill := OmniLight3D.new()
			fill.position = Vector3(side * 3.9, 3.4, side * 2.8)
			fill.omni_range = 10.0
			fill.light_energy = 3.8
			fill.light_color = Color("ffca8a") if side > 0.0 else Color("79caff")
			add_child(fill)
	var ln := float(cfg.get("lane_length", 60.0))
	var k := 0
	var z := 2.0
	while z > -ln + 2.0:
		var l := OmniLight3D.new()
		l.position = Vector3(0, 7.2, z)
		l.omni_range = 13.0
		l.light_energy = 1.6
		l.light_color = Color(0.92, 0.96, 1.0) if k % 2 == 0 else Color(1.0, 0.9, 0.75)
		l.shadow_enabled = k < 2
		add_child(l)
		z -= 12.0
		k += 1


func _solid(size: Vector3, pos: Vector3, m: Variant, rot: Vector3 = Vector3.ZERO) -> StaticBody3D:
	var sb := StaticBody3D.new()
	sb.position = pos
	sb.rotation = rot
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = size
	cs.shape = bs
	sb.add_child(cs)
	add_child(sb)
	HangarKit.flat(sb, size, Vector3.ZERO, m)
	return sb


func _build_lane() -> void:
	var ln := float(cfg.get("lane_length", 60.0))
	var hw := float(cfg.get("lane_half_width", 9.0))
	var zc := (8.0 - ln) * 0.5
	var depth := ln + 8.0
	# floor, walls, ceiling
	_solid(Vector3(hw * 2 + 2, 1.0, depth + 2), Vector3(0, -0.5, zc), "floor")
	for sx in [-1.0, 1.0]:
		_solid(Vector3(0.4, 8.0, depth), Vector3(sx * (hw + 0.2), 4.0, zc), "panel")
		# sound baffles: dark padded panels in a row along each wall
		var bz := 4.0
		while bz > -ln + 2.0:
			HangarKit.box(self, Vector3(0.18, 2.2, 2.6), Vector3(sx * (hw - 0.05), 3.4, bz), HangarKit.painted(Color(0.14, 0.15, 0.18)))
			HangarKit.flat(self, Vector3(0.04, 0.06, 2.4), Vector3(sx * (hw - 0.15), 4.55, bz), "glow_amber" if int(absf(bz)) % 8 < 4 else "glow_cyan")
			bz -= 4.0
		HangarKit.flat(self, Vector3(0.1, 0.16, depth - 1.0), Vector3(sx * (hw - 0.05), 0.08, zc), "hazard")
	_solid(Vector3(hw * 2, 8.0, 0.4), Vector3(0, 4.0, 8.2), "panel")
	HangarKit.box(self, Vector3(hw * 2 + 0.8, 0.3, depth), Vector3(0, 8.1, zc), "gunmetal")
	# backstop: a sloped berm of dark rubber blocks and a steel plate behind
	_solid(Vector3(hw * 2, 8.0, 0.6), Vector3(0, 4.0, -ln - 0.3), "dark")
	for i in 4:
		var bb := HangarKit.box(self, Vector3(hw * 2 - 0.2, 1.2, 1.6), Vector3(0, 0.6 + i * 1.05, -ln + 1.6 - i * 0.45), HangarKit.painted(Color(0.09, 0.09, 0.1)))
		bb.rotation.x = -0.35
	for x in range(-int(hw) + 1, int(hw), 2):
		HangarKit.flat(self, Vector3(0.05, 3.5, 0.02), Vector3(x, 2.4, -ln + 0.05), "glow_red" if x % 4 == 1 else "dark")
	# distance stripes and numbers every 5 m, a wider stripe every 15 m
	var stripe := HangarKit.painted(Color(0.82, 0.84, 0.86))
	var dz := 5
	while dz < ln - 2:
		var wide := dz % 15 == 0
		HangarKit.flat(self, Vector3(hw * 2 - 0.6, 0.006, 0.12 if not wide else 0.3), Vector3(0, 0.012, -dz), stripe if not wide else "hazard")
		for sx in [-1.0, 1.0]:
			var l := HangarKit.label(self, Vector3(sx * (hw - 1.4), 0.03, -dz + 0.6), "%d M" % dz, Color(0.9, 0.9, 0.85, 0.7), 140, 0.006)
			l.rotation = Vector3(-PI / 2, 0, 0)
			l.outline_size = 0
		dz += 5
	# rails for the sleds
	for def in cfg.get("targets", []):
		var d: Dictionary = def
		if String(d.get("kind", "")) != "sled" or not kinds.has("sled"):
			continue
		var p: Array = d.get("pos", [0, -20])
		var span := float(d.get("span", 6.0)) + 1.0
		for oz in [-0.5, 0.5]:
			HangarKit.box(self, Vector3(span * 2, 0.06, 0.08), Vector3(float(p[0]), 0.03, float(p[1]) + oz), "chrome")
		for e in [-1.0, 1.0]:
			HangarKit.box(self, Vector3(0.3, 0.35, 1.3), Vector3(float(p[0]) + e * span, 0.18, float(p[1])), "yellow")
	# firing line: a waist-high rail with a gap, and the booth's link cables
	HangarKit.flat(self, Vector3(hw * 2 - 0.6, 0.008, 0.2), Vector3(0, 0.015, 1.6), "hazard")
	for sx in [-1.0, 1.0]:
		HangarKit.box(self, Vector3(hw - 3.0, 0.08, 0.08), Vector3(sx * (hw + 3.0) * 0.5, 1.05, 2.2), "steel")
		for k in 3:
			HangarKit.box(self, Vector3(0.08, 1.05, 0.08), Vector3(sx * (3.0 + k * (hw - 3.6) / 2.0), 0.52, 2.2), "gunmetal")
	var sign := Transform3D(Basis(), Vector3(0, 6.9, 7.95)).rotated_local(Vector3.UP, PI)
	HangarKit.box(self, Vector3(6.0, 0.9, 0.12), sign.origin, "dark")
	SignKit.on_board(self, sign, Vector2(6.0, 0.9), 0.12, "FIRING LINE  ·  NO LIVE TARGETS", {"color": AMBER, "font_size": 64})


func _build_board() -> void:
	var w := BOARD_W
	var h := BOARD_H
	var root := Node3D.new()
	root.name = "Scoreboard"
	root.position = Vector3(0, BOARD_Y, BOARD_Z)
	add_child(root)
	HangarKit.box(root, Vector3(w + 0.4, h + 0.4, 0.3), Vector3(0, 0, -0.1), "gunmetal")
	HangarKit.flat(root, Vector3(w, h, 0.04), Vector3(0, 0, 0.06), HangarKit.glow(Color(0.02, 0.07, 0.08), 0.8))
	for sx in [-1.0, 1.0]:
		HangarKit.strut(root, Vector3(sx * w * 0.4, h * 0.5 + 0.2, -0.1), Vector3(sx * w * 0.4, 8.0 - BOARD_Y, -0.1), 0.08, "steel")
	HangarKit.flat(root, Vector3(w, 0.05, 0.05), Vector3(0, h * 0.5 + 0.05, 0.1), "glow_cyan")
	HangarKit.flat(root, Vector3(w, 0.05, 0.05), Vector3(0, -h * 0.5 - 0.05, 0.1), "glow_cyan")
	SignKit.on_board(root, Transform3D(Basis(), Vector3(0, h * 0.5 - 0.35, 0.06)), Vector2(w * 0.9, 0.55), 0.04,
		"RANGE  MK %s  ·  TEST REPORT" % ("I" if level <= 1 else "II"), {"color": Color(0.6, 0.95, 1.0), "font_size": 72})
	board_label = Label3D.new()
	board_label.name = "BoardText"
	board_label.font_size = 64
	board_label.pixel_size = 0.0068
	board_label.outline_size = 8
	board_label.modulate = Color(0.85, 1.0, 0.9)
	board_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	board_label.position = Vector3(-w * 0.46, -0.3, 0.1)   # LEFT alignment: the origin is the text's left edge
	board_label.double_sided = false
	root.add_child(board_label)


func _build_pads() -> void:
	for k in [["unlink", UNLINK_POS, GREEN, "UNLINK"], ["reset", RESET_POS, AMBER, "RESET BOARD"]]:
		var pos: Vector3 = k[1]
		var col: Color = k[2]
		HangarKit.cyl(self, PAD_R, 0.06, pos + Vector3(0, 0.03, 0), "grate", Vector3.ZERO, 28)
		HangarKit.torus(self, PAD_R - 0.1, PAD_R, pos + Vector3(0, 0.07, 0), HangarKit.glow(col, 2.5))
		var fill := HangarKit.cyl(self, PAD_R - 0.15, 0.02, pos + Vector3(0, 0.08, 0), HangarKit.glow(col, 1.6), Vector3.ZERO, 28)
		fill.visible = false
		_pad_rings[k[0]] = fill
		var l := HangarKit.label(self, pos + Vector3(0, 0.1, 0), String(k[3]), col, 120, 0.005)
		l.rotation = Vector3(-PI / 2, 0, 0)
		var post := Transform3D(Basis(), pos + Vector3(0, 2.0, 1.6)).rotated_local(Vector3.UP, PI)
		HangarKit.box(self, Vector3(1.8, 0.5, 0.08), post.origin, "dark")
		HangarKit.box(self, Vector3(0.08, 1.8, 0.08), pos + Vector3(0, 0.9, 1.65), "steel")
		SignKit.on_board(self, post, Vector2(1.8, 0.5), 0.08, String(k[3]), {"color": col, "font_size": 64, "back": true})
